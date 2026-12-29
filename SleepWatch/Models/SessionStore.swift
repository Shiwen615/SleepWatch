import Foundation

/// 以 JSON 檔存放所有 session（Documents/sessions.json）
@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [SleepSession] = []

    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    static var clipsDir: URL {
        let url = documents.appendingPathComponent("clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private var fileURL: URL { Self.documents.appendingPathComponent("sessions.json") }

    init() {
        load()
        recoverUnfinished()
        pruneClips(olderThanDays: AppSettings.clipRetentionDays)
    }

    /// 刪除超過保存天數的片段（事件保留，clipFile 設為 nil），以及沒有被任何事件引用的孤兒檔
    func pruneClips(olderThanDays days: Int) {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let fm = FileManager.default
        var removed = 0
        for i in sessions.indices {
            for j in sessions[i].events.indices {
                let e = sessions[i].events[j]
                guard let f = e.clipFile, e.start < cutoff else { continue }
                try? fm.removeItem(at: Self.clipsDir.appendingPathComponent(f))
                sessions[i].events[j].clipFile = nil
                removed += 1
            }
        }
        // 孤兒檔：沒有任何事件引用、且修改時間早於 1 天前（避免刪到監測中尚未快照的片段）
        let referenced = Set(sessions.flatMap { $0.events.compactMap(\.clipFile) })
        let orphanCutoff = Date().addingTimeInterval(-86_400)
        let files = (try? fm.contentsOfDirectory(at: Self.clipsDir,
                                                 includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var orphans = 0
        for url in files where !referenced.contains(url.lastPathComponent) {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if modified < orphanCutoff {
                try? fm.removeItem(at: url)
                orphans += 1
            }
        }
        if removed > 0 { persist() }
        let remaining = files.count - orphans - removed
        AppLog.shared.append("片段清理：保存 \(days) 天，刪除過期 \(removed) 段、孤兒 \(orphans) 個，剩約 \(max(remaining, 0)) 個檔案")
    }

    /// 上次監測中 App 被關掉：以最後快照時間作結並標記為中斷
    private func recoverUnfinished() {
        var changed = false
        for i in sessions.indices where sessions[i].end == nil {
            let s = sessions[i]
            let end = s.events.map(\.end).max().map { max($0, s.lastSaved ?? s.start) } ?? (s.lastSaved ?? s.start)
            sessions[i].end = end
            sessions[i].interrupted = true
            changed = true
            AppLog.shared.append("復原中斷的紀錄：\(s.start.formatted()) → \(end.formatted())，\(s.events.count) 個事件")
        }
        if changed { persist() }
    }

    func save(_ session: SleepSession) {
        if let i = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[i] = session
        } else {
            sessions.insert(session, at: 0)
        }
        persist()
    }

    /// 修改一筆已存的紀錄（例如起床後評分、標記片段真假）
    func update(_ id: UUID, _ change: (inout SleepSession) -> Void) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[i])
        persist()
    }

    func session(_ id: UUID) -> SleepSession? {
        sessions.first { $0.id == id }
    }

    func delete(_ session: SleepSession) {
        for e in session.events {
            if let f = e.clipFile {
                try? FileManager.default.removeItem(at: Self.clipsDir.appendingPathComponent(f))
            }
        }
        sessions.removeAll { $0.id == session.id }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        do {
            sessions = try dec.decode([SleepSession].self, from: data)
        } catch {
            // 解析失敗時保留原檔備份，避免下次儲存時覆蓋掉
            let backup = Self.documents.appendingPathComponent("sessions.broken-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: fileURL, to: backup)
            AppLog.shared.append("讀取紀錄失敗，已備份到 \(backup.lastPathComponent)：\(error)")
        }
    }

    private func persist() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = .prettyPrinted
        do {
            let data = try enc.encode(sessions)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            AppLog.shared.append("儲存紀錄失敗：\(error.localizedDescription)")
        }
    }
}
