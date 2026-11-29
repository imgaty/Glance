import Foundation
import SQLite3
import Testing

@testable import Glance

/// macOS's Shazam library, as its own database keeps it, read for the song a search found.
@Suite("Shazam library")
struct ShazamHistoryTests {
    /// A library laid out as macOS's is, with songs found at these moments.
    private func library(_ songs: [(title: String, artist: String, at: Date)]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "ShazamLibrary-\(UUID().uuidString).sqlite")
        var db: OpaquePointer?
        try #require(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        sqlite3_exec(db, """
            CREATE TABLE ZSHTRACKMO (Z_PK INTEGER PRIMARY KEY, ZDATE TIMESTAMP, ZMODIFIEDDATE TIMESTAMP, ZTITLE VARCHAR,
            ZSUBTITLE VARCHAR, ZARTWORKURL VARCHAR, ZAPPLEMUSICURL VARCHAR, ZSHAZAMURL VARCHAR)
            """, nil, nil, nil)
        for song in songs {
            let date = song.at.timeIntervalSinceReferenceDate
            sqlite3_exec(db, """
                INSERT INTO ZSHTRACKMO (ZDATE, ZMODIFIEDDATE, ZTITLE, ZSUBTITLE, ZARTWORKURL, ZAPPLEMUSICURL, ZSHAZAMURL)
                VALUES (\(date), \(Date.now.timeIntervalSinceReferenceDate), '\(song.title)', '\(song.artist)',
                'https://example.com/\(song.title).jpg', 'https://music.apple.com/song/1', 'https://www.shazam.com/song/1')
                """, nil, nil, nil)
        }
        return url
    }

    @Test("The newest song found since a search began, with its cover and links")
    func found() throws {
        let began = Date.now - 20
        let url = try library([("Shine", "Spektrem", began - 86400), ("Cold Blooded", "Backtrack", began + 1)])
        defer { try? FileManager.default.removeItem(at: url) }
        let song = try #require(ShazamHistory.song(since: began, in: url))
        #expect(song.title == "Cold Blooded")
        #expect(song.artist == "Backtrack")
        #expect(song.artworkURL?.host == "example.com")
        #expect(song.musicURL?.host == "music.apple.com")
    }

    @Test("Nothing found since, a song only synced or changed since, or no library at all: no song")
    func notFound() throws {
        let began = Date.now - 20
        // Changed since (its modified date is now), but found long before.
        let url = try library([("Shine", "Spektrem", began - 86400)])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ShazamHistory.song(since: began, in: url) == nil)
        #expect(ShazamHistory.song(since: began, in: URL(fileURLWithPath: "/nonexistent/ShazamLibrary.sqlite")) == nil)
    }
}

/// What a song search hears, as the music's waveform shows the music.
@Suite("Song search waveform")
struct ListeningBandsTests {
    @Test("A tone shows in its own band, as the music's bars would show it, and silence as dots")
    func bands() async throws {
        let rate = 48_000.0
        var published: [[Float]] = []
        let lock = NSLock()
        let bands = ListeningBands(sampleRate: rate) { levels in lock.withLock { published.append(levels) } }
        defer { bands.stop() }
        // Not a whole window yet: nothing to show.
        #expect(bands.latest() == nil)
        let tone = (0..<BinnedFFT.size).map { Float(0.5 * sin(2 * Double.pi * 1_000 * Double($0) / rate)) }
        tone.withUnsafeBufferPointer { bands.append($0.baseAddress!, count: $0.count) }
        let window = try #require(bands.latest())
        let levels = BinnedFFT(sampleRate: rate).levels(window)
        // 1 kHz is in the fourth band, 527 to 1,500 Hz.
        #expect(levels.firstIndex(of: levels.max()!) == 3)
        try await Task.sleep(for: .milliseconds(120))
        #expect(lock.withLock { !published.isEmpty })
        let silence = [Float](repeating: 0, count: BinnedFFT.size)
        silence.withUnsafeBufferPointer { bands.append($0.baseAddress!, count: $0.count) }
        #expect(BinnedFFT(sampleRate: rate).levels(try #require(bands.latest())).allSatisfy { $0 == 0 })
    }
}
