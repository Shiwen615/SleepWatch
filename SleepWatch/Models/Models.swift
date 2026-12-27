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

/// 30 秒的體動彙整
struct MotionEpoch: Codable, Hashable {
    var start: Date
    var duration: TimeInterval
    /// 平均每個樣本的加速度幅度變化（milli-g），越大代表動得越多
    var activity: Double
    /// 最大單次變化（milli-g）
    var peak: Double
    /// 變化超過門檻的樣本數
    var moves: Int
    var samples: Int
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
    /// 體動紀錄（每 30 秒一筆）；舊紀錄沒有這個欄位
    var motion: [MotionEpoch]?

    var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }

    func totalSeconds(of label: String) -> TimeInterval {
        events.filter { $0.label == label }
              .reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }
}

/// 要偵測的類別（SoundAnalysis 內建 classifier version1 的 identifier）
/// 新增偵測類別從這裡加，並給預設門檻。
enum TrackedSound: String, CaseIterable {
    case snoring, cough, sneeze, speech, gasp

    var displayName: String {
        switch self {
        case .snoring: return "打鼾"
        case .cough: return "咳嗽"
        case .sneeze: return "打噴嚏"
        case .speech: return "說話"
        case .gasp: return "喘氣"
        }
    }

    var defaultThreshold: Double {
        switch self {
        // 第二晚實測：最高 0.55（觸發）、其餘 0.29–0.38 出現多次，降到 0.35 收集更多片段來判斷
        case .snoring: return 0.35
        case .cough, .sneeze, .gasp: return 0.6
        case .speech: return 0.7
        }
    }

    /// 任何 label（含舊版已移除的類別）的中文名稱
    static func displayName(for label: String) -> String {
        if let t = TrackedSound(rawValue: label) { return t.displayName }
        switch label {
        case "breathing": return "呼吸聲"
        default: return label
        }
    }
}

/// 使用者設定（UserDefaults）。設定頁用 @AppStorage 綁同樣的 key。
enum AppSettings {
    static func thresholdKey(_ t: TrackedSound) -> String { "threshold.\(t.rawValue)" }

    static func threshold(for t: TrackedSound) -> Double {
        UserDefaults.standard.object(forKey: thresholdKey(t)) as? Double ?? t.defaultThreshold
    }

    static let clipRetentionKey = "clipRetentionDays"
    static let defaultClipRetentionDays = 14

    static var clipRetentionDays: Int {
        UserDefaults.standard.object(forKey: clipRetentionKey) as? Int ?? defaultClipRetentionDays
    }

    /// 一次性設定遷移。回傳要寫進 log 的訊息（沒做事就是 nil）
    static func migrate() -> String? {
        let d = UserDefaults.standard
        let doneKey = "migration.snoring035"
        guard !d.bool(forKey: doneKey) else { return nil }
        d.set(true, forKey: doneKey)
        // 舊預設 0.5 若被存下來（例如動過滑桿又拉回），改回跟著新預設走
        let key = thresholdKey(.snoring)
        if let v = d.object(forKey: key) as? Double, abs(v - 0.5) < 0.001 {
            d.removeObject(forKey: key)
            return "設定遷移：打鼾門檻 0.50 → 新預設 \(TrackedSound.snoring.defaultThreshold)"
        }
        return nil
    }
}
