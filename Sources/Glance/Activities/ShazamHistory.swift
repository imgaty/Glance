//
//  ShazamHistory.swift
//  Glance
//
//  Created by Gaty on 29/11/2026.
//

import Foundation
import SQLite3

/// The songs macOS's own song searches found, from Control Center, Siri or another app: each is
/// saved to the person's Shazam library, which macOS keeps in a database of its own, readable by
/// their apps with no permission (seen on macOS 27.3: a search begun at 15:54:54 found its song at
/// 15:55:07, saved with the search's start as its date). ShazamKit's own `SHLibrary` gives an app
/// only the songs it saved itself. Only ever read, never written.
enum ShazamHistory {
    static var library: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/com.apple.shazamd/ShazamLibrary.sqlite")
    }

    /// The latest song found by a search begun since then, if any. Its date is the search's
    /// start; a song that's only synced or changed keeps its own.
    static func song(since start: Date, in library: URL = library) -> MusicRecognitionActivity.Song? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(library.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 250)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let query = """
            SELECT ZTITLE, ZSUBTITLE, ZARTWORKURL, ZAPPLEMUSICURL, ZSHAZAMURL FROM ZSHTRACKMO
            WHERE ZDATE >= ? ORDER BY ZDATE DESC LIMIT 1
            """
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return nil }
        // Core Data's dates are seconds since 2001.
        sqlite3_bind_double(statement, 1, start.timeIntervalSinceReferenceDate)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        func text(_ column: Int32) -> String? { sqlite3_column_text(statement, column).map { String(cString: $0) } }
        func link(_ column: Int32) -> URL? { text(column).flatMap(URL.init(string:)) }
        guard let title = text(0) else { return nil }
        return MusicRecognitionActivity.Song(title: title, artist: text(1), artworkURL: link(2), musicURL: link(3), webURL: link(4))
    }

    /// Waits a moment for it, as macOS saves the song just after its search ends, looking a few
    /// times a second, away from the main thread.
    static func waitForSong(since start: Date, within seconds: Double = 3, in library: URL = library) async -> MusicRecognitionActivity.Song? {
        await Task.detached(priority: .userInitiated) {
            let deadline = Date.now + seconds
            repeat {
                if let song = song(since: start, in: library) { return song }
                try? await Task.sleep(for: .milliseconds(250))
            } while Date.now < deadline && !Task.isCancelled
            return nil
        }.value
    }
}
