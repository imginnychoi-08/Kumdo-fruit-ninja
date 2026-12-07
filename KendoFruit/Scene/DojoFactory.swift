import RealityKit
import UIKit
import simd

/// A fruit on its way to you, and the ring that shows when to cut it.
struct FlightComponent: Component {
    let path: FlightPath
    let zone: StrikeZone
    let launchTime: TimeInterval
    let ring: Entity
}

/// Something the blade can cut: a flying fruit or a falling piece of one.
struct TargetComponent: Component {
    let kind: FruitKind
    let body: TargetBody
    let isPiece: Bool
    let birthTime: TimeInterval
    /// How many cuts deep this piece is (0 for a fresh target).
    let cutDepth: Int
}

/// Score popups and timing rings: they live briefly and are never cut.
struct DebrisComponent: Component {
    let birthTime: TimeInterval
    let lifetime: TimeInterval
}

/// Builds the dojo's entities and materials.
@MainActor
enum DojoFactory {
    static let fruitDensity: Float = 950   // kg/m³, roughly water-heavy fruit
    static let ringWidth: Float = 0.03

    // MARK: - Materials

    /// Index 0 is the skin, index 1 the fresh cut face (matching `FaceKind` raw values).
    static func materials(for kind: FruitKind) -> [any RealityKit.Material] {
        var skin = PhysicallyBasedMaterial()
        skin.baseColor = .init(tint: color(kind.skinColor))
        skin.roughness = kind == .apple || kind == .plum ? 0.25 : 0.55
        skin.specular = 0.5
        var flesh = PhysicallyBasedMaterial()
        flesh.baseColor = .init(tint: color(kind.fleshColor))
        flesh.roughness = 0.75
        flesh.specular = 0.6
        return [skin, flesh]
    }

