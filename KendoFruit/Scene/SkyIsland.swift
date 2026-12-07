import RealityKit
import UIKit
import os
import simd

/// The setting around you: a see-through sky with floating islands, clouds, targets and an airship.
/// Everything sits well beyond your practice circle and the floor stays nearly clear.
@MainActor
final class SkyIsland {
    private static let logger = Logger(subsystem: "org.nvot.kendofruit", category: "SkyIsland")
    private static let domeRadius: Float = 14
    private static let fadeRate: Float = 4

    /// The sky is order 0; anything that must read clearly in front of it takes a higher order.
    private static let sorting = ModelSortGroup(depthPass: nil)

    static func drawAboveSky(_ entity: Entity) {
        entity.components.set(ModelSortGroupComponent(group: sorting, order: 1))
    }

    let root = Entity()
    private var floaters: [(entity: Entity, height: Float, phase: Float)] = []
    private var opacity: Float = 0

    private let grass = paint(0.45, 0.57, 0.38)
    private let rock = paint(0.62, 0.55, 0.47)
    private let wood = paint(0.45, 0.31, 0.20)
    private let leaves = paint(0.33, 0.48, 0.30)
    private let canvas = paint(0.83, 0.66, 0.50)
    private let cloud = paint(0.95, 0.96, 0.98)
    private let red = paint(0.72, 0.28, 0.24)

    init() {
        root.components.set(OpacityComponent(opacity: 0))
        addSky()
        addCloudSea()
        addIsland(at: [-4.8, 0.3, -6.5], size: 1.5)
        addIsland(at: [7.8, 0.3, -4.5], size: 1.2)
        addIsland(at: [-7, 1.8, 2.5], size: 1.0)
        addIsland(at: [5, 0.1, 5.5], size: 1.3)
        addBridge(from: [-3.6, 0.35, -6], to: [-1.6, 0.05, -8.5])
        addAirship(at: [-3.8, 4.8, -9])
        for spot in [SIMD3<Float>(-5.5, 2.2, -4), [1.8, 4.4, -9], [7, 2.6, 0]] { addTarget(at: spot) }
        for (spot, size) in [(SIMD3<Float>(3, 4.2, -9), Float(0.8)), ([-7, 3.4, -5], 0.9),
                             ([8, 3, 1], 0.7), ([-3, 4.5, 7], 1.0)] { addCloud(at: spot, size: size) }
    }

    /// Centres the setting on where you stand, with the airship ahead of you.
    func place(origin: SIMD3<Float>, yaw: simd_quatf) {
        root.position = [origin.x, 0, origin.z]
        root.orientation = yaw
    }

    func update(target: Float, time: TimeInterval, dt: Float) {
        opacity += (target - opacity) * min(dt * Self.fadeRate, 1)
        root.components.set(OpacityComponent(opacity: opacity))
        for floater in floaters {
            floater.entity.position.y = floater.height + sin(Float(time) * 0.4 + floater.phase) * 0.08
        }
    }

    // MARK: - Pieces

    private static func paint(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> SimpleMaterial {
        SimpleMaterial(color: UIColor(red: r, green: g, blue: b, alpha: 1), roughness: 1, isMetallic: false)
    }

    private func part(_ mesh: MeshResource, _ material: SimpleMaterial, at position: SIMD3<Float>,
                      in parent: Entity) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        parent.addChild(entity)
        return entity
    }

    private func float(_ entity: Entity) {
        root.addChild(entity)
        floaters.append((entity, entity.position.y, Float(floaters.count) * 1.7))
    }

