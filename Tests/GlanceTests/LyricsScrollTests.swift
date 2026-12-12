//
//  LyricsScrollTests.swift
//  GlanceTests
//
//  Created by Gaty on 10/12/2026.
//

import CoreGraphics
import Foundation
import Testing

@testable import Glance

/// Scrolling through the lyrics by hand.
@MainActor
@Suite("Scrolling the lyrics")
struct LyricsScrollTests {
    /// The lines follow the scroll, as far as their limits each way.
    @Test func followsWithinLimits() {
        let scroll = LyricsScroll()
        scroll.limits = -300...0
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        scroll.move(by: -120, at: start)
        #expect(scroll.offset == -120)
        scroll.move(by: -500, at: start)
        #expect(scroll.offset == -300)
        scroll.move(by: 800, at: start)
        #expect(scroll.offset == 0)
        // A mouse's wheel moves them further a notch.
        scroll.move(by: -2, precise: false, at: start)
        #expect(scroll.offset == -32)
        // Lyrics without times stay where they're left.
        #expect(scroll.shown(at: start.addingTimeInterval(60)) == -32)
    }

    /// Lyrics timed by the line go back to the line being sung once left alone, and the next scroll
    /// starts from there.
    @Test func timedLinesGoBack() {
        let scroll = LyricsScroll()
        scroll.returns = true
        scroll.limits = -400...400
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        scroll.move(by: 200, at: start)
        #expect(scroll.shown(at: start.addingTimeInterval(LyricsScroll.rest)) == 200)
        let partway = scroll.shown(at: start.addingTimeInterval(LyricsScroll.rest + 0.2))
        #expect(partway > 0 && partway < 200)
        #expect(scroll.shown(at: start.addingTimeInterval(LyricsScroll.rest + LyricsScroll.settling)) == 0)
        scroll.move(by: 50, at: start.addingTimeInterval(10))
        #expect(scroll.offset == 50)
    }

    /// A new song's lyrics start at the top.
    @Test func reset() {
        let scroll = LyricsScroll()
        scroll.limits = -300...0
        scroll.move(by: -100)
        scroll.reset()
        #expect(scroll.offset == 0)
    }

    /// The lyrics' side starts at the middle of the gap between the player and the lyrics, and runs
    /// to the notch's right edge.
    @Test func lyricsSide() {
        // A 400-point player and 250 points of lyrics, centered on 1000: the player from 675 to
        // 1075, its padding from 1061; the lyrics' lines from 1087. The middle is 1074.
        let middle = 1000 - 325 + 400 + (LyricsView.inset - PlayerLayout.padding) / 2
        #expect(middle == 1074)
        #expect(NotchController.overLyrics(x: 1074, center: 1000, player: 400, lyrics: 250))
        #expect(NotchController.overLyrics(x: 1320, center: 1000, player: 400, lyrics: 250))
        #expect(!NotchController.overLyrics(x: 1073, center: 1000, player: 400, lyrics: 250))
        #expect(!NotchController.overLyrics(x: 800, center: 1000, player: 400, lyrics: 250))
    }
}
