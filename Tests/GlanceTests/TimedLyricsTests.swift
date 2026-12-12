//
//  TimedLyricsTests.swift
//  GlanceTests
//
//  Created by Gaty on 10/10/2026.
//

import Foundation
import Testing

@testable import Glance

/// Reading LRC lyrics into timed lines, pauses and their timings.
@Suite("Timed lyrics")
struct TimedLyricsTests {
    /// The sung lines, in order, leaving out pauses and credits.
    private func lines(_ lyrics: TimedLyrics) -> [String] {
        lyrics.entries.compactMap { if case .line(let text) = $0.item { text } else { nil } }
    }

    // MARK: - What counts as lyrics

    @Test("Empty text has no lyrics")
    func emptyText() {
        #expect(TimedLyrics(lrc: "", duration: 180) == nil)
    }

    @Test("Lines without times have no lyrics")
    func untimedLines() {
        #expect(TimedLyrics(lrc: "Hello\nWorld", duration: 180) == nil)
    }

    @Test("Only tags like [ar:Artist] have no lyrics")
    func onlyTags() {
        let lrc = "[ar:Some Artist]\n[ti:Some Song]\n[al:Some Album]\n[by:Someone]"
        #expect(TimedLyrics(lrc: lrc, duration: 180) == nil)
    }

    @Test("Only empty timed lines have no lyrics")
    func onlyStops() {
        #expect(TimedLyrics(lrc: "[00:01.00]\n[00:05.00]   ", duration: 180) == nil)
    }

    @Test("Tags are left out of the lines around them")
    func tagsAmongLines() throws {
        let lrc = "[ar:Some Artist]\n[00:01.00]First\n[length:03:00]\n[00:02.00]Second"
        let lyrics = try #require(TimedLyrics(lrc: lrc, duration: 180))
        #expect(lines(lyrics) == ["First", "Second"])
    }

    // MARK: - Times

    @Test(
        "Minutes and seconds become seconds",
        arguments: [
            ("[00:00.50]Line", 0.5),
            ("[00:01.00]Line", 1.0),
            ("[00:03.25]Line", 3.25),
            ("[00:03]Line", 3.0),
            ("[01:05.50]Line", 65.5),
            ("[10:00.00]Line", 600.0),
        ])
    func times(lrc: String, seconds: Double) throws {
        let lyrics = try #require(TimedLyrics(lrc: lrc, duration: 900))
        let line = try #require(lyrics.entries.first { $0.item == .line("Line") })
        #expect(isClose(line.start, seconds))
    }

    @Test("Lines are put in time order")
    func sorted() throws {
        let lrc = "[00:03.00]Third\n[00:01.00]First\n[00:02.00]Second"
        let lyrics = try #require(TimedLyrics(lrc: lrc, duration: 180))
        #expect(lines(lyrics) == ["First", "Second", "Third"])
        let starts = lyrics.entries.map(\.start)
        #expect(starts == starts.sorted())
    }

    @Test("A line with several times is sung at each")
    func repeatedLine() throws {
        let lrc = "[00:01.00][00:02.00][00:03.00]Chorus"
        let lyrics = try #require(TimedLyrics(lrc: lrc, duration: 180))
        #expect(lines(lyrics) == ["Chorus", "Chorus", "Chorus"])
        #expect(lyrics.entries.map(\.start) == [1, 2, 3])
    }

    // MARK: - Text

    @Test("Word times like <mm:ss.xx> are left out")
    func wordTimes() throws {
        let lrc = "[00:01.00]<00:01.00>Hello <00:01.40>there <00:01.80>world"
        let lyrics = try #require(TimedLyrics(lrc: lrc, duration: 180))
        #expect(lines(lyrics) == ["Hello there world"])
    }

