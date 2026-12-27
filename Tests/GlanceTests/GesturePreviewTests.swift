import AppKit
import Testing

@testable import Glance

@Suite("The gestures Settings plays on the Behavior page")
struct GesturePreviewTests {
    @Test("Fingers go the way the real notch takes them", arguments: [true, false], [true, false])
    func directions(natural: Bool, rightToLeft: Bool) {
        // Fingers going right scroll by a positive amount with natural scrolling, and by a negative one without.
        let scroll: CGFloat = natural ? 60 : -60
        // As `NotchController.scrolled(_:)` turns it into the way the notch goes.
        let right = rightToLeft ? scroll : -scroll
        #expect(NotchController.bringsNextSong(right, rightToLeft: rightToLeft) == natural)
        let tray: CGFloat = NotchController.pageStep(right) == 1 ? 1 : -1
        #expect(NotchGesture.towardTray(natural: natural, rightToLeft: rightToLeft) == tray)
        // Pushed up, it closes: against the scroll, so with the fingers going down where it's natural.
        #expect(NotchGesture.towardClosed(natural: natural) == (natural ? 1 : -1))
    }

    /// As the helper reports one, the song playing first.
    private func queue(_ songs: [(title: String, cover: String?)]) -> [[String: Any]] {
        songs.enumerated().map { place, song in
            var report: [String: Any] = ["place": place, "title": song.title, "artist": "Artist", "album": "Album", "duration": 200 + Double(place)]
            report["artwork"] = song.cover
            return report
        }
    }

    private func cover(_ color: NSColor) -> String {
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
        return image.tiffRepresentation!.base64EncodedString()
    }

    @Test("What's up next comes from the queue of the song playing, in its order")
    func upNext() {
        let shown = NSImage(size: NSSize(width: 8, height: 8))
        let (same, other) = (cover(.red), cover(.blue))
        let next = PicturedSong.upNext(in: queue([("One", same), ("Two", same), ("Three", other)]).reversed(), after: "One", cover: shown)
        #expect(next.map(\.title) == ["Two", "Three"])
        #expect(next.map(\.duration) == [201, 202])
        // The next on the same album keeps the cover shown, so it doesn't turn over for itself.
        #expect(next[0].artwork === shown)
        #expect(next[1].artwork != nil && next[1].artwork !== shown)
    }

    @Test("A queue of another song, or of the song alone, has nothing up next")
    func nothingUpNext() {
        #expect(PicturedSong.upNext(in: queue([("One", nil), ("Two", nil)]), after: "Another", cover: nil).isEmpty)
        #expect(PicturedSong.upNext(in: queue([("One", nil)]), after: "One", cover: nil).isEmpty)
        #expect(PicturedSong.upNext(in: [], after: "One", cover: nil).isEmpty)
    }

    @Test("Changing songs goes on to the end of the queue, then back through it")
    @MainActor func goesThroughTheQueue() {
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let gestures = GestureSong()
        gestures.source = player
        gestures.start()
        let queue = GestureSong.around(gestures.song, isPicture: true)
        var titles = [gestures.song.title]
        for _ in 0..<5 {
            gestures.change(onward: gestures.goesOnward)
            titles.append(gestures.song.title)
        }
        // On to the last of the three, back to the first, then on again, from wherever it started.
        let order = queue.playing == 0 ? [0, 1, 2, 1, 0, 1] : [1, 2, 1, 0, 1, 2]
        #expect(titles == order.map { queue.songs[$0].title })
        // What plays is left as it was.
        #expect(player.title == DemoSong().title)
    }

    @Test("The pictures' queue is their three songs once their covers are kept, or one album's until then")
    @MainActor func picturesQueue() {
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let gestures = GestureSong()
        gestures.source = player
        gestures.start()
        let kept = GestureSong.around(gestures.song, isPicture: true, covers: [NSImage(), NSImage(), NSImage()])
        #expect(kept.songs.map(\.title) == FeaturedSong.playlist.map(\.title))
        #expect(kept.playing == 0)
        // Offline, with the covers never fetched, the album of the one drawn here stands in.
        let offline = GestureSong.around(gestures.song, isPicture: true, covers: [nil, nil, nil])
        #expect(offline.songs.map(\.title) == ["War Pigs", "Paranoid", "Planet Caravan"])
        #expect(offline.playing == 1)
    }

