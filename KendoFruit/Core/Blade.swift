import simd

/// The virtual blade that rides along the real stick: from the lead hand's grip to the tip.
nonisolated struct BladePose: Sendable, Equatable {
    let hilt: SIMD3<Float>
    let tip: SIMD3<Float>

    var length: Float { simd_distance(hilt, tip) }

    var direction: SIMD3<Float> {
        length > 1e-6 ? (tip - hilt) / length : [0, 0, -1]
    }

    /// A point along the blade: 0 is the hilt, 1 is the tip.
    func point(at fraction: Float) -> SIMD3<Float> {
        hilt + (tip - hilt) * fraction
    }

    /// The blade fraction (0...1) closest to `point`.
    func fraction(nearest point: SIMD3<Float>) -> Float {
        guard length > 1e-6 else { return 0 }
        return min(max(simd_dot(point - hilt, direction) / length, 0), 1)
    }

    /// Linear blend between two poses (t = 0 gives self, t = 1 gives `other`).
    func mixed(with other: BladePose, _ t: Float) -> BladePose {
        BladePose(hilt: simd_mix(hilt, other.hilt, SIMD3(repeating: t)),
                  tip: simd_mix(tip, other.tip, SIMD3(repeating: t)))
    }
}

/// Which hand sits nearer the tip. In kendo it is the right hand; left-handed players may swap.
nonisolated enum LeadHand: String, CaseIterable, Identifiable, Sendable {
    case right, left

    var id: String { rawValue }
    var title: String {
        switch self {
        case .right: "Right"
        case .left: "Left"
        }
    }
}

/// The few hand-joint positions (world space) the game needs from ARKit.
nonisolated struct HandPoints: Sendable, Equatable {
    let wrist: SIMD3<Float>
    let indexKnuckle: SIMD3<Float>
    let littleKnuckle: SIMD3<Float>
    let indexTip: SIMD3<Float>
    /// The hand's rotation as ARKit tracks it. Far steadier than anything worked out from the
    /// knuckles, which are close together and often hidden behind the stick.
    var orientation: simd_quatf? = nil
    var thumbTip: SIMD3<Float>? = nil

    /// Where thumb and index pinch, or nil if they are apart. A held pinch tolerates a wider gap,
    /// so tracking jitter doesn't drop it.
    func pinch(holding: Bool) -> SIMD3<Float>? {
        guard let thumbTip, simd_distance(thumbTip, indexTip) <= (holding ? 0.04 : 0.02) else { return nil }
        return (thumbTip + indexTip) / 2
    }

    /// Roughly the middle of the palm, where a gripped stick passes through.
    var gripCenter: SIMD3<Float> { (wrist + indexKnuckle + littleKnuckle) / 3 }

    /// A rigid frame fixed to the gripping hand: it turns with the hand's tracked rotation, or,
    /// without one, with the joint positions. The calibration is stored in this frame, so the
    /// direction of ARKit's own axes does not matter.
    var gripFrame: simd_float4x4? {
        guard let orientation else { return knuckleFrame }
        var frame = simd_float4x4(orientation)
        frame.columns.3 = SIMD4(gripCenter, 1)
        return frame
    }

    /// Built from joint positions alone: x runs across the knuckles, y from the wrist to them.
    /// Nil when the joints collapse onto each other.
    var knuckleFrame: simd_float4x4? {
        let across = indexKnuckle - littleKnuckle
        let forward = (indexKnuckle + littleKnuckle) * 0.5 - wrist
        guard simd_length(across) > 1e-4 else { return nil }
        let x = simd_normalize(across)
        let projected = forward - simd_dot(forward, x) * x
        guard simd_length(projected) > 1e-4 else { return nil }
        let y = simd_normalize(projected)
        let z = simd_cross(x, y)
        return simd_float4x4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(gripCenter, 1))
    }
}