    @Test("Word times without hundredths are left out too")
    func wordTimesWholeSeconds() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]<00:01>Hi <00:02>you", duration: 180))
        #expect(lines(lyrics) == ["Hi you"])
    }

    @Test("Spaces around a line are trimmed")
    func trimmed() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]   Spaced out   ", duration: 180))
        #expect(lines(lyrics) == ["Spaced out"])
    }

    @Test("Windows line endings read the same")
    func carriageReturns() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]One\r\n[00:02.00]Two\r\n", duration: 180))
        #expect(lines(lyrics) == ["One", "Two"])
    }

    // MARK: - When lines end

    @Test("A line ends about when it has been sung")
    func naturalEnd() throws {
        // "A" is 0.065 s per character plus 0.5 s, given half as long again: 0.8475 s.
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]A\n[00:02.00]B", duration: 10))
        #expect(lyrics.entries.count == 2)
        #expect(isClose(lyrics.entries[0].end, 1.8475))
        #expect(isClose(lyrics.entries[1].end, 2.8475))
    }

    @Test("A line never runs into the next one")
    func endBeforeNextLine() throws {
        // Long enough to need about 3 s, but the next line is 1 s later: it ends at 90% of the gap.
        let long = String(repeating: "word ", count: 6).trimmingCharacters(in: .whitespaces)
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]\(long)\n[00:02.00]Next", duration: 10))
        #expect(isClose(lyrics.entries[0].end, 1.9))
        #expect(lyrics.entries[0].end < lyrics.entries[1].start)
    }

    @Test("An empty line marks where the singing stops")
    func emptyLineStops() throws {
        // "Hello world" would take 1.8225 s, but the stop half a second later cuts it to 0.45 s.
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]Hello world\n[00:01.50]\n", duration: 180))
        #expect(lyrics.entries.count == 1)
        #expect(lyrics.entries[0].item == .line("Hello world"))
        #expect(isClose(lyrics.entries[0].end, 1.45))
    }

    @Test("Every entry ends after it starts")
    func entriesHaveLength() throws {
        let lrc = """
            [00:05.00]Intro line
            [00:07.50]Second line here
            [00:20.00]After a pause
            [00:21.00]
            [00:30.00]Last
            """
        let lyrics = try #require(TimedLyrics(lrc: lrc, duration: 60))
        for entry in lyrics.entries {
            #expect(entry.end > entry.start)
        }
    }

    // MARK: - Pauses

    @Test("A wait of 4 s or more before the first line starts with a pause")
    func leadingInterlude() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:10.00]Hello", duration: 100))
        #expect(lyrics.entries.count == 2)
        #expect(lyrics.entries[0] == TimedLyrics.Entry(start: 0, end: 10, item: .interlude))
        #expect(lyrics.entries[1].item == .line("Hello"))
    }

    @Test("The pause before the first line holds from the first moment, however the clock moves as the song loads")
    func leadingInterludeHolds() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:10.00]Hello", duration: 100))
        for position in [0, 0.3, 0.6, 0, 0.5, 0.1, 0, 0.9] {
            #expect(lyrics.entries.lastIndex { $0.start <= position } == 0)
        }
    }

    @Test("A first line just at 4 s gets the pause")
    func leadingInterludeBoundary() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:04.00]Hello", duration: 100))
        #expect(lyrics.entries.first?.item == .interlude)
    }

    @Test("A first line sooner than 4 s has no pause before it")
    func noLeadingInterlude() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:03.99]Hello", duration: 100))
        #expect(lyrics.entries.first?.item == .line("Hello"))
    }

    @Test("A gap of 5 s or more between lines shows a pause")
    func middleInterlude() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]A\n[00:20.00]B", duration: 100))
        #expect(lyrics.entries.map(\.item) == [.line("A"), .interlude, .line("B")])
        let pause = lyrics.entries[1]
        // It starts a moment after the line before has been sung, and ends as the next begins.
        #expect(isClose(pause.start, lyrics.entries[0].end + 0.6))
        #expect(pause.end == 20)
    }

    @Test("A short gap between lines shows no pause")
    func noMiddleInterlude() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]A\n[00:04.00]B", duration: 100))
        #expect(lyrics.entries.map(\.item) == [.line("A"), .line("B")])
    }

    @Test("A pause after a stop runs until the next sung line")
    func interludeAfterStop() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]A\n[00:02.00]\n[00:30.00]B", duration: 100))
        #expect(lyrics.entries.map(\.item) == [.line("A"), .interlude, .line("B")])
        #expect(lyrics.entries[1].end == 30)
    }

    @Test("There's no pause after the last line")
    func noTrailingInterlude() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]Only line", duration: 300))
        #expect(lyrics.entries.last?.item == .line("Only line"))
    }

    // MARK: - Song length

    @Test("Without a length, the last line is still timed")
    func unknownDuration() throws {
        // The song is taken to end 6 s after the last line, so it has its natural length.
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]A", duration: 0))
        #expect(lyrics.entries.count == 1)
        #expect(isClose(lyrics.entries[0].end, 1.8475))
    }

    @Test("A last line at the very end of the song still gets time to show")
    func lineAtSongEnd() throws {
        // The song says it ends at 10 s, but the line starts there: it gets at least 4 s.
        let lyrics = try #require(TimedLyrics(lrc: "[00:10.00]A", duration: 10))
        let line = try #require(lyrics.entries.last)
        #expect(isClose(line.end, 10.8475))
    }

    // MARK: - A whole song

    @Test("A realistic file reads into lines and pauses")
    func wholeSong() throws {
        let lrc = """
            [ti:Example]
            [ar:Example Artist]
            [00:12.30]First verse, first line
            [00:15.80]First verse, second line
            [00:19.10]
            [00:31.40]Chorus line
            [00:34.00]Chorus line
            [01:02.00]Last line
            """
        let lyrics = try #require(TimedLyrics(lrc: lrc, duration: 90))
        #expect(
            lyrics.entries.map(\.item) == [
                .interlude,
                .line("First verse, first line"),
                .line("First verse, second line"),
                .interlude,
                .line("Chorus line"),
                .line("Chorus line"),
                .interlude,
                .line("Last line"),
            ])
    }

    // MARK: - Which line is sung

    @Test("A line is sung a tenth of a second before its time")
    func lineLead() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00]First\n[00:04.00]Second", duration: 60))
        let second = try #require(lyrics.entries.firstIndex { $0.item == .line("Second") })
        #expect(TimedLyrics.current(in: lyrics.entries, at: 3.85) == second - 1)
        #expect(TimedLyrics.current(in: lyrics.entries, at: 3.9) == second)
        #expect(TimedLyrics.current(in: lyrics.entries, at: 4.0) == second)
    }

    @Test("An entry taken up at a time of its own is sung from then, whatever its start")
    func takenFrom() {
        var later = TimedLyrics.Entry(start: 5, end: 6, item: .line("Second"))
        later.from = 4.2
        let entries = [TimedLyrics.Entry(start: 1, end: 4, item: .line("First")), later]
        #expect(TimedLyrics.current(in: entries, at: 4.19) == 0)
        #expect(TimedLyrics.current(in: entries, at: 4.2) == 1)
        #expect(TimedLyrics.taken(entries[0]) == 1 - TimedLyrics.lead)
    }

    // MARK: - Syllables

    private let syllable = TimedLyrics.Syllable(range: 0..<4, start: 10, end: 12)

    @Test("The soft edge reaches past a syllable as Music's does: all of it at a row's end, more for short ones")
    func edgeReach() {
        func syllable(_ characters: Int, word: Int) -> TimedLyrics.Syllable {
            var syllable = TimedLyrics.Syllable(range: 0..<characters, start: 0, end: 1)
            (syllable.characters, syllable.wordCharacters) = (characters, word)
            return syllable
        }
        #expect(TimedLyrics.reach(syllable(5, word: 9), isLast: true, hasNext: false) == 1)
        #expect(TimedLyrics.reach(syllable(1, word: 1), isLast: false, hasNext: true) == 0.5)
        #expect(TimedLyrics.reach(syllable(2, word: 2), isLast: false, hasNext: true) == 0.5)
        #expect(TimedLyrics.reach(syllable(2, word: 6), isLast: false, hasNext: true) == 0.25)
        #expect(TimedLyrics.reach(syllable(3, word: 6), isLast: false, hasNext: true) == 0.12)
        #expect(TimedLyrics.reach(syllable(2, word: 6), isLast: false, hasNext: false) == 0.12)
    }

    @Test("The edge moves on as each syllable starts, at an even pace over its time, from wherever it is")
    func edgeSweep() {
        let steps = [
            TimedLyrics.Step(start: 10, end: 11, to: 40), TimedLyrics.Step(start: 11.5, end: 12.5, to: 60),
            TimedLyrics.Step(start: 12.5, end: 13, to: 100),
        ]
        // Nowhere before the row, all the way after it.
        #expect(TimedLyrics.sweep(steps, full: 120, at: 9.9) == 0)
        #expect(TimedLyrics.sweep(steps, full: 120, at: 13) == 120)
        // Halfway through the first syllable, halfway to its step; resting there between syllables.
        #expect(TimedLyrics.sweep(steps, full: 120, at: 10.5) == 20)
        #expect(TimedLyrics.sweep(steps, full: 120, at: 11.2) == 40)
        #expect(TimedLyrics.sweep(steps, full: 120, at: 12) == 50)
        #expect(TimedLyrics.sweep(steps, full: 120, at: 12.75) == 80)
        // A syllable starting before the last step is reached sets off from where the edge is.
        let early = [TimedLyrics.Step(start: 0, end: 2, to: 40), TimedLyrics.Step(start: 1, end: 2, to: 60)]
        #expect(TimedLyrics.sweep(early, full: 90, at: 1.5) == 40)
        // A syllable with no time is passed over.
        let instant = [TimedLyrics.Step(start: 0, end: 1, to: 40), TimedLyrics.Step(start: 1, end: 1, to: 50), TimedLyrics.Step(start: 1, end: 3, to: 80)]
        #expect(TimedLyrics.sweep(instant, full: 90, at: 2) == 60)
    }

    @Test("Moving on, Music lights the rest of the line at an even pace over a quarter of a second, however far the singing has got")
    func edgeFinish() {
        let steps = [TimedLyrics.Step(start: 10, end: 11, to: 40), TimedLyrics.Step(start: 11.5, end: 13, to: 100)]
        // Before it moves on, the edge follows the singing.
        #expect(TimedLyrics.sweep(steps, full: 120, at: 11.9, finish: 12) == TimedLyrics.sweep(steps, full: 120, at: 11.9))
        // From where it was, 60 points, halfway to the end an eighth of a second on, and at the end
        // a quarter on, though the last syllable is still being sung.
        #expect(abs(TimedLyrics.sweep(steps, full: 120, at: 12, finish: 12) - 60) < 1e-9)
        #expect(abs(TimedLyrics.sweep(steps, full: 120, at: 12.125, finish: 12) - 90) < 1e-9)
        #expect(TimedLyrics.sweep(steps, full: 120, at: 12.25, finish: 12) == 120)
        #expect(TimedLyrics.sweep(steps, full: 120, at: 20, finish: 12) == 120)
        // A row not reached yet lights from its start.
        #expect(abs(TimedLyrics.sweep(steps, full: 120, at: 9.125, finish: 9) - 60) < 1e-9)
        #expect(TimedLyrics.finishing == 0.25)
    }

    @Test("A rising syllable is drawn between the whole pixels either side, and rests on a whole pixel")
    func liftPixels() {
        // Two pixels a point: three-quarters of a point is halfway from the first pixel to the second.
        let between = SungLine.pixels(0.75, scale: 2)
        #expect(between.low == 0.5 && between.high == 1 && between.part == 0.5)
        #expect(SungLine.pixels(1, scale: 2).part == 0)
        #expect(SungLine.pixels(0.25, scale: 1).low == 0)
        // Music's 2 points at 26 points, at the notch's 19, is 1.46: it rests at 3 pixels, or 1.
        #expect(SungLine.rest(scale: 2) == 1)
        #expect(SungLine.rest(scale: 1) == 1)
    }

    @Test("A syllable rises on Music's spring of mass 1, stiffness 14, damping 7, and settles up")
    func syllableLift() {
        #expect(TimedLyrics.lift(since: -1) == 0)
        #expect(TimedLyrics.lift(since: 0) == 0)
        let steps = stride(from: 0.05, through: 3, by: 0.05).map(TimedLyrics.lift)
        // Rising all the way: damped this much, it barely passes the top.
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 + 0.002 })
        #expect(abs(TimedLyrics.lift(since: 1) - 0.915) < 0.01)
        #expect(abs(TimedLyrics.lift(since: 4) - 1) < 0.01)
    }

    // MARK: - Words held long

    /// Music swells a word held more than a second, of fewer than 8 characters, by how far past a
    /// second it's held, up to two.
    @Test(arguments: [
        (0.0, 1.0, 4, 0.0), (0.0, 1.5, 4, 0.5), (0.0, 2.0, 7, 1.0), (0.0, 5.0, 3, 1.0), (3.0, 4.25, 6, 0.25),
        (0.0, 3.0, 8, 0.0), (0.0, 0.8, 2, 0.0),
    ])
    func emphasis(start: Double, end: Double, characters: Int, factor: Double) {
        #expect(abs(TimedLyrics.emphasis(start: start, end: end, characters: characters) - factor) < 1e-9)
    }

    /// A word is the syllables with nothing between them; background vocals are words of their own.
    @Test func words() {
        func syllable(_ range: Range<Int>, background: Bool = false) -> TimedLyrics.Syllable {
            var syllable = TimedLyrics.Syllable(range: range, start: 0, end: 1)
            syllable.background = background
            return syllable
        }
        // "put me out of my mis|e|ry" with "(oh)" behind.
        let syllables = [
            syllable(0..<3), syllable(4..<6), syllable(7..<10), syllable(14..<16), syllable(11..<13), syllable(17..<20),
            syllable(20..<21), syllable(21..<23), syllable(23..<25, background: true),
        ]
        #expect(TimedLyrics.words(syllables) == [[0], [1], [2], [4], [3], [5, 6, 7], [8]])
    }

    /// Glyph by glyph, each a little after the one before, on a spring as long as the word, and back
    /// on the same spring, two glyphs' share of the word later, however long the word still is.
    @Test func swell() {
        func swell(_ glyph: Int, at time: Double) -> (up: Double, back: Double) {
            TimedLyrics.swell(start: 10, end: 12, glyph: glyph, of: 4, at: time)
        }
        // A two-second word of four glyphs: each starts 0.2 s after the one before, and back 1 s on.
        #expect(swell(0, at: 10.2).up == 0)
        #expect(swell(0, at: 10.3).up > 0)
        #expect(swell(1, at: 10.4).up == 0)
        #expect(swell(0, at: 11.2).back == 0)
        #expect(swell(0, at: 11.3).back > 0)
        #expect(swell(1, at: 11.4).back == 0)
        for glyph in 0..<4 {
            // Critically damped: never past the end, each way, and back behind up all along.
            let steps = (0...100).map { swell(glyph, at: 10 + Double($0) * 0.05) }
            #expect(steps.allSatisfy { $0.up <= 1 && $0.back <= $0.up })
            // The same spring, a second apart.
            #expect(abs(swell(glyph, at: 13).back - swell(glyph, at: 12).up) < 1e-9)
        }
        // The glyphs never wait more than 0.4 s each, and the spring is never longer than 3 s.
        #expect(TimedLyrics.swell(start: 0, end: 10, glyph: 0, of: 2, at: 0.4).up == 0)
        #expect(TimedLyrics.swell(start: 0, end: 10, glyph: 0, of: 2, at: 3.4).up > 0.95)
    }

    /// Given Up's "misery", sung from 2:25.2 to 2:43.5: in Music its letters are back at their size
    /// by about 2:37, and it glows on until it's sung (the user, 2026-12-12).
    @Test("A word held for long is back at its size well before it's sung, and still glows")
    func heldForLong() {
        let (start, end) = (145.161, 163.548)
        func left(_ glyph: Int, at time: Double) -> Double {
            let (up, back) = TimedLyrics.swell(start: start, end: end, glyph: glyph, of: 6, at: time)
            return up - back
        }
        #expect((0..<6).allSatisfy { left($0, at: 149) > 0.75 })
        // The first goes back first.
        #expect(left(0, at: 154) < left(5, at: 154))
        #expect((0..<6).allSatisfy { left($0, at: 157.5) < 0.1 })
        #expect((0..<6).allSatisfy { left($0, at: 159.5) < 0.005 })
        for time in stride(from: 150, through: 163.5, by: 0.5) { #expect(TimedLyrics.glow(start: start, end: end, at: time) > 0.99) }
        #expect(TimedLyrics.glow(start: start, end: end, at: 165.5) < 0.05)
    }

    @Test("A held word's rise and glow go over a second and a half as its line is let go of")
    func letGo() {
        #expect(TimedLyrics.left(since: 0) == 1)
        #expect(TimedLyrics.left(since: 0.25) > 0.6 && TimedLyrics.left(since: 0.25) < 0.8)
        #expect(TimedLyrics.left(since: 1.5) < 0.02)
    }

    /// Music adds its lyrics to the cover's colors, so over a light cover the soft edge is white all
    /// but at its far end; over a black one most of it shows.
    @Test func edgeShown() {
        #expect(abs(SungLine.edgeShown(over: 0) - 0.846) < 0.001)
        #expect(abs(SungLine.edgeShown(over: 0.5) - 0.5) < 0.001)
        #expect(abs(SungLine.edgeShown(over: 1) - 0.154) < 0.001)
    }

    @Test func glow() {
        // The whole word glows from its start, without waiting glyph by glyph.
        #expect(TimedLyrics.glow(start: 10, end: 12, at: 10) == 0)
        #expect(TimedLyrics.glow(start: 10, end: 12, at: 10.1) > 0)
        let sung = TimedLyrics.glow(start: 10, end: 12, at: 12)
        #expect(sung > 0.9 && sung < 1)
        // Then fades on Music's 14/7 spring.
        #expect(TimedLyrics.glow(start: 10, end: 12, at: 12.5) < sung)
        #expect(TimedLyrics.glow(start: 10, end: 12, at: 12.5) > 0.3)
        #expect(TimedLyrics.glow(start: 10, end: 12, at: 14) < 0.05)
        // It never goes below nothing, though the spring swings past.
        for step in 0...60 { #expect(TimedLyrics.glow(start: 10, end: 12, at: 12 + Double(step) * 0.05) >= 0) }
    }

    /// The edge over two syllables of a second each, the second sung right after the first.
    private func edge(at time: Double, _ ranOn: TimedLyrics.RanOn) -> Double {
        let steps = [TimedLyrics.Step(start: 0, end: 1, to: 10), TimedLyrics.Step(start: 1, end: 2, to: 20)]
        let edge = TimedLyrics.sweep(steps, full: 30, at: time, ranOn: ranOn)
        return (edge * 1000).rounded() / 1000
    }

    @Test("Paused, the syllable being sung finishes lighting and the next waits, as in Music")
    func ranOnThroughPause() {
        var pauses = TimedLyrics.Pauses()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func frame(_ time: Double, playing: Bool, at seconds: Double) -> Double {
            pauses.follow(time: time, playing: playing, at: start + seconds)
            return edge(at: time, pauses.ranOn)
        }
        #expect(frame(0.4, playing: true, at: 0.4) == 4)
        #expect(frame(0.5, playing: true, at: 0.5) == 5)
        // The player gives the place it paused at a moment late: the edge keeps its pace.
        #expect(frame(0.5, playing: false, at: 0.6) == 6)
        #expect(frame(0.5, playing: false, at: 0.9) == 9)
        #expect(frame(0.5, playing: false, at: 1.2) == 10)
        #expect(frame(0.5, playing: false, at: 2.1) == 10)
        // Played again, it stays there until the song reaches the next syllable, which keeps time.
        #expect(frame(0.6, playing: true, at: 2.2) == 10)
        #expect(frame(1, playing: true, at: 2.6) == 10)
        #expect(frame(1.5, playing: true, at: 3.1) == 15)
    }

    /// Music sets off what it finds under way, moved into the middle of it, from its beginning and
    /// for all of its length; a line it was singing already goes on as it was.
    @Test("Moved into the middle of a syllable, it lights from its beginning; in the same line, it goes on")
    func movedInto() {
        var pauses = TimedLyrics.Pauses()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func frame(_ time: Double, playing: Bool = true, at seconds: Double, taken: Double) -> Double {
            pauses.follow(time: time, playing: playing, at: start + seconds)
            return edge(at: time, pauses.ranOn.takenUp(at: start + taken))
        }
        // From another line into the second syllable, half sung.
        _ = frame(30, at: 0, taken: 0)
        #expect(frame(1.5, at: 0.1, taken: 0.1) == 10)
        #expect(frame(1.8, at: 0.4, taken: 0.1) == 13)
        // On in the line, the syllable keeps its pace.
        #expect(frame(1.2, at: 0.5, taken: 0.1) == 14)
        // Paused and moved there, it's set off all the same, and runs on.
        _ = frame(30, playing: false, at: 0.6, taken: 0.6)
        #expect(frame(1.5, playing: false, at: 0.7, taken: 0.7) == 10)
        #expect(frame(1.5, playing: false, at: 1.1, taken: 0.7) == 14)
        // A pause before the line was taken up is none of its own.
        _ = frame(1.5, playing: false, at: 1.2, taken: 0.7)
        _ = frame(30, at: 1.3, taken: 1.3)
        #expect(frame(0.2, at: 1.4, taken: 1.4) == 0)
        #expect(frame(0.7, at: 1.9, taken: 1.4) == 5)
        // Set off late, it isn't done as the next syllable starts, which lights on from there.
        #expect(frame(1.5, at: 2.7, taken: 1.4) == 14)
    }

    @Test("Paused twice, moved while paused, or paused out of sight, lyrics run on from where they were")
    func pausesFollowed() {
        var pauses = TimedLyrics.Pauses()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func follow(_ time: Double, playing: Bool, at seconds: Double) {
            pauses.follow(time: time, playing: playing, at: start + seconds)
        }
        follow(10, playing: true, at: 0)
        follow(10, playing: false, at: 0)
        follow(10, playing: false, at: 0.8)
        follow(10.5, playing: true, at: 1.3)
        follow(10.5, playing: false, at: 1.3)
        follow(10.5, playing: false, at: 1.5)
        // A word held since before both pauses is on by both; one begun between them, by the second.
        #expect(abs(pauses.ranOn.time(10.5, since: 9) - 11.5) < 0.001)
        #expect(abs(pauses.ranOn.time(10.5, since: 10.2) - 10.7) < 0.001)
        #expect(pauses.ranOn.time(10.8, since: 10.6) == 10.8)
        // Moved while paused: what's there is set off from its beginning, and from then; what was
        // under way goes on.
        follow(40, playing: false, at: 1.6)
        #expect(pauses.ranOn.time(40, since: 39) == 39)
        #expect(abs(pauses.ranOn.time(40, since: 9) - 11.5) < 0.001)
        follow(40, playing: false, at: 1.9)
        #expect(abs(pauses.ranOn.time(40, since: 39) - 39.3) < 0.001)
        #expect(abs(pauses.ranOn.time(40, since: 9) - 11.8) < 0.001)
        // Seen again long after it was paused, all of it has finished.
        follow(40, playing: false, at: 60)
        #expect(pauses.ranOn.time(40, since: 39) > 600)
        #expect(pauses.ranOn.time(40, since: 41) == 40)
    }

    @Test("Paused in a break, the breath and the dot under way finish, and the next wait")
    func dotsRanOn() {
        // A break of 13.8 seconds: three breaths of 4 seconds, and the dots 11/3 seconds apart.
        let finished = TimedLyrics.RanOn(pauses: [.init(from: 1, by: 600)])
        #expect(InterludeDots.look(elapsed: 1, length: 13.8).scale < 0.93)
        #expect(abs(InterludeDots.look(elapsed: 1, length: 13.8, ranOn: finished).scale - 1) < 0.001)
        let lighting = TimedLyrics.RanOn(pauses: [.init(from: 1.2, by: 600)])
        #expect(InterludeDots.lit(0, elapsed: 1.2, length: 13.8) < 0.2)
        #expect(InterludeDots.lit(0, elapsed: 1.2, length: 13.8, ranOn: lighting) == 1)
        #expect(InterludeDots.lit(1, elapsed: 1.2, length: 13.8, ranOn: lighting) == 0)
        // The same pause, counted from where the break starts.
        #expect(TimedLyrics.RanOn(pauses: [.init(from: 21.2, by: 600)]).counted(from: 20).pauses.first.map { abs($0.from - 1.2) < 0.001 } == true)
    }
}
