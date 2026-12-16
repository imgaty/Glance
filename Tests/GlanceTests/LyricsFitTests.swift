//
//  LyricsFitTests.swift
//  GlanceTests
//
//  Created by Gaty on 16/12/2026.
//

import Foundation
import Testing

@testable import Glance

/// A long line and its background vocals get in whole while they're sung, without widening the notch
/// (the user, 2026-12-16).
@MainActor
@Suite("Long lyrics fitting")
struct LyricsFitTests {
    /// The lyrics' height beside a 32-point camera.
    private let height: CGFloat = 108

    @Test("A line stays at full size while it gets in, and shrinks only as much as it has to")
    func scale() {
        #expect(LyricsFit.scale(of: [50], gap: 20, in: height) == 1)
        // Two rows and two of background vocals: over the fade, but in the room there is.
        #expect(LyricsFit.scale(of: [94], gap: 20, in: height) == 1)
        // Three rows and two: a tenth smaller, and then exactly as tall as the room.
        let scale = LyricsFit.scale(of: [118], gap: 20, in: height)
        #expect(scale > 0.88 && scale < 0.9)
        #expect(abs(scale * 118 - height * LyricsFit.bottom) < 0.001)
        // Never too small to read.
        #expect(LyricsFit.scale(of: [400], gap: 20, in: height) == LyricsFit.smallest)
        #expect(LyricsFit.scale(of: [], gap: 20, in: height) == 1)
        #expect(LyricsFit.scale(of: [0], gap: 20, in: 0) == 1)
    }

    @Test("Lines sung together share the room, the gap between them shrinking with them")
    func together() {
        #expect(LyricsFit.scale(of: [42, 42], gap: 20, in: height) == 1)
        let scale = LyricsFit.scale(of: [50, 50], gap: 20, in: height)
        #expect(scale > 0.87 && scale < 0.88)
        #expect(abs(scale * 120 - height * LyricsFit.bottom) < 0.001)
    }

    /// How tall text of so many rows is set so many times as wide: the rows get fewer as they get
    /// longer.
    private func tall(_ rows: CGFloat, _ spread: CGFloat) -> CGFloat { (rows / spread).rounded(.up) * 25 }

    @Test("Far too long for its rows, it's set in longer ones and stays larger than it would shrunk")
    func longerRows() {
        // What fits, or shrinks a little, keeps its rows.
        #expect(LyricsFit.spread(in: height) { tall(4, $0) } == 1)
        #expect(LyricsFit.spread(in: height) { _ in 118 } == 1)
        // Seven rows, as the user's line had: five.
        let spread = LyricsFit.spread(in: height) { tall(6.2, $0) }
        #expect(spread > 1)
        let scale = LyricsFit.scale(of: [tall(6.2, spread)], gap: 20, in: height)
        #expect(scale >= 1 / spread - 0.0001, "It's drawn to fill the column, and that has to fit")
        #expect(1 / spread > LyricsFit.scale(of: [tall(6.2, 1)], gap: 20, in: height) + 0.1)
        // As wide as lines go, and no wider.
        #expect(abs(LyricsFit.spread(in: height) { tall(40, $0) } - 1 / LyricsFit.smallest) < 0.001)
    }

    @Test("Lines sung together are set as wide as each other, for as long as they're there")
    func longerRowsTogether() {
        let entries = [
            TimedLyrics.Entry(start: 0, end: 3, item: .line("a")),
            TimedLyrics.Entry(start: 4, end: 9, item: .line("b"), until: 9),
            TimedLyrics.Entry(start: 6, end: 12, item: .line("c")),
            TimedLyrics.Entry(start: 13, end: 14, item: .interlude),
            TimedLyrics.Entry(start: 15, end: 18, item: .line("d")),
        ]
        let rows: [CGFloat] = [2, 2.6, 2.6, 0, 6.2]
        let spreads = LyricsFit.spreads(of: entries, in: height) { tall(rows[$0], $1) }
        #expect(Set(spreads.keys) == [1, 2, 4])
        #expect(spreads[1] == spreads[2])
        // Each alone would have fit as it was.
        #expect(LyricsFit.spread(in: height) { tall(2.6, $0) } == 1)
        #expect(LyricsFit.spreads(of: [], in: height) { _, _ in 0 }.isEmpty)
    }

