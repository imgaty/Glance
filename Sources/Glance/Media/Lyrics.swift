//
//  Lyrics.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import SwiftUI

/// A song's lyrics, timed line by line.
struct TimedLyrics: Hashable {
    enum Item: Hashable {
        /// A line, lit all at once while it's sung.
        case line(String)
        /// A pause in the singing, shown as three dots that fill.
        case interlude
        /// After the last line: who wrote the song, and where the lyrics came from.
        case credits
    }

    struct Entry: Hashable {
        let start: Double
        /// When the line has been sung, or the pause ends.
        let end: Double
        let item: Item
        /// The line's syllables, each lit as it's sung, when the lyrics time each one, as Music's
        /// do; with none, the line lights all at once.
        var syllables: [Syllable] = []
        /// When it becomes the one being sung, if not `lead` before it starts: Music moves on to a
        /// line a moment ahead of its singing (see `MusicTTML.changes`).
        var from: Double? = nil
        /// The spring the lines move on as it's taken up, if not Music's usual one: for lyrics timed
        /// by the word, Music picks it by the gap before the line (see `Spring.lineChange(gap:)`).
        var spring: Spring? = nil
        /// When it stops being one of those being sung, if it's sung on beside the next: two lines
        /// that overlap are both lit (see `MusicTTML.changes`). Otherwise the next takes its place.
        var until: Double? = nil
        /// When the rest of it starts to light, as Music moves on from it, if not `finishing` before
        /// the next is taken up: never, for a line let go while another sings on.
        var finishes: Double? = nil
        /// Sung by the other of two singers taking turns, or by someone else: Music sets it against
        /// the far side (see `MusicTTML.sides`).
        var trailing = false
        /// Background vocals, which Music sets on a row of their own under the line, or over it,
        /// smaller, while it's sung.
        var backing: Backing? = nil
    }

    /// A line's background vocals, as Music shows them: their words without the brackets around
    /// them, and their syllables, placed in `text`.
    struct Backing: Hashable {
        let text: String
        var syllables: [Syllable] = []
        /// Over the line rather than under it: they start before its own singing does, as Music
        /// places them (LyricsX's `BackgroundVocalsPosition`, macOS 27.3: `top` when the
        /// background vocals' start is before the first syllable of the line's first word).
        var above = false
    }

    /// A spring of mass 1, by how much it's damped and how long it takes to swing, as Core
    /// Animation and SwiftUI give them.
    struct Spring: Hashable {
        let ratio: Double
        let response: Double

        init(ratio: Double, response: Double) {
            self.ratio = ratio
            self.response = response
        }

        init(stiffness: Double, damping: Double) {
            ratio = damping / (2 * stiffness.squareRoot())
            response = 2 * .pi / stiffness.squareRoot()
        }

        var stiffness: Double { pow(2 * .pi / response, 2) }
        var damping: Double { ratio * 2 * stiffness.squareRoot() }

        /// How long it takes to settle, as Core Animation works it out (`settlingDuration`).
        var settling: Double {
            let spring = CASpringAnimation()
            spring.mass = 1
            spring.stiffness = stiffness
            spring.damping = damping
            return spring.settlingDuration
        }

        /// Music's line-change spring (LyricsX's `lineChangeSpringTimingParametersValues`, macOS
        /// 27.3): mass 1, stiffness 100, damping 18.
        static let lineChange = Spring(stiffness: 100, damping: 18)

        /// The spring Music moves its lines on for lyrics timed by the word, by the gap between the
        /// line it leaves and the one it takes up (LyricsX's `SyncedLyricsManager`, macOS 27.3): with
        /// a fifth of a second or less, damped 0.9 and swinging in 0.48 s; with three quarters of a
        /// second or more, damped 0.78 and swinging in 0.75 s; evenly between.
        static func lineChange(gap: Double) -> Spring {
            let t = gap >= 0.2 ? (min(gap, 0.75) - 0.2) / 0.55 : 0
            return Spring(ratio: (1 - t) * 0.12 + 0.78, response: 0.48 + 0.27 * t)
        }

        /// Music's background vocals, coming as their line is taken up, on a spring of mass 1,
        /// stiffness 30 and damping 9, and going as it's left, damped 1 and swinging in a fifth of a
        /// second (LyricsX's line layer, macOS 27.3).
        static let backingIn = Spring(stiffness: 30, damping: 9)
        static let backingOut = Spring(ratio: 1, response: 0.2)
    }

    /// A stretch of a line's text sung over a time of its own.
    struct Syllable: Hashable {
        /// Where it is in the line's text, in UTF-16 code units.
        let range: Range<Int>
        let start: Double
        let end: Double
        /// How many characters it has, and the word it's part of (Music's `wordLength`): Music
        /// lights short ones further past their end (see `TimedLyrics.reach`).
        var characters = 0
        var wordCharacters = 0
        /// Sung behind the lead vocals. Music sets these on a row of their own, with an edge of its
        /// own.
        var background = false
    }

    /// One syllable's step of the soft edge across a row of a line: from `start` to `end`, at an
    /// even pace, to `to` points from where the row starts.
    struct Step: Hashable {
        let start: Double
        let end: Double
        let to: Double
    }

    /// What's under way as the song is paused runs on to its end, and nothing new starts until it
    /// plays again, as in Music (LyricsX, macOS 27.3): each syllable, held word, breath and dot is
    /// set off once, as the song reaches it, as a Core Animation animation as long as it lasts
    /// (`LayerPropertyAnimator`). Pausing only stops the display link that sets them off: no layer
    /// is stopped, and a new time less than half a second from the last is ignored. Moved further
    /// than that into the middle of something, the song sets it off from its beginning, for all of
    /// its length; and what's under way already in a line still being sung goes on as it was.
    /// Glance draws its lyrics from the song's time, so what started before a pause is drawn further
    /// on than the song, by how long it was paused, and what started as the song was moved, behind
    /// it.
    struct RanOn: Hashable {
        struct Pause: Hashable {
            /// The song's time when it was paused or moved, in the same time as what's drawn from it.
            var from: Double
            /// How long it was paused, so far.
            var by: Double = 0
            /// The time the song was moved to, when it was.
            var to: Double?
            /// When it was paused or moved.
            var at = Date.distantPast
        }

        var pauses: [Pause] = []

        /// Where something that started at `start` has got to when the song is at `time`.
        func time(_ time: Double, since start: Double) -> Double {
            var ahead = 0.0, isUnderWay = false
            // Asked about a moment gone by, what came after it doesn't count yet.
            guard let last = pauses.lastIndex(where: { $0.to ?? $0.from <= time }) else { return time }
            for pause in pauses[...last] {
                let was = isUnderWay || pause.from >= start
                if let to = pause.to {
                    isUnderWay = to >= start
                    ahead = !isUnderWay ? 0 : was ? ahead + pause.from - to : start - to
                } else if was {
                    isUnderWay = true
                    ahead += pause.by
                }
            }
            return time + ahead
        }

        /// The same pauses, for a time counted from `origin`, since the song was last moved.
        func counted(from origin: Double) -> RanOn {
            let since = pauses.lastIndex { $0.to != nil }.map { $0 + 1 } ?? 0
            return RanOn(pauses: pauses[since...].map { Pause(from: $0.from - origin, by: $0.by) })
        }

        /// The same pauses, for a line taken up at `date`: nothing in it was under way before then.
        func takenUp(at date: Date) -> RanOn {
            RanOn(
                pauses: pauses.filter { $0.at >= date }.map {
                    $0.to != nil && $0.at == date ? Pause(from: -.infinity, to: $0.to, at: date) : $0
                })
        }
    }

    /// The song's pauses, told from its time at each frame drawn.
    struct Pauses {
        private(set) var ranOn = RanOn()
        private var last: (time: Double, now: Date, playing: Bool)?
        /// A jump this long in the song's time is a move to another place in it, as for Music.
        static let jump = 0.5
        /// Longer than anything in the lyrics goes on for.
        private static let finished = 600.0
        /// As many pauses and moves as are kept, as a song can be moved again and again.
        private static let kept = 40

        mutating func follow(time: Double, playing: Bool, at now: Date) {
            defer { last = (time, now, playing) }
            // Paused while the lyrics weren't being drawn, what was under way has long finished.
            guard let last, case let passed = now.timeIntervalSince(last.now), passed < 1 else {
                ranOn.pauses = playing ? [] : [.init(from: time, by: Self.finished, at: now)]
                return
            }
            let expected = last.time + (last.playing ? passed : 0)
            guard abs(time - expected) <= Self.jump else {
                ranOn.pauses.append(.init(from: expected, to: time, at: now))
                if !playing { ranOn.pauses.append(.init(from: time, at: now)) }
                ranOn.pauses = ranOn.pauses.suffix(Self.kept)
                return
            }
            if !playing, last.playing { ranOn.pauses.append(.init(from: time, at: now)) }
            guard let end = ranOn.pauses.indices.last, ranOn.pauses[end].to == nil else { return }
            // What's under way keeps its pace, though the player gives the place it paused at late.
            if !playing || !last.playing {
                ranOn.pauses[end].by = max(ranOn.pauses[end].by + passed - (time - last.time), 0)
            }
            ranOn.pauses[end].from = min(ranOn.pauses[end].from, time)
            ranOn.pauses.removeAll { time - ($0.to ?? $0.from) > Self.finished }
        }
    }

    let entries: [Entry]

    /// Lines and pauses already timed, as Music's lyrics are (see `MusicTTML`).
    init(entries: [Entry]) {
        self.entries = entries
    }

    /// Spotify's lines, each lit from when it starts until the next one does. A line that's only a
    /// note is a pause in the singing, where Spotify shows one. As with LRC, the wait before the
    /// first line shows from the very start.
    init?(spotify lines: [(start: Double, text: String)], duration: Double) {
        let lines = lines.filter { !$0.text.isEmpty }.sorted { $0.start < $1.start }
        guard lines.contains(where: { $0.text != Self.note }) else { return nil }
        let songEnd = duration > 0 ? duration : lines[lines.count - 1].start + 6
        var entries: [Entry] = []
        for (index, line) in lines.enumerated() {
            let isLast = index + 1 == lines.count
            let next = isLast ? max(songEnd, line.start + 4) : lines[index + 1].start
            if line.text == Self.note {
                entries.append(Entry(start: entries.isEmpty ? 0 : line.start, end: next, item: .interlude))
                continue
            }
            if entries.isEmpty, line.start >= 4 { entries.append(Entry(start: 0, end: line.start, item: .interlude)) }
            // Spotify doesn't say when the last line has been sung: about when, for the credits after it.
            let end = isLast ? line.start + min(next - line.start, (Double(line.text.count) * 0.065 + 0.5) * 1.5) : next
            entries.append(Entry(start: line.start, end: end, item: .line(line.text)))
        }
        self.entries = entries
    }

    /// The line Spotify's lyrics give a pause in the singing.
    static let note = "♪"

    /// Reads LRC: lines of text, each after one or more [mm:ss.xx] times. Times some lyrics put
    /// before each word, <mm:ss.xx>, are left out. An empty line marks where the singing stops.
    init?(lrc: String, duration: Double) {
        var lines: [(time: Double, text: String)] = []
        for raw in lrc.components(separatedBy: .newlines) {
            var rest = Substring(raw)
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                if let time = Self.seconds(rest[rest.index(after: rest.startIndex)..<close]) { times.append(time) }
                rest = rest[rest.index(after: close)...]
            }
            let text = String(rest)
                .replacingOccurrences(of: #"<\d+:\d+(\.\d+)?>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            lines += times.map { ($0, text) }
        }
        lines.sort { $0.time < $1.time }
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }

