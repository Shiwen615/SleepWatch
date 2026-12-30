import XCTest
@testable import SleepWatch

final class SnoreMetricsTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }()

    private func date(_ day: Int, _ h: Int, _ m: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }

    /// 一段完整覆蓋的 10 分鐘統計：800 個視窗，其中 `above` 個信心落在 0.40–0.45、`high` 個落在 0.70–0.75
    private func block(_ start: Date, above: Int = 0, high: Int = 0, peak: Double = -50) -> SnoreBlock {
        var h = SnoreMetrics.emptyHistogram()
        h[8] = above
        h[14] = high
        h[0] = 800 - above - high
        return SnoreBlock(start: start, end: start.addingTimeInterval(600), windows: 800,
                          histogram: h, peakDB: peak, rmsDB: -75)
    }

    private func session(_ start: Date, blocks: Int, above: Int = 0, high: Int = 0,
                         notes: NightNotes? = nil, peak: Double = -50) -> SleepSession {
        var s = SleepSession(start: start)
        s.snoreBlocks = (0..<blocks).map { block(start.addingTimeInterval(Double($0) * 600),
                                                 above: above, high: high, peak: peak) }
        s.end = start.addingTimeInterval(Double(blocks) * 600)
        s.notes = notes
        return s
    }

    func testBinsAndThresholdMatchConfidenceComparison() {
        XCTAssertEqual(SnoreMetrics.bin(for: 0), 0)
        XCTAssertEqual(SnoreMetrics.bin(for: 0.40), 8)
        XCTAssertEqual(SnoreMetrics.bin(for: 0.3999), 7)
        XCTAssertEqual(SnoreMetrics.bin(for: 1.0), 19)
        XCTAssertEqual(SnoreMetrics.thresholdBin(0.40), 8)
        XCTAssertEqual(SnoreMetrics.thresholdBin(0.50), 10)
        XCTAssertEqual(SnoreMetrics.thresholdBin(0.35), 7)
    }

    func testPerHourAndRecomputeWithOtherThreshold() throws {
        // 6 小時，每 10 分鐘 4 個 0.40 級、2 個 0.70 級
        let s = session(date(28, 23, 0), blocks: 36, above: 4, high: 2)
        let n40 = try XCTUnwrap(SnoreMetrics.nights([s], threshold: 0.40, calendar: cal).first)
        // 每 800 個視窗 6 個超標 → 每小時 4800 × 6/800 = 36
        XCTAssertEqual(try XCTUnwrap(n40.perHour), 36, accuracy: 0.001)
        XCTAssertEqual(n40.coverage, 1, accuracy: 0.001)
        XCTAssertTrue(n40.isValid, "\(n40.invalidReasons)")
        let n50 = try XCTUnwrap(SnoreMetrics.nights([s], threshold: 0.50, calendar: cal).first)
        XCTAssertEqual(try XCTUnwrap(n50.perHour), 12, accuracy: 0.001)
    }

    func testSessionsOfSameNightAreMerged() throws {
        let a = session(date(28, 23, 0), blocks: 18)          // 23:00–02:00
        let b = session(date(29, 2, 30), blocks: 18)          // 02:30–05:30，中斷後重開
        let next = session(date(29, 23, 0), blocks: 30)       // 隔天晚上
        let nights = SnoreMetrics.nights([b, next, a], threshold: 0.4, calendar: cal)
        XCTAssertEqual(nights.count, 2)
        XCTAssertEqual(nights[0].sessions.map(\.id), [a.id, b.id])
        XCTAssertEqual(nights[0].monitored, 36 * 600, accuracy: 0.1)
        XCTAssertTrue(nights[0].isValid, "\(nights[0].invalidReasons)")
        XCTAssertEqual(SnoreMetrics.nightKey(for: date(29, 2, 30), calendar: cal), date(28, 12, 0))
        XCTAssertEqual(SnoreMetrics.nightKey(for: date(28, 23, 0), calendar: cal), date(28, 12, 0))
    }

    func testInvalidNightReasons() throws {
        let short = session(date(28, 23, 0), blocks: 12)
        XCTAssertFalse(try XCTUnwrap(SnoreMetrics.nights([short], threshold: 0.4, calendar: cal).first).isValid)

        let others = session(date(28, 23, 0), blocks: 36, notes: NightNotes(othersPresent: true))
        let n = try XCTUnwrap(SnoreMetrics.nights([others], threshold: 0.4, calendar: cal).first)
        XCTAssertEqual(n.invalidReasons, ["有其他人在場"])

        let silent = session(date(28, 23, 0), blocks: 36, peak: -120)
        let ns = try XCTUnwrap(SnoreMetrics.nights([silent], threshold: 0.4, calendar: cal).first)
        XCTAssertTrue(ns.invalidReasons.contains { $0.contains("靜音") })

        var gaps = session(date(28, 23, 0), blocks: 36)
        gaps.snoreBlocks = gaps.snoreBlocks?.map { var b = $0; b.windows = 600; return b }
        let ng = try XCTUnwrap(SnoreMetrics.nights([gaps], threshold: 0.4, calendar: cal).first)
        XCTAssertTrue(ng.invalidReasons.contains { $0.contains("分析視窗") })
    }

    func testHitsAfterAlarmAndBoostOnlyAreNotCounted() throws {
        var s = session(date(28, 23, 0), blocks: 36)
        let alarm = date(29, 4, 30)
        s.alarmFired = alarm
        s.events = [
            SoundEvent(label: "snoring", start: date(29, 1, 0), end: date(29, 1, 1), peakConfidence: 0.6, hits: 10),
            SoundEvent(label: "snoring", start: date(29, 2, 0), end: date(29, 2, 1), peakConfidence: 0.6, hits: 5, boostOnly: true),
            SoundEvent(label: "snoring", start: date(29, 4, 40), end: date(29, 4, 41), peakConfidence: 0.6, hits: 7),
            SoundEvent(label: "cough", start: date(29, 3, 0), end: date(29, 3, 1), peakConfidence: 0.7, hits: 1),
        ]
        let n = try XCTUnwrap(SnoreMetrics.nights([s], threshold: 0.4, calendar: cal).first)
        XCTAssertEqual(n.snoreHits, 10)
        XCTAssertEqual(try XCTUnwrap(n.hitsPerHour), 10.0 / 6, accuracy: 0.001)
    }

    func testForegroundFractionIgnoresBlocksWithoutTheField() throws {
        var s = session(date(28, 23, 0), blocks: 4)
        s.snoreBlocks?[0].foregroundWindows = 800       // 整段螢幕亮著
        s.snoreBlocks?[1].foregroundWindows = 200
        s.snoreBlocks?[2].foregroundWindows = 0
        // 第 4 段是舊版存的（nil），不列入分母
        let n = try XCTUnwrap(SnoreMetrics.nights([s], threshold: 0.4, calendar: cal).first)
        XCTAssertEqual(try XCTUnwrap(n.foregroundFraction), 1000.0 / 2400, accuracy: 0.001)
        XCTAssertTrue(SnoreMetrics.logLine(n).contains("前景 42%"))
        XCTAssertTrue(n.invalidReasons.contains { $0.hasPrefix("螢幕亮著 42%") }, "\(n.invalidReasons)")

        let old = session(date(29, 23, 0), blocks: 4)
        let m = try XCTUnwrap(SnoreMetrics.nights([old], threshold: 0.4, calendar: cal).first)
        XCTAssertNil(m.foregroundFraction)
        XCTAssertFalse(m.invalidReasons.contains { $0.hasPrefix("螢幕亮著") })

        // 鎖屏的一晚：只有睡前與起床幾分鐘在前景，仍有效
        var locked = session(date(30, 23, 0), blocks: 36)
        for i in locked.snoreBlocks!.indices { locked.snoreBlocks![i].foregroundWindows = 0 }
        locked.snoreBlocks![0].foregroundWindows = 400
        let l = try XCTUnwrap(SnoreMetrics.nights([locked], threshold: 0.4, calendar: cal).first)
        XCTAssertTrue(l.isValid, "\(l.invalidReasons)")
    }

    func testOldSessionsWithoutBlocksAreSkipped() {
        var old = SleepSession(start: date(20, 23, 0))
        old.end = date(21, 7, 0)
        XCTAssertTrue(SnoreMetrics.nights([old], threshold: 0.4, calendar: cal).isEmpty)
    }
}
