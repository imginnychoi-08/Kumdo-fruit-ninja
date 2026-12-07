import Testing
import simd
@testable import KendoCore

struct LevelTests {
    private func requests(_ level: Level, count: Int) -> [SpawnRequest] {
        var spawner = FruitSpawner(seed: 5, level: level)
        var result: [SpawnRequest] = []
        while result.count < count {
            let (next, request) = spawner.advanced(by: level.spawnInterval, aliveCount: 0)
            spawner = next
            if let request { result.append(request) }
        }
        return result
    }

    @Test("each level up flies faster, comes more often and has more bombs")
    func harder() {
        for (easier, harder) in zip(Level.allCases, Level.allCases.dropFirst()) {
            #expect(harder.flightDuration < easier.flightDuration)
            #expect(harder.spawnInterval < easier.spawnInterval)
            #expect(harder.bombChance > easier.bombChance)
        }
    }

    @Test("bombs turn up on every level, but never two in a row", arguments: Level.allCases)
    func bombs(level: Level) {
        let bombs = requests(level, count: 300).map(\.isBomb)
        #expect(bombs.contains(true))
        #expect(!zip(bombs, bombs.dropFirst()).contains { $0 && $1 })
    }

    @Test("a bomb costs points, never below zero, and ends the combo")
    func penalty() {
        let board = ScoreBoard(score: 500, combo: 4, bestCombo: 4).recordingBomb()
        #expect(board.score == 500 - ScoreBoard.bombPenalty)
        #expect(board.combo == 0 && board.bestCombo == 4 && board.bombs == 1)
        #expect(ScoreBoard(score: 50).recordingBomb().score == 0)
    }

    @Test("mangoes are on the menu")
    func mango() {
        #expect(FruitKind.allCases.contains(.mango))
    }
}

struct TextureCoordinateTests {
    @Test("a cut face maps its middle to the texture's centre and its edge to the rim")
    func cutFace() throws {
        let body = FruitKind.apple.makeBody()
        let (piece, _) = try #require(body.cut(by: Plane(normal: [1, 0, 0], offset: 0)))
        let geometry = piece.body.geometry()
        #expect(geometry.uvs.count == geometry.positions.count)
        let radii = geometry.triangleKinds.indices
            .filter { geometry.triangleKinds[$0] == .fracture }
            .flatMap { triangle in (0..<3).map { simd_distance(geometry.uvs[triangle * 3 + $0], [0.5, 0.5]) } }
        #expect(radii.allSatisfy { $0 < 0.001 || abs($0 - 0.5) < 0.001 })
        #expect(radii.contains { $0 < 0.001 })
    }

    @Test("no skin triangle stretches the long way round the texture", arguments: FruitKind.allCases)
    func seam(kind: FruitKind) {
        let geometry = kind.makeBody().geometry()
        for triangle in geometry.triangleKinds.indices {
            let u = (0..<3).map { geometry.uvs[triangle * 3 + $0].x }
            #expect(u.max()! - u.min()! <= 0.5)
        }
    }
}
