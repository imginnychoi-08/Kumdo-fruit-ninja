import Foundation

/// How hard the dojo is.
nonisolated enum Level: String, CaseIterable, Identifiable, Sendable {
    case easy, medium, master, impossible

    var id: String { rawValue }
    var title: String { self == .master ? "Hard" : rawValue.capitalized }

    /// Seconds from launch to the strike point: shorter is faster.
    var flightDuration: Float {
        switch self {
        case .easy: 2.3
        case .medium: FlightPath.standardDuration
        case .master: 1.05
        case .impossible: 0.9
        }
    }

    var spawnInterval: Float {
        switch self {
        case .easy: 2.5
        case .medium: 1.9
        case .master: 1.25
        case .impossible: 1.1
        }
    }

    var maxAlive: Int { self == .master || self == .impossible ? 3 : 2 }

    /// Whether throws also come from your left and right.
    var usesSides: Bool { self == .impossible }

    /// Share of throws that are bombs.
    var bombChance: Float {
        switch self {
        case .easy: 0.1
        case .medium: 0.18
        case .master: 0.28
        case .impossible: 0.3
        }
    }
}
