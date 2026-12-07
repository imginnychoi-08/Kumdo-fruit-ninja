import Testing
import simd
@testable import KendoCore

struct ScoreBoardTests {
    private let cleanCut = CutResult(kind: .apple, speed: 6, alignment: 1, zone: .men, timing: .perfect)

    @Test("a cut adds points and builds the combo without changing the original")
    func recordsCut() {
        let start = ScoreBoard()
        let after = start.recording(cleanCut).recording(cleanCut)
        #expect(after.score > 0)
        #expect(after.combo == 2)
        #expect(after.cuts == 2)
        #expect(start == ScoreBoard())
    }

    @Test("a miss resets the combo but keeps the best combo")
    func miss() {
        let board = ScoreBoard().recording(cleanCut).recording(cleanCut).recording(cleanCut).recordingMiss()
        #expect(board.combo == 0)
        #expect(board.bestCombo == 3)
        #expect(board.misses == 1)
    }

    @Test("faster, cleaner cuts score more")
    func quality() {
        let sloppy = CutResult(kind: .apple, speed: 2, alignment: 0.4, zone: .men, timing: .perfect)
        #expect(ScoreBoard.points(for: cleanCut, combo: 0) > ScoreBoard.points(for: sloppy, combo: 0))
        #expect(ScoreBoard.points(for: cleanCut, combo: 5) > ScoreBoard.points(for: cleanCut, combo: 0))
    }

    @Test("better timing scores more")
    func timingPoints() {
        func points(_ timing: Timing) -> Int {
            ScoreBoard.points(for: CutResult(kind: .apple, speed: 6, alignment: 1, zone: .men, timing: timing), combo: 0)
        }
        #expect(points(.perfect) > points(.good))
        #expect(points(.good) > points(.early))
        #expect(points(.early) == points(.late))
    }
}

struct OneEuroFilterTests {
    @Test("a still input passes through unchanged")
    func steady() throws {
        var filter = OneEuroFilter()
        for _ in 0..<30 { filter = filter.filtering([1, 2, 3], dt: 1.0 / 90) }
        #expect(simd_distance(try #require(filter.value), [1, 2, 3]) < 1e-5)
    }

