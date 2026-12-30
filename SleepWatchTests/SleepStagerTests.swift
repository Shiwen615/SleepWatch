import XCTest
@testable import SleepWatch

final class SleepStagerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// moves 依序給每個 30 秒 epoch
    private func session(_ moves: [Int], events: [SoundEvent] = []) -> SleepSession {
        var s = SleepSession(start: t0)
        s.motion = moves.enumerated().map { i, m in
            MotionEpoch(start: t0.addingTimeInterval(Double(i) * 30), duration: 30,
                        activity: m == 0 ? 1.0 : 3.0, peak: m == 0 ? 2 : 20, moves: m, samples: 300)
        }
        s.end = t0.addingTimeInterval(Double(moves.count) * 30)
        s.events = events
        return s
    }

    /// 20 分鐘清醒 → 3 小時靜止 → 10 分鐘清醒
    func testTypicalNight() throws {
        let moves = Array(repeating: 12, count: 40) + Array(repeating: 0, count: 360) + Array(repeating: 12, count: 20)
        let sum = try XCTUnwrap(SleepStager.summarize(session(moves)))
        XCTAssertEqual(sum.sleepOnset, t0.addingTimeInterval(40 * 30))
        XCTAssertEqual(sum.wakeTime, t0.addingTimeInterval(400 * 30))
        XCTAssertEqual(sum.totalSleep, 360 * 30, accuracy: 1)
        XCTAssertEqual(sum.time[.quiet] ?? 0, 360 * 30, accuracy: 1)
        XCTAssertEqual(sum.time[.awake] ?? 0, 60 * 30, accuracy: 1)
    }

    /// 有動作但不到清醒的 epoch 單獨標成「有動作」，仍算進總睡眠
    func testMovingEpochsAreNotQuiet() throws {
        var moves = Array(repeating: 0, count: 200)
        for i in [60, 61, 120] { moves[i] = 3 }
        let sum = try XCTUnwrap(SleepStager.summarize(session(moves)))
        XCTAssertEqual(sum.time[.moving] ?? 0, 3 * 30, accuracy: 1)
        XCTAssertEqual(sum.time[.quiet] ?? 0, 197 * 30, accuracy: 1)
        XCTAssertEqual(sum.totalSleep, 200 * 30, accuracy: 1)
    }

    /// 第二晚的情況：入睡前 10 分鐘一直小動（每 30 秒 4 下，都不到清醒），不能算已入睡
    func testRestlessStartDelaysOnset() throws {
        let moves = Array(repeating: 4, count: 20) + Array(repeating: 0, count: 300)
        let sum = try XCTUnwrap(SleepStager.summarize(session(moves)))
        let onset = try XCTUnwrap(sum.sleepOnset)
        // 之後 10 分鐘的動作總數 ≤ 10 才算入睡，最早只能在小動期的最後 1 分鐘
        XCTAssertGreaterThanOrEqual(onset, t0.addingTimeInterval(18 * 30))
        XCTAssertLessThanOrEqual(onset, t0.addingTimeInterval(20 * 30))
    }

    /// 睡眠中間清醒 5 分鐘：標成清醒，不算進總睡眠
    func testMidNightAwakeIsNotSleep() throws {
        let moves = Array(repeating: 0, count: 120) + Array(repeating: 15, count: 10) + Array(repeating: 0, count: 120)
        let sum = try XCTUnwrap(SleepStager.summarize(session(moves)))
        XCTAssertEqual(sum.time[.awake] ?? 0, 10 * 30, accuracy: 1)
        XCTAssertEqual(sum.totalSleep, 240 * 30, accuracy: 1)
    }

    /// 不宣稱睡眠深淺：狀態名稱裡沒有「眠」
    func testStageNamesMakeNoDepthClaim() {
        XCTAssertEqual(SleepStage.allCases.map(\.displayName), ["清醒", "有動作", "安靜"])
        XCTAssertFalse(SleepStage.allCases.contains { $0.displayName.contains("眠") })
    }

    /// 說話事件期間算清醒
    func testSpeechMarksAwake() throws {
        let moves = Array(repeating: 0, count: 200)
        let talk = SoundEvent(label: "speech", start: t0.addingTimeInterval(100 * 30),
                              end: t0.addingTimeInterval(110 * 30), peakConfidence: 0.9)
        let quiet = try XCTUnwrap(SleepStager.summarize(session(moves)))
        let withTalk = try XCTUnwrap(SleepStager.summarize(session(moves, events: [talk])))
        XCTAssertLessThan(withTalk.totalSleep, quiet.totalSleep)
    }

    func testTooFewEpochsReturnsNil() {
        XCTAssertNil(SleepStager.summarize(session([0, 0, 0])))
    }

    /// 整晚動個不停：沒有入睡
    func testRestlessNightHasNoSleep() throws {
        let sum = try XCTUnwrap(SleepStager.summarize(session(Array(repeating: 20, count: 100))))
        XCTAssertNil(sum.sleepOnset)
        XCTAssertEqual(sum.totalSleep, 0)
    }
}
