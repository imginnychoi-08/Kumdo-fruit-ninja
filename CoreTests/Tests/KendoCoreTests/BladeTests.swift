import Testing
import simd
@testable import KendoCore

/// A hand whose knuckles point along -Z (forward), centred on `center`.
private func hand(at center: SIMD3<Float>) -> HandPoints {
    HandPoints(wrist: center + [0, 0, 0.06],
               indexKnuckle: center + [0.04, 0, -0.03],
               littleKnuckle: center + [-0.04, 0, -0.03],
               indexTip: center + [0.04, 0, -0.1])
}

/// A fist round a stick: the little-to-index knuckle line points along `axis`, toward the tip.
private func fist(at center: SIMD3<Float>, along axis: SIMD3<Float>) -> HandPoints {
    let across = simd_normalize(axis)
    let side = simd_normalize(simd_cross(across, [1, 0, 0]))
    return HandPoints(wrist: center - side * 0.06,
                      indexKnuckle: center + across * 0.04 + side * 0.03,
                      littleKnuckle: center - across * 0.04 + side * 0.03,
                      indexTip: center + across * 0.04)
}

struct HandPointsTests {
    @Test("grip frame is orthonormal and centred on the palm")
    func gripFrame() throws {
        let points = hand(at: [0.1, 1.2, -0.3])
        let frame = try #require(points.gripFrame)
        let x = SIMD3(frame.columns.0.x, frame.columns.0.y, frame.columns.0.z)
        let y = SIMD3(frame.columns.1.x, frame.columns.1.y, frame.columns.1.z)
        let z = SIMD3(frame.columns.2.x, frame.columns.2.y, frame.columns.2.z)
        #expect(abs(simd_length(x) - 1) < 1e-5)
        #expect(abs(simd_length(y) - 1) < 1e-5)
        #expect(abs(simd_dot(x, y)) < 1e-5)
        #expect(simd_distance(simd_cross(x, y), z) < 1e-5)
        #expect(simd_distance(frame.translation, points.gripCenter) < 1e-6)
    }

    @Test("collapsed joints give no grip frame")
    func degenerate() {
        let p: SIMD3<Float> = [0, 1, 0]
        #expect(HandPoints(wrist: p, indexKnuckle: p, littleKnuckle: p, indexTip: p).gripFrame == nil)
    }
}

/// A stick calibrated from two touches that lie exactly on a line through `hand`'s palm.
private func calibratedStick(_ hand: HandPoints, tip: SIMD3<Float>) throws -> StickModel {
    let grip = try #require(hand.gripFrame)
    let direction = simd_normalize(tip - hand.gripCenter)
    func local(_ p: SIMD3<Float>) -> SIMD3<Float> { StickModel.local(p, in: grip) }
    return try StickModel.calibrated(handle: local(hand.gripCenter - direction * 0.2),
                                     middle: local(simd_mix(hand.gripCenter, tip, SIMD3(repeating: 0.5))),
                                     tip: local(tip))
}

struct StickModelTests {
    @Test("the shinai is fitted along the handle, middle and tip touches")
    func fitsThreeZones() throws {
        // The stick runs 5 cm above the palm centre, level and straight ahead.
        let stick = try StickModel.calibrated(handle: [0, 0.05, 0.2], middle: [0, 0.05, -0.4], tip: [0, 0.05, -0.9])
        #expect(simd_distance(try #require(stick.hiltInGrip), [0, 0.05, 0]) < 1e-4)
        #expect(simd_distance(try #require(stick.tipInGrip), [0, 0.05, -0.9]) < 1e-4)
        #expect(abs(stick.reach - 0.9) < 1e-4)
        #expect(abs(try #require(stick.handleLength) - 0.2) < 1e-4)
    }

    @Test("a slightly wobbly middle touch pulls the line only part of the way")
    func averagesWobble() throws {
        let stick = try StickModel.calibrated(handle: [0, 0, 0.2], middle: [0.03, 0, -0.35], tip: [0, 0, -0.9])
        let hilt = try #require(stick.hiltInGrip)
        #expect(hilt.x > 0.005 && hilt.x < 0.015)
    }

