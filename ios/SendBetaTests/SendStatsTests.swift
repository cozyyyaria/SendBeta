import XCTest
@testable import SendBeta

final class SendStatsTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }()

    private func day(_ d: Int, _ hour: Int = 18) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 3, day: d, hour: hour))!
    }

    func testNoAttempts() {
        let s = SendStats(log: [], calendar: cal)
        XCTAssertEqual(s.attempts, 0)
        XCTAssertFalse(s.isSent)
        XCTAssertNil(s.shortLabel)
    }

    func testFlash() {
        let s = SendStats(log: [(day(1), true), (day(3), true)], calendar: cal)
        XCTAssertTrue(s.isFlash)
        XCTAssertEqual(s.sentOnAttempt, 1)
        XCTAssertEqual(s.shortLabel, "⚡ Flash")
    }

    func testSentOnSeventhAttemptOverThreeSessionsInAnyOrder() {
        let log: [(date: Date, sent: Bool)] = [
            (day(8, 19), true),   // the send
            (day(1, 18), false), (day(1, 19), false),
            (day(5, 18), false), (day(5, 19), false), (day(5, 20), false),
            (day(8, 18), false),
            (day(9), true),       // a repeat, after the send: not counted
        ]
        let s = SendStats(log: log, calendar: cal)
        XCTAssertEqual(s.sentOnAttempt, 7)
        XCTAssertEqual(s.attempts, 7)
        XCTAssertEqual(s.sessions, 3)
        XCTAssertFalse(s.isFlash)
        XCTAssertEqual(s.headline, "Sent on attempt 7 · 3 sessions")
    }

    func testStillProjecting() {
        let s = SendStats(log: [(day(1), false), (day(2), false), (day(2, 20), false)], calendar: cal)
        XCTAssertNil(s.sentOnAttempt)
        XCTAssertEqual(s.headline, "3 attempts · 2 sessions so far")
        XCTAssertEqual(s.shortLabel, "3 tries")
    }
}
