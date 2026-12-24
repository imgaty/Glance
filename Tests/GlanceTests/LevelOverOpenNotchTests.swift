//
//  LevelOverOpenNotchTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// The sound or the brightness changed with the notch open: it closes, shows the level, and opens back to
/// where it was. The level is announced here, never changed, and clicks are handed to the notch's window.
@Suite("A level over the open notch", .serialized)
@MainActor
struct LevelOverOpenNotchTests {
    @MainActor private struct Notch {
        let controller: NotchController
        let view: NotchEventView
        let start: CGPoint
        let screen: NSScreen
        var model: NotchModel { controller.model }
        var rests: Bool { model.activityTransitionTask == nil && !model.activityControlsHidden }

        func click() {
            view.onMouseDown?(start)
            view.onMouseUp?(start)
        }
    }

    private func opened(playing: Bool = true, timer: Bool = false) async throws -> Notch {
        _ = NSApplication.shared
        Preferences.registerDefaults()
        // The one a level is shown on now.
        let current = ActivityDisplay.shared.current()
        let screen = try #require(NSScreen.screens.first { $0.notchID == current } ?? NSScreen.main)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let player = playing ? NowPlaying.demo(.tour, looksUpSong: false) : NowPlaying(followsPlayers: false)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        let panel = try #require(NSApp.windows.compactMap { $0 as? NotchPanel }.first { !before.contains(ObjectIdentifier($0)) && $0.contentView is NotchEventView })
        // Behind the wallpaper, and taking nothing from the real pointer.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        panel.ignoresMouseEvents = true
        let view = try #require(panel.contentView as? NotchEventView)
        controller.model.activityReducesMotion = false
        if timer { controller.model.changeActivityPresentation { controller.model.timer = .paused(left: 75, total: 120) } }
        let notch = Notch(
            controller: controller, view: view, start: CGPoint(x: NotchController.resting(on: screen).centerX, y: screen.frame.maxY - 8), screen: screen)
        try await settle { notch.rests }
        notch.click()
        try await settle("A click opens it") { notch.model.state == .open && notch.rests }
        return notch
    }

    private func end(_ notch: Notch) {
        Activities.shared.dismiss(.level)
        Activities.shared.dismiss(.incomingCall)
        Activities.shared.dismiss(.focus)
        notch.controller.tearDown()
    }

    private func level(for seconds: Double = 30) {
        Activities.shared.level(NotchAlert(kind: .level, content: .level, spoken: "Sound, 50%", seconds: seconds))
    }

    @Test("Clicked open, it folds once for the level, then is back on the page it was on, and stays")
    func page() async throws {
        let notch = try await opened()
        defer { end(notch) }
        #expect(notch.model.page == .player)
        level(for: 0.8)
        #expect(notch.model.state != .open && notch.model.activityFolded && notch.model.alert?.kind == .level)
        try await settle("Back open by itself") { notch.model.state == .open && notch.rests }
        #expect(notch.model.page == .player && notch.model.expanded == nil && notch.model.alert == nil)
        // Clicked open, it doesn't close with the pointer away.
        try await Task.sleep(for: .seconds(0.5))
        #expect(notch.model.state == .open)
    }

    @Test("A live activity's own view comes back, not the player")
    func activity() async throws {
        let notch = try await opened(playing: false, timer: true)
        defer { end(notch) }
        #expect(notch.model.expanded == .timer)
        level(for: 0.6)
        #expect(notch.model.state != .open)
        try await settle { notch.model.state == .open && notch.rests }
        #expect(notch.model.expanded == .timer)
    }

    @Test("Not to one that ended meanwhile")
    func ended() async throws {
        let notch = try await opened(playing: false, timer: true)
        defer { end(notch) }
        level()
        notch.model.timer = nil
        Activities.shared.dismiss(.level)
        try await settle { notch.rests }
        #expect(notch.model.state != .open)
    }

    @Test("Pressed again on its way back open, the level shows again and the place is kept")
    func pressedAgain() async throws {
        let notch = try await opened()
        defer { end(notch) }
        level()
        try await settle { notch.rests }
        Activities.shared.dismiss(.level)
        #expect(notch.model.alert == nil && notch.model.activityFolded)
        level()
        #expect(notch.model.alert?.kind == .level && notch.model.state != .open)
        try await settle { notch.rests }
        Activities.shared.dismiss(.level)
        try await settle("Open again") { notch.model.state == .open && notch.rests }
    }

    @Test("A click on the level brings it back at once")
    func clickBack() async throws {
        let notch = try await opened()
        defer { end(notch) }
        level()
        try await settle { notch.rests }
        notch.click()
        #expect(notch.model.alert == nil)
        try await settle { notch.model.state == .open && notch.rests }
    }

    @Test("A click anywhere else leaves it closed")
    func clickOutside() async throws {
        let notch = try await opened()
        defer { end(notch) }
        level()
        try await settle { notch.rests }
        notch.controller.clicked(outsideAt: CGPoint(x: notch.screen.frame.midX, y: notch.screen.frame.minY + 100))
        Activities.shared.dismiss(.level)
        try await settle { notch.rests }
        #expect(notch.model.state != .open)
    }

    @Test("A call coming in meanwhile waits behind it, and shows once it's closed; a Focus doesn't close it either")
    func others() async throws {
        let notch = try await opened()
        defer { end(notch) }
        level()
        try await settle { notch.rests }
        var call = NotchAlert(kind: .incomingCall, content: .status(symbol: "phone.fill", tint: .green, text: "Call"), spoken: "Call")
        call.stays = true
        call.display = notch.screen.notchID
        Activities.shared.post(call)
        #expect(notch.model.alert?.kind == .incomingCall)
        try await settle("Open again, over the call") { notch.model.state == .open && notch.rests }
        #expect(notch.model.alert?.kind == .incomingCall)
        // A level over both: the call is next at once, and the notch open again.
        level()
        #expect(notch.model.state != .open && notch.model.alert?.kind == .level)
        try await settle { notch.rests }
        Activities.shared.dismiss(.level)
        #expect(notch.model.alert?.kind == .incomingCall)
        try await settle { notch.model.state == .open && notch.rests }
        Activities.shared.dismiss(.incomingCall)
        #expect(notch.model.state == .open)
    }

    @Test("It gives way however it was opened, but for a menu, a drag, Siri or a lesson; to anything else, only with nothing but the pointer")
    func holds() {
        for hold in NotchController.Hold.allCases {
            let gives = [.clicked, .keyboard, .touch, .presented].contains(hold)
            #expect(NotchController.givesWay(to: .level, heldBy: [hold]) == gives)
            #expect(!NotchController.givesWay(to: .charging, heldBy: [hold]))
        }
        #expect(NotchController.givesWay(to: .level, heldBy: []) && NotchController.givesWay(to: .charging, heldBy: []))
        #expect(!NotchController.givesWay(to: .level, heldBy: [.clicked, .menu]))
    }

    @Test("What a level cut short is next with no rest between them")
    func noRest() {
        let activities = Activities(place: { nil })
        var call = NotchAlert(kind: .incomingCall, content: .level, spoken: "Call")
        call.stays = true
        activities.post(call)
        activities.level(NotchAlert(kind: .level, content: .level, spoken: "Sound, 50%"))
        activities.dismiss(.level)
        #expect(activities.alert?.id == call.id && activities.waiting.isEmpty)
    }
}
