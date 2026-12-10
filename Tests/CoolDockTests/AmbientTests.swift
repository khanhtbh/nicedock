import CoreGraphics
import Testing
@testable import CoolDock

/// The logic behind the Ambient widgets (the drawing itself is checked by renders).
@Suite struct AmbientTests {
    @Test func oceanHelpersMatchThePythonOriginal() {
        // Reference values from ascii-ocean's ocean.py.
        #expect(Ocean.hash3(1, 2, 3) == 0.6394013063982129)
        #expect(Ocean.hash3(-7, 400, 9) == 0.5190792344510555)
        #expect(Ocean.hash3(123_456_789, 5, 7) == 0.06695587816648185)
        #expect(Ocean.mix(Ocean.RGB(0, 0, 0), Ocean.RGB(255, 128, 10), 0.5) == Ocean.RGB(128, 64, 5))
        #expect(abs(Ocean.angleDiff(3, -3) - 0.28318530717958623) < 1e-12)
    }

    @Test func everyCreatureDrawsInEveryStyle() {
        for name in Ocean.creatures {
            let c = Ocean.make(name)
            for _ in 0..<120 { c.step(Ocean.STEP, Ocean.size(60 * Ocean.CW, 30 * Ocean.CH, c)) }
            for style in Ocean.styles {
                let f = Ocean.frame(c, cols: 60, rows: 30, style: style, colour: c.colour, background: "night")
                #expect(f.cells.compactMap { $0 }.count > 40, "\(name) in \(style) style draws something")
            }
        }
    }

    @Test func skyFollowsTheSun() {
        let rise = 6.5 * 3600, set = 18.5 * 3600
        #expect(AmbientSky.colors(now: 2 * 3600, rise: rise, set: set) == AmbientSky.night)
        #expect(AmbientSky.colors(now: 12 * 3600, rise: rise, set: set) == AmbientSky.day)
        #expect(AmbientSky.colors(now: 23 * 3600, rise: rise, set: set) == AmbientSky.night)
        #expect(AmbientSky.darkness(AmbientSky.night) == 1 && AmbientSky.darkness(AmbientSky.day) == 0)
        let dusk = AmbientSky.darkness(AmbientSky.colors(now: set + 20 * 60, rise: rise, set: set))
        #expect(dusk > 0 && dusk < 1, "twilight is in between")
    }
}
