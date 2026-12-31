import Foundation

/// 一次偵測到的聲音事件（例如打鼾、咳嗽）
struct SoundEvent: Codable, Identifiable, Hashable {
    var id = UUID()
    var label: String          // SoundAnalysis 的分類 id，如 "snoring"
    var start: Date
    var end: Date
    var peakConfidence: Double
    var clipFile: String?      // Documents/clips/ 底下的檔名
    /// 這段事件內超過門檻的分類次數（舊資料沒有這欄）
    var hits: Int?
    /// 只有增益對照的 analyzer 超過門檻（試錄用，不算進打鼾指標）
    var boostOnly: Bool?
    /// 使用者聽過片段後的判斷（沒標是 nil）
    var verdict: Verdict?

    enum Verdict: String, Codable, CaseIterable {
        case real, notReal, unsure
        var displayName: String {
            switch self {
            case .real: return "是打鼾"
            case .notReal: return "不是"
            case .unsure: return "不確定"
            }
        }
    }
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

/// 10 分鐘的打鼾統計。直方圖共 20 格、每格 0.05：第 i 格是打鼾信心 [i×0.05, (i+1)×0.05)。
/// 存直方圖而不是只存超標數，門檻日後改變時才能重算舊的夜晚。
struct SnoreBlock: Codable, Hashable {
    var start: Date
    var end: Date
    /// 主要 analyzer 分析的視窗數
    var windows: Int
    var histogram: [Int]
    /// 增益對照 analyzer（沒開就是 nil）
    var boostWindows: Int?
    var boostHistogram: [Int]?
    /// 這段時間的音量（dBFS；-120 代表完全靜音）
    var peakDB: Double?
    var rmsDB: Double?
    /// 其中 App 在前景（螢幕亮著、畫面在 App 上）時分析的視窗數。
    /// 前景與鎖屏時分類器可能跑在不同硬體上，基線要每晚一致才能比
    var foregroundWindows: Int?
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
    /// 智慧鬧鐘：設定的最晚時間、實際響的時間與原因（沒開鬧鐘就是 nil）
    var alarmTarget: Date?
    var alarmWindowStart: Date?
    var alarmFired: Date?
    var alarmReason: String?
    /// 開始監測時自動記錄的偵測條件（舊紀錄沒有）
    var conditions: NightConditions?
    /// 使用者填的當晚紀錄（舊紀錄沒有）
    var notes: NightNotes?
    /// 每 10 分鐘一筆的打鼾統計（舊紀錄沒有）
    var snoreBlocks: [SnoreBlock]?

    var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }

    func totalSeconds(of label: String) -> TimeInterval {
        events.filter { $0.label == label }
              .reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }
}

/// 會影響偵測結果的規則版本。改分類器、視窗、增益、合併規則、音訊 session、
/// 建置用的 Xcode 版本時手動加 1；不同版本的夜晚不能直接比較。
/// v2：建置改用 Xcode 26.3（原本 16.4），偵測程式沒改
enum Detector {
    static let version = 2
}

/// 當晚的偵測條件，開始監測時自動記錄。跨晚比較時，除了 App 版本與 CI run 之外都應相同。
struct NightConditions: Codable, Hashable {
    var detectorVersion: Int
    var thresholds: [String: Double]
    var boostCompare: Bool
    var osVersion: String
    var micInput: String
    var appVersion: String
    var buildRun: String
    var buildCommit: String
}

/// 使用者填寫的當晚紀錄
struct NightNotes: Codable, Hashable {
    /// 手機位置：`NightNotes.standardPosition` 或使用者描述的其他位置
    var phonePosition: String = NightNotes.standardPosition
    var othersPresent: Bool = false
    var tired: Bool = false
    var note: String = ""
    /// 起床後「昨晚睡得如何」0–10，沒填是 nil
    var rating: Int?

