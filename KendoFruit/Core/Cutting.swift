import simd

/// A sphere that fully contains a target, used to skip targets far from the swing.
nonisolated struct BoundingSphere: Sendable, Equatable {
    let center: SIMD3<Float>
    let radius: Float
}

/// Where and how the blade first touched a target during one frame.
nonisolated struct BladeHit: Sendable, Equatable {
    let point: SIMD3<Float>
    /// Velocity of the blade at the contact point, in m/s.
    let velocity: SIMD3<Float>
    let bladeDirection: SIMD3<Float>
}

/// Tests the whole area the blade swept between two frames, so a fast cut cannot jump over
/// a target between frames (a kendo strike moves the tip 10+ m/s, over 10 cm per frame).
nonisolated enum SweptBlade {
    static let defaultSpacing: Float = 0.012
    /// Faster than this (m/s) is a tracking glitch, not a swing; even elite strikes stay under ~20.
    static let maximumPlausibleSpeed: Float = 40
    /// Bounds the work per target per frame.
    static let maximumTimeSteps = 64

    static func firstHit(from previous: BladePose, to current: BladePose, dt: Float,
                         bounds: BoundingSphere, bladeRadius: Float,
                         spacing: Float = defaultSpacing,
                         distance: (SIMD3<Float>) -> Float) -> BladeHit? {
        guard dt > 0 else { return nil }
        let travel = max(simd_distance(previous.tip, current.tip), simd_distance(previous.hilt, current.hilt))
        guard travel / dt <= maximumPlausibleSpeed,
              sweepMayTouch(previous, current, bounds: bounds, margin: bladeRadius) else { return nil }
        let timeSteps = min(max(1, Int(ceil(travel / spacing))), maximumTimeSteps)
        let bladeSteps = max(1, Int(ceil(max(previous.length, current.length) / spacing)))

        // Time-major order, so the earliest contact in the frame wins.
        for i in 1...timeSteps {
            let t = Float(i) / Float(timeSteps)
            let pose = previous.mixed(with: current, t)
            for j in 0...bladeSteps {
                let point = pose.point(at: Float(j) / Float(bladeSteps))
                guard distance(point) <= bladeRadius else { continue }
                // Judge the cut by the part of the blade passing through the target's middle,
                // not the edge that touched first (near the hands, that part moves slowest).
                let s = pose.fraction(nearest: bounds.center)
                let velocity = (current.point(at: s) - previous.point(at: s)) / dt
                return BladeHit(point: point, velocity: velocity, bladeDirection: pose.direction)
            }
        }
        return nil
    }

    /// Conservative check: the bounding sphere of the four blade end points against the target.
    private static func sweepMayTouch(_ a: BladePose, _ b: BladePose, bounds: BoundingSphere, margin: Float) -> Bool {
        let center = (a.hilt + a.tip + b.hilt + b.tip) / 4
        let radius = max(max(simd_distance(a.hilt, center), simd_distance(a.tip, center)),
                         max(simd_distance(b.hilt, center), simd_distance(b.tip, center)))
        return simd_distance(center, bounds.center) <= radius + bounds.radius + margin
    }
}

/// Turns a blade hit into a cut.
nonisolated enum SliceEngine {
    /// The plane swept by the blade: it contains the blade and the direction it was moving.
    /// Nil for a stab straight along the blade, which has no cutting plane.
    static func cutPlane(for hit: BladeHit) -> Plane? {
        let normal = simd_cross(hit.bladeDirection, hit.velocity)
        guard simd_length(normal) > 1e-3 else { return nil }
        return Plane.through(hit.point, normal: simd_normalize(normal))
    }

    /// How much of the motion was edge-on rather than along the blade: 1 is a clean cut, 0 a stab.
    static func alignment(bladeDirection: SIMD3<Float>, velocity: SIMD3<Float>) -> Float {
        let speed = simd_length(velocity)
        guard speed > 1e-5 else { return 0 }
        let along = simd_dot(velocity, bladeDirection) * bladeDirection
        return simd_length(velocity - along) / speed
    }
}

nonisolated extension Plane {
    static func through(_ point: SIMD3<Float>, normal: SIMD3<Float>) -> Plane {
        Plane(normal: normal, offset: simd_dot(normal, point))
    }

    /// The same plane facing the other way, so "below" becomes the other side.
    var flipped: Plane { Plane(normal: -normal, offset: -offset) }

    /// The plane after moving space by `offset`.
    func translated(by offset: SIMD3<Float>) -> Plane {
        Plane(normal: normal, offset: self.offset + simd_dot(normal, offset))
    }
}

nonisolated extension Polyhedron {
    func translated(by offset: SIMD3<Float>) -> Polyhedron {
        Polyhedron(faces: faces.map { face in
            PolyFace(vertices: face.vertices.map { $0 + offset }, normal: face.normal, kind: face.kind)
        })
    }

    /// Non-uniform scale; planar faces stay planar, normals follow the inverse-transpose rule.
    func scaled(by scale: SIMD3<Float>) -> Polyhedron {
        Polyhedron(faces: faces.map { face in
            PolyFace(vertices: face.vertices.map { $0 * scale },
                     normal: simd_normalize(face.normal / scale), kind: face.kind)
        })
    }
}
