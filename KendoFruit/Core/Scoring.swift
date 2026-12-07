import simd

/// One successful cut, as the scorer sees it.
nonisolated struct CutResult: Sendable, Equatable {
    let kind: FruitKind
    /// Blade speed at the contact point, m/s.
    let speed: Float
    /// 0...1, see `SliceEngine.alignment`.
    let alignment: Float
    let zone: StrikeZone
    let timing: Timing
}

/// Immutable score state; every event returns a new board.
nonisolated struct ScoreBoard: Sendable, Equatable {
    /// Blade speed (m/s) that earns full speed credit.
    static let referenceSpeed: Float = 6
    static let maxComboSteps = 10
    static let comboStep: Float = 0.1
    static let bombPenalty = 200

    let score: Int
    let combo: Int
    let bestCombo: Int
    let cuts: Int
    let misses: Int
    let bombs: Int

    init(score: Int = 0, combo: Int = 0, bestCombo: Int = 0, cuts: Int = 0, misses: Int = 0, bombs: Int = 0) {
        self.score = score
        self.combo = combo
        self.bestCombo = bestCombo
        self.cuts = cuts
        self.misses = misses
        self.bombs = bombs
    }

    static func points(for cut: CutResult, combo: Int) -> Int {
        let speedFactor = min(max(cut.speed / referenceSpeed, 0.5), 1.5)
        let edgeFactor = 0.5 + 0.5 * min(max(cut.alignment, 0), 1)
        let comboFactor = 1 + Float(min(combo, maxComboSteps)) * comboStep
        return Int((Float(cut.kind.basePoints) * speedFactor * edgeFactor * comboFactor
            * cut.timing.pointsFactor).rounded())
    }

    func recording(_ cut: CutResult) -> ScoreBoard {
        let newCombo = combo + 1
        return ScoreBoard(score: score + Self.points(for: cut, combo: combo), combo: newCombo,
                          bestCombo: max(bestCombo, newCombo), cuts: cuts + 1, misses: misses, bombs: bombs)
    }

    func recordingMiss() -> ScoreBoard {
        ScoreBoard(score: score, combo: 0, bestCombo: bestCombo, cuts: cuts, misses: misses + 1, bombs: bombs)
    }

    /// Small extras, such as cutting a falling half again.
    func recordingBonus(_ points: Int) -> ScoreBoard {
        ScoreBoard(score: score + points, combo: combo, bestCombo: bestCombo, cuts: cuts, misses: misses,
                   bombs: bombs)
    }

    func recordingBomb() -> ScoreBoard {
        ScoreBoard(score: max(score - Self.bombPenalty, 0), combo: 0, bestCombo: bestCombo, cuts: cuts,
                   misses: misses, bombs: bombs + 1)
    }
}
