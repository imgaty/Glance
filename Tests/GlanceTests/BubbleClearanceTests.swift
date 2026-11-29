import CoreGraphics
import Testing

@testable import Glance

@Suite("The bubble beside an open view")
struct BubbleClearanceTests {
    @Test("Beside an open view the bubble rests its gap from the notch's curve, not from the flare's tip")
    func bubbleClearance() {
        let h: CGFloat = 32, wanted = h * IslandBubble.gap
        // No flare, or the closed notch's small one: its gap from the straight side, as before.
        #expect(abs(IslandBubble.clearance(flare: 0, height: h) - wanted) < 0.01)
        #expect(abs(IslandBubble.clearance(flare: 6, height: h) - wanted) < 0.01)
        // An open view's: well inside where measuring from the flare's tip put it, and never nearer
        // than the gap to the outline level with its middle.
        for flare: CGFloat in [12, 19, 24, 36] {
            let rest = IslandBubble.clearance(flare: flare, height: h)
            #expect(rest < flare + wanted - 10)
            let r = h / 2
            let middle = r < flare ? flare - (flare * flare - (flare - r) * (flare - r)).squareRoot() : 0
            #expect(rest - middle >= wanted - 0.01)
        }
        #expect(IslandBubble.clearance(flare: 36, height: h) > IslandBubble.clearance(flare: 24, height: h))
    }
}
