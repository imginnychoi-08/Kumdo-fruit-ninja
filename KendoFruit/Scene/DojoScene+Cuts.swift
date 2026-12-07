import RealityKit
import UIKit
import os
import simd

/// Spawning targets, and what happens when the blade reaches one.
extension DojoScene {
    /// Thickness of the cutting edge used for hit tests (a shinai is ~3 cm across).
    static let bladeHitRadius: Float = 0.015
    /// Slower than this (m/s at the contact point) the stick just touches the target.
    static let minimumCutSpeed: Float = 1.5
    /// Below this edge alignment the motion is a poke along the stick, not a cut.
    static let minimumAlignment: Float = 0.35
    /// A fresh piece can't be cut by the same swing that made it.
    static let recutDelay: TimeInterval = 0.25
    static let pieceSeparationSpeed: Float = 0.6
    static let bladeCarry: Float = 0.12
    /// Radians per second.
    static let revealSpin: Float = 4
    /// Halves of halves of halves... stop here.
    static let maximumCutDepth = 3
    static let pieceBonus = 10

    // MARK: - Spawning and flight

    func spawn(_ request: SpawnRequest) {
        guard let arena else { return }
        let jitter = SIMD3(request.jitter.x, request.jitter.y, 0)
        let lane = request.lane
        let strike = request.zone.strikeOffset(reach: stick.reach) + jitter
        let path = FlightPath(start: arena.world(lane.turned(request.zone.launchOffset)),
                              strike: arena.world(lane.turned(strike)),
                              duration: spawner.level.flightDuration)
        // The ring and fruit face back down their own lane.
        let facing = arena.yaw * simd_quatf(angle: lane.angle, axis: [0, 1, 0])
        let body = request.kind.makeBody()
        do {
            let entity = request.isBomb ? DojoFactory.makeBomb()
                : try DojoFactory.makeTarget(kind: request.kind, body: body, time: time)
            let ring = try DojoFactory.makeTimingRing(
                radius: (request.isBomb ? BombComponent.radius : body.boundingRadius) + 0.012,
                color: request.isBomb ? .systemRed : .white, time: time,
                lifetime: TimeInterval(path.duration + FlightPath.graceAfterStrike))
            let trail = try DojoFactory.makeTrail(along: path, time: time)
            ring.position = path.strike
            ring.orientation = facing
            entity.position = path.start
            entity.orientation = facing * simd_quatf(angle: request.roll, axis: [0, 0, 1])
            entity.components.set(FlightComponent(path: path, zone: request.zone, launchTime: time, ring: ring, trail: trail))
            root.addChild(entity)
            root.addChild(ring)
            trail.isEnabled = false
            root.addChild(trail)
            sounds.play(.launch, at: path.start)
        } catch {
            Self.logger.error("Spawn failed: \(error.localizedDescription)")
        }
    }

    /// Moves every flying fruit, and counts the ones that got past you as misses.
    func flyTargets() {
        for entity in liveTargets() {
            guard let flight = entity.components[FlightComponent.self] else { continue }
            let elapsed = Float(time - flight.launchTime)
            guard !flight.path.hasPassed(at: elapsed) else {
                flight.ring.removeFromParent()
                flight.trail.removeFromParent()
                entity.removeFromParent()
                // Letting a bomb go by is the right thing to do.
                guard !entity.components.has(BombComponent.self) else { continue }
                showPopup("Missed", color: Theme.alert, at: flight.path.strike)
                recordMiss()
                sounds.play(.miss, at: flight.path.strike)
                continue
            }
            entity.position = flight.path.position(at: elapsed)
            let remaining = max(1 - elapsed / flight.path.duration, 0)
            flight.ring.scale = SIMD3(repeating: 1 + 2 * remaining)
        }
    }

    /// The soonest fruit still to be cut: seconds until its strike moment, and where that is.
    func nextStrike() -> (secondsLeft: Float, point: SIMD3<Float>)? {
        liveTargets()
            .filter { !$0.components.has(BombComponent.self) }
            .compactMap { $0.components[FlightComponent.self] }
            .map { (secondsLeft: $0.path.duration - Float(time - $0.launchTime), point: $0.path.strike) }
            .min { $0.secondsLeft < $1.secondsLeft }
    }

    // MARK: - Cutting

    func cutTargets(from previous: BladePose, to current: BladePose, dt: Float) {
        hitBombs(from: previous, to: current, dt: dt)
        let candidates = root.children.filter { entity in
            guard let target = entity.components[TargetComponent.self] else { return false }
            return !target.isPiece
                || (time - target.birthTime >= Self.recutDelay && target.cutDepth < Self.maximumCutDepth)
        }
        for entity in candidates {
            guard let target = entity.components[TargetComponent.self] else { continue }
            let worldFromLocal = entity.transformMatrix(relativeTo: root)
            let localFromWorld = worldFromLocal.inverse
            let bounds = BoundingSphere(center: worldFromLocal.translation, radius: target.body.boundingRadius)
            let hit = SweptBlade.firstHit(from: previous, to: current, dt: dt, bounds: bounds,
                                          bladeRadius: Self.bladeHitRadius) { point in
                target.body.signedDistance(Self.transform(point, by: localFromWorld))
            }
            guard let hit else { continue }
            let speed = simd_length(hit.velocity)
            let alignment = SliceEngine.alignment(bladeDirection: hit.bladeDirection, velocity: hit.velocity)
            guard speed >= Self.minimumCutSpeed, alignment >= Self.minimumAlignment else { continue }

            // Only real cuts score; otherwise a blade resting in a fruit would score every frame.
            guard slice(entity, target: target, hit: hit, worldFromLocal: worldFromLocal,
                        localFromWorld: localFromWorld) else { continue }
            sounds.play(.slice, at: hit.point)
            splash(DojoFactory.color(target.kind.fleshColor), at: hit.point)
            if target.isPiece {
                recordBonus(Self.pieceBonus)
            } else if let flight = entity.components[FlightComponent.self] {
                flight.ring.removeFromParent()
                flight.trail.removeFromParent()
                score(target: target, flight: flight, at: hit.point, speed: speed, alignment: alignment)
            }
        }
    }

