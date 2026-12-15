//
//  LibrarySongTests.swift
//  Glance
//
//  Created by Gaty on 15/12/2026.
//

import AppKit
import Synchronization
import Testing

@testable import Glance

/// What the user's library in Music has for a song comes before what macOS says of it: the user had
/// changed a song's composer and written its lyrics, and neither showed (the user, 2026-12-15).
@MainActor
@Suite("Songs as the user's library in Music has them")
struct LibrarySongTests {
    private nonisolated static func picture(_ color: NSColor, side: Int = 64) -> Data {
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        color.setFill()
        NSRect(x: 0, y: 0, width: side, height: side).fill()
        NSGraphicsContext.restoreGraphicsState()
        return image.representation(using: .png, properties: [:])!
    }

    /// What macOS says: the song as Apple's catalog has it.
    private func report(_ id: String, _ title: String, artwork: Data? = nil) -> [String: Any] {
        [
            "app": PlayerScripting.music, "libraryID": id, "title": title, "artist": "Apple's Artist", "album": "Apple's Album",
            "composer": "Apple's Writer", "duration": 200.0, "elapsed": 30.0, "playing": false, "artwork": artwork?.base64EncodedString() ?? "",
        ]
    }

    private func player(_ answer: @escaping @Sendable () async -> LibrarySong?) -> NowPlaying { NowPlaying(followsPlayers: false, library: answer) }

    @Test("Everything the library has shows in place of what macOS says, and never after it")
    func libraryFirst() async throws {
        let player = player { LibrarySong(id: "1", title: "Mine", artist: "Me", album: "My Album", composer: "Apple's Writer & Me", duration: 199.5, lyrics: "My line") }
        player.take(report("1", "Apple's"))
        // Music hasn't answered yet: the song waits.
        #expect(player.title.isEmpty)
        try await settle { player.hasMedia }
        #expect([player.title, player.artist, player.album, player.composer] == ["Mine", "Me", "My Album", "Apple's Writer & Me"])
        #expect(player.duration == 199.5 && player.savedLyrics == "My line")
        // Apple's catalog is still asked by Apple's names.
        #expect(player.catalogSong == .init(title: "Apple's", artist: "Apple's Artist", album: "Apple's Album", duration: 200))
        // Nor does it start over when it's reported again, without its place.
        var next = report("1", "Apple's")
        next["elapsed"] = nil
        player.take(next)
        #expect(player.title == "Mine" && player.position(at: .now) == 30)
    }

    @Test("What the library leaves empty is as macOS says")
    func restFromMacOS() async throws {
        let player = player { LibrarySong(id: "1", title: "Mine") }
        player.take(report("1", "Apple's"))
        try await settle { player.hasMedia }
        #expect([player.title, player.artist, player.album, player.composer] == ["Mine", "Apple's Artist", "Apple's Album", "Apple's Writer"])
        #expect(player.duration == 200 && player.savedLyrics.isEmpty)
    }

