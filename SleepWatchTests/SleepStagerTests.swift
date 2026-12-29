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
        XCTAssertGreaterThan(sum.time[.deep] ?? 0, 2.5 * 3600)
        XCTAssertEqual(sum.awakenings, 0)
        XCTAssertEqual(sum.efficiency, 360.0 / 420.0, accuracy: 0.01)
    }

    /// 睡眠中間清醒 5 分鐘要算一次中途醒來
    func testMidNightAwakening() throws {
        let moves = Array(repeating: 0, count: 120) + Array(repeating: 15, count: 10) + Array(repeating: 0, count: 120)
        let sum = try XCTUnwrap(SleepStager.summarize(session(moves)))
        XCTAssertEqual(sum.awakenings, 1)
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
