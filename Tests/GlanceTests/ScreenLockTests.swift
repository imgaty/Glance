//
//  ScreenLockTests.swift
//  GlanceTests
//
//  Created by Gaty on 10/12/2026.
//

import AppKit
import Foundation
import Testing

@testable import Glance

/// On the lock screen, the notch folds into the camera housing, its swell and the pointer's shrink
/// answer only the housing, and nothing opens (the user, 2026-12-10). The Mac is never locked here:
/// loginwindow's notifications are fed to the state by name, and the notch's window is never put on
/// screen.
@MainActor
@Suite("The notch on the lock screen", .serialized)
struct ScreenLockTests {
    @Test("Locked from the shield going up until the screen is unlocked, in loginwindow's order")
    func order() {
        var state = ScreenLock.State()
        #expect(!state.locked)
        state = state.heard(ScreenLock.shieldRaised)
        #expect(state.locked)
        state = state.heard(ScreenLock.screenLocked)
        #expect(state.locked)
        // Unlocking, the shield goes down a moment before the screen is said to be unlocked.
        state = state.heard(ScreenLock.shieldLowered)
        #expect(state.locked)
        state = state.heard(ScreenLock.screenUnlocked)
        #expect(state == ScreenLock.State())

        // A shield up and down again with no lock, and anything else heard, leave it as it was.
        state = state.heard(ScreenLock.shieldRaised).heard(ScreenLock.shieldLowered)
        #expect(!state.locked)
        #expect(state.heard("com.apple.screenLockUIIsHidden") == state)
    }

    @Test("Above the lock screen while locked, with the desktop otherwise")
    func levels() {
        #expect(NotchSpace.lockScreenLevel == 300)
        #expect(NotchSpace.desktopLevel == 0)
        // WindowServer takes no level past 600 (VoiceOver's), and turns down anything higher.
        #expect(NotchSpace.lockScreenLevel + 1 <= 600)
    }

    @Test("As macOS slides between desktops, over them all and still under the lock screen, then back with the desktop")
    func sliding() async throws {
        // The Dock lifts a display's Spaces to 0, 1, 2 and so on, and 16 desktops is the most it makes.
        #expect(NotchSpace.level(aboveLockScreen: false, aboveDesktops: true) > 32)
        #expect(NotchSpace.level(aboveLockScreen: false, aboveDesktops: true) < NotchSpace.lockScreenLevel)
        #expect(NotchSpace.level(aboveLockScreen: true, aboveDesktops: true) > NotchSpace.lockScreenLevel)
        #expect(NotchSpace.level(aboveLockScreen: false, aboveDesktops: false) == NotchSpace.desktopLevel)

        _ = NSApplication.shared
        // A swipe that slides nothing, at the last desktop or let go at once, leaves it there no longer.
        NotchSpace.mayStartSwitching(surely: true)
        #expect(NotchSpace.shownLevel == NotchSpace.slidingLevel)
        #expect(NotchSpace.lowLevel == NotchSpace.slidingLevel)
        try await settle("back with the desktop") { NotchSpace.shownLevel == NotchSpace.desktopLevel }
        #expect(NotchSpace.lowLevel == NotchSpace.desktopLevel)
    }

    @Test("Unlocked, no lock screen is left fading out, so the notch goes straight back with the desktop")
    func noLockScreenUnlocked() {
        // Tests run unlocked; loginwindow shows windows only while the lock screen is up or fading out.
        #expect(!ScreenLock.shared.isLocked)
        #expect(!ScreenLock.lockScreenShowing())
    }

    @Test("Locked, the notch folds into the housing, swells only there, opens nothing, and comes back unlocked")
    func foldsAndOpensNothing() async throws {
        _ = NSApplication.shared
        #expect(!PointerShrink.live)
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        defer { controller.tearDown() }
        let resting = NotchController.resting(on: screen)
        let top = screen.frame.maxY, h = resting.size.height
        let away = CGPoint(x: resting.centerX, y: top - 300)
        // The music has arrived and settled beside the camera.
        try await Task.sleep(for: .seconds(1))
        let unlocked = try #require(controller.pointerShapes.first)
        #expect(unlocked.rect.width > resting.size.width + 20)
        // Where the music's trailing side is, past the housing.
        let beside = CGPoint(x: resting.centerX + resting.size.width / 2 + 12, y: top - h / 2)
        #expect(unlocked.contains(beside))

        controller.locked = true
        #expect(controller.model.collapsed && controller.model.locked && controller.model.state == .closed)
        try await Task.sleep(for: .milliseconds(600))
        let housing = try #require(controller.pointerShapes.first)
        #expect(abs(housing.rect.width - resting.size.width) < 0.5)
        #expect(!housing.contains(beside))
        // Over nothing beside the housing, nothing swells.
        controller.pointerMoved(to: beside)
        #expect(controller.model.outline == .zero)
        // On the housing, it swells as unlocked.
        controller.pointerMoved(to: CGPoint(x: resting.centerX, y: top - h + 0.5))
        #expect(controller.model.outline.bottom > 0)
        controller.pointerMoved(to: away)
        // Nothing opens, from the keyboard or VoiceOver, and nothing takes the keyboard.
        controller.toggleFromKeyboard(.player)
        controller.model.openNotch()
        #expect(controller.model.state == .closed)

        controller.locked = false
        #expect(!controller.model.collapsed && !controller.model.locked)
        try await Task.sleep(for: .milliseconds(800))
        let back = try #require(controller.pointerShapes.first)
        #expect(back.contains(beside))
    }

    @Test("Unlocked over a full-screen app, the notch keeps to the housing")
    func fullScreenHolds() async throws {
        _ = NSApplication.shared
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        defer { controller.tearDown() }
        guard controller.model.hasCamera else { return }
        try await Task.sleep(for: .milliseconds(300))
        controller.fullScreen = true
        controller.locked = true
        controller.locked = false
        #expect(controller.model.collapsed)
        controller.fullScreen = false
        #expect(!controller.model.collapsed)
    }

    @Test("Locked, the volume and the brightness come out of the housing as they're pressed and fold back as they go; nothing else does")
    func levelsWhileLocked() async throws {
        _ = NSApplication.shared
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        defer {
            controller.tearDown()
            Activities.shared.dismiss(.level)
            Activities.shared.dismiss(.focus)
        }
        try await Task.sleep(for: .milliseconds(300))
        controller.locked = true
        #expect(controller.model.collapsed)
        Activities.shared.level(NotchAlert(kind: .level, content: .level, spoken: "Volume", seconds: 0.8))
        try await settle { controller.model.alert?.kind == .level }
        #expect(!controller.model.collapsed)
        try await settle { controller.model.alert == nil }
        #expect(controller.model.collapsed)
        // Anything else announced stays folded away.
        Activities.shared.post(NotchAlert(kind: .focus, content: .status(symbol: "moon.fill", tint: .indigo, text: "On"), spoken: "On", seconds: 0.8))
        try await settle { controller.model.alert?.kind == .focus }
        #expect(controller.model.collapsed)
        controller.locked = false
        #expect(!controller.model.collapsed)
    }
}