    @Test("calibration rejects touches that cannot describe a held stick", arguments: [
        // Too short to give an angle.
        [SIMD3<Float>(0, 0, 0), [0, 0, -0.1], [0, 0, -0.2]],
        // Far too long.
        [[0, 0, 0.2], [0, 0, -1.5], [0, 0, -3]],
        // The line misses the hand.
        [[0, 0.4, 0.2], [0, 0.4, -0.4], [0, 0.4, -0.9]],
        // The middle touch is well off the stick.
        [[0, 0, 0.2], [0.2, 0, -0.35], [0, 0, -0.9]],
        // Tip touched first.
        [[0, 0, -0.9], [0, 0, -0.4], [0, 0, 0.2]],
    ])
    func rejects(touches: [SIMD3<Float>]) {
        #expect(throws: CalibrationError.self) {
            try StickModel.calibrated(handle: touches[0], middle: touches[1], tip: touches[2])
        }
    }

    @Test("manual reach is clamped and does not mutate the original")
    func withReach() {
        let original = StickModel.standard
        let longer = original.withReach(5)
        #expect(longer.reach == StickModel.reachRange.upperBound)
        #expect(original.reach == StickModel.standard.reach)
    }
}

struct BladeSolverTests {
    @Test("two-handed grip points the blade from the rear hand through the lead hand")
    func twoHanded() throws {
        let rear = hand(at: [0, 1.1, -0.15])
        let lead = fist(at: [0, 1.2, -0.4], along: [0, 0.1, -0.25])
        let blade = try #require(BladeSolver.solve(lead: lead, rear: rear, stick: .standard))
        let expected = simd_normalize(lead.gripCenter - rear.gripCenter)
        #expect(simd_distance(blade.direction, expected) < 1e-5)
        #expect(simd_distance(blade.hilt, lead.gripCenter) < 1e-6)
        #expect(abs(blade.length - StickModel.standard.reach) < 1e-5)
    }

    @Test("a far-away rear hand falls back to the calibrated one-handed grip")
    func oneHandedFallback() throws {
        let lead = hand(at: [0, 1.2, -0.4])
        let tip = lead.gripCenter + [0, 0.1, -0.9]
        let stick = try calibratedStick(lead, tip: tip)
        let farRear = hand(at: [1.5, 1.0, 0])
        let blade = try #require(BladeSolver.solve(lead: lead, rear: farRear, stick: stick))
        #expect(simd_distance(blade.tip, tip) < 1e-4)
    }

    @Test("a free hand in front of the grip never turns the blade backwards")
    func freeHandInFront() throws {
        let lead = fist(at: [0, 1.2, -0.3], along: [0, 0, -1])
        let touching = hand(at: [0, 1.2, -0.75])
        #expect(BladeSolver.solve(lead: lead, rear: touching, stick: .standard) == nil)

        let tip = lead.gripCenter + [0, 0, -0.5]
        let stick = try calibratedStick(lead, tip: tip)
        let blade = try #require(BladeSolver.solve(lead: lead, rear: touching, stick: stick))
        #expect(simd_distance(blade.tip, tip) < 1e-4)
    }

    @Test("a free hand off to the side is not mistaken for a grip on the handle")
    func freeHandBeside() {
        let lead = fist(at: [0, 1.2, -0.3], along: [0, 0, -1])
        let beside = hand(at: [-0.35, 1.2, -0.3])
        #expect(BladeSolver.solve(lead: lead, rear: beside, stick: .standard) == nil)
    }

    @Test("a calibrated stick keeps its measured tip when both hands are on the handle")
    func calibrationBeatsPalmLine() throws {
        let lead = fist(at: [0, 1.2, -0.4], along: [0, 0, -1])
        // The rear palm sits lower than the handle's axis, so the palm-to-palm line points too high.
        let rear = hand(at: [0, 1.15, -0.15])
        let tip = lead.gripCenter + [0, 0, -0.9]
        let stick = try calibratedStick(lead, tip: tip)
        let blade = try #require(BladeSolver.solve(lead: lead, rear: rear, stick: stick))
        #expect(simd_distance(blade.tip, tip) < 1e-4)
    }

    @Test("one hand without calibration gives no blade")
    func oneHandedUncalibrated() {
        #expect(BladeSolver.solve(lead: hand(at: .zero), rear: nil, stick: .standard) == nil)
        #expect(BladeSolver.solve(lead: nil, rear: hand(at: .zero), stick: .standard) == nil)
    }