        let songEnd = duration > 0 ? duration : lines[lines.count - 1].time + 6
        var entries: [Entry] = []
        for (index, line) in lines.enumerated() where !line.text.isEmpty {
            let next = index + 1 < lines.count ? lines[index + 1].time : max(songEnd, line.time + 4)
            // About when the line has been sung, to tell a pause after it: never past the next line
            // or a marked stop.
            let natural = Double(line.text.count) * 0.065 + 0.5
            let end = line.time + min((next - line.time) * 0.9, natural * 1.5)

            let nextSung = lines[(index + 1)...].first { !$0.text.isEmpty }?.time
            // From the very start: while a song loads, its clock runs on a moment and is put back to
            // 0:00, again and again, and with a pause starting just after that, it would come and go.
            if entries.isEmpty, line.time >= 4 {
                entries.append(Entry(start: 0, end: line.time, item: .interlude))
            }
            entries.append(Entry(start: line.time, end: end, item: .line(line.text)))
            if let nextSung, nextSung - end >= 5 {
                entries.append(Entry(start: end + 0.6, end: nextSung, item: .interlude))
            }
        }
        self.entries = entries
    }

    /// When the first line starts.
    var firstLineStart: Double? {
        entries.first { if case .line = $0.item { true } else { false } }?.start
    }

    /// When the last line starts.
    var lastLineStart: Double? {
        entries.last { if case .line = $0.item { true } else { false } }?.start
    }

    /// "mm:ss.xx" as seconds; tags like [ar:Artist] aren't times.
    private static func seconds(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    /// How far ahead of the song the lyrics run, in seconds: a line becomes the one being sung a
    /// tenth before its time, so it lights and starts moving up just ahead of the singing
    /// (`animationHeadstart`, read from macOS 27.3's player code, which finds the line at the song's
    /// time plus 0.1). A quarter ran visibly early; none, a moment late.
    static let lead = 0.1

    /// The entry being sung at a moment of the song: the last to have been taken up, at its `from`
    /// or `lead` before it starts, or -1 before the first. A pause shows until the singing starts
    /// again.
    static func current(in entries: [Entry], at position: Double) -> Int {
        entries.lastIndex { taken($0) <= position } ?? -1
    }

    /// The entries being sung at a moment of the song: the last to have been taken up, and those
    /// before it still sung alongside; nil before the first. Only lines are sung together.
    static func sung(in entries: [Entry], at position: Double) -> ClosedRange<Int>? {
        let last = current(in: entries, at: position)
        guard last >= 0 else { return nil }
        guard case .line = entries[last].item else { return last...last }
        var first = last
        while first > 0, let until = entries[first - 1].until, until > position { first -= 1 }
        return first...last
    }

    /// When an entry becomes the one being sung, in the song's time.
    static func taken(_ entry: Entry) -> Double { entry.from ?? entry.start - lead }

    /// How far past a syllable's end Music's soft edge reaches by the time it's sung, as a share
    /// of the edge's width (LyricsX, macOS 27.3): all of it for a row's last syllable, so the row
    /// ends fully lit; half for a word of one or two letters; a quarter for a syllable of one or two
    /// letters with another after it; otherwise 0.12. The rest of a syllable lights as the next is
    /// sung.
    static func reach(_ syllable: Syllable, isLast: Bool, hasNext: Bool) -> Double {
        if isLast { return 1 }
        if (1...2).contains(syllable.wordCharacters) { return 0.5 }
        if hasNext, syllable.characters < 3 { return 0.25 }
        return 0.12
    }

    /// How long Music takes to light the rest of a line as it moves on from it, in seconds
    /// (`lineFinishProgressAnimationDuration`): it starts this long before it takes up the next
    /// line, so every line ends fully lit (LyricsX's `SyncedLyricsManager`, macOS 27.3).
    static let finishing = 0.25

    /// Where the far end of a row's soft edge is, in points from where the row starts, as Music
    /// moves it (LyricsX, macOS 27.3): nowhere before the row's first syllable; as each syllable
    /// starts, on from wherever it is to that syllable's step, at an even pace over the syllable's
    /// own time; at `full` once the row's last syllable has ended. A syllable with no time of its
    /// own is never a step: Music only moves on while a syllable is being sung. From `finish`, as
    /// Music moves on from the line, on to `full` from wherever it is, at an even pace over
    /// `finishing`, however far the singing has got.
    static func sweep(
        _ steps: [Step], full: Double, at time: Double, finish: Double = .infinity, ranOn: RanOn = RanOn()
    ) -> Double {
        // Moving on, the rest lights at an even pace, from wherever the edge was.
        if time > finish {
            let from = sweep(steps, full: full, at: finish, ranOn: ranOn)
            let moved = ranOn.time(time, since: finish)
            return from + (full - from) * min((moved - finish) / finishing, 1)
        }
        guard let first = steps.first, time >= first.start else { return 0 }
        if time >= steps.map(\.end).max() ?? first.end { return full }
        var from = 0.0, to = 0.0, start = 0.0, length = 0.0
        // Each step's own animation, run on through a pause if it started before it.
        func place(at moment: Double) -> Double {
            let moment = ranOn.time(moment, since: start)
            return length > 0 ? from + (to - from) * min(max((moment - start) / length, 0), 1) : to
        }
        for step in steps where step.start <= time && step.end > step.start {
            from = place(at: step.start)
            (to, start, length) = (step.to, step.start, step.end - step.start)
        }
        return place(at: time)
    }

    /// How far up a syllable has risen, 0 to 1, a moment into its singing: Music lifts each one as
    /// it starts, on a spring of mass 1, stiffness 14 and damping 7 (LyricsX, macOS 27.3).
    static func lift(since start: Double) -> Double {
        guard start > 0 else { return 0 }
        let omega = 14.0.squareRoot(), zeta = 7 / (2 * 14.0.squareRoot())
        let damped = omega * (1 - zeta * zeta).squareRoot()
        let fade = exp(-zeta * omega * start)
        return 1 - fade * (cos(damped * start) + zeta * omega / damped * sin(damped * start))
    }

    /// How much Music emphasizes a word held long, 0 for none to 1: a word sung for more than a
    /// second, of fewer than 8 characters, by how far past a second it's held, up to two (LyricsX's
    /// lyrics model, macOS 27.3).
    static func emphasis(start: Double, end: Double, characters: Int) -> Double {
        let length = end - start
        guard length > 1, characters < 8 else { return 0 }
        return min(length, 2) - 1
    }

    /// The words of a line's syllables, as runs of syllables with nothing between them, each the
    /// syllables' indices.
    static func words(_ syllables: [Syllable]) -> [[Int]] {
        var words: [[Int]] = []
        for index in syllables.indices.sorted(by: { syllables[$0].range.lowerBound < syllables[$1].range.lowerBound }) {
            if let last = words.last?.last, syllables[last].range.upperBound == syllables[index].range.lowerBound,
                syllables[last].background == syllables[index].background
            {
                words[words.count - 1].append(index)
            } else {
                words.append([index])
            }
        }
        return words
    }

    /// How far one glyph of an emphasized word has swelled up, and how far it has settled back, each
    /// 0 to 1. Music sets off both as the word starts: the glyphs swell one after another, each
    /// `min(length / glyphs × 0.4, 0.4)` seconds after the one before, on a critically damped spring
    /// as long as the word, up to 3 seconds; and each settles back on the same spring, two glyphs'
    /// share of the word after it swelled. So a word held for long is back at its size well before
    /// it's sung, still risen and glowing (LyricsX's `SyncedLyricsLineLayer`, macOS 27.3).
    static func swell(start: Double, end: Double, glyph: Int, of glyphs: Int, at time: Double) -> (up: Double, back: Double) {
        let length = end - start
        guard length > 0 else { return (0, 0) }
        let share = length / Double(max(glyphs, 1))
        let begin = start + Double(glyph + 1) * min(share * 0.4, 0.4)
        let response = min(length, 3)
        return (settled(time - begin, response: response), settled(time - begin - 2 * share, response: response))
    }

    /// How bright an emphasized word's glow is, 0 to 1. Music turns it up for the whole word at
    /// once as the word starts, on the glyphs' own spring, and turns it down once the word is sung
    /// on a spring of mass 1, stiffness 14 and damping 7 (LyricsX's `SyncedLyricsLineLayer.Word`,
    /// its glow and `deglowAnimator`, macOS 27.3).
    static func glow(start: Double, end: Double, at time: Double) -> Double {
        guard end > start else { return 0 }
        return max(settled(time - start, response: min(end - start, 3)) - lift(since: time - end), 0)
    }

    /// How much of a held word's rise and glow is left this long after its line was let go of: they
    /// go on a critically damped 1.5-second spring (LyricsX, macOS 27.3).
    static func left(since letGo: Double) -> Double { 1 - settled(letGo, response: 1.5) }

    /// How far a critically damped spring has come, 0 to 1, this long after it set off.
    private static func settled(_ elapsed: Double, response: Double) -> Double {
        guard elapsed > 0 else { return 0 }
        let omega = 2 * Double.pi / response
        return 1 - (1 + omega * elapsed) * exp(-omega * elapsed)
    }
}

/// Whether a lyrics record is for the song playing. Another song's lyrics are worse than none, so
/// everything has to agree: the title (leaving out what versions add, like "(Remastered)" or
/// "(feat. …)"), at least one of the artists, and, when the player says how long the song is, the
/// length to within a few seconds. Without an artist nothing matches: a title alone, like
/// "Untitled", could be any song.
enum LyricsMatch {
    /// How far apart the player's and the record's lengths may be, in seconds.
    static let lengthTolerance: Double = 3

    static func matches(
        title: String, artist: String, duration: Double,
        recordTitle: String?, recordArtist: String?, recordDuration: Double?
    ) -> Bool {
        let wantedTitle = core(title), wantedArtists = artists(artist)
        guard !wantedTitle.isEmpty, !wantedArtists.isEmpty,
            let recordTitle, core(recordTitle) == wantedTitle,
            let recordArtist, !artists(recordArtist).isDisjoint(with: wantedArtists)
        else { return false }
        guard duration > 0 else { return true }
        guard let recordDuration else { return false }
        return abs(recordDuration - duration) <= lengthTolerance
    }

    /// The title without what versions add to it: "Song - Remastered 2011" and "Song (feat.
    /// Someone)" are both "song".
    static func core(_ title: String) -> String {
        var plain = title
        if let dash = plain.range(of: " - ") { plain = String(plain[..<dash.lowerBound]) }
        if let bracket = plain.firstIndex(where: { $0 == "(" || $0 == "[" }) { plain = String(plain[..<bracket]) }
        return normalized(plain)
    }

    /// Every artist named, and the whole name too: "A feat. B", "A & B", "A, B", "A x B" and
    /// "A with B" are A and B.
    static func artists(_ text: String) -> Set<String> {
        var parts = [text.lowercased()]
        for separator in [" feat. ", " feat ", " ft. ", " featuring ", " & ", " x ", " with ", ", ", "; ", " / "] {
            parts = parts.flatMap { $0.components(separatedBy: separator) }
        }
        return Set((parts + [text]).map(normalized).filter { !$0.isEmpty })
    }

    /// Lowercased, without accents or punctuation, "and", "&" and "+" all left out: "Don't Stop",
    /// "dont stop" and "Simon & Garfunkel", "Simon and Garfunkel" match.
    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0 != "'" && $0 != "\u{2019}" }
            .map { $0.isLetter || $0.isNumber ? $0 : " " }
            .reduce(into: "") { $0.append($1) }
            .split(separator: " ")
            .filter { $0 != "and" }
            .joined(separator: " ")
    }
}

/// Finds a song's lyrics as it starts, so they're ready the moment they're shown. For Music and
/// Spotify, they're the app's own, read from where the app keeps them (see `AppLyrics`), so the
/// lines and their timing are the app's, and nothing is sent anywhere. For other players, and for a
/// song the app has none for, they're from LRCLIB (lrclib.net), a free, open lyrics database: only the
/// song's title, artist, album and length are sent, and nothing with Lyrics turned off in Settings.
@MainActor
final class LyricsStore: ObservableObject {
    static let shared = LyricsStore()

    /// Holds the made-up song's lyrics, for the welcome tour, and looks nothing up.
    private var isDemo = false

    /// Looks for a song's lyrics in the app playing it (see `AppLyrics.find`).
    typealias AppSearch = @Sendable (_ app: String, _ songID: Int?, _ title: String, _ artist: String, _ duration: Double) async -> Content?
    private let searchApp: AppSearch
    /// Looks for them after that came back with none, until there are some (see `AppLyrics.late`).
    private let searchLate: AppSearch
    /// Looks for a song's lyrics on LRCLIB.
    typealias WebSearch = @Sendable (_ title: String, _ artist: String, _ album: String, _ duration: Double) async -> Content?
    private let searchWeb: WebSearch

    init(
        searchApp: @escaping AppSearch = { await AppLyrics.find(app: $0, songID: $1, title: $2, artist: $3, duration: $4) },
        searchLate: @escaping AppSearch = { await AppLyrics.late(app: $0, songID: $1, title: $2, artist: $3, duration: $4) },
        searchWeb: WebSearch? = nil
    ) {
        self.searchApp = searchApp
        self.searchLate = searchLate
        self.searchWeb = searchWeb ?? { await LyricsStore.find(title: $0, artist: $1, album: $2, duration: $3) }
    }

    convenience init(demo lyrics: TimedLyrics, credits: Credits) {
        self.init(demoContent: .timed(lyrics), credits: credits)
    }

    /// An isolated presentation of any lyric state, without looking up a song or its credits.
    init(demoContent content: Content, credits: Credits = Credits()) {
        searchApp = { _, _, _, _, _ in nil }
        searchLate = { _, _, _, _, _ in nil }
        searchWeb = { _, _, _, _ in nil }
        isDemo = true
        self.content = content
        self.credits = credits
    }

    enum Content: Equatable {
        case none
        case loading
        case timed(TimedLyrics)
        /// Lyrics without times, which can only be read through.
        case plain([String])
        case instrumental
        case unavailable
        /// LRCLIB couldn't be reached, which says nothing of the song; it's asked again in a moment.
        case unreachable

        var hasWords: Bool {
            switch self {
            case .timed, .plain: true
            case .none, .loading, .instrumental, .unavailable, .unreachable: false
            }
        }
    }

    /// Who wrote the song, shown after the last line.
    struct Credits: Equatable {
        var writers: String?
    }

