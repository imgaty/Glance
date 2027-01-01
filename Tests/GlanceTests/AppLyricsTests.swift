//
//  AppLyricsTests.swift
//  GlanceTests
//
//  Created by Gaty on 08/12/2026.
//

import Foundation
import QuartzCore
import SQLite3
import Synchronization
import Testing
import os

@testable import Glance

/// Reading the lyrics Music and Spotify keep for the songs they play: Apple's TTML in Music's URL
/// cache, and Spotify's replies in its browser's disk cache.
@Suite("App lyrics")
struct AppLyricsTests {
    private func timed(_ content: LyricsStore.Content?) throws -> TimedLyrics {
        guard case .timed(let lyrics) = content else { throw Failure.notTimed(String(describing: content)) }
        return lyrics
    }

    enum Failure: Error { case notTimed(String) }

    /// Each entry as "start-end text", a pause as "start-end ...".
    private func summary(_ lyrics: TimedLyrics) -> [String] {
        // Whatever the Mac's language: "9.64", never "9,64".
        func time(_ seconds: Double) -> String { String(format: "%g", (seconds * 1000).rounded() / 1000) }
        return lyrics.entries.map { entry in
            let times = "\(time(entry.start))-\(time(entry.end))"
            switch entry.item {
            case .line(let text): return "\(times) \(text)"
            case .interlude: return "\(times) ..."
            case .credits: return "\(times) credits"
            }
        }
    }

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "AppLyricsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: - Music's TTML

