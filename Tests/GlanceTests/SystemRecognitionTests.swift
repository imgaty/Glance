import AppKit
import Foundation
import Testing

@testable import Glance

/// Song searches macOS begins for someone else, from Control Center, Siri or another app, shown in
/// the notch as music recognition rather than as a shortcut, or not at all (the user, 2026-11-29).
@Suite("Song searches begun elsewhere", .serialized)
@MainActor
struct SystemRecognitionTests {
    private final class Recognizer {
        var permission = MusicRecognitionActivity.Permission.authorized
        var permissionRequests = 0
        var sessions = 0
        var cancels = 0
        /// What a session finds; nil listens on for half a minute.
        var result: MusicRecognitionActivity.Result?
        /// What macOS's own search found, as its Shazam library tells, and since when it was asked.
        var found: MusicRecognitionActivity.Song?
        var foundAskedSince: Date?
        var coversLoaded = 0

        var backend: MusicRecognitionActivity.Backend {
            .init(
                permission: { self.permission },
                requestPermission: {
                    self.permissionRequests += 1
                    return false
                },
                makeSession: {
                    self.sessions += 1
                    return .init(
                        result: {
                            if let result = self.result { return result }
                            try? await Task.sleep(for: .seconds(30))
                            return .noMatch
                        }, cancel: { self.cancels += 1 })
                }, openURL: { _ in true }, openMicrophoneSettings: { true },
                foundSince: {
                    self.foundAskedSince = $0
                    return self.found
                },
                loadCover: { _ in
                    self.coversLoaded += 1
                    return NSImage(size: CGSize(width: 4, height: 4))
                })
        }
    }

    private final class Shortcuts: ShortcutRunning {
        func catalog() async throws -> [ShortcutDefinition] { [] }
        func launch(_ shortcut: ShortcutDefinition, completion: @escaping @MainActor (ShortcutExit) -> Void) throws -> any ShortcutRunHandle {
            throw ShortcutError.unavailable
        }
    }

    @Test("A search is told once as it begins, however often ShazamKit's recording is asked about")
    func edge() {
        var edge = RecognitionEdge()
        let heard = [false, true, true, false, true].map { edge.heard($0) }
        #expect(heard == [false, true, false, false, true])
    }

    @Test("Glance's own search, which records through the same service, isn't someone else's")
    func ownSearch() {
        let watch = SystemRecognitionWatch()
        var began = 0
        watch.began = { began += 1 }
        watch.isOwn = { true }
        watch.heard(true)
        #expect(began == 0)
        #expect(watch.lastBegan == nil)
        watch.heard(false)
        watch.isOwn = { false }
        watch.heard(true)
        #expect(began == 1)
        #expect(watch.lastBegan != nil)
    }

    @Test("Following a search begun elsewhere listens with Glance's own, without opening anything")
    func follows() async throws {
        let recognizer = Recognizer()
        let activity = MusicRecognitionActivity(backend: recognizer.backend)
        activity.follow()
        #expect(activity.state == .recognizing)
        #expect(activity.following)
        try await Task.sleep(for: .milliseconds(30))
        #expect(recognizer.sessions == 1)
        // A second word of the same search starts nothing more.
        activity.follow()
        try await Task.sleep(for: .milliseconds(30))
        #expect(recognizer.sessions == 1)
        activity.dismiss()
    }

    @Test("A search going on as the notch is chosen shows from there, from when it began, and one that's over doesn't")
    func chosenMeanwhile() async throws {
        let recognizer = Recognizer()
        var enabled = true
        let activity = MusicRecognitionActivity(
            backend: recognizer.backend, isEnabled: { enabled }, followsElsewhere: { enabled }, listens: { false })
        let watch = SystemRecognitionWatch()
        watch.began = { activity.follow() }
        watch.ended = { activity.followedEnded() }
        activity.goingElsewhere = { watch.goingSince }
        activity.settingsChanged()
        watch.heard(true)
        #expect(activity.mirroring)
        let began = try #require(watch.goingSince)
        enabled = false
        activity.settingsChanged()
        #expect(activity.state == .idle)
        enabled = true
        activity.settingsChanged()
        #expect(activity.state == .recognizing && activity.mirroring)
        // The song macOS finds is looked for from when its search began, not from the switch.
        watch.heard(false)
        try await settle("The search's end wasn't told") { recognizer.foundAskedSince != nil }
        #expect(recognizer.foundAskedSince == began - 5)
        try await settle("The search didn't end") { activity.state == .noMatch }
        enabled = false
        activity.settingsChanged()
        enabled = true
        activity.settingsChanged()
        #expect(activity.state == .idle)
    }

