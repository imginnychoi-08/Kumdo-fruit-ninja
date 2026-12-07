import simd

/// Whether you are going for a cut.
nonisolated enum Reach {
    /// Hands this far in front of your head (level distance) count as reaching out.
    static let extendedHands: Float = 0.47
    /// Metres per second at the tip.
    static let swingSpeed: Float = 2

    static func isReaching(_ blade: BladePose, head: SIMD3<Float>, tipSpeed: Float) -> Bool {
        let out = SIMD2(blade.hilt.x - head.x, blade.hilt.z - head.z)
        return simd_length(out) >= extendedHands || tipSpeed >= swingSpeed
    }
}

/// The recent path of the shinai's tip while it moves fast, newest last.
nonisolated struct SlashTrail: Sendable, Equatable {
    struct Sample: Sendable, Equatable {
        let point: SIMD3<Float>
        let time: Double
    }

    static let lifetime: Double = 0.2

    var samples: [Sample] = []

    func updated(point: SIMD3<Float>, tipSpeed: Float, time: Double) -> SlashTrail {
        let recent = samples.filter { time - $0.time <= Self.lifetime }
        guard tipSpeed >= Reach.swingSpeed else { return SlashTrail(samples: recent) }
        return SlashTrail(samples: recent + [Sample(point: point, time: time)])
    }
}