    /// As Apple's catalog sends it, timed by the word: a verse, a chorus a moment later, then a
    /// bridge after a long pause.
    static let wordTTML = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
        xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word" xml:lang="en"><head><metadata>\
        <ttm:agent type="person" xml:id="v1"/><iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal">\
        <translations/><songwriters><songwriter>Someone</songwriter></songwriters></iTunesMetadata></metadata></head>\
        <body dur="3:20.000"><div begin="30.569" end="35.715" itunes:songPart="Verse">\
        <p begin="30.569" end="32.924" itunes:key="L1" ttm:agent="v1"><span begin="30.569" end="31.146">Got</span> \
        <span begin="31.146" end="31.460">back</span> <span begin="31.460" end="31.721">out</span></p>\
        <p begin="33.068" end="35.715" itunes:key="L2" ttm:agent="v1"><span begin="33.068" end="33.660">un-</span>\
        <span begin="33.660" end="33.914">rise</span> <span ttm:role="x-bg"><span begin="33.405" end="35.715">(Wipe)</span></span></p></div>\
        <div begin="1:02.552" end="1:08.117" itunes:songPart="Chorus"><p begin="1:02.552" end="1:08.117" itunes:key="L3">\
        <span begin="1:02.552" end="1:08.117">Chorus</span></p></div>\
        <div begin="1:12.000" end="1:20.000" itunes:songPart="Bridge"><p begin="1:12.000" end="1:20.000" itunes:key="L4">\
        <span begin="1:12.000" end="1:20.000">Close</span></p></div></body></tt>
        """

    @Test("Word-timed TTML is read by the line, from each line's start to its end")
    func wordTimed() throws {
        let lyrics = try timed(MusicTTML.content(Self.wordTTML, duration: 200))
        #expect(
            summary(lyrics) == [
                "0-30.569 ...", "30.569-32.924 Got back out", "33.068-35.715 un-rise",
                "35.715-62.552 ...", "62.552-68.117 Chorus", "72-80 Close",
            ])
    }

    /// Each syllable of an entry as "text start-end".
    private func syllables(_ entry: TimedLyrics.Entry) -> [String] {
        guard case .line(let text) = entry.item else { return [] }
        let units = Array(text.utf16)
        func time(_ seconds: Double) -> String { String(format: "%g", (seconds * 1000).rounded() / 1000) }
        return entry.syllables.map { syllable in
            "\(String(utf16CodeUnits: Array(units[syllable.range]), count: syllable.range.count)) \(time(syllable.start))-\(time(syllable.end))"
        }
    }

    /// Each syllable of a line's background vocals as "text start-end".
    private func backing(_ entry: TimedLyrics.Entry) -> [String] {
        guard let backing = entry.backing else { return [] }
        let units = Array(backing.text.utf16)
        func time(_ seconds: Double) -> String { String(format: "%g", (seconds * 1000).rounded() / 1000) }
        return backing.syllables.map { syllable in
            "\(String(utf16CodeUnits: Array(units[syllable.range]), count: syllable.range.count)) \(time(syllable.start))-\(time(syllable.end))"
        }
    }

    @Test("Each syllable is read with its time and its place in the line, background vocals on a row of their own")
    func syllableTimes() throws {
        let lyrics = try timed(MusicTTML.content(Self.wordTTML, duration: 200))
        #expect(syllables(lyrics.entries[1]) == ["Got 30.569-31.146", "back 31.146-31.46", "out 31.46-31.721"])
        #expect(syllables(lyrics.entries[2]) == ["un- 33.068-33.66", "rise 33.66-33.914"])
        #expect(lyrics.entries[0].syllables.isEmpty)
        // Each syllable's letters, and its word's, as Music counts them to light short ones further.
        #expect(lyrics.entries[2].syllables.map(\.characters) == [3, 4])
        #expect(lyrics.entries[2].syllables.map(\.wordCharacters) == [7, 7])
        #expect(lyrics.entries[2].backing?.text == "Wipe")
        #expect(backing(lyrics.entries[2]) == ["Wipe 33.405-35.715"])
        #expect(lyrics.entries[2].backing?.syllables.map(\.characters) == [4])
        #expect(lyrics.entries[2].backing?.syllables.allSatisfy(\.background) == true)
        #expect(lyrics.entries[1].backing == nil)
    }

    /// One line of word-timed TTML with `spans` in it, after "Main".
    private func line(with spans: String) -> String {
        """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
        xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word"><body dur="40"><div begin="1" end="30">\
        <p begin="1" end="6"><span begin="1" end="2">Main</span> \(spans)</p></div></body></tt>
        """
    }

    /// As Apple's own TTML reader (MediaServices' `MSVLyricsTTMLParser`) gave them, run on macOS 27.3.
    @Test(
        "Background vocals lose the brackets they open and close with, as Apple's reader takes them off",
        arguments: [
            (#"<span ttm:role="x-bg"><span begin="2.5" end="3">(ooh,</span> <span begin="3" end="4">yeah)</span></span>"#, "ooh, yeah"),
            (#"<span ttm:role="x-bg"><span begin="2.5" end="3">ooh</span> <span begin="3" end="4">yeah</span></span>"#, "ooh yeah"),
            (#"<span ttm:role="x-bg"><span begin="2.5" end="3">(ooh</span> <span begin="3" end="4">yeah</span></span>"#, "(ooh yeah"),
            (#"<span ttm:role="x-bg"><span begin="2.5" end="3">ooh</span> <span begin="3" end="4">yeah)</span></span>"#, "ooh yeah)"),
            (#"<span ttm:role="x-bg"><span begin="2.5" end="3">(oh</span> <span begin="3" end="4">(yeah))</span></span>"#, "oh (yeah)"),
            (#"<span ttm:role="x-bg"><span begin="2.5" end="3">(Wo</span><span begin="3" end="4">ah)</span></span>"#, "Woah"),
        ])
    func backingBrackets(spans: String, shown: String) throws {
        let entry = try timed(MusicTTML.content(line(with: spans), duration: 40)).entries[0]
        #expect(entry.item == .line("Main"))
        #expect(entry.backing?.text == shown)
    }

    @Test("Only a line's first background vocals take a row of their own; any after them are sung in the line")
    func laterBackingStays() throws {
        let entry = try timed(
            MusicTTML.content(
                line(
                    with: #"<span ttm:role="x-bg"><span begin="2" end="2.4">(Hey)</span></span> <span begin="2.5" end="3">there</span> "#
                        + #"<span ttm:role="x-bg"><span begin="3" end="4">(ooh)</span></span>"#), duration: 40)
        ).entries[0]
        #expect(entry.item == .line("Main there (ooh)"))
        #expect(syllables(entry) == ["Main 1-2", "there 2.5-3", "(ooh) 3-4"])
        #expect(entry.syllables.allSatisfy { !$0.background })
        #expect(backing(entry) == ["Hey 2-2.4"])
    }

    @Test(
        "Background vocals go over the line only when they start before its first syllable, as Music places them",
        arguments: [(1.0, true), (1.6, false), (2.5, false)])
    func backingAbove(starts: Double, above: Bool) throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word"><body dur="40"><div begin="1" end="30">\
            <p begin="1" end="6"><span begin="1.6" end="2.2">Without</span> <span begin="2.2" end="3">love</span> \
            <span ttm:role="x-bg" begin="\(starts)" end="4"><span begin="\(starts)" end="3.5">(Out</span> \
            <span begin="3.5" end="4">love)</span></span></p></div></body></tt>
            """
        let entry = try timed(MusicTTML.content(ttml, duration: 40)).entries[0]
        #expect(entry.item == .line("Without love"))
        #expect(entry.backing?.text == "Out love")
        #expect(entry.backing?.above == above)
    }

    @Test("Background vocals in the middle of a line leave one space where they were")
    func backingInTheMiddle() throws {
        let entry = try timed(
            MusicTTML.content(
                line(with: #"<span ttm:role="x-bg"><span begin="2" end="2.5">(Me)</span></span> <span begin="2.5" end="3">here</span>"#),
                duration: 40)
        ).entries[0]
        #expect(entry.item == .line("Main here"))
        #expect(syllables(entry) == ["Main 1-2", "here 2.5-3"])
        #expect(entry.backing?.text == "Me")
    }

    @Test("A line of nothing but background vocals, and lyrics timed by the line, keep them in the line")
    func backingKept() throws {
        let only = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word"><body dur="40"><div begin="1" end="30">\
            <p begin="1" end="6"><span ttm:role="x-bg"><span begin="1" end="2">(Ooh)</span></span></p></div></body></tt>
            """
        let alone = try timed(MusicTTML.content(only, duration: 40)).entries[0]
        #expect(alone.item == .line("(Ooh)"))
        #expect(alone.backing == nil)
        let byLine = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Line"><body dur="40"><div begin="1" end="30">\
            <p begin="1" end="6">Main <span ttm:role="x-bg">(ooh)</span></p></div></body></tt>
            """
        let line = try timed(MusicTTML.content(byLine, duration: 40)).entries[0]
        #expect(line.item == .line("Main (ooh)"))
        #expect(line.backing == nil)
    }

    @Test("Lines go on their singer's side as Music sets them: each change of person moves over, a group stays near, anyone else far")
    func sides() throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Line"><head><metadata>\
            <ttm:agent type="person" xml:id="v1"><ttm:name type="full">One</ttm:name></ttm:agent><ttm:agent type="person" xml:id="v2"/>\
            <ttm:agent type="group" xml:id="v1000"/><ttm:agent type="other" xml:id="v2000"/></metadata></head>\
            <body dur="1:00"><div begin="1" end="20"><p begin="1" end="2" ttm:agent="v1">One</p><p begin="3" end="4" ttm:agent="v2">Two</p>\
            <p begin="5" end="6" ttm:agent="v2">Two again</p></div><div begin="7" end="20"><p begin="7" end="8" ttm:agent="v1000">All</p>\
            <p begin="9" end="10">Nobody</p><p begin="11" end="12" ttm:agent="v2000">Else</p><p begin="13" end="14" ttm:agent="v1">One back</p>\
            <p begin="15" end="16" ttm:agent="v9">Unknown</p></div></body></tt>
            """
        let lyrics = try timed(MusicTTML.content(ttml, duration: 60))
        #expect(lyrics.entries.map(\.trailing) == [false, true, true, false, true, true, false, false])
    }

    @Test("Lyrics with one singer, or none named, stay on the near side")
    func oneSide() throws {
        #expect(try timed(MusicTTML.content(Self.wordTTML, duration: 200)).entries.allSatisfy { !$0.trailing })
    }

    @Test("A syllable's place counts UTF-16 units, and white space between the words is one space")
    func syllablePlaces() throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word"><body dur="1:00.000"><div begin="1.000" end="5.000">\
            <p begin="1.000" end="5.000">  <span begin="1.000" end="2.000">Olé</span>\n   <span begin="2.000" end="3.000">🎵ah</span> \
            <span ttm:role="x-translation"><span>Hey</span></span><span begin="3.000" end="5.000">fim</span>  </p></div></body></tt>
            """
        let lyrics = try timed(MusicTTML.content(ttml, duration: 60))
        #expect(lyrics.entries[0].item == .line("Olé 🎵ah fim"))
        #expect(lyrics.entries[0].syllables.map(\.range) == [0..<3, 4..<8, 9..<12])
        #expect(syllables(lyrics.entries[0]) == ["Olé 1-2", "🎵ah 2-3", "fim 3-5"])
        #expect(lyrics.entries[0].syllables.map(\.characters) == [3, 3, 3])
        #expect(lyrics.entries[0].syllables.map(\.wordCharacters) == [3, 3, 3])
    }

    @Test("Lines timed as a whole have no syllables")
    func lineTimedHasNoSyllables() throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">\
            <body dur="1:00.000"><div begin="1.000" end="5.000"><p begin="1.000" end="5.000">Whole line</p></div></body></tt>
            """
        #expect(try timed(MusicTTML.content(ttml, duration: 60)).entries[0].syllables.isEmpty)
    }

    @Test("How far ahead Music moves on is its line spring's settling time, as Core Animation works it out")
    func changeAheadIsTheSpring() {
        let spring = CASpringAnimation()
        spring.mass = 1
        spring.stiffness = 100
        spring.damping = 18
        #expect(abs(MusicTTML.changeAhead - spring.settlingDuration) < 1e-9)
    }

    /// Music's spring for each gap, as Core Animation settles it: worked out by a probe that built
    /// the spring LyricsX builds from each gap (macOS 27.3) and read its `settlingDuration`.
    @Test(
        "Timed by the word, Music's line spring is picked by the gap before the line, and settles as Core Animation works it out",
        arguments: [(-1, 0.681414), (0, 0.681414), (0.2, 0.681414), (0.3, 0.762325), (0.4, 0.847334), (0.5, 0.936666), (0.6, 1.030614), (0.7, 1.129531), (0.75, 1.180976), (4, 1.180976)])
    func lineSpring(gap: Double, settling: Double) {
        #expect(abs(TimedLyrics.Spring.lineChange(gap: gap).settling - settling) < 1e-5)
    }

    @Test("Music's usual line spring is damped 0.9 and swings in 0.63 s")
    func usualSpring() {
        let spring = TimedLyrics.Spring.lineChange
        #expect(abs(spring.stiffness - 100) < 1e-9)
        #expect(abs(spring.damping - 18) < 1e-9)
        #expect(abs(spring.settling - MusicTTML.changeAhead) < 1e-9)
    }

    @Test("Music moves on to a line ahead of it, once the line before has half a second of its main vocals left")
    func lineChanges() throws {
        let lyrics = try timed(MusicTTML.content(Self.wordTTML, duration: 200))
        let from = lyrics.entries.map { try? #require($0.from) }
        // Timed by the word: as far ahead as the spring for the gap before each line takes.
        func ahead(_ gap: Double) -> Double { TimedLyrics.Spring.lineChange(gap: gap).settling }
        // The break at the start, from the start; the first line half a second before it's sung, as
        // the break before it ends then.
        #expect(from[0] == 0)
        #expect(from[1] == 30.569 - 0.5)
        // The next line comes as the first has half a second left: 32.424, and no earlier than
        // its spring takes before it starts.
        #expect(from[2] == max(33.068 - ahead(33.068 - 32.924), 32.924 - 0.5))
        // The break after waits on the main vocals only: "rise" ends at 33.914, though the
        // background vocals sing on to 35.715.
        #expect(from[3] == max(35.715 - ahead(0), 33.914 - 0.5))
        // After a break, half a second before the line; a line long after the one before, as far
        // ahead as the slowest spring takes.
        #expect(from[4] == 62.552 - 0.5)
        #expect(from[5] == 72 - ahead(72 - 68.117))
        #expect(abs(72 - from[5]! - 1.180976) < 1e-5)
        // Each moves the lines on its own spring.
        #expect(lyrics.entries[5].spring == .lineChange(gap: 72 - 68.117))
    }

    @Test("Timed by the line, Music moves on as far ahead as its usual spring takes, on that spring")
    func lineTimedChanges() throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">\
            <body dur="1:00.000"><div begin="1.000" end="9.000"><p begin="1.000" end="2.000">One</p>\
            <p begin="6.000" end="8.000">Two</p></div></body></tt>
            """
        let lyrics = try timed(MusicTTML.content(ttml, duration: 60))
        #expect(lyrics.entries.map(\.from) == [1 - MusicTTML.changeAhead, 6 - MusicTTML.changeAhead])
        #expect(lyrics.entries.allSatisfy { $0.spring == nil })
    }

    @Test("A line that starts while the one before is still being sung is taken up as it starts")
    func overlappingLines() throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">\
            <body dur="1:00.000"><div begin="1.000" end="9.000"><p begin="1.000" end="9.000">Long</p>\
            <p begin="4.000" end="6.000">Over it</p></div></body></tt>
            """
        let lyrics = try timed(MusicTTML.content(ttml, duration: 60))
        #expect(lyrics.entries.map(\.from) == [1 - MusicTTML.changeAhead, 4])
        #expect(TimedLyrics.current(in: lyrics.entries, at: 3.99) == 0)
        #expect(TimedLyrics.current(in: lyrics.entries, at: 4) == 1)
    }

    private static func overlapping(_ lines: [(String, Double, Double)]) -> String {
        let lines = lines.map { "<p begin=\"\($0.1)\" end=\"\($0.2)\">\($0.0)</p>" }.joined()
        return """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">\
            <body dur="1:00.000"><div begin="1.000" end="30.000">\(lines)</div></body></tt>
            """
    }

    /// Two lines sung over each other showed one at a time (the user, 2026-12-12); Music lights
    /// both (LyricsX's `SyncedLyricsManager`, macOS 27.3).
    @Test("Lines sung over each other are both being sung, until the earlier is nearly over")
    func sungTogether() throws {
        let ttml = Self.overlapping([("One", 1, 8), ("Two", 4, 14), ("Three", 18, 20)])
        let entries = try timed(MusicTTML.content(ttml, duration: 60)).entries
        #expect(TimedLyrics.sung(in: entries, at: 0.05) == nil)
        #expect(TimedLyrics.sung(in: entries, at: 3.99) == 0...0)
        #expect(TimedLyrics.sung(in: entries, at: 4) == 0...1)
        // Let go as far ahead of its end as the next change takes.
        #expect(entries[0].until == 8 - MusicTTML.changeAhead)
        #expect(TimedLyrics.sung(in: entries, at: 7.1) == 0...1)
        #expect(TimedLyrics.sung(in: entries, at: 7.11) == 1...1)
        // Let go on its own, it isn't lit any further; the one after is, as Music moves on from it.
        #expect(entries[0].finishes == .infinity)
        #expect(entries[1].finishes == 18 - MusicTTML.changeAhead - TimedLyrics.finishing)
        #expect(TimedLyrics.sung(in: entries, at: 17.2) == 2...2)
    }

    @Test("Music moving on from two lines at once lights the rest of both and leaves them together")
    func leftTogether() throws {
        let ttml = Self.overlapping([("One", 1, 8), ("Two", 4, 8.1), ("Three", 8.2, 12)])
        let entries = try timed(MusicTTML.content(ttml, duration: 60)).entries
        // The first would be let go 0.89 s before its end, 7.11; by then Music moves on, at 7.6.
        #expect(entries[0].until == 8 - MusicTTML.changeAhead)
        let close = try timed(MusicTTML.content(Self.overlapping([("One", 1, 8.4), ("Two", 4, 8.1), ("Three", 8.2, 12)]), duration: 60)).entries
        #expect(close[2].from == 8.1 - MusicTTML.changeAllowance)
        #expect(close[0].until == close[2].from)
        #expect(close[0].finishes == close[2].from! - TimedLyrics.finishing)
        #expect(close[0].finishes == close[1].finishes)
        #expect(TimedLyrics.sung(in: close, at: 7.59) == 0...1)
        #expect(TimedLyrics.sung(in: close, at: 7.6) == 2...2)
    }

    @Test("The last line lights to its end as Music would move on from it, though nothing follows")
    func lastLineFinishes() throws {
        let entries = try timed(MusicTTML.content(Self.overlapping([("One", 1, 3), ("Two", 4, 10)]), duration: 60)).entries
        #expect(entries[1].finishes == 10 - MusicTTML.changeAllowance - TimedLyrics.finishing)
        #expect(entries[1].until == nil)
    }

    @Test("The line being sung follows Music's changes, not a tenth before each start")
    func currentFollowsChanges() throws {
        let lyrics = try timed(MusicTTML.content(Self.wordTTML, duration: 200))
        #expect(TimedLyrics.current(in: lyrics.entries, at: 30.06) == 0)
        #expect(TimedLyrics.current(in: lyrics.entries, at: 30.07) == 1)
        #expect(TimedLyrics.current(in: lyrics.entries, at: 32.42) == 1)
        #expect(TimedLyrics.current(in: lyrics.entries, at: 32.43) == 2)
    }

    @Test("A pause between sections of more than 7 seconds is a break, as Music's parser makes one; 7 or less isn't")
    func sectionGaps() throws {
        func ttml(_ second: String) -> String {
            """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">\
            <body dur="1:00.000"><div begin="7.000" end="10.000"><p begin="7.000" end="10.000">First</p></div>\
            <div begin="\(second)" end="40.000"><p begin="\(second)" end="40.000">Second</p></div></body></tt>
            """
        }
        // From 0:00 to 7 seconds is no more than 7: the first line shows from the start, no break.
        #expect(summary(try timed(MusicTTML.content(ttml("17.000"), duration: 60))) == ["7-10 First", "17-40 Second"])
        #expect(summary(try timed(MusicTTML.content(ttml("17.001"), duration: 60))) == ["7-10 First", "10-17.001 ...", "17.001-40 Second"])
    }

    @Test("Long pauses between lines of one section aren't breaks: Music only adds them between sections")
    func gapsInsideASection() throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">\
            <body dur="1:00.000"><div begin="1.000" end="40.000"><p begin="1.000" end="2.000">First</p>\
            <p begin="30.000" end="40.000">Second</p></div></body></tt>
            """
        #expect(summary(try timed(MusicTTML.content(ttml, duration: 60))) == ["1-2 First", "30-40 Second"])
    }

    @Test("A section without lines is a break of its own")
    func emptySection() throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">\
            <body dur="1:00.000"><div begin="1.000" end="5.000"><p begin="1.000" end="5.000">First</p></div>\
            <div begin="6.000" end="9.000" itunes:songPart="Instrumental"></div>\
            <div begin="10.000" end="12.000"><p begin="10.000" end="12.000">Second</p></div></body></tt>
            """
        #expect(summary(try timed(MusicTTML.content(ttml, duration: 60))) == ["1-5 First", "6-9 ...", "10-12 Second"])
    }

    @Test("After the last section, a break only when more than 120 seconds of the song are left")
    func endingBreak() throws {
        func ttml(_ length: String) -> String {
            """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">\
            <body dur="\(length)"><div begin="1.000" end="10.000"><p begin="1.000" end="10.000">Only</p></div></body></tt>
            """
        }
        #expect(summary(try timed(MusicTTML.content(ttml("2:10.000"), duration: 0))) == ["1-10 Only"])
        #expect(summary(try timed(MusicTTML.content(ttml("2:10.001"), duration: 0))) == ["1-10 Only", "10-130.001 ..."])
    }

    @Test("Translations and romanizations among the words are left out")
    func otherSpans() throws {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Line"><body dur="1:00.000"><div begin="1.000" end="5.000">\
            <p begin="1.000" end="5.000">Olá <span ttm:role="x-translation"><span>Hello</span></span><span ttm:role="x-roman">Ola</span> mundo</p>\
            </div></body></tt>
            """
        #expect(summary(try timed(MusicTTML.content(ttml, duration: 60))) == ["1-5 Olá mundo"])
    }

    @Test("Untimed TTML is lyrics to read through")
    func untimed() {
        let ttml = """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="None">\
            <body><div><p>First</p><p>Second</p></div></body></tt>
            """
        #expect(MusicTTML.content(ttml, duration: 60) == .plain(["First", "Second"]))
    }

    @Test("TTML without lines, or that isn't TTML, has no lyrics")
    func noLines() {
        #expect(MusicTTML.content(#"<tt xmlns="http://www.w3.org/ns/ttml"><body dur="1:00"></body></tt>"#, duration: 60) == nil)
        #expect(MusicTTML.content("not xml <", duration: 60) == nil)
    }

    @Test(
        "TTML's clock times as seconds",
        arguments: [("30.569", 30.569), ("1:00.066", 60.066), ("1:02:03.5", 3723.5), ("12.3s", 12.3), ("5:13.027", 313.027)])
    func clockTimes(text: String, seconds: Double) throws {
        #expect(abs(try #require(TTMLReader.seconds(text)) - seconds) < 0.0001)
    }

    @Test("Text that isn't a time isn't one", arguments: ["", "abc", "1:x", "s"])
    func notClockTimes(text: String) {
        #expect(TTMLReader.seconds(text) == nil)
    }

    // MARK: - Music's catalog replies

    /// Apple's reply about a song, as Music keeps it, with its lyrics or saying it has none.
    static func reply(id: Int, name: String = "Headup", artist: String = "Deftones", length: Int = 200_000, hasLyrics: Bool = true, ttml: String? = wordTTML) -> Data {
        var song: [String: Any] = [
            "id": String(id), "type": "songs",
            "attributes": ["name": name, "artistName": artist, "durationInMillis": length, "hasLyrics": hasLyrics, "hasTimeSyncedLyrics": hasLyrics],
        ]
        if let ttml {
            song["relationships"] = [
                "syllable-lyrics": ["data": [["id": String(id), "type": "syllable-lyrics", "attributes": ["ttmlLocalizations": ttml]]]]
            ]
        }
        return try! JSONSerialization.data(withJSONObject: ["data": [song], "meta": [:]])
    }

    static func request(_ id: Int) -> String {
        "https://amp-api.music.apple.com/v1/catalog/pt/songs?filter%5Bequivalents%5D=\(id)&art%5Burl%5D=c,f"
            + "&l%5Blyrics%5D=en-US,pt-PT&l=en-GB&extend%5Bsyllable-lyrics%5D=ttmlLocalizations&include=syllable-lyrics&omit%5Bresource%5D=autos"
    }

    @Test("A request names the song by `filter[equivalents]` or by its path")
    func requestNamesSong() {
        #expect(MusicLyrics.asks(Self.request(1_099_843_339), about: 1_099_843_339))
        #expect(!MusicLyrics.asks(Self.request(1_099_843_339), about: 109_984_333))
        #expect(MusicLyrics.asks("https://amp-api.music.apple.com/v1/catalog/pt/songs/42/syllable-lyrics?l=en-GB", about: 42))
        #expect(!MusicLyrics.asks("https://amp-api.music.apple.com/v1/catalog/pt/songs/421/syllable-lyrics", about: 42))
        #expect(MusicLyrics.asks(Self.lyricsRequest(42), about: 42) && !MusicLyrics.asks(Self.lyricsRequest(421), about: 42))
    }

    @Test("A reply about the song gives its lyrics; one saying it has none, none; one about another song, nothing")
    func replies() throws {
        let key = Self.request(7)
        _ = try timed(MusicLyrics.content(ofReply: Self.reply(id: 7), key: key, songID: 7, title: "", artist: "", duration: 200))
        #expect(MusicLyrics.content(ofReply: Self.reply(id: 7, hasLyrics: false, ttml: nil), key: key, songID: 7, title: "", artist: "", duration: 200) == .unavailable)
        #expect(MusicLyrics.content(ofReply: Self.reply(id: 8), key: Self.request(8), songID: 7, title: "", artist: "", duration: 200) == nil)
        // With lyrics, but not in this reply: another may hold them.
        #expect(MusicLyrics.content(ofReply: Self.reply(id: 7, ttml: nil), key: key, songID: 7, title: "", artist: "", duration: 200) == nil)
    }

    @Test("Without the song's id, a reply is the song's only when title, artist and length match")
    func repliesWithoutID() throws {
        let reply = Self.reply(id: 7, name: "Headup", artist: "Deftones", length: 313_027)
        _ = try timed(MusicLyrics.content(ofReply: reply, key: Self.request(7), songID: nil, title: "Headup", artist: "Deftones", duration: 313))
        #expect(MusicLyrics.content(ofReply: reply, key: Self.request(7), songID: nil, title: "Headup", artist: "Deftones", duration: 200) == nil)
        #expect(MusicLyrics.content(ofReply: reply, key: Self.request(7), songID: nil, title: "Lotion", artist: "Deftones", duration: 313) == nil)
    }

    @Test("A pictured song's words stay after Music lets go of them, and no other song's stand in")
    func keepsPicturedWords() throws {
        let kept = try folder().appending(path: "Kept")
        let music = try musicCache([(Self.request(7), Self.reply(id: 7, name: "Headup", artist: "Deftones", length: 313_027), true)])
        let gone = try folder()
        #expect(MusicLyrics.pictured(title: "Headup", artist: "Deftones", duration: 313, keptIn: kept, in: gone) == nil)
        #expect(MusicLyrics.pictured(title: "Lotion", artist: "Deftones", duration: 313, keptIn: kept, in: music) == nil)
        _ = try timed(MusicLyrics.pictured(title: "Headup", artist: "Deftones", duration: 313, keptIn: kept, in: music))
        _ = try timed(MusicLyrics.pictured(title: "Headup", artist: "Deftones", duration: 313, keptIn: kept, in: gone))
    }

    /// A URL cache laid out as Music's: replies in `Cache.db`, or in files under `fsCachedData` that
    /// `Cache.db` names.
    private func musicCache(_ replies: [(key: String, body: Data, inFile: Bool)]) throws -> URL {
        let folder = try folder()
        try FileManager.default.createDirectory(at: folder.appending(path: "fsCachedData"), withIntermediateDirectories: true)
        var database: OpaquePointer?
        guard sqlite3_open(folder.appending(path: "Cache.db").path, &database) == SQLITE_OK else { throw Failure.notTimed("no database") }
        defer { sqlite3_close(database) }
        sqlite3_exec(
            database,
            """
            CREATE TABLE cfurl_cache_response(entry_ID INTEGER PRIMARY KEY AUTOINCREMENT UNIQUE, version INTEGER, hash_value INTEGER,
                storage_policy INTEGER, request_key TEXT UNIQUE, time_stamp NOT NULL DEFAULT CURRENT_TIMESTAMP, partition TEXT);
            CREATE TABLE cfurl_cache_receiver_data(entry_ID INTEGER PRIMARY KEY, isDataOnFS INTEGER, receiver_data BLOB);
            """, nil, nil, nil)
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, reply) in replies.enumerated() {
            var statement: OpaquePointer?
            sqlite3_prepare_v2(database, "INSERT INTO cfurl_cache_response(entry_ID, request_key) VALUES (?1, ?2)", -1, &statement, nil)
            sqlite3_bind_int(statement, 1, Int32(index + 1))
            sqlite3_bind_text(statement, 2, reply.key, -1, transient)
            sqlite3_step(statement)
            sqlite3_finalize(statement)
            var stored = reply.body
            if reply.inFile {
                let name = UUID().uuidString
                try reply.body.write(to: folder.appending(path: "fsCachedData").appending(path: name))
                stored = Data(name.utf8)
            }
            sqlite3_prepare_v2(database, "INSERT INTO cfurl_cache_receiver_data VALUES (?1, ?2, ?3)", -1, &statement, nil)
            sqlite3_bind_int(statement, 1, Int32(index + 1))
            sqlite3_bind_int(statement, 2, reply.inFile ? 1 : 0)
            _ = stored.withUnsafeBytes { sqlite3_bind_blob(statement, 3, $0.baseAddress, Int32(stored.count), transient) }
            sqlite3_step(statement)
            sqlite3_finalize(statement)
        }
        return folder
    }

    @Test("The song's lyrics are found in Music's cache by its id, kept in a file or in the database")
    func musicCacheByID() throws {
        let folder = try musicCache([
            (Self.request(1), Self.reply(id: 1, name: "One"), true),
            (Self.request(2), Self.reply(id: 2, name: "Two"), false),
            ("https://amp-api.music.apple.com/v1/catalog/pt/artists?ids=1,2&fields=artwork", Data("{}".utf8), false),
        ])
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try timed(MusicLyrics.lyrics(songID: 1, title: "", artist: "", duration: 200, in: folder))
        _ = try timed(MusicLyrics.lyrics(songID: 2, title: "", artist: "", duration: 200, in: folder))
        #expect(MusicLyrics.lyrics(songID: 3, title: "", artist: "", duration: 200, in: folder) == nil)
        #expect(MusicLyrics.lyrics(songID: nil, title: "Two", artist: "Deftones", duration: 200, in: folder) != nil)
    }

    /// For the lyrics alone, as Music asks for them when macOS wants its song with them.
    private static func lyricsRequest(_ id: Int) -> String { "https://se2.itunes.apple.com/WebObjects/MZStoreElements2.woa/wa/ttmlLyrics?id=\(id)&l=en-GB" }

    @Test("Music is asked once for a song it keeps no lyrics of, and what it fetches then is found, by whichever id", arguments: [PropertyListSerialization.PropertyListFormat.xml, nil])
    func asksMusic(format: PropertyListSerialization.PropertyListFormat?) async throws {
        let reply = ["ttml": Self.wordTTML, "lyricsId": "9"]
        let body = try format.map { try PropertyListSerialization.data(fromPropertyList: reply, format: $0, options: 0) } ?? JSONSerialization.data(withJSONObject: reply)
        let folder = try musicCache([]), fetched = try musicCache([(Self.lyricsRequest(77), body, false)])
        defer { for cache in [folder, fetched] { try? FileManager.default.removeItem(at: cache) } }
        let asked = OSAllocatedUnfairLock(initialState: [String]())
        let found = await AppLyrics.find(app: PlayerScripting.music, songID: 12, title: "Headup", artist: "Deftones", duration: 200, musicCache: folder) { title in
            asked.withLock { $0.append(title) }
            let file = folder.appending(path: "Cache.db")
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.copyItem(at: fetched.appending(path: "Cache.db"), to: file)
            return [77, 12]
        }
        _ = try timed(found)
        #expect(asked.withLock { $0 } == ["Headup"])
        // One there are some of isn't asked about.
        let again = await AppLyrics.find(app: PlayerScripting.music, songID: 77, title: "Headup", artist: "Deftones", duration: 200, musicCache: folder) { _ in
            Issue.record("Asked for what's there")
            return []
        }
        _ = try timed(again)
    }

    @Test("Without Music's cache there are no lyrics, rather than an error")
    func noMusicCache() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(MusicLyrics.lyrics(songID: 1, title: "", artist: "", duration: 200, in: folder) == nil)
    }

    @Test("Saved lyrics keep their lines and the gaps between verses, however the lines end")
    func savedLines() {
        for end in ["\n", "\r", "\r\n"] {
            #expect(MusicLyrics.content(saved: ["", "One", "Two", "", "Three", ""].joined(separator: end)) == .plain(["One", "Two", "", "Three"]))
        }
        #expect(MusicLyrics.content(saved: "") == nil)
        #expect(MusicLyrics.content(saved: " \n\n ") == nil)
    }

    // MARK: - Spotify's replies

    /// A real request of Spotify's, and the name Chromium gave its file on this Mac.
    static let spotifyKey =
        "1/0/_dk_https://spotify.com https://spotify.com https://spclient.wg.spotify.com/color-lyrics/v2/track/0QPdjsMOUhwouq1NS3HwfQ/image/"
        + "https%3A%2F%2Fi.scdn.co%2Fimage%2Fab67616d0000b27374959140f550b11049c18a38?format=json&vocalRemoval=false&market=from_token"

    @Test("A request's file is named after the first 8 bytes of its key's SHA-1, as Chromium names it")
    func fileName() {
        #expect(SpotifyLyrics.fileName(of: Self.spotifyKey) == "00046e85ed2b8e06_0")
    }

    @Test("A track's requests name its cover by address or as a spotify:image name, at 640 pixels")
    func requests() {
        let keys = SpotifyLyrics.keys(
            of: .init(id: "0QPdjsMOUhwouq1NS3HwfQ", artwork: "https://i.scdn.co/image/ab67616d0000b27374959140f550b11049c18a38"))
        #expect(keys.contains(Self.spotifyKey))
        #expect(keys.contains { $0.contains("/image/spotify%3Aimage%3Aab67616d0000b27374959140f550b11049c18a38?") })
        let small = SpotifyLyrics.keys(
            of: .init(id: "0QPdjsMOUhwouq1NS3HwfQ", artwork: "https://i.scdn.co/image/ab67616d00001e0274959140f550b11049c18a38"))
        #expect(small.contains(Self.spotifyKey))
        #expect(SpotifyLyrics.keys(of: .init(id: "x", artwork: "")).isEmpty)
    }

    /// gzip as a server sends it: a header, DEFLATE, then a checksum (not checked when read).
    static func gzip(_ data: Data) -> Data {
        let deflated = try! (data as NSData).compressed(using: .zlib) as Data
        return Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3]) + deflated + Data(count: 8)
    }

    /// A Chromium disk cache entry, laid out as Spotify's are.
    static func entry(key: String, status: Int, body: Data, keyHash: Bool = false, padding: Int = 0) -> Data {
        func le<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        let extra = padding > 0 ? "x-padding:\(String(repeating: "x", count: padding))\0" : ""
        let headers = Data("HTTP/1.1 \(status)\0content-type:application/json\0content-encoding:gzip\0\(extra)\0".utf8)
        var data = le(SpotifyLyrics.CacheEntry.headerMagic) + le(UInt32(5)) + le(UInt32(key.utf8.count)) + le(UInt32(0)) + le(UInt32(0))
        data += Data(key.utf8) + body
        data += le(SpotifyLyrics.CacheEntry.endMagic) + le(UInt32(1)) + le(UInt32(0)) + le(UInt32(0)) + le(UInt32(0))
        data += headers
        if keyHash { data += Data(count: 32) }
        data += le(SpotifyLyrics.CacheEntry.endMagic) + le(UInt32(keyHash ? 3 : 1)) + le(UInt32(0)) + le(UInt32(headers.count)) + le(UInt32(0))
        return data
    }

    static let spotifyReply = Data(
        """
        {"lyrics":{"syncType":"LINE_SYNCED","lines":[\
        {"startTimeMs":"9640","words":"Tell me your fears","syllables":[],"endTimeMs":"0"},\
        {"startTimeMs":"10810","words":"I've turned back the clocks","syllables":[],"endTimeMs":"0"},\
        {"startTimeMs":"26840","words":"♪","syllables":[],"endTimeMs":"0"},\
        {"startTimeMs":"29400","words":"But I'm scared","syllables":[],"endTimeMs":"0"}],\
        "provider":"MusixMatch","language":"en"},"colors":{"background":-2671284},"hasVocalRemoval":false}
        """.utf8)

    @Test("An entry's key, reply and headers are read, with or without the key's SHA-256")
    func cacheEntry() throws {
        for keyHash in [false, true] {
            let entry = try #require(SpotifyLyrics.CacheEntry(Self.entry(key: Self.spotifyKey, status: 200, body: Self.gzip(Self.spotifyReply), keyHash: keyHash)))
            #expect(entry.key == Self.spotifyKey)
            #expect(entry.status == 200)
            #expect(entry.decodedBody == Self.spotifyReply)
        }
        #expect(SpotifyLyrics.CacheEntry(Data("not an entry".utf8)) == nil)
    }

    @Test("Spotify's lines are lit until the next starts, its note lines are pauses, and the wait before the first shows from the start")
    func spotifyLines() throws {
        let lyrics = try timed(SpotifyLyrics.content(ofReply: Self.spotifyReply, duration: 60))
        let summary = summary(lyrics)
        #expect(summary.dropLast() == ["0-9.64 ...", "9.64-10.81 Tell me your fears", "10.81-26.84 I've turned back the clocks", "26.84-29.4 ..."])
        #expect(summary.last?.hasPrefix("29.4-") == true)
        #expect(summary.last?.hasSuffix(" But I'm scared") == true)
    }

    @Test("A note line first is the wait before the first line, from the start")
    func spotifyNoteFirst() throws {
        let lyrics = try #require(TimedLyrics(spotify: [(2, "♪"), (12, "First"), (20, "Second")], duration: 60))
        #expect(summary(lyrics).prefix(2) == ["0-12 ...", "12-20 First"])
    }

    @Test("Only note lines, or none, aren't lyrics")
    func spotifyOnlyNotes() {
        #expect(TimedLyrics(spotify: [(2, "♪"), (12, "♪")], duration: 60) == nil)
        #expect(TimedLyrics(spotify: [], duration: 60) == nil)
    }

    @Test("Untimed lyrics from Spotify are read through")
    func spotifyUntimed() {
        let reply = Data(#"{"lyrics":{"syncType":"UNSYNCED","lines":[{"startTimeMs":"0","words":"First"},{"startTimeMs":"0","words":"Second"}]}}"#.utf8)
        #expect(SpotifyLyrics.content(ofReply: reply, duration: 60) == .plain(["First", "Second"]))
    }

    @Test("A track's reply is found by its file name; not found means no lyrics; another track's isn't this one's")
    func spotifyCache() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let track = SpotifyLyrics.Track(id: "0QPdjsMOUhwouq1NS3HwfQ", artwork: "https://i.scdn.co/image/ab67616d0000b27374959140f550b11049c18a38")
        #expect(SpotifyLyrics.lyrics(of: track, duration: 60, in: folder) == nil)
        let file = folder.appending(path: SpotifyLyrics.fileName(of: Self.spotifyKey))
        try Self.entry(key: Self.spotifyKey, status: 200, body: Self.gzip(Self.spotifyReply)).write(to: file)
        _ = try timed(SpotifyLyrics.lyrics(of: track, duration: 60, in: folder))
        try Self.entry(key: Self.spotifyKey, status: 404, body: Data()).write(to: file)
        #expect(SpotifyLyrics.lyrics(of: track, duration: 60, in: folder) == .unavailable)
        // Too busy to answer: nothing yet.
        try Self.entry(key: Self.spotifyKey, status: 429, body: Data()).write(to: file)
        #expect(SpotifyLyrics.lyrics(of: track, duration: 60, in: folder) == nil)
        let other = SpotifyLyrics.Track(id: "4yzozDNjvW7acuGonXwfvA", artwork: track.artwork)
        #expect(SpotifyLyrics.lyrics(of: other, duration: 60, in: folder) == nil)
    }

    @Test("A reply under a name Glance doesn't expect is found among those written since the song started")
    func spotifyScan() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let key = Self.spotifyKey.replacingOccurrences(of: "market=from_token", with: "market=PT")
        try Self.entry(key: key, status: 200, body: Self.gzip(Self.spotifyReply)).write(to: folder.appending(path: "0123456789abcdef_0"))
        let track = SpotifyLyrics.Track(id: "0QPdjsMOUhwouq1NS3HwfQ", artwork: "https://i.scdn.co/image/ab67616d0000b27374959140f550b11049c18a38")
        #expect(SpotifyLyrics.lyrics(of: track, duration: 60, in: folder) == nil)
        _ = try timed(SpotifyLyrics.lyrics(of: track, duration: 60, in: folder, scanningSince: .now.addingTimeInterval(-60)))
        #expect(SpotifyLyrics.lyrics(of: track, duration: 60, in: folder, scanningSince: .now.addingTimeInterval(60)) == nil)
    }

    @Test("A track's id is the 128-bit number Spotify's servers name it by, in hex")
    func spotifyHexID() {
        #expect(SpotifyLyrics.hexID("0QPdjsMOUhwouq1NS3HwfQ") == "1bfec07805944265beec12e184fe772e")
        #expect(SpotifyLyrics.hexID("0QPdjsMOUhwouq1NS3Hwf") == nil)
        #expect(SpotifyLyrics.hexID("0QPdjsMOUhwouq1NS3Hwf-") == nil)
        // Past 128 bits.
        #expect(SpotifyLyrics.hexID("ZZZZZZZZZZZZZZZZZZZZZZ") == nil)
    }

    @Test("Spotify has learned whether a track has lyrics once its reply about the track is kept, not a busy one")
    func spotifyLearned() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let track = SpotifyLyrics.Track(id: "0QPdjsMOUhwouq1NS3HwfQ", artwork: "")
        #expect(SpotifyLyrics.learned(about: track, in: folder) == nil)
        let key =
            "1/0/_dk_https://spotify.com https://spotify.com https://spclient.wg.spotify.com/metadata/4/track/1bfec07805944265beec12e184fe772e?market=from_token"
        let file = folder.appending(path: SpotifyLyrics.fileName(of: key))
        #expect(file.lastPathComponent == "5a4e486d003232aa_0")
        // Its reply comes compressed with zstd, which isn't read.
        try Self.entry(key: key, status: 200, body: Data([0x28, 0xb5, 0x2f, 0xfd, 0x60])).write(to: file)
        let learned = try #require(SpotifyLyrics.learned(about: track, in: folder))
        #expect(abs(learned.timeIntervalSinceNow) < 60)
        try Self.entry(key: key, status: 429, body: Data()).write(to: file)
        #expect(SpotifyLyrics.learned(about: track, in: folder) == nil)
    }

    @Test("A song the app had no lyrics for shows none, then those it fetches later, but not once the song has changed")
    @MainActor func lateLyrics() async throws {
        let store = LyricsStore(
            searchApp: { _, _, _, _, _ in nil },
            searchLate: { _, _, title, _, _ in
                try? await Task.sleep(for: .milliseconds(300))
                return Task.isCancelled ? nil : .plain(["\(title), fetched later"])
            })
        func play(_ title: String) {
            store.load(title: title, artist: "An Artist", album: "", duration: 200, composer: "A Writer", app: PlayerScripting.spotify)
        }
        play("One")
        try await settle { store.content == .unavailable }
        try await settle { store.content == .plain(["One, fetched later"]) }
        play("Two")
        try await settle { store.content == .unavailable }
        play("Three")
        try await Task.sleep(for: .milliseconds(150))
        #expect(store.content == .unavailable)
        try await settle { store.content == .plain(["Three, fetched later"]) }
    }

    @Test("A song Music or Spotify has no lyrics for shows none, and nothing of it is sent to LRCLIB", arguments: [PlayerScripting.music, PlayerScripting.spotify])
    @MainActor func nothingSent(app: String) async throws {
        let asked = Mutex<[String]>([])
        let store = LyricsStore(
            searchApp: { _, _, title, _, _ in title == "None Kept" ? nil : .unavailable },
            searchLate: { _, _, _, _, _ in .unavailable },
            searchWeb: { title, _, _, _ in
                asked.withLock { $0.append(title) }
                return .plain(["\(title), LRCLIB's"])
            })
        func play(_ title: String, in app: String) async throws {
            store.load(title: title, artist: "An Artist", album: "", duration: 200, composer: "A Writer", app: app)
            try await settle { store.content != .loading }
        }
        for title in ["None Kept", "Said to Have None"] {
            try await play(title, in: app)
            #expect(store.content == .unavailable)
        }
        #expect(asked.withLock { $0 }.isEmpty)
        // Other players' songs have only LRCLIB's.
        try await play("In a Browser", in: "com.apple.Safari")
        #expect(store.content == .plain(["In a Browser, LRCLIB's"]))
        #expect(asked.withLock { $0 } == ["In a Browser"])
    }

    @Test("Spotify's announcement names the track without asking it anything, but not an episode, an ad or a song of the user's own")
    func spotifyAnnouncement() {
        func song(_ address: String) -> SpotifyAnnouncements.Song? {
            SpotifyAnnouncements.song(in: ["Track ID": address, "Name": "Hangover Chasing", "Player State": "Playing", "Duration": 201_000])
        }
        let announced = song("spotify:track:0QPdjsMOUhwouq1NS3HwfQ")
        #expect(announced == .init(id: "0QPdjsMOUhwouq1NS3HwfQ", title: "Hangover Chasing"))
        #expect(SpotifyLyrics.track(announced: announced, titled: "Hangover Chasing") == .init(id: "0QPdjsMOUhwouq1NS3HwfQ", artwork: ""))
        #expect(SpotifyLyrics.track(announced: announced, titled: "Another Song") == nil)
        #expect(SpotifyLyrics.track(announced: nil, titled: "Hangover Chasing") == nil)
        #expect(song("spotify:episode:0QPdjsMOUhwouq1NS3HwfQ") == nil)
        #expect(song("spotify:ad:000000012c4db0b1") == nil)
        #expect(song("spotify:local:a:b:c:1") == nil)
        #expect(SpotifyAnnouncements.song(in: nil) == nil)
    }

    @Test("Without its cover, a track's replies are found by the track alone, whatever their names, as they come and go")
    func spotifyByTrack() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let replies = SpotifyReplies(folder: folder)
        let track = SpotifyLyrics.Track(id: "0QPdjsMOUhwouq1NS3HwfQ", artwork: "")
        func lyrics() -> LyricsStore.Content? { SpotifyLyrics.lyrics(of: track, duration: 60, in: folder, replies: replies) }
        // Headers as long as Spotify's servers send, which make up most of a reply.
        func write(_ key: String, status: Int, body: Data, named name: String) throws {
            try Self.entry(key: key, status: status, body: body, padding: 4_000).write(to: folder.appending(path: name))
        }
        #expect(lyrics() == nil)
        // Another track's, a request about something else, one too big to be lyrics, and one still being written.
        try write(Self.spotifyKey.replacingOccurrences(of: track.id, with: "4yzozDNjvW7acuGonXwfvA"), status: 200, body: Self.gzip(Self.spotifyReply), named: "0000000000000001_0")
        try write("1/0/_dk_https://spotify.com https://spotify.com https://i.scdn.co/image/abc", status: 200, body: Data(), named: "0000000000000002_0")
        try Data(count: 30_000).write(to: folder.appending(path: "0000000000000003_0"))
        try Data().write(to: folder.appending(path: "0000000000000004_0"))
        #expect(lyrics() == nil)
        // Not found under one form of its cover's name, then there under the other.
        try write(Self.spotifyKey, status: 404, body: Data(), named: "0000000000000004_0")
        #expect(lyrics() == .unavailable)
        try write(Self.spotifyKey.replacingOccurrences(of: "market=from_token", with: "market=PT"), status: 200, body: Self.gzip(Self.spotifyReply), named: "0000000000000005_0")
        _ = try timed(lyrics())
        for name in ["0000000000000004_0", "0000000000000005_0"] { try FileManager.default.removeItem(at: folder.appending(path: name)) }
        #expect(lyrics() == nil)
    }

    @Test("Spotify's scripting names the track only once it's the song shown")
    func spotifyTrack() {
        let reply = "spotify:track:0QPdjsMOUhwouq1NS3HwfQ\nhttps://i.scdn.co/image/ab67616d0000b273abc\nHangover Chasing"
        #expect(SpotifyLyrics.track(fromReply: reply, titled: "Hangover Chasing") == .init(id: "0QPdjsMOUhwouq1NS3HwfQ", artwork: "https://i.scdn.co/image/ab67616d0000b273abc"))
        #expect(SpotifyLyrics.track(fromReply: reply, titled: "Another Song") == nil)
        // A song of the user's own, or an episode, has no track id.
        #expect(SpotifyLyrics.track(fromReply: "spotify:local:a:b:c:1\n\nHangover Chasing", titled: "Hangover Chasing") == nil)
        #expect(SpotifyLyrics.track(fromReply: "", titled: "Hangover Chasing") == nil)
    }

    // MARK: - Which lyrics

    @Test("Music's and Spotify's songs show the app's own lyrics; other players', LRCLIB's")
    func source() {
        #expect(AppLyrics.reads(PlayerScripting.music))
        #expect(AppLyrics.reads(PlayerScripting.spotify))
        #expect(!AppLyrics.reads("com.apple.Safari"))
        #expect(!AppLyrics.reads(nil))
    }
}
