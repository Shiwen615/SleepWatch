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

    init() { load() }

    func save(_ session: SleepSession) {
        if let i = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[i] = session
        } else {
            sessions.insert(session, at: 0)
        }
        persist()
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
        sessions = (try? dec.decode([SleepSession].self, from: data)) ?? []
    }

    private func persist() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = .prettyPrinted
        if let data = try? enc.encode(sessions) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
