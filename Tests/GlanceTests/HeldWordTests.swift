//
//  HeldWordTests.swift
//  GlanceTests
//
//  Created by Gaty on 11/12/2026.
//

import AppKit
import SwiftUI
import Testing

@testable import Glance

/// A word held long, as Music draws it: it swells and rises smoothly, and glows for as long as
/// it's held, on what isn't lit yet too.
@MainActor
@Suite("A word held long")
struct HeldWordTests {
    /// The line drawn as the lyrics draw it, in white on black, two pixels to a point.
    private func render(
        _ text: String, _ syllables: [TimedLyrics.Syllable], at time: Double, letGo: Double? = nil, still: Bool = false
    ) -> (bytes: [UInt8], width: Int, height: Int) {
        let view = Text(text).font(NotchType.lyric).foregroundStyle(.white)
            .textRenderer(SungLine(syllables: syllables, time: time, light: 1, letGo: letGo, still: still))
            .fixedSize()
            .padding(20)
            .background(Color.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return ([], 0, 0) }
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (bytes, width, height)
    }

    /// "misery", its last syllable held for 18 seconds.
    private let misery = [
        TimedLyrics.Syllable(range: 0..<2, start: 0, end: 0.5, characters: 2, wordCharacters: 6),
        TimedLyrics.Syllable(range: 2..<4, start: 0.5, end: 1.1, characters: 2, wordCharacters: 6),
        TimedLyrics.Syllable(range: 4..<6, start: 1.1, end: 19, characters: 2, wordCharacters: 6),
    ]

    @Test("Its glyphs swell and rise without jumping from pixel to pixel")
    func smooth() {
        // Every frame at 120 a second while its glyphs swell, one after another.
        var heights: [Double] = []
        for frame in 0..<360 {
            let (bytes, width, height) = render("misery", misery, at: 0.2 + Double(frame) / 120)
            var weighted = 0.0, total = 0.0
            for y in 0..<height {
                for x in 0..<width {
                    let value = Double(bytes[(y * width + x) * 4])
                    weighted += value * Double(y)
                    total += value
                }
            }
            heights.append(weighted / total)
        }
        // Moving smoothly, it never moves much more or less in one frame than in the frames
        // either side; snapped to whole pixels, a glyph jumps a pixel in one frame and stays put
        // in the next.
        let jumps = (1..<(heights.count - 1)).map { abs(heights[$0 - 1] - 2 * heights[$0] + heights[$0 + 1]) }
        #expect(jumps.max()! < 0.05)
        // And it does rise.
        #expect(heights.last! < heights.first! - 0.5)
    }

    /// The rows, in pixels, its solid letters reach from and to.
    private func span(_ image: (bytes: [UInt8], width: Int, height: Int)) -> (top: Int, bottom: Int) {
        let rows = (0..<image.height).filter { y in (0..<image.width).contains { image.bytes[(y * image.width + $0) * 4] > 70 } }
        return (rows.first!, rows.last!)
    }

    @Test("Held on, its letters go back to their size by themselves, a pixel or two up, and it still glows")
    func restsWhileSung() {
        let before = span(render("misery", misery, at: 0.05)), grown = span(render("misery", misery, at: 5))
        let rested = span(render("misery", misery, at: 14.5))
        #expect(grown.bottom - grown.top > before.bottom - before.top + 1)
        #expect(abs((rested.bottom - rested.top) - (before.bottom - before.top)) <= 1)
        #expect(rested.top < before.top)
        // The glow is in the gaps: black without it.
        let held = render("misery", misery, at: 14.5, still: true)
        let gone = render("misery", misery, at: 14.5, letGo: 3, still: true)
        func light(_ image: (bytes: [UInt8], width: Int, height: Int)) -> Int { stride(from: 0, to: image.bytes.count, by: 4).reduce(0) { $0 + Int(image.bytes[$1]) } }
        #expect(Double(light(held)) > Double(light(gone)) * 1.1)
    }

    @Test("It glows on the letters not lit yet too, as Music's word does")
    func glowsWhereUnlit() {
        // The same 10-second word, held or not: 8 letters and over aren't emphasized. Reduce
        // Motion keeps the glyphs where they are, so only the glow tells them apart.
        let held = [TimedLyrics.Syllable(range: 0..<3, start: 0, end: 10, characters: 3, wordCharacters: 3)]
        let plain = [TimedLyrics.Syllable(range: 0..<3, start: 0, end: 10, characters: 3, wordCharacters: 8)]
        // A second in, the edge hasn't reached the word's second half.
        let glowing = render("ohm", held, at: 1.2, still: true)
        let flat = render("ohm", plain, at: 1.2, still: true)
        #expect(glowing.width == flat.width && glowing.height == flat.height)
        var columns: [Int] = []
        for x in 0..<flat.width where (0..<flat.height).contains(where: { flat.bytes[($0 * flat.width + x) * 4] > 20 }) { columns.append(x) }
        let half = (columns.min()! + columns.max()!) / 2
        func brightness(_ image: (bytes: [UInt8], width: Int, height: Int)) -> Double {
            var total = 0.0
            for y in 0..<image.height {
                for x in half..<image.width { total += Double(image.bytes[(y * image.width + x) * 4]) }
            }
            return total
        }
        #expect(brightness(glowing) > brightness(flat) * 1.05)
    }
}
