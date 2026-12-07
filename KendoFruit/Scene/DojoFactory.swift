import RealityKit
import UIKit
import simd

/// A fruit on its way to you, and the ring that shows when to cut it.
struct FlightComponent: Component {
    let path: FlightPath
    let zone: StrikeZone
    let launchTime: TimeInterval
    let ring: Entity
    let trail: Entity
}

/// A flying bomb: cut it and you lose points.
struct BombComponent: Component {
    static let radius: Float = 0.062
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
        let textures = FruitTextures.textures(for: kind)
        var skin = FruitDecorations.gloss(color(kind.skinColor), roughness: kind == .kiwi || kind == .coconut ? 0.5 : 0.18)
        if let textures { skin.baseColor = .init(tint: .white, texture: textures.skin) }
        // Unlit, so the inside stays bright and juicy whatever the room's lighting.
        var flesh = UnlitMaterial(color: color(kind.fleshColor))
        if let textures { flesh.color = .init(tint: .white, texture: textures.flesh) }
        return [skin, flesh]
    }

    static func color(_ rgb: SIMD3<Float>, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: alpha)
    }

    static func mesh(from geometry: ShardGeometry) throws -> MeshResource {
        var descriptor = MeshDescriptor(name: "cut")
        descriptor.positions = MeshBuffers.Positions(geometry.positions)
        descriptor.normals = MeshBuffers.Normals(geometry.normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(geometry.uvs)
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
        (FruitDecorations.surface(for: kind, on: body) + FruitDecorations.crown(for: kind))
            .forEach { entity.addChild($0) }
        return entity
    }

    /// A falling half: real mass, gravity, bounces on the floor, and can be cut again.
    static func makePiece(kind: FruitKind, body: TargetBody, cutDepth: Int, time: TimeInterval) throws -> ModelEntity {
        let geometry = body.geometry()
        let entity = ModelEntity(mesh: try mesh(from: geometry), materials: materials(for: kind))
        addDynamicBody(to: entity, geometry: geometry)
        FruitDecorations.surface(for: kind, on: body).forEach { entity.addChild($0) }
        entity.components.set(TargetComponent(kind: kind, body: body, isPiece: true, birthTime: time, cutDepth: cutDepth))
        return entity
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

    private static let edgeRadius: Float = 0.0016
    /// Each part of the shinai and how wide it is.
    private static let shinaiParts: [(name: String, radius: Float)] = [
        ("handle", 0.017), ("guard", 0.045), ("slats", 0.014), ("binding", 0.018), ("cap", 0.016),
    ]

    /// A shinai along +Y with its origin at the stick hand, drawn as bright outlines around a barely
    /// there body. `layOutShinai` sets its length.
    static func makeShinai() -> Entity {
        let ink = UIColor(red: 0.97, green: 0.95, blue: 0.88, alpha: 1)
        let line = UnlitMaterial(color: ink)
        var glass = UnlitMaterial(color: ink)
        glass.blending = .transparent(opacity: 0.08)
        let shinai = Entity()
        for (name, radius) in shinaiParts {
            let part = Entity()
            part.name = name
            part.addChild(ModelEntity(mesh: .generateCylinder(height: 1, radius: radius), materials: [glass]))
            for quarter in 0..<4 {
                let angle = Float(quarter) * .pi / 2
                let edge = ModelEntity(mesh: .generateCylinder(height: 1, radius: edgeRadius), materials: [line])
                edge.position = [cos(angle) * radius, 0, sin(angle) * radius]
                part.addChild(edge)
            }
            shinai.addChild(part)
            // Rims at both ends of the part.
            for end in ["start", "end"] {
                guard let rim = try? makeRing(radius: radius, width: edgeRadius * 2) else { continue }
                rim.name = "\(name)-\(end)"
                rim.model?.materials = [line]
                rim.isEnabled = true
                shinai.addChild(rim)
            }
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
            shinai.findEntity(named: "\(name)-start")?.position = [0, start, 0]
            shinai.findEntity(named: "\(name)-end")?.position = [0, end, 0]
        }
        let blade = guardOffset + 0.012
        let binding = reach - (reach - blade) / 3
        place("handle", from: -(handle ?? min(handleLength, reach * 0.35)), to: guardOffset)
        place("guard", from: guardOffset, to: blade)
        place("slats", from: blade, to: reach - tipCapLength)
        place("binding", from: binding, to: binding + 0.025)
        place("cap", from: reach - tipCapLength, to: reach)
    }

    /// A faint line from your stick hand to the dot: lay the real stick along it.
    static func makeAngleGuide() -> ModelEntity {
        var material = UnlitMaterial(color: Theme.accent)
        material.blending = .transparent(opacity: 0.45)
        let entity = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.006), materials: [material])
        entity.isEnabled = false
        return entity
    }

    /// Where you should touch the stick's tip during calibration.
    static func makeCalibrationMarker() -> ModelEntity {
        let entity = ModelEntity(mesh: .generateSphere(radius: 0.015),
                                 materials: [UnlitMaterial(color: Theme.accent)])
        entity.isEnabled = false
        return entity
    }

    static func ringMaterial(for status: SafetyStatus) -> UnlitMaterial {
        let color: UIColor = switch status {
        case .safe: Theme.accent
        case .nearEdge: .systemOrange
        case .outside: Theme.alert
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
    static func makeTimingRing(radius: Float, color: UIColor = .white, time: TimeInterval,
                               lifetime: TimeInterval) throws -> Entity {
        let ring = try makeRing(radius: radius, width: 0.005)
        ring.model?.materials = [UnlitMaterial(color: color)]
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
                                             font: .systemFont(ofSize: 0.3, weight: .light))
        let entity = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: .white)])
        entity.position = -mesh.bounds.center
        let wrapper = Entity()
        wrapper.addChild(entity)
        wrapper.components.set(BillboardComponent())
        return wrapper
    }

    /// "Perfect! +240" in a see-through bubble, floating up from a cut and always facing you.
    static func makePopup(_ text: String, color: UIColor, time: TimeInterval) -> Entity {
        let mesh = MeshResource.generateText(text, extrusionDepth: 0.002,
                                             font: .systemFont(ofSize: 0.045, weight: .regular))
        let label = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: Theme.ink)])
        label.position = -mesh.bounds.center + [0, 0, 0.004]
        let size = mesh.bounds.extents
        let height = size.y + 0.035
        var glass = UnlitMaterial(color: color)
        glass.blending = .transparent(opacity: 0.55)
        let bubble = ModelEntity(mesh: .generatePlane(width: size.x + 0.05, height: height,
                                                      cornerRadius: height / 2),
                                 materials: [glass])
        let wrapper = Entity()
        wrapper.addChild(bubble)
        wrapper.addChild(label)
        wrapper.components.set(BillboardComponent())
        wrapper.components.set(DebrisComponent(birthTime: time, lifetime: 0.9))
        return wrapper
    }

    /// A purple strip showing the way a fruit will come.
    static func makeTrail(along path: FlightPath, time: TimeInterval) throws -> Entity {
        let segments = 24
        let positions = path.ribbon(width: 0.025, drop: 0.09, segments: segments)
        var indices: [UInt32] = []
        for i in 0..<segments {
            let a = UInt32(2 * i), b = a + 1, c = a + 2, d = a + 3
            indices += [a, c, b, b, c, d]
            indices += [a, b, c, b, d, c] // both sides
        }
        var descriptor = MeshDescriptor(name: "trail")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        var material = UnlitMaterial(color: Theme.accent)
        material.blending = .transparent(opacity: 0.55)
        let trail = ModelEntity(mesh: try MeshResource.generate(from: [descriptor]), materials: [material])
        trail.components.set(DebrisComponent(birthTime: time,
                                             lifetime: TimeInterval(path.duration + FlightPath.graceAfterStrike)))
        return trail
    }
}