    /// The user's build on 2026-11-29, signed without a paid developer account: Control Center's
    /// search showed "Not available in this build" in the notch.
    @Test("A search ShazamKit refuses to follow is shown till it ends, and only shown after it")
    func refusedWhileFollowing() async throws {
        let recognizer = Recognizer()
        recognizer.result = .failure(.configuration)
        let activity = MusicRecognitionActivity(backend: recognizer.backend)
        activity.follow()
        try await Task.sleep(for: .milliseconds(50))
        #expect(activity.state == .recognizing)
        #expect(activity.mirroring)
        #expect(activity.unavailable)
        activity.followedEnded()
        try await Task.sleep(for: .milliseconds(30))
        #expect(activity.state == .noMatch)
        activity.dismiss()
        activity.follow()
        try await Task.sleep(for: .milliseconds(50))
        #expect(activity.mirroring)
        #expect(recognizer.sessions == 1)
        activity.dismiss()
        // Asked for in Glance, it says why it can't.
        activity.recognize()
        try await Task.sleep(for: .milliseconds(50))
        #expect(activity.state == .failure(.configuration))
        activity.dismiss()
    }

    /// The user, 2026-11-29: "can you just read when macos calls the service and when it does show
    /// until it stops? like the same we did with airdrop".
    @Test("A copy that can't match songs shows the search as it listens, and ends with it")
    func shownTillItStops() async throws {
        let recognizer = Recognizer()
        let activity = MusicRecognitionActivity(backend: recognizer.backend, listens: { false })
        activity.follow()
        #expect(activity.state == .recognizing)
        #expect(activity.mirroring)
        #expect(activity.following)
        try await Task.sleep(for: .milliseconds(30))
        #expect(recognizer.sessions == 0)
        // Its end is the search's, with nothing saved to the library: no song found. One Glance runs
        // itself isn't ended by it.
        activity.followedEnded()
        try await Task.sleep(for: .milliseconds(30))
        #expect(activity.state == .noMatch)
        #expect(!activity.mirroring)
        activity.dismiss()
        let own = MusicRecognitionActivity(backend: recognizer.backend)
        own.recognize()
        own.followedEnded()
        #expect(own.state == .recognizing)
        own.dismiss()
    }

    /// The user, 2026-11-29: "it cant really see? are you SURE?" It could: macOS's search had found
    /// "Cold Blooded" and saved it to the Shazam library.
    @Test("A search only shown ends on the song macOS found, from a little before it began")
    func endsOnFoundSong() async throws {
        let recognizer = Recognizer()
        let song = MusicRecognitionActivity.Song(title: "Cold Blooded", artist: "Backtrack", artworkURL: URL(string: "https://example.com/a.jpg"))
        recognizer.found = song
        let activity = MusicRecognitionActivity(backend: recognizer.backend, listens: { false })
        let began = Date.now
        activity.follow()
        activity.followedEnded()
        // Told twice, by ShazamKit stopping and by Control Center's run ending, it looks once.
        activity.followedEnded()
        try await Task.sleep(for: .milliseconds(30))
        #expect(activity.state == .match(song))
        // Its cover was fetched before it showed, so it comes in whole.
        #expect(recognizer.coversLoaded == 1)
        #expect(activity.cover != nil)
        let asked = try #require(recognizer.foundAskedSince)
        #expect(asked <= began && asked > began - 10)
        activity.dismiss()
    }

    @Test("Cancel on a search only shown stops the run it came from")
    func cancelShown() {
        let recognizer = Recognizer()
        let activity = MusicRecognitionActivity(backend: recognizer.backend, closeDelay: .milliseconds(10), listens: { false })
        var stopped = 0
        activity.stopFollowed = { stopped += 1 }
        activity.follow()
        activity.cancel()
        #expect(stopped == 1)
        #expect(activity.state == .cancelled)
        #expect(!activity.mirroring)
        activity.dismiss()
    }

    /// The user, 2026-11-29: with music going, a search started after it showed as the bubble.
    @Test("A song search takes the notch ahead of music, the music beside it")
    func searchBeforeMusic() {
        #expect(NotchModel.searchBeforeMusic([.music, .recognition]) == [.recognition, .music])
        #expect(NotchModel.searchBeforeMusic([.timer, .music, .recognition]) == [.timer, .recognition, .music])
        // Anything else keeps first come, first served.
        #expect(NotchModel.searchBeforeMusic([.recognition, .music]) == [.recognition, .music])
        #expect(NotchModel.searchBeforeMusic([.music, .timer]) == [.music, .timer])
        #expect(NotchModel.searchBeforeMusic([.timer, .recognition]) == [.timer, .recognition])
    }

