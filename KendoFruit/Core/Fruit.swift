import Foundation
import simd

/// Every fruit that can fly at you.
nonisolated enum FruitKind: String, CaseIterable, Identifiable, Sendable {
    case watermelon, apple, orange, strawberry, lemon, peach, kiwi, plum

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    /// Smaller fruit is harder to hit, so it is worth more.
    var basePoints: Int {
        switch self {
        case .watermelon: 80
        case .apple, .orange, .peach: 100
        case .lemon: 120
        case .strawberry, .kiwi, .plum: 140
        }
    }

    /// Outer colour (linear RGB 0...1).
    var skinColor: SIMD3<Float> {
        switch self {
        case .watermelon: [0.12, 0.42, 0.14]
        case .apple: [0.78, 0.08, 0.10]
        case .orange: [0.98, 0.52, 0.05]
        case .strawberry: [0.90, 0.07, 0.12]
        case .lemon: [0.98, 0.86, 0.10]
        case .peach: [0.98, 0.58, 0.40]
        case .kiwi: [0.42, 0.30, 0.15]
        case .plum: [0.36, 0.08, 0.40]
        }
    }

    /// Colour of a fresh cut face.
    var fleshColor: SIMD3<Float> {
        switch self {
        case .watermelon: [0.95, 0.22, 0.30]
        case .apple: [0.98, 0.93, 0.72]
        case .orange: [1.0, 0.68, 0.18]
        case .strawberry: [1.0, 0.45, 0.48]
        case .lemon: [1.0, 0.96, 0.55]
        case .peach: [1.0, 0.78, 0.35]
        case .kiwi: [0.55, 0.80, 0.18]
        case .plum: [0.95, 0.70, 0.25]
        }
    }

    /// Half-sizes in metres, a little larger than life so they are readable in flight.
    var radii: SIMD3<Float> {
        switch self {
        case .watermelon: [0.14, 0.115, 0.115]
        case .apple: [0.05, 0.048, 0.05]
        case .orange: [0.048, 0.048, 0.048]
        case .strawberry: [0.04, 0.048, 0.04]
        case .lemon: [0.058, 0.04, 0.04]
        case .peach: [0.05, 0.05, 0.05]
        case .kiwi: [0.045, 0.033, 0.033]
        case .plum: [0.036, 0.039, 0.036]
        }
    }

    func makeBody() -> TargetBody {
        let sphere = Polyhedron.icosphere(radius: 1, subdivisions: 2)
        let solid = self == .strawberry ? sphere.tapered() : sphere
        return TargetBody(polyhedron: solid.scaled(by: radii), surface: .ellipsoid(center: .zero, radii: radii))
    }
}

nonisolated extension Polyhedron {
    /// Narrows a unit sphere toward the bottom (a strawberry). It stays convex, which cutting needs.
    func tapered() -> Polyhedron {
        Polyhedron(faces: faces.map { face in
            let vertices = face.vertices.map { v in
                let width = 0.8 + 0.25 * v.y
                return SIMD3(v.x * width, v.y, v.z * width)
            }
            let normal = simd_normalize(simd_cross(vertices[1] - vertices[0], vertices[2] - vertices[0]))
            return PolyFace(vertices: vertices, normal: normal, kind: face.kind)
        })
    }
}
