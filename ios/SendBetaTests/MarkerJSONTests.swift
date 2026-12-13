import XCTest
@testable import SendBeta

final class MarkerJSONTests: XCTestCase {

    func testBetaMarkersRoundTrip() {
        let markers = [
            BetaMarker(id: 1, type: .start, point: NormPoint(x: 0.1, y: 0.9), timeMs: 0, text: nil),
            BetaMarker(id: 2, type: .crux, point: NormPoint(x: 0.5, y: 0.4), timeMs: 4200, text: nil),
            BetaMarker(id: 3, type: .note, point: NormPoint(x: 0.7, y: 0.2), timeMs: 6100, text: "Drop knee, \"quiet\" feet ✨"),
        ]
        XCTAssertEqual(BetaMarker.fromJSON(BetaMarker.toJSON(markers)), markers)
    }

    func testEmptyAndInvalidBetaJSON() {
        XCTAssertNil(BetaMarker.toJSON([]))
        XCTAssertEqual(BetaMarker.fromJSON(nil), [])
        XCTAssertEqual(BetaMarker.fromJSON(""), [])
        XCTAssertEqual(BetaMarker.fromJSON("not json"), [])
    }

    func testReadsAndroidFormatAndSkipsUnknownTypes() {
        // Older Android files may have no id/t; unknown types are dropped instead of failing the whole list.
        let json = #"[{"type":"TOP","x":0.5,"y":0.1},{"type":"LASER","x":0,"y":0},{"id":9,"type":"REST","x":0.2,"y":0.3,"t":1500}]"#
        let markers = BetaMarker.fromJSON(json)
        XCTAssertEqual(markers.map(\.type), [.top, .rest])
        XCTAssertEqual(markers[0].id, 0)
        XCTAssertEqual(markers[0].timeMs, 0)
        XCTAssertEqual(markers[1].id, 9)
        XCTAssertEqual(markers[1].timeMs, 1500)
    }

    func testRouteMarksRoundTrip() {
        let marks = [
            RouteMark(id: 1, kind: .start, point: NormPoint(x: 0.2, y: 0.9), text: nil),
            RouteMark(id: 2, kind: .hand, point: NormPoint(x: 0.3, y: 0.7), text: nil),
            RouteMark(id: 3, kind: .foot, point: NormPoint(x: 0.35, y: 0.85), text: nil),
            RouteMark(id: 4, kind: .note, point: NormPoint(x: 0.6, y: 0.5), text: "Match here"),
        ]
        XCTAssertEqual(RouteMarks.fromJSON(RouteMarks.toJSON(marks)), marks)
        XCTAssertNil(RouteMarks.toJSON([]))
        XCTAssertEqual(RouteMarks.fromJSON("{}"), [])
    }

    func testMoveNumbersCountOnlyHandsAndFeet() {
        let marks = [
            RouteMark(id: 10, kind: .start, point: NormPoint(x: 0, y: 0), text: nil),
            RouteMark(id: 11, kind: .hand, point: NormPoint(x: 0, y: 0), text: nil),
            RouteMark(id: 12, kind: .note, point: NormPoint(x: 0, y: 0), text: "x"),
            RouteMark(id: 13, kind: .foot, point: NormPoint(x: 0, y: 0), text: nil),
        ]
        XCTAssertEqual(RouteMarks.moveNumbers(marks), [11: 1, 13: 2])
    }
}
