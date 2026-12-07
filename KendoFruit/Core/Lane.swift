import simd

/// Which side a throw comes from. Only the impossible level uses the side lanes.
nonisolated enum Lane: CaseIterable, Sendable {
    case left, middle, right

    /// Far enough that you must turn to face it, near enough to see it set off.
    static let sideAngle: Float = 40 * .pi / 180

    /// Radians about the upright axis; positive turns to your left.
    var angle: Float {
        switch self {
        case .left: Self.sideAngle
        case .middle: 0
        case .right: -Self.sideAngle
        }
    }

    /// An offset from your head (+X right, -Z forward) swung round to this lane.
    func turned(_ offset: SIMD3<Float>) -> SIMD3<Float> {
        simd_quatf(angle: angle, axis: [0, 1, 0]).act(offset)
    }

    /// The lanes a throw may use after this one: never straight from one side to the other.
    var neighbours: [Lane] {
        switch self {
        case .left: [.left, .middle]
        case .middle: [.left, .middle, .right]
        case .right: [.middle, .right]
        }
    }
}