    @Published private(set) var content = Content.none
    @Published private(set) var credits = Credits()
    private var track = ""
    private var composer = ""
    /// The lyrics the user's library has for the song.
    private var own: Content?
    private var cache: [String: Content] = [:]
    private var creditsCache: [String: Credits] = [:]
    private var task: Task<Void, Never>?
    private var creditsTask: Task<Void, Never>?
    /// A song LRCLIB didn't answer for, and when to ask again: every report of it would otherwise.
    private var unanswered: (track: String, retry: Date)?
    private static let retryAfter: TimeInterval = 20

    /// `composer` is who the playing app says wrote the song (Music says); otherwise Apple Music's
    /// page for the song is asked. `songID` is the song's id in Apple's catalog, which Music gives.
    /// Nothing is looked up without an artist: a title alone, like "Untitled", could be any song.
    ///
    /// `saved` is what the user's library has for the song, which comes before Apple's: Music shows
    /// those and doesn't even ask Apple for a song that has them (its cache on macOS 27.3, 2026-12-15:
    /// every song on an album asked about but the one with lyrics of the user's own). The user can
    /// write them, and change the composer, while the song plays.
    func load(title: String, artist: String, album: String, duration: Double, composer: String, app: String?, songID: Int? = nil, saved: String = "") {
        guard !isDemo else { return }
        let fromApp = AppLyrics.reads(app)
        // Versions of a song differ in length, and in timing: each is its own, and so is each app's.
        let track = [title, artist, String(Int(duration.rounded())), fromApp ? app ?? "" : ""].joined(separator: "\u{1F}")
        let due = unanswered.map { $0.track == track && Date.now >= $0.retry } ?? false
        let own = MusicLyrics.content(saved: saved)
        let isNew = track != self.track
        let identifiable = !title.isEmpty && !artist.isEmpty
        self.track = track
        if isNew || composer != self.composer {
            self.composer = composer
            loadCredits(title: title, artist: artist, album: album, composer: composer, identifiable: identifiable)
        }
        guard isNew || due || own != self.own else { return }
        self.own = own
        unanswered = nil
        task?.cancel()
        if let own {
            content = own
            return
        }
        guard identifiable else {
            content = title.isEmpty ? .none : .unavailable
            return
        }
        if let cached = cache[track] {
            content = cached
            return
        }
        // Asked again, what's showing stays until there's an answer.
        if !due { content = .loading }
        if fromApp, let app {
            task = Task {
                var found = await searchApp(app, songID, title, artist, duration)
                guard !Task.isCancelled, self.track == track else { return }
                guard found == nil || found == .unavailable else { return keep(found, for: track) }
                // LRCLIB's stand in where the app has none for the song, or none that can be read here:
                // Music shows a song's words from memory once it has fetched them, and lets go of the
                // copy on disk within hours (2026-12-20: none kept for a song it was showing them for),
                // and Spotify has none for songs LRCLIB has timed (2026-12-22, the user's).
                let standIn = await searchWeb(title, artist, album, duration)
                guard !Task.isCancelled, self.track == track else { return }
                content = standIn ?? .unavailable
                if standIn == nil { unanswered = (track, .now + Self.retryAfter) }
                // The app may still fetch its own, as when its own lyrics are opened, so they're looked
                // for until it does or the song changes, rather than only when the song is next
                // reported; unless it has said there are none.
                if found == nil {
                    found = await searchLate(app, songID, title, artist, duration)
                    guard !Task.isCancelled, self.track == track else { return }
                    guard found == .unavailable else { return keep(found, for: track) }
                }
                if let standIn { cache[track] = standIn }
            }
            return
        }
        task = Task {
            let found = await Self.find(title: title, artist: artist, album: album, duration: duration)
            guard !Task.isCancelled, self.track == track else { return }
            content = found ?? .unreachable
            // A song with no lyrics isn't asked about again; one LRCLIB was too busy to answer is,
            // after a moment.
            if let found { cache[track] = found } else { unanswered = (track, .now + Self.retryAfter) }
        }
    }

    /// The app's own, shown from now on whenever the song plays.
    private func keep(_ found: Content?, for track: String) {
        guard let found else { return }
        content = found
        cache[track] = found
    }

    /// A picture's song: the words Music keeps for it, timed by the word as Music sings them, once
    /// it's played the song here, from then on (the user, 2026-12-20); LRCLIB's otherwise, as `load` finds them.
    /// Music itself is never asked: only what it has kept is read, and kept here.
    func loadPictured(title: String, artist: String, album: String, duration: Double) async {
        load(title: title, artist: artist, album: album, duration: duration, composer: "", app: nil)
        let track = self.track
        let kept = await Task.detached(priority: .utility) { MusicLyrics.pictured(title: title, artist: artist, duration: duration, keptIn: FeaturedSong.kept) }.value
        guard !Task.isCancelled, self.track == track, case .timed = kept, let kept else { return }
        task?.cancel()
        unanswered = nil
        cache[track] = kept
        content = kept
    }

    private func loadCredits(title: String, artist: String, album: String, composer: String, identifiable: Bool) {
        let track = track
        creditsTask?.cancel()
        if !composer.isEmpty {
            credits = Credits(writers: composer)
        } else if let cached = creditsCache[track] {
            credits = cached
        } else {
            credits = Credits()
            guard identifiable else { return }
            creditsTask = Task {
                let writers = await MotionArtworkStore.songwriters(title: title, artist: artist, album: album)
                guard !Task.isCancelled, self.track == track else { return }
                let found = Credits(writers: writers)
                creditsCache[track] = found
                credits = found
            }
        }
    }

    private struct Record: Decodable {
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    /// LRCLIB's search: by title and artist, then without extras in the title like
    /// "- Remastered 2011" or "(feat. …)", then by both as words, with only the first artist. Its
    /// exact lookup isn't used: when no record has the album and length the player gives, which is
    /// often, it looks elsewhere and is usually too busy to answer. nil if LRCLIB couldn't be reached.
    nonisolated private static func find(title: String, artist: String, album: String, duration: Double) async -> Content? {
        let plain = simplified(title) ?? title
        var queries = [["track_name": title, "artist_name": artist]]
        if plain != title { queries.append(["track_name": plain, "artist_name": artist]) }
        queries.append(["q": [firstArtist(artist), plain].filter { !$0.isEmpty }.joined(separator: " ")])
        let answer = await firstAnswer(
            queries.map { query in
                { @Sendable in
                    guard let results: [Record]? = await request("search", query) else { return .unreachable }
                    return best(of: results ?? [], title: title, artist: artist, album: album, duration: duration).map(Answer.found) ?? .nothing
                }
            }, patience: patience)
        switch answer {
        case .found(let content): return content
        case .nothing: return .unavailable
        case .unreachable: return nil
        }
    }

    /// What one way of asking came back with.
    enum Answer: Sendable {
        case unreachable, nothing
        case found(Content)
    }

    /// How long a song's lyrics are looked for, in seconds, however slow LRCLIB is.
    private static let patience = 8.0

    /// Asks every way at once, so one slow answer holds up nothing, and takes the first in order that
    /// finds something, once those before it have come back with nothing. After `patience`, what's
    /// been found so far, or nothing.
    nonisolated static func firstAnswer(_ asks: [@Sendable () async -> Answer], patience: Double) async -> Answer {
        await withTaskGroup(of: (index: Int, answer: Answer)?.self) { group in
            for (index, ask) in asks.enumerated() {
                group.addTask { (index, await ask()) }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(patience))
                return nil
            }
            var answers = [Answer?](repeating: nil, count: asks.count)
            defer { group.cancelAll() }
            for await reply in group {
                guard let reply else { break }
                answers[reply.index] = reply.answer
                for answer in answers {
                    guard let answer else { break }
                    if case .found = answer { return answer }
                }
                if !answers.contains(where: { $0 == nil }) { break }
            }
            for case .found(let content)? in answers { return .found(content) }
            let reached = answers.contains { if case .nothing? = $0 { true } else { false } }
            return reached ? .nothing : .unreachable
        }
    }

    /// Only records for this very song count (see `LyricsMatch`): never another song's lyrics, even
    /// if that means none. Of those, timed lyrics from the same album first, then any timed, then
    /// untimed; each closest in length first, since other versions of a song are timed differently.
    nonisolated private static func best(of records: [Record], title: String, artist: String, album: String, duration: Double) -> Content? {
        let matching =
            records
            .filter {
                LyricsMatch.matches(
                    title: title, artist: artist, duration: duration,
                    recordTitle: $0.trackName, recordArtist: $0.artistName, recordDuration: $0.duration)
            }
            .sorted { abs(($0.duration ?? 0) - duration) < abs(($1.duration ?? 0) - duration) }
        let sameAlbum = album.isEmpty ? [] : matching.filter { LyricsMatch.normalized($0.albumName ?? "") == LyricsMatch.normalized(album) }
        let timed = { (records: [Record]) in records.filter { $0.syncedLyrics?.isEmpty == false } }
        let ranked = timed(sameAlbum) + timed(matching) + matching
        return ranked.lazy.compactMap { content(of: $0, duration: duration) }.first
    }

    nonisolated private static func content(of record: Record, duration: Double) -> Content? {
        if record.instrumental == true { return .instrumental }
        if let synced = record.syncedLyrics, let lyrics = TimedLyrics(lrc: synced, duration: duration) {
            // Lines timed after the song ends belong to a longer version of it.
            guard duration <= 0 || (lyrics.lastLineStart ?? 0) <= duration + 2 else { return nil }
            return .timed(lyrics)
        }
        if let plain = record.plainLyrics, !plain.isEmpty { return .plain(plain.components(separatedBy: .newlines)) }
        return nil
    }

    /// "Song - Remastered 2011" or "Song (feat. Someone)" as "Song".
    nonisolated private static func simplified(_ title: String) -> String? {
        var plain = title
        if let dash = plain.range(of: " - ") { plain = String(plain[..<dash.lowerBound]) }
        if let bracket = plain.firstIndex(where: { $0 == "(" || $0 == "[" }) { plain = String(plain[..<bracket]) }
        plain = plain.trimmingCharacters(in: .whitespaces)
        return plain.isEmpty ? nil : plain
    }

    /// "Artist feat. Other", "Artist & Other" or "Artist, Other" as "Artist".
    nonisolated private static func firstArtist(_ artist: String) -> String {
        var first = artist
        for separator in [" feat. ", " ft. ", " featuring ", " & ", " x ", ", "] {
            if let range = first.range(of: separator, options: .caseInsensitive) { first = String(first[..<range.lowerBound]) }
        }
        return first.trimmingCharacters(in: .whitespaces)
    }

    /// The decoded reply; .some(nil) when LRCLIB has nothing; nil when it couldn't be reached. It's
    /// often briefly too busy to answer, so a request is tried a few times before giving up.
    nonisolated private static func request<T: Decodable>(_ endpoint: String, _ query: [String: String]) async -> T?? {
        var components = URLComponents(string: "https://lrclib.net/api/" + endpoint)!
        components.queryItems = query.filter { !$0.value.isEmpty }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 5)
        // LRCLIB asks apps to say who they are.
        request.setValue("Glance for macOS", forHTTPHeaderField: "User-Agent")
        for wait in [0, 0.6, 1.5] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return nil }
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                let status = (response as? HTTPURLResponse)?.statusCode
            else { continue }
            if status == 404 { return .some(nil) }
            // Busy, or limiting how often it's asked: worth another try. Anything else isn't.
            guard status == 200 else { if status == 429 || status >= 500 { continue } else { return nil } }
            return .some(try? JSONDecoder().decode(T.self, from: data))
        }
        return nil
    }
}

/// Scrolling through the lyrics by hand, with the pointer over their side of the open notch (the
/// user, 2026-12-10): the notch hands each scroll here rather than closing or changing songs.
/// Lines follow the fingers as anything scrolled on the Mac does, natural scrolling or not. Lyrics
/// timed by the line go back to the line being sung a few seconds after the last scroll; lyrics
/// without times stay where they're left until the song changes.
@MainActor @Observable
final class LyricsScroll {
    /// How far the lines are moved down from where they'd be, in points: toward the start of the
    /// song as it grows.
    private(set) var offset: CGFloat = 0
    /// How far they can be moved each way, as the lyrics are laid out.
    var limits: ClosedRange<CGFloat> = 0...0
    /// Whether they go back to the line being sung once left alone.
    var returns = false
    private(set) var moved = Date.distantPast
    /// When this scroll began, having been left alone before it.
    private var began = Date.distantPast

    /// Left alone this long, timed lines start back to the line being sung, and are back after
    /// `settling`, on a critically damped spring.
    static let rest = 3.0
    static let back = 0.5
    static let settling = 1.2

    /// A scroll, in the points it moves things by: a mouse's wheel moves a line or so a notch.
    func move(by delta: CGFloat, precise: Bool = true, at now: Date = .now) {
        if !holds(at: now) {
            // Taken up again on their way back, they go on from there.
            if returns { offset = shown(at: now) }
            began = now
        }
        offset = min(max(offset + delta * (precise ? 1 : 16), limits.lowerBound), limits.upperBound)
        moved = now
    }

