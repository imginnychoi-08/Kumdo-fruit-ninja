import Foundation

/// Every sound the dojo makes.
nonisolated enum SoundEffect: CaseIterable, Sendable {
    case launch, swing, slice, perfect, miss, beep, go, captured
}

/// Synthesises the effects as mono samples, so the app ships no audio files.
nonisolated enum SoundSynth {
    static let sampleRate: Double = 44_100
    /// Fade at both ends, so no effect starts or stops with a click.
    private static let fade: Double = 0.005

    static func samples(for effect: SoundEffect) -> [Float] {
        switch effect {
        case .launch: render(0.12) { t, p, _ in 0.35 * sine(300 + 500 * p, t) * (1 - p) }
        case .swing: render(0.22) { _, p, noise in 0.7 * noise.low(0.04 + 0.2 * bell(p)) * bell(p) }
        case .slice: render(0.2) { t, p, noise in
            (0.8 * noise.high(0.35) + 0.4 * sine(140, t)) * decay(p, 6)
        }
        case .perfect: render(0.45) { t, p, _ in
            (0.3 * sine(1318, t) + 0.25 * sine(1976, t)) * decay(p, 4)
        }
        case .miss: render(0.25) { t, p, _ in 0.5 * sine(150 - 60 * p, t) * decay(p, 3) }
        case .beep: render(0.12) { t, _, _ in 0.35 * sine(660, t) }
        case .go: render(0.3) { t, p, _ in 0.4 * sine(990, t) * decay(p, 2) }
        case .captured: render(0.18) { t, p, _ in 0.35 * sine(p < 0.5 ? 880 : 1320, t) }
        }
    }

    /// Deterministic white noise with one-pole filters.
    private struct Noise {
        private var rng = SeededRandom(seed: 7)
        private var smoothed: Float = 0

        mutating func low(_ amount: Float) -> Float {
            smoothed += amount * (rng.range(-1, 1) - smoothed)
            return smoothed * 2
        }

        mutating func high(_ amount: Float) -> Float {
            let white = rng.range(-1, 1)
            smoothed += amount * (white - smoothed)
            return white - smoothed
        }
    }

    private static func render(_ duration: Double,
                               _ voice: (_ time: Float, _ progress: Float, _ noise: inout Noise) -> Float) -> [Float] {
        let count = Int(duration * sampleRate)
        var noise = Noise()
        return (0..<count).map { i in
            let time = Double(i) / sampleRate
            let edge = min(time, Double(count - 1 - i) / sampleRate)
            let envelope = Float(min(edge / fade, 1))
            let value = voice(Float(time), Float(i) / Float(count), &noise)
            return min(max(value * envelope, -1), 1)
        }
    }

    private static func sine(_ frequency: Float, _ time: Float) -> Float { sin(2 * .pi * frequency * time) }
    private static func bell(_ progress: Float) -> Float { sin(.pi * progress) }
    private static func decay(_ progress: Float, _ rate: Float) -> Float { exp(-rate * progress) }
}

/// Notices the start of a swing from the tip's speed.
nonisolated struct SwingDetector: Sendable, Equatable {
    /// Metres per second.
    static let startSpeed: Float = 4
    static let rearmSpeed: Float = 2

    let isSwinging: Bool
    let didStartSwing: Bool

    init(isSwinging: Bool = false, didStartSwing: Bool = false) {
        self.isSwinging = isSwinging
        self.didStartSwing = didStartSwing
    }

    func updated(tipSpeed: Float) -> SwingDetector {
        if isSwinging {
            return SwingDetector(isSwinging: tipSpeed > Self.rearmSpeed)
        }
        let starts = tipSpeed >= Self.startSpeed
        return SwingDetector(isSwinging: starts, didStartSwing: starts)
    }
}
