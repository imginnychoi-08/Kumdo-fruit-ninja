import simd

nonisolated enum SafetyStatus: Sendable, Equatable {
    case safe, nearEdge, outside
}

/// The spot you started on. Stepping in during strikes is normal (fumikomi), but drifting
/// far from it means the clear space you checked is no longer around you.
nonisolated struct PracticeCircle: Sendable, Equatable {
    static let defaultRadius: Float = 0.6
    static let warningFraction: Float = 0.75

    let center: SIMD3<Float>
    let radius: Float

    init(center: SIMD3<Float>, radius: Float = defaultRadius) {
        self.center = center
        self.radius = radius
    }

    func status(head: SIMD3<Float>) -> SafetyStatus {
        let distance = simd_length(SIMD2(head.x - center.x, head.z - center.z))
        if distance > radius { return .outside }
        if distance > radius * Self.warningFraction { return .nearEdge }
        return .safe
    }
}

/// One fruit to send flying.
nonisolated struct SpawnRequest: Sendable, Equatable {
    let kind: FruitKind
    let zone: StrikeZone
    /// Small sideways and height variation of the strike point, metres.
    let jitter: SIMD2<Float>
    /// Rotation about the player's forward axis, radians.
    let roll: Float
}

/// Decides which fruit flies next, from where, and when.
nonisolated struct FruitSpawner: Sendable {
    static let interval: Float = 1.9
    static let firstDelay: Float = 0.8
    static let maxAlive = 2
    static let maximumJitter: Float = 0.06

    let rng: SeededRandom
    let countdown: Float

    init(seed: UInt64) {
        self.init(rng: SeededRandom(seed: seed), countdown: Self.firstDelay)
    }

    private init(rng: SeededRandom, countdown: Float) {
        self.rng = rng
        self.countdown = countdown
    }

    func advanced(by dt: Float, aliveCount: Int) -> (FruitSpawner, SpawnRequest?) {
        let remaining = countdown - dt
        guard remaining <= 0 else { return (FruitSpawner(rng: rng, countdown: remaining), nil) }
        // Hold the next fruit until one is gone.
        guard aliveCount < Self.maxAlive else { return (FruitSpawner(rng: rng, countdown: 0), nil) }
        var generator = rng
        let request = Self.makeRequest(using: &generator)
        return (FruitSpawner(rng: generator, countdown: Self.interval), request)
    }

    private static func makeRequest(using rng: inout SeededRandom) -> SpawnRequest {
        let kind = FruitKind.allCases[Int(rng.next() % UInt64(FruitKind.allCases.count))]
        let zone = StrikeZone.allCases[Int(rng.next() % UInt64(StrikeZone.allCases.count))]
        let jitter = SIMD2(rng.range(-maximumJitter, maximumJitter), rng.range(-maximumJitter, maximumJitter))
        return SpawnRequest(kind: kind, zone: zone, jitter: jitter, roll: rng.range(-0.4, 0.4))
    }
}

/// The "3, 2, 1" before a session starts.
nonisolated struct Countdown: Sendable, Equatable {
    static let duration: Float = 3

    let remaining: Float

    init(remaining: Float = duration) {
        self.remaining = remaining
    }

    var isFinished: Bool { remaining <= 0 }
    /// The number to show: 3, 2, 1, then 0 once finished.
    var secondsLeft: Int { max(Int(remaining.rounded(.up)), 0) }

    func advanced(by dt: Float) -> Countdown {
        Countdown(remaining: remaining - dt)
    }
}
