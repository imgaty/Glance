import Testing

@testable import Glance

@Suite("No player with nothing playing")
struct EmptyPlayerTests {
    @Test("With no song and no live activity, the player is empty")
    func empty() {
        #expect(NotchController.playerEmpty(hasMedia: false, activities: []))
        #expect(!NotchController.playerEmpty(hasMedia: true, activities: [.music]))
        // A paused song still has the player.
        #expect(!NotchController.playerEmpty(hasMedia: true, activities: []))
        // A live activity has something to open to.
        #expect(!NotchController.playerEmpty(hasMedia: false, activities: [.timer]))
        #expect(!NotchController.playerEmpty(hasMedia: false, activities: [.music, .airdrop]))
    }

    @Test("A paused song gone from the notch opens the tray, or the player with the tray off")
    func paused() {
        // Paused, once the song's live activity has folded away.
        #expect(NotchController.songOutOfSight(playing: false, activities: []))
        #expect(NotchController.openingPage(.player, forDrop: false, playerEmpty: false, paused: true, trayOn: true) == .tray)
        // The player is hidden behind the tray, not gone: with the tray off, it opens.
        #expect(NotchController.openingPage(.player, forDrop: false, playerEmpty: false, paused: true, trayOn: false) == .player)
        // Just paused, its live activity still in the notch for a moment: it opens to the player.
        #expect(!NotchController.songOutOfSight(playing: false, activities: [.music]))
        // Playing, with the song's live activity off in Settings: the player.
        #expect(!NotchController.songOutOfSight(playing: true, activities: []))
        // Paused beside another live activity: that one opens.
        #expect(!NotchController.songOutOfSight(playing: false, activities: [.timer]))
        // No song at all: the tray, or nothing.
        #expect(NotchController.openingPage(.player, forDrop: false, playerEmpty: true, paused: true, trayOn: false) == nil)
        // Something dragged, or another page asked for, is as asked.
        #expect(NotchController.openingPage(.tray, forDrop: false, playerEmpty: false, paused: true, trayOn: true) == .tray)
    }

    @Test("Opening with an empty player shows the tray, or nothing with the tray off")
    func opening() {
        #expect(NotchController.openingPage(.player, forDrop: false, playerEmpty: true, trayOn: true) == .tray)
        #expect(NotchController.openingPage(.player, forDrop: false, playerEmpty: true, trayOn: false) == nil)
        // With a song, or something to drop, it's as asked.
        #expect(NotchController.openingPage(.player, forDrop: false, playerEmpty: false, trayOn: false) == .player)
        #expect(NotchController.openingPage(.tray, forDrop: true, playerEmpty: true, trayOn: true) == .tray)
        #expect(NotchController.openingPage(.tray, forDrop: false, playerEmpty: true, trayOn: true) == .tray)
    }
}
