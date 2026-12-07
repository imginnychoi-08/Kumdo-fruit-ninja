import RealityKit
import UIKit
import simd

extension DojoFactory {
    /// A black bomb with a red band and a glowing fuse.
    static func makeBomb() -> ModelEntity {
        var shell = PhysicallyBasedMaterial()
        shell.baseColor = .init(tint: UIColor(white: 0.04, alpha: 1))
        shell.roughness = 0.2
        let radius = BombComponent.radius
        let bomb = ModelEntity(mesh: .generateSphere(radius: radius), materials: [shell])
        let band = ModelEntity(mesh: .generateCylinder(height: 0.016, radius: radius * 1.01),
                               materials: [UnlitMaterial(color: .systemRed)])
        let cap = ModelEntity(mesh: .generateCylinder(height: 0.02, radius: 0.016),
                              materials: [SimpleMaterial(color: .gray, isMetallic: true)])
        cap.position = [0, radius + 0.005, 0]
        let fuse = ModelEntity(mesh: .generateCylinder(height: 0.04, radius: 0.004),
                               materials: [UnlitMaterial(color: .brown)])
        fuse.position = [0, radius + 0.032, 0]
        let spark = ModelEntity(mesh: .generateSphere(radius: 0.011),
                                materials: [UnlitMaterial(color: .systemYellow)])
        spark.position = [0, radius + 0.055, 0]
        [band, cap, fuse, spark].forEach { bomb.addChild($0) }
        bomb.components.set(BombComponent())
        return bomb
    }

    /// A short burst of juice droplets, or the bigger burst of a bomb.
    static func makeSplash(color: UIColor, isExplosion: Bool, time: TimeInterval) -> Entity {
        var particles = ParticleEmitterComponent()
        particles.emitterShape = .sphere
        particles.emitterShapeSize = SIMD3(repeating: isExplosion ? 0.09 : 0.05)
        particles.birthLocation = .volume
        particles.birthDirection = .normal
        particles.speed = isExplosion ? 1.4 : 0.7
        particles.speedVariation = 0.3
        particles.timing = .once(warmUp: 0, emit: ParticleEmitterComponent.Timing.VariableDuration(duration: 0.08))
        particles.mainEmitter.birthRate = isExplosion ? 2500 : 1200
        particles.mainEmitter.lifeSpan = 0.6
        particles.mainEmitter.size = isExplosion ? 0.022 : 0.011
        particles.mainEmitter.color = .constant(.single(color))
        particles.mainEmitter.acceleration = [0, -3, 0]
        let entity = Entity()
        entity.components.set(particles)
        entity.components.set(DebrisComponent(birthTime: time, lifetime: 1.2))
        return entity
    }
}
