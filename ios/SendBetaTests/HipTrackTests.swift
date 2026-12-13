import XCTest
@testable import SendBeta

final class HipTrackTests: XCTestCase {
    private let track = HipTrack(samples: [
        .init(timeMs: 200, point: NormPoint(x: 0.5, y: 0.4)),
        .init(timeMs: 0, point: NormPoint(x: 0.5, y: 0.8)),   // out of order on purpose
        .init(timeMs: 100, point: NormPoint(x: 0.5, y: 0.6)),
    ])

    func testSamplesAreSortedAndInterpolated() {
        XCTAssertEqual(track.samples.map(\.timeMs), [0, 100, 200])
        XCTAssertEqual(track.position(at: 50)!.y, 0.7, accuracy: 1e-9)
        XCTAssertEqual(track.position(at: 200)!.y, 0.4, accuracy: 1e-9)
        XCTAssertNil(track.position(at: -1))
        XCTAssertNil(track.position(at: 201))
    }

    func testShiftLinesUpOnStart() {
        let shifted = track.shifted(by: 100)
        XCTAssertEqual(shifted.samples.map(\.timeMs), [0, 100])
        XCTAssertEqual(shifted.position(at: 0)!.y, 0.6, accuracy: 1e-9)
    }

    func testJSONRoundTripKeepsThreeDecimals() {
        let json = track.toJSON()
        XCTAssertEqual(json, "[[0,0.500,0.800],[100,0.500,0.600],[200,0.500,0.400]]")
        XCTAssertEqual(HipTrack.fromJSON(json), track)
        XCTAssertNil(HipTrack.fromJSON(nil))
        XCTAssertNil(HipTrack.fromJSON("[]"))
        XCTAssertNil(HipTrack(samples: []).toJSON())
    }
}
