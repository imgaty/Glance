import AppKit
import Foundation
import Testing

@testable import Glance

/// A new song beside other live activities: everything folds to the housing together, the song
/// comes out in the notch with its cover and name, and everything folds again and comes back in its
/// order (the user, 2026-12-09).
@MainActor
@Suite("A new song beside other activities", .serialized)
struct SongAnnouncementTests {
    private func model() -> NotchModel {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        model.activityReducesMotion = false
        return model
    }

    /// The music, a timer and the stopwatch, started in the order given.
    private func start(_ order: [NotchModel.Activity], in model: NotchModel) {
        for activity in order {
            model.changeActivityPresentation {
                switch activity {
                case .music: model.activity = true
                // Still, so what they show keeps its width through the test.
                case .timer: model.timer = .paused(left: 75, total: 120)
                case .stopwatch: model.stopwatch = .stopped(elapsed: 31)
                default: Issue.record("Not used here")
                }
            }
        }
        model.cancelActivityTransition()
    }

    /// At the housing: nothing beside the camera, the bubble in the notch's end.
    private func expectHousing(_ model: NotchModel, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(model.activityFolded, sourceLocation: sourceLocation)
        #expect(model.metrics.bodyWidth == model.closedSize.width, sourceLocation: sourceLocation)
        #expect(model.metrics.height == model.closedSize.height, sourceLocation: sourceLocation)
        #expect(model.metrics.fold == 0, sourceLocation: sourceLocation)
        #expect(model.detached == nil && model.bubbleMerged, sourceLocation: sourceLocation)
    }

    private func finishTransition(_ model: NotchModel) async throws {
        let transition = try #require(model.activityTransitionTask)
        await transition.value
    }

    @Test(
        "Every activity folds together, the new song shows in the notch, and all of them come back in their order",
        arguments: [[NotchModel.Activity.music, .timer], [.timer, .music], [.timer, .stopwatch, .music]])
    func foldShowExpand(_ started: [NotchModel.Activity]) async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        start(started, in: model)
        let order = model.activities
        let beside = model.detached
        let wing = model.wing
        #expect(order == started)
        #expect(beside == started[1])

        // As the controller announces it.
        model.changeActivityPresentation {
            model.popWing = 150
            model.activity = true
            model.pop = true
        }
        expectHousing(model)
        #expect(model.activities.first == .music)
        #expect(model.songAnnouncedAhead == (started.first != .music))
        try await finishTransition(model)
        // The song alone in the notch, its name beside the camera; the rest folded away with it.
        #expect(!model.activityFolded)
        #expect(model.activities.first == .music && model.musicShown)
        #expect(model.detached == nil && model.metrics.fold == 0)
        #expect(model.wing == 150)
        #expect(model.metrics.bodyWidth > model.closedSize.width)

        // Its moment over, as the controller ends it.
        model.changeActivityPresentation(animation: IslandMotion.fold) { model.pop = false }
        expectHousing(model)
        #expect(model.activities == order)
        try await finishTransition(model)
        // Everything back as it was, the second budded off again.
        #expect(!model.activityFolded && !model.bubbleMerged)
        #expect(model.activities == order)
        #expect(model.detached == beside)
        #expect(model.wing == wing)
    }

    @Test("Only a song announced ahead of its place opens its player as from the bubble it goes back to")
    func announcedAhead() {
        #expect(NotchModel.announcedFirst([.timer, .music], announcing: true) == [.music, .timer])
        #expect(NotchModel.announcedFirst([.timer, .stopwatch, .music], announcing: true) == [.music, .timer, .stopwatch])
        #expect(NotchModel.announcedFirst([.timer, .music], announcing: false) == [.timer, .music])
        // Not playing, or stepped aside, there's no song to bring forward.
        #expect(NotchModel.announcedFirst([.timer], announcing: true) == [.timer])
        let model = model()
        defer { model.cancelActivityTransition() }
        start([.music, .timer], in: model)
        model.pop = true
        #expect(!model.songAnnouncedAhead)
        model.pop = false
        model.activity = false
        model.activity = true
        #expect(model.activities == [.timer, .music])
        #expect(!model.songAnnouncedAhead)
        model.pop = true
        #expect(model.songAnnouncedAhead)
        model.appHidden = [.music]
        #expect(!model.songAnnouncedAhead && model.activities == [.timer])
    }

    @Test("Opening the player over a song announced ahead of its place goes through the housing, the notch's own activity beside it")
    func openOverAnnouncement() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        start([.timer, .music], in: model)
        model.changeActivityPresentation {
            model.popWing = 150
            model.pop = true
        }
        try await finishTransition(model)
        // As a click on it opens it (see `NotchController.open`).
        model.openedFromBubble = model.songAnnouncedAhead
        model.expanded = model.expansion(fromBubble: false)
        #expect(model.openedFromBubble && model.expanded == nil)
        model.open()
        #expect(model.activityFolded && model.bubbleMerged)
        try await finishTransition(model)
        // The announcement is over: the song back in its place, its player open, the timer beside it.
        #expect(model.state == .open && !model.pop)
        #expect(model.activities == [.timer, .music])
        #expect(model.bubbleRests && !model.bubbleMerged)

        model.close()
        #expect(model.activityFolded)
        try await finishTransition(model)
        #expect(model.state == .closed && !model.activityFolded)
        #expect(model.detached == .music && !model.bubbleMerged)
    }

    @Test("A new song's report folds the notch at once, before its cover can change in place, and takes the notch from a timer")
    func reportFoldsAtOnce() async throws {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let keys = [Preferences.liveActivity, Preferences.musicTrackPop, Preferences.liveActivityPlace, NotchModel.orderKey]
        let saved = keys.map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in saved {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        defaults.set(true, forKey: Preferences.liveActivity)
        defaults.set(true, forKey: Preferences.musicTrackPop)
        defaults.set(LiveActivityPlace.notch.rawValue, forKey: Preferences.liveActivityPlace)
        defaults.removeObject(forKey: NotchModel.orderKey)

        func report(_ title: String, playing: Bool) -> [String: Any] {
            ["title": title, "artist": "Artist", "album": "Album", "duration": 200.0, "elapsed": 10.0, "playing": playing, "mediaType": "music"]
        }
        let player = NowPlaying(followsPlayers: false)
        player.apply(report("First Song", playing: false))
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        // Behind the wallpaper, never over the desktop.
        let panel = NSApp.windows.first { !before.contains(ObjectIdentifier($0)) && $0 is NotchPanel }
        panel?.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        defer { controller.tearDown() }
        let model = controller.model
        model.activityReducesMotion = false
        model.changeActivityPresentation { model.timer = .running(until: .now + 600, total: 600) }
        player.apply(report("First Song", playing: true))
        try await settle { model.activities == [.timer, .music] && model.activityTransitionTask == nil }
        // Nothing is announced in the notch's first two seconds.
        try await Task.sleep(for: .seconds(2.1))
        try await settle { model.activityTransitionTask == nil }

        player.apply(report("Second Song", playing: true))
        // Once the rest of the report is in, the very next turn: no wait in which the bubble's cover
        // could change in place first.
        for _ in 0..<3 { await Task.yield() }
        #expect(model.pop)
        expectHousing(model)
        #expect(model.activities == [.music, .timer])
        try await finishTransition(model)
        #expect(model.musicShown && model.detached == nil)
        #expect(model.wing == LiveActivityView.popWing(title: "Second Song", artist: "Artist", restingHeight: model.closedSize.height))
    }
}