    @Test("Control Center's search ending, its run over, ends the search shown")
    func runEnds() {
        var ended = 0
        let activity = ShortcutActivity(source: Shortcuts(), recognitionBegan: { .now })
        activity.absorbedEnded = { ended += 1 }
        activity.progress(.began(publication: 7, shortcut: nil, fraction: 0))
        activity.progress(.ended(publication: 7, cancelled: false))
        #expect(ended == 1)
        // A shortcut's own run ending isn't a search's.
        activity.progress(.began(publication: 8, shortcut: UUID(), fraction: 0))
        activity.progress(.ended(publication: 8, cancelled: false))
        #expect(ended == 1)
    }

    @Test("macOS's search stopping is told once, and never for Glance's own")
    func searchEnds() {
        let watch = SystemRecognitionWatch()
        var ended = 0
        watch.ended = { ended += 1 }
        watch.heard(true)
        watch.heard(false)
        watch.heard(false)
        #expect(ended == 1)
        watch.isOwn = { true }
        watch.heard(true)
        watch.heard(false)
        #expect(ended == 1)
    }

    @Test("It never asks for the microphone, and follows nothing with Menu Bar chosen")
    func leftToMacOS() async throws {
        let recognizer = Recognizer()
        recognizer.permission = .notDetermined
        // Without the microphone allowed, the search is shown, never listened to.
        let asking = MusicRecognitionActivity(backend: recognizer.backend)
        asking.follow()
        #expect(asking.mirroring)
        asking.dismiss()
        recognizer.permission = .denied
        asking.follow()
        #expect(asking.mirroring)
        asking.dismiss()
        recognizer.permission = .authorized
        let menuBar = MusicRecognitionActivity(backend: recognizer.backend, followsElsewhere: { false })
        menuBar.follow()
        #expect(menuBar.state == .idle)
        let off = MusicRecognitionActivity(backend: recognizer.backend, isEnabled: { false })
        off.follow()
        #expect(off.state == .idle)
        try await Task.sleep(for: .milliseconds(30))
        #expect(recognizer.permissionRequests == 0)
        #expect(recognizer.sessions == 0)
    }

    @Test("Cancel stops the search it follows too; one started from Glance stops only itself")
    func cancelStopsFollowed() {
        let recognizer = Recognizer()
        let activity = MusicRecognitionActivity(backend: recognizer.backend, closeDelay: .milliseconds(10))
        var stopped = 0
        activity.stopFollowed = { stopped += 1 }
        activity.follow()
        activity.cancel()
        #expect(stopped == 1)
        #expect(!activity.following)
        activity.dismiss()
        activity.recognize()
        #expect(!activity.following)
        activity.cancel()
        #expect(stopped == 1)
    }

    @Test("An unnamed run that starts as a song search begins isn't shown as a shortcut")
    func runTakenForSearch() {
        let begun = Date.now
        let activity = ShortcutActivity(source: Shortcuts(), recognitionBegan: { begun })
        activity.progress(.began(publication: 1, shortcut: nil, fraction: 0))
        #expect(activity.runs.isEmpty)
        #expect(activity.shown == nil)
        // Its later progress and end don't bring it back.
        activity.progress(.progressed(publication: 1, fraction: 0.4))
        activity.progress(.ended(publication: 1, cancelled: false))
        #expect(activity.runs.isEmpty)
        // A saved shortcut started at the same moment is still a shortcut.
        activity.progress(.began(publication: 2, shortcut: UUID(), fraction: 0))
        #expect(activity.runs.count == 1)
    }

    @Test("An unnamed run with no search beginning near it stays a shortcut")
    func runAlone() {
        let long = Date.now - 30
        let activity = ShortcutActivity(source: Shortcuts(), recognitionBegan: { long })
        activity.progress(.began(publication: 1, shortcut: nil, fraction: 0))
        #expect(activity.runs.count == 1)
        #expect(!ShortcutActivity.isSongSearch(begunAt: nil, runAt: .now))
        #expect(ShortcutActivity.isSongSearch(begunAt: .now, runAt: .now - 2))
        #expect(!ShortcutActivity.isSongSearch(begunAt: .now, runAt: .now - 3))
    }

    @Test("A search heard after its run showed takes the run off the notch, and Cancel stops it")
    func searchAfterRun() {
        var cancelled: [Int] = []
        let activity = ShortcutActivity(source: Shortcuts(), cancelPublication: { cancelled.append($0) })
        activity.progress(.began(publication: 4, shortcut: nil, fraction: 0))
        #expect(activity.shown != nil)
        activity.absorbRecent()
        #expect(activity.runs.isEmpty)
        #expect(activity.shown == nil)
        activity.stopAbsorbed()
        #expect(cancelled == [4])
        // Once it has ended, there's nothing left to stop.
        activity.progress(.ended(publication: 4, cancelled: true))
        activity.stopAbsorbed()
        #expect(cancelled == [4])
    }
}
