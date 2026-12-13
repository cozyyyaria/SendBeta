import XCTest
@testable import SendBeta

final class ClipInsightsTests: XCTestCase {

    /// Frames every 100 ms with the hips at the given heights (y grows downwards).
    private func frames(_ hipYs: [Double], handOffset: Double = 0.25) -> [PoseFrame] {
        hipYs.enumerated().map { i, y in
            PoseFrame(timeMs: i * 100, landmarks: [
                .leftHip: NormPoint(x: 0.45, y: y), .rightHip: NormPoint(x: 0.55, y: y),
                .leftWrist: NormPoint(x: 0.5, y: max(y - handOffset, 0)),
            ])
        }
    }

    func testNoFramesMeansNoInsights() {
        XCTAssertNil(ClipInsights(frames: [], sampledFrames: 20))
    }

    func testSteadyClimbHasNoFall() {
        let ys = stride(from: 0.9, through: 0.4, by: -0.01).map { $0 }
        let i = ClipInsights(frames: frames(ys), sampledFrames: ys.count)!
        XCTAssertNil(i.fallTimeMs)
        XCTAssertEqual(i.hipRise, 0.5, accuracy: 0.011)
        XCTAssertEqual(i.highPoint, 1 - (0.4 - 0.25), accuracy: 0.011)
        XCTAssertEqual(i.coverage, 1, accuracy: 1e-9)
    }

    func testSuddenDropIsAFall() {
        // Climb up for 1 s, then drop 0.3 of the frame in 300 ms
        let ys = [0.8, 0.75, 0.7, 0.65, 0.6, 0.55, 0.5, 0.45, 0.42, 0.4, 0.5, 0.6, 0.7, 0.72]
        let i = ClipInsights(frames: frames(ys), sampledFrames: ys.count)!
        XCTAssertEqual(i.fallTimeMs, 900)
        XCTAssertEqual(i.fallPoint?.y ?? 0, 0.4, accuracy: 1e-9)
        // High point is measured before the fall
        XCTAssertEqual(i.hipRise, 0.4, accuracy: 1e-9)
    }

    func testSlowDownClimbIsNotAFall() {
        let ys = [0.4, 0.43, 0.46, 0.49, 0.52, 0.55, 0.58, 0.61, 0.64]
            .flatMap { [$0, $0, $0] } // 0.03 every 300 ms
        XCTAssertNil(ClipInsights(frames: frames(ys), sampledFrames: ys.count)!.fallTimeMs)
    }

    func testRestsAreFound() {
        let ys = [0.8, 0.75, 0.7] + Array(repeating: 0.65, count: 25) + [0.6, 0.55, 0.5]
        let i = ClipInsights(frames: frames(ys), sampledFrames: ys.count)!
        XCTAssertEqual(i.rests.count, 1)
        XCTAssertGreaterThanOrEqual(i.longestRestMs, ClipInsights.minRestMs)
    }
}
