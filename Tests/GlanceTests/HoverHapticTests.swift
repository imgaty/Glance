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
        Opening.perform = { _ in taps += 1 }
        defer { Opening.perform = perform }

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
}
