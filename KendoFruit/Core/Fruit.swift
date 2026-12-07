import Foundation
import simd

/// Every fruit that can fly at you.
nonisolated enum FruitKind: String, CaseIterable, Identifiable, Sendable {
    case watermelon, apple, orange, strawberry, lemon, peach, kiwi, plum
    case mango, pineapple, pear, dragonfruit, coconut, raspberry

    var id: String { rawValue }

    var title: String { self == .dragonfruit ? "Dragon fruit" : rawValue.capitalized }

    /// Smaller fruit is harder to hit, so it is worth more.
    var basePoints: Int {
        switch self {
        case .watermelon: 80
        case .apple, .orange, .peach, .mango, .pear, .dragonfruit: 100
        case .pineapple, .coconut: 90
        case .lemon: 120
        case .strawberry, .kiwi, .plum, .raspberry: 140
        }
    }

    /// Outer colour (linear RGB 0...1).
    var skinColor: SIMD3<Float> {
        switch self {
        case .watermelon: [0.20, 0.62, 0.24]
        case .apple: [0.60, 0.84, 0.50]
        case .orange: [1.0, 0.58, 0.08]
        case .strawberry: [0.97, 0.16, 0.26]
        case .lemon: [1.0, 0.88, 0.16]
        case .peach: [1.0, 0.62, 0.52]
        case .kiwi: [0.56, 0.42, 0.20]
        case .plum: [0.56, 0.22, 0.68]
        case .mango: [0.98, 0.62, 0.08]
        case .pineapple: [0.82, 0.58, 0.08]
        case .pear: [0.68, 0.78, 0.18]
        case .dragonfruit: [0.98, 0.24, 0.66]
        case .coconut: [0.36, 0.22, 0.10]
        case .raspberry: [0.96, 0.22, 0.40]
        }
    }

    /// Colour of a fresh cut face.
    var fleshColor: SIMD3<Float> {
        switch self {
        case .watermelon: [1.0, 0.30, 0.40]
        case .apple: [0.96, 0.97, 0.88]
        case .orange: [1.0, 0.72, 0.24]
        case .strawberry: [1.0, 0.56, 0.60]
        case .lemon: [1.0, 0.97, 0.60]
        case .peach: [1.0, 0.82, 0.42]
        case .kiwi: [0.64, 0.86, 0.24]
        case .plum: [1.0, 0.74, 0.32]
        case .mango: [1.0, 0.72, 0.05]
        case .pineapple: [1.0, 0.88, 0.25]
        case .pear: [0.97, 0.95, 0.74]
        case .dragonfruit: [0.97, 0.95, 0.93]
        case .coconut: [0.98, 0.97, 0.92]
        case .raspberry: [1.0, 0.52, 0.64]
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
        case .mango: [0.046, 0.065, 0.042]
        case .pineapple: [0.055, 0.082, 0.055]
        case .pear: [0.046, 0.064, 0.046]
        case .dragonfruit: [0.052, 0.068, 0.052]
        case .coconut: [0.065, 0.065, 0.065]
        case .raspberry: [0.04, 0.045, 0.04]
        }
    }

    func makeBody() -> TargetBody {
        let sphere = Polyhedron.icosphere(radius: 1, subdivisions: 2)
        let solid = switch self {
        case .strawberry: sphere.tapered(by: 0.25)
        // Pears and mangoes are fuller at the bottom.
        case .pear: sphere.tapered(by: -0.22)
        case .mango: sphere.tapered(by: -0.08)
        default: sphere
        }
        return TargetBody(polyhedron: solid.scaled(by: radii), surface: .ellipsoid(center: .zero, radii: radii))
    }
}

nonisolated extension Polyhedron {
    /// Narrows a unit sphere toward the bottom (positive amount) or the top (negative). It stays convex, which cutting needs.
    func tapered(by amount: Float) -> Polyhedron {
        Polyhedron(faces: faces.map { face in
            let vertices = face.vertices.map { v in
                let width = 0.8 + amount * v.y
                return SIMD3(v.x * width, v.y, v.z * width)
            }
            let normal = simd_normalize(simd_cross(vertices[1] - vertices[0], vertices[2] - vertices[0]))
            return PolyFace(vertices: vertices, normal: normal, kind: face.kind)
        })
    }
}