    @Test("A song shows as macOS names it if Music can't be asked, or soon if it's slow, and then as the library has it")
    func withoutLibrary() async throws {
        let unasked = player { nil }
        unasked.take(report("1", "Apple's"))
        try await settle { unasked.title == "Apple's" }
        let answers = Mutex(false)
        let slow = player {
            while !answers.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(5)) }
            return LibrarySong(id: "1", title: "Mine")
        }
        slow.take(report("1", "Apple's"))
        try await settle { slow.title == "Apple's" }
        answers.withLock { $0 = true }
        try await settle { slow.title == "Mine" }
    }

    @Test("While Music is still on the last song, it's asked again, and that song's info is never shown for this one")
    func changingSongs() async throws {
        let song = Mutex(LibrarySong(id: "1", title: "Mine", lyrics: "Its line"))
        let player = player { song.withLock { $0 } }
        player.take(report("1", "Apple's"))
        try await settle { player.title == "Mine" }
        player.take(report("2", "Apple's Next"))
        try await settle { player.title == "Apple's Next" }
        #expect(player.savedLyrics.isEmpty)
        song.withLock { $0 = LibrarySong(id: "2", title: "My Next") }
        try await settle { player.title == "My Next" }
        // Another app's song isn't Music's.
        player.take(["app": "com.apple.Safari", "title": "A Video", "playing": false])
        #expect(player.title == "A Video")
    }

    @Test("A song streamed without being in the library is told by its name")
    func streamed() async throws {
        let player = player { LibrarySong(id: "9", title: "Apple's", artist: "Apple's Artist", composer: "Its Writer") }
        player.take(report("1", "Apple's"))
        try await settle { player.composer == "Its Writer" }
    }

    @Test("A song whose info the user changes while it plays shows the change the next time it's reported")
    func changedMeanwhile() async throws {
        let song = Mutex(LibrarySong(id: "1", title: "Mine", composer: "A Writer"))
        let player = player { song.withLock { $0 } }
        player.take(report("1", "Apple's"))
        try await settle { player.composer == "A Writer" }
        song.withLock { $0.composer = "A Writer & Me" }
        player.take(report("1", "Apple's"))
        try await settle { player.composer == "A Writer & Me" }
    }

    @Test("The library's cover shows if it's another picture than the one macOS gives")
    func covers() async throws {
        let red = Self.picture(.red), blue = Self.picture(.blue), largeRed = Self.picture(.red, side: 900)
        #expect(LibrarySong.Cover(largeRed)?.picture.width == 600)
        let cover = Mutex(LibrarySong.Cover(largeRed))
        let player = player { LibrarySong(id: "1", title: "Mine", cover: cover.withLock { $0 }) }
        player.take(report("1", "Apple's", artwork: red))
        try await settle { player.artwork != nil }
        #expect(!player.hasOwnCover && player.artwork?.size.width == 64)
        cover.withLock { $0 = LibrarySong.Cover(blue) }
        player.take(report("1", "Apple's", artwork: red))
        try await settle { player.hasOwnCover }
        let own = try #require(player.artwork)
        // It's the same one from then on: a new one would fade in over it.
        player.take(report("1", "Apple's", artwork: red))
        #expect(player.artwork === own)
    }

    @Test("The library's lyrics show in place of Apple's, and change as the user writes them")
    func lyrics() async throws {
        let store = LyricsStore(searchApp: { _, _, _, _, _ in .plain(["Apple's line"]) })
        func play(_ title: String, composer: String = "A Writer", saved: String = "") {
            store.load(title: title, artist: "An Artist", album: "", duration: 200, composer: composer, app: PlayerScripting.music, saved: saved)
        }
        play("One", saved: "My line")
        #expect(store.content == .plain(["My line"]))
        play("Two")
        try await settle { store.content == .plain(["Apple's line"]) }
        play("Two", composer: "A Writer & Me", saved: "My line\nAnother")
        #expect(store.content == .plain(["My line", "Another"]) && store.credits.writers == "A Writer & Me")
        // Taken out again, Apple's are back.
        play("Two", composer: "A Writer & Me")
        #expect(store.content == .plain(["Apple's line"]))
    }

    @Test("Music's number for a song is the id its scripting gives")
    func ids() {
        #expect(LibrarySong.id(from: -3_202_636_926_974_157_669) == "D38DF2AEE7281C9B")
        #expect(LibrarySong.id(from: 255) == "00000000000000FF")
        #expect(LibrarySong.id(from: 0) == nil)
    }

    @Test("Music's answer is read by each detail's code, and what a song can't have is empty")
    func answer() throws {
        func code(_ name: String) -> OSType { name.utf8.reduce(0) { $0 << 8 | OSType($1) } }
        let record = NSAppleEventDescriptor.record()
        for (name, text) in [("pPIS", "00AB"), ("pnam", "Mine"), ("pArt", "Me"), ("pAlb", "My Album"), ("pCmp", " A Writer ")] {
            record.setDescriptor(.init(string: text), forKeyword: code(name))
        }
        record.setDescriptor(.init(double: 12.5), forKeyword: code("pDur"))
        record.setDescriptor(.init(typeCode: code("msng")), forKeyword: code("pLyr"))
        #expect(LibrarySong(record) == LibrarySong(id: "00AB", title: "Mine", artist: "Me", album: "My Album", composer: "A Writer", duration: 12.5))
        #expect(LibrarySong(.record()) == nil)
    }

    @Test("Music is asked for everything of `current track` at once, and for its first cover")
    func events() throws {
        func code(_ name: String) -> OSType { name.utf8.reduce(0) { $0 << 8 | OSType($1) } }
        func asked(_ event: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
            #expect(event.eventID == AEEventID(kAEGetData))
            return try #require(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)))
        }
        let all = try asked(PlayerScripting.event(kAEGetData, PlayerScripting.allProperties, of: PlayerScripting.playingTrack, for: PlayerScripting.music))
        #expect(all.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == code("pALL"))
        let track = try #require(all.forKeyword(AEKeyword(keyAEContainer)))
        #expect(track.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == code("pTrk"))
        #expect(track.forKeyword(AEKeyword(keyAEContainer))?.descriptorType == DescType(typeNull))
        let first = PlayerScripting.first(PlayerScripting.trackCover, of: PlayerScripting.playingTrack)
        let raw = try asked(PlayerScripting.event(kAEGetData, PlayerScripting.rawData, of: first, for: PlayerScripting.music))
        #expect(raw.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == code("pRaw"))
        let cover = try #require(raw.forKeyword(AEKeyword(keyAEContainer)))
        #expect(cover.forKeyword(AEKeyword(keyAEDesiredClass))?.typeCodeValue == code("cArt"))
        #expect(cover.forKeyword(AEKeyword(keyAEKeyData))?.int32Value == 1)
    }
}
