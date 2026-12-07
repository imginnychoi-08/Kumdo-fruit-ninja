import simd

/// The three heights fruit flies at, and so the three heights you cut at.
nonisolated enum StrikeZone: String, Sendable, CaseIterable {
    case men, kote, chest

    /// Lead hand's distance in front of your head in chūdan, metres.
    static let handsForward: Float = 0.35
    /// The part of the stick that should meet the fruit, as a share of its reach.
    static let strikingPart: Float = 0.7
    /// Extra distance so you extend your arms to strike, as in kendo.
    static let reachOut: Float = 0.25
    static let strikeDistanceRange: ClosedRange<Float> = 1.0...1.55
    static let launchDistance: Float = 2.85

    var title: String {
        switch self {
        case .men: "Men"
        case .kote: "Kote"
        case .chest: "Chest"
        }
    }

    /// Sideways and height from your head, metres. Wrist cuts come in on your left.
    private var level: SIMD2<Float> {
        switch self {
        case .men: [0, -0.02]
        case .chest: [0.04, -0.38]
        case .kote: [-0.16, -0.6]
        }
    }

    /// Where to cut it (+X right, +Y up from head height, -Z forward): within reach of your stick.
    func strikeOffset(reach: Float) -> SIMD3<Float> {
        let distance = Self.handsForward + Self.reachOut + reach * Self.strikingPart
        let range = Self.strikeDistanceRange
        return [level.x, level.y, -min(max(distance, range.lowerBound), range.upperBound)]
    }

    /// Where the fruit sets off: the same spot, farther away.
    var launchOffset: SIMD3<Float> { [level.x, level.y, -Self.launchDistance] }
}

/// A gentle arc from far off through the strike point, and on past it.
nonisolated struct FlightPath: Sendable, Equatable {
    static let standardDuration: Float = 1.6
    static let arcHeight: Float = 0.1
    /// This long after the strike moment the fruit has got past you. It never reaches your face.
    static let graceAfterStrike: Float = 0.4

    let start: SIMD3<Float>
    let strike: SIMD3<Float>
    /// Seconds from launch to the strike point.
    let duration: Float

    func position(at time: Float) -> SIMD3<Float> {
        let s = time / duration
        return start + (strike - start) * s + SIMD3(0, 4 * Self.arcHeight * s * (1 - s), 0)
    }

    func velocity(at time: Float) -> SIMD3<Float> {
        let s = time / duration
        return (strike - start + SIMD3(0, 4 * Self.arcHeight * (1 - 2 * s), 0)) / duration
    }

    func hasPassed(at time: Float) -> Bool { time > duration + Self.graceAfterStrike }
}

/// How close to the strike moment a cut landed.
nonisolated enum Timing: Sendable, Equatable, CaseIterable {
    case perfect, good, early, late

    static let perfectWindow: Float = 0.09
    static let goodWindow: Float = 0.18

    /// Negative seconds mean the cut came before the fruit reached the strike point.
    static func judge(secondsFromStrike error: Float) -> Timing {
        if abs(error) <= perfectWindow { return .perfect }
        if abs(error) <= goodWindow { return .good }
        return error < 0 ? .early : .late
    }

    var title: String {
        switch self {
        case .perfect: "Perfect!"
        case .good: "Good"
        case .early: "Early"
        case .late: "Late"
        }
    }

    var pointsFactor: Float {
        switch self {
        case .perfect: 2
        case .good: 1.4
        case .early, .late: 1
        }
    }
}
