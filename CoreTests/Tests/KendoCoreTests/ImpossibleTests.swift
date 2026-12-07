import Testing
import simd
@testable import KendoCore

struct ImpossibleTests {
    private func lanes(_ level: Level, count: Int) -> [Lane] {
        var spawner = FruitSpawner(seed: 9, level: level)
        var result: [Lane] = []
        while result.count < count {
            let (next, request) = spawner.advanced(by: level.spawnInterval, aliveCount: 0)
            spawner = next
            if let request { result.append(request.lane) }
        }
        return result
    }

    @Test("impossible throws from all three sides, one step at a time")
    func sides() {
        let seen = lanes(.impossible, count: 300)
        #expect(Set(seen) == Set(Lane.allCases))
        #expect(!zip(seen, seen.dropFirst()).contains { Set([$0, $1]) == [.left, .right] })
    }

    @Test("the other levels only throw from the front", arguments: [Level.easy, .medium, .master])
    func front(level: Level) {
        #expect(lanes(level, count: 50).allSatisfy { $0 == .middle })
    }

    @Test("a side lane swings round you without changing distance or height")
    func turning() {
        let ahead = SIMD3<Float>(0, -0.2, -1.2)
        let left = Lane.left.turned(ahead)
        let right = Lane.right.turned(ahead)
        #expect(left.x < -0.5 && right.x > 0.5)
        #expect(left.y == ahead.y && right.y == ahead.y)
        #expect(abs(simd_length(left) - simd_length(ahead)) < 1e-4)
        #expect(Lane.middle.turned(ahead) == ahead)
    }

    @Test("every fruit is gone before the next one reaches you")
    func oneAtATime() {
        #expect(Level.impossible.flightDuration < Level.impossible.spawnInterval)
    }
}
