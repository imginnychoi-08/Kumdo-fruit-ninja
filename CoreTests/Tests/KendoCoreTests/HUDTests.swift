import Testing
import simd
@testable import KendoCore

struct HUDTests {
    @Test("time reads as minutes and seconds, never negative")
    func clock() {
        #expect(HUDText.clock(seconds: 60) == "1:00")
        #expect(HUDText.clock(seconds: 7) == "0:07")
        #expect(HUDText.clock(seconds: -3) == "0:00")
    }

    @Test("the combo bar fills at the largest scoring combo and stays full")
    func comboBar() {
        #expect(HUDText.comboFraction(0) == 0)
        #expect(HUDText.comboFraction(5) == 0.5)
        #expect(HUDText.comboFraction(25) == 1)
    }

    @Test("the prompt follows the combo")
    func prompt() {
        #expect(HUDText.comboPrompt(0) == "CUT TO START")
        #expect(HUDText.comboPrompt(3) == "KEEP GOING!")
        #expect(HUDText.comboPrompt(10) == "MAX COMBO!")
    }

    @Test("the trail ribbon runs below the flight path from launch to strike")
    func trail() {
        let path = FlightPath(start: [0, 1, -3], strike: [0, 1, -1], duration: 1.6)
        let points = path.ribbon(width: 0.02, drop: 0.08, segments: 10)
        #expect(points.count == 22)
        #expect(simd_distance((points[0] + points[1]) / 2, [0, 0.92, -3]) < 1e-4)
        #expect(simd_distance((points[20] + points[21]) / 2, [0, 0.92, -1]) < 1e-4)
        #expect(abs(simd_distance(points[0], points[1]) - 0.02) < 1e-4)
    }
}
