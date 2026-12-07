/// How strongly the sky island covers your room (0 is not at all).
nonisolated enum Backdrop {
    static func opacity(isCalibrating: Bool, safety: SafetyStatus) -> Float {
        switch safety {
        case .outside: 0.05
        case .nearEdge: 0.35
        case .safe: isCalibrating ? 0.3 : 1
        }
    }
}

/// The stars on the results card: the share of throws you handled cleanly.
nonisolated enum StarRating {
    static func stars(for board: ScoreBoard) -> Double {
        let total = board.cuts + board.misses + board.bombs
        guard total > 0 else { return 0 }
        return (Double(board.cuts) / Double(total) * 6).rounded() / 2
    }
}
