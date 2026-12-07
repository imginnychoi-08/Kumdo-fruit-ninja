import Foundation
import simd

/// One Euro filter (Casiez et al. 2012): smooths jitter when the stick is nearly still, and
/// barely lags when it is swung fast, because the cutoff rises with speed.
nonisolated struct OneEuroFilter: Sendable {
    let minCutoff: Float
    let beta: Float
    let derivativeCutoff: Float
    let value: SIMD3<Float>?
    let derivative: SIMD3<Float>

    /// A high derivative cutoff lets the speed estimate (and so the cutoff) rise within a few
    /// frames of a strike starting. Tune on device.
    init(minCutoff: Float = 4, beta: Float = 15, derivativeCutoff: Float = 20) {
        self.init(minCutoff: minCutoff, beta: beta, derivativeCutoff: derivativeCutoff, value: nil, derivative: .zero)
    }

    private init(minCutoff: Float, beta: Float, derivativeCutoff: Float, value: SIMD3<Float>?, derivative: SIMD3<Float>) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.derivativeCutoff = derivativeCutoff
        self.value = value
        self.derivative = derivative
    }

    func filtering(_ sample: SIMD3<Float>, dt: Float) -> OneEuroFilter {
        guard let previous = value, dt > 0 else { return with(value: sample, derivative: .zero) }
        let rawDerivative = (sample - previous) / dt
        let smoothedDerivative = derivative + Self.alpha(cutoff: derivativeCutoff, dt: dt) * (rawDerivative - derivative)
        let cutoff = minCutoff + beta * simd_length(smoothedDerivative)
        let filtered = previous + Self.alpha(cutoff: cutoff, dt: dt) * (sample - previous)
        return with(value: filtered, derivative: smoothedDerivative)
    }

    /// Forgets history, e.g. after tracking is lost, so the blade does not glide from a stale pose.
    func reset() -> OneEuroFilter { with(value: nil, derivative: .zero) }

    private func with(value: SIMD3<Float>?, derivative: SIMD3<Float>) -> OneEuroFilter {
        OneEuroFilter(minCutoff: minCutoff, beta: beta, derivativeCutoff: derivativeCutoff,
                      value: value, derivative: derivative)
    }

    private static func alpha(cutoff: Float, dt: Float) -> Float {
        let tau = 1 / (2 * Float.pi * cutoff)
        return 1 / (1 + tau / dt)
    }
}

/// Detects the player holding a pose still (used to capture the stick calibration hands-free,
/// since both hands are busy holding the stick).
nonisolated struct StillnessDetector: Sendable, Equatable {
    /// Points may wander this far (metres) from where they settled; hand tracking jitters a few mm.
    static let tolerance: Float = 0.02
    static let requiredDuration: Float = 0.7

    let stillTime: Float
    let anchorPoints: [SIMD3<Float>]

    init() {
        self.init(stillTime: 0, anchorPoints: [])
    }

    private init(stillTime: Float, anchorPoints: [SIMD3<Float>]) {
        self.stillTime = stillTime
        self.anchorPoints = anchorPoints
    }

    var progress: Float { min(stillTime / Self.requiredDuration, 1) }
    var isComplete: Bool { stillTime >= Self.requiredDuration }

    func updated(with points: [SIMD3<Float>], dt: Float) -> StillnessDetector {
        guard points.count == anchorPoints.count, !points.isEmpty else {
            return StillnessDetector(stillTime: 0, anchorPoints: points)
        }
        let wandered = zip(points, anchorPoints).contains { simd_distance($0, $1) > Self.tolerance }
        return wandered ? StillnessDetector(stillTime: 0, anchorPoints: points)
                        : StillnessDetector(stillTime: stillTime + dt, anchorPoints: anchorPoints)
    }
}

/// Forgives short gaps in hand tracking: fingers wrapped round a stick are often hidden for a few
/// frames, which should not restart a calibration.
nonisolated struct DropoutTolerance: Sendable, Equatable {
    static let limit: Float = 0.4

    let missingTime: Float

    init(missingTime: Float = 0) {
        self.missingTime = missingTime
    }

    var isExpired: Bool { missingTime >= Self.limit }

    func missing(for dt: Float) -> DropoutTolerance {
        DropoutTolerance(missingTime: missingTime + dt)
    }
}
