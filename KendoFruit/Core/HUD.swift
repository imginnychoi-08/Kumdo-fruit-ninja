import simd

/// What the in-view stats say.
nonisolated enum HUDText {
    static func clock(seconds: Int) -> String {
        let total = max(seconds, 0)
        let remainder = total % 60
        return "\(total / 60):\(remainder < 10 ? "0" : "")\(remainder)"
    }

    /// 0...1: full once a longer combo stops adding points.
    static func comboFraction(_ combo: Int) -> Double {
        min(max(Double(combo) / Double(ScoreBoard.maxComboSteps), 0), 1)
    }

    static func comboPrompt(_ combo: Int) -> String {
        if combo >= ScoreBoard.maxComboSteps { return "MAX COMBO!" }
        return combo > 0 ? "KEEP GOING!" : "CUT TO START"
    }
}

nonisolated extension FlightPath {
    /// Left and right edge points of a flat strip under the path, from launch to the strike point.
    func ribbon(width: Float, drop: Float, segments: Int) -> [SIMD3<Float>] {
        let across = simd_cross(strike - start, [0, 1, 0])
        let side = simd_length(across) > 1e-6 ? simd_normalize(across) * (width / 2) : [width / 2, 0, 0]
        return (0...segments).flatMap { i in
            let point = position(at: duration * Float(i) / Float(segments)) - SIMD3<Float>(0, drop, 0)
            return [point - side, point + side]
        }
    }
}
