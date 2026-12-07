import AVFAudio
import RealityKit
import os
import simd

/// Plays the dojo's effects as spatial audio from where they happen.
@MainActor
final class SoundPlayer {
    private static let logger = Logger(subsystem: "org.nvot.kendofruit", category: "SoundPlayer")

    /// Holds one emitter per effect; add it to the scene.
    let root = Entity()
    private let voices: [SoundEffect: (emitter: Entity, resource: AudioResource)]

    init() {
        var voices: [SoundEffect: (emitter: Entity, resource: AudioResource)] = [:]
        for effect in SoundEffect.allCases {
            do {
                let resource = try Self.resource(SoundSynth.samples(for: effect))
                let emitter = Entity()
                emitter.components.set(SpatialAudioComponent())
                voices[effect] = (emitter, resource)
            } catch {
                Self.logger.error("Could not build sound: \(error.localizedDescription)")
            }
        }
        self.voices = voices
        voices.values.forEach { root.addChild($0.emitter) }
    }

    func play(_ effect: SoundEffect, at position: SIMD3<Float>) {
        guard let voice = voices[effect] else { return }
        voice.emitter.position = position
        voice.emitter.playAudio(voice.resource)
    }

    private static func resource(_ samples: [Float]) throws -> AudioResource {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: SoundSynth.sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else {
            throw CocoaError(.featureUnsupported)
        }
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { channel.update(from: base, count: source.count) }
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return try AudioBufferResource(buffer: buffer)
    }
}