    /// A gradient that is thickest overhead and almost clear underfoot.
    private func addSky() {
        let size = CGSize(width: 4, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [UIColor(red: 0.12, green: 0.24, blue: 0.52, alpha: 0.80),
                          UIColor(red: 0.24, green: 0.42, blue: 0.68, alpha: 0.64),
                          UIColor(red: 0.58, green: 0.66, blue: 0.78, alpha: 0.56),
                          UIColor(red: 0.36, green: 0.42, blue: 0.54, alpha: 0.18)].map(\.cgColor)
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                            locations: [0, 0.35, 0.52, 0.72]) else { return }
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height),
                                                 options: [.drawsAfterEndLocation])
        }
        do {
            guard let cgImage = image.cgImage else { throw CocoaError(.featureUnsupported) }
            let texture = try TextureResource(image: cgImage, options: .init(semantic: .color))
            var material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(texture))
            material.blending = .transparent(opacity: 1.0)
            let dome = ModelEntity(mesh: .generateSphere(radius: Self.domeRadius), materials: [material])
            dome.scale = [-1, 1, 1] // seen from inside
            // Drawn first, so trails, bubbles and the shinai sit on top of it.
            dome.components.set(ModelSortGroupComponent(group: Self.sorting, order: 0))
            root.addChild(dome)
        } catch {
            Self.logger.error("Sky failed: \(error.localizedDescription)")
        }
    }

    private func addCloud(at position: SIMD3<Float>, size: Float) {
        let group = Entity()
        group.position = position
        let puff = MeshResource.generateSphere(radius: 0.5)
        for (offset, scale) in [(SIMD3<Float>.zero, Float(1)), ([0.55, -0.08, 0.1], 0.75),
                                ([-0.6, -0.1, 0], 0.7), ([0.15, 0.22, -0.1], 0.65)] {
            let entity = part(puff, cloud, at: offset * size, in: group)
            entity.scale = SIMD3(1, 0.65, 0.8) * scale * size
        }
        float(group)
    }

    /// Low banks of cloud far off, so the islands seem to float.
    private func addCloudSea() {
        // Nothing straight ahead (index 12), where fruit comes from.
        for i in 0..<16 where i != 12 {
            let angle = Float(i) / 16 * 2 * .pi
            let distance: Float = i % 2 == 0 ? 10 : 11.5
            addCloud(at: [cos(angle) * distance, -1.1 + Float(i % 3) * 0.2, sin(angle) * distance], size: 1.6)
        }
    }

    private func addIsland(at position: SIMD3<Float>, size: Float) {
        let island = Entity()
        island.position = position
        _ = part(.generateCylinder(height: 0.22 * size, radius: size), grass, at: .zero, in: island)
        let base = part(.generateCone(height: 1.3 * size, radius: 0.97 * size), rock,
                        at: [0, -0.76 * size, 0], in: island)
        base.orientation = simd_quatf(angle: .pi, axis: [1, 0, 0])
        for (x, z, height) in [(Float(-0.4), Float(-0.2), Float(0.8)), (0.3, -0.45, 0.6), (0.5, 0.3, 0.45)] {
            let foot = SIMD3<Float>(x * size, 0.11 * size, z * size)
            _ = part(.generateCylinder(height: 0.2 * size, radius: 0.05 * size), wood,
                     at: foot + [0, 0.1 * size, 0], in: island)
            _ = part(.generateCone(height: height * size, radius: 0.24 * size), leaves,
                     at: foot + [0, (0.2 + height / 2) * size, 0], in: island)
        }
        for (x, z) in [(Float(-0.1), Float(0.55)), (0.65, -0.1)] {
            let stone = part(.generateSphere(radius: 0.16 * size), rock, at: [x * size, 0.14 * size, z * size],
                             in: island)
            stone.scale = [1.2, 0.7, 1]
        }
        float(island)
    }

    private func addBridge(from start: SIMD3<Float>, to end: SIMD3<Float>) {
        let span = end - start
        let turn = simd_quatf(angle: atan2(span.x, span.z), axis: [0, 1, 0])
        for i in 0...9 {
            let t = Float(i) / 9
            let sag = SIMD3<Float>(0, -0.3 * 4 * t * (1 - t), 0)
            let plank = part(.generateBox(width: 0.8, height: 0.05, depth: 0.26), wood,
                             at: start + span * t + sag, in: root)
            plank.orientation = turn
        }
    }

    private func addAirship(at position: SIMD3<Float>) {
        let ship = Entity()
        ship.position = position
        let envelope = part(.generateSphere(radius: 1), canvas, at: .zero, in: ship)
        envelope.scale = [2.1, 0.85, 0.85]
        for x in [Float(-1.1), 0, 1.1] {
            let radius = 0.86 * (1 - (x / 2.1) * (x / 2.1)).squareRoot()
            let band = part(.generateCylinder(height: 0.07, radius: radius), wood, at: [x, 0, 0], in: ship)
            band.orientation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        }
        let spar = part(.generateCylinder(height: 1, radius: 0.045), wood, at: [-2.5, 0, 0], in: ship)
        spar.orientation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        _ = part(.generateBox(width: 1.5, height: 0.35, depth: 0.5), wood, at: [0, -1.35, 0], in: ship)
        for x in [Float(-0.6), 0.6] {
            _ = part(.generateCylinder(height: 0.55, radius: 0.015), wood, at: [x, -0.95, 0], in: ship)
        }
        _ = part(.generateBox(width: 0.6, height: 1.1, depth: 0.05), red, at: [2, 0.25, 0], in: ship)
        float(ship)
    }

    /// A round red-and-white target facing you.
    private func addTarget(at position: SIMD3<Float>) {
        let target = Entity()
        target.position = position
        for (index, radius) in [Float(0.42), 0.29, 0.14].enumerated() {
            let disc = part(.generateCylinder(height: 0.06 + Float(index) * 0.012, radius: radius),
                            index == 1 ? cloud : red, at: .zero, in: target)
            disc.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        }
        let toward = simd_normalize(SIMD3(-position.x, 0, -position.z))
        target.orientation = simd_quatf(from: [0, 0, 1], to: toward)
        float(target)
    }
}
