import Testing
import simd
@testable import KendoCore

private func sphereDistance(center: SIMD3<Float>, radius: Float) -> (SIMD3<Float>) -> Float {
    { simd_distance($0, center) - radius }
}

struct SweptBladeTests {
    // A horizontal blade (along +X) chopping straight down.
    private let above = BladePose(hilt: [-0.5, 1.5, -1], tip: [0.5, 1.5, -1])
    private let below = BladePose(hilt: [-0.5, 0.9, -1], tip: [0.5, 0.9, -1])

    @Test("a downward cut through a fruit hits it with the blade's velocity")
    func hitsSphere() throws {
        let center: SIMD3<Float> = [0.2, 1.2, -1]
        let hit = try #require(SweptBlade.firstHit(
            from: above, to: below, dt: 0.1,
            bounds: BoundingSphere(center: center, radius: 0.1), bladeRadius: 0.01,
            distance: sphereDistance(center: center, radius: 0.1)))
        #expect(hit.point.y > 1.2)                       // first contact is on the top of the fruit
        #expect(abs(hit.velocity.y + 6) < 0.01)          // 0.6 m in 0.1 s, downward
        #expect(simd_distance(hit.bladeDirection, [1, 0, 0]) < 1e-5)
    }

    @Test("an 18 m/s cut that jumps right over a thin slab in one frame still hits it")
    func noTunnelling() {
        let paneY: Float = 1.2
        let hit = SweptBlade.firstHit(
            from: BladePose(hilt: [-0.5, 1.3, -1], tip: [0.5, 1.3, -1]),
            to: BladePose(hilt: [-0.5, 1.1, -1], tip: [0.5, 1.1, -1]), dt: 1.0 / 90,
            bounds: BoundingSphere(center: [0, paneY, -1], radius: 0.3), bladeRadius: 0.005,
            distance: { abs($0.y - paneY) - 0.002 })
        #expect(hit != nil)
    }

    @Test("a cut that passes beside the target misses")
    func misses() {
        let center: SIMD3<Float> = [1.2, 1.2, -1]
        let hit = SweptBlade.firstHit(
            from: above, to: below, dt: 0.1,
            bounds: BoundingSphere(center: center, radius: 0.1), bladeRadius: 0.01,
            distance: sphereDistance(center: center, radius: 0.1))
        #expect(hit == nil)
    }

    @Test("targets far from the swing are skipped without sampling")
    func broadPhase() {
        var samples = 0
        _ = SweptBlade.firstHit(
            from: above, to: below, dt: 0.1,
            bounds: BoundingSphere(center: [5, 5, 5], radius: 0.1), bladeRadius: 0.01,
            distance: { _ in samples += 1; return 1 })
        #expect(samples == 0)
    }
}

struct SliceEngineTests {
    @Test("the cut plane contains the blade and the swing direction")
    func cutPlane() throws {
        let hit = BladeHit(point: [0, 1, -1], velocity: [0, -5, 0], bladeDirection: [1, 0, 0])
        let plane = try #require(SliceEngine.cutPlane(for: hit))
        #expect(abs(simd_dot(plane.normal, [1, 0, 0])) < 1e-5)
        #expect(abs(simd_dot(plane.normal, [0, -1, 0])) < 1e-5)
        #expect(abs(plane.signedDistance(hit.point)) < 1e-5)
    }

    @Test("stabbing along the blade has no cut plane and no edge alignment")
    func stab() {
        let hit = BladeHit(point: .zero, velocity: [3, 0, 0], bladeDirection: [1, 0, 0])
        #expect(SliceEngine.cutPlane(for: hit) == nil)
        #expect(SliceEngine.alignment(bladeDirection: [1, 0, 0], velocity: [3, 0, 0]) < 1e-5)
        #expect(abs(SliceEngine.alignment(bladeDirection: [1, 0, 0], velocity: [0, -3, 0]) - 1) < 1e-5)
    }

    @Test("slicing a fruit in two conserves its volume")
    func conservesVolume() throws {
        let body = FruitKind.apple.makeBody()
        let (a, b) = try #require(body.sliced(by: Plane(normal: [1, 0, 0], offset: 0.01)))
        #expect(abs(a.body.volume + b.body.volume - body.volume) / body.volume < 0.01)
        #expect(a.body.polyhedron.faces.contains { $0.kind == .fracture })
    }

    @Test("sliced halves are re-centred so they can be cut again")
    func halvesRecentred() throws {
        let body = FruitKind.watermelon.makeBody()
        let (a, _) = try #require(body.sliced(by: Plane(normal: [0, 1, 0], offset: 0.03)))
        #expect(simd_length(a.body.polyhedron.centroid) < 1e-3)
        #expect(simd_length(a.offset) > 0.01)
        #expect(a.body.sliced(by: Plane(normal: [1, 0, 0], offset: 0)) != nil)
    }

    @Test("grazing the very edge does not cut")
    func grazing() {
        let body = FruitKind.orange.makeBody()
        let radius = body.boundingRadius
        #expect(body.sliced(by: Plane(normal: [1, 0, 0], offset: radius * 0.98)) == nil)
    }

