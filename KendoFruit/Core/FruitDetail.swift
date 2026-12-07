import simd

/// Where the raised detail (beads, spikes, seeds) sits on a fruit or a cut piece of one.
nonisolated enum FruitDetail {
    struct Point: Sendable, Equatable {
        let position: SIMD3<Float>
        /// Outward from the skin.
        let normal: SIMD3<Float>
    }

    /// Detail this close to a cut face would stick out through it.
    private static let cutMargin: Float = 0.004
    private static let goldenAngle: Float = 2.399963

    private static func count(for kind: FruitKind) -> Int {
        switch kind {
        case .raspberry: 52
        case .dragonfruit: 22
        case .strawberry: 34
        default: 0
        }
    }

    /// Evenly spread over the skin, leaving out whatever has been cut away.
    static func points(for kind: FruitKind, on body: TargetBody) -> [Point] {
        let total = count(for: kind)
        guard total > 0, case let .ellipsoid(center, radii) = body.surface else { return [] }
        return (0..<total).compactMap { index -> Point? in
            let y = 1 - 2 * (Float(index) + 0.5) / Float(total)
            let ring = (1 - y * y).squareRoot()
            let angle = Float(index) * goldenAngle
            // The strawberry narrows toward the bottom, matching its solid.
            let width: Float = kind == .strawberry ? 0.8 + 0.25 * y : 1
            let unit = SIMD3(cos(angle) * ring * width, y, sin(angle) * ring * width)
            let position = center + unit * radii
            guard body.cuts.allSatisfy({ $0.signedDistance(position) < -cutMargin }) else { return nil }
            return Point(position: position, normal: simd_normalize((position - center) / (radii * radii)))
        }
    }
}
