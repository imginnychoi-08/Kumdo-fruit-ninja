import simd

/// Whether a face was part of the original skin or was created by a cut.
/// The raw value is the material index used when rendering a shard.
nonisolated enum FaceKind: UInt32, Sendable {
    case surface = 0
    case fracture = 1
}

/// A plane `normal · x = offset`. "Below" means `normal · x <= offset`.
nonisolated struct Plane: Sendable, Equatable {
    var normal: SIMD3<Float>
    var offset: Float

    func signedDistance(_ point: SIMD3<Float>) -> Float {
        simd_dot(normal, point) - offset
    }

    /// The perpendicular bisector between two points, oriented so `a` is below it.
    static func bisector(keeping a: SIMD3<Float>, from b: SIMD3<Float>) -> Plane {
        let normal = simd_normalize(b - a)
        return Plane(normal: normal, offset: simd_dot(normal, (a + b) * 0.5))
    }
}

/// One planar polygon face, wound counter-clockwise when seen from outside.
nonisolated struct PolyFace: Sendable {
    var vertices: [SIMD3<Float>]
    var normal: SIMD3<Float>
    var kind: FaceKind
}

/// A closed polyhedron made of planar faces. Clipping keeps it convex when it starts convex.
nonisolated struct Polyhedron: Sendable {
    static let epsilon: Float = 1e-6

    var faces: [PolyFace]

    var vertices: [SIMD3<Float>] { faces.flatMap(\.vertices) }

    var volume: Float {
        faces.reduce(0) { total, face in
            total + Self.fanTriangles(face.vertices).reduce(0) { sum, tri in
                sum + simd_dot(tri.0, simd_cross(tri.1, tri.2)) / 6
            }
        }
    }

    /// Volume-weighted centroid (falls back to the vertex average for degenerate shapes).
    var centroid: SIMD3<Float> {
        var weighted = SIMD3<Float>.zero
        var totalVolume: Float = 0
        for face in faces {
            for tri in Self.fanTriangles(face.vertices) {
                let v = simd_dot(tri.0, simd_cross(tri.1, tri.2)) / 6
                weighted += v * (tri.0 + tri.1 + tri.2) / 4
                totalVolume += v
            }
        }
        guard abs(totalVolume) > 1e-12 else { return Self.average(vertices) }
        return weighted / totalVolume
    }

    func contains(_ point: SIMD3<Float>) -> Bool {
        faces.allSatisfy { face in
            guard let first = face.vertices.first else { return true }
            return simd_dot(face.normal, point - first) <= Self.epsilon
        }
    }

    /// Largest distance from `point` to any vertex.
    func maxDistance(from point: SIMD3<Float>) -> Float {
        vertices.reduce(0) { max($0, simd_distance($1, point)) }
    }

    /// Returns the part of this polyhedron below `plane`, capping the cut with a new face.
    /// Returns nil when nothing remains.
    func clipped(below plane: Plane, capKind: FaceKind = .fracture) -> Polyhedron? {
        var newFaces: [PolyFace] = []
        var cutPoints: [SIMD3<Float>] = []
        newFaces.reserveCapacity(faces.count + 1)

        for face in faces {
            let result = Self.clipPolygon(face.vertices, below: plane)
            cutPoints.append(contentsOf: result.cutPoints)
            if result.polygon.count >= 3 {
                newFaces.append(PolyFace(vertices: result.polygon, normal: face.normal, kind: face.kind))
            }
        }
        guard !newFaces.isEmpty else { return nil }

        let cap = Self.orderedCap(Self.deduplicated(cutPoints), normal: plane.normal)
        if cap.count >= 3 {
            newFaces.append(PolyFace(vertices: cap, normal: plane.normal, kind: capKind))
        }
        return Polyhedron(faces: newFaces)
    }

    // MARK: - Helpers

    static func fanTriangles(_ polygon: [SIMD3<Float>]) -> [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] {
        guard polygon.count >= 3 else { return [] }
        return (1..<(polygon.count - 1)).map { (polygon[0], polygon[$0], polygon[$0 + 1]) }
    }

    static func average(_ points: [SIMD3<Float>]) -> SIMD3<Float> {
        guard !points.isEmpty else { return .zero }
        return points.reduce(.zero, +) / Float(points.count)
    }

    /// Sutherland–Hodgman clip of one polygon against a half-space.
    static func clipPolygon(_ polygon: [SIMD3<Float>], below plane: Plane)
        -> (polygon: [SIMD3<Float>], cutPoints: [SIMD3<Float>]) {
        var output: [SIMD3<Float>] = []
        var cuts: [SIMD3<Float>] = []
        guard let last = polygon.last else { return ([], []) }

        var previous = last
        var previousDistance = plane.signedDistance(previous)
        for current in polygon {
            let distance = plane.signedDistance(current)
            let currentInside = distance <= epsilon
            let previousInside = previousDistance <= epsilon
            if currentInside != previousInside {
                let t = previousDistance / (previousDistance - distance)
                let crossing = previous + (current - previous) * t
                output.append(crossing)
                cuts.append(crossing)
            }
            if currentInside {
                output.append(current)
                if abs(distance) <= epsilon { cuts.append(current) }
            }
            previous = current
            previousDistance = distance
        }
        return (deduplicatedLoop(output), cuts)
    }

    static func deduplicated(_ points: [SIMD3<Float>], tolerance: Float = 1e-5) -> [SIMD3<Float>] {
        var unique: [SIMD3<Float>] = []
        for point in points where !unique.contains(where: { simd_distance($0, point) < tolerance }) {
            unique.append(point)
        }
        return unique
    }

    /// Removes consecutive duplicates (including last/first) from a polygon loop.
    static func deduplicatedLoop(_ loop: [SIMD3<Float>], tolerance: Float = 1e-6) -> [SIMD3<Float>] {
        var result: [SIMD3<Float>] = []
        for point in loop where result.last.map({ simd_distance($0, point) >= tolerance }) ?? true {
            result.append(point)
        }
        if result.count > 1, let first = result.first, let last = result.last,
           simd_distance(first, last) < tolerance {
            result.removeLast()
        }
        return result
    }

    /// Sorts coplanar points counter-clockwise around `normal`.
    static func orderedCap(_ points: [SIMD3<Float>], normal: SIMD3<Float>) -> [SIMD3<Float>] {
        guard points.count >= 3 else { return points }
        let center = average(points)
        let (u, v) = orthonormalBasis(for: normal)
        return points.sorted {
            let a = $0 - center, b = $1 - center
            return atan2(simd_dot(a, v), simd_dot(a, u)) < atan2(simd_dot(b, v), simd_dot(b, u))
        }
    }

    /// Two unit vectors u, v with u × v = normal.
    static func orthonormalBasis(for normal: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
        let helper: SIMD3<Float> = abs(normal.x) < 0.9 ? [1, 0, 0] : [0, 1, 0]
        let u = simd_normalize(simd_cross(helper, normal))
        let v = simd_cross(normal, u)
        return (u, v)
    }
}

