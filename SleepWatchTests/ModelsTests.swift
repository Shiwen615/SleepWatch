import XCTest
@testable import SleepWatch

final class ModelsTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }

    /// 早期版本存的 JSON（沒有 hits、motion、鬧鐘、條件、當晚紀錄）仍要讀得出來
    func testDecodesOldSessionWithoutNewFields() throws {
        let json = """
        [{"id":"6F1C2D3E-0000-4000-8000-000000000001","start":"2026-12-24T19:30:00Z",
          "end":"2026-12-24T23:30:00Z",
          "events":[{"id":"6F1C2D3E-0000-4000-8000-000000000002","label":"snoring",
                     "start":"2026-12-24T20:00:00Z","end":"2026-12-24T20:00:05Z","peakConfidence":0.55}]}]
        """
        let sessions = try decoder().decode([SleepSession].self, from: Data(json.utf8))
        XCTAssertEqual(sessions.count, 1)
        XCTAssertNil(sessions[0].conditions)
        XCTAssertNil(sessions[0].notes)
        XCTAssertNil(sessions[0].events[0].hits)
    }

    func testConditionsAndNotesRoundTrip() throws {
        var s = SleepSession(start: Date(timeIntervalSince1970: 1_800_000_000))
        s.conditions = NightConditions(detectorVersion: Detector.version, thresholds: ["snoring": 0.4],
                                       boostCompare: true, osVersion: "26.5.2", micInput: "iPhone 麥克風(MicrophoneBuiltIn)",
                                       appVersion: "1.0", buildRun: "16", buildCommit: "abc1234")
        s.notes = NightNotes(othersPresent: true, tired: true, note: "測試", rating: 7)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let back = try decoder().decode(SleepSession.self, from: enc.encode(s))
        XCTAssertEqual(back, s)
        XCTAssertEqual(back.notes?.phonePosition, NightNotes.standardPosition)
    }

    func testSnoringDefaultThresholdIsPilotValue() {
        XCTAssertEqual(TrackedSound.snoring.defaultThreshold, 0.40, accuracy: 0.0001)
    }
}
