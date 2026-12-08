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

    /// Where the far end of a row's soft edge is, in points from where the row starts, as Music
    /// moves it (LyricsX, macOS 27.3): nowhere before the row's first syllable; as each syllable
    /// starts, on from wherever it is to that syllable's step, at an even pace over the syllable's
    /// own time; at `full` once the row's last syllable has ended. A syllable with no time of its
    /// own is never a step: Music only moves on while a syllable is being sung.
    static func sweep(_ steps: [Step], full: Double, at time: Double) -> Double {
        guard let first = steps.first, time >= first.start else { return 0 }
        if time >= steps.map(\.end).max() ?? first.end { return full }
        var from = 0.0, to = 0.0, start = 0.0, length = 0.0
        func place(at moment: Double) -> Double {
            length > 0 ? from + (to - from) * min(max((moment - start) / length, 0), 1) : to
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
/// lines and their timing are the app's, and nothing is sent anywhere. For other players, they're
/// from LRCLIB (lrclib.net), a free, open lyrics database: only the song's title, artist, album and
/// length are sent, and nothing with Lyrics turned off in Settings.
@MainActor
final class LyricsStore: ObservableObject {
    static let shared = LyricsStore()

    /// Holds the made-up song's lyrics, for the welcome tour, and looks nothing up.
    private var isDemo = false

    init() {}

    convenience init(demo lyrics: TimedLyrics, credits: Credits) {
        self.init(demoContent: .timed(lyrics), credits: credits)
    }

    /// An isolated presentation of any lyric state, without looking up a song or its credits.
    init(demoContent content: Content, credits: Credits = Credits()) {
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
    }

    /// Who wrote the song, shown after the last line.
    struct Credits: Equatable {
        var writers: String?
    }

    @Published private(set) var content = Content.none
    @Published private(set) var credits = Credits()
    private var track = ""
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
    func load(title: String, artist: String, album: String, duration: Double, composer: String, app: String?, songID: Int? = nil) {
        guard !isDemo else { return }
        let fromApp = AppLyrics.reads(app)
        // Versions of a song differ in length, and in timing: each is its own, and so is each app's.
        let track = [title, artist, String(Int(duration.rounded())), fromApp ? app ?? "" : ""].joined(separator: "\u{1F}")
        let due = unanswered.map { $0.track == track && Date.now >= $0.retry } ?? false
        guard track != self.track || due else { return }
        self.track = track
        unanswered = nil
        task?.cancel()
        creditsTask?.cancel()
        let identifiable = !title.isEmpty && !artist.isEmpty
        if !composer.isEmpty {
            credits = Credits(writers: composer)
        } else if let cached = creditsCache[track] {
            credits = cached
        } else {
            credits = Credits()
            if identifiable {
                creditsTask = Task {
                    let writers = await MotionArtworkStore.songwriters(title: title, artist: artist, album: album)
                    guard !Task.isCancelled, self.track == track else { return }
                    let found = Credits(writers: writers)
                    creditsCache[track] = found
                    credits = found
                }
            }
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
                let found = await AppLyrics.find(app: app, songID: songID, title: title, artist: artist, duration: duration)
                guard !Task.isCancelled, self.track == track else { return }
                // None kept, as when the app couldn't fetch them offline: none to show. The app may
                // still fetch them, as when its own lyrics are opened, so they're looked for again later.
                content = found ?? .unavailable
                if let found { cache[track] = found } else { unanswered = (track, .now + Self.retryAfter) }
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

    let isVisible: Bool
    /// Where the line being sung is centered, from this view's top: level with the notch's middle.
    let middle: CGFloat

    var body: some View {
        let request = isVisible ? [nowPlaying.title, nowPlaying.artist] : []
        // Apple Music marks a break in the singing with its dots; every other player, with a note.
        let notes = nowPlaying.appBundleID != PlayerScripting.music
        // Lyric content dims while paused; availability and error messages stay readable.
        let kept = nowPlaying.hasMedia && !nowPlaying.isPlaying ? PausedLook.kept : 1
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
                        .opacity(kept)
                    case .plain(let lines):
                        PlainLyricsView(lines: lines, credits: store.credits, isVisible: isVisible)
                            .opacity(kept)
                    case .loading where notes:
                        LoadingDots(breathing: isVisible, note: true)
                            .position(x: proxy.size.width / 2, y: middle)
                    case .loading:
                        LoadingDots(breathing: isVisible)
                            .position(x: proxy.size.width / 2, y: middle)
                    case .instrumental, .unavailable:
                        message(String(localized: "No lyrics available for this song"))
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
        .animation(.easeInOut(duration: 0.4), value: kept)
        // A little apart from the player, the padding in from the notch's edge.
        .padding(.leading, 12)
        .padding(.trailing, PlayerLayout.padding)
        .onChange(of: request, initial: true) {
            if isVisible {
                built = true
                nowPlaying.loadLyrics()
            }
        }
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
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
    /// The welcome tour's song loads its own, once its length is known: asked for sooner, with the
    /// wrong length, the words wouldn't match it.
    func loadLyrics() {
        guard !isDemo else { return }
        lyricsStore.load(
            title: title, artist: artist, album: album, duration: duration,
            composer: composer, app: appBundleID, songID: songID)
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

    static func blur(distance: Int) -> CGFloat {
        guard distance != 0 else { return 0 }
        let step = distance > 0 ? distance : 1 - distance
        return (1.4 + 2 * CGFloat(step)) * capHeight / 72
    }

    /// A blur between those of two neighboring distances, for a line on its way from one to the
    /// next.
    static func blur(distance: Double) -> CGFloat {
        let below = distance.rounded(.down)
        let t = CGFloat(distance - below)
        return blur(distance: Int(below)) * (1 - t) + blur(distance: Int(below) + 1) * t
    }

    /// How quickly a line lights and sharpens as it starts to be sung, and dims and softens after.
    static let lighting = 0.18
    /// Lines not being sung are a touch smaller, as Apple Music's (LyricsX's `deselectedTransform`,
    /// read from Music on macOS 27.3).
    static let unsungScale: CGFloat = 0.98
    /// Lines fade in and out softly at the top and bottom edges: at the top through the gap above
    /// them, so a long line being sung, which reaches right up to that edge, stays whole, and at the
    /// bottom over a quarter of the height. It stays open past the sides, so a blurred letter's soft
    /// edge is never cut off.
    static func edges(fadingBottom: Bool) -> some View {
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
                stops: steps.map { .init(color: .black.opacity(fadingBottom ? 1 - $0.eased : 1), location: 0.75 + 0.25 * $0.t) },
                startPoint: .top, endPoint: .bottom)
        }
        .padding(.top, -LyricsView.gap)
        .padding(.horizontal, -16)
    }

    /// Each line below the one being sung sets off this long after the one above it (`lineDelay`).
    static let lineDelay = 0.05
}

/// Where each line is, and how lit, as the lines move on from one being sung to the next: worked
/// out every frame from the time since each began to change, as Apple Music moves its line layers,
/// on its line-change spring (LyricsX's `lineChangeSpringTimingParametersValues`: mass 1, stiffness
/// 100, damping 18). Left to SwiftUI's own spring inside the lyrics' every-frame timeline, the lines
/// jumped in an eighth of a second instead (filmed 2026-11-30). Not observed: it's changed while
/// the view is being drawn, and only read there.
final class LyricsMotion {
    /// A value moving to another on the spring, from where it was and how fast it was going.
    struct Glide {
        var to: CGFloat
        var from: CGFloat
        var velocity: CGFloat = 0
        var start: Date
        var delay: Double = 0

        static let omega = (100.0 / 1.0).squareRoot()
        static let zeta = 18.0 / (2 * (100.0 * 1.0).squareRoot())
        static let damped = omega * (1 - zeta * zeta).squareRoot()

        func value(at now: Date) -> (place: CGFloat, velocity: CGFloat) {
            let t = now.timeIntervalSince(start) - delay
            guard t > 0 else { return (from, delay > 0 ? 0 : velocity) }
            let a = Double(from - to)
            let b = (Double(velocity) + Self.zeta * Self.omega * a) / Self.damped
            let fade = exp(-Self.zeta * Self.omega * t)
            let (cosine, sine) = (cos(Self.damped * t), sin(Self.damped * t))
            let place = Double(to) + fade * (a * cosine + b * sine)
            let speed = fade * ((b * Self.damped - Self.zeta * Self.omega * a) * cosine - (a * Self.damped + Self.zeta * Self.omega * b) * sine)
            return (CGFloat(place), CGFloat(speed))
        }
    }

    /// A value easing out to another over a fixed time.
    struct Fade {
        var to: Double
        var from: Double
        var start: Date
        var duration: Double

        func value(at now: Date) -> Double {
            let t = min(max(now.timeIntervalSince(start) / duration, 0), 1)
            let eased = 1 - (1 - t) * (1 - t)
            return from + (to - from) * eased
        }
    }

    private var places: [Int: Glide] = [:]
    private var lights: [Int: Fade] = [:]
    private var distances: [Int: Fade] = [:]
    private var current: Int?
    private var focus: Int?

    /// Sets each line off for where it's to be now, when that's changed: the one that was being sung
    /// and those above it at once, and each below it a moment after the one above, as filmed in
    /// Apple Music (2026-11-30: 0, 51, 120 and 177 ms).
    func follow(current: Int, focus: Int, targets: [Int: CGFloat], still: Bool, at now: Date) {
        let moved = current != self.current
        let leaving = self.focus ?? focus
        self.current = current
        self.focus = focus
        func delay(_ index: Int) -> Double { moved && !still ? Double(max(index - leaving, 0)) * LyricsStyle.lineDelay : 0 }
        for (index, target) in targets {
            guard let glide = places[index], glide.to != target else { continue }
            let (place, velocity) = still ? (target, 0) : glide.value(at: now)
            let delay = delay(index)
            places[index] = Glide(to: target, from: place, velocity: delay > 0 ? 0 : velocity, start: now, delay: delay)
        }
        // Coming into the range, a line moves along with its nearest neighbor already there.
        let known = places.filter { targets[$0.key] != nil }
        for (index, target) in targets where places[index] == nil {
            let neighbor = known.keys.min { abs($0 - index) < abs($1 - index) }
            let shift = neighbor.flatMap { k in known[k].map { $0.value(at: now).place - $0.to } } ?? 0
            places[index] = Glide(to: target, from: still ? target : target + shift, start: now, delay: delay(index))
        }
        for index in places.keys where targets[index] == nil { places[index] = nil }
        // Before the song reaches any, the first is as sharp as one being sung, though not lit.
        let sharpest = current < 0 ? focus : current
        for index in targets.keys {
            let lit = index == current ? 1.0 : 0
            let distance = Double(index - sharpest)
            if lights[index]?.to != lit {
                let from = lights[index]?.value(at: now) ?? lit
                lights[index] = Fade(to: lit, from: still ? lit : from, start: now, duration: LyricsStyle.lighting)
            }
            if distances[index]?.to != distance {
                let from = distances[index]?.value(at: now) ?? distance
                distances[index] = Fade(to: distance, from: still ? distance : from, start: now, duration: LyricsStyle.lighting)
            }
        }
        for index in lights.keys where targets[index] == nil {
            lights[index] = nil
            distances[index] = nil
        }
    }

    func place(_ index: Int, at now: Date) -> CGFloat? { places[index]?.value(at: now).place }
    /// 1 while it's sung, 0 when it isn't, and between as it changes.
    func light(_ index: Int, at now: Date) -> Double { lights[index]?.value(at: now) ?? 0 }
    /// How many lines away from the one being sung, on its way from one count to the next.
    func distance(_ index: Int, at now: Date) -> Double? { distances[index]?.value(at: now) }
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
            let current = TimedLyrics.current(in: entries, at: position)
            let focus = focus(current)
            let shown = max(focus - 3, 0)..<min(focus + 9, entries.count)
            let now = context.date
            let _ = motion.follow(
                current: current, focus: focus,
                targets: Dictionary(uniqueKeysWithValues: shown.map { ($0, offset(of: $0, focus: focus, current: current)) }),
                still: reduceMotion, at: now)
            ZStack(alignment: .topLeading) {
                ForEach(shown, id: \.self) { index in
                    let y = motion.place(index, at: now) ?? offset(of: index, focus: focus, current: current)
                    entry(index, current: current, time: time, now: now)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            heights[index] = $0
                        }
                        .blur(radius: edgeBlur(atY: y + size(index, current: current) / 2))
                        .offset(y: y)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Each line's lines are their own then, the last ones fading out as these fade in.
            .id(reduceMotion ? current : 0)
            .transition(.opacity)
            .animation(reduceMotion ? .easeInOut(duration: 0.3) : nil, value: current)
        }
        // Nothing follows the credits, so they're never faded.
        .mask { LyricsStyle.edges(fadingBottom: !showsCredits) }
        .onChange(of: isVisible, initial: true) { keys?.hasLines = isVisible }
        .onDisappear { keys?.hasLines = false }
        .onChange(of: keys?.lineSteps) { old, new in
            if let old, let new { choose(by: new - old) }
        }
        .onChange(of: keys?.presses) {
            guard keys?.focus == .line, let line = ringed(current: nowCurrent) else { return }
            nowPlaying.seek(to: entries[line].start)
            chosen = nil
        }
        .onChange(of: keys?.focus) { if keys?.focus != .line { chosen = nil } }
    }

    private var nowCurrent: Int { TimedLyrics.current(in: entries, at: nowPlaying.position(at: .now)) }

    private func isLine(_ index: Int) -> Bool {
        if case .line = entries[index].item { return true }
        return false
    }

    /// The line the ring is on: the one moved to, or the one being sung or next to be.
    private func ringed(current: Int) -> Int? {
        let start = max(chosen ?? focus(current), focus(current))
        return (start..<entries.count).first(where: isLine)
    }

    /// The arrows, from line to line of those that can be seen, as those are the ones to click.
    private func choose(by step: Int) {
        let current = nowCurrent, focus = focus(current)
        guard var index = ringed(current: current), step != 0 else { return }
        let way = step > 0 ? 1 : -1
        for _ in 0..<abs(step) {
            guard let next = stride(from: index + way, to: way > 0 ? entries.count : focus - 1, by: way).first(where: isLine),
                offset(of: next, focus: focus, current: current) + size(next, current: current) <= height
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
    @ViewBuilder private func entry(_ index: Int, current: Int, time: Double, now: Date) -> some View {
        let entry = entries[index]
        switch entry.item {
        case .line(let text):
            line(text, syllables: entry.syllables, time: time, index: index, current: current, now: now)
                .contentShape(Rectangle())
                .onTapGesture { nowPlaying.seek(to: entry.start) }
                .notchControl(enabled: isVisible)
                .overlay {
                    if keys?.focus == .line, ringed(current: current) == index {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.white, lineWidth: 2)
                            .padding(-5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Goes to this line")
                .accessibilityAction { nowPlaying.seek(to: entry.start) }
        case .credits:
            CreditsView(credits: credits)
        case .interlude where notes:
            // A line of the lyrics like any other, lit while the singing waits.
            line("♪", index: index, current: current, now: now)
                .accessibilityHidden(true)
        case .interlude:
            // The wait before the first line is there from 0:00, rather than fading in as the song
            // starts: paused at the very start, it would never show. The dots come and go as the
            // pause is taken up and the next line is.
            let taken = TimedLyrics.taken(entry)
            let ends = index + 1 < entries.count ? TimedLyrics.taken(entries[index + 1]) : entry.end - TimedLyrics.lead
            InterludeDots(
                elapsed: time - TimedLyrics.lead - taken, length: max(ends, taken) - taken, isCurrent: index == current,
                appears: entry.start > 0)
        }
    }

    /// Bright, sharp and full size while sung; the surrounding lines keep their ink as they soften
    /// and move, a touch smaller. A line timed by the syllable lights a syllable at a time, as each
    /// is sung.
    private func line(_ text: String, syllables: [TimedLyrics.Syllable] = [], time: Double = 0, index: Int, current: Int, now: Date) -> some View {
        let light = motion.light(index, at: now)
        let distance = motion.distance(index, at: now) ?? Double(index - (current < 0 ? focus(current) : current))
        return Text(text)
            .font(LyricsStyle.font)
            .foregroundStyle(.white.opacity(syllables.isEmpty ? LyricsStyle.dim + (1 - LyricsStyle.dim) * light : 1))
            // Only the line being sung changes from frame to frame; the rest stay as they're drawn.
            .textRenderer(
                SungLine(
                    syllables: syllables, time: light > 0 && !syllables.isEmpty ? time : 0, light: syllables.isEmpty ? 0 : light,
                    still: reduceMotion)
            )
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(reduceMotion ? 1 : LyricsStyle.unsungScale + (1 - LyricsStyle.unsungScale) * light, anchor: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .blur(radius: LyricsStyle.blur(distance: distance))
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
    private func focus(_ current: Int) -> Int {
        var focus = max(current, 0)
        while focus < entries.count - 1, size(focus, current: current) == 0 { focus += 1 }
        return focus
    }

    /// A pause's dots only take room while they're on; the note keeps its place as a line does.
    /// A line's height is worked out from its text before it's ever drawn, so nothing jumps when it
    /// appears.
    private func size(_ k: Int, current: Int) -> CGFloat {
        switch entries[k].item {
        case .interlude where notes: return heights[k] ?? Self.measure("♪", width: width)
        case .interlude: return k == current ? InterludeDots.height : 0
        case .credits: return heights[k] ?? 44
        case .line(let text): return heights[k] ?? Self.measure(text, width: width)
        }
    }

    private static func measure(_ text: String, width: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: LyricsStyle.size, weight: .bold)
        return ceil(
            (text as NSString).boundingRect(
                with: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font]
            ).height)
    }

    /// The line being sung is centered on the anchor; the rest stack above and below it.
    private func offset(of index: Int, focus: Int, current: Int) -> CGFloat {
        func size(_ k: Int) -> CGFloat { self.size(k, current: current) }
        func room(_ k: Int) -> CGFloat { size(k) > 0 ? size(k) + LyricsStyle.spacing : 0 }
        // Centered on the anchor, but kept whole inside the space when it's tall, like the credits.
        var y = min(max(anchor - size(focus) / 2, 0), max(height - size(focus), 0))
        if index >= focus {
            for k in focus..<index { y += room(k) }
        } else {
            for k in index..<focus { y -= room(k) }
        }
        return y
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
    /// With Reduce Motion on, the syllables don't rise.
    var still = false

    /// Music's soft edge is 30 points wide and its syllables rise 2 points, at its lyrics' 26-point
    /// type (`lineProgressionGradientFeather`, `syllableLift`, at the large title size): as much
    /// for the notch's smaller type.
    static let feather = 30 * LyricsStyle.size / 26
    static let rise = 2 * LyricsStyle.size / 26

    /// One syllable's glyphs on a row, and how far across the row they span.
    private struct Piece {
        let syllable: Int
        var slices: [Text.Layout.RunSlice] = []
        var minX = CGFloat.infinity
        var maxX = -CGFloat.infinity
    }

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
                let edge = TimedLyrics.sweep(steps, full: full, at: time)
                // The letters between the syllables go with the lead vocals, or the only vocals there.
                let others = kind == (groups[0].isEmpty ? 1 : 0) ? loose : []
                func drawGroup(opacity: Double, in context: GraphicsContext) {
                    Self.draw(others, raised: 0, opacity: opacity, in: context)
                    for piece in order {
                        let raised = still ? 0 : rest * TimedLyrics.lift(since: time - times[piece.syllable]!.start) * light
                        Self.draw(piece.slices, raised: raised, opacity: opacity, in: context)
                    }
                }
                // Nothing lit yet, or all of it: drawn once.
                guard edge > 0, edge < full else {
                    drawGroup(opacity: edge > 0 ? lit : unlit, in: context)
                    continue
                }
                // Dim, then lit as far as the edge: solid, then fading out over the edge's width.
                drawGroup(opacity: unlit, in: context)
                let from = isBackward ? origin - edge + Self.feather : origin + edge - Self.feather
                let to = isBackward ? origin - edge : origin + edge
                var swept = context
                swept.clipToLayer { mask in
                    mask.fill(
                        Path(CGRect(x: -10_000, y: -10_000, width: 20_000, height: 20_000)),
                        with: .linearGradient(
                            Gradient(colors: [.white, .white.opacity(0)]), startPoint: CGPoint(x: from, y: 0),
                            endPoint: CGPoint(x: to, y: 0)))
                }
                drawGroup(opacity: light, in: swept)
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
        let look = Self.look(elapsed: elapsed, length: length, appears: appears)
        Group {
            if note {
                Text(verbatim: "♪")
                    .font(LyricsStyle.font)
                    .foregroundStyle(.white.opacity(LyricsStyle.dim + (1 - LyricsStyle.dim) * (lights ? Self.lit(elapsed: elapsed, length: length) : 0)))
                    .fixedSize()
            } else {
                HStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { dot in
                        let lit = lights ? Self.lit(dot, elapsed: elapsed, length: length) : 0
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
    static func lit(_ dot: Int, elapsed: Double, length: Double) -> Double {
        let window = max(length - lead - tail, 0.3)
        let turn = window / 3
        let t = (elapsed - lead - Double(dot) * turn) / min(lighting, turn)
        return easeInOut(min(max(t, 0), 1))
    }

    /// The three's size and opacity at a moment of the pause.
    static func look(elapsed: Double, length: Double, appears: Bool = true) -> (scale: CGFloat, opacity: Double) {
        let appearing = appears ? min(max(elapsed / 0.3, 0), 1) : 1
        let breathing = max(length - tail, 0)
        var scale: CGFloat
        if !length.isFinite || elapsed < breathing {
            // Whole breaths, from small to full and back, filling the time before the tail.
            let cycle = length.isFinite ? breathing / max((breathing / breath).rounded(.down), 1) : breath
            let phase = elapsed / max(cycle, 0.1)
            scale = smallest + (1 - smallest) * CGFloat((1 - cos(2 * .pi * phase)) / 2)
        } else {
            scale = smallest + (1 - smallest) * CGFloat(easeInOut(min((elapsed - breathing) / swell, 1)))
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

/// Lyrics without times: read through by scrolling.
private struct PlainLyricsView: View {
    let lines: [String]
    let credits: LyricsStore.Credits
    let isVisible: Bool

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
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
        }
        // Up into the gap, for the lines to fade away through it as they're scrolled.
        .padding(.top, -LyricsView.gap)
        .mask { LyricsStyle.edges(fadingBottom: true) }
        .notchControl(enabled: isVisible)
    }
}
