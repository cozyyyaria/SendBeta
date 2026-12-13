import XCTest
@testable import SendBeta

final class SessionsTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }()

    private func at(_ day: Int, _ hour: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 4, day: day, hour: hour))!
    }

    private func item(_ date: Date, gym: String, route: String, grade: String, sent: Bool, first: Bool = false) -> ClimbSession.Item {
        .init(date: date, gymKey: gym, gymName: gym, routeKey: route, grade: grade, sent: sent, firstSend: first)
    }

    func testGroupsByGymAndDayNewestFirst() {
        let items = [
            item(at(1, 18), gym: "Rock", route: "a", grade: "V3", sent: false),
            item(at(1, 19), gym: "Rock", route: "a", grade: "V3", sent: true, first: true),
            item(at(1, 20), gym: "Rock", route: "b", grade: "V5", sent: true, first: true),
            item(at(1, 21), gym: "Basecamp", route: "c", grade: "V2", sent: false), // same day, other gym
            item(at(3, 18), gym: "Rock", route: "a", grade: "V3", sent: true),     // repeat
        ]
        let sessions = ClimbSession.group(items, calendar: cal)
        XCTAssertEqual(sessions.count, 3)
        XCTAssertEqual(sessions[0].day, cal.startOfDay(for: at(3, 0)))
        XCTAssertEqual(sessions[0].newSends, 0)

        let rockDay1 = sessions.first { $0.gymKey == "Rock" && $0.attempts == 3 }!
        XCTAssertEqual(rockDay1.sends, 2)
        XCTAssertEqual(rockDay1.newSends, 2)
        XCTAssertEqual(rockDay1.routes, 2)
        XCTAssertEqual(rockDay1.hardestSend, "V5")
        XCTAssertEqual(rockDay1.summary, "3 attempts · 2 sends · best V5")
    }

    func testPyramidCountsRoutesAndFillsGaps() {
        let p = GradePyramid(routes: [
            (grade: "V1", sent: true, tried: true),
            (grade: "V1", sent: true, tried: true),
            (grade: "Blue", sent: true, tried: true),  // ≈V2
            (grade: "V4", sent: false, tried: true),
            (grade: "V9", sent: false, tried: false),  // never tried: not a project
        ])
        XCTAssertEqual(p.levels.map(\.v), [1, 2, 3, 4])
        XCTAssertEqual(p.levels.map(\.sent), [2, 1, 0, 0])
        XCTAssertEqual(p.levels.map(\.projects), [0, 0, 0, 1])
        XCTAssertEqual(p.maxCount, 2)
    }

    func testPyramidAdvice() {
        XCTAssertTrue(GradePyramid(routes: []).isEmpty)
        let narrow = GradePyramid(routes: [(grade: "V3", sent: true, tried: true), (grade: "V4", sent: true, tried: true)])
        XCTAssertTrue(narrow.advice.contains("V3"))
        let solid = GradePyramid(routes: [(grade: "V3", sent: true, tried: true), (grade: "V3", sent: true, tried: true),
                                          (grade: "V4", sent: true, tried: true)])
        XCTAssertTrue(solid.advice.contains("V5"))
    }
}
