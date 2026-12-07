import RealityKit
import simd

/// Draws the slash trail from a fixed pool of glowing rods, so no meshes are built mid-swing.
@MainActor
final class SlashStreak {
    private static let segmentCount = 24

    let root = Entity()
    private var trail = SlashTrail()
    private let segments: [ModelEntity]

    init() {
        var glow = UnlitMaterial(color: Theme.accent)
        glow.blending = .transparent(opacity: 0.75)
        let mesh = MeshResource.generateCylinder(height: 1, radius: 0.022)
        segments = (0..<Self.segmentCount).map { _ in ModelEntity(mesh: mesh, materials: [glow]) }
        segments.forEach {
            $0.isEnabled = false
            root.addChild($0)
        }
    }

    func update(tip: SIMD3<Float>, tipSpeed: Float, time: Double) {
        trail = trail.updated(point: tip, tipSpeed: tipSpeed, time: time)
        let pairs = Array(zip(trail.samples, trail.samples.dropFirst()).suffix(Self.segmentCount))
        for (index, segment) in segments.enumerated() {
            guard index < pairs.count else {
                segment.isEnabled = false
                continue
            }
            let (older, newer) = pairs[index]
            let length = simd_distance(older.point, newer.point)
            guard length > 1e-3 else {
                segment.isEnabled = false
                continue
            }
            // Thinner as it ages, so the streak tapers away.
            let width = Float(max(1 - (time - newer.time) / SlashTrail.lifetime, 0.05))
            segment.position = (older.point + newer.point) / 2
            segment.orientation = simd_quatf(from: [0, 1, 0], to: (newer.point - older.point) / length)
            segment.scale = [width, length, width]
            segment.isEnabled = true
        }
    }
}
