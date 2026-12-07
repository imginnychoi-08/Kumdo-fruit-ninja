import simd

/// Turns raw blade poses into a smoothed pose each frame, and remembers last frame's pose so the
/// cut test can sweep between the two. Immutable: each frame returns a new rig.
///
/// Any break in tracking starts the rig fresh. Otherwise the smoothing filter would glide from
/// the stale pose to the new one over several frames, and that glide looks exactly like a fast
/// swing, cutting things the real stick never touched.
nonisolated struct BladeRig: Sendable {
    /// A raw pose moving farther than this in one frame (≈ 27 m/s at 90 Hz) is a discontinuity:
    /// tracking snapped, or the solver switched between one- and two-handed grips.
    static let maximumFrameJump: Float = 0.3

    let hiltFilter: OneEuroFilter
    let tipFilter: OneEuroFilter
    let lastRaw: BladePose?
    let previous: BladePose?
    let current: BladePose?

    init() {
        self.init(hiltFilter: OneEuroFilter(), tipFilter: OneEuroFilter(), lastRaw: nil, previous: nil, current: nil)
    }

    private init(hiltFilter: OneEuroFilter, tipFilter: OneEuroFilter,
                 lastRaw: BladePose?, previous: BladePose?, current: BladePose?) {
        self.hiltFilter = hiltFilter
        self.tipFilter = tipFilter
        self.lastRaw = lastRaw
        self.previous = previous
        self.current = current
    }

    /// The previous and current pose when both exist, i.e. when a swing can be tested.
    var sweep: (from: BladePose, to: BladePose)? {
        guard let previous, let current else { return nil }
        return (previous, current)
    }

    /// Feeds one frame. `raw` is nil when the hands (or the stick) are not tracked.
    func updated(raw: BladePose?, dt: Float) -> BladeRig {
        guard let raw else { return BladeRig() }
        guard let lastRaw, !Self.isDiscontinuous(from: lastRaw, to: raw) else {
            return BladeRig().started(at: raw)
        }
        let hilt = hiltFilter.filtering(raw.hilt, dt: dt)
        let tip = tipFilter.filtering(raw.tip, dt: dt)
        let pose = BladePose(hilt: hilt.value ?? raw.hilt, tip: tip.value ?? raw.tip)
        return BladeRig(hiltFilter: hilt, tipFilter: tip, lastRaw: raw, previous: current, current: pose)
    }

    private func started(at raw: BladePose) -> BladeRig {
        BladeRig(hiltFilter: OneEuroFilter().filtering(raw.hilt, dt: 0),
                 tipFilter: OneEuroFilter().filtering(raw.tip, dt: 0),
                 lastRaw: raw, previous: nil, current: raw)
    }

    private static func isDiscontinuous(from a: BladePose, to b: BladePose) -> Bool {
        simd_distance(a.hilt, b.hilt) > maximumFrameJump || simd_distance(a.tip, b.tip) > maximumFrameJump
    }
}
