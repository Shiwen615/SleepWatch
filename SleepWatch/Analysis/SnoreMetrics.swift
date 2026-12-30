import Foundation

/// 打鼾指標（純函式）。主要指標是「每小時超標視窗數」：
/// 超過門檻的視窗 ÷ 實際分析的視窗 × 4,800（視窗 1.5 秒、overlap 0.5，每 0.75 秒一個）。
/// 不受睡眠長短與事件合併規則影響。依據見 docs/research.md 第 4 節。
enum SnoreMetrics {
    static let binWidth = 0.05
    static let binCount = 20
    static let windowHop: TimeInterval = 0.75
    static var windowsPerHour: Double { 3600 / windowHop }

    // 有效夜條件（暫定，T5.7 定案）
    static let minMonitored: TimeInterval = 4 * 3600
    static let minCoverage = 0.95
    static let silentPeakDB = -119.0
    static let maxSilentFraction = 0.10
    /// 基線每晚鎖屏（試錄第 1 晚螢幕意外整晚亮著）；睡前與起床各幾分鐘的前景是正常的
    static let maxForegroundFraction = 0.20

    static func bin(for confidence: Double) -> Int {
        min(binCount - 1, max(0, Int((confidence + 1e-9) / binWidth)))
    }

    /// 門檻對應的第一個格子（門檻是 0.05 的倍數時完全等於「信心 ≥ 門檻」）
    static func thresholdBin(_ threshold: Double) -> Int {
        Int((threshold / binWidth - 1e-6).rounded(.up))
    }

    static func above(_ histogram: [Int], threshold: Double) -> Int {
        let b = max(0, thresholdBin(threshold))
        guard b < histogram.count else { return 0 }
        return histogram[b...].reduce(0, +)
    }

    static func emptyHistogram() -> [Int] { Array(repeating: 0, count: binCount) }

    /// 一晚的歸屬：中午 12 點為界（凌晨 3 點開始的紀錄屬於前一天中午起算的那一晚）
    static func nightKey(for date: Date, calendar: Calendar = .current) -> Date {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        return date >= noon ? noon : (calendar.date(byAdding: .day, value: -1, to: noon) ?? noon)
    }

    /// 合併成一晚後的打鼾統計
    struct Night: Identifiable {
        var id: Date { key }
        let key: Date
        let sessions: [SleepSession]
        let threshold: Double
        /// 有打鼾統計的時長（不含鬧鐘響了之後）
        let monitored: TimeInterval
        let windows: Int
        let aboveWindows: Int
        let boostWindows: Int?
        let boostAboveWindows: Int?
        let snoreHits: Int
        let coverage: Double
        /// 有記錄前後景的時段中，App 在前景（螢幕亮著）的視窗占比；舊紀錄是 nil
        let foregroundFraction: Double?
        let invalidReasons: [String]

        var isValid: Bool { invalidReasons.isEmpty }
        var start: Date { sessions.map(\.start).min() ?? key }

        var perHour: Double? {
            windows > 0 ? Double(aboveWindows) / Double(windows) * SnoreMetrics.windowsPerHour : nil
        }
        var boostPerHour: Double? {
            guard let w = boostWindows, w > 0, let a = boostAboveWindows else { return nil }
            return Double(a) / Double(w) * SnoreMetrics.windowsPerHour
        }
        var hitsPerHour: Double? {
            monitored > 0 ? Double(snoreHits) / (monitored / 3600) : nil
        }
    }

    /// 把已結束的紀錄依「晚」合併。沒有打鼾統計的舊紀錄不列入。由舊到新排序。
    static func nights(_ sessions: [SleepSession], threshold: Double,
                       calendar: Calendar = .current) -> [Night] {
        let finished = sessions.filter { $0.end != nil && !($0.snoreBlocks ?? []).isEmpty }
        let groups = Dictionary(grouping: finished) { nightKey(for: $0.start, calendar: calendar) }
        return groups.map { key, group in
            night(key: key, sessions: group.sorted { $0.start < $1.start }, threshold: threshold)
        }
        .sorted { $0.key < $1.key }
    }

    /// 某一筆紀錄所屬那一晚（含同晚的其他紀錄）
    static func night(containing session: SleepSession, in sessions: [SleepSession],
                      threshold: Double, calendar: Calendar = .current) -> Night? {
        let key = nightKey(for: session.start, calendar: calendar)
        return nights(sessions, threshold: threshold, calendar: calendar).first { $0.key == key }
    }