// MARK: - Primitive builders

nonisolated extension Polyhedron {
    static func box(halfExtents h: SIMD3<Float>) -> Polyhedron {
        let c: [SIMD3<Float>] = [
            [-h.x, -h.y, -h.z], [h.x, -h.y, -h.z], [h.x, h.y, -h.z], [-h.x, h.y, -h.z],
            [-h.x, -h.y, h.z], [h.x, -h.y, h.z], [h.x, h.y, h.z], [-h.x, h.y, h.z],
        ]
        func face(_ i: [Int], _ n: SIMD3<Float>) -> PolyFace {
            PolyFace(vertices: i.map { c[$0] }.reversedIfNeeded(n), normal: n, kind: .surface)
        }
        return Polyhedron(faces: [
            face([4, 5, 6, 7], [0, 0, 1]), face([1, 0, 3, 2], [0, 0, -1]),
            face([5, 1, 2, 6], [1, 0, 0]), face([0, 4, 7, 3], [-1, 0, 0]),
            face([7, 6, 2, 3], [0, 1, 0]), face([0, 1, 5, 4], [0, -1, 0]),
        ])
    }

    /// A prism along Y whose cross-section is a convex polygon in the XZ plane (given as (x, z)).
    static func prism(crossSection: [SIMD2<Float>], halfHeight: Float) -> Polyhedron {
        let bottom = crossSection.map { SIMD3<Float>($0.x, -halfHeight, $0.y) }
        let top = crossSection.map { SIMD3<Float>($0.x, halfHeight, $0.y) }
        let center = Polyhedron.average(bottom)
        var faces = [
            PolyFace(vertices: top.reversedIfNeeded([0, 1, 0]), normal: [0, 1, 0], kind: .surface),
            PolyFace(vertices: bottom.reversedIfNeeded([0, -1, 0]), normal: [0, -1, 0], kind: .surface),
        ]
        for i in crossSection.indices {
            let j = (i + 1) % crossSection.count
            var normal = simd_normalize(simd_cross(top[j] - top[i], [0, 1, 0]))
            if simd_dot(normal, bottom[i] - center) < 0 { normal = -normal }
            faces.append(PolyFace(vertices: [bottom[i], top[i], top[j], bottom[j]].reversedIfNeeded(normal),
                                  normal: normal, kind: .surface))
        }
        return Polyhedron(faces: faces)
    }

    static func cylinder(radius: Float, halfHeight: Float, segments: Int = 32) -> Polyhedron {
        let ring = (0..<segments).map { i -> SIMD2<Float> in
            let a = Float(i) / Float(segments) * 2 * .pi
            return [radius * cos(a), radius * sin(a)]
        }
        return prism(crossSection: ring, halfHeight: halfHeight)
    }

    static func icosphere(radius: Float, subdivisions: Int = 3) -> Polyhedron {
        let t: Float = (1 + sqrt(5)) / 2
        var points: [SIMD3<Float>] = [
            [-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0],
            [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t],
            [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1],
        ].map { simd_normalize($0) }
        var triangles: [SIMD3<Int>] = [
            [0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
            [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
            [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
            [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
        ]
        for _ in 0..<subdivisions {
            var midpointCache: [SIMD2<Int>: Int] = [:]
            func midpoint(_ a: Int, _ b: Int) -> Int {
                let key = SIMD2(min(a, b), max(a, b))
                if let index = midpointCache[key] { return index }
                points.append(simd_normalize((points[a] + points[b]) * 0.5))
                midpointCache[key] = points.count - 1
                return points.count - 1
            }
            triangles = triangles.flatMap { tri -> [SIMD3<Int>] in
                let ab = midpoint(tri.x, tri.y), bc = midpoint(tri.y, tri.z), ca = midpoint(tri.z, tri.x)
                return [[tri.x, ab, ca], [tri.y, bc, ab], [tri.z, ca, bc], [ab, bc, ca]]
            }
        }
        let faces = triangles.map { tri -> PolyFace in
            let verts = [points[tri.x], points[tri.y], points[tri.z]].map { $0 * radius }
            let normal = simd_normalize(verts[0] + verts[1] + verts[2])
            return PolyFace(vertices: verts.reversedIfNeeded(normal), normal: normal, kind: .surface)
        }
        return Polyhedron(faces: faces)
    }
}

nonisolated extension Array where Element == SIMD3<Float> {
    /// Returns the loop wound counter-clockwise around `normal`.
    func reversedIfNeeded(_ normal: SIMD3<Float>) -> [SIMD3<Float>] {
        guard count >= 3 else { return self }
        let winding = simd_cross(self[1] - self[0], self[2] - self[0])
        return simd_dot(winding, normal) >= 0 ? self : reversed()
    }
}
