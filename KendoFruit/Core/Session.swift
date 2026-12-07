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
    var isBomb = false
    var lane = Lane.middle
}

/// Decides what flies next, from where, and when.
nonisolated struct FruitSpawner: Sendable {
    static let firstDelay: Float = 0.8
    static let maximumJitter: Float = 0.06

    let level: Level
    let rng: SeededRandom
    let countdown: Float
    let lastWasBomb: Bool
    let lastLane: Lane

    init(seed: UInt64, level: Level = .medium) {
        self.init(level: level, rng: SeededRandom(seed: seed), countdown: Self.firstDelay, lastWasBomb: false,
                  lastLane: .middle)
    }

    private init(level: Level, rng: SeededRandom, countdown: Float, lastWasBomb: Bool, lastLane: Lane) {
        self.level = level
        self.rng = rng
        self.countdown = countdown
        self.lastWasBomb = lastWasBomb
        self.lastLane = lastLane
    }

    func advanced(by dt: Float, aliveCount: Int) -> (FruitSpawner, SpawnRequest?) {
        let remaining = countdown - dt
        // Hold the next throw until there is room for it.
        guard remaining <= 0, aliveCount < level.maxAlive else {
            return (FruitSpawner(level: level, rng: rng, countdown: max(remaining, 0), lastWasBomb: lastWasBomb,
                                 lastLane: lastLane), nil)
        }
        var generator = rng
        let request = makeRequest(using: &generator)
        return (FruitSpawner(level: level, rng: generator, countdown: level.spawnInterval,
                             lastWasBomb: request.isBomb, lastLane: request.lane), request)
    }

    private func makeRequest(using rng: inout SeededRandom) -> SpawnRequest {
        let kind = FruitKind.allCases[Int(rng.next() % UInt64(FruitKind.allCases.count))]
        let zone = StrikeZone.allCases[Int(rng.next() % UInt64(StrikeZone.allCases.count))]
        let limit = Self.maximumJitter
        let jitter = SIMD2(rng.range(-limit, limit), rng.range(-limit, limit))
        let roll = rng.range(-0.4, 0.4)
        let isBomb = rng.range(0, 1) < level.bombChance && !lastWasBomb
        // Only side levels draw a lane, so the other levels' throws are unchanged.
        let choices = lastLane.neighbours
        let lane = level.usesSides ? choices[Int(rng.next() % UInt64(choices.count))] : .middle
        return SpawnRequest(kind: kind, zone: zone, jitter: jitter, roll: roll, isBomb: isBomb, lane: lane)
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
