import XCTest
@testable import SendBeta

final class GymHoursTests: XCTestCase {
    private let weekday = (6.0, 23.0)
    private let weekend = (9.0, 22.0)

    private func hours(_ day: Int, _ overrides: String = "") -> (open: Double, close: Double) {
        Gym.hours(weekday: day, overrides: overrides, weekdayHours: weekday, weekendHours: weekend)
    }

    func testWeekdayAndWeekendDefaults() {
        // Calendar weekdays: 1 = Sunday, 7 = Saturday
        XCTAssertEqual(hours(1).open, 9); XCTAssertEqual(hours(1).close, 22)
        XCTAssertEqual(hours(7).open, 9)
        for day in 2...6 { XCTAssertEqual(hours(day).open, 6); XCTAssertEqual(hours(day).close, 23) }
    }

    func testDayOverrideWins() {
        let h = hours(6, "6:10-21.5")
        XCTAssertEqual(h.open, 10); XCTAssertEqual(h.close, 21.5)
        XCTAssertEqual(hours(5, "6:10-21.5").open, 6, "other days keep their defaults")
    }

    func testMultipleOverridesAndWhitespace() {
        let o = "1: 11 - 18;6:10-21"
        XCTAssertEqual(hours(1, o).open, 11); XCTAssertEqual(hours(1, o).close, 18)
        XCTAssertEqual(hours(6, o).close, 21)
    }

    func testMalformedOverridesAreIgnored() {
        XCTAssertEqual(hours(2, "2:abc").open, 6)
        XCTAssertEqual(hours(2, "2:10").open, 6)
        XCTAssertEqual(hours(2, ";;garbage;").open, 6)
    }
}
