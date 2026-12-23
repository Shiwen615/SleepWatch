import Foundation

/// 一次偵測到的聲音事件（例如打鼾、咳嗽）
struct SoundEvent: Codable, Identifiable, Hashable {
    var id = UUID()
    var label: String          // SoundAnalysis 的分類 id，如 "snoring"
    var start: Date
    var end: Date
    var peakConfidence: Double
    var clipFile: String?      // Documents/clips/ 底下的檔名
}

/// 一晚的監測紀錄
struct SleepSession: Codable, Identifiable, Hashable {
    var id = UUID()
    var start: Date
    var end: Date?
    var events: [SoundEvent] = []
    /// 最後一次快照時間（監測中每 60 秒更新）
    var lastSaved: Date?
    /// App 在監測中被關掉，由啟動時復原而成的紀錄
    var interrupted: Bool?

    var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }

    func totalSeconds(of label: String) -> TimeInterval {
        events.filter { $0.label == label }
              .reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }
}

/// 要偵測的類別（SoundAnalysis 內建 classifier version1 的 identifier）
enum TrackedSound: String, CaseIterable {
    case snoring, cough, breathing, speech

    var displayName: String {
        switch self {
        case .snoring: return "打鼾"
        case .cough: return "咳嗽"
        case .breathing: return "呼吸聲"
        case .speech: return "說話"
        }
    }
}