nonisolated enum CalibrationError: Error, Equatable {
    case touchesTooClose
    /// The three touches are not in a straight line.
    case notStraight
    /// The line through the touches does not pass through the stick hand.
    case offHand
    case tooShort(Float)
    case tooLong(Float)
}

/// The dots you rest the tip on, spread across left/right, high/low and near/far.
nonisolated enum AngleCheckpoint: CaseIterable, Sendable {
    case left, right, high, low, near, far

    var title: String {
        switch self {
        case .left: "left"
        case .right: "right"
        case .high: "high"
        case .low: "low"
        case .near: "near (pull your hands in)"
        case .far: "far (stretch your arms out)"
        }
    }

    /// From your head (+X right, +Y up, -Z forward). Kept fairly high so your hands stay in view.
    func offset(reach: Float) -> SIMD3<Float> {
        let distance = StrikeZone.handsForward + reach * 0.9
        return switch self {
        case .left: [-0.25, -0.2, -distance]
        case .right: [0.25, -0.2, -distance]
        case .high: [0, 0.1, -(distance - 0.1)]
        case .low: [0, -0.4, -distance]
        case .near: [0, -0.2, -(distance - 0.15)]
        case .far: [0, -0.2, -(distance + 0.15)]
        }
    }
}

/// Whether the tip could be resting on a dot, and if not, why.
nonisolated enum DotFit: Sendable, Equatable {
    case onDot, tooClose, tooFar, offLine
}

