import Testing
@testable import KendoCore

struct AtmosphereTests {
    @Test("the backdrop clears when you need to see your room")
    func opacity() {
        #expect(Backdrop.opacity(isCalibrating: false, safety: .safe) == 1)
        #expect(Backdrop.opacity(isCalibrating: true, safety: .safe) < 0.5)
        #expect(Backdrop.opacity(isCalibrating: false, safety: .nearEdge) < 0.5)
        #expect(Backdrop.opacity(isCalibrating: false, safety: .outside) < 0.1)
        #expect(Backdrop.opacity(isCalibrating: true, safety: .outside) < 0.1)
    }

    @Test("stars go from none to three with the share of clean cuts, in halves")
    func stars() {
        #expect(StarRating.stars(for: ScoreBoard()) == 0)
        #expect(StarRating.stars(for: ScoreBoard(cuts: 10)) == 3)
        #expect(StarRating.stars(for: ScoreBoard(cuts: 5, misses: 5)) == 1.5)
        #expect(StarRating.stars(for: ScoreBoard(cuts: 8, misses: 1, bombs: 1)) == 2.5)
    }
}