    @Test("jitter around a still point is reduced")
    func reducesJitter() throws {
        var filter = OneEuroFilter()
        var worst: Float = 0
        for i in 0..<180 {
            let noise: Float = i.isMultiple(of: 2) ? 0.004 : -0.004
            filter = filter.filtering([noise, 0, 0], dt: 1.0 / 90)
            if i > 30 { worst = max(worst, abs(try #require(filter.value).x)) }
        }
        #expect(worst < 0.002)
    }

    @Test("a fast swing is followed closely")
    func followsFastMotion() throws {
        var filter = OneEuroFilter()
        var x: Float = 0
        for _ in 0..<45 {
            x += 10.0 / 90 // 10 m/s
            filter = filter.filtering([x, 0, 0], dt: 1.0 / 90)
        }
        #expect(abs(try #require(filter.value).x - x) < 0.06)
    }
}

struct StillnessDetectorTests {
    @Test("holding still for a second completes")
    func completes() {
        var detector = StillnessDetector()
        for _ in 0..<100 { detector = detector.updated(with: [[0, 1, 0], [0.5, 1, 0]], dt: 0.011) }
        #expect(detector.isComplete)
        #expect(detector.progress == 1)
    }

    @Test("moving resets the timer")
    func resets() {
        var detector = StillnessDetector()
        for _ in 0..<60 { detector = detector.updated(with: [[0, 1, 0]], dt: 0.011) }
        detector = detector.updated(with: [[0.05, 1, 0]], dt: 0.011)
        #expect(detector.progress == 0)
        #expect(!detector.isComplete)
    }
}

struct PracticeCircleTests {
    @Test("head position is checked horizontally against the circle")
    func status() {
        let circle = PracticeCircle(center: [0, 1.6, 0])
        #expect(circle.status(head: [0.1, 1.2, 0]) == .safe)
        #expect(circle.status(head: [0, 1.6, -circle.radius * 0.9]) == .nearEdge)
        #expect(circle.status(head: [circle.radius * 1.2, 1.6, 0]) == .outside)
    }
}

struct FruitSpawnerTests {
    private func requests(seed: UInt64, count: Int) -> [SpawnRequest] {
        var spawner = FruitSpawner(seed: seed)
        var result: [SpawnRequest] = []
        while result.count < count {
            let (next, request) = spawner.advanced(by: Level.medium.spawnInterval, aliveCount: 0)
            spawner = next
            if let request { result.append(request) }
        }
        return result
    }

    @Test("every fruit and every strike zone turns up")
    func variety() {
        let all = requests(seed: 3, count: 200)
        #expect(Set(all.map(\.kind)) == Set(FruitKind.allCases))
        #expect(Set(all.map(\.zone)) == Set(StrikeZone.allCases))
    }

    @Test("holds back while the limit of flying fruit is reached")
    func limit() {
        let (_, blocked) = FruitSpawner(seed: 1).advanced(by: 10, aliveCount: Level.medium.maxAlive)
        #expect(blocked == nil)
    }

    @Test("same seed gives the same fruit")
    func deterministic() {
        #expect(requests(seed: 9, count: 5) == requests(seed: 9, count: 5))
    }
}

struct FlightPathTests {
    private let path = FlightPath(start: [0, 1.6, -2.6], strike: [0.1, 1.2, -1], duration: 1.6)

    @Test("starts at the launch point and reaches the strike point on time")
    func endpoints() {
        #expect(simd_distance(path.position(at: 0), path.start) < 1e-5)
        #expect(simd_distance(path.position(at: 1.6), path.strike) < 1e-5)
    }

    @Test("keeps coming past the strike point")
    func continues() {
        #expect(path.position(at: 1.9).z > path.strike.z)
    }

    @Test("velocity matches the motion")
    func velocity() {
        let numeric = (path.position(at: 0.501) - path.position(at: 0.499)) / 0.002
        #expect(simd_distance(numeric, path.velocity(at: 0.5)) < 0.01)
    }

    @Test("each strike zone aims at its own height: head highest, wrist lowest")
    func heights() {
        #expect(StrikeZone.men.strikeOffset(reach: 0.9).y > StrikeZone.chest.strikeOffset(reach: 0.9).y)
        #expect(StrikeZone.chest.strikeOffset(reach: 0.9).y > StrikeZone.kote.strikeOffset(reach: 0.9).y)
    }

    @Test("a longer stick meets the fruit farther away, within safe limits")
    func reach() {
        let short = StrikeZone.men.strikeOffset(reach: 0.3).z
        let long = StrikeZone.men.strikeOffset(reach: 1.6).z
        #expect(long < short)
        #expect(short <= -0.6 && long >= -1.55)
    }
}

struct TimingTests {
    @Test("timing is judged from how far off the strike moment the cut was", arguments: [
        (Float(0), Timing.perfect), (0.08, .perfect), (-0.08, .perfect),
        (0.15, .good), (-0.15, .good), (-0.3, .early), (0.3, .late),
    ])
    func judge(error: Float, expected: Timing) {
        #expect(Timing.judge(secondsFromStrike: error) == expected)
    }
}

struct CountdownTests {
    @Test("counts 3, 2, 1 over three seconds, then finishes")
    func counts() {
        var countdown = Countdown()
        var shown = [countdown.secondsLeft]
        while !countdown.isFinished {
            countdown = countdown.advanced(by: 0.25)
            if countdown.secondsLeft != shown.last { shown.append(countdown.secondsLeft) }
        }
        #expect(shown == [3, 2, 1, 0])
    }
}

struct DropoutToleranceTests {
    @Test("a brief tracking dropout is forgiven, a long one is not")
    func tolerance() {
        let brief = DropoutTolerance().missing(for: 0.1)
        #expect(!brief.isExpired)
        #expect(brief.missing(for: DropoutTolerance.limit).isExpired)
    }
}
