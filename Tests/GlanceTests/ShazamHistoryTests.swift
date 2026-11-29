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
