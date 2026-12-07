import simd

/// Scripted cuts for the simulator (which has no hand tracking), launched with `-demo`.
enum DemoSwing {
    static let raisedAngle: Float = 1.75
    static let followThrough: Float = 0.6
    /// Radians per second.
    static let swingSpeed: Float = 6

    /// Waits overhead, then cuts through the next strike point at its strike moment.
    static func pose(next: (secondsLeft: Float, point: SIMD3<Float>)?,
                     head: simd_float4x4, reach: Float) -> BladePose {
        let forward = flatForward(of: head)
        let right = simd_cross(forward, [0, 1, 0])
        let base = head.translation + forward * (StrikeZone.handsForward + StrikeZone.reachOut) + [0, -0.3, 0]
        let sideways = next.map { simd_dot($0.point - base, right) } ?? 0
        let hilt = base + right * sideways
        var angle = raisedAngle // radians above the forward direction
        if let next {
            let offset = next.point - hilt
            let strikeAngle = atan2(offset.y, simd_dot(offset, forward))
            angle = min(max(strikeAngle + next.secondsLeft * swingSpeed, strikeAngle - followThrough), raisedAngle)
        }
        let direction = forward * cos(angle) + [0, sin(angle), 0]
        return BladePose(hilt: hilt, tip: hilt + simd_normalize(direction) * reach)
    }

    static func flatForward(of head: simd_float4x4) -> SIMD3<Float> {
        let forward = -SIMD3(head.columns.2.x, 0, head.columns.2.z)
        return simd_length(forward) > 0.01 ? simd_normalize(forward) : [0, 0, -1]
    }
}
