import Foundation

/// 體動三態（粗估）。只靠手機在床墊上的體動 + 說話事件判斷，不代表睡眠深淺：
/// 手機做不到這件事（docs/research.md 第 3 節）。
enum SleepStage: Int, CaseIterable, Codable {
    /// 動作多或在說話；入睡前與起床後也算
    case awake = 0
    /// 這 30 秒有動作，但不到清醒
    case moving = 1
    /// 這 30 秒沒有動作
    case quiet = 2

    var displayName: String {
        switch self {
        case .awake: return "清醒"
        case .moving: return "有動作"
        case .quiet: return "安靜"
        }
    }
}

/// 連續相同狀態的一段時間
struct StageSegment: Hashable {
    var stage: SleepStage
    var start: Date
    var end: Date
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct SleepSummary {
    var segments: [StageSegment]
    /// 入睡時間（粗估）
    var sleepOnset: Date?
    /// 最後醒來時間（粗估）
    var wakeTime: Date?
    var inBed: TimeInterval
    /// 入睡到起床之間「安靜＋有動作」的時間。躺著不動的清醒也會算進來，所以是粗估
    var totalSleep: TimeInterval
    var time: [SleepStage: TimeInterval]
}

/// 純函式分期，參數都在這裡，方便日後依實測調整。
/// 不提供睡眠效率與中途醒來次數：手機放床上量不準（docs/research.md 第 3 節）。
enum SleepStager {
    /// 單一 epoch 動作數達到這個值就算清醒
    static let awakeMoves = 10
    /// 加權視窗分數達到這個值就算清醒
    static let awakeScore = 12.0
    /// 入睡判定：之後至少連續這麼多 epoch 不是清醒（20 = 10 分鐘）……
    static let onsetEpochs = 20
    /// ……而且這段時間的動作總數不超過這個值。
    /// 第二晚入睡前 10 分鐘有 86 個動作，每個 epoch 都不到清醒，舊規則因此判得太早
    static let onsetMaxMoves = 10
    /// 說話事件視為清醒
    static let awakeLabels: Set<String> = ["speech"]

    /// 加權視窗（中心為目前 epoch，前後各 4 個）
    private static let weights: [Double] = [0.04, 0.06, 0.1, 0.2, 1.0, 0.2, 0.1, 0.06, 0.04]

    static func summarize(_ session: SleepSession) -> SleepSummary? {
        guard let motion = session.motion, motion.count >= 4 else { return nil }
        let epochs = motion.sorted { $0.start < $1.start }
        var stages = epochs.indices.map { classify(epochs, at: $0) }

        // 說話事件期間視為清醒
        for (i, e) in epochs.enumerated() {
            let end = e.start.addingTimeInterval(e.duration)
            if session.events.contains(where: { awakeLabels.contains($0.label) && $0.start < end && $0.end >= e.start }) {
                stages[i] = .awake
            }
        }

        // 入睡前、最後醒來後都算清醒
        var asleep: (onset: Int, last: Int)?
        if let onset = firstSustainedSleep(stages, moves: epochs.map(\.moves)),
           let last = stages.lastIndex(where: { $0 != .awake }), onset <= last {
            asleep = (onset, last)
            for i in 0..<onset { stages[i] = .awake }
            for i in (last + 1)..<stages.count { stages[i] = .awake }
        } else {
            stages = stages.map { _ in .awake }
        }

        let segments = makeSegments(epochs, stages)
        var time: [SleepStage: TimeInterval] = [:]
        for s in segments { time[s.stage, default: 0] += s.duration }
        let total = (time[.moving] ?? 0) + (time[.quiet] ?? 0)

        let inBedEnd = session.end ?? epochs.last.map { $0.start.addingTimeInterval($0.duration) } ?? session.start
        return SleepSummary(
            segments: segments,
            sleepOnset: asleep.map { epochs[$0.onset].start },
            wakeTime: asleep.map { epochs[$0.last].start.addingTimeInterval(epochs[$0.last].duration) },
            inBed: inBedEnd.timeIntervalSince(session.start),
            totalSleep: total,
            time: time)
    }

    /// 只看這 30 秒的動作數，清醒另外參考前後的加權分數
    static func classify(_ epochs: [MotionEpoch], at i: Int) -> SleepStage {
        let center = weights.count / 2
        var score = 0.0
        for (k, w) in weights.enumerated() {
            let j = i + k - center
            guard epochs.indices.contains(j) else { continue }
            score += w * Double(epochs[j].moves)
        }
        if epochs[i].moves >= awakeMoves || score >= awakeScore { return .awake }
        return epochs[i].moves > 0 ? .moving : .quiet
    }

    /// 第一個「之後 10 分鐘都不是清醒、動作也很少」的 epoch
    static func firstSustainedSleep(_ s: [SleepStage], moves: [Int]) -> Int? {
        guard s.count >= onsetEpochs else {
            // 整晚太短：退而求其次，取第一個非清醒
            return s.firstIndex(where: { $0 != .awake })
        }
        for i in 0...(s.count - onsetEpochs) {
            let range = i..<(i + onsetEpochs)
            if range.allSatisfy({ s[$0] != .awake }),
               range.reduce(0, { $0 + moves[$1] }) <= onsetMaxMoves {
                return i
            }
        }
        return nil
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
