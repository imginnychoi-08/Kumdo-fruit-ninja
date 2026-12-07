import Testing
import simd
@testable import KendoCore

struct ReachTests {
    @Test("fruit is cut with the arms extended, well beyond the resting guard")
    func farther() {
        let distance = -StrikeZone.men.strikeOffset(reach: 0.9).z
        #expect(abs(distance - 1.23) < 1e-4)
    }

    @Test("reaching means pushing the hands out or swinging fast, not holding your guard")
    func reaching() {
        let head = SIMD3<Float>(0, 1.6, 0)
        let guardPose = BladePose(hilt: [0, 1.0, -0.35], tip: [0, 1.3, -1.2])
        let extended = BladePose(hilt: [0, 1.4, -0.6], tip: [0, 1.5, -1.5])
        #expect(!Reach.isReaching(guardPose, head: head, tipSpeed: 0.2))
        #expect(Reach.isReaching(extended, head: head, tipSpeed: 0.2))
        #expect(Reach.isReaching(guardPose, head: head, tipSpeed: 3))
    }

    @Test("the slash streak keeps only recent points of a fast swing")
    func streak() {
        let empty = SlashTrail()
        let slow = empty.updated(point: [0, 0, 0], tipSpeed: 0.5, time: 0)
        let fast = slow.updated(point: [0, 1, 0], tipSpeed: 4, time: 1)
            .updated(point: [0, 2, 0], tipSpeed: 4, time: 1.05)
        #expect(slow.samples.isEmpty)
        #expect(fast.samples.count == 2)
        #expect(fast.updated(point: [0, 2, 0], tipSpeed: 0, time: 2).samples.isEmpty)
        #expect(empty.samples.isEmpty)
    }
}