    @Test("Set in longer rows, it's at its size before it's sung, while it is and after")
    func longerRowsStill() {
        let motion = LyricsMotion(), start = Date(timeIntervalSinceReferenceDate: 0)
        let rest: [Int: CGFloat] = [1: 0.8]
        motion.follow(sung: 0...0, focus: 0, targets: [0: 10, 1: 80, 2: 200], rest: rest, still: false, at: start)
        #expect(motion.fit(1, at: start) == 0.8 && motion.fit(0, at: start) == 1)
        motion.follow(sung: 1...1, focus: 1, targets: [0: -60, 1: 0, 2: 125], fit: 0.8, rest: rest, still: false, at: start + 1)
        motion.follow(sung: 2...2, focus: 2, targets: [1: -120, 2: 10], rest: rest, still: false, at: start + 4)
        for step in 0...80 { #expect(abs(motion.fit(1, at: start + 4 + Double(step) / 20) - 0.8) < 0.0001) }
    }

    @Test("The fade at the bottom keeps under what's sung, and stays where it was for anything shorter or too long")
    func fade() {
        #expect(LyricsFit.fade(under: 50, in: height) == LyricsFit.fade)
        #expect(abs(LyricsFit.fade(under: 94, in: height) - 94 / height) < 0.001)
        #expect(abs(LyricsFit.fade(under: height * LyricsFit.bottom, in: height) - LyricsFit.bottom) < 0.001)
        #expect(LyricsFit.fade(under: 130, in: height) == LyricsFit.fade)
        #expect(LyricsFit.fade(under: 0, in: 0) == LyricsFit.fade)
    }

    @Test("It shrinks as it's taken up and grows back as it's left, smoothly, on the lines' own spring")
    func flexes() {
        let motion = LyricsMotion(), start = Date(timeIntervalSinceReferenceDate: 0)
        let spring = TimedLyrics.Spring.lineChange(gap: 1)
        let before: [Int: CGFloat] = [0: 10, 1: 80, 2: 200], after: [Int: CGFloat] = [0: -60, 1: 0, 2: 125]
        motion.follow(sung: 0...0, focus: 0, targets: before, still: false, at: start)
        #expect(motion.fit(1, at: start) == 1)
        #expect(motion.fade(at: start) == LyricsFit.fade)
        // Taken up: the long line alone shrinks, over several frames, and the fade moves off it.
        let taken = start + 1
        motion.follow(sung: 1...1, focus: 1, targets: after, spring: spring, fit: 0.8, fade: 0.97, still: false, at: taken)
        var last = motion.fit(1, at: taken)
        #expect(last == 1)
        for frame in 1...120 {
            let now = taken + Double(frame) / 60, fit = motion.fit(1, at: now)
            #expect(abs(fit - last) < 0.02, "It jumped")
            #expect(fit > 0.75 && fit <= 1)
            last = fit
        }
        #expect(abs(last - 0.8) < 0.002)
        #expect(abs(motion.fade(at: taken + 2) - 0.97) < 0.002)
        #expect(motion.fit(0, at: taken + 1) == 1 && motion.fit(2, at: taken + 1) == 1)
        // Left: back to its size.
        let left = taken + 2
        motion.follow(sung: 2...2, focus: 2, targets: [1: -120, 2: 10], spring: spring, still: false, at: left)
        #expect(abs(motion.fit(1, at: left) - 0.8) < 0.002)
        #expect(abs(motion.fit(1, at: left + 2) - 1) < 0.002)
        #expect(motion.fade(at: left + 2) >= LyricsFit.fade)
    }

    @Test("With Reduce Motion, it's at its size at once")
    func still() {
        let motion = LyricsMotion(), start = Date(timeIntervalSinceReferenceDate: 0)
        motion.follow(sung: 0...0, focus: 0, targets: [0: 10, 1: 80], still: true, at: start)
        motion.follow(sung: 1...1, focus: 1, targets: [0: -60, 1: 0], fit: 0.8, fade: 0.97, still: true, at: start + 1)
        #expect(abs(motion.fit(1, at: start + 1) - 0.8) < 0.0001)
        #expect(abs(motion.fade(at: start + 1) - 0.97) < 0.0001)
    }

    @Test("Opened in the middle of a long line, it's at its size from the first frame")
    func openedOnIt() {
        let motion = LyricsMotion(), start = Date(timeIntervalSinceReferenceDate: 0)
        motion.follow(sung: 1...1, focus: 1, targets: [0: -60, 1: 0], fit: 0.8, fade: 0.97, still: false, at: start)
        #expect(motion.fit(1, at: start) == 0.8)
        #expect(motion.fade(at: start) == 0.97)
    }
}