    @Test("blade interpolation moves both ends")
    func mixed() {
        let a = BladePose(hilt: [0, 0, 0], tip: [0, 1, 0])
        let b = BladePose(hilt: [1, 0, 0], tip: [1, 1, 0])
        let half = a.mixed(with: b, 0.5)
        #expect(half.hilt == [0.5, 0, 0])
        #expect(half.tip == [0.5, 1, 0])
        #expect(a.point(at: 0.25) == [0, 0.25, 0])
    }
}

struct TwoHandCalibrationTests {
    private let lead = fist(at: [0, 1.2, -0.4], along: [0, 0, -1])
    private let rear = fist(at: [0, 1.16, -0.18], along: [0, 0, -1])

    /// One-handed touches said the stick runs straight ahead; in the playing grip it points up.
    private func refinedStick() throws -> (StickModel, SIMD3<Float>) {
        let touched = try calibratedStick(lead, tip: lead.gripCenter + [0, 0, -0.9])
        let target = lead.gripCenter + simd_normalize(SIMD3<Float>(0.1, 0.4, -1)) * 0.9
        return (touched.fitted(to: [try touched.sample(lead: lead, rear: rear, target: target)]), target)
    }

    @Test("with the tip on the dot, the blade points at the dot")
    func pointsAtTarget() throws {
        let (stick, target) = try refinedStick()
        let blade = try #require(BladeSolver.solve(lead: lead, rear: rear, stick: stick))
        #expect(simd_distance(blade.tip, target) < 0.01)
        #expect(abs(blade.length - stick.reach) < 1e-4)
    }

    @Test("the blade turns with the line between the hands, even if the lead wrist does not")
    func followsBothHands() throws {
        let (stick, _) = try refinedStick()
        let before = try #require(BladeSolver.solve(lead: lead, rear: rear, stick: stick))
        let raised = fist(at: [0, 1.06, -0.18], along: [0, 0, -1])
        let after = try #require(BladeSolver.solve(lead: lead, rear: raised, stick: stick))
        #expect(after.tip.y > before.tip.y + 0.1)
    }

    @Test("without the rear hand it falls back to the lead hand, matching the playing grip")
    func fallback() throws {
        let (stick, target) = try refinedStick()
        let blade = try #require(BladeSolver.solve(lead: lead, rear: nil, stick: stick))
        #expect(simd_distance(blade.tip, target) < 0.01)
    }

    @Test("a dot at the wrong distance means the tip is not on it")
    func rejectsWrongDistance() throws {
        let stick = try calibratedStick(lead, tip: lead.gripCenter + [0, 0, -0.9])
        let near = lead.gripCenter + [0, 0, -0.4]
        #expect(!stick.canRefine(lead: lead, rear: rear, target: near))
        #expect(throws: CalibrationError.self) { try stick.sample(lead: lead, rear: rear, target: near) }
    }

    @Test("errors that lean opposite ways at different checkpoints cancel out")
    func averages() throws {
        let touched = try calibratedStick(lead, tip: lead.gripCenter + [0, 0, -0.9])
        let samples = try [Float(-0.1), 0.1].map {
            try touched.sample(lead: lead, rear: rear, target: lead.gripCenter + [$0, 0, -0.9])
        }
        let stick = touched.fitted(to: samples)
        let blade = try #require(BladeSolver.solve(lead: lead, rear: rear, stick: stick))
        #expect(abs(blade.direction.x) < 0.005)
        // Each checkpoint disagrees with the average by about atan(0.1 / 0.9).
        #expect(abs(stick.spreadDegrees(of: samples) - 6.3) < 0.5)
    }

    @Test("no checkpoints leaves the stick unchanged")
    func noSamples() throws {
        let touched = try calibratedStick(lead, tip: lead.gripCenter + [0, 0, -0.9])
        #expect(touched.fitted(to: []) == touched)
    }

    @Test("the checkpoints cover left and right, high and low, near and far")
    func coverage() {
        let offsets = AngleCheckpoint.allCases.map { $0.offset(reach: 0.9) }
        for axis in 0..<3 {
            let values = offsets.map { $0[axis] }
            #expect(values.max()! - values.min()! >= 0.29)
        }
    }
}
