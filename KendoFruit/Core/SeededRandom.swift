import simd

/// Small deterministic generator so fracture patterns and sounds are reproducible in tests.
nonisolated struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Float {
        Float.random(in: 0..<1, using: &self)
    }

    mutating func range(_ lower: Float, _ upper: Float) -> Float {
        lower + (upper - lower) * unit()
    }

    /// Uniformly distributed direction on the unit sphere.
    mutating func direction() -> SIMD3<Float> {
        let z = range(-1, 1)
        let angle = range(0, 2 * .pi)
        let r = sqrt(max(0, 1 - z * z))
        return [r * cos(angle), r * sin(angle), z]
    }

    /// Standard normal sample (Box–Muller).
    mutating func gaussian() -> Float {
        let u1 = max(unit(), 1e-7)
        let u2 = unit()
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }
}
