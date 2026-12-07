import Foundation
import simd

/// A render-ready shard: flat triangle list with per-triangle material kind.
/// Positions are relative to `center` (the shard's centre of mass in the parent object's local space),
/// so the shard entity can be placed at `center` and spin about its own centre.
nonisolated struct ShardGeometry: Sendable {
    var center: SIMD3<Float>
    var positions: [SIMD3<Float>]
    var normals: [SIMD3<Float>]
    /// Skin wraps round the fruit; a cut face is mapped from its middle (0.5, 0.5) to its rim.
    var uvs: [SIMD2<Float>]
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
    private(set) var uvs: [SIMD2<Float>] = []
    private(set) var indices: [UInt32] = []
    private(set) var kinds: [FaceKind] = []

    var isEmpty: Bool { indices.isEmpty }

    /// Adds a triangle, flipping its winding when needed so it faces along `outward`.
    mutating func addTriangle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>,
                              outward: SIMD3<Float>, kind: FaceKind,
                              vertexNormals: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)? = nil,
                              textureCoordinates: [SIMD2<Float>] = [.zero, .zero, .zero]) {
        let cross = simd_cross(b - a, c - a)
        guard simd_length_squared(cross) > 1e-14 else { return }
        let flip = simd_dot(cross, outward) < 0
        let flat = simd_normalize(flip ? -cross : cross)
        let normalsIn = vertexNormals ?? (flat, flat, flat)
        let corners = [(a, normalsIn.0, textureCoordinates[0]), (b, normalsIn.1, textureCoordinates[1]),
                       (c, normalsIn.2, textureCoordinates[2])]
        for (position, normal, uv) in flip ? [corners[0], corners[2], corners[1]] : corners {
            indices.append(UInt32(positions.count))
            positions.append(position)
            normals.append(normal)
            uvs.append(uv)
        }
        kinds.append(kind)
    }

    /// Adds a planar polygon. Cut faces (and polygons with more than three sides) are fans around
    /// the centroid, which is safe for convex and star-shaped loops.
    mutating func addPolygon(_ loop: [SIMD3<Float>], outward: SIMD3<Float>, kind: FaceKind,
                             smoothNormal: ((SIMD3<Float>) -> SIMD3<Float>)? = nil,
                             surfaceCenter: SIMD3<Float> = .zero) {
        guard loop.count >= 3 else { return }
        let center = Polyhedron.average(loop)
        func textureCoordinates(_ corners: [SIMD3<Float>]) -> [SIMD2<Float>] {
            kind == .fracture ? corners.map { Self.rimCoordinate($0, center: center, normal: outward) }
                              : Self.wrapCoordinates(corners, around: surfaceCenter)
        }
        func add(_ corners: [SIMD3<Float>]) {
            addTriangle(corners[0], corners[1], corners[2], outward: outward, kind: kind,
                        vertexNormals: smoothNormal.map { ($0(corners[0]), $0(corners[1]), $0(corners[2])) },
                        textureCoordinates: textureCoordinates(corners))
        }
        if loop.count == 3, kind == .surface {
            add(loop)
            return
        }
        for i in loop.indices {
            add([center, loop[i], loop[(i + 1) % loop.count]])
        }
    }

    private static func rimCoordinate(_ point: SIMD3<Float>, center: SIMD3<Float>,
                                      normal: SIMD3<Float>) -> SIMD2<Float> {
        let offset = point - center
        guard simd_length(offset) > 1e-6 else { return [0.5, 0.5] }
        let helper: SIMD3<Float> = abs(normal.y) < 0.9 ? [0, 1, 0] : [1, 0, 0]
        let u = simd_normalize(simd_cross(helper, normal))
        let v = simd_cross(normal, u)
        let flat = SIMD2(simd_dot(offset, u), simd_dot(offset, v))
        return simd_length(flat) > 1e-6 ? SIMD2(0.5, 0.5) + simd_normalize(flat) * 0.5 : [0.5, 0.5]
    }

    /// Longitude and latitude. Each corner is measured from the triangle's own middle, so it stays
    /// continuous across the seam (the texture repeats) and can't smear round a pole.
    private static func wrapCoordinates(_ corners: [SIMD3<Float>], around center: SIMD3<Float>) -> [SIMD2<Float>] {
        func longitude(_ d: SIMD3<Float>) -> Float { atan2(d.z, d.x) / (2 * .pi) + 0.5 }
        let middle = longitude(Polyhedron.average(corners) - center)
        return corners.map { point in
            let d = point - center
            let length = max(simd_length(d), 1e-6)
            let turn = longitude(d) - middle
            let nearest = turn - turn.rounded()
            return SIMD2(middle + min(max(nearest, -0.25), 0.25), acos(min(max(d.y / length, -1), 1)) / .pi)
        }
    }

    /// Finishes the shard, translating vertices so the centre of mass sits at the origin.
    func build(center: SIMD3<Float>, volume: Float) -> ShardGeometry {
        ShardGeometry(center: center,
                      positions: positions.map { $0 - center },
                      normals: normals,
                      uvs: uvs,
                      indices: indices,
                      triangleKinds: kinds,
                      volume: volume)
    }
}

nonisolated extension Polyhedron {
    /// Converts this polyhedron into shard geometry. `smoothNormal` (optional) gives curved
    /// normals for original-surface faces, e.g. a sphere's radial normal.
    func shardGeometry(surfaceCenter: SIMD3<Float> = .zero,
                       smoothNormal: (@Sendable (SIMD3<Float>) -> SIMD3<Float>?)? = nil) -> ShardGeometry {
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
            builder.addPolygon(face.vertices, outward: face.normal, kind: face.kind, smoothNormal: smooth,
                               surfaceCenter: surfaceCenter)
        }
        return builder.build(center: centroid, volume: volume)
    }
}