    static func color(_ rgb: SIMD3<Float>, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: alpha)
    }

    static func mesh(from geometry: ShardGeometry) throws -> MeshResource {
        var descriptor = MeshDescriptor(name: "cut")
        descriptor.positions = MeshBuffers.Positions(geometry.positions)
        descriptor.normals = MeshBuffers.Normals(geometry.normals)
        descriptor.primitives = .triangles(geometry.indices)
        descriptor.materials = .perFace(geometry.triangleKinds.map(\.rawValue))
        return try MeshResource.generate(from: [descriptor])
    }

    // MARK: - Targets and pieces

    /// A whole fruit. It has no physics body: the dojo flies it and the blade test finds it.
    static func makeTarget(kind: FruitKind, body: TargetBody, time: TimeInterval) throws -> ModelEntity {
        let entity = ModelEntity(mesh: try mesh(from: body.geometry()), materials: materials(for: kind))
        entity.name = kind.title
        entity.components.set(TargetComponent(kind: kind, body: body, isPiece: false, birthTime: time, cutDepth: 0))
        decorations(for: kind).forEach { entity.addChild($0) }
        return entity
    }

    /// A falling half: real mass, gravity, bounces on the floor, and can be cut again.
    static func makePiece(kind: FruitKind, body: TargetBody, cutDepth: Int, time: TimeInterval) throws -> ModelEntity {
        let geometry = body.geometry()
        let entity = ModelEntity(mesh: try mesh(from: geometry), materials: materials(for: kind))
        addDynamicBody(to: entity, geometry: geometry)
        entity.components.set(TargetComponent(kind: kind, body: body, isPiece: true, birthTime: time, cutDepth: cutDepth))
        return entity
    }

    /// Stems and leaves, so whole fruit is recognisable. They drop away when it is cut.
    private static func decorations(for kind: FruitKind) -> [Entity] {
        let top = kind.radii.y
        let leaf = UnlitMaterial(color: UIColor(red: 0.2, green: 0.55, blue: 0.15, alpha: 1))
        func stem() -> Entity {
            let entity = ModelEntity(mesh: .generateCylinder(height: 0.025, radius: 0.004),
                                     materials: [UnlitMaterial(color: .brown)])
            entity.position = [0, top + 0.01, 0]
            return entity
        }
        switch kind {
        case .apple, .watermelon, .peach, .plum:
            return [stem()]
        case .strawberry:
            return (0..<5).map { i in
                let angle = Float(i) / 5 * 2 * .pi
                let sepal = ModelEntity(mesh: .generateBox(width: 0.032, height: 0.004, depth: 0.012, cornerRadius: 0.002),
                                        materials: [leaf])
                sepal.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
                sepal.position = [cos(angle) * 0.014, top, -sin(angle) * 0.014]
                return sepal
            }
        case .orange, .lemon, .kiwi:
            return []
        }
    }

    private static func addDynamicBody(to entity: ModelEntity, geometry: ShardGeometry) {
        let shape = ShapeResource.generateConvex(from: geometry.hullPoints(maxCount: 32))
        let material = PhysicsMaterialResource.generate(staticFriction: 0.5, dynamicFriction: 0.4,
                                                        restitution: 0.15)
        var body = PhysicsBodyComponent(shapes: [shape], density: fruitDensity, material: material, mode: .dynamic)
        body.isContinuousCollisionDetectionEnabled = true
        body.linearDamping = 0.05
        body.angularDamping = 0.1
        entity.components.set(body)
        entity.components.set(CollisionComponent(shapes: [shape]))
    }

    /// An invisible floor at the immersive space's origin (the floor under you), so pieces land.
    static func makeFloor() -> Entity {
        let entity = Entity()
        let shape = ShapeResource.generateBox(width: 30, height: 0.02, depth: 30)
        entity.position = [0, -0.01, 0]
        entity.components.set(CollisionComponent(shapes: [shape]))
        entity.components.set(PhysicsBodyComponent(shapes: [shape], mass: 0, mode: .static))
        return entity
    }

    // MARK: - Blade, ring, markers

    private static let handleLength: Float = 0.28
    /// The guard sits just beyond the stick hand.
    private static let guardOffset: Float = 0.07
    private static let tipCapLength: Float = 0.06

    /// A shinai along +Y with its origin at the stick hand. `layOutShinai` sets its length.
    static func makeShinai() -> Entity {
        func material(_ color: UIColor) -> UnlitMaterial {
            var material = UnlitMaterial(color: color)
            material.blending = .transparent(opacity: 0.85)
            return material
        }
        let leather = material(UIColor(red: 0.93, green: 0.9, blue: 0.82, alpha: 1))
        let bamboo = material(UIColor(red: 0.85, green: 0.68, blue: 0.35, alpha: 1))
        let dark = material(UIColor(red: 0.25, green: 0.12, blue: 0.05, alpha: 1))
        let shinai = Entity()
        for (name, radius, paint) in [("handle", Float(0.018), leather), ("guard", 0.045, dark),
                                      ("bamboo", 0.013, bamboo), ("cap", 0.015, leather)] {
            let part = ModelEntity(mesh: .generateCylinder(height: 1, radius: radius), materials: [paint])
            part.name = name
            shinai.addChild(part)
        }
        shinai.isEnabled = false
        return shinai
    }

    /// Stretches the shinai so its tip lies `reach` beyond the stick hand.
    static func layOutShinai(_ shinai: Entity, reach: Float, handle: Float?) {
        func place(_ name: String, from start: Float, to end: Float) {
            guard let part = shinai.findEntity(named: name) else { return }
            part.position = [0, (start + end) / 2, 0]
            part.scale = [1, end - start, 1]
        }
        place("handle", from: -(handle ?? min(handleLength, reach * 0.35)), to: guardOffset)
        place("guard", from: guardOffset, to: guardOffset + 0.012)
        place("bamboo", from: guardOffset, to: reach - tipCapLength)
        place("cap", from: reach - tipCapLength, to: reach)
    }

    /// Where you should touch the stick's tip during calibration.
    static func makeCalibrationMarker() -> ModelEntity {
        let entity = ModelEntity(mesh: .generateSphere(radius: 0.015),
                                 materials: [UnlitMaterial(color: .systemYellow)])
        entity.isEnabled = false
        return entity
    }

    static func ringMaterial(for status: SafetyStatus) -> UnlitMaterial {
        let color: UIColor = switch status {
        case .safe: UIColor(red: 0.4, green: 0.85, blue: 1, alpha: 1)
        case .nearEdge: .systemOrange
        case .outside: .systemRed
        }
        var material = UnlitMaterial(color: color)
        material.blending = .transparent(opacity: 0.6)
        return material
    }

    /// A flat ring on the floor marking your practice circle.
    static func makeRing(radius: Float, width: Float = ringWidth) throws -> ModelEntity {
        let segments = 96
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for i in 0..<segments {
            let angle = Float(i) / Float(segments) * 2 * .pi
            let direction = SIMD3<Float>(cos(angle), 0, sin(angle))
            positions.append(direction * (radius - width / 2))
            positions.append(direction * (radius + width / 2))
        }
        for i in 0..<segments {
            let a = UInt32(2 * i), b = a + 1
            let c = UInt32(2 * ((i + 1) % segments)), d = c + 1
            indices += [a, c, b, b, c, d] // facing up
            indices += [a, b, c, b, d, c] // facing down, so it shows from any angle
        }
        var descriptor = MeshDescriptor(name: "ring")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        let entity = ModelEntity(mesh: try MeshResource.generate(from: [descriptor]),
                                 materials: [ringMaterial(for: .safe)])
        entity.isEnabled = false
        return entity
    }

    /// An upright ring at the strike point. It closes onto the fruit as the moment to cut arrives.
    static func makeTimingRing(radius: Float, time: TimeInterval, lifetime: TimeInterval) throws -> Entity {
        let ring = try makeRing(radius: radius, width: 0.008)
        ring.model?.materials = [UnlitMaterial(color: .white)]
        ring.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        ring.isEnabled = true
        let wrapper = Entity()
        wrapper.addChild(ring)
        wrapper.components.set(DebrisComponent(birthTime: time, lifetime: lifetime))
        return wrapper
    }

    /// A big "3", "2" or "1" facing you before a session starts.
    static func makeCountdownNumber(_ number: Int) -> Entity {
        let mesh = MeshResource.generateText("\(number)", extrusionDepth: 0.01,
                                             font: .systemFont(ofSize: 0.3, weight: .heavy))
        let entity = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: .white)])
        entity.position = -mesh.bounds.center
        let wrapper = Entity()
        wrapper.addChild(entity)
        wrapper.components.set(BillboardComponent())
        return wrapper
    }

    /// "Perfect! +240", floating up from a cut and always facing you.
    static func makePopup(_ text: String, color: UIColor, time: TimeInterval) -> Entity {
        let mesh = MeshResource.generateText(text, extrusionDepth: 0.002,
                                             font: .systemFont(ofSize: 0.045, weight: .heavy))
        let entity = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: color)])
        entity.position = -mesh.bounds.center
        let wrapper = Entity()
        wrapper.addChild(entity)
        wrapper.components.set(BillboardComponent())
        wrapper.components.set(DebrisComponent(birthTime: time, lifetime: 0.9))
        return wrapper
    }
}
