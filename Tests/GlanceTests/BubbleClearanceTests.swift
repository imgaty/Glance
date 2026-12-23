import AppKit
import SwiftUI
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

    /// Running back into the notch, the bubble keeps showing what it showed, and a call's time made it
    /// wider than its place there: its end stood 10 points past the notch's, and was gone in one frame.
    @Test("The bubble is as wide as its place, whatever it shows")
    @MainActor func bubbleWidth() throws {
        let h: CGFloat = 32
        let call = CallShown(name: "Alex Morgan", over: "FaceTime", phase: .connected(since: .now - 754))
        #expect(CallBubbleMark.width(for: call, restingHeight: h) > h * 1.5)
        let renderer = ImageRenderer(
            content: IslandBubble(shown: true, clock: nil, call: call, name: "", open: {}, restingHeight: h, width: h, notchEnd: 0, hidden: false)
                .frame(width: 200, height: h))
        renderer.scale = 1
        let picture = try NSBitmapImageRep(cgImage: #require(renderer.cgImage))
        // Its black past the notch's end, in a row above the words: a circle's there, from its gap off that end.
        let row = 6, r = h / 2, across = 2 * (r * r - pow(r - CGFloat(row) - 0.5, 2)).squareRoot()
        let black = (101..<picture.pixelsWide).filter { x in
            guard let color = picture.colorAt(x: x, y: row)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.5 else { return false }
            return max(color.redComponent, color.greenComponent, color.blueComponent) < 0.1
        }
        #expect(abs(CGFloat(black.count) - across) <= 1.5)
        #expect(try abs(CGFloat(#require(black.first)) - (100 + h * IslandBubble.gap + r - across / 2)) <= 1.5)
    }
}
