import simd

/// The analytic solid a target was made from. It gives cheap distance tests for hit detection
/// and smooth normals for rendering. Coordinates are in the target's local space.
nonisolated enum SurfaceShape: Sendable, Equatable {
    case ellipsoid(center: SIMD3<Float>, radii: SIMD3<Float>)
    /// Axis along local Y.
    case cylinder(center: SIMD3<Float>, radius: Float, halfHeight: Float)
    case box(center: SIMD3<Float>, halfExtents: SIMD3<Float>)

    /// Approximate signed distance (exact for spheres, boxes and cylinders; a close bound for ellipsoids).
    func signedDistance(_ p: SIMD3<Float>) -> Float {
        switch self {
        case let .ellipsoid(center, radii):
            return (simd_length((p - center) / radii) - 1) * radii.min()
        case let .cylinder(center, radius, halfHeight):
            let q = p - center
            let d = SIMD2<Float>(simd_length(SIMD2(q.x, q.z)) - radius, abs(q.y) - halfHeight)
            return simd_length(simd_max(d, .zero)) + min(max(d.x, d.y), 0)
        case let .box(center, halfExtents):
            let q = abs(p - center) - halfExtents
            return simd_length(simd_max(q, .zero)) + min(max(q.x, max(q.y, q.z)), 0)
        }
    }

    /// Smooth outward normal for curved skins; nil where flat shading is right.
    func normal(at p: SIMD3<Float>) -> SIMD3<Float>? {
        switch self {
        case let .ellipsoid(center, radii):
            let gradient = (p - center) / (radii * radii)
            return simd_length(gradient) > 1e-6 ? simd_normalize(gradient) : nil
        case let .cylinder(center, _, _):
            let radial = SIMD3<Float>(p.x - center.x, 0, p.z - center.z)
            return simd_length(radial) > 1e-6 ? simd_normalize(radial) : nil
        case .box:
            return nil
        }
    }

    var center: SIMD3<Float> {
        switch self {
        case let .ellipsoid(center, _), let .cylinder(center, _, _), let .box(center, _): center
        }
    }

    func translated(by offset: SIMD3<Float>) -> SurfaceShape {
        switch self {
        case let .ellipsoid(center, radii): .ellipsoid(center: center + offset, radii: radii)
        case let .cylinder(center, radius, halfHeight): .cylinder(center: center + offset, radius: radius, halfHeight: halfHeight)
        case let .box(center, halfExtents): .box(center: center + offset, halfExtents: halfExtents)
        }
    }
}

/// One half of a cut target, re-centred on its own centre of mass.
nonisolated struct SlicedPiece: Sendable {
    let body: TargetBody
    /// Where the piece's centre sits in the parent's local space.
    let offset: SIMD3<Float>
}

/// The cuttable solid of a target or a piece of one: the original shape minus every cut so far.
nonisolated struct TargetBody: Sendable {
    /// Pieces smaller than this share of the original are not split off (a graze, not a cut).
    static let minimumPieceFraction: Float = 0.04

    let polyhedron: Polyhedron
    let surface: SurfaceShape
    /// Cut planes in local space; the solid lies below each one.
    let cuts: [Plane]
    let volume: Float
    let boundingRadius: Float

    init(polyhedron: Polyhedron, surface: SurfaceShape, cuts: [Plane] = []) {
        self.polyhedron = polyhedron
        self.surface = surface
        self.cuts = cuts
        self.volume = polyhedron.volume
        self.boundingRadius = polyhedron.maxDistance(from: .zero)
    }

    /// Distance to the solid: the original shape intersected with every cut's half-space.
    func signedDistance(_ p: SIMD3<Float>) -> Float {
        cuts.reduce(surface.signedDistance(p)) { max($0, $1.signedDistance(p)) }
    }

    /// Splits the body along `plane` (local space). Nil when the plane misses or only grazes it.
    func sliced(by plane: Plane) -> (SlicedPiece, SlicedPiece)? {
        guard let below = polyhedron.clipped(below: plane),
              let above = polyhedron.clipped(below: plane.flipped) else { return nil }
        let minimum = volume * Self.minimumPieceFraction
        guard below.volume >= minimum, above.volume >= minimum else { return nil }
        return (piece(below, cut: plane), piece(above, cut: plane.flipped))
    }

    /// How far from the centre a cut may pass when a glancing hit is pulled inward.
    static let glancingOffsetLimit: Float = 0.6

    /// Cuts along the swing's plane. A glancing hit (whose plane would only shave the skin) is
    /// moved toward the centre, and as a last resort passes through the centre, so every real
    /// hit gives a real cut.
    func cut(by plane: Plane) -> (SlicedPiece, SlicedPiece)? {
        let limit = boundingRadius * Self.glancingOffsetLimit
        let clamped = Plane(normal: plane.normal, offset: min(max(plane.offset, -limit), limit))
        let centred = Plane(normal: plane.normal, offset: 0)
        return sliced(by: plane) ?? sliced(by: clamped) ?? sliced(by: centred)
    }

    /// Render geometry with smooth normals on curved skin and flat cut faces.
    func geometry() -> ShardGeometry {
        let surface = surface
        return polyhedron.shardGeometry(surfaceCenter: surface.center) { surface.normal(at: $0) }
    }

    private func piece(_ part: Polyhedron, cut: Plane) -> SlicedPiece {
        let center = part.centroid
        let body = TargetBody(polyhedron: part.translated(by: -center),
                              surface: surface.translated(by: -center),
                              cuts: (cuts + [cut]).map { $0.translated(by: -center) })
        return SlicedPiece(body: body, offset: center)
    }
}
