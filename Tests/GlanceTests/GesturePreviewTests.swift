import CoreGraphics
import Testing

@testable import Glance

@Suite("The gestures Settings plays on the Opening page")
struct GesturePreviewTests {
    @Test("Fingers go for the tray and the next song the way the real notch takes them")
    func towardTray() {
        // Natural scrolling on, as Macs come: to the right, as the notch turns its pages.
        #expect(NotchGesture.towardTray(natural: true, rightToLeft: false) == 1)
        #expect(NotchGesture.towardTray(natural: false, rightToLeft: false) == -1)
        // Read right to left, the pages are the other way round.
        #expect(NotchGesture.towardTray(natural: true, rightToLeft: true) == -1)
        #expect(NotchGesture.towardTray(natural: false, rightToLeft: true) == 1)
    }

    @Test("Offline, changing songs still goes through the tour's album")
    @MainActor func offlineAlbum() {
        // The tour's song couldn't be had, so the pictures play the made-up one.
        let madeUp = NowPlaying.demo(.tour, looksUpSong: false)
        #expect(madeUp.title == DemoSong().title)
        let song = madeUp.pictured()
        #expect(song.title == "Paranoid")
        #expect(song.artist == "Black Sabbath")
        let around = FeaturedSong.tour.around(song.title)
        #expect(around.previous?.title == "War Pigs")
        #expect(around.next?.title == "Planet Caravan")
        song.playPictured(around.next!)
        #expect(song.title == "Planet Caravan")
        #expect(song.duration == 272)
    }

    @Test("Going between tools is listed only with the tray on")
    func toolsNeedTheTray() {
        #expect(NotchGesture.all(tray: true).contains(.tools))
        #expect(!NotchGesture.all(tray: false).contains(.tools))
    }
}
