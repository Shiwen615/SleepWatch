import Foundation

/// 睡眠階段（估計值）。只靠手機在床墊上的體動 + 聲音事件做啟發式判斷，不是醫療等級的分期。
enum SleepStage: Int, CaseIterable, Codable {
    case awake = 0, light = 1, deep = 2

    var displayName: String {
        switch self {
        case .awake: return "清醒"
        case .light: return "淺眠"
        case .deep: return "深眠"
        }
    }
}

/// 連續相同階段的一段時間
struct StageSegment: Hashable {
    var stage: SleepStage
    var start: Date
    var end: Date
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct SleepSummary {
    var segments: [StageSegment]
    /// 入睡時間（第一段持續 ≥ 10 分鐘的睡眠開始）
    var sleepOnset: Date?
    /// 最後醒來時間
    var wakeTime: Date?
    var inBed: TimeInterval
    var totalSleep: TimeInterval
    var time: [SleepStage: TimeInterval]
    /// 入睡後醒來（清醒 ≥ 1 分鐘）的次數
    var awakenings: Int
    var efficiency: Double { inBed > 0 ? totalSleep / inBed : 0 }
}

/// 純函式分期，參數都在這裡，方便日後依實測調整。
enum SleepStager {
    /// 單一 epoch 動作數達到這個值就算清醒
    static let awakeMoves = 10
    /// 加權視窗分數達到這個值就算清醒
    static let awakeScore = 12.0
    /// 前後各幾個 epoch 完全沒有動作才算深眠（10 = 前後各 5 分鐘）
    static let deepQuietEpochs = 10
    /// 深眠時活動量不能超過「整晚基準（第 20 百分位）」的倍數
    static let deepActivityFactor = 1.3
    /// 入睡判定：之後至少連續這麼多 epoch 非清醒（20 = 10 分鐘）
    static let onsetEpochs = 20
    /// 說話事件視為清醒
    static let awakeLabels: Set<String> = ["speech"]

    /// 加權視窗（中心為目前 epoch，前後各 4 個）
    private static let weights: [Double] = [0.04, 0.06, 0.1, 0.2, 1.0, 0.2, 0.1, 0.06, 0.04]

    static func summarize(_ session: SleepSession) -> SleepSummary? {
        guard let motion = session.motion, motion.count >= 4 else { return nil }
        let epochs = motion.sorted { $0.start < $1.start }
        let base = baseline(epochs)
        var stages = epochs.indices.map { classify(epochs, at: $0, baseline: base) }

        // 說話事件期間視為清醒
        for (i, e) in epochs.enumerated() {
            let end = e.start.addingTimeInterval(e.duration)
            if session.events.contains(where: { awakeLabels.contains($0.label) && $0.start < end && $0.end >= e.start }) {
                stages[i] = .awake
            }
        }

        stages = smooth(stages)

        // 入睡前、最後醒來後都算清醒
        let onsetIndex = firstSustainedSleep(stages)
        let lastSleepIndex = stages.lastIndex(where: { $0 != .awake })
        if let onset = onsetIndex, let last = lastSleepIndex, onset <= last {
            for i in 0..<onset { stages[i] = .awake }
            for i in (last + 1)..<stages.count { stages[i] = .awake }
        } else {
            stages = stages.map { _ in .awake }
        }

        let segments = makeSegments(epochs, stages)
        var time: [SleepStage: TimeInterval] = [:]
        for s in segments { time[s.stage, default: 0] += s.duration }
        let total = (time[.light] ?? 0) + (time[.deep] ?? 0)

        var awakenings = 0
        if let onset = onsetIndex, let last = lastSleepIndex, onset <= last {
            let mid = segments.filter {
                $0.stage == .awake && $0.start > epochs[onset].start && $0.start < epochs[last].start && $0.duration >= 60
            }
            awakenings = mid.count
        }

        let inBedEnd = session.end ?? epochs.last.map { $0.start.addingTimeInterval($0.duration) } ?? session.start
        return SleepSummary(
            segments: segments,
            sleepOnset: onsetIndex.map { epochs[$0].start },
            wakeTime: lastSleepIndex.map { epochs[$0].start.addingTimeInterval(epochs[$0].duration) },
            inBed: inBedEnd.timeIntervalSince(session.start),
            totalSleep: total,
            time: time,
            awakenings: awakenings)
    }

    /// 整晚活動量的第 20 百分位，當作「靜止」基準（感測器雜訊因手機與床墊而異）
    static func baseline(_ epochs: [MotionEpoch]) -> Double {
        let sorted = epochs.map(\.activity).sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[min(sorted.count - 1, sorted.count / 5)]
    }

    static func classify(_ epochs: [MotionEpoch], at i: Int, baseline: Double) -> SleepStage {
        let center = weights.count / 2
        var score = 0.0
        for (k, w) in weights.enumerated() {
            let j = i + k - center
            guard epochs.indices.contains(j) else { continue }
            score += w * Double(epochs[j].moves)
        }
        if epochs[i].moves >= awakeMoves || score >= awakeScore { return .awake }

        let lo = max(0, i - deepQuietEpochs)
        let hi = min(epochs.count - 1, i + deepQuietEpochs)
        let quiet = epochs[lo...hi].allSatisfy { $0.moves == 0 }
        if quiet && epochs[i].activity <= baseline * deepActivityFactor { return .deep }
        return .light
    }

    /// 移除只出現一個 epoch 的階段跳動
    static func smooth(_ s: [SleepStage]) -> [SleepStage] {
        guard s.count >= 3 else { return s }
        var out = s
        for i in 1..<(s.count - 1) where s[i - 1] == s[i + 1] && s[i] != s[i - 1] {
            // 清醒保留（短暫醒來是真的），只平滑淺眠/深眠之間的跳動
            if s[i] != .awake { out[i] = s[i - 1] }
        }
        return out
    }

    static func firstSustainedSleep(_ s: [SleepStage]) -> Int? {
        var run = 0
        for (i, st) in s.enumerated() {
            run = st == .awake ? 0 : run + 1
            if run >= onsetEpochs { return i - run + 1 }
        }
        // 整晚太短：退而求其次，取第一個非清醒
        return s.count < onsetEpochs ? s.firstIndex(where: { $0 != .awake }) : nil
    }

    static func makeSegments(_ epochs: [MotionEpoch], _ stages: [SleepStage]) -> [StageSegment] {
        var out: [StageSegment] = []
        for (e, st) in zip(epochs, stages) {
            let end = e.start.addingTimeInterval(e.duration)
            if var last = out.last, last.stage == st, e.start.timeIntervalSince(last.end) < 90 {
                last.end = end
                out[out.count - 1] = last
            } else {
                out.append(StageSegment(stage: st, start: e.start, end: end))
            }
        }
        return out
    }
}
