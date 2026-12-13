import XCTest
@testable import SendBeta

final class ClipAnalysisTests: XCTestCase {

    private func frame(_ t: Int, hipY: Double, wristY: Double? = nil) -> PoseFrame {
        var lm: PoseLandmarks = [.leftHip: NormPoint(x: 0.4, y: hipY), .rightHip: NormPoint(x: 0.6, y: hipY)]
        if let wristY { lm[.leftWrist] = NormPoint(x: 0.5, y: wristY) }
        return PoseFrame(timeMs: t, landmarks: lm)
    }

    func testEmptyClipHasNoPose() {
        XCTAssertNil(ClipAnalysis(sampledFrames: 10, frames: []).pose(at: 500))
    }

    func testClampsBeforeFirstAndAfterLastFrame() {
        let clip = ClipAnalysis(sampledFrames: 3, frames: [frame(100, hipY: 0.8), frame(200, hipY: 0.6), frame(300, hipY: 0.4)])
        XCTAssertEqual(clip.pose(at: 0)?[.leftHip], clip.smoothed[0].landmarks[.leftHip])
        XCTAssertEqual(clip.pose(at: 10_000)?[.leftHip], clip.smoothed[2].landmarks[.leftHip])
    }

    func testExactSampleTimeReturnsThatFrame() {
        let clip = ClipAnalysis(sampledFrames: 3, frames: [frame(100, hipY: 0.8), frame(200, hipY: 0.6), frame(300, hipY: 0.4)])
        XCTAssertEqual(clip.pose(at: 200)![.leftHip]!.y, clip.smoothed[1].landmarks[.leftHip]!.y, accuracy: 1e-9)
    }

    func testBlendsHalfwayBetweenFrames() {
        let clip = ClipAnalysis(sampledFrames: 2, frames: [frame(0, hipY: 0.8), frame(200, hipY: 0.4)])
        let a = clip.smoothed[0].landmarks[.leftHip]!.y
        let b = clip.smoothed[1].landmarks[.leftHip]!.y
        XCTAssertEqual(clip.pose(at: 100)![.leftHip]!.y, (a + b) / 2, accuracy: 1e-9)
    }

    func testDoesNotBlendAcrossLongGap() {
        let clip = ClipAnalysis(sampledFrames: 2, frames: [frame(0, hipY: 0.8), frame(2000, hipY: 0.4)])
        // Closer to the first frame: hold it instead of blending across a lost-climber gap.
        XCTAssertEqual(clip.pose(at: 300)![.leftHip]!.y, clip.smoothed[0].landmarks[.leftHip]!.y, accuracy: 1e-9)
        XCTAssertEqual(clip.pose(at: 1800)![.leftHip]!.y, clip.smoothed[1].landmarks[.leftHip]!.y, accuracy: 1e-9)
    }

    func testJointMissingOnOneSideIsHeld() {
        let clip = ClipAnalysis(sampledFrames: 2, frames: [frame(0, hipY: 0.8, wristY: 0.3), frame(200, hipY: 0.7)])
        XCTAssertNotNil(clip.pose(at: 100)?[.leftWrist])
    }

    func testSmoothingUses121Weights() {
        let clip = ClipAnalysis(sampledFrames: 3, frames: [frame(0, hipY: 0.9), frame(100, hipY: 0.6), frame(200, hipY: 0.3)])
        XCTAssertEqual(clip.smoothed[1].landmarks[.leftHip]!.y, (0.9 + 0.6 * 2 + 0.3) / 4, accuracy: 1e-9)
        XCTAssertEqual(clip.smoothed[0].landmarks[.leftHip]!.y, (0.9 * 2 + 0.6) / 3, accuracy: 1e-9)
        XCTAssertEqual(clip.hipPath.count, 3)
    }
}
