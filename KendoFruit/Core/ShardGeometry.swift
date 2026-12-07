import simd

/// A render-ready shard: flat triangle list with per-triangle material kind.
/// Positions are relative to `center` (the shard's centre of mass in the parent object's local space),
/// so the shard entity can be placed at `center` and spin about its own centre.
nonisolated struct ShardGeometry: Sendable {
    var center: SIMD3<Float>
    var positions: [SIMD3<Float>]
    var normals: [SIMD3<Float>]
    var indices: [UInt32]
    /// One entry per triangle (indices.count / 3).
    var triangleKinds: [FaceKind]
    var volume: Float

    var triangleCount: Int { indices.count / 3 }

    /// Distinct hull points for the convex collision shape (subsampled to keep physics cheap).
    func hullPoints(maxCount: Int = 64) -> [SIMD3<Float>] {
        let unique = Polyhedron.deduplicated(positions, tolerance: 1e-4)
        guard unique.count > maxCount else { return unique }
        let stride = Double(unique.count) / Double(maxCount)
        return (0..<maxCount).map { unique[Int(Double($0) * stride)] }
    }

    var boundingRadius: Float {
        positions.reduce(0) { max($0, simd_length($1)) }
    }
}

/// Accumulates triangles with flat or supplied normals and re-centres them.
nonisolated struct ShardMeshBuilder {
    private(set) var positions: [SIMD3<Float>] = []
    private(set) var normals: [SIMD3<Float>] = []
    private(set) var indices: [UInt32] = []
    private(set) var kinds: [FaceKind] = []

    var isEmpty: Bool { indices.isEmpty }

    /// Adds a triangle, flipping its winding when needed so it faces along `outward`.
    mutating func addTriangle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>,
                              outward: SIMD3<Float>, kind: FaceKind,
                              vertexNormals: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)? = nil) {
        let cross = simd_cross(b - a, c - a)
        guard simd_length_squared(cross) > 1e-14 else { return }
        let flip = simd_dot(cross, outward) < 0
        let flat = simd_normalize(flip ? -cross : cross)
        let normalsIn = vertexNormals ?? (flat, flat, flat)
        let ordered = flip ? [(a, normalsIn.0), (c, normalsIn.2), (b, normalsIn.1)]
                           : [(a, normalsIn.0), (b, normalsIn.1), (c, normalsIn.2)]
        for (position, normal) in ordered {
            indices.append(UInt32(positions.count))
            positions.append(position)
            normals.append(normal)
        }
        kinds.append(kind)
    }

    /// Adds a planar polygon as a fan around its centroid (safe for convex and star-shaped loops).
    mutating func addPolygon(_ loop: [SIMD3<Float>], outward: SIMD3<Float>, kind: FaceKind,
                             smoothNormal: ((SIMD3<Float>) -> SIMD3<Float>)? = nil) {
        guard loop.count >= 3 else { return }
        if loop.count == 3 {
            addTriangle(loop[0], loop[1], loop[2], outward: outward, kind: kind,
                        vertexNormals: smoothNormal.map { ($0(loop[0]), $0(loop[1]), $0(loop[2])) })
            return
        }
        let center = Polyhedron.average(loop)
        for i in loop.indices {
            let a = loop[i], b = loop[(i + 1) % loop.count]
            addTriangle(center, a, b, outward: outward, kind: kind,
                        vertexNormals: smoothNormal.map { ($0(center), $0(a), $0(b)) })
        }
    }

    /// Finishes the shard, translating vertices so the centre of mass sits at the origin.
    func build(center: SIMD3<Float>, volume: Float) -> ShardGeometry {
        ShardGeometry(center: center,
                      positions: positions.map { $0 - center },
                      normals: normals,
                      indices: indices,
                      triangleKinds: kinds,
                      volume: volume)
    }
}

nonisolated extension Polyhedron {
    /// Converts this polyhedron into shard geometry. `smoothNormal` (optional) gives curved
    /// normals for original-surface faces, e.g. a sphere's radial normal.
    func shardGeometry(smoothNormal: (@Sendable (SIMD3<Float>) -> SIMD3<Float>?)? = nil) -> ShardGeometry {
        var builder = ShardMeshBuilder()
        for face in faces {
            let smooth: ((SIMD3<Float>) -> SIMD3<Float>)?
            if face.kind == .surface, let smoothNormal {
                smooth = { point in
                    guard let n = smoothNormal(point), simd_dot(n, face.normal) > 0.5 else { return face.normal }
                    return n
                }
            } else {
                smooth = nil
            }
            builder.addPolygon(face.vertices, outward: face.normal, kind: face.kind, smoothNormal: smooth)
        }
        return builder.build(center: centroid, volume: volume)
    }
}
