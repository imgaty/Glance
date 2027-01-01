//
//  AppLyrics.swift
//  Glance
//
//  Created by Gaty on 08/12/2026.
//

import CryptoKit
import Foundation
import SQLite3
import os

/// The lyrics Music and Spotify fetch for the song they play, read from where each app keeps them
/// on the Mac, so the notch shows the same lines, timed the same, as the app. Both keep what their
/// own servers say in a cache of their own. Spotify asks for a song's lyrics as it starts, for the
/// lyrics button that's always in its player, whether or not its lyrics are open. Music asks only
/// while its lyrics are open, or as macOS asks it for its song with them, which Glance has it do
/// (see `MusicLyrics.ask`). Glance itself sends nothing anywhere: only those files are read, and a
/// song the app has no lyrics for, as one it couldn't fetch them for while offline, has none here
/// either. Read on macOS 27.3 and 27.4, with Music 1.7.3 and Spotify 1.3.14.
enum AppLyrics {
    /// Whether the app's own lyrics are the ones shown for what it plays.
    static func reads(_ app: String?) -> Bool { app == PlayerScripting.music || app == PlayerScripting.spotify }

    /// How long to wait for the app to fetch a song's lyrics, in seconds. Music asks as the song
    /// starts, a moment before the system says it has, and Spotify as it starts; both are kept within
    /// a second.
    static let patience = 6.0
    /// How often to look again while waiting.
    static let interval = 0.5
    /// How long Spotify has known whether a track has lyrics, in seconds, before it's believed to have
    /// none when it hasn't asked for them. It asks right after it learns there are some: 0.15 s later
    /// at the median, of 2,301 tracks in a cache read on 2026-12-17.
    static let spotifyQuiet = 1.5
    /// How often to look for lyrics the app fetched after `find` gave up, in seconds.
    static let lateInterval = 2.0
    /// When to have Music ask again then, by how many of those looks: at once, and after half a minute and a minute, as the
    /// Mac may have been offline.
    static let lateAsks: Set<Int> = [0, 15, 30]

    /// The playing app's lyrics for the song: nil if it has none kept for it, within `patience`.
    nonisolated static func find(
        app: String, songID: Int?, title: String, artist: String, duration: Double, musicCache: URL = MusicLyrics.cache,
        ask: @escaping MusicLyrics.Ask = MusicLyrics.ask
    ) async -> LyricsStore.Content? {
        let start = Date.now
        var spotifyTrack: SpotifyLyrics.Track?
        // Music is asked once, and then the ids it may look for them by are known.
        var asking: Task<Void, Never>?
        let ids = OSAllocatedUnfairLock(initialState: [Int]())
        defer { asking?.cancel() }
        while !Task.isCancelled {
            if app == PlayerScripting.music {
                for id in MusicLyrics.ids(songID, ids.withLock { $0 }) {
                    if let found = MusicLyrics.lyrics(songID: id, title: title, artist: artist, duration: duration, in: musicCache) { return found }
                }
                asking = asking ?? Task {
                    let all = await ask(title)
                    ids.withLock { $0 = all }
                }
            } else {
                if spotifyTrack == nil { spotifyTrack = await SpotifyLyrics.playingTrack(titled: title) }
                if let track = spotifyTrack {
                    if let found = SpotifyLyrics.lyrics(of: track, duration: duration) { return found }
                    // Spotify asks for a track's lyrics only once it has learned it has some. Learned a
                    // while ago, and none asked for since, it has none.
                    if let learned = SpotifyLyrics.learned(about: track),
                        Date.now.timeIntervalSince(max(learned, start)) >= spotifyQuiet
                    {
                        break
                    }
                } else if Date.now.timeIntervalSince(start) >= spotifyQuiet {
                    // Glance may not ask Spotify, which hasn't said what it plays since Glance opened.
                    break
                }
            }
            guard Date.now.timeIntervalSince(start) < patience else { break }
            try? await Task.sleep(for: .seconds(interval))
        }
        // A cache entry under a name Glance doesn't expect: the replies Spotify wrote since the song
        // started, whatever their names.
        guard !Task.isCancelled, let track = spotifyTrack else { return nil }
        return SpotifyLyrics.lyrics(of: track, duration: duration, scanningSince: start.addingTimeInterval(-60))
    }

    /// Lyrics the app fetched after `find` gave up, looked for every `lateInterval` seconds until
    /// there are some or the task is cancelled: late, as when the app was slow or offline, or asked
    /// only when its own lyrics were opened.
    nonisolated static func late(
        app: String, songID: Int?, title: String, artist: String, duration: Double, musicCache: URL = MusicLyrics.cache,
        ask: @escaping MusicLyrics.Ask = MusicLyrics.ask
    ) async -> LyricsStore.Content? {
        var spotifyTrack: SpotifyLyrics.Track?
        var looks = 0, ids: [Int] = []
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(lateInterval))
            guard !Task.isCancelled else { break }
            if app == PlayerScripting.music {
                if lateAsks.contains(looks) { ids = await ask(title) }
                looks += 1
                for id in MusicLyrics.ids(songID, ids) {
                    if let found = MusicLyrics.lyrics(songID: id, title: title, artist: artist, duration: duration, in: musicCache) { return found }
                }
            } else {
                if spotifyTrack == nil { spotifyTrack = await SpotifyLyrics.playingTrack(titled: title) }
                if let track = spotifyTrack, let found = SpotifyLyrics.lyrics(of: track, duration: duration) { return found }
            }
        }
        return nil
    }
}

// MARK: - Music

