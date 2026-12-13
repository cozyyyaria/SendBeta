import XCTest
@testable import SendBeta

final class TechniqueTests: XCTestCase {

    /// A simple upright skeleton (torso 0.2 tall) with the hips at (hx, hy). Arms reach up
    /// straight or bent; feet sit below the hips, [stance] apart.
    private func pose(hx: Double = 0.5, hy: Double, bentArms: Bool = false, stance: Double = 0.16,
                      leftFoot: NormPoint? = nil) -> PoseLandmarks {
        let neck = NormPoint(x: hx, y: hy - 0.2)
        var p: PoseLandmarks = [
            .neck: neck,
            .leftShoulder: NormPoint(x: hx - 0.08, y: hy - 0.2), .rightShoulder: NormPoint(x: hx + 0.08, y: hy - 0.2),
            .leftHip: NormPoint(x: hx - 0.05, y: hy), .rightHip: NormPoint(x: hx + 0.05, y: hy),
            .leftKnee: NormPoint(x: hx - stance / 2, y: hy + 0.12), .rightKnee: NormPoint(x: hx + stance / 2, y: hy + 0.12),
            .leftAnkle: leftFoot ?? NormPoint(x: hx - stance / 2, y: hy + 0.24),
            .rightAnkle: NormPoint(x: hx + stance / 2, y: hy + 0.24),
        ]
        for (side, sx) in [(PoseJoint.leftElbow, -0.08), (.rightElbow, 0.08)] {
            let shoulderY = hy - 0.2
            if bentArms {
                // Elbow out to the side, hand above it: ~90° at the elbow
                p[side] = NormPoint(x: hx + sx * 2, y: shoulderY)
                p[side == .leftElbow ? .leftWrist : .rightWrist] = NormPoint(x: hx + sx * 2, y: shoulderY - 0.12)
            } else {
                p[side] = NormPoint(x: hx + sx, y: shoulderY - 0.12)
                p[side == .leftElbow ? .leftWrist : .rightWrist] = NormPoint(x: hx + sx, y: shoulderY - 0.24)
            }
        }
        return p
    }

    private func clip(_ count: Int, _ make: (Int) -> PoseLandmarks) -> [PoseFrame] {
        (0..<count).map { PoseFrame(timeMs: $0 * 100, landmarks: make($0)) }
    }

    func testTooFewFramesGivesNoReport() {
        XCTAssertNil(TechniqueReport(frames: clip(3) { _ in self.pose(hy: 0.7) }, aspect: 1))
    }

    func testAngleHelper() {
        XCTAssertEqual(TechniqueReport.angle(NormPoint(x: 0, y: 0), NormPoint(x: 1, y: 0), NormPoint(x: 2, y: 0)) ?? 0, 180, accuracy: 1e-6)
        XCTAssertEqual(TechniqueReport.angle(NormPoint(x: 0, y: 0), NormPoint(x: 1, y: 0), NormPoint(x: 1, y: 1)) ?? 0, 90, accuracy: 1e-6)
    }

    func testStraightArmClimbScoresHigh() {
        let frames = clip(40) { i in self.pose(hy: 0.75 - Double(i) * 0.005) }
        let t = TechniqueReport(frames: frames, aspect: 1)!
        XCTAssertEqual(t.straightArms ?? 0, 1, accuracy: 1e-9)
        XCTAssertEqual(t.count(.bentArms), 0)
        XCTAssertTrue(t.verify(.straightArms).passed)
    }

    func testHangingStillOnBentArmsIsOverGripping() {
        let frames = clip(40) { _ in self.pose(hy: 0.7, bentArms: true) }
        let t = TechniqueReport(frames: frames, aspect: 1)!
        XCTAssertEqual(t.straightArms ?? 1, 0, accuracy: 1e-9)
        XCTAssertEqual(t.count(.bentArms), 1)
        XCTAssertGreaterThanOrEqual(t.overGripMs, 3000)
        XCTAssertFalse(t.verify(.straightArms).passed)
        XCTAssertTrue(t.tips().first?.hasPrefix("Over-gripping") ?? false)
    }

    func testFootOutSideStraightLegIsAFlag() {
        // Left leg straight out to the side for 1 s in the middle of the clip
        let frames = clip(30) { i in
            let flagged = (10..<20).contains(i)
            var p = self.pose(hy: 0.7, stance: 0.06, leftFoot: flagged ? NormPoint(x: 0.25, y: 0.76) : nil)
            if flagged { p[.leftKnee] = NormPoint(x: 0.36, y: 0.73) }
            return p
        }
        let t = TechniqueReport(frames: frames, aspect: 1)!
        let flags = t.events.filter { $0.kind == .flag }
        XCTAssertEqual(flags.count, 1)
        XCTAssertEqual(flags.first?.side, .left)
        XCTAssertEqual(t.highlights(max: 1).first?.kind, .flag)
        XCTAssertTrue(t.kidsFeedback().praise.contains("flag"))
    }

    func testStanceShapes() {
        XCTAssertEqual(TechniqueReport.stance(of: pose(hy: 0.6, stance: 0.3)), .triangle)
        XCTAssertEqual(TechniqueReport.stance(of: pose(hy: 0.6, stance: 0.04)), .narrow)
        var off = pose(hy: 0.6, stance: 0.1)
        off[.leftAnkle] = NormPoint(x: 0.8, y: 0.84)
        off[.rightAnkle] = NormPoint(x: 0.9, y: 0.84)
        XCTAssertEqual(TechniqueReport.stance(of: off), .offside)
    }

    func testRunsBridgeShortGaps() {
        let flags: [(Int, Bool)] = [(0, true), (100, true), (200, false), (300, true), (400, true), (900, false)]
        XCTAssertEqual(TechniqueReport.runs(flags, minMs: 300), [0...400])
        XCTAssertEqual(TechniqueReport.runs(flags, minMs: 500), [])
    }

    func testSnapshotAtFall() {
        let frames = clip(20) { _ in self.pose(hx: 0.5, hy: 0.7, bentArms: true) }
        let t = TechniqueReport(frames: frames, aspect: 1)!
        let s = t.snapshot(at: 1000)!
        XCTAssertEqual(s.timeMs, 1000)
        XCTAssertEqual(s.hipOffset ?? 1, 0, accuracy: 1e-9)
        XCTAssertLessThan(s.leftElbow ?? 180, 120)
        XCTAssertNil(t.snapshot(at: 10_000))
    }

    func testPathStatsStraightUpIsDirect() {
        let up = HipTrack(samples: (0..<30).map { .init(timeMs: $0 * 100, point: NormPoint(x: 0.5, y: 0.8 - Double($0) * 0.01)) })
        let s = PathStats(track: up)!
        XCTAssertEqual(s.directness, 1, accuracy: 1e-6)
        XCTAssertEqual(s.pauses, 0)
        XCTAssertEqual(s.wobble, 0, accuracy: 1e-6)
        XCTAssertEqual(s.durationMs, 2900)
    }

    func testPathStatsCountsMidClimbPauses() {
        var ys: [Double] = []
        var y = 0.8
        for i in 0..<40 {
            if !(15..<25).contains(i) { y -= 0.01 }
            ys.append(y)
        }
        let track = HipTrack(samples: ys.enumerated().map { .init(timeMs: $0.offset * 100, point: NormPoint(x: 0.5, y: $0.element)) })
        XCTAssertEqual(PathStats(track: track)?.pauses, 1)
    }
}
