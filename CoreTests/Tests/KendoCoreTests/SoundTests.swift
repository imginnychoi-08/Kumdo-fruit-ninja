import Testing
@testable import KendoCore

struct SoundSynthTests {
    @Test("every effect is audible, never clips and starts and ends quietly", arguments: SoundEffect.allCases)
    func samples(effect: SoundEffect) throws {
        let samples = SoundSynth.samples(for: effect)
        let peak = try #require(samples.map { abs($0) }.max())
        #expect(peak > 0.1 && peak <= 1)
        #expect(abs(try #require(samples.first)) < 0.05)
        #expect(abs(try #require(samples.last)) < 0.05)
    }
}

struct SwingDetectorTests {
    @Test("one whoosh per swing: it re-arms only after the blade slows down")
    func rearm() {
        var detector = SwingDetector()
        let heard = [Float(1), 5, 6, 3, 5, 1, 5].map { speed in
            detector = detector.updated(tipSpeed: speed)
            return detector.didStartSwing
        }
        #expect(heard == [false, true, false, false, false, false, true])
    }
}

struct ChopSoundTests {
    @Test("cuts and swings hit sharply and die away, like a chop",
          arguments: [SoundEffect.slice, SoundEffect.swing])
    func frontLoaded(effect: SoundEffect) {
        let samples = SoundSynth.samples(for: effect)
        func energy(_ part: ArraySlice<Float>) -> Float { part.reduce(0) { $0 + $1 * $1 } }
        #expect(energy(samples.prefix(samples.count / 4)) > 0.85 * energy(samples[...]))
    }
}