/// Music's lyrics, from Apple's catalog. With its lyrics open, Music asks the catalog about a song
/// (`amp-api.music.apple.com/v1/catalog/{storefront}/songs?filter[equivalents]={id}&include=syllable-lyrics`),
/// and asked for its song with its lyrics by macOS, for the lyrics alone (`MPStoreLyricsRequest`,
/// whose reply is its `ttml`). It keeps the reply in its URL cache: `Cache.db` lists each request and
/// where its reply is, usually a file under `fsCachedData`. The reply holds the song's lyrics as
/// TTML, timed by the line or by the word. The request names the song by its catalog id, which the
/// system's Now Playing gives too (`kMRMediaRemoteNowPlayingInfoiTunesStoreIdentifier`).
enum MusicLyrics {
    /// Has Music ask Apple for the lyrics of the song it plays, if that's the one of this title, and says which ids it may
    /// do so by; none if nobody is there to ask.
    typealias Ask = @Sendable (_ title: String) async -> [Int]
    static let ask: Ask = { title in await asker.withLock({ $0 })?(title) ?? [] }
    /// The helper that reads what's playing, once it runs (see `NowPlaying.askForLyrics`).
    static let asker = OSAllocatedUnfairLock<Ask?>(initialState: nil)

    static var cache: URL { FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Caches/com.apple.Music") }

    /// The id macOS gives for the song, if it gives one, and the others.
    nonisolated static func ids(_ songID: Int?, _ others: [Int]) -> [Int?] { [songID] + others.filter { $0 != songID }.map { $0 } }

    /// What Music fetched for the song, found by its catalog id, or without one by its title, artist
    /// and length; nil if Music keeps nothing for it.
    nonisolated static func lyrics(songID: Int?, title: String, artist: String, duration: Double, in folder: URL = cache) -> LyricsStore.Content? {
        let needle = songID.map(String.init) ?? ""
        for reply in replies(containing: needle, limit: songID == nil ? 40 : 8, in: folder) {
            if let found = content(ofReply: reply.body, key: reply.key, songID: songID, title: title, artist: artist, duration: duration) {
                return found
            }
        }
        return nil
    }

    /// The words of a picture's song, from what Music fetched when it last played here. Music lets go
    /// of it within hours, so it's kept in `kept`, on this Mac only, for the next time.
    nonisolated static func pictured(title: String, artist: String, duration: Double, keptIn kept: URL, in folder: URL = cache) -> LyricsStore.Content? {
        let file = kept.appending(path: "\(artist) - \(title).lyrics".replacingOccurrences(of: "/", with: ":"))
        func timed(_ body: Data) -> LyricsStore.Content? {
            let found = content(ofReply: body, key: "", songID: nil, title: title, artist: artist, duration: duration)
            if case .timed = found { return found }
            return nil
        }
        for reply in replies(containing: "", limit: 40, in: folder) {
            guard let found = timed(reply.body) else { continue }
            try? FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
            try? reply.body.write(to: file)
            return found
        }
        return (try? Data(contentsOf: file)).flatMap(timed)
    }

    /// The catalog replies Music keeps whose request mentions lyrics and `needle`, newest first.
    nonisolated static func replies(containing needle: String, limit: Int, in folder: URL) -> [(key: String, body: Data)] {
        guard folder != cache || MusicLibraryAccess.isAllowed else { return [] }
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        // Read only, and alongside Music, which writes to it as it plays.
        guard sqlite3_open_v2(folder.appending(path: "Cache.db").path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        sqlite3_busy_timeout(database, 200)
        let query = """
            SELECT r.request_key, d.isDataOnFS, d.receiver_data
            FROM cfurl_cache_response r JOIN cfurl_cache_receiver_data d ON d.entry_ID = r.entry_ID
            WHERE r.request_key LIKE 'https://%.apple.com/%'
                AND r.request_key LIKE '%lyrics%' AND instr(r.request_key, ?1) > 0
            ORDER BY r.entry_ID DESC LIMIT ?2
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else { return [] }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, needle, -1, transient)
        sqlite3_bind_int(statement, 2, Int32(limit))
        var found: [(key: String, body: Data)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let key = sqlite3_column_text(statement, 0).map({ String(cString: $0) }) else { continue }
            let stored = sqlite3_column_blob(statement, 2).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(statement, 2))) } ?? Data()
            if sqlite3_column_int(statement, 1) != 0 {
                // The name of the file holding the reply.
                let name = (String(decoding: stored, as: UTF8.self) as NSString).lastPathComponent
                guard !name.isEmpty, let body = try? Data(contentsOf: folder.appending(path: "fsCachedData").appending(path: name)) else { continue }
                found.append((key, body))
            } else {
                found.append((key, stored))
            }
        }
        return found
    }

    /// The song's lyrics in a catalog reply: `.unavailable` if the catalog says it has none, nil if
    /// the reply is about another song or doesn't hold them.
    nonisolated static func content(
        ofReply body: Data, key: String, songID: Int?, title: String, artist: String, duration: Double
    ) -> LyricsStore.Content? {
        let asked = songID.map { asks(key, about: $0) } ?? false
        let read = (try? JSONSerialization.jsonObject(with: body)) ?? (try? PropertyListSerialization.propertyList(from: body, format: nil))
        guard let reply = read as? [String: Any] else { return nil }
        // Of the lyrics alone.
        if asked, let ttml = reply["ttml"] as? String { return MusicTTML.content(ttml, duration: duration) }
        guard let resources = reply["data"] as? [[String: Any]] else { return nil }
        for resource in resources {
            let attributes = resource["attributes"] as? [String: Any] ?? [:]
            if let type = resource["type"] as? String, type.hasSuffix("lyrics") {
                // A reply about the lyrics themselves, as `/songs/{id}/syllable-lyrics`.
                guard asked, let ttml = ttml(in: attributes) else { continue }
                return MusicTTML.content(ttml, duration: duration)
            }
            let id = (resource["id"] as? String).flatMap { Int($0) }
            let isSong =
                songID.map { asked || id == $0 }
                ?? LyricsMatch.matches(
                    title: title, artist: artist, duration: duration,
                    recordTitle: attributes["name"] as? String, recordArtist: attributes["artistName"] as? String,
                    recordDuration: (attributes["durationInMillis"] as? Double).map { $0 / 1000 })
            guard isSong else { continue }
            if attributes["hasLyrics"] as? Bool == false { return .unavailable }
            let relationships = resource["relationships"] as? [String: Any] ?? [:]
            for name in ["syllable-lyrics", "lyrics"] {
                let lyrics = ((relationships[name] as? [String: Any])?["data"] as? [[String: Any]])?.first
                if let ttml = (lyrics?["attributes"] as? [String: Any]).flatMap(ttml(in:)),
                    let content = MusicTTML.content(ttml, duration: duration)
                {
                    return content
                }
            }
        }
        return nil
    }

    /// Whether a request asks about the song: `filter[equivalents]={id}`, `/songs/{id}`, or `id={id}`.
    nonisolated static func asks(_ key: String, about songID: Int) -> Bool {
        guard let components = URLComponents(string: key) else { return false }
        let id = String(songID)
        if components.path.split(separator: "/").contains(Substring(id)) { return true }
        return components.queryItems?.contains { $0.value?.split(separator: ",").contains(Substring(id)) == true } ?? false
    }

    /// The lyrics' TTML, in the language they're sung in.
    nonisolated private static func ttml(in attributes: [String: Any]) -> String? {
        (attributes["ttmlLocalizations"] as? String) ?? (attributes["ttml"] as? String)
    }

    /// Lyrics saved with a song, untimed; nil if there are no words in them.
    nonisolated static func content(saved text: String) -> LyricsStore.Content? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\r\n", with: "\n")
        return words.isEmpty ? nil : .plain(words.components(separatedBy: .newlines))
    }
}

/// Apple's lyrics TTML, as Music reads it: sections (`div`, a verse or a chorus) of lines (`p`),
/// each with when it's sung, who sings it (`ttm:agent`) and, timed by the word, its words in
/// `span`s. Background vocals are spans of their own, already in brackets: timed by the word, a
/// line's first are taken out of it for a row of their own, as Music shows them.
enum MusicTTML {
    /// A pause between two sections longer than this, in seconds, is a break in the singing, shown
    /// as three dots, as is a wait this long before the first section (from Music's lyrics parser
    /// on macOS 27.3: it inserts an instrumental section where the next section starts more than
    /// 7 seconds after the last one ended, counting from 0:00).
    static let instrumentalGap = 7.0
    /// After the last section, a break only if more than this is left of the song (the same parser:
    /// 120 seconds).
    static let instrumentalEnd = 120.0

    /// The lyrics, timed or not; nil if there are no lines.
    nonisolated static func content(_ ttml: String, duration: Double) -> LyricsStore.Content? {
        let reader = TTMLReader()
        let parser = XMLParser(data: Data(ttml.utf8))
        parser.delegate = reader
        guard parser.parse() else { return nil }
        let lines = reader.sections.flatMap(\.lines)
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }
        // Untimed lyrics, which Music shows to read through.
        guard reader.timing.lowercased() != "none", lines.contains(where: { $0.begin != nil }) else {
            return .plain(lines.map(\.text))
        }
        return .timed(
            TimedLyrics(
                entries: entries(
                    of: reader.sections, length: reader.length ?? duration, agents: reader.agents,
                    byWord: reader.timing.lowercased() == "word")))
    }

    /// Each line from its start to its end, on its singer's side, with the breaks Music adds between
    /// sections, and when Music moves on to each.
    nonisolated static func entries(
        of sections: [TTMLReader.Section], length: Double, agents: [String: String] = [:], byWord: Bool = false
    ) -> [TimedLyrics.Entry] {
        // Each with when its main vocals end, which the next waits on.
        var entries: [(entry: TimedLyrics.Entry, mainEnd: Double)] = []
        func pause(_ start: Double, _ end: Double) { entries.append((.init(start: start, end: end, item: .interlude), end)) }
        var lastEnd = 0.0
        var sides = Sides()
        for section in sections {
            let timed = section.lines.filter { $0.begin != nil && !$0.text.isEmpty }
            let begin = section.begin ?? timed.first?.begin ?? lastEnd
            let end = section.end ?? timed.compactMap { $0.end ?? $0.begin }.max() ?? begin
            // A section without lines is a break of its own.
            guard !timed.isEmpty else {
                if end > begin { pause(begin, end) }
                lastEnd = max(lastEnd, end)
                continue
            }
            if begin - lastEnd > instrumentalGap { pause(lastEnd, begin) }
            for line in timed {
                let start = line.begin ?? begin
                let finish = max(line.end ?? end, start)
                var entry = TimedLyrics.Entry(start: start, end: finish, item: .line(line.text), syllables: line.syllables)
                entry.trailing = sides.trailing(line, agents: agents)
                entry.backing = line.backing
                entries.append((entry, line.mainEnd ?? finish))
            }
            lastEnd = end
        }
        if length - lastEnd > instrumentalEnd { pause(lastEnd, length) }
        // Lines may overlap a little; the one sung last is the one lit.
        let sorted = entries.enumerated().sorted { ($0.element.entry.start, $0.offset) < ($1.element.entry.start, $1.offset) }.map(\.element)
        return changes(sorted.map(\.entry), mainEnds: sorted.map(\.mainEnd), byWord: byWord)
    }

    /// Which side Music sets each line on, by who sings it (LyricsX, macOS 27.3): the near one to
    /// start with; each time a person takes over from another person, the other side; a group on
    /// the near side and anyone else on the far one, without changing sides; a line without a
    /// singer on the side the last person was on.
    struct Sides {
        private var far = false
        private var person: String?

        /// Whether a line goes against the far side. `agents` are the singers' types, by id.
        mutating func trailing(_ line: TTMLReader.Line, agents: [String: String]) -> Bool {
            guard let agent = line.agent, let type = agents[agent] else { return far }
            switch type {
            case "person":
                if let person, person != agent { far.toggle() }
                person = agent
                return far
            case "group": return false
            case "other": return true
            default: return far
            }
        }
    }

    /// How far ahead of a line's start Music moves on to it: as long as its line-change spring
    /// (mass 1, stiffness 100, damping 18) takes to settle, Core Animation's `settlingDuration`
    /// (LyricsX's `SyncedLyricsManager`, macOS 27.3). For lyrics timed by the word, as long as the
    /// spring it picks by the gap before the line takes (see `TimedLyrics.Spring.lineChange(gap:)`).
    static let changeAhead = 0.8919687266339472
    /// How much of the line before has to be left of its main vocals before Music moves on from it,
    /// in seconds (`maxEndTimeOffset`).
    static let changeAllowance = 0.5

    /// When Music takes up each entry, as its lyrics play on (LyricsX's `SyncedLyricsManager`,
    /// macOS 27.3): `changeAhead` before it starts, but not before the one before has
    /// `changeAllowance` of its main vocals left, unless this one has started by then. The first is
    /// taken up as soon as it's that near, a break at the very start from the start. Timed by the
    /// word, each is taken up as far ahead as its own spring takes to settle, picked by the gap
    /// since the one before ended, or none for the first.
    ///
    /// A line that has started while the one before still has its half second left joins it: both
    /// are sung, on the usual spring. The earlier is let go as far ahead of its end as the next
    /// change takes, unless Music is already moving on from them all; they're then left together.
    /// Moving on, Music lights the rest of every line still being sung, from a quarter of a second
    /// before (`TimedLyrics.finishing`); one let go on its own isn't lit any further.
    nonisolated static func changes(_ entries: [TimedLyrics.Entry], mainEnds: [Double], byWord: Bool = false) -> [TimedLyrics.Entry] {
        var changed = entries
        // Those being sung, and how far the song has got.
        var sung: [Int] = []
        var moment = -Double.infinity
        func isLine(_ index: Int) -> Bool {
            if case .line = entries[index].item { return true }
            return false
        }
        func left(_ index: Int) -> Double { min(entries[index].end, mainEnds[index]) - changeAllowance }
        // Lets go of those being sung beside a later one that end before `limit`.
        func drop(ahead: Double, before limit: Double) {
            while sung.count > 1 {
                let at = entries[sung[0]].end - ahead
                guard at < limit else { return }
                moment = max(moment, at)
                changed[sung[0]].until = moment
                changed[sung[0]].finishes = .infinity
                sung.removeFirst()
            }
        }
        for index in changed.indices {
            let entry = entries[index]
            var ahead = changeAhead, spring: TimedLyrics.Spring?
            if byWord {
                let gap = sung.last.map { entry.start - entries[$0].end } ?? 0
                spring = .lineChange(gap: gap)
                ahead = spring?.settling ?? ahead
            }
            guard let last = sung.last else {
                moment = entry.start <= 0 ? 0 : entry.start - ahead
                changed[index].from = moment
                changed[index].spring = spring
                sung = [index]
                continue
            }
            let lines = isLine(last) && isLine(index)
            let ready = lines ? min(left(last), entry.start) : left(last)
            let from = max(entry.start - ahead, ready, moment)
            let joins = lines && from >= entry.start
            drop(ahead: ahead, before: joins ? from : from - TimedLyrics.finishing)
            moment = max(moment, from)
            changed[index].from = moment
            if joins {
                sung.append(index)
            } else {
                changed[index].spring = spring
                for old in sung {
                    changed[old].finishes = moment - TimedLyrics.finishing
                    if old != last { changed[old].until = moment }
                }
                sung = [index]
            }
        }
        // With nothing after it, Music lights the rest of the last as it would to move on from it.
        if let last = sung.last, isLine(last) {
            let finishes = left(last) - TimedLyrics.finishing
            drop(ahead: byWord ? TimedLyrics.Spring.lineChange(gap: 0).settling : changeAhead, before: finishes)
            for old in sung {
                changed[old].finishes = finishes
                if old != last { changed[old].until = .infinity }
            }
        }
        return changed
    }
}

/// Reads TTML's sections, lines and their times, and each line's syllables.
final class TTMLReader: NSObject, XMLParserDelegate {
    struct Line {
        var begin: Double?
        var end: Double?
        var text = ""
        /// Each syllable's place in `text` and its time, when the lyrics time each one.
        var syllables: [TimedLyrics.Syllable] = []
        /// When the main vocals end, leaving out background ones (Music's `primaryVocalsEndTime`),
        /// when the line has background vocals; otherwise the line's end.
        var mainEnd: Double?
        /// Who sings it, by the id of one of `TTMLReader.agents`.
        var agent: String?
        /// Its first background vocals, taken out of `text` for a row of their own, when the lyrics
        /// are timed by the word.
        var backing: TimedLyrics.Backing?
    }

    struct Section {
        var begin: Double?
        var end: Double?
        var lines: [Line] = []
    }

    /// `Word`, `Line` or `None`.
    private(set) var timing = ""
    /// Who sings, by id: `person`, `group` or `other`.
    private(set) var agents: [String: String] = [:]
    /// The song's length, as the lyrics have it.
    private(set) var length: Double?
    private(set) var sections: [Section] = []
    private var inBody = false
    private var line: Line?

    /// A span open around the words being read: its times, if it has them; whether it's background
    /// vocals; whether it isn't sung words, like a translation, which is left out.
    private struct Span {
        let id: Int
        let begin: Double?
        let end: Double?
        let background: Bool
        let skipped: Bool
    }

    /// A line's text as read, a stretch for each timed span and between them.
    private struct Piece {
        var text: String
        /// The innermost timed span it's in.
        let span: Int?
        let begin: Double?
        let end: Double?
        var background: Bool
        /// The outermost background vocals' span it's in.
        var backing: Int?
    }

    private var spans: [Span] = []
    private var pieces: [Piece] = []
    private var spanCount = 0

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        let begin = attributes["begin"].flatMap(Self.seconds), end = attributes["end"].flatMap(Self.seconds)
        switch element {
        case "tt":
            timing = attributes["itunes:timing"] ?? ""
        case "ttm:agent":
            if let id = attributes["xml:id"] { agents[id] = attributes["type"] ?? "" }
        case "body":
            inBody = true
            length = attributes["dur"].flatMap(Self.seconds)
        case "div" where inBody:
            sections.append(Section(begin: begin, end: end))
        case "p" where inBody:
            if sections.isEmpty { sections.append(Section()) }
            line = Line(begin: begin, end: end, agent: attributes["ttm:agent"])
            spans = []
            pieces = []
        case "span" where line != nil:
            let role = attributes["ttm:role"] ?? ""
            spanCount += 1
            spans.append(
                Span(
                    id: spanCount, begin: begin, end: end, background: role == "x-bg",
                    skipped: role == "x-translation" || role == "x-roman"))
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard line != nil, !spans.contains(where: \.skipped) else { return }
        let timed = spans.last { $0.begin != nil && $0.end != nil }
        if let last = pieces.last, last.span == timed?.id {
            pieces[pieces.count - 1].text += string
        } else {
            let backing = spans.first(where: \.background)?.id
            pieces.append(
                Piece(text: string, span: timed?.id, begin: timed?.begin, end: timed?.end, background: backing != nil, backing: backing))
        }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        switch element {
        case "span" where line != nil:
            if !spans.isEmpty { spans.removeLast() }
        case "p":
            guard var line, !sections.isEmpty else { break }
            Self.join(pieces, into: &line, splitting: timing.lowercased() == "word")
            sections[sections.count - 1].lines.append(line)
            self.line = nil
        case "body":
            inBody = false
        default:
            break
        }
    }

    /// The line's text and syllables, and when its main vocals end. `splitting`, the first
    /// background vocals are taken out of it, without their brackets, for a row of their own, as
    /// Music shows them (Apple's own TTML reader, MediaServices' `MSVLyricsTTMLParser`, run on macOS
    /// 27.3: "Hello there (ooh, yeah)" is "Hello there" over "ooh, yeah"); any after them it sings
    /// as part of the line, brackets and all. A line of nothing else keeps them.
    private static func join(_ pieces: [Piece], into line: inout Line, splitting: Bool) {
        var main = pieces
        if splitting, let first = pieces.first(where: { $0.backing != nil })?.backing {
            let lead = pieces.filter { $0.backing != first }
            if lead.contains(where: { $0.text.contains { !$0.isWhitespace } }) {
                main = lead.map { piece in
                    var piece = piece
                    piece.background = false
                    return piece
                }
                let backed = pieces.filter { $0.backing == first }
                let backing = Self.text(of: unbracketed(backed))
                if !backing.text.isEmpty {
                    // Over the line when they start before its first syllable does, as Music
                    // places them; with no syllable to go by, under it.
                    let starts = backed.compactMap(\.begin).min()
                    let sung = Self.text(of: main).syllables.first { !$0.background }?.start
                    line.backing = TimedLyrics.Backing(
                        text: backing.text, syllables: backing.syllables,
                        above: starts.map { $0 < (sung ?? 0) } ?? false)
                }
            }
        }
        (line.text, line.syllables) = Self.text(of: main)
        // Without background vocals the line's own end is when its singing stops.
        if pieces.contains(where: \.background) {
            line.mainEnd = line.syllables.filter { !$0.background }.map(\.end).max()
        }
    }

    /// Background vocals without the brackets around them, when they open and close with them:
    /// "(oh (yeah))" is "oh (yeah)", but "(ooh yeah" stays as it is, as Music shows them.
    private static func unbracketed(_ pieces: [Piece]) -> [Piece] {
        var pieces = pieces
        let whole = pieces.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let inked = pieces.indices.filter { pieces[$0].text.contains { !$0.isWhitespace } }
        guard whole.count >= 2, whole.hasPrefix("("), whole.hasSuffix(")"), let first = inked.first, let last = inked.last else {
            return pieces
        }
        if let open = pieces[first].text.firstIndex(where: { !$0.isWhitespace }) { pieces[first].text.remove(at: open) }
        if let close = pieces[last].text.lastIndex(where: { !$0.isWhitespace }) { pieces[last].text.remove(at: close) }
        return pieces
    }

    /// The pieces' text with runs of white space made one space, none at the ends, and where each
    /// timed span's letters are in it.
    private static func text(of pieces: [Piece]) -> (text: String, syllables: [TimedLyrics.Syllable]) {
        var text = "", length = 0, spaced = true, syllables: [TimedLyrics.Syllable] = []
        for piece in pieces {
            var first: Int?, last = 0
            for character in piece.text {
                if character.isWhitespace {
                    if !spaced {
                        text.append(" ")
                        length += 1
                        spaced = true
                    }
                } else {
                    first = first ?? length
                    text.append(character)
                    length += character.utf16.count
                    last = length
                    spaced = false
                }
            }
            if let first, let begin = piece.begin, let end = piece.end {
                var syllable = TimedLyrics.Syllable(range: first..<last, start: begin, end: max(end, begin))
                syllable.characters = piece.text.filter { !$0.isWhitespace }.count
                syllable.background = piece.background
                syllables.append(syllable)
            }
        }
        if text.hasSuffix(" ") { text.removeLast() }
        // How long the word each syllable is part of is: its letters up to the spaces either side.
        let units = Array(text.utf16), space = " ".utf16.first!
        for index in syllables.indices {
            var lower = syllables[index].range.lowerBound, upper = syllables[index].range.upperBound
            while lower > 0, units[lower - 1] != space { lower -= 1 }
            while upper < units.count, units[upper] != space { upper += 1 }
            syllables[index].wordCharacters = String(decoding: units[lower..<upper], as: UTF16.self).count
        }
        return (text, syllables)
    }

    /// TTML's clock times, "12.345", "1:02.345" or "1:02:03.4", or "12.3s", as seconds.
    static func seconds(_ text: String) -> Double? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("s") { text.removeLast() }
        var total = 0.0
        for part in text.split(separator: ":", omittingEmptySubsequences: false) {
            guard let value = Double(part) else { return nil }
            total = total * 60 + value
        }
        return text.isEmpty ? nil : total
    }
}

// MARK: - Spotify

/// Spotify's lyrics, from Musixmatch. As a track starts, Spotify's interface asks
/// `spclient.wg.spotify.com/color-lyrics/v2/track/{track}/image/{cover}?format=json&vocalRemoval=false&market=from_token`,
/// and its built-in browser (Chromium) keeps the reply in its disk cache, each in a file named
/// after the request. A reply is JSON, gzipped: the lines, each with when it starts, a line with a
/// note marking a break in the singing. A track without lyrics gets a reply too, saying not found.
enum SpotifyLyrics {
    static var cache: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Caches/com.spotify.client/Browser/Cache/Cache_Data")
    }

    /// The track playing, as Spotify's scripting names it.
    struct Track: Equatable {
        /// "spotify:track:ID"'s ID.
        let id: String
        /// The cover's address, which names the request too. Empty where only the track is known.
        let artwork: String
    }

    /// The track playing, if it's the one titled so: just as a song changes, Spotify's scripting may
    /// still name the one before, whose lyrics these aren't. Where Glance isn't allowed to ask, the
    /// one Spotify last announced (see `SpotifyAnnouncements`).
    nonisolated static func playingTrack(titled title: String) async -> Track? {
        let asked = PlayerRequest.track([PlayerEvents.Code.id, PlayerEvents.Code.artworkAddress, PlayerScripting.trackName])
        guard let reply = await PlayerScripting.ask(asked, of: PlayerScripting.spotify) else {
            return track(announced: SpotifyAnnouncements.shared.last, titled: title)
        }
        return track(fromReply: reply, titled: title)
    }

    /// The announced track, without its cover, if it's the one titled so.
    nonisolated static func track(announced: SpotifyAnnouncements.Song?, titled title: String) -> Track? {
        guard let announced, LyricsMatch.normalized(announced.title) == LyricsMatch.normalized(title) else { return nil }
        return Track(id: announced.id, artwork: "")
    }

    /// The scripting's reply, the track's id, cover and name, a line each.
    nonisolated static func track(fromReply reply: String, titled title: String) -> Track? {
        let parts = reply.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 3, LyricsMatch.normalized(parts[2...].joined(separator: "\n")) == LyricsMatch.normalized(title),
            let id = PlayerScripting.spotifyTrackID(parts[0])
        else { return nil }
        return Track(id: id, artwork: parts[1])
    }

    /// The track's lyrics as Spotify fetched them: `.unavailable` if Spotify was told it has none;
    /// nil if there's no reply for it. Without its cover, half of a request's name, they're looked for
    /// by the track alone, in `replies`. With `scanningSince`, files written since then are looked
    /// through too, for a request named some other way.
    nonisolated static func lyrics(
        of track: Track, duration: Double, in folder: URL = cache, replies: SpotifyReplies = .shared, scanningSince: Date? = nil
    ) -> LyricsStore.Content? {
        if track.artwork.isEmpty {
            let found = replies.files(about: track.id).compactMap { content(ofFile: $0, track: track.id, duration: duration) }
            return found.first { $0 != .unavailable } ?? found.first
        }
        for key in keys(of: track) {
            if let found = content(ofFile: folder.appending(path: fileName(of: key)), track: track.id, duration: duration) { return found }
        }
        guard let since = scanningSince,
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return nil }
        let written = files.compactMap { file -> (URL, Date)? in
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date >= since else { return nil }
            return (file, date)
        }
        for (file, _) in written.sorted(by: { $0.1 > $1.1 }) {
            if let found = content(ofFile: file, track: track.id, duration: duration) { return found }
        }
        return nil
    }

    /// When Spotify learned whether the track has lyrics, as it does for each track it plays before
    /// asking for them: the time its reply about the track was kept, whose `has_lyrics` says
    /// (`spclient.wg.spotify.com/metadata/4/track/{id}`, read from Spotify 1.3.12's code). nil if
    /// it hasn't learned.
    nonisolated static func learned(about track: Track, in folder: URL = cache) -> Date? {
        guard let hex = hexID(track.id) else { return nil }
        let key = "1/0/_dk_https://spotify.com https://spotify.com https://spclient.wg.spotify.com/metadata/4/track/\(hex)?market=from_token"
        let file = folder.appending(path: fileName(of: key))
        guard let data = try? Data(contentsOf: file), let entry = CacheEntry(data), entry.key == key, entry.status == 200 else { return nil }
        return (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// A track's id as Spotify's servers name it in a path: its 22 base-62 digits as a 128-bit
    /// number, in 32 hex digits.
    nonisolated static func hexID(_ id: String) -> String? {
        let digits = Array("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        guard id.count == 22 else { return nil }
        var bytes = [UInt8](repeating: 0, count: 16)
        for character in id {
            guard var carry = digits.firstIndex(of: character) else { return nil }
            for index in bytes.indices.reversed() {
                let value = Int(bytes[index]) * 62 + carry
                bytes[index] = UInt8(value & 0xff)
                carry = value >> 8
            }
            guard carry == 0 else { return nil }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// The requests Spotify makes for a track's lyrics. The cover comes as its address or as a
    /// `spotify:image:` name (both seen, a third of one and two of the other); its size is always
    /// the 640-pixel one.
    nonisolated static func keys(of track: Track) -> [String] {
        let name = URL(string: track.artwork)?.lastPathComponent ?? ""
        guard !name.isEmpty else { return [] }
        var images = [name]
        // Covers are named "ab67616d", then their size, then the picture.
        let large = "0000b273"
        if name.hasPrefix("ab67616d"), name.count > 16 {
            let sized = "ab67616d" + large + name.dropFirst(16)
            if sized != name { images.append(sized) }
        }
        return images.flatMap { image in
            ["spotify%3Aimage%3A" + image, "https%3A%2F%2Fi.scdn.co%2Fimage%2F" + image].map {
                "1/0/_dk_https://spotify.com https://spotify.com https://spclient.wg.spotify.com/color-lyrics/v2/track/\(track.id)/image/\($0)"
                    + "?format=json&vocalRemoval=false&market=from_token"
            }
        }
    }

    /// Chromium's name for a request's file: the first 8 bytes of the key's SHA-1, read as a
    /// little-endian number, in hex, then "_0" for the file holding the headers and the reply.
    nonisolated static func fileName(of key: String) -> String {
        let digest = Array(Insecure.SHA1.hash(data: Data(key.utf8)))
        let number = digest.prefix(8).reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return String(format: "%016llx_0", number)
    }

    nonisolated private static func content(ofFile file: URL, track: String, duration: Double) -> LyricsStore.Content? {
        guard let data = try? Data(contentsOf: file), let entry = CacheEntry(data),
            entry.key.contains("/color-lyrics/v2/track/\(track)/")
        else { return nil }
        switch entry.status {
        case 200: return entry.decodedBody.flatMap { content(ofReply: $0, duration: duration) }
        case 404: return .unavailable
        // Too busy to answer, and the like: Spotify asks again.
        default: return nil
        }
    }

    /// A reply's lyrics: timed by the line (or the syllable, read by the line), or untimed.
    nonisolated static func content(ofReply body: Data, duration: Double) -> LyricsStore.Content? {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let lyrics = json["lyrics"] as? [String: Any], let raw = lyrics["lines"] as? [[String: Any]]
        else { return nil }
        let lines = raw.map { line in
            (
                start: (line["startTimeMs"] as? String).flatMap(Double.init).map { $0 / 1000 } ?? (line["startTimeMs"] as? Double).map { $0 / 1000 },
                text: (line["words"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            )
        }
        if lyrics["syncType"] as? String == "UNSYNCED" {
            return lines.contains(where: { !$0.text.isEmpty }) ? .plain(lines.map(\.text)) : nil
        }
        let timed = lines.compactMap { line in line.start.map { (start: $0, text: line.text) } }
        return TimedLyrics(spotify: timed, duration: duration).map(LyricsStore.Content.timed)
    }

    /// One entry of Chromium's "simple" disk cache: a header, the request's key, the reply's body,
    /// then the reply's headers, each stream closed by a record giving its size (Chromium's
    /// `simple_entry_format.h`).
    struct CacheEntry {
        let key: String
        let body: Data
        let headers: Data

        static let headerMagic: UInt64 = 0xfcfb_6d1b_a772_5c30
        static let endMagic: UInt64 = 0xf4fa_6f45_970d_41d8
        static let recordSize = 24

        init?(_ data: Data) {
            let bytes = [UInt8](data)
            func number<T: FixedWidthInteger>(_ offset: Int, _: T.Type) -> T? {
                guard offset >= 0, offset + MemoryLayout<T>.size <= bytes.count else { return nil }
                return bytes[offset..<offset + MemoryLayout<T>.size].reversed().reduce(T(0)) { $0 << 8 | T($1) }
            }
            guard number(0, UInt64.self) == Self.headerMagic, let keyLength = number(12, UInt32.self).map(Int.init) else { return nil }
            let keyEnd = Self.recordSize + keyLength
            // The headers' record, last: their size, and whether the key's SHA-256 comes before it.
            let lastRecord = bytes.count - Self.recordSize
            guard keyEnd <= lastRecord, number(lastRecord, UInt64.self) == Self.endMagic,
                let flags = number(lastRecord + 8, UInt32.self), let headersSize = number(lastRecord + 16, UInt32.self).map(Int.init)
            else { return nil }
            let headersEnd = lastRecord - (flags & 2 != 0 ? 32 : 0)
            let bodyRecord = headersEnd - headersSize - Self.recordSize
            guard bodyRecord >= keyEnd, number(bodyRecord, UInt64.self) == Self.endMagic else { return nil }
            key = String(decoding: bytes[Self.recordSize..<keyEnd], as: UTF8.self)
            body = Data(bytes[keyEnd..<bodyRecord])
            headers = Data(bytes[(headersEnd - headersSize)..<headersEnd])
        }

        /// The status the server answered with, from the stored headers ("HTTP/1.1 200").
        var status: Int? {
            guard let range = headers.range(of: Data("HTTP/1.1 ".utf8)), headers.count >= range.upperBound + 3 else { return nil }
            return Int(String(decoding: headers[range.upperBound..<range.upperBound + 3], as: UTF8.self))
        }

        /// The body as sent, unzipped if it came gzipped.
        var decodedBody: Data? { body.starts(with: [0x1f, 0x8b]) ? Self.gunzip(body) : body }

        /// gzip is DEFLATE between a header and a checksum: the header is skipped (with its optional
        /// extra field, name, comment and header checksum), and the rest inflated.
        static func gunzip(_ data: Data) -> Data? {
            let bytes = [UInt8](data)
            guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { return nil }
            let flags = bytes[3]
            var offset = 10
            if flags & 4 != 0 {
                guard offset + 2 <= bytes.count else { return nil }
                offset += 2 + Int(bytes[offset]) + Int(bytes[offset + 1]) << 8
            }
            for flag in [UInt8(8), 16] where flags & flag != 0 {
                while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
                offset += 1
            }
            if flags & 2 != 0 { offset += 2 }
            guard offset < bytes.count - 8 else { return nil }
            return try? (Data(bytes[offset..<(bytes.count - 8)]) as NSData).decompressed(using: .zlib) as Data
        }
    }
}

/// What Spotify tells every app as a track starts, pauses or goes on: which track, by its address and
/// its name. Hearing it takes no permission, so a song's lyrics are found even where Glance isn't
/// allowed to ask Spotify what it plays.
final class SpotifyAnnouncements: NSObject, Sendable {
    static let shared = SpotifyAnnouncements()
    nonisolated static let name = Notification.Name("com.spotify.client.PlaybackStateChanged")

    struct Song: Equatable {
        let id: String
        let title: String
    }

    private let state = OSAllocatedUnfairLock<(listening: Bool, song: Song?)>(initialState: (false, nil))

    /// The track Spotify last named; nil before the first since Glance opened, and for an episode, an
    /// ad or a song of the user's own.
    var last: Song? { state.withLock { $0.song } }

    /// Listens from now on. Delivered at once: Glance is hardly ever the app in front, and AppKit holds
    /// other notifications from other apps back until it is.
    func start() {
        let isFirst = state.withLock { state in
            defer { state.listening = true }
            return !state.listening
        }
        guard isFirst else { return }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(heard(_:)), name: Self.name, object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private func heard(_ note: Notification) {
        let song = Self.song(in: note.userInfo)
        state.withLock { $0.song = song }
    }

    /// "Track ID" is the track's address, "spotify:track:ID".
    static func song(in info: [AnyHashable: Any]?) -> Song? {
        guard let title = info?["Name"] as? String, let id = (info?["Track ID"] as? String).flatMap(PlayerScripting.spotifyTrackID) else { return nil }
        return Song(id: id, title: title)
    }
}

/// The replies about lyrics Spotify keeps, by track. A file is named by a number made from its whole
/// request, the cover included, so without the cover the request at each file's start has to be read:
/// once a file, the newest first, and only those as big as such a reply.
final class SpotifyReplies: Sendable {
    static let shared = SpotifyReplies(folder: SpotifyLyrics.cache)

    /// In bytes. The 3,369 in a cache read on 2026-12-22 were 4,762 to 10,167, most of it headers, where
    /// half of all it keeps is bigger, pictures above all.
    static let sizes = 3_000..<20_000
    /// How much of a file is read, in bytes: past the request's track, which is about 170 in.
    private static let start = 400

    private struct State {
        /// Files read already, by the number they're named.
        var read: Set<UInt64> = []
        var files: [String: [UInt64]] = [:]
        /// When a file was last added to the folder or taken away, once all of it has been read.
        var change: timespec?
    }

    private let folder: String
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(folder: URL) { self.folder = folder.path }

    /// The files holding replies about the track's lyrics, the newest first. Looking stops at the first
    /// one found, or when the task is cancelled, and goes on from there the next time.
    func files(about track: String) -> [URL] {
        state.withLock { state in
            let change = Self.about(folder)?.st_mtimespec
            if change == nil || state.change?.tv_sec != change?.tv_sec || state.change?.tv_nsec != change?.tv_nsec {
                if look(for: track, in: &state) { state.change = change }
            }
            let found = (state.files[track] ?? []).map { folder + "/" + Self.name($0) }.map { (path: $0, written: Self.about($0)?.st_mtimespec.tv_sec ?? 0) }
            return found.sorted { $0.written > $1.written }.map { URL(filePath: $0.path) }
        }
    }

    /// Reads the files not read yet; whether it got through them all.
    private func look(for track: String, in state: inout State) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        let justNow = Int(Date.now.timeIntervalSince1970) - 10
        var isWhole = true
        let new = names.compactMap { name -> (number: UInt64, written: timespec)? in
            guard name.count == 18, name.hasSuffix("_0"), let number = UInt64(name.dropLast(2), radix: 16), !state.read.contains(number),
                let file = Self.about(folder + "/" + name)
            else { return nil }
            // Perhaps a reply only begun, whose growing doesn't change the folder.
            if file.st_size < Self.sizes.lowerBound, file.st_mtimespec.tv_sec > justNow { isWhole = false }
            return Self.sizes.contains(Int(file.st_size)) ? (number, file.st_mtimespec) : nil
        }
        for file in new.sorted(by: { ($0.written.tv_sec, $0.written.tv_nsec) > ($1.written.tv_sec, $1.written.tv_nsec) }) {
            guard !Task.isCancelled else { return false }
            guard let found = Self.track(ofFile: folder + "/" + Self.name(file.number)) else { continue }
            state.read.insert(file.number)
            guard !found.isEmpty else { continue }
            state.files[found, default: []].append(file.number)
            if found == track { return false }
        }
        return isWhole
    }

    /// The track a file's lyrics request is about, "" for any other request; nil if it can't be read.
    private static func track(ofFile path: String) -> String? {
        let file = open(path, O_RDONLY)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var bytes = [UInt8](repeating: 0, count: start)
        let count = read(file, &bytes, start)
        guard count > SpotifyLyrics.CacheEntry.recordSize else { return nil }
        let request = Data(bytes[SpotifyLyrics.CacheEntry.recordSize..<count])
        guard let asked = request.range(of: Data("/color-lyrics/v2/track/".utf8)) else { return "" }
        return String(decoding: request[asked.upperBound...].prefix { $0 != UInt8(ascii: "/") }, as: UTF8.self)
    }

    private static func about(_ path: String) -> stat? {
        var about = stat()
        return stat(path, &about) == 0 ? about : nil
    }

    private static func name(_ number: UInt64) -> String { String(format: "%016llx_0", number) }
}