    /// Where the lines are moved to at a moment: timed lines, on their way back once left alone.
    func shown(at now: Date) -> CGFloat {
        let since = now.timeIntervalSince(moved) - Self.rest
        guard returns, since > 0 else { return min(max(offset, limits.lowerBound), limits.upperBound) }
        guard since < Self.settling else { return 0 }
        let omega = 2 * Double.pi / Self.back
        return offset * (1 + omega * since) * exp(-omega * since)
    }

    /// Whether the lines are where the fingers left them: the song moving on doesn't move them, as
    /// Music's don't while they're scrolled through, until they're left alone.
    func holds(at now: Date) -> Bool { now.timeIntervalSince(moved) < Self.rest }

    /// How much of their blur the lines keep, 1 to 0. Scrolled through, they're all sharp, to be
    /// read: Music takes the blur off every line as the scroll begins, and puts it back as it goes
    /// back to the line being sung (LyricsX, macOS 27.3).
    func softness(at now: Date) -> Double {
        guard returns else { return 1 }
        let left = now.timeIntervalSince(moved) - Self.rest
        return left >= 0 ? LyricsMotion.blurring(left) : 1 - LyricsMotion.blurring(now.timeIntervalSince(began))
    }

    /// Back to the line being sung at once, as a line is clicked.
    func letGo(at now: Date = .now) {
        if holds(at: now) { moved = now.addingTimeInterval(-Self.rest) }
    }

    func reset() {
        offset = 0
        moved = .distantPast
    }
}

extension EnvironmentValues {
    @Entry var lyricsScroll: LyricsScroll? = nil
}

/// The lyrics beside the player, in Apple Music's style: large bold lines, the one being sung lit,
/// the others dimmed and softly blurred, and the lines gliding up one after another as the song
/// moves on. Click a line to jump to it.
struct LyricsView: View {
    @EnvironmentObject private var nowPlaying: NowPlaying
    @ObservedObject var store: LyricsStore
    /// Never build lyric rows in hidden players or decorative choice pictures. Once opened,
    /// retain them so closing and quickly reopening keeps their measured heights and motion.
    @State private var built = false

    /// Kept below the camera and above the notch's bottom edge. The lines fade away through the one
    /// at the top, rather than over the line being sung.
    static let gap: CGFloat = 12
    /// How far the lines are in from the player's side.
    nonisolated static let inset: CGFloat = 12
    @Environment(\.lyricsScroll) private var scroll

    let isVisible: Bool
    /// Where the line being sung is centered, from this view's top: level with the notch's middle.
    let middle: CGFloat