    private func report(_ title: String) -> [String: Any] {
        ["playing": false, "title": title, "artist": "Artist", "album": "Album", "duration": 200.0, "elapsed": 20.0, "mediaType": "music"]
    }

    @Test("The helper is asked for the queue, and its answer isn't taken for a song")
    @MainActor func asksForTheQueue() async throws {
        func line(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object) + Data("\n".utf8) }
        let player = NowPlaying(followsPlayers: false)
        let asked = Pipe()
        player.commands = asked.fileHandleForWriting
        player.receive(try line(report("One")))
        async let queue = player.queue()
        let heard = await Task.detached { () -> Data in asked.fileHandleForReading.availableData }.value
        #expect(heard == Data("queue\n".utf8))
        player.receive(try line(["queue": self.queue([("One", nil), ("Two", nil), ("Three", nil)])]))
        #expect(await queue.songs.map(\.title) == ["One", "Two", "Three"])
        #expect(await queue.playing == 0)
        #expect(player.title == "One")
    }

    @Test("The song before is the one Glance saw play, unless it was gone back from")
    @MainActor func songBefore() async {
        let player = NowPlaying(followsPlayers: false)
        player.apply(report("One"))
        #expect(await player.queue().songs.map(\.title) == ["One"])
        player.apply(report("Two"))
        let queue = await player.queue()
        #expect(queue.songs.map(\.title) == ["One", "Two"])
        #expect(queue.playing == 1)
        player.previous()
        player.apply(report("One"))
        #expect(await player.queue().songs.map(\.title) == ["One"])
    }

    @Test("A picture of what's really playing keeps it, rather than the tour's song")
    @MainActor func keepsWhatPlays() {
        // Not a song, so nothing is looked up for it.
        let player = NowPlaying()
        player.apply(["playing": false, "title": "One", "album": "Album", "duration": 200.0, "explicit": false])
        let picture = NowPlaying(followsPlayers: false)
        picture.copy(from: player)
        #expect(picture.title == "One")
        #expect(picture.album == "Album")
    }

    @Test("Gradient glass is as dark in whatever is open as in the player at the same height", arguments: [141, 84, 60])
    func fade(shorter: CGFloat) {
        let (top, player): (CGFloat, CGFloat) = (32, 164)
        /// What's seen through: the glass's own half at its bottom, less what `FadeStart` keeps black.
        func through(at y: CGFloat, height: CGFloat) -> CGFloat {
            0.5 * y / height * (1 - FadeStart.kept(at: y, top: top, height: height, length: player))
        }
        // Past the cutout there's something to see, and at the player's bottom all of the glass's own, so the two being equal says something.
        #expect(through(at: 120, height: player) > 0.2 && through(at: player, height: player) == 0.5)
        for y in stride(from: top, through: shorter, by: 4) {
            #expect(abs(through(at: y, height: shorter) - through(at: y, height: player)) < 0.0001)
        }
    }

    @Test("Customize Controls shows a control as the player does")
    @MainActor func controlsLook() {
        let output = AudioOutput.shared
        let off = PlaybackOptions(shuffle: false, repeatMode: .off, favorite: false)
        let on = PlaybackOptions(shuffle: true, repeatMode: .one, favorite: true)
        #expect(PlayerSlot.shuffle.look(options: off, output: output).slashed)
        #expect(!PlayerSlot.shuffle.look(options: on, output: output).slashed)
        #expect(PlayerSlot.repeatMode.look(options: off, output: output) == ControlLook(symbol: "repeat", slashed: true))
        #expect(PlayerSlot.repeatMode.look(options: on, output: output) == ControlLook(symbol: "repeat.1"))
        #expect(PlayerSlot.favorite.look(options: on, output: output).symbol == "star.fill")
        #expect(PlayerSlot.output.look(options: off, output: output) == ControlLook(symbol: output.buttonSymbol, value: output.speakerLevel))
    }

    @Test("Going between tools is listed only with the tray on")
    func toolsNeedTheTray() {
        #expect(NotchGesture.all(tray: true).contains(.tools))
        #expect(!NotchGesture.all(tray: false).contains(.tools))
    }
}
