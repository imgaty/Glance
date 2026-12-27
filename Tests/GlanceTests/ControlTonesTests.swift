import SwiftUI
import Testing

@testable import Glance

/// The player's outer controls, in two tones as macOS draws AirPods Pro.
@MainActor
@Suite("Two tones of the player's controls")
struct ControlTonesTests {
    /// How much of what's drawn is in each strength, out of 255, large and white.
    private func strengths(_ look: ControlLook) -> [Int: Double] {
        let drawn = drawn(look)
        return Dictionary(grouping: drawn) { $0 }.mapValues { Double($0.count) / Double(max(1, drawn.count)) }
    }

    /// How much of the picture it covers.
    private func inked(_ look: ControlLook) -> Int { drawn(look).count }

    private func drawn(_ look: ControlLook) -> [Int] {
        let renderer = ImageRenderer(content: ControlGlyph(look: look, size: 80).foregroundStyle(.white).frame(width: 160, height: 160))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return [] }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return stride(from: 3, to: pixels.count, by: 4).map { Int(pixels[$0]) }.filter { $0 > 8 }
    }

    nonisolated static let looks = [
        ControlLook(symbol: "shuffle"), ControlLook(symbol: "shuffle", slashed: true), ControlLook(symbol: "repeat"), ControlLook(symbol: "repeat.1"),
        ControlLook(symbol: "quote.bubble"), ControlLook(symbol: "quote.bubble.fill"), ControlLook(symbol: "airpods.pro"), ControlLook(symbol: "airpods.gen3"), ControlLook(symbol: "airpods.gen4"),
        ControlLook(symbol: "airpods"), ControlLook(symbol: "airpodsmax"), ControlLook(symbol: "headphones"),
        ControlLook(symbol: "homepod.fill"), ControlLook(symbol: "homepodmini.fill"), ControlLook(symbol: "airplayaudio"),
    ]

    @Test("Each shows the iPhone's gray and half of it, and nothing stronger", arguments: looks)
    func twoTones(_ look: ControlLook) {
        let shown = strengths(look)
        let first = Int((TransportGlyph.sideStrength * 255).rounded()), second = Int((TransportGlyph.sideStrength * ControlTones.second * 255).rounded())
        #expect((shown.keys.max() ?? 0) <= first + 2)
        #expect(shown.filter { abs($0.key - first) <= 2 }.values.reduce(0, +) > 0.15)
        #expect(shown.filter { abs($0.key - second) <= 3 }.values.reduce(0, +) > 0.04)
    }

    @Test("The speaker's three waves always show, lit in the first tone as far as the volume, as in the menu bar", arguments: [0.1, 0.5, 1])
    func speaker(volume: Double) throws {
        let first = Int((TransportGlyph.sideStrength * 255).rounded())
        func waves(_ level: Double) -> (lit: Int, faint: Int) {
            let shown = Dictionary(grouping: drawn(ControlLook(symbol: "speaker.wave.3.fill", value: AudioOutput.waves(level)))) { $0 }.mapValues(\.count)
            let lit = shown.filter { abs($0.key - first) <= 2 }.values.reduce(0, +)
            // macOS's own faint waves, three tenths as strong.
            return (lit, shown.filter { abs($0.key - Int(Double(first) * 0.3)) <= 2 }.values.reduce(0, +))
        }
        let whole = waves(1), shown = waves(volume)
        #expect(whole.lit > 1000)
        #expect(whole.faint < 100)
        // What isn't lit is there all the same.
        #expect(abs(shown.lit + shown.faint - whole.lit) < whole.lit / 20)
        #expect(volume == 1 || shown.faint > 500)
        #expect(volume != 0.1 || shown.faint > waves(0.5).faint)
    }

    @Test("The star is hollow, all of it in the first tone, and filled in for a favorite")
    func favorite() {
        let first = Int((TransportGlyph.sideStrength * 255).rounded())
        let hollow = strengths(ControlLook(symbol: "star")), filled = strengths(ControlLook(symbol: "star.fill"))
        #expect(hollow.filter { abs($0.key - first) <= 2 }.values.reduce(0, +) > 0.6)
        #expect(filled.filter { abs($0.key - first) <= 2 }.values.reduce(0, +) > 0.85)
        #expect(Double(inked(ControlLook(symbol: "star"))) < 0.7 * Double(inked(ControlLook(symbol: "star.fill"))))
    }
}