    /// Any fast touch sets a bomb off, edge-first or not.
    private func hitBombs(from previous: BladePose, to current: BladePose, dt: Float) {
        for entity in liveTargets() where entity.components.has(BombComponent.self) {
            let centre = entity.position(relativeTo: root)
            let bounds = BoundingSphere(center: centre, radius: BombComponent.radius)
            let hit = SweptBlade.firstHit(from: previous, to: current, dt: dt, bounds: bounds,
                                          bladeRadius: Self.bladeHitRadius) { point in
                simd_distance(point, centre) - BombComponent.radius
            }
            guard let hit, simd_length(hit.velocity) >= Self.minimumCutSpeed else { continue }
            entity.components[FlightComponent.self]?.ring.removeFromParent()
            entity.components[FlightComponent.self]?.trail.removeFromParent()
            entity.removeFromParent()
            recordBomb()
            splash(.systemOrange, at: centre, isExplosion: true)
            splash(.darkGray, at: centre, isExplosion: true)
            sounds.play(.explosion, at: centre)
            showPopup("Bomb! -\(ScoreBoard.bombPenalty)", color: Theme.alert, at: centre)
        }
    }

    private func splash(_ color: UIColor, at point: SIMD3<Float>, isExplosion: Bool = false) {
        let burst = DojoFactory.makeSplash(color: color, isExplosion: isExplosion, time: time)
        burst.position = point
        root.addChild(burst)
    }

    /// Splits the entity in two along the swing. Returns false (and leaves it untouched) if it can't.
    private func slice(_ entity: Entity, target: TargetComponent, hit: BladeHit,
                       worldFromLocal: simd_float4x4, localFromWorld: simd_float4x4) -> Bool {
        guard let worldPlane = SliceEngine.cutPlane(for: hit) else { return false }
        let localNormal = simd_normalize(Self.rotate(worldPlane.normal, by: localFromWorld))
        let localPlane = Plane.through(Self.transform(hit.point, by: localFromWorld), normal: localNormal)
        guard let (below, above) = target.body.cut(by: localPlane) else { return false }

        let orientation = entity.orientation(relativeTo: root)
        let inheritedVelocity = entity.components[FlightComponent.self]
            .map { $0.path.velocity(at: Float(time - $0.launchTime)) }
            ?? entity.components[PhysicsMotionComponent.self]?.linearVelocity ?? .zero
        do {
            // Build both halves before touching the scene, so a failure leaves the target whole.
            let halves = try [(below, Float(-1)), (above, Float(1))].map { piece, side in
                let pieceEntity = try DojoFactory.makePiece(kind: target.kind, body: piece.body,
                                                            cutDepth: target.cutDepth + 1, time: time)
                pieceEntity.position = Self.transform(piece.offset, by: worldFromLocal)
                pieceEntity.orientation = orientation
                let push = worldPlane.normal * side * Self.pieceSeparationSpeed
                let linear = inheritedVelocity + push + hit.velocity * Self.bladeCarry
                // Each half turns its cut face toward you, so you see the inside as it falls.
                let face = -worldPlane.normal * side
                let spin = simd_cross(face, simd_normalize(head.translation - hit.point)) * Self.revealSpin
                pieceEntity.components.set(PhysicsMotionComponent(linearVelocity: linear, angularVelocity: spin))
                return pieceEntity
            }
            halves.forEach { root.addChild($0) }
            entity.removeFromParent()
            return true
        } catch {
            Self.logger.error("Slice failed: \(error.localizedDescription)")
            return false
        }
    }

    private func score(target: TargetComponent, flight: FlightComponent, at point: SIMD3<Float>,
                       speed: Float, alignment: Float) {
        let error = Float(time - flight.launchTime) - flight.path.duration
        let timing = Timing.judge(secondsFromStrike: error)
        let cut = CutResult(kind: target.kind, speed: speed, alignment: alignment, zone: flight.zone, timing: timing)
        let points = ScoreBoard.points(for: cut, combo: board.combo)
        record(cut)
        if timing == .perfect { sounds.play(.perfect, at: point) }
        let color: UIColor = switch timing {
        case .perfect: Theme.accent
        case .good: Theme.accent.withAlphaComponent(0.6)
        case .early, .late: .darkGray
        }
        showPopup("\(timing.title) +\(points) \(flight.zone.title)", color: color, at: point)
    }

    private func showPopup(_ text: String, color: UIColor, at point: SIMD3<Float>) {
        let popup = DojoFactory.makePopup(text, color: color, time: time)
        popup.position = point + [0, 0.08, 0]
        root.addChild(popup)
    }

    // MARK: - Math helpers

    static func transform(_ point: SIMD3<Float>, by matrix: simd_float4x4) -> SIMD3<Float> {
        let p = matrix * SIMD4(point, 1)
        return SIMD3(p.x, p.y, p.z)
    }

    static func rotate(_ vector: SIMD3<Float>, by matrix: simd_float4x4) -> SIMD3<Float> {
        let v = matrix * SIMD4(vector, 0)
        return SIMD3(v.x, v.y, v.z)
    }
}
