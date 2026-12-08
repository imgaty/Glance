//
//  AppLyricsTests.swift
//  GlanceTests
//
//  Created by Gaty on 08/12/2026.
//

import Foundation
import QuartzCore
import SQLite3
import Testing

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
                "0-30.569 ...", "30.569-32.924 Got back out", "33.068-35.715 un-rise (Wipe)",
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

    @Test("Each syllable is read with its time and its place in the line, background vocals among them")
    func syllableTimes() throws {
        let lyrics = try timed(MusicTTML.content(Self.wordTTML, duration: 200))
        #expect(syllables(lyrics.entries[1]) == ["Got 30.569-31.146", "back 31.146-31.46", "out 31.46-31.721"])
        #expect(syllables(lyrics.entries[2]) == ["un- 33.068-33.66", "rise 33.66-33.914", "(Wipe) 33.405-35.715"])
        #expect(lyrics.entries[0].syllables.isEmpty)
        // Each syllable's letters, and its word's, as Music counts them to light short ones further.
        #expect(lyrics.entries[2].syllables.map(\.characters) == [3, 4, 6])
        #expect(lyrics.entries[2].syllables.map(\.wordCharacters) == [7, 7, 6])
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

    @Test("Music moves on to a line ahead of it, once the line before has half a second of its main vocals left")
    func lineChanges() throws {
        let lyrics = try timed(MusicTTML.content(Self.wordTTML, duration: 200))
        let from = lyrics.entries.map { try? #require($0.from) }
        let ahead = MusicTTML.changeAhead
        // The break at the start, from the start; the first line half a second before it's sung, as
        // the break before it ends then.
        #expect(from[0] == 0)
        #expect(from[1] == 30.569 - 0.5)
        // The next line comes as the first has half a second left: 32.424, and no earlier than
        // `changeAhead` before it starts.
        #expect(from[2] == max(33.068 - ahead, 32.924 - 0.5))
        // The break after waits on the main vocals only: "rise" ends at 33.914, though the
        // background vocals sing on to 35.715.
        #expect(from[3] == max(35.715 - ahead, 33.914 - 0.5))
        // After a break, half a second before the line; a line straight after one, as far ahead as
        // the spring takes, when the one before has ended by then.
        #expect(from[4] == 62.552 - 0.5)
        #expect(from[5] == 72 - ahead)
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

    @Test("Without Music's cache there are no lyrics, rather than an error")
    func noMusicCache() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(MusicLyrics.lyrics(songID: 1, title: "", artist: "", duration: 200, in: folder) == nil)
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
    static func entry(key: String, status: Int, body: Data, keyHash: Bool = false) -> Data {
        func le<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        let headers = Data("HTTP/1.1 \(status)\0content-type:application/json\0content-encoding:gzip\0\0".utf8)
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
