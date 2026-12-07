import RealityKit
import UIKit
import simd

/// The glossy, toy-like detail on fruit: beads, spikes, seeds, stems and leaves.
@MainActor
enum FruitDecorations {
    private static let bead = MeshResource.generateSphere(radius: 0.0105)
    private static let seed = MeshResource.generateSphere(radius: 0.0028)
    private static let leafBlade = MeshResource.generateSphere(radius: 0.5)
    private static let spike = MeshResource.generateCone(height: 0.032, radius: 0.011)
    private static let leafGreen = UIColor(red: 0.45, green: 0.78, blue: 0.18, alpha: 1)

    /// A shiny, candy-like surface.
    static func gloss(_ color: UIColor, roughness: Float = 0.18) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: roughness)
        material.clearcoat = 1.0
        material.clearcoatRoughness = 0.08
        material.emissiveColor = .init(color: color)
        material.emissiveIntensity = 0.12
        return material
    }

    /// Beads, spikes or seeds. Cut pieces keep the ones on their side.
    static func surface(for kind: FruitKind, on body: TargetBody) -> [Entity] {
        let mesh: MeshResource
        let color: UIColor
        switch kind {
        case .raspberry: (mesh, color) = (bead, DojoFactory.color(kind.skinColor))
        case .dragonfruit: (mesh, color) = (spike, leafGreen)
        case .strawberry: (mesh, color) = (seed, UIColor(red: 1, green: 0.85, blue: 0.3, alpha: 1))
        default: return []
        }
        let material = gloss(color)
        return FruitDetail.points(for: kind, on: body).map { point in
            let entity = ModelEntity(mesh: mesh, materials: [material])
            entity.position = point.position
            if kind == .dragonfruit {
                // Spikes lean up toward the top, like the real scales.
                let lean = simd_normalize(point.normal + SIMD3<Float>(0, 0.9, 0))
                entity.orientation = simd_quatf(from: [0, 1, 0], to: lean)
                entity.position += point.normal * 0.006
            }
            return entity
        }
    }

    /// Stems and leaves for whole fruit. They drop away when it is cut.
    static func crown(for kind: FruitKind) -> [Entity] {
        let top = kind.radii.y
        let leafMaterial = gloss(leafGreen, roughness: 0.3)
        func leaf(angle: Float, size: Float, lift: Float) -> Entity {
            let entity = ModelEntity(mesh: leafBlade, materials: [leafMaterial])
            let turn = simd_quatf(angle: angle, axis: [0, 1, 0])
            let tilt = simd_quatf(angle: lift, axis: [0, 0, 1])
            entity.orientation = turn * tilt
            entity.scale = [size, size * 0.2, size * 0.55]
            entity.position = SIMD3<Float>(0, top, 0) + (turn * tilt).act([size * 0.45, 0, 0])
            return entity
        }
        func stem() -> Entity {
            let brown = gloss(UIColor(red: 0.45, green: 0.28, blue: 0.12, alpha: 1), roughness: 0.4)
            let entity = ModelEntity(mesh: .generateCylinder(height: 0.03, radius: 0.0045), materials: [brown])
            entity.position = [0, top + 0.012, 0]
            return entity
        }
        func rosette(_ count: Int, size: Float, lift: Float) -> [Entity] {
            (0..<count).map { leaf(angle: Float($0) / Float(count) * 2 * .pi, size: size, lift: lift) }
        }
        switch kind {
        case .apple, .peach, .plum, .mango, .pear: return [stem(), leaf(angle: 0.4, size: 0.045, lift: 0.5)]
        case .watermelon: return [stem()]
        case .orange, .lemon: return [leaf(angle: 0.8, size: 0.04, lift: 0.25)]
        case .strawberry: return rosette(6, size: 0.032, lift: 0.1)
        case .raspberry: return rosette(5, size: 0.034, lift: 0.5)
        case .dragonfruit: return rosette(4, size: 0.04, lift: 1.1)
        case .pineapple: return rosette(7, size: 0.065, lift: 1.15)
        case .kiwi, .coconut: return []
        }
    }
}