    static func night(key: Date, sessions: [SleepSession], threshold: Double) -> Night {
        let blocks = sessions.flatMap { $0.snoreBlocks ?? [] }
        let monitored = blocks.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        let windows = blocks.reduce(0) { $0 + $1.windows }
        let above = blocks.reduce(0) { $0 + SnoreMetrics.above($1.histogram, threshold: threshold) }

        let boosted = blocks.filter { $0.boostHistogram != nil }
        let boostWindows = boosted.isEmpty ? nil : boosted.reduce(0) { $0 + ($1.boostWindows ?? 0) }
        let boostAbove = boosted.isEmpty ? nil : boosted.reduce(0) {
            $0 + SnoreMetrics.above($1.boostHistogram ?? [], threshold: threshold)
        }

        // 每小時聲數：只算有統計的時段內、鬧鐘響之前的打鼾事件
        let hits = sessions.reduce(0) { total, s in
            total + s.events.filter { e in
                e.label == TrackedSound.snoring.rawValue && e.boostOnly != true
                    && (s.alarmFired.map { e.start < $0 } ?? true)
            }.reduce(0) { $0 + ($1.hits ?? 1) }
        }

        let tracked = blocks.filter { $0.foregroundWindows != nil }
        let trackedWindows = tracked.reduce(0) { $0 + $1.windows }
        let foreground = trackedWindows > 0
            ? Double(tracked.reduce(0) { $0 + ($1.foregroundWindows ?? 0) }) / Double(trackedWindows)
            : nil

        let expected = monitored / windowHop
        let coverage = expected > 0 ? Double(windows) / expected : 0
        let silent = blocks.filter { ($0.peakDB ?? 0) <= silentPeakDB }
            .reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }

        var reasons: [String] = []
        if monitored < minMonitored {
            reasons.append("監測不到 4 小時（\(Int(monitored / 60)) 分）")
        }
        if coverage < minCoverage {
            reasons.append("分析視窗只有應有的 \(Int(coverage * 100))%")
        }
        if monitored > 0, silent / monitored > maxSilentFraction {
            reasons.append("有 \(Int(silent / 60)) 分鐘完全靜音")
        }
        if let fg = foreground, fg > maxForegroundFraction {
            reasons.append("螢幕亮著 \(Int((fg * 100).rounded()))% 的時間（要鎖屏）")
        }
        if sessions.contains(where: { $0.notes?.othersPresent == true }) {
            reasons.append("有其他人在場")
        }
        if sessions.contains(where: { ($0.notes?.phonePosition).map { $0 != NightNotes.standardPosition } ?? false }) {
            reasons.append("手機不在固定位置")
        }
        let versions = Set(sessions.compactMap { $0.conditions?.detectorVersion })
        if versions.count > 1 {
            reasons.append("同一晚的偵測規則版本不同")
        }

        return Night(key: key, sessions: sessions, threshold: threshold, monitored: monitored,
                     windows: windows, aboveWindows: above,
                     boostWindows: boostWindows, boostAboveWindows: boostAbove,
                     snoreHits: hits, coverage: coverage, foregroundFraction: foreground,
                     invalidReasons: reasons)
    }

    /// 停止監測時寫進 log 的整晚合計（與詳細頁同一套計算）
    static func logLine(_ n: Night) -> String {
        let f = { (x: Double?) in x.map { String(format: "%.1f", $0) } ?? "—" }
        var s = "整晚合計（門檻 \(String(format: "%.2f", n.threshold))，\(n.sessions.count) 筆紀錄）：監測 \(Int(n.monitored / 60)) 分、視窗 \(n.windows)（覆蓋 \(Int(n.coverage * 100))%）、超標 \(n.aboveWindows)、每小時超標視窗 \(f(n.perHour))、每小時聲數 \(f(n.hitsPerHour))"
        if let b = n.boostPerHour { s += "、增益版每小時超標視窗 \(String(format: "%.1f", b))" }
        if let fg = n.foregroundFraction { s += "、前景 \(Int((fg * 100).rounded()))%" }
        s += n.isValid ? "，有效" : "，無效：" + n.invalidReasons.joined(separator: "；")
        return s
    }
}
