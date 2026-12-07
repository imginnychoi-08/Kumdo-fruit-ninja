import Testing
import simd
@testable import KendoCore

struct FruitDetailTests {
    @Test("raspberries have beads and dragon fruit have spikes, sitting on the skin")
    func onSkin() {
        for kind in [FruitKind.raspberry, .dragonfruit, .strawberry] {
            let details = FruitDetail.points(for: kind, on: kind.makeBody())
            #expect(details.count >= 12)
            for detail in details {
                #expect(abs(kind.makeBody().signedDistance(detail.position)) < 0.012)
                #expect(abs(simd_length(detail.normal) - 1) < 1e-4)
            }
        }
    }

    @Test("a cut half keeps only the detail on its own side")
    func halves() throws {
        let body = FruitKind.raspberry.makeBody()
        let (below, above) = try #require(body.cut(by: Plane(normal: [1, 0, 0], offset: 0)))
        let whole = FruitDetail.points(for: .raspberry, on: body).count
        for piece in [below, above] {
            let kept = FruitDetail.points(for: .raspberry, on: piece.body)
            #expect(kept.count > 0 && kept.count < whole)
            #expect(kept.allSatisfy { point in piece.body.cuts.allSatisfy { $0.signedDistance(point.position) < 0 } })
        }
    }
}
