//
//  HoverHapticTests.swift
//  GlanceTests
//
//  Created by Gaty on 05/12/2026.
//

import AppKit
import Foundation
import Testing

@testable import Glance

/// The pointer coming onto the notch taps the trackpad once, with `Haptic feedback` on, whether
/// hovering opens the notch or not. Taps are counted, never sent to the trackpad, and the notch's
/// window is never put on screen.
@MainActor
@Suite("A tap as the pointer comes onto the notch", .serialized)
struct HoverHapticTests {
    @Test("Once each time the pointer comes onto it, and none with haptic feedback off")
    func arrivalTap() async throws {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let haptics = defaults.object(forKey: Preferences.haptics)
        let trigger = defaults.object(forKey: Preferences.openTrigger)
        defer {
            defaults.set(haptics, forKey: Preferences.haptics)
            defaults.set(trigger, forKey: Preferences.openTrigger)
        }
        defaults.set(true, forKey: Preferences.haptics)
        defaults.set(OpenTrigger.click.rawValue, forKey: Preferences.openTrigger)
        var taps = 0
        let perform = Opening.perform
        let held = Opening.buttonHeld
        Opening.perform = { _ in taps += 1 }
        Opening.buttonHeld = { false }
        defer { (Opening.perform, Opening.buttonHeld) = (perform, held) }

        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        defer { controller.tearDown() }
        let resting = NotchController.resting(on: screen)
        let on = CGPoint(x: resting.centerX, y: screen.frame.maxY - resting.size.height / 2)
        let away = CGPoint(x: resting.centerX, y: screen.frame.maxY - 300)
        // The music has arrived and settled beside the camera.
        try await Task.sleep(for: .seconds(1))
        taps = 0

        controller.pointerMoved(to: on)
        #expect(taps == 1)
        // Moving about on it doesn't tap again.
        controller.pointerMoved(to: CGPoint(x: on.x + 8, y: on.y))
        #expect(taps == 1)
        controller.pointerMoved(to: away)
        controller.pointerMoved(to: on)
        #expect(taps == 2)

        controller.pointerMoved(to: away)
        defaults.set(false, forKey: Preferences.haptics)
        controller.pointerMoved(to: on)
        #expect(taps == 2)
        controller.pointerMoved(to: away)
    }

    /// With no song, no live activity and the tray off, there's nothing to open, but the notch still
    /// swells under the pointer, tapping as it does, and opens nothing (the user, 2026-12-07).
    @Test("With nothing to open, the notch still swells and taps as the pointer comes onto it")
    func emptyNotchSwells() async throws {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let saved = [Preferences.haptics, Preferences.openTrigger, Preferences.hoverDelay, Preferences.tray].map { ($0, defaults.object(forKey: $0)) }
        defer { for (key, value) in saved { defaults.set(value, forKey: key) } }
        defaults.set(true, forKey: Preferences.haptics)
        defaults.set(OpenTrigger.hover.rawValue, forKey: Preferences.openTrigger)
        defaults.set(0.0, forKey: Preferences.hoverDelay)
        defaults.set(false, forKey: Preferences.tray)
        var taps = 0
        let perform = Opening.perform
        let held = Opening.buttonHeld
        Opening.perform = { _ in taps += 1 }
        Opening.buttonHeld = { false }
        defer { (Opening.perform, Opening.buttonHeld) = (perform, held) }

        let empty = NowPlaying(followsPlayers: false)
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: empty))
        defer { controller.tearDown() }
        let resting = NotchController.resting(on: screen)
        let on = CGPoint(x: resting.centerX, y: screen.frame.maxY - resting.size.height / 2)
        let away = CGPoint(x: resting.centerX, y: screen.frame.maxY - 300)
        try await Task.sleep(for: .milliseconds(300))
        taps = 0

        controller.pointerMoved(to: on)
        #expect(taps == 1)
        controller.pointerMoved(to: away)
        controller.pointerMoved(to: on)
        #expect(taps == 2)
        controller.pointerMoved(to: away)
    }
}