    var body: some View {
        let request = isVisible ? [nowPlaying.title, nowPlaying.artist] : []
        // Apple Music marks a break in the singing with its dots; every other player, with a note.
        let notes = nowPlaying.appBundleID != PlayerScripting.music
        GeometryReader { proxy in
            Group {
                if isVisible || built {
                    switch store.content {
                    case .timed(let lyrics):
                        TimedLyricsView(
                            lyrics: lyrics, credits: store.credits, isVisible: isVisible, width: proxy.size.width,
                            height: proxy.size.height, anchor: middle, notes: notes
                        )
                        // Each song's own: the heights it keeps of its lines aren't the next song's.
                        .id(lyrics)
                    case .plain(let lines):
                        PlainLyricsView(lines: lines, credits: store.credits, isVisible: isVisible)
                    case .loading where notes:
                        LoadingDots(breathing: isVisible, note: true)
                            .position(x: proxy.size.width / 2, y: middle)
                    case .loading:
                        LoadingDots(breathing: isVisible)
                            .position(x: proxy.size.width / 2, y: middle)
                    case .instrumental, .unavailable:
                        message(String(localized: "No Lyrics Available"))
                            .position(x: proxy.size.width / 2, y: middle)
                    case .unreachable:
                        message(String(localized: "Lyrics can't be reached right now"))
                            .position(x: proxy.size.width / 2, y: middle)
                    case .none:
                        Color.clear
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        // A little apart from the player, the padding in from the notch's edge.
        .padding(.leading, Self.inset)
        .padding(.trailing, PlayerLayout.padding)
        .onChange(of: request, initial: true) {
            if isVisible {
                built = true
                nowPlaying.loadLyrics()
            }
        }
        // Scrolled through, they're where they were left until the song changes.
        .onChange(of: [nowPlaying.title, nowPlaying.artist]) { scroll?.reset() }
        .allowsHitTesting(isVisible)
        .accessibilityHidden(true, isEnabled: !isVisible)
    }

    /// Centered where the line being sung would be.
    private func message(_ text: String) -> some View {
        Text(text)
            .font(LyricsStyle.font)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension NowPlaying {
    /// A picture's song loads its own, once its length is known: asked for sooner, with the
    /// wrong length, the words wouldn't match it.
    func loadLyrics() {
        guard !isDemo else { return }
        let song = catalogSong
        lyricsStore.load(
            title: song.title, artist: song.artist, album: song.album, duration: song.duration,
            composer: composer, app: appBundleID, songID: songID, saved: savedLyrics)
    }
}

private enum LyricsStyle {
    static let size = NotchType.lyricSize
    static let font = NotchType.lyric
    /// A 100-pixel gap between entries at the recording's 72-pixel cap height. The renderer fits
    /// its font to the column, so use the visible ink rather than its nominal point size.
    static let spacing: CGFloat = capHeight * 100 / 72
    /// How bright lines are that aren't being sung.
    static let dim = 0.4

    /// The same recorded line sharp and softened: the next three lines fit Gaussian radii of
    /// 3.4, 5.4 and 7.4 pixels at a 72-pixel cap height; the previous line fits 5.4 pixels.
    /// Scale the radii by the type's ink, so the smaller lyrics keep that softness.
    private static let capHeight = NSFont.systemFont(ofSize: size, weight: .bold).capHeight

    /// Music's steps (LyricsX, macOS 27.3): those being sung sharp, each line after them softer than
    /// the one before, up to the third, and every line before them as soft as the second.
    static func blur(_ index: Int, sung: ClosedRange<Int>) -> CGFloat {
        guard !sung.contains(index) else { return 0 }
        let step = index > sung.upperBound ? min(index - sung.upperBound, 3) : 2
        return (1.4 + 2 * CGFloat(step)) * capHeight / 72
    }

    /// Lines not being sung are a touch smaller, as Apple Music's (LyricsX's `deselectedTransform`,
    /// read from Music on macOS 27.3).
    static let unsungScale: CGFloat = 0.98
    /// How far down the lines are still clear to read, as a share of the height: below, they fade.
    static let clear: CGFloat = 0.82
    /// Lines fade in and out softly at the top and bottom edges: at the top through the gap above
    /// them, so a long line being sung, which reaches right up to that edge, stays whole, and at the
    /// bottom from `fade` down, as a share of the height (see `LyricsFit`). It stays open past the
    /// sides, so a blurred letter's soft edge is never cut off.
    static func edges(fadingBottom: Bool, from fade: CGFloat = LyricsFit.fade) -> some View {
        let steps = (0...12).map { i -> (t: CGFloat, eased: CGFloat) in
            let t = CGFloat(i) / 12
            return (t, t * t * (3 - 2 * t))
        }
        return VStack(spacing: 0) {
            LinearGradient(
                stops: steps.map { .init(color: .black.opacity($0.eased), location: $0.t) },
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: LyricsView.gap)
            LinearGradient(
                stops: steps.map { .init(color: .black.opacity(fadingBottom ? 1 - $0.eased : 1), location: fade + (1 - fade) * $0.t) },
                startPoint: .top, endPoint: .bottom)
        }
        .padding(.top, -LyricsView.gap)
        .padding(.horizontal, -16)
    }

    /// Each line below the one being sung sets off this long after the one above it (`lineDelay`);
    /// going back through the song, each line above the last that shows, this long after the one
    /// below it.
    static let lineDelay = 0.05
    static let lineDelayBack = 0.025

    /// Background vocals, under the line being sung. Music sets them in the title 2 size, 17 points
    /// to its lyrics' 26 (`backgroundVocalsFont`), 15 points under the line
    /// (`backgroundVocalsTopSpacing`; LyricsX, macOS 27.3). In the notch's small type that read too
    /// small and too far from the line, so they're 20 to 26 and 5 points under, as much for the
    /// notch's type.
    static let backingSize = size * 20 / 26
    static let backingFont = Font.system(size: backingSize, weight: .bold)
    static let backingGap = 5 * size / 26
    /// While their line isn't sung, they're gone, at 90 percent of their size
    /// (`backgroundVocalsDeselectedTransform`).
    static let backingHidden: CGFloat = 0.9
}

/// How a long line gets in whole while it's sung, its background vocals with it, in the room the
/// lyrics have: it goes as high as it can, the fade at the bottom keeps off it, and only then is it
/// made smaller, on the spring the lines move on (the user, 2026-12-16: "i dont want to expand the
/// notch maybe reducing the size with a nice flex like feel"). Its words stay in the rows they were
/// in, unless that takes it too far down: much smaller, its rows would end well short of the side, so
/// it's set from the start in the fewer, longer rows that fill it at its size, and keeps that size
/// (the user, 2026-12-16, of a line seven rows long).
enum LyricsFit {
    /// Where the lines start to fade at the bottom, as a share of the height.
    static let fade: CGFloat = 0.75
    /// How far down a line being sung can go, with the fade kept off it.
    static let bottom: CGFloat = 0.97
    /// Never smaller than this, about the Mac's own text size: what's longer still fades out at the
    /// bottom.
    static let smallest: CGFloat = 0.6
    /// As small as a line shrinks with its rows as they were; any more and it's set in longer ones.
    static let shrinks: CGFloat = 0.85

    /// How many times as wide as the column the lines sung together are set, to be drawn that much
    /// smaller and fill it: 1 for those that fit, or shrink only a little. `needed` is how tall they
    /// are, set that wide, at full size.
    static func spread(in height: CGFloat, needed: (CGFloat) -> CGFloat) -> CGFloat {
        guard scale(of: [needed(1)], gap: 0, in: height) < shrinks else { return 1 }
        let sizes = stride(from: CGFloat(1), to: smallest, by: -0.01)
        return 1 / (sizes.first { needed(1 / $0) * $0 <= height * bottom } ?? smallest)
    }

    /// The lines set wider than the column, and how many times as wide: as much as they need with
    /// any they're sung alongside at some point, so their words never change rows. `whole` is how
    /// tall a line is with its background vocals, set that wide, at full size.
    static func spreads(of entries: [TimedLyrics.Entry], in height: CGFloat, whole: (Int, CGFloat) -> CGFloat) -> [Int: CGFloat] {
        var spreads: [Int: CGFloat] = [:]
        for entry in entries {
            guard case .line = entry.item, let sung = TimedLyrics.sung(in: entries, at: TimedLyrics.taken(entry)) else { continue }
            let spread = spread(in: height) { spread in
                sung.reduce(LyricsStyle.spacing * CGFloat(sung.count - 1)) { $0 + whole($1, spread) }
            }
            guard spread > 1 else { continue }
            for k in sung { spreads[k] = max(spreads[k] ?? 1, spread) }
        }
        return spreads
    }

    /// How large the lines being sung are, 1 at full size, by their heights and the gap between them,
    /// which goes with them.
    static func scale(of lines: [CGFloat], gap: CGFloat, in height: CGFloat) -> CGFloat {
        let room = height * bottom, needed = lines.reduce(0, +) + gap * CGFloat(max(lines.count - 1, 0))
        guard needed > room, needed > 0 else { return 1 }
        return max(room / needed, smallest)
    }

    /// Where the fade starts with the lines being sung ending at `end`.
    static func fade(under end: CGFloat, in height: CGFloat) -> CGFloat {
        guard height > 0, end <= height * bottom + 0.5 else { return fade }
        return max(end / height, fade)
    }
}

/// Where each line is, and how lit, as the lines move on from one being sung to the next: worked
/// out every frame from the time since each began to change, as Apple Music moves its line layers,
/// on its line-change spring (LyricsX's `lineChangeSpringTimingParametersValues`: mass 1, stiffness
/// 100, damping 18), or for lyrics timed by the word, the one it picks by the gap before the line.
/// Left to SwiftUI's own spring inside the lyrics' every-frame timeline, the lines jumped in an
/// eighth of a second instead (filmed 2026-11-30). Not observed: it's changed while the view is
/// being drawn, and only read there.
final class LyricsMotion {
    /// A value moving to another on a spring, from where it was and how fast it was going.
    struct Glide {
        var to: CGFloat
        var from: CGFloat
        var velocity: CGFloat = 0
        var start: Date
        var delay: Double = 0
        var spring = TimedLyrics.Spring.lineChange

        func value(at now: Date) -> (place: CGFloat, velocity: CGFloat) {
            let t = now.timeIntervalSince(start) - delay
            guard t > 0 else { return (from, delay > 0 ? 0 : velocity) }
            let omega = 2 * .pi / spring.response, zeta = min(spring.ratio, 1)
            let a = Double(from - to), fade = exp(-zeta * omega * t)
            // Damped just enough not to swing back.
            guard zeta < 1 else {
                let b = Double(velocity) + omega * a
                return (CGFloat(Double(to) + (a + b * t) * fade), CGFloat((Double(velocity) - omega * b * t) * fade))
            }
            let damped = omega * (1 - zeta * zeta).squareRoot()
            let b = (Double(velocity) + zeta * omega * a) / damped
            let (cosine, sine) = (cos(damped * t), sin(damped * t))
            let place = Double(to) + fade * (a * cosine + b * sine)
            let speed = fade * ((b * damped - zeta * omega * a) * cosine - (a * damped + zeta * omega * b) * sine)
            return (CGFloat(place), CGFloat(speed))
        }
    }

    /// A value moving to another over a fixed time, along a curve.
    struct Fade {
        var to: Double
        var from: Double
        var start: Date
        var duration: Double
        var curve: UnitCurve

        func value(at now: Date) -> Double {
            let t = now.timeIntervalSince(start) / duration
            return t >= 1 ? to : from + (to - from) * curve.value(at: max(t, 0))
        }
    }

    /// How Music sharpens and softens a line, and how it grows and shrinks one as it's taken up and
    /// left (LyricsX, macOS 27.3). A line lights and dims on the line-change spring.
    static let blurs = (duration: 0.12, curve: UnitCurve.bezier(startControlPoint: .init(x: 0.33, y: 0), endControlPoint: .init(x: 0.2, y: 0.1)))
    static let grows = (duration: 0.28, curve: UnitCurve.bezier(startControlPoint: .init(x: 0.17, y: 0), endControlPoint: .init(x: 0.83, y: 1)))

    /// How far a change of blur has come, 0 to 1, this long after it began.
    static func blurring(_ elapsed: Double) -> Double {
        elapsed >= blurs.duration ? 1 : blurs.curve.value(at: max(elapsed / blurs.duration, 0))
    }

    private var places: [Int: Glide] = [:]
    private var lights: [Int: Glide] = [:]
    private var sizes: [Int: Fade] = [:]
    private var blurs: [Int: Fade] = [:]
    private var backings: [Int: Glide] = [:]
    private var fits: [Int: Glide] = [:]
    private var fade: Glide?
    /// How many times as wide as the column each line is set (see `LyricsFit.spread`), worked out
    /// once for the column's size.
    private var spreads: (size: CGSize, of: [Int: CGFloat])?
    func spreads(in size: CGSize, _ worked: () -> [Int: CGFloat]) -> [Int: CGFloat] {
        if let spreads, spreads.size == size { return spreads.of }
        let of = worked()
        spreads = (size, of)
        return of
    }
    /// How tall each text is at each size, kept as it's asked for every frame.
    private var measured: [Measured: CGFloat] = [:]
    private struct Measured: Hashable {
        let text: String
        let width: CGFloat
        let size: CGFloat
    }
    /// The song's pauses, which what was under way runs on through.
    var pauses = TimedLyrics.Pauses()
    private var sung: ClosedRange<Int>?
    private var focus: Int?
    private var held: Int?

    /// The entry the lines are placed around: `focus`, the first being sung, or while they're
    /// scrolled through by hand, the one they were placed around as that began.
    func settle(on focus: Int, holding: Bool) -> Int {
        held = holding ? held ?? self.focus ?? focus : nil
        return held ?? focus
    }

    /// Sets each line off for where it's to be now, when that's changed, on `spring`: the one that
    /// was being sung and those above it at once, and each below it a moment after the one above,
    /// as filmed in Apple Music (2026-11-30: 0, 51, 120 and 177 ms). Going back, the last that shows,
    /// above `bottom`, sets off first, and each above it a moment after. `sung` are those being sung,
    /// lit, and `focus` the one the lines are placed around. Those being sung go to `fit` of their
    /// size, the others to their size in `rest`, 1 without one, and the fade at the bottom to where
    /// it's to start (see `LyricsFit`).
    func follow(
        sung: ClosedRange<Int>?, focus: Int, targets: [Int: CGFloat], spring: TimedLyrics.Spring = .lineChange,
        bottom: CGFloat = .infinity, fit: CGFloat = 1, rest: [Int: CGFloat] = [:], fade: CGFloat = LyricsFit.fade, still: Bool,
        at now: Date
    ) {
        let moved = sung != self.sung || focus != self.focus
        let leaving = self.focus ?? focus
        self.sung = sung
        self.focus = focus
        let last = focus < leaving ? targets.filter { $0.value < bottom }.keys.max() ?? focus : focus
        func delay(_ index: Int) -> Double {
            guard moved, !still else { return 0 }
            return focus < leaving
                ? Double(max(last - 1 - index, 0)) * LyricsStyle.lineDelayBack : Double(max(index - leaving, 0)) * LyricsStyle.lineDelay
        }
        for (index, target) in targets {
            guard let glide = places[index], glide.to != target else { continue }
            let (place, velocity) = still ? (target, 0) : glide.value(at: now)
            let delay = delay(index)
            places[index] = Glide(to: target, from: place, velocity: delay > 0 ? 0 : velocity, start: now, delay: delay, spring: spring)
        }
        // Coming into the range, a line moves along with its nearest neighbor already there.
        let known = places.filter { targets[$0.key] != nil }
        for (index, target) in targets where places[index] == nil {
            let neighbor = known.keys.min { abs($0 - index) < abs($1 - index) }
            let shift = neighbor.flatMap { k in known[k].map { $0.value(at: now).place - $0.to } } ?? 0
            places[index] = Glide(to: target, from: still ? target : target + shift, start: now, delay: delay(index), spring: spring)
        }
        for index in places.keys where targets[index] == nil { places[index] = nil }
        func glide(_ glide: Glide?, to target: CGFloat) -> Glide {
            if let glide, glide.to == target { return glide }
            let (value, velocity) = glide?.value(at: now) ?? (target, 0)
            return Glide(to: target, from: still ? target : value, velocity: still ? 0 : velocity, start: now, spring: spring)
        }
        self.fade = glide(self.fade, to: fade)
        // Before the song reaches any, the first is as sharp as one being sung, though not lit.
        let sharp = sung ?? focus...focus
        for index in targets.keys {
            let isSung = sung?.contains(index) == true
            let on: CGFloat = isSung ? 1 : 0
            fits[index] = glide(fits[index], to: isSung ? fit : rest[index] ?? 1)
            // A line's background vocals come as it's taken up and go as it's left, each on its spring.
            if backings[index]?.to != on {
                let (value, velocity) = backings[index]?.value(at: now) ?? (on, 0)
                backings[index] = Glide(
                    to: on, from: still ? on : value, velocity: still ? 0 : velocity, start: now, spring: isSung ? .backingIn : .backingOut)
            }
            if lights[index]?.to != on {
                let (value, velocity) = lights[index]?.value(at: now) ?? (on, 0)
                lights[index] = Glide(to: on, from: still ? on : value, velocity: still ? 0 : velocity, start: now)
            }
            if sizes[index]?.to != Double(on) {
                let from = sizes[index]?.value(at: now) ?? Double(on)
                sizes[index] = Fade(to: Double(on), from: still ? Double(on) : from, start: now, duration: Self.grows.duration, curve: Self.grows.curve)
            }
            let blur = Double(LyricsStyle.blur(index, sung: sharp))
            if blurs[index]?.to != blur {
                let from = blurs[index]?.value(at: now) ?? blur
                blurs[index] = Fade(to: blur, from: still ? blur : from, start: now, duration: Self.blurs.duration, curve: Self.blurs.curve)
            }
        }
        for index in lights.keys where targets[index] == nil {
            lights[index] = nil
            sizes[index] = nil
            blurs[index] = nil
            backings[index] = nil
            fits[index] = nil
        }
    }

    func place(_ index: Int, at now: Date) -> CGFloat? { places[index]?.value(at: now).place }
    /// 1 while it's sung, 0 when it isn't, and between as it changes, exactly once it's settled.
    func light(_ index: Int, at now: Date) -> Double {
        guard let light = lights[index] else { return 0 }
        guard now.timeIntervalSince(light.start) < 1 else { return Double(light.to) }
        return Double(min(max(light.value(at: now).place, 0), 1))
    }
    /// The song's pauses and moves, for what's in a line.
    func ranOn(_ index: Int) -> TimedLyrics.RanOn { pauses.ranOn.takenUp(at: lights[index]?.start ?? .distantPast) }
    /// How long ago it was let go of, in seconds; nil while it's sung.
    func letGo(_ index: Int, at now: Date) -> Double? {
        guard let light = lights[index], light.to == 0 else { return nil }
        return now.timeIntervalSince(light.start)
    }
    /// 1 at full size, while it's sung, and 0 at the size of the others.
    func size(_ index: Int, at now: Date) -> Double { sizes[index]?.value(at: now) ?? 0 }
    /// How soft it is, as a blur's radius.
    func blur(_ index: Int, at now: Date) -> CGFloat { CGFloat(blurs[index]?.value(at: now) ?? 0) }
    /// How far a line's background vocals have come, 1 while it's sung, 0 when it isn't: on a
    /// spring, so a little past 1 as they come.
    func backing(_ index: Int, at now: Date) -> CGFloat { backings[index]?.value(at: now).place ?? 0 }
    /// How large it is, 1 unless it's too long to get in whole as it's sung.
    func fit(_ index: Int, at now: Date) -> CGFloat { fits[index]?.value(at: now).place ?? 1 }
    /// Where the lines start to fade at the bottom, as a share of the height.
    func fade(at now: Date) -> CGFloat { min(max(fade?.value(at: now).place ?? LyricsFit.fade, LyricsFit.fade), LyricsFit.bottom) }

    func height(of text: String, width: CGFloat, size: CGFloat) -> CGFloat {
        let key = Measured(text: text, width: width, size: size)
        if let height = measured[key] { return height }
        let height = ceil(
            (text as NSString).boundingRect(
                with: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold)]
            ).height)
        measured[key] = height
        return height
    }
}

private struct TimedLyricsView: View {
    @EnvironmentObject private var nowPlaying: NowPlaying
    let lyrics: TimedLyrics
    let credits: LyricsStore.Credits
    let isVisible: Bool
    let width: CGFloat
    let height: CGFloat
    /// Where the line being sung is centered, from the top.
    let anchor: CGFloat
    /// Breaks in the singing show as a line with a note rather than as dots.
    let notes: Bool
    @State private var heights: [Int: CGFloat] = [:]
    /// With Reduce Motion on, the lines don't glide up: the next ones fade in where they rest.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playerKeys) private var keys
    /// The line the keyboard moved to, until it's reached or the ring goes elsewhere.
    @State private var chosen: Int?
    @State private var motion = LyricsMotion()
    /// How much of the soft edge that lights the words shows over this song's cover in Music.
    @State private var edgeShown = SungLine.edgeShown(over: 0.5)
    @Environment(\.lyricsScroll) private var scroll

    /// The lines, then who wrote the song a moment after the last one has been sung. Without
    /// writers, the last line stays.
    private var entries: [TimedLyrics.Entry] {
        guard credits.writers != nil else { return lyrics.entries }
        let end = (lyrics.entries.last?.end ?? 0) + 1.5
        return lyrics.entries + [TimedLyrics.Entry(start: end, end: .infinity, item: .credits)]
    }

    var body: some View {
        TimelineView(.animation(paused: !isVisible)) { context in
            let position = nowPlaying.position(at: context.date)
            let time = position + TimedLyrics.lead
            let sung = TimedLyrics.sung(in: entries, at: position)
            let now = context.date
            // Scrolled through by hand, the lines move with the fingers, and those scrolled to are
            // built as they come. The song moving on doesn't move them until they're left alone.
            let focus = motion.settle(on: focus(sung), holding: scroll?.holds(at: now) ?? false)
            let browse = scroll?.shown(at: now) ?? 0
            let soft = scroll?.softness(at: now) ?? 1
            let look = browsed(focus, sung: sung, by: browse)
            let shown = max(min(focus, look) - 3, 0)..<min(max(focus, look) + 9, entries.count)
            let _ = motion.follow(
                sung: sung, focus: focus,
                targets: Dictionary(uniqueKeysWithValues: shown.map { ($0, offset(of: $0, focus: focus, sung: sung)) }),
                spring: sung.flatMap { entries[$0.upperBound].spring } ?? .lineChange, bottom: height, fit: fit(sung),
                rest: spreads.mapValues { 1 / $0 },
                // Scrolled by hand, other lines go by down there, and fade as ever.
                fade: browse == 0 ? fade(focus: focus, sung: sung) : LyricsFit.fade, still: reduceMotion, at: now)
            let _ = motion.pauses.follow(time: time, playing: nowPlaying.isPlaying, at: now)
            ZStack(alignment: .topLeading) {
                ForEach(shown, id: \.self) { index in
                    let y = (motion.place(index, at: now) ?? offset(of: index, focus: focus, sung: sung)) + browse
                    entry(index, sung: sung, time: time, soft: soft, now: now)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            heights[index] = $0
                        }
                        .blur(radius: isSung(index, sung) ? 0 : edgeBlur(atY: y + size(index, sung: sung) / 2) * soft)
                        .offset(y: y)
                }
            }
            // To size, for the fade: left to itself, it's as tall as the tallest line.
            .frame(width: width, height: height, alignment: .topLeading)
            // Nothing follows the credits, so they're never faded.
            .mask { LyricsStyle.edges(fadingBottom: !showsCredits, from: motion.fade(at: now)) }
            .onChange(of: [focus, sung?.lowerBound ?? -1, sung?.upperBound ?? -1, isVisible ? 1 : 0], initial: true) {
                limit(focus: focus, sung: sung)
            }
            // Each line's lines are their own then, the last ones fading out as these fade in.
            .id(reduceMotion ? sung?.lowerBound ?? -1 : 0)
            .transition(.opacity)
            .animation(reduceMotion ? .easeInOut(duration: 0.3) : nil, value: sung?.lowerBound)
        }
        .onChange(of: nowPlaying.artwork, initial: true) {
            edgeShown = SungLine.edgeShown(over: nowPlaying.artwork.flatMap(ArtworkFlow.of)?.brightness ?? 0.5)
        }
        .onChange(of: isVisible, initial: true) { keys?.hasLines = isVisible }
        .onDisappear { keys?.hasLines = false }
        .onChange(of: keys?.lineSteps) { old, new in
            if let old, let new { choose(by: new - old) }
        }
        .onChange(of: keys?.presses) {
            guard keys?.focus == .line, let line = ringed(sung: nowSung) else { return }
            go(to: entries[line])
            chosen = nil
        }
        .onChange(of: keys?.focus) { if keys?.focus != .line { chosen = nil } }
    }

    private var nowSung: ClosedRange<Int>? { TimedLyrics.sung(in: entries, at: nowPlaying.position(at: .now)) }

    private func isSung(_ index: Int, _ sung: ClosedRange<Int>?) -> Bool { sung?.contains(index) == true }

    /// Jumps to a line, the lines going to it however they were scrolled.
    private func go(to entry: TimedLyrics.Entry) {
        scroll?.letGo()
        nowPlaying.seek(to: entry.start)
    }

    /// Scrolled by hand, as far as the first line, or the last, where the line being sung is. Left
    /// alone, they go back to it.
    private func limit(focus: Int, sung: ClosedRange<Int>?) {
        guard let scroll, isVisible, !entries.isEmpty else { return }
        let here = offset(of: focus, focus: focus, sung: sung)
        scroll.returns = true
        scroll.limits =
            (here - offset(of: entries.count - 1, focus: focus, sung: sung))...(here - offset(of: 0, focus: focus, sung: sung))
    }

    /// The line scrolled to where the line being sung would be.
    private func browsed(_ focus: Int, sung: ClosedRange<Int>?, by browse: CGFloat) -> Int {
        guard browse != 0, !entries.isEmpty else { return focus }
        let spot = offset(of: focus, focus: focus, sung: sung) - browse
        var index = focus
        if browse > 0 {
            while index > 0, offset(of: index, focus: focus, sung: sung) > spot { index -= 1 }
        } else {
            while index < entries.count - 1, offset(of: index + 1, focus: focus, sung: sung) <= spot { index += 1 }
        }
        return index
    }

    private func isLine(_ index: Int) -> Bool {
        if case .line = entries[index].item { return true }
        return false
    }

    /// The line the ring is on: the one moved to, or the one being sung or next to be.
    private func ringed(sung: ClosedRange<Int>?) -> Int? {
        let start = max(chosen ?? focus(sung), focus(sung))
        return (start..<entries.count).first(where: isLine)
    }

    /// The arrows, from line to line of those that can be seen, as those are the ones to click.
    private func choose(by step: Int) {
        let sung = nowSung, focus = focus(sung)
        guard var index = ringed(sung: sung), step != 0 else { return }
        let way = step > 0 ? 1 : -1
        for _ in 0..<abs(step) {
            guard let next = stride(from: index + way, to: way > 0 ? entries.count : focus - 1, by: way).first(where: isLine),
                offset(of: next, focus: focus, sung: sung) + size(next, sung: sung) <= height
            else { break }
            index = next
        }
        chosen = index
        if case .line(let text) = entries[index].item {
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    private var showsCredits: Bool {
        let current = TimedLyrics.current(in: entries, at: nowPlaying.position(at: .now))
        guard current >= 0 else { return false }
        if case .credits = entries[current].item { return true }
        return false
    }

    /// The line being sung bright white, the lines around it dimmed and softened. Sung lines stay
    /// above the current one until scrolling carries them through the top edge.
    @ViewBuilder private func entry(_ index: Int, sung: ClosedRange<Int>?, time: Double, soft: Double, now: Date) -> some View {
        let entry = entries[index]
        switch entry.item {
        case .line(let text):
            line(text, entry: entry, time: time, index: index, soft: soft, now: now)
                .frame(width: width * spread(index))
                .contentShape(Rectangle())
                .onTapGesture { go(to: entry) }
                .notchControl(enabled: isVisible)
                .overlay {
                    if keys?.focus == .line, ringed(sung: sung) == index {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.white, lineWidth: 2)
                            .padding(-5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Goes to this line")
                .accessibilityAction { go(to: entry) }
                .scaleEffect(motion.fit(index, at: now), anchor: entry.trailing ? .topTrailing : .topLeading)
                .frame(width: width, alignment: entry.trailing ? .topTrailing : .topLeading)
        case .credits:
            CreditsView(credits: credits)
        case .interlude where notes:
            // A line of the lyrics like any other, lit while the singing waits.
            line("♪", index: index, soft: soft, now: now)
                .accessibilityHidden(true)
        case .interlude:
            // The wait before the first line is there from 0:00, rather than fading in as the song
            // starts: paused at the very start, it would never show. The dots come and go as the
            // pause is taken up and the next line is.
            let taken = TimedLyrics.taken(entry)
            let ends = index + 1 < entries.count ? TimedLyrics.taken(entries[index + 1]) : entry.end - TimedLyrics.lead
            InterludeDots(
                elapsed: time - TimedLyrics.lead - taken, length: max(ends, taken) - taken, isCurrent: isSung(index, sung),
                appears: entry.start > 0, ranOn: motion.pauses.ranOn.counted(from: TimedLyrics.lead + taken))
        }
    }

    /// Bright, sharp and full size while sung; the surrounding lines keep their ink as they soften
    /// and move, a touch smaller. A line timed by the syllable lights a syllable at a time, as each
    /// is sung, and all the rest of it as Music moves on from it. A line sung by the other of two
    /// singers sits against the far side; its background vocals, under it while it's sung.
    private func line(
        _ text: String, entry: TimedLyrics.Entry? = nil, time: Double = 0, index: Int, soft: Double, now: Date
    ) -> some View {
        let syllables = entry?.syllables ?? []
        let light = motion.light(index, at: now)
        let side: HorizontalAlignment = entry?.trailing == true ? .trailing : .leading
        let anchor: UnitPoint = side == .trailing ? .trailing : .leading
        let moving = index + 1 < entries.count ? TimedLyrics.taken(entries[index + 1]) - TimedLyrics.finishing : .infinity
        let finish = (entry?.finishes ?? moving) + TimedLyrics.lead
        return Text(text)
            .font(LyricsStyle.font)
            .foregroundStyle(.white.opacity(syllables.isEmpty ? LyricsStyle.dim + (1 - LyricsStyle.dim) * light : 1))
            .multilineTextAlignment(side == .trailing ? .trailing : .leading)
            // Only the line being sung changes from frame to frame; the rest stay as they're drawn.
            .textRenderer(
                SungLine(
                    syllables: syllables, time: light > 0 && !syllables.isEmpty ? time : 0, light: syllables.isEmpty ? 0 : light,
                    finish: finish, ranOn: light > 0 && !syllables.isEmpty ? motion.ranOn(index) : .init(),
                    letGo: light > 0 && !syllables.isEmpty ? motion.letGo(index, at: now) : nil, edgeShown: edgeShown, still: reduceMotion)
            )
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(
                reduceMotion ? 1 : LyricsStyle.unsungScale + (1 - LyricsStyle.unsungScale) * motion.size(index, at: now), anchor: anchor
            )
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: side, vertical: .center))
            // Below the line, or over it when they start first, without taking room of their own:
            // the room is made for them while the line is sung (see `size`).
            .overlay(alignment: entry?.backing?.above == true ? .top : .bottom) {
                if let backing = entry?.backing {
                    let shown = motion.backing(index, at: now)
                    Text(backing.text)
                        .font(LyricsStyle.backingFont)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(side == .trailing ? .trailing : .leading)
                        .textRenderer(
                            SungLine(
                                syllables: backing.syllables, time: light > 0 ? time : 0, light: light, finish: finish,
                                ranOn: light > 0 ? motion.ranOn(index) : .init(), letGo: light > 0 ? motion.letGo(index, at: now) : nil,
                                edgeShown: edgeShown, still: reduceMotion)
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        .scaleEffect(reduceMotion ? 1 : LyricsStyle.backingHidden + (1 - LyricsStyle.backingHidden) * shown, anchor: anchor)
                        .opacity(Double(min(max(shown, 0), 1)))
                        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: side, vertical: backing.above ? .bottom : .top))
                        // Hung from the line's bottom edge, or stood on its top one, the same gap away.
                        .frame(height: 0, alignment: backing.above ? .bottom : .top)
                        .offset(y: backing.above ? -LyricsStyle.backingGap : LyricsStyle.backingGap)
                        .allowsHitTesting(false)
                }
            }
            .blur(radius: motion.blur(index, at: now) * soft)
    }

    /// Lines soften as they near the top and bottom edges: no blur until well away from the middle,
    /// up to a point right at the edges, as the fade takes them.
    private func edgeBlur(atY middle: CGFloat) -> CGFloat {
        // Measured from the line being sung down toward the bottom edge.
        guard middle > anchor else { return 0 }
        let fromCenter = (middle - anchor) / max(height - anchor, 1)
        let t = min(max((fromCenter - 0.5) / 0.45, 0), 1)
        return t * t
    }

    /// The entry centered on the anchor: the one being sung, or before the song reaches any, the
    /// first that takes room, so the first line waits in the middle rather than below it.
    private func focus(_ sung: ClosedRange<Int>?) -> Int {
        var focus = sung?.lowerBound ?? 0
        while focus < entries.count - 1, size(focus, sung: sung) == 0 { focus += 1 }
        return focus
    }

    /// A pause's dots only take room while they're on; the note keeps its place as a line does.
    /// A line's height is worked out from its text before it's ever drawn, so nothing jumps when it
    /// appears. Its background vocals take room under it, or over it, while it's sung, as Music's do,
    /// and it's then as large as fits (see `LyricsFit`).
    private func size(_ k: Int, sung: ClosedRange<Int>?) -> CGFloat {
        switch entries[k].item {
        case .interlude where notes: return heights[k] ?? measure("♪")
        case .interlude: return isSung(k, sung) ? InterludeDots.height : 0
        case .credits: return heights[k] ?? 44
        case .line: return isSung(k, sung) ? whole(k) * fit(sung) : lineSize(k, sung: sung)
        }
    }

    /// The line's own height, without its background vocals.
    private func lineSize(_ k: Int, sung: ClosedRange<Int>?) -> CGFloat {
        guard case .line(let text) = entries[k].item else { return size(k, sung: sung) }
        return (heights[k] ?? measure(text, spread: spread(k))) * (isSung(k, sung) ? fit(sung) : 1 / spread(k))
    }

    /// A line's height with its background vocals, at full size; nothing for what isn't a line.
    private func whole(_ k: Int) -> CGFloat {
        guard case .line(let text) = entries[k].item else { return 0 }
        return whole(k, line: heights[k] ?? measure(text, spread: spread(k)), spread: spread(k))
    }

    private func whole(_ k: Int, line: CGFloat, spread: CGFloat) -> CGFloat {
        guard let backing = entries[k].backing else { return line }
        return line + LyricsStyle.backingGap + measure(backing.text, size: LyricsStyle.backingSize, spread: spread)
    }

    /// The lines set wider than the column (see `LyricsFit.spreads`).
    private var spreads: [Int: CGFloat] {
        motion.spreads(in: CGSize(width: width, height: height)) {
            LyricsFit.spreads(of: lyrics.entries, in: height) { k, spread in
                guard case .line(let text) = entries[k].item else { return 0 }
                return whole(k, line: measure(text, spread: spread), spread: spread)
            }
        }
    }
    /// How many times as wide as the column it's set.
    private func spread(_ k: Int) -> CGFloat { spreads[k] ?? 1 }

    /// How large the lines being sung are, together, to get in whole.
    private func fit(_ sung: ClosedRange<Int>?) -> CGFloat {
        guard let sung else { return 1 }
        return min(
            LyricsFit.scale(of: sung.map { whole($0) }, gap: LyricsStyle.spacing, in: height), 1 / (sung.map(spread).max() ?? 1))
    }

    /// Where the lines start to fade at the bottom: under those being sung.
    private func fade(focus: Int, sung: ClosedRange<Int>?) -> CGFloat {
        guard let sung, isLine(sung.upperBound) else { return LyricsFit.fade }
        let last = sung.upperBound, over = entries[last].backing?.above == true ? size(last, sung: sung) - lineSize(last, sung: sung) : 0
        return LyricsFit.fade(under: offset(of: last, focus: focus, sung: sung) - over + size(last, sung: sung), in: height)
    }

    private func measure(_ text: String, size: CGFloat = LyricsStyle.size, spread: CGFloat = 1) -> CGFloat {
        motion.height(of: text, width: width * spread, size: size)
    }

    /// The line being sung is centered on the anchor; the rest stack above and below it. Where
    /// the entry's own text starts.
    private func offset(of index: Int, focus: Int, sung: ClosedRange<Int>?) -> CGFloat {
        func size(_ k: Int) -> CGFloat { self.size(k, sung: sung) }
        // Between lines sung together, the gap is as much smaller as they are.
        func gap(_ k: Int) -> CGFloat { LyricsStyle.spacing * (isSung(k, sung) && isSung(k + 1, sung) ? fit(sung) : 1) }
        func room(_ k: Int) -> CGFloat { size(k) > 0 ? size(k) + gap(k) : 0 }
        // The room background vocals over a line take.
        func over(_ k: Int) -> CGFloat { entries[k].backing?.above == true ? size(k) - lineSize(k, sung: sung) : 0 }
        // Centered on the anchor, but higher when it's tall, clear of the fade at the bottom while it
        // can be; the credits, which never fade, only inside the space. Its background vocals hang
        // below it or stand over it, and move it only then.
        let bottom = isLine(focus) ? height * LyricsStyle.clear : height
        var y = min(max(anchor - lineSize(focus, sung: sung) / 2 - over(focus), 0), max(bottom - size(focus), 0))
        // Lines sung together are all shown: as another joins in further down than can be read, they
        // move up to make room for it, as Music scrolls to one that isn't in view.
        if let sung, sung.count > 1, sung.contains(focus) {
            let together = (focus..<sung.upperBound).reduce(0) { $0 + room($1) } + size(sung.upperBound)
            y = max(min(y, height * LyricsStyle.clear - together), 0)
        }
        if index >= focus {
            for k in focus..<index { y += room(k) }
        } else {
            for k in index..<focus { y -= room(k) }
        }
        return y + over(index)
    }
}

/// A line of Music's lyrics as it's sung, drawn as Music draws it (LyricsX, macOS 27.3): across
/// each row of the line, a soft edge moves on syllable by syllable as each is sung (see
/// `TimedLyrics.sweep`), lighting what it passes, and each syllable lifts a touch as it starts. The
/// rest of the line is as bright as lines not being sung. Lines that aren't timed by the syllable,
/// and lines not being sung, are drawn whole.
struct SungLine: TextRenderer, Equatable {
    let syllables: [TimedLyrics.Syllable]
    /// The song's time, `TimedLyrics.lead` ahead, as Music moves its edge.
    let time: Double
    /// 1 while the line is being sung, 0 when it isn't, and between as it changes.
    let light: Double
    /// When Music starts lighting the rest of the line, as it moves on from it, in the same time
    /// as `time` (see `TimedLyrics.sweep`).
    var finish = Double.infinity
    /// The pauses what was under way ran on through.
    var ranOn = TimedLyrics.RanOn()
    /// How long ago the line was let go of, in seconds; nil while it's sung.
    var letGo: Double?
    /// How much of the soft edge shows, from its far end (see `edgeShown(over:)`).
    var edgeShown = 1.0
    /// With Reduce Motion on, the syllables don't rise.
    var still = false

    /// Music's soft edge is 30 points wide and its syllables rise 2 points
    /// (`lineProgressionGradientFeather`, `syllableLift`), however large its type: beside the notch,
    /// its window set the lyrics in 51 points (a 72-pixel cap height), and the edge measured 56 to
    /// 60 pixels across the much smaller background vocals too (2026-12-12). As much for the notch's
    /// type as for that: made wider, the words light after Music's.
    static let music: CGFloat = 51
    static let feather = 30 * LyricsStyle.size / music
    static let rise = 2 * LyricsStyle.size / music

    /// A word held long swells by up to 14 percent, glyph by glyph, and glows white, 5 points wide
    /// and up to 0.4 opaque, by how much it's emphasized (Music's
    /// `emphasizingScaleRange`, `glowColor`, `glowRadius` and `glowRange`; see
    /// `TimedLyrics.emphasis`). Music's glow is the word's own shadow, with no offset.
    static let swollen = 0.14

    /// How much of the soft edge shows in Music, from its far end, 0 to 1. Music adds its lyrics to
    /// what's behind them (`kCAFilterPlusL`): the line unlit at 0.35 white, over the cover's colors,
    /// halved and washed with a tenth of white (see `ArtworkBackdrop`). So the edge is as white as
    /// white gets before it's whole, the sooner the lighter the cover, and the rest of it looks lit.
    /// The notch is black, and all of it would show there.
    static func edgeShown(over cover: Double) -> Double {
        let scrim = Double(BackdropMotion.whiteScrim), behind = cover * Double(1 - BackdropMotion.blackScrim) * (1 - scrim) + scrim
        return min(max((1 - behind - unlitInMusic) / (1 - unlitInMusic), 0.05), 1)
    }
    private static let unlitInMusic = 0.35
    static let glowRadius = 5 * LyricsStyle.size / music
    static let glow = 0.4

    /// Room above and below the text for swelled glyphs and their glow, as Music leaves around its
    /// rows. None at the sides: there, SwiftUI drew lines set to the right that much further right,
    /// past the notch's edge, and the glow isn't cut off at the sides without it.
    var displayPadding: EdgeInsets {
        guard !syllables.isEmpty else { return EdgeInsets() }
        let room = LyricsStyle.size * Self.swollen * 2 + 2 * Self.glowRadius
        return EdgeInsets(top: room, leading: 0, bottom: room, trailing: 0)
    }

    /// One syllable's glyphs on a row, and how far across the row they span.
    private struct Piece {
        let syllable: Int
        var slices: [Text.Layout.RunSlice] = []
        var minX = CGFloat.infinity
        var maxX = -CGFloat.infinity
    }

    /// The time to draw something at that started at `start`: on through a pause if it was under
    /// way before it.
    private func clock(since start: Double) -> Double { ranOn.time(time, since: start) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let starts = layout.flatMap { line in line.flatMap { run in run.indices.compactMap { run[$0].characterIndices.first } } }
        guard !syllables.isEmpty, light > 0, let base = starts.min() else {
            // Not timed by the syllable, the text has its brightness already.
            if !syllables.isEmpty { context.opacity = LyricsStyle.dim }
            for line in layout { context.draw(line) }
            return
        }
        func syllable(of slice: Text.Layout.RunSlice) -> Int? {
            guard let first = slice.characterIndices.first else { return nil }
            let offset = base.distance(to: first)
            return syllables.firstIndex { $0.range.contains(offset) }
        }
        // The words held long enough to swell, and each of their glyphs' place among the word's.
        var held: [Int: (factor: Double, start: Double, end: Double)] = [:], wordOf: [Int: Int] = [:]
        for (number, word) in TimedLyrics.words(syllables).enumerated() {
            let start = word.map { syllables[$0].start }.min()!, end = word.map { syllables[$0].end }.max()!
            let factor = TimedLyrics.emphasis(start: start, end: end, characters: syllables[word[0]].wordCharacters)
            guard factor > 0 else { continue }
            held[number] = (factor, start, end)
            for index in word { wordOf[index] = number }
        }
        var places: [Int: (word: Int, glyph: Int, of: Int, middle: CGFloat)] = [:]
        if !held.isEmpty {
            var members: [Int: [(offset: Int, rect: CGRect)]] = [:]
            for line in layout {
                for run in line {
                    for index in run.indices {
                        let slice = run[index]
                        guard let at = syllable(of: slice), let word = wordOf[at], let first = slice.characterIndices.first else { continue }
                        members[word, default: []].append((base.distance(to: first), slice.typographicBounds.rect))
                    }
                }
            }
            for (word, glyphs) in members {
                let middle = (glyphs.map(\.rect.minX).min()! + glyphs.map(\.rect.maxX).max()!) / 2
                for (place, glyph) in glyphs.sorted(by: { $0.offset < $1.offset }).enumerated() {
                    places[glyph.offset] = (word, place, glyphs.count, middle)
                }
            }
        }
        // A held word's rise and glow go as its line is let go of, and what's left of its swell at
        // once; all of them only if the word had started by then (LyricsX, macOS 27.3).
        func leaving(_ word: (factor: Double, start: Double, end: Double)) -> (rise: Double, glow: Double)? {
            guard let letGo else { return nil }
            let then = clock(since: word.start) - letGo, left = TimedLyrics.left(since: letGo)
            return (then >= word.start ? left : 0, then >= word.start && then < word.end ? left : 0)
        }
        // How much a held word's glyph has swelled and how far it has moved, as Music moves it: grown
        // from the middle of its foot, pushed out from its word's middle by half as much as the word
        // would spread if it all grew, and raised by a quarter of its growth, all of which it gives
        // back, and lifted as the other syllables are, but as it swells, for good (LyricsX's glyph
        // layers: anchor point (0.5, 1), their changes adding up, macOS 27.3).
        func swelling(_ slice: Text.Layout.RunSlice, rest: CGFloat) -> (scale: CGFloat, x: CGFloat, y: CGFloat) {
            guard !still, let first = slice.characterIndices.first, let place = places[base.distance(to: first)],
                let word = held[place.word]
            else { return (1, 0, 0) }
            if let leaving = leaving(word) { return (1, 0, -rest * leaving.rise) }
            let (up, back) = TimedLyrics.swell(
                start: word.start, end: word.end, glyph: place.glyph, of: place.of, at: clock(since: word.start))
            let grown = Self.swollen * word.factor
            let scale = (1 - (1 - 1 / (1 + grown)) * (1 - up)) * (1 + grown * (1 - back))
            let rect = slice.typographicBounds.rect, moved = grown * (up - back)
            return (scale, (rect.minX - place.middle) * moved / 2, -rect.height * moved / 4 - rest * up)
        }
        // A syllable set on two rows has its time shared between them by its glyphs, as Music does.
        let glyphs: [[Int: Int]] = layout.map { line in
            var counts: [Int: Int] = [:]
            for run in line { for index in run.indices { if let at = syllable(of: run[index]) { counts[at, default: 0] += 1 } } }
            return counts
        }
        let totals = glyphs.reduce(into: [Int: Int]()) { totals, row in for (at, count) in row { totals[at, default: 0] += count } }
        var before: [Int: Int] = [:]
        let rest = Self.rest(scale: context.environment.displayScale)
        let unlit = LyricsStyle.dim, lit = LyricsStyle.dim + (1 - LyricsStyle.dim) * light
        let everywhere = Path(CGRect(x: -10_000, y: -10_000, width: 20_000, height: 20_000))
        for (number, line) in layout.enumerated() {
            var pieces: [Int: Piece] = [:], loose: [Text.Layout.RunSlice] = []
            var backward = 0
            for run in line {
                for index in run.indices {
                    let slice = run[index]
                    backward += run.layoutDirection == .rightToLeft ? 1 : -1
                    guard let at = syllable(of: slice) else {
                        loose.append(slice)
                        continue
                    }
                    let rect = slice.typographicBounds.rect
                    var piece = pieces[at] ?? Piece(syllable: at)
                    piece.slices.append(slice)
                    piece.minX = min(piece.minX, rect.minX)
                    piece.maxX = max(piece.maxX, rect.maxX)
                    pieces[at] = piece
                }
            }
            // Each syllable's time on this row, shared out as it's split across rows.
            let row = line.typographicBounds.rect, isBackward = backward > 0
            var times: [Int: (start: Double, end: Double)] = [:]
            for piece in pieces.values.sorted(by: { isBackward ? $0.maxX > $1.maxX : $0.minX < $1.minX }) {
                let syllable = syllables[piece.syllable], length = syllable.end - syllable.start
                let total = Double(max(totals[piece.syllable] ?? 1, 1)), done = Double(before[piece.syllable] ?? 0)
                let here = Double(glyphs[number][piece.syllable] ?? 0)
                times[piece.syllable] = (syllable.start + length * done / total, syllable.start + length * (done + here) / total)
                before[piece.syllable] = Int(done + here)
            }
            // The lead vocals sweep from where the row starts; background vocals, which Music sets on
            // a row of their own, from where they start.
            let groups = [false, true].map { background in pieces.values.filter { syllables[$0.syllable].background == background } }
            for (kind, group) in groups.enumerated() where !group.isEmpty {
                let origin =
                    kind == 0 ? (isBackward ? row.maxX : row.minX) : (isBackward ? group.map(\.maxX).max()! : group.map(\.minX).min()!)
                let across = { (piece: Piece) in isBackward ? origin - piece.minX : piece.maxX - origin }
                let order = group.sorted { across($0) < across($1) }
                let steps = order.enumerated().map { place, piece in
                    let isLast = place == order.count - 1
                    let reach = TimedLyrics.reach(syllables[piece.syllable], isLast: isLast, hasNext: !isLast)
                    let time = times[piece.syllable]!
                    return TimedLyrics.Step(start: time.start, end: time.end, to: across(piece) + reach * Self.feather)
                }
                .sorted { $0.start < $1.start }
                let full = across(order.last!) + Self.feather
                let edge = TimedLyrics.sweep(steps, full: full, at: time, finish: finish, ranOn: ranOn)
                // The letters between the syllables go with the lead vocals, or the only vocals there.
                let others = kind == (groups[0].isEmpty ? 1 : 0) ? loose : []
                // Each syllable risen as far as it has; the glyphs of words held long kept by word.
                var plain: [(slices: [Text.Layout.RunSlice], raised: CGFloat)] = []
                var heldWords: [Int: [Text.Layout.RunSlice]] = [:]
                for piece in order {
                    if let word = wordOf[piece.syllable] {
                        heldWords[word, default: []] += piece.slices
                        continue
                    }
                    let start = times[piece.syllable]!.start
                    plain.append((piece.slices, still ? 0 : rest * TimedLyrics.lift(since: clock(since: start) - start) * light))
                }
                func drawGroup(opacity: Double, in context: GraphicsContext) {
                    Self.draw(others, raised: 0, opacity: opacity, in: context)
                    for (slices, raised) in plain { Self.draw(slices, raised: raised, opacity: opacity, in: context) }
                }
                // Lit as far as the edge: solid, then fading out over as much of its width as shows.
                let soft = Self.feather * edgeShown
                let from = isBackward ? origin - edge + soft : origin + edge - soft
                let to = isBackward ? origin - edge : origin + edge
                let partly = edge > 0 && edge < full
                func sweep(_ opacity: Double) -> GraphicsContext.Shading {
                    .linearGradient(
                        Gradient(colors: [.white.opacity(opacity), .white.opacity(0)]), startPoint: CGPoint(x: from, y: 0),
                        endPoint: CGPoint(x: to, y: 0))
                }
                if partly {
                    drawGroup(opacity: unlit, in: context)
                    var swept = context
                    swept.clipToLayer { mask in mask.fill(everywhere, with: sweep(1)) }
                    drawGroup(opacity: light, in: swept)
                } else {
                    // Nothing lit yet, or all of it: drawn once.
                    drawGroup(opacity: edge > 0 ? lit : unlit, in: context)
                }
                // Each held word as Music draws it: its glyphs and their glow, the word's own shadow,
                // make one mask, and the row's colors show through it, dim, then lit as far as the
                // edge. So the glow lasts as long as the word, dim on what isn't lit yet (LyricsX's
                // line layer, masked by its word layers, macOS 27.3). Its glyphs are drawn where they
                // are, not snapped to whole pixels, so they swell and rise smoothly.
                for (word, slices) in heldWords.sorted(by: { $0.key < $1.key }) {
                    let held = held[word]!
                    let glow =
                        Self.glow * held.factor
                        * (leaving(held)?.glow ?? TimedLyrics.glow(start: held.start, end: held.end, at: clock(since: held.start)))
                    var masked = context
                    masked.clipToLayer { mask in
                        if glow > 0.004 { mask.addFilter(.shadow(color: .white.opacity(glow), radius: Self.glowRadius)) }
                        mask.drawLayer { layer in
                            for slice in slices {
                                var glyph = layer
                                let rect = slice.typographicBounds.rect, swell = swelling(slice, rest: rest)
                                glyph.translateBy(x: rect.midX + swell.x, y: rect.maxY + swell.y)
                                glyph.scaleBy(x: swell.scale, y: swell.scale)
                                glyph.translateBy(x: -rect.midX, y: -rect.maxY)
                                glyph.draw(slice, options: .disablesSubpixelQuantization)
                            }
                        }
                    }
                    if partly {
                        // The two colors made one before the mask takes them, so the glow isn't
                        // counted twice.
                        masked.drawLayer { colors in
                            colors.fill(everywhere, with: .color(.white.opacity(unlit)))
                            colors.fill(everywhere, with: sweep(light))
                        }
                    } else {
                        masked.fill(everywhere, with: .color(.white.opacity(edge > 0 ? lit : unlit)))
                    }
                }
            }
            // A row of only letters no syllable times.
            if pieces.isEmpty { Self.draw(loose, raised: 0, opacity: unlit, in: context) }
        }
    }

    /// How far up a risen syllable rests: Music's rise, to a whole number of pixels, so it's as sharp
    /// as the rest of the line.
    static func rest(scale: CGFloat) -> CGFloat {
        let scale = max(scale, 1)
        return max((rise * scale).rounded(), 1) / scale
    }

    /// The whole pixels below and above a rise, in points, and how far between them it is, 0 to 1.
    static func pixels(_ raised: CGFloat, scale: CGFloat) -> (low: CGFloat, high: CGFloat, part: CGFloat) {
        let scale = max(scale, 1)
        let whole = (raised * scale).rounded(.down)
        return (whole / scale, (whole + 1) / scale, raised * scale - whole)
    }

    /// Glyphs are only ever drawn at whole pixels, so one raised a fraction of a pixel would jump
    /// from pixel to pixel as it rises. Drawn at the whole pixels either side of where it should
    /// be, weighted by how near each is and adding up, it moves smoothly, as a moving picture
    /// does.
    private static func draw(_ slices: [Text.Layout.RunSlice], raised: CGFloat, opacity: Double, in context: GraphicsContext) {
        var context = context
        context.opacity = opacity
        let (low, high, part) = pixels(raised, scale: context.environment.displayScale)
        guard part > 0.01, part < 0.99 else {
            context.translateBy(x: 0, y: -(part < 0.5 ? low : high))
            for slice in slices { context.draw(slice) }
            return
        }
        context.drawLayer { layer in
            var below = layer
            below.translateBy(x: 0, y: -low)
            below.opacity = 1 - part
            for slice in slices { below.draw(slice) }
            var above = layer
            above.blendMode = .plusLighter
            above.translateBy(x: 0, y: -high)
            above.opacity = part
            for slice in slices { above.draw(slice) }
        }
    }
}

/// Three dots through a pause in the singing, as Apple Music shows them (LyricsX's
/// `InstrumentalContentLayer`, read from Music on macOS 27.3 and filmed): the three breathe together,
/// from 85 percent of their size to full and back, in as many breaths of at least four seconds as fit
/// the pause but its last 1.8; each lights in turn, from a second in until 1.8 seconds before the
/// end; then they swell to full, and shrink and fade away as the next line comes. Timed by the
/// song, so they hold still while it's paused. With Reduce Motion on, they hold their size and only
/// fade away.
struct InterludeDots: View {
    static let height: CGFloat = 18
    /// Seconds into the pause, and how long it lasts.
    let elapsed: Double
    let length: Double
    let isCurrent: Bool
    /// While the lyrics load: breathing, none lit.
    var lights = true
    /// One note in place of the three dots, while the lyrics load for a player other than Music.
    var note = false
    /// Fading in as the pause comes; the wait before the first line is there from the start.
    var appears = true
    /// The song's pauses, in the same seconds as `elapsed`: the breath and the dot under way then
    /// run on to their end.
    var ranOn = TimedLyrics.RanOn()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Not lit before a second in, all lit 1.8 seconds before the end, each taking a moment to light.
    static let lead = 1.0
    static let tail = 1.8
    static let lighting = 1.2
    /// The smallest a breath takes them, the shortest a breath is, and how long they take to swell
    /// back to full before the end and to go.
    static let smallest: CGFloat = 0.85
    static let breath = 4.0
    static let swell = 0.9
    static let leaving = 0.25

    var body: some View {
        let look = Self.look(elapsed: elapsed, length: length, appears: appears, ranOn: ranOn)
        Group {
            if note {
                Text(verbatim: "♪")
                    .font(LyricsStyle.font)
                    .foregroundStyle(.white.opacity(LyricsStyle.dim + (1 - LyricsStyle.dim) * (lights ? Self.lit(elapsed: elapsed, length: length) : 0)))
                    .fixedSize()
            } else {
                HStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { dot in
                        let lit = lights ? Self.lit(dot, elapsed: elapsed, length: length, ranOn: ranOn) : 0
                        Circle()
                            .fill(.white.opacity(LyricsStyle.dim + (1 - LyricsStyle.dim) * lit))
                            .frame(width: 10, height: 10)
                    }
                }
                .frame(height: Self.height)
            }
        }
        .scaleEffect(reduceMotion ? 1 : look.scale)
        .opacity(isCurrent ? look.opacity : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// How far the note has lit, 0 to 1: through the same stretch as the dots, all at once.
    static func lit(elapsed: Double, length: Double) -> Double {
        let window = max(length - lead - tail, 0.3)
        return easeInOut(min(max((elapsed - lead) / window, 0), 1))
    }

    /// How far a dot has lit, 0 to 1.
    static func lit(_ dot: Int, elapsed: Double, length: Double, ranOn: TimedLyrics.RanOn = .init()) -> Double {
        let window = max(length - lead - tail, 0.3)
        let turn = window / 3
        let start = lead + Double(dot) * turn
        let t = (ranOn.time(elapsed, since: start) - start) / min(lighting, turn)
        return easeInOut(min(max(t, 0), 1))
    }

    /// The three's size and opacity at a moment of the pause.
    static func look(
        elapsed: Double, length: Double, appears: Bool = true, ranOn: TimedLyrics.RanOn = .init()
    ) -> (scale: CGFloat, opacity: Double) {
        let appearing = appears ? min(max(ranOn.time(elapsed, since: 0) / 0.3, 0), 1) : 1
        let breathing = max(length - tail, 0)
        var scale: CGFloat
        if !length.isFinite || elapsed < breathing {
            // Whole breaths, from small to full and back, filling the time before the tail.
            let cycle = max(length.isFinite ? breathing / max((breathing / breath).rounded(.down), 1) : breath, 0.1)
            // Each way, in or out, is a movement of its own, which ends where it was going.
            let way = (max(elapsed, 0) / (cycle / 2)).rounded(.down) * cycle / 2
            let phase = min(ranOn.time(elapsed, since: way), max(way + cycle / 2, elapsed)) / cycle
            scale = smallest + (1 - smallest) * CGFloat((1 - cos(2 * .pi * phase)) / 2)
        } else {
            scale = smallest + (1 - smallest) * CGFloat(easeInOut(min((ranOn.time(elapsed, since: breathing) - breathing) / swell, 1)))
        }
        let left = length - elapsed
        let going = left < leaving ? 1 - left / leaving : 0
        scale *= 1 - 0.3 * CGFloat(going * going)
        return (scale, appearing * (1 - going))
    }

    private static func easeInOut(_ t: Double) -> Double { t * t * (3 - 2 * t) }
}

/// The dots, or the note for a player other than Music, breathing while the lyrics are found, by the clock.
private struct LoadingDots: View {
    let breathing: Bool
    var note = false
    @State private var since = Date.now

    var body: some View {
        TimelineView(.animation(paused: !breathing)) { context in
            InterludeDots(elapsed: context.date.timeIntervalSince(since) + 1, length: .infinity, isCurrent: true, lights: false, note: note)
        }
    }
}

/// After the last line, as in Apple Music: "Written By:" in bold, the names after it in regular,
/// a size below the lyrics in their gray. Nothing when the writers aren't known.
private struct CreditsView: View {
    let credits: LyricsStore.Credits

    var body: some View {
        if let writers = credits.writers {
            Text("\(Text("Written By:").fontWeight(.bold)) \(writers)")
                .font(NotchType.credits)
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        }
    }
}

/// Lyrics without times: read through by scrolling (see `LyricsScroll`). Moved by hand rather than
/// in a scroll view, which shifted them a little by itself each time the notch opened; they open
/// where they were left.
private struct PlainLyricsView: View {
    let lines: [String]
    let credits: LyricsStore.Credits
    let isVisible: Bool
    @Environment(\.lyricsScroll) private var scroll
    @State private var room: CGFloat = 0
    @State private var length: CGFloat = 0

    var body: some View {
        // The space sets the size; the lines, as long as they are, move within it.
        Color.clear
            .overlay(alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : line)
                            .font(LyricsStyle.font)
                            .foregroundStyle(.white.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    CreditsView(credits: credits)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
                .padding(.top, LyricsView.gap)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { length = $0 }
                .offset(y: scroll?.shown(at: .now) ?? 0)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
            .onChange(of: [room, length], initial: true) { limit() }
        .onChange(of: isVisible, initial: true) { limit() }
        // Up into the gap, for the lines to fade away through it as they're scrolled.
        .padding(.top, -LyricsView.gap)
        .mask { LyricsStyle.edges(fadingBottom: true) }
        .notchControl(enabled: isVisible)
    }

    /// As far down as the end, and back up to the start.
    private func limit() {
        guard let scroll, isVisible else { return }
        scroll.returns = false
        scroll.limits = min(room - length, 0)...0
    }
}
