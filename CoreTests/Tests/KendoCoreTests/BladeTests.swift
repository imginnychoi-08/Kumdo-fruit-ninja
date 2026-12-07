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

struct AnglePullTests {
    /// Level, straight ahead, in the grip frame.
    private let stick = StickModel(reach: 0.9, hiltInGrip: .zero, tipInGrip: [0, 0, -0.9], handleLength: 0.2)

    @Test("pulling the middle of the shinai down tilts it by the same angle")
    func pullsDown() throws {
        let grabbed = AnglePull().updated(pinch: [0, 0, -0.5], stick: stick)
        let pulled = grabbed.pull.updated(pinch: [0, -0.1, -0.5], stick: grabbed.stick)
        let tip = try #require(pulled.stick.tipInGrip)
        #expect(simd_distance(tip, simd_normalize([0, -0.1, -0.5]) * 0.9) < 1e-4)
        #expect(pulled.stick.reach == stick.reach)
        #expect(pulled.stick.hiltInGrip == stick.hiltInGrip)
        #expect(pulled.stick.handleLength == stick.handleLength)
    }

    @Test("a pinch away from the shinai never moves it, even if dragged onto it")
    func ignoresDistantPinch() {
        let first = AnglePull().updated(pinch: [0.5, 0, -0.5], stick: stick)
        let second = first.pull.updated(pinch: [0, -0.1, -0.5], stick: first.stick)
        #expect(second.stick == stick)
        #expect(!second.pull.isHolding)
    }

    @Test("letting go keeps the new angle, and the next pull starts from it")
    func release() {
        let a = AnglePull().updated(pinch: [0, 0, -0.5], stick: stick)
        let b = a.pull.updated(pinch: [0, -0.1, -0.5], stick: a.stick)
        let c = b.pull.updated(pinch: nil, stick: b.stick)
        let d = c.pull.updated(pinch: [0, -0.1, -0.5], stick: c.stick)
        #expect(c.stick == b.stick)
        #expect(d.pull.isHolding)
        #expect(d.stick == b.stick)
    }

    @Test("an uncalibrated stick cannot be pulled")
    func uncalibrated() {
        #expect(!AnglePull().updated(pinch: [0, 0, -0.5], stick: .standard).pull.isHolding)
    }

    @Test("pinch closes tighter than it opens")
    func pinchHysteresis() {
        func hand(gap: Float) -> HandPoints {
            HandPoints(wrist: .zero, indexKnuckle: .zero, littleKnuckle: .zero, indexTip: .zero, thumbTip: [gap, 0, 0])
        }
        #expect(hand(gap: 0.01).pinch(holding: false) != nil)
        #expect(hand(gap: 0.03).pinch(holding: false) == nil)
        #expect(hand(gap: 0.03).pinch(holding: true) != nil)
        #expect(hand(gap: 0.05).pinch(holding: true) == nil)
    }
}

struct DotMatchingTests {
    private let hand = HandPoints(wrist: [0, 0, 0.06], indexKnuckle: [0.03, 0, -0.03],
                                  littleKnuckle: [-0.03, 0, -0.03], indexTip: [0.03, 0, -0.1],
                                  orientation: simd_quatf(angle: 0, axis: [1, 0, 0]))
    private let stick = StickModel(reach: 0.9, hiltInGrip: .zero, tipInGrip: [0, 0, -0.9], handleLength: 0.2)

    /// A dot `distance` from the hand, tilted `y` upward and `x` sideways per metre forward.
    private func dot(x: Float = 0, y: Float = 0, distance: Float = 0.9) -> SIMD3<Float> {
        hand.gripCenter + simd_normalize([x, y, -1]) * distance
    }

    @Test("with the tip on a dot, the shinai turns to point at it")
    func matchesDot() throws {
        let aim = try #require(stick.aim(lead: hand, at: dot(y: 0.1)))
        let blade = try #require(BladeSolver.solve(lead: hand, rear: nil, stick: stick.fitted(to: [aim])))
        #expect(simd_distance(blade.tip, dot(y: 0.1)) < 1e-4)
        #expect(abs(blade.length - 0.9) < 1e-4)
    }

    @Test("opposite errors at two dots cancel out")
    func averages() throws {
        let aims = try [Float(-0.1), 0.1].map { try #require(stick.aim(lead: hand, at: dot(x: $0))) }
        let tip = try #require(stick.fitted(to: aims).tipInGrip)
        #expect(simd_distance(tip, [0, 0, -0.9]) < 1e-4)
    }

    @Test("a dot only counts when the tip could really be on it", arguments: [
        (Float(0), Float(0.9), DotFit.onDot), (0, 0.6, .tooClose), (0, 1.2, .tooFar), (0.6, 0.9, .offLine),
    ])
    func fit(y: Float, distance: Float, expected: DotFit) {
        #expect(stick.fit(lead: hand, at: dot(y: y, distance: distance)) == expected)
    }

    @Test("no dots leaves the stick unchanged")
    func noDots() {
        #expect(stick.fitted(to: []) == stick)
    }
}

struct HandRotationTests {
    /// Fingers hidden behind the stick: the joints stay put while the hand itself turns.
    private func hand(turned angle: Float) -> HandPoints {
        HandPoints(wrist: [0, 0, 0.06], indexKnuckle: [0.03, 0, -0.02],
                   littleKnuckle: [-0.03, 0, -0.02], indexTip: [0.03, 0, -0.08],
                   orientation: simd_quatf(angle: angle, axis: [1, 0, 0]))
    }

    @Test("turning the hand turns the calibrated blade even when the joints don't move")
    func rotationTurnsBlade() throws {
        let level = hand(turned: 0)
        let grip = try #require(level.gripFrame)
        let stick = StickModel(reach: 0.9, hiltInGrip: .zero,
                               tipInGrip: StickModel.local(level.gripCenter + [0, 0, -0.9], in: grip))
        let pose = try #require(BladeSolver.solve(lead: hand(turned: .pi / 2), rear: nil, stick: stick))
        #expect(simd_distance(pose.direction, [0, 1, 0]) < 0.001)
        #expect(abs(pose.length - 0.9) < 0.001)
    }
}