    static let standardPosition = "床墊上、枕頭旁（固定位置）"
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
        // 0.35 事件太多、0.5 漏掉小聲的鼾聲；0.40 是試錄（T5.7）前的暫定值
        case .snoring: return 0.40
        case .cough, .sneeze, .gasp: return 0.6
        case .speech: return 0.7
        }
    }

    /// 同一段事件裡兩次偵測最多相隔幾秒。打鼾是一聲一聲的（間隔約 4–10 秒），
    /// 用 30 秒合併成一段「打鼾期」，否則每一聲都變成一個事件。
    var eventGap: TimeInterval { self == .snoring ? 30 : 4 }

    /// 一段事件至少要偵測到幾次才保留。曾設打鼾 3 次，但使用者聽過第三晚的單發片段
    /// 確認也是真的打鼾，所以目前全部保留；機制留著以後調整用。
    var minHits: Int { 1 }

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

    // 實驗功能（不穩定或耗電的功能預設關閉，測試時再開）
    static let experimentBoostKey = "experiment.boostCompare"
    static var experimentBoost: Bool { UserDefaults.standard.bool(forKey: experimentBoostKey) }
    /// iOS 26 的系統鬧鐘（AlarmKit）取代 App 鈴聲與備援通知（T5.4）
    static let experimentAlarmKitKey = "experiment.alarmKit"
    static var experimentAlarmKit: Bool { UserDefaults.standard.bool(forKey: experimentAlarmKitKey) }

    // 智慧鬧鐘
    static let alarmEnabledKey = "alarm.enabled"
    static let alarmMinutesKey = "alarm.minutesOfDay"     // 0 點起算的分鐘數
    static let alarmWindowKey = "alarm.windowMinutes"
    static let defaultAlarmMinutes = 7 * 60 + 30
    static let defaultAlarmWindow = 30

    static var alarmEnabled: Bool { UserDefaults.standard.bool(forKey: alarmEnabledKey) }
    static var alarmMinutes: Int {
        UserDefaults.standard.object(forKey: alarmMinutesKey) as? Int ?? defaultAlarmMinutes
    }
    static var alarmWindow: Int {
        UserDefaults.standard.object(forKey: alarmWindowKey) as? Int ?? defaultAlarmWindow
    }

    // 今晚紀錄（監測頁填，開始監測時存進 session；位置會保留，其餘每晚重設）
    static let tonightStandardPositionKey = "tonight.standardPosition"   // 預設 true
    static let tonightPositionKey = "tonight.position"                   // 不在固定位置時的描述
    static let tonightOthersKey = "tonight.othersPresent"
    static let tonightTiredKey = "tonight.tired"
    static let tonightNoteKey = "tonight.note"

    /// 取出今晚紀錄，並重設只適用一晚的欄位
    static func takeTonightNotes() -> NightNotes {
        let d = UserDefaults.standard
        let standard = d.object(forKey: tonightStandardPositionKey) as? Bool ?? true
        let other = (d.string(forKey: tonightPositionKey) ?? "").trimmingCharacters(in: .whitespaces)
        let pos = standard ? NightNotes.standardPosition : (other.isEmpty ? "其他位置" : other)
        let notes = NightNotes(phonePosition: pos,
                               othersPresent: d.bool(forKey: tonightOthersKey),
                               tired: d.bool(forKey: tonightTiredKey),
                               note: d.string(forKey: tonightNoteKey) ?? "")
        d.removeObject(forKey: tonightOthersKey)
        d.removeObject(forKey: tonightTiredKey)
        d.removeObject(forKey: tonightNoteKey)
        return notes
    }

    static var clipRetentionDays: Int {
        UserDefaults.standard.object(forKey: clipRetentionKey) as? Int ?? defaultClipRetentionDays
    }

    /// 一次性設定遷移。回傳要寫進 log 的訊息（沒做事就是 nil）
    static func migrate() -> String? {
        let d = UserDefaults.standard
        let doneKey = "migration.snoring050"
        guard !d.bool(forKey: doneKey) else { return nil }
        d.set(true, forKey: doneKey)
        // 0.35 那版的預設值若被存下來，改回跟著新預設走
        let key = thresholdKey(.snoring)
        if let v = d.object(forKey: key) as? Double, abs(v - 0.35) < 0.001 {
            d.removeObject(forKey: key)
            return "設定遷移：打鼾門檻 0.35 → 新預設 \(TrackedSound.snoring.defaultThreshold)"
        }
        return nil
    }
}