    @Test("target signed distance is negative inside and positive outside", arguments: FruitKind.allCases)
    func signedDistance(kind: FruitKind) {
        let body = kind.makeBody()
        #expect(body.signedDistance(.zero) < 0)
        #expect(body.signedDistance([0, 0, body.boundingRadius + 0.05]) > 0)
    }

    @Test("a cut piece's distance includes its cut face")
    func pieceDistance() throws {
        let body = FruitKind.apple.makeBody()
        let (below, _) = try #require(body.sliced(by: Plane(normal: [1, 0, 0], offset: 0)))
        let cutFaceWorld = SIMD3<Float>(0.01, 0, 0) - below.offset // just past the cut, in piece space
        #expect(below.body.signedDistance(cutFaceWorld) > 0)
    }

    @Test("rounded surfaces give outward normals")
    func surfaceNormals() throws {
        let sphere = SurfaceShape.ellipsoid(center: .zero, radii: [0.1, 0.1, 0.1])
        let n = try #require(sphere.normal(at: [0, 0.1, 0]))
        #expect(simd_distance(n, [0, 1, 0]) < 1e-5)
        let moved = sphere.translated(by: [0, -0.05, 0])
        let m = try #require(moved.normal(at: [0, 0.05, 0]))
        #expect(simd_distance(m, [0, 1, 0]) < 1e-5)
        #expect(SurfaceShape.box(center: .zero, halfExtents: [0.1, 0.1, 0.1]).normal(at: .zero) == nil)
    }
}

struct ReviewFixTests {
    @Test("cut speed is measured where the blade passes through the target, not at the first edge touched")
    func fastestContact() throws {
        // The blade pivots about the hilt, so its tip moves fastest.
        let before = BladePose(hilt: .zero, tip: [1, 0.1, 0])
        let after = BladePose(hilt: .zero, tip: [1, -0.1, 0])
        let boxCenter: SIMD3<Float> = [0.65, -0.5, 0]
        let hit = try #require(SweptBlade.firstHit(
            from: before, to: after, dt: 0.1,
            bounds: BoundingSphere(center: boxCenter, radius: 0.9), bladeRadius: 0.01,
            distance: { SurfaceShape.box(center: boxCenter, halfExtents: [0.35, 0.5, 0.5]).signedDistance($0) }))
        // At the box's middle (0.65 m out) the blade moves 1.3 m/s; its hand-side edge only 0.6 m/s.
        #expect(abs(simd_length(hit.velocity) - 1.3) < 0.05)
    }

    @Test("an impossible jump in one frame (a tracking glitch) is not treated as a swing")
    func implausibleJump() {
        var samples = 0
        let hit = SweptBlade.firstHit(
            from: BladePose(hilt: .zero, tip: [1, 0, 0]),
            to: BladePose(hilt: [0, -10, 0], tip: [1, -10, 0]), dt: 1.0 / 90,
            bounds: BoundingSphere(center: [0.5, -5, 0], radius: 6), bladeRadius: 0.01,
            distance: { _ in samples += 1; return -1 })
        #expect(hit == nil)
        #expect(samples == 0)
    }

    @Test("a glancing hit still cuts, by moving the cut toward the middle")
    func glancingCut() throws {
        let body = FruitKind.apple.makeBody()
        let grazing = Plane(normal: [1, 0, 0], offset: body.boundingRadius * 0.98)
        #expect(body.sliced(by: grazing) == nil)
        let (a, b) = try #require(body.cut(by: grazing))
        #expect(min(a.body.volume, b.body.volume) > body.volume * 0.1)
    }

    @Test("a thin target hit across its narrow side falls back to a cut through its centre")
    func thinTargetCut() {
        let body = FruitKind.kiwi.makeBody()
        #expect(body.cut(by: Plane(normal: [1, 0, 0], offset: 0.027)) != nil)
    }
}

struct BladeRigTests {
    private let dt: Float = 1.0 / 90

    private func pose(_ x: Float) -> BladePose { BladePose(hilt: [x, 1, 0], tip: [x, 1, -0.9]) }

    @Test("steady tracking gives a sweep between consecutive frames")
    func steady() {
        var rig = BladeRig()
        for i in 0..<5 { rig = rig.updated(raw: pose(Float(i) * 0.01), dt: dt) }
        #expect(rig.sweep != nil)
    }

    @Test("after even one lost frame, the first frame back starts fresh with no sweep")
    func reacquire() {
        var rig = BladeRig()
        for i in 0..<5 { rig = rig.updated(raw: pose(Float(i) * 0.01), dt: dt) }
        rig = rig.updated(raw: nil, dt: dt)
        #expect(rig.current == nil)
        rig = rig.updated(raw: pose(0.5), dt: dt)
        #expect(rig.sweep == nil)
        #expect(rig.current == pose(0.5)) // no glide from the stale pose
        rig = rig.updated(raw: pose(0.51), dt: dt)
        #expect(rig.sweep != nil)
    }

    @Test("a sudden jump in the raw pose resets instead of sweeping across the gap")
    func jump() {
        var rig = BladeRig()
        for i in 0..<5 { rig = rig.updated(raw: pose(Float(i) * 0.01), dt: dt) }
        rig = rig.updated(raw: pose(0.6), dt: dt)
        #expect(rig.sweep == nil)
    }
}
