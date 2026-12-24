import AppKit
import SwiftUI
import Testing

@testable import Glance

@Suite("The bubble off the notch's end")
struct BubbleClearanceTests {
    /// Running back into the notch, the bubble keeps showing what it showed, and a call's time made it
    /// wider than its place there: its end stood 10 points past the notch's, and was gone in one frame.
    @Test("The bubble is a circle, whatever it shows")
    @MainActor func bubbleWidth() throws {
        let h: CGFloat = 32
        let call = CallShown(name: "Alex Morgan", over: "FaceTime", phase: .connected(since: .now - 754))
        let renderer = ImageRenderer(
            content: IslandBubble(shown: true, clock: nil, call: call, name: "", open: {}, restingHeight: h, notchEnd: 0, hidden: false)
                .frame(width: 200, height: h))
        renderer.scale = 1
        let picture = try NSBitmapImageRep(cgImage: #require(renderer.cgImage))
        // Its black past the notch's end, in a row above the phone: a circle's there, from its gap off that end.
        let row = 3, r = h / 2, across = 2 * (r * r - pow(r - CGFloat(row) - 0.5, 2)).squareRoot()
        let black = (101..<picture.pixelsWide).filter { x in
            guard let color = picture.colorAt(x: x, y: row)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.5 else { return false }
            return max(color.redComponent, color.greenComponent, color.blueComponent) < 0.1
        }
        #expect(abs(CGFloat(black.count) - across) <= 1.5)
        #expect(try abs(CGFloat(#require(black.first)) - (100 + h * IslandBubble.gap + r - across / 2)) <= 1.5)
    }
}
