import SwiftUI
import Testing

@testable import Glance

@Suite("Play, pause and skip glyphs")
struct TransportGlyphTests {
    private func places(_ skips: Int) -> [SkipArrow.Place] {
        (0..<SkipArrow.count).map { SkipArrow(index: $0, skips: skips).place }
    }

    @Test("At rest, and after any number of presses, two arrows show, where Apple's do")
    func atRest() {
        for skips in 0..<9 {
            let shown = (0..<SkipArrow.count).map { SkipArrow(index: $0, skips: skips) }.filter(\.shown)
            #expect(shown.map(\.x).sorted() == [-26, 22])
            #expect(Set(places(skips)).count == SkipArrow.count)
        }
    }

    @Test("A press sends the front arrow ahead, the back one into its place, and a new one up behind")
    func press() {
        #expect(places(0) == [.front, .back, .waiting, .gone])
        #expect(places(1) == [.gone, .front, .back, .waiting])
        // The one sent ahead waits behind for its next turn, and is back in front a round later.
        #expect(places(4) == places(0))
        let arrows = (0..<3).map { SkipArrow(index: 0, skips: $0) }
        #expect(arrows.map(\.x) == [22, 70, -60])
        #expect(arrows.map(\.shown) == [true, false, false])
    }

    @Test("What leaves goes on the quick spring; the new arrow lights at Apple's three paces in turn")
    func springs() {
        #expect(SkipArrow(index: 0, skips: 1).growing == TransportGlyph.quick)
        #expect(SkipArrow(index: 0, skips: 1).fading == TransportGlyph.quick)
        let new = (1...4).map { skips in (0..<SkipArrow.count).map { SkipArrow(index: $0, skips: skips) }.first { $0.place == .back } }
        #expect(new.allSatisfy { $0?.growing == TransportGlyph.lively })
        #expect(new.map { $0?.fading } == [TransportGlyph.quick, TransportGlyph.soft, TransportGlyph.quicker, TransportGlyph.quick])
    }

    @Test("The outlines fill the space they're drawn in")
    func outlines() {
        for outline in [TransportOutline.arrow, .play, .pause] {
            let box = outline.path(in: CGRect(x: 10, y: 20, width: 30, height: 40)).boundingRect
            #expect(abs(box.minX - 10) < 0.1 && abs(box.minY - 20) < 0.1)
            #expect(abs(box.width - 30) < 0.1 && abs(box.height - 40) < 0.1)
        }
    }
}
