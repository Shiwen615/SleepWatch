import Foundation

/// App 內 Log：記憶體保留最近 300 行，同時寫入 Documents/logs/。
/// 以「晚」分檔（中午 12 點切換），只保留最近 3 個檔案。
@MainActor
final class AppLog: ObservableObject {
    static let shared = AppLog()

    @Published private(set) var lines: [String] = []

    static let maxLines = 300
    static let keepFiles = 3

    static var dir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var handle: FileHandle?
    private var handleNight: String?

    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private let nightFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private init() {}

    /// 每 10 分鐘的例行心跳（Log 分頁「只看重點」會藏起來）。
    /// 錯誤、恢復、事件、鬧鐘、整晚合計都另有自己的行，不會被藏。
    nonisolated static func isRoutine(_ line: String) -> Bool {
        let routinePrefixes = ["心跳", "體動：", "近10分最高信心", "增益 +20dB 對照",
                               "音量：", "電量：", "片段完成"]
        let message = line.split(separator: "]", maxSplits: 1).last
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? line
        return routinePrefixes.contains { message.hasPrefix($0) }
    }

    /// 從任何執行緒寫 log
    nonisolated static func post(_ s: String) {
        Task { @MainActor in AppLog.shared.append(s) }
    }

    func append(_ s: String) {
        let now = Date()
        let line = "[\(timeFormatter.string(from: now))] \(s)"
        lines.append(line)
        if lines.count > Self.maxLines { lines.removeFirst(lines.count - Self.maxLines) }
        writeToFile(line + "\n", at: now)
    }

    /// 這一晚的 key：中午 12 點前算前一天晚上
    private func nightKey(for date: Date) -> String {
        nightFormatter.string(from: date.addingTimeInterval(-12 * 3600))
    }

    private func writeToFile(_ text: String, at date: Date) {
        let key = nightKey(for: date)
        if handle == nil || handleNight != key {
            try? handle?.close()
            handle = nil
            let url = Self.dir.appendingPathComponent("\(key).log")
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
                pruneOldFiles()
            }
            handle = try? FileHandle(forWritingTo: url)
            _ = try? handle?.seekToEnd()
            handleNight = key
        }
        if let data = text.data(using: .utf8) {
            try? handle?.write(contentsOf: data)
        }
    }

    /// 由新到舊的 log 檔
    func files() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: Self.dir, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "log" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func contents(of url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? "（無法讀取 \(url.lastPathComponent)）"
    }

    private func pruneOldFiles() {
        for url in files().dropFirst(Self.keepFiles) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