/// What the game knows about the stick in your hands.
nonisolated struct StickModel: Sendable, Equatable {
    /// Lead-hand-to-tip distances we accept (a short dowel up to a full 39 shinai).
    static let reachRange: ClosedRange<Float> = 0.3...1.6
    /// A size-39 shinai is about 1.18 m; the lead hand grips about 0.9 m from the tip.
    static let standard = StickModel(reach: 0.9, hiltInGrip: nil, tipInGrip: nil)
    /// The handle and tip touches must be at least this far apart to give a trustworthy angle.
    static let minimumTouchSpacing: Float = 0.35
    /// How far the middle touch may sit off the fitted line.
    static let maximumBend: Float = 0.06
    /// How far the stick's line may pass from the middle of the palm.
    static let maximumPalmOffset: Float = 0.15

    /// Distance from the lead grip to the tip, in metres.
    let reach: Float
    /// Where the stick passes the lead hand, and its tip, both in that hand's grip frame.
    /// Known only after calibration; the blade then follows the lead hand.
    let hiltInGrip: SIMD3<Float>?
    let tipInGrip: SIMD3<Float>?
    /// How far the handle runs back past the lead hand, if measured.
    var handleLength: Float? = nil

    var isCalibrated: Bool { tipInGrip != nil }

    /// A world position expressed in the grip frame.
    static func local(_ point: SIMD3<Float>, in grip: simd_float4x4) -> SIMD3<Float> {
        let p = grip.inverse * SIMD4(point, 1)
        return SIMD3(p.x, p.y, p.z)
    }

    /// Calibrates from three touches along the stick, in the grip frame: the handle's end, the
    /// middle and the tip. The straight line that best fits all three is the stick.
    static func calibrated(handle: SIMD3<Float>, middle: SIMD3<Float>,
                           tip: SIMD3<Float>) throws(CalibrationError) -> StickModel {
        guard simd_distance(handle, tip) >= minimumTouchSpacing else { throw .touchesTooClose }
        let centre = (handle + middle + tip) / 3
        let offsets = [handle - centre, middle - centre, tip - centre]
        // Principal axis of the touches, by power iteration from the handle-to-tip line.
        var direction = simd_normalize(tip - handle)
        for _ in 0..<16 {
            direction = simd_normalize(offsets.reduce(SIMD3<Float>.zero) { $0 + $1 * simd_dot($1, direction) })
        }
        func along(_ p: SIMD3<Float>) -> Float { simd_dot(p - centre, direction) }
        let bend = simd_distance(middle, centre + direction * along(middle))
        guard bend <= maximumBend, along(handle) < along(middle), along(middle) < along(tip) else {
            throw .notStraight
        }
        // The point on the line beside the palm (the grip frame's origin).
        let hilt = centre - direction * simd_dot(centre, direction)
        guard simd_length(hilt) <= maximumPalmOffset else { throw .offHand }
        let reach = simd_dot(tip - hilt, direction)
        if reach < reachRange.lowerBound { throw .tooShort(reach) }
        if reach > reachRange.upperBound { throw .tooLong(reach) }
        return StickModel(reach: reach, hiltInGrip: hilt, tipInGrip: hilt + direction * reach,
                          handleLength: max(simd_dot(hilt - handle, direction), 0))
    }

    /// How far the hand-to-dot distance may differ from the stick's length.
    static let dotDistanceTolerance: Float = 0.1
    /// How far the virtual tip may be from a dot the real tip is on: the error being corrected.
    static let dotAimTolerance: Float = 0.25

    func fit(lead: HandPoints, at dot: SIMD3<Float>) -> DotFit {
        guard let pose = BladeSolver.solve(lead: lead, rear: nil, stick: self) else { return .offLine }
        let excess = simd_distance(pose.hilt, dot) - reach
        if excess < -Self.dotDistanceTolerance { return .tooClose }
        if excess > Self.dotDistanceTolerance { return .tooFar }
        return simd_distance(pose.tip, dot) <= Self.dotAimTolerance ? .onDot : .offLine
    }

    /// The stick's direction in the grip frame if its tip is on `dot`.
    func aim(lead: HandPoints, at dot: SIMD3<Float>) -> SIMD3<Float>? {
        guard let hiltInGrip, let grip = lead.gripFrame else { return nil }
        let offset = Self.local(dot, in: grip) - hiltInGrip
        return simd_length(offset) > 1e-4 ? simd_normalize(offset) : nil
    }

    /// The stick pointing along the average of the aims taken at the dots.
    func fitted(to aims: [SIMD3<Float>]) -> StickModel {
        let sum = aims.reduce(SIMD3<Float>.zero, +)
        guard let hiltInGrip, simd_length(sum) > 1e-4 else { return self }
        return StickModel(reach: reach, hiltInGrip: hiltInGrip, tipInGrip: hiltInGrip + simd_normalize(sum) * reach,
                          handleLength: handleLength)
    }

    /// The same stick swung about the hand so the point at `grabbed` heads toward `point`
    /// (both in the grip frame).
    func pulled(from grabbed: SIMD3<Float>, to point: SIMD3<Float>) -> StickModel {
        guard let hilt = hiltInGrip, let tip = tipInGrip,
              simd_distance(grabbed, hilt) > 1e-4, simd_distance(point, hilt) > 1e-4 else { return self }
        let turn = simd_quatf(from: simd_normalize(grabbed - hilt), to: simd_normalize(point - hilt))
        return StickModel(reach: reach, hiltInGrip: hilt, tipInGrip: hilt + turn.act(tip - hilt),
                          handleLength: handleLength)
    }

    /// The same stick with a manually set reach (clamped). Clears any calibration.
    func withReach(_ newReach: Float) -> StickModel {
        StickModel(reach: min(max(newReach, Self.reachRange.lowerBound), Self.reachRange.upperBound),
                   hiltInGrip: nil, tipInGrip: nil)
    }
}

