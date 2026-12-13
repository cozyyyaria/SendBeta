import XCTest
@testable import SendBeta

final class MoveLinksTests: XCTestCase {

    func testRoundTrip() {
        let links = [3: 4200, 7: 9100, 12: 15_000]
        let json = MoveLinks.toJSON(links)
        XCTAssertEqual(json, #"{"12":15000,"3":4200,"7":9100}"#)
        XCTAssertEqual(MoveLinks.fromJSON(json), links)
    }

    func testEmptyAndBadInput() {
        XCTAssertNil(MoveLinks.toJSON([:]))
        XCTAssertEqual(MoveLinks.fromJSON(nil), [:])
        XCTAssertEqual(MoveLinks.fromJSON("[1,2]"), [:])
        XCTAssertEqual(MoveLinks.fromJSON(#"{"x":1,"4":500}"#), [4: 500])
    }

    func testOnlyLinksToExistingMovesAreValid() {
        let marks = [
            RouteMark(id: 1, kind: .start, point: NormPoint(x: 0, y: 0), text: nil),
            RouteMark(id: 2, kind: .hand, point: NormPoint(x: 0, y: 0), text: nil),
            RouteMark(id: 3, kind: .foot, point: NormPoint(x: 0, y: 0), text: nil),
        ]
        XCTAssertEqual(MoveLinks.valid([1: 100, 2: 200, 3: 300, 9: 900], marks: marks), [2: 200, 3: 300])
    }
}
