import XCTest
@testable import SleepWatch

final class SmartAlarmTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }()

    private func date(_ day: Int, _ h: Int, _ m: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }

    private func epoch(at d: Date, moves: Int) -> MotionEpoch {
        MotionEpoch(start: d, duration: 30, activity: 1, peak: 1, moves: moves, samples: 300)
    }

    func testPlanBeforeMidnightTargetsNextMorning() throws {
        let plan = try XCTUnwrap(AlarmPlan.make(now: date(28, 23, 0), minutesOfDay: 7 * 60 + 30,
                                                windowMinutes: 30, calendar: cal))
        XCTAssertEqual(plan.target, date(29, 7, 30))
        XCTAssertEqual(plan.windowStart, date(29, 7, 0))
    }

    func testPlanAfterMidnightTargetsSameMorning() throws {
        let plan = try XCTUnwrap(AlarmPlan.make(now: date(29, 2, 33), minutesOfDay: 7 * 60 + 30,
                                                windowMinutes: 30, calendar: cal))
        XCTAssertEqual(plan.target, date(29, 7, 30))
    }

    private var plan: AlarmPlan {
        AlarmPlan(target: date(29, 7, 30), windowStart: date(29, 7, 0), monitorStart: date(29, 1, 0))
    }

    func testNoTriggerBeforeWindowEvenWithMovement() {
        let now = date(29, 6, 50)
        let recent = [epoch(at: now.addingTimeInterval(-60), moves: 10), epoch(at: now.addingTimeInterval(-30), moves: 10)]
        XCTAssertNil(SmartAlarm.decide(plan: plan, now: now, recent: recent))
    }

    func testTriggersOnMovementInWindow() {
        let now = date(29, 7, 10)
        let recent = [epoch(at: now.addingTimeInterval(-60), moves: 3), epoch(at: now.addingTimeInterval(-30), moves: 3)]
        XCTAssertNotNil(SmartAlarm.decide(plan: plan, now: now, recent: recent))
    }

    func testStillInWindowDoesNotTrigger() {
        let now = date(29, 7, 10)
        let recent = [epoch(at: now.addingTimeInterval(-60), moves: 0), epoch(at: now.addingTimeInterval(-30), moves: 1)]
        XCTAssertNil(SmartAlarm.decide(plan: plan, now: now, recent: recent))
    }

    func testStaleMovementIgnored() {
        let now = date(29, 7, 10)
        let recent = [epoch(at: now.addingTimeInterval(-600), moves: 20), epoch(at: now.addingTimeInterval(-570), moves: 20)]
        XCTAssertNil(SmartAlarm.decide(plan: plan, now: now, recent: recent))
    }

    func testForcedAtTarget() {
        XCTAssertEqual(SmartAlarm.decide(plan: plan, now: date(29, 7, 30), recent: []), "到達設定時間")
    }

    func testSettleTimeBlocksMovementRightAfterStart() {
        let p = AlarmPlan(target: date(29, 7, 30), windowStart: date(29, 7, 0), monitorStart: date(29, 7, 5))
        let now = date(29, 7, 10)
        let recent = [epoch(at: now.addingTimeInterval(-60), moves: 10), epoch(at: now.addingTimeInterval(-30), moves: 10)]
        XCTAssertNil(SmartAlarm.decide(plan: p, now: now, recent: recent))
    }

    // 備援通知：從最晚時間起每分鐘一則，共 10 則；取消時要清掉全部加上響鈴通知
    func testBackupNotificationsEveryMinuteFromTarget() {
        let target = date(29, 7, 30)
        let times = AlarmNotifier.backupTimes(target: target)
        XCTAssertEqual(times.count, 10)
        XCTAssertEqual(times.first, target)
        XCTAssertEqual(times.last, target.addingTimeInterval(9 * 60))
        for (a, b) in zip(times, times.dropFirst()) {
            XCTAssertEqual(b.timeIntervalSince(a), 60, accuracy: 0.001)
        }
    }

    func testBackupIDsAreUniqueAndIncludeRinging() {
        let ids = AlarmNotifier.allIDs
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(ids.count, AlarmNotifier.backupCount + 1)
        XCTAssertTrue(ids.contains(AlarmNotifier.id))   // 舊版只排這一則，升級後也要能取消
        XCTAssertTrue(ids.contains(AlarmNotifier.ringingID))
    }
}