/// Dragging the virtual shinai onto the real one: pinch it, move, let go.
nonisolated struct AnglePull: Sendable, Equatable {
    /// How close to the shinai a pinch must start.
    static let grabRadius: Float = 0.12
    /// Nearer the hand than this, a small movement would swing the angle wildly.
    static let minimumLeverage: Float = 0.2

    private let wasPinching: Bool
    /// The pinch point and the stick at the moment of grabbing.
    private let grab: (point: SIMD3<Float>, stick: StickModel)?

    init() {
        self.init(wasPinching: false, grab: nil)
    }

    private init(wasPinching: Bool, grab: (point: SIMD3<Float>, stick: StickModel)?) {
        self.wasPinching = wasPinching
        self.grab = grab
    }

    var isHolding: Bool { grab != nil }

    static func == (a: AnglePull, b: AnglePull) -> Bool {
        a.wasPinching == b.wasPinching && a.grab?.point == b.grab?.point && a.grab?.stick == b.grab?.stick
    }

    /// One frame. `pinch` is in the grip frame, nil when not pinching.
    func updated(pinch: SIMD3<Float>?, stick: StickModel) -> (pull: AnglePull, stick: StickModel) {
        guard let pinch else { return (AnglePull(), stick) }
        if let grab {
            return (self, grab.stick.pulled(from: grab.point, to: pinch))
        }
        let isGrab = !wasPinching && Self.isOnShinai(pinch, stick: stick)
        return (AnglePull(wasPinching: true, grab: isGrab ? (pinch, stick) : nil), stick)
    }

    private static func isOnShinai(_ point: SIMD3<Float>, stick: StickModel) -> Bool {
        guard let hilt = stick.hiltInGrip, let tip = stick.tipInGrip else { return false }
        let blade = BladePose(hilt: hilt, tip: tip)
        let nearest = blade.point(at: blade.fraction(nearest: point))
        return simd_distance(nearest, point) <= grabRadius && simd_distance(nearest, hilt) >= minimumLeverage
    }
}

/// Works out where the stick is from the hands holding it.
nonisolated enum BladeSolver {
    /// Closer than this, the two grips are too near to give a stable direction.
    static let minimumHandSpacing: Float = 0.06
    /// Farther than this, the rear hand has let go of the handle.
    static let maximumHandSpacing: Float = 0.6
    /// A fist's knuckle line (little to index) runs roughly along the stick it holds, toward the
    /// tip. The line through both grips must agree with it (cosine, 0.5 = within 60°). Tune on device.
    static let minimumGripAlignment: Float = 0.5

    static func solve(lead: HandPoints?, rear: HandPoints?, stick: StickModel) -> BladePose? {
        guard let lead else { return nil }
        // Calibration measured where the tip really is. The line through two palms only estimates
        // it (palms don't sit exactly on the handle, and the error grows along the stick).
        if let pose = calibrated(lead: lead, stick: stick) { return pose }
        guard let rear else { return nil }
        return twoHanded(lead: lead, rear: rear, reach: stick.reach)
    }

    /// Uncalibrated, both hands on the handle: the stick runs from the rear grip through the lead grip.
    private static func twoHanded(lead: HandPoints, rear: HandPoints, reach: Float) -> BladePose? {
        let axis = lead.gripCenter - rear.gripCenter
        let spacing = simd_length(axis)
        guard spacing >= minimumHandSpacing, spacing <= maximumHandSpacing else { return nil }
        let hilt = lead.gripCenter
        // Without this, a free hand in front of the grip (say, touching the tip) counts as the rear
        // hand and the blade comes out backwards, from the little-finger side of the fist.
        let across = lead.indexKnuckle - lead.littleKnuckle
        guard simd_length(across) > 1e-4,
              simd_dot(axis / spacing, simd_normalize(across)) >= minimumGripAlignment else { return nil }
        return BladePose(hilt: hilt, tip: hilt + axis / spacing * reach)
    }

    /// The calibrated stick line, carried along in the lead hand's grip frame.
    private static func calibrated(lead: HandPoints, stick: StickModel) -> BladePose? {
        guard let hilt = stick.hiltInGrip, let tip = stick.tipInGrip, let grip = lead.gripFrame else { return nil }
        func world(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let q = grip * SIMD4(p, 1)
            return SIMD3(q.x, q.y, q.z)
        }
        return BladePose(hilt: world(hilt), tip: world(tip))
    }
}

nonisolated extension simd_float4x4 {
    var translation: SIMD3<Float> { SIMD3(columns.3.x, columns.3.y, columns.3.z) }
}
