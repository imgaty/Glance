//
//  CoverTurnTests.swift
//  GlanceTests
//
//  Created by Gaty on 11/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// A new song's cover turning in, as Apple's island turns it.
@MainActor
@Suite("Cover turn")
struct CoverTurnTests {
    @Test("Past edge on, the other face shows, coming round to flat")
    func shown() {
        #expect(CoverTurn.shown(0) == 0)
        #expect(CoverTurn.shown(-45) == -45)
        #expect(CoverTurn.shown(-100) == 80)
        #expect(CoverTurn.shown(-180) == 0)
        // Past its end on the spring, it leans the other way, and back.
        #expect(abs(CoverTurn.shown(-193) - -13) < 1e-9)
        #expect(CoverTurn.shown(100) == -80)
    }

    @Test("The new cover goes on a twentieth of the turn before it's edge on, as Apple's does")
    func edge() {
        // On, toward -180: at 81 degrees, not before.
        #expect(CoverTurn.edge(angle: -80, target: -180, face: 0) == nil)
        #expect(CoverTurn.edge(angle: -81, target: -180, face: 0) == -1)
        #expect(CoverTurn.edge(angle: -180, target: -180, face: 0) == -1)
        // Back, toward 180.
        #expect(CoverTurn.edge(angle: 80, target: 180, face: 0) == nil)
        #expect(CoverTurn.edge(angle: 81, target: 180, face: 0) == 1)
        // A second song on, from the first's face.
        #expect(CoverTurn.edge(angle: -260, target: -360, face: -1) == nil)
        #expect(CoverTurn.edge(angle: -261, target: -360, face: -1) == -2)
        // At rest on its face, there's nothing to change.
        #expect(CoverTurn.edge(angle: -180, target: -180, face: -1) == nil)
    }

    @Test("A song brought on turns one way, a song brought back the other")
    func direction() {
        #expect(CoverTurn.step(back: false) == -180)
        #expect(CoverTurn.step(back: true) == 180)
    }

    @Test("Previous pressed here makes the next new cover a song brought back, for a few seconds")
    func cameBack() {
        let player = NowPlaying(followsPlayers: false)
        #expect(!player.cameBack)
        player.previous()
        #expect(player.cameBack)
        player.next()
        #expect(!player.cameBack)
        #expect(NowPlaying.backReach == 3)
    }

    /// As a player sends a song: a new one's title comes before its cover, with none in between.
    private func report(_ title: String, cover: Data?) -> [String: Any] {
        [
            "app": "com.apple.Music", "playing": true, "title": title, "artist": "An Artist", "album": "An Album",
            "duration": 200.0, "elapsed": 0.0, "mediaType": "music", "artwork": cover?.base64EncodedString() ?? "",
        ]
    }

    private func cover(_ color: NSColor) throws -> Data {
        let image = NSImage(size: CGSize(width: 8, height: 8), flipped: false) { square in
            color.setFill()
            square.fill()
            return true
        }
        return try #require(image.tiffRepresentation)
    }

    @Test("The last cover's light stays on until a new song's cover comes, and goes out with the music")
    func light() throws {
        let player = NowPlaying(followsPlayers: false)
        player.apply(report("One", cover: try cover(.red)))
        let first = try #require(player.artwork)
        #expect(player.lightArtwork === first)

        player.apply(report("Two", cover: nil))
        #expect(player.artwork == nil)
        #expect(player.lightArtwork === first)
        // Gone past before its cover came.
        player.apply(report("Three", cover: nil))
        #expect(player.lightArtwork === first)
        player.apply(report("Three", cover: try cover(.blue)))
        #expect(player.artwork != nil && player.artwork !== first)
        #expect(player.lightArtwork === player.artwork)

        player.apply(report("", cover: nil))
        #expect(player.lightArtwork == nil)
    }

    @Test("A song that has no cover puts the light out after the wait")
    func noLight() async throws {
        let player = NowPlaying(followsPlayers: false)
        player.apply(report("One", cover: try cover(.red)))
        player.apply(report("Two", cover: nil))
        #expect(player.lightArtwork != nil)
        try await settle { player.lightArtwork == nil }
    }

    @Test("The last album's moving cover stays known as the next album's comes, whoever is on the song")
    func movingCovers() {
        let store = MotionArtworkStore()
        let first = URL(filePath: "/first.m3u8"), second = URL(filePath: "/second.m3u8")
        let numbered = MotionAlbum(artist: "An Artist", album: "An Album", id: 1)
        store.keep(first, for: numbered)
        store.keep(second, for: MotionAlbum(artist: "Another", album: "Another Album"))
        store.keep(nil, for: MotionAlbum(artist: "A Third", album: "A Third Album"))
        #expect(store.video(of: numbered) == first)
        #expect(store.video(of: MotionAlbum(artist: "An Artist & a Guest", album: "An Album", id: 1)) == first)
        #expect(store.video(of: MotionAlbum(artist: "An Artist", album: "An Album")) == first)
        #expect(store.video(of: MotionAlbum(artist: "Another", album: "Another Album")) == second)
        #expect(store.video(of: MotionAlbum(artist: "A Third", album: "A Third Album")) == nil)
        #expect(store.video(of: MotionAlbum()) == nil)
    }

    @Test("A new cover's colors come into the bars on a half second spring; the first come at once")
    func newColors() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 16, height: 16), styleMask: .borderless,
                              backing: .buffered, defer: true)
        let view = LiveBarsView(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        window.contentView = view
        let colors = try #require(view.layer?.sublayers?.first?.sublayers?.first)
        view.show(color: .red, colors: nil)
        #expect(colors.sublayers?.isEmpty ?? true)

        view.show(color: .blue, colors: nil)
        let last = try #require(colors.sublayers?.first)
        #expect(last.backgroundColor == NSColor.red.cgColor)
        let fade = try #require(last.animation(forKey: "fade") as? CASpringAnimation)
        let speed = 2 * Double.pi / 0.5
        #expect(abs(fade.stiffness - speed * speed) < 1e-6)
        #expect(abs(fade.damping - 2 * speed) < 1e-6)
        #expect(fade.fromValue as? Int == 1 && fade.toValue as? Int == 0)
        #expect(colors.backgroundColor == NSColor.blue.cgColor)

        // The same colors again leave the fade alone; with Reduce Motion, new ones come at once.
        view.show(color: .blue, colors: nil)
        #expect(colors.sublayers?.first === last)
        view.reduceMotion = true
        view.show(color: .green, colors: nil)
        #expect(colors.sublayers?.isEmpty ?? true)
        #expect(colors.backgroundColor == NSColor.green.cgColor)
    }
}
