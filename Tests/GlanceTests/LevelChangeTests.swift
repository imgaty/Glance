//
//  LevelChangeTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// Nothing here presses a key: that would change this Mac's own sound and brightness.
@Suite("The sound's and the brightness's keys do what macOS does with them")
struct LevelChangeTests {
    @Test("A press is a sixteenth, a quarter of that with Shift and Option, and stops at the ends")
    func steps() {
        #expect(LevelChange.step(from: 1, up: false, fine: false) == 0.9375)
        #expect(LevelChange.step(from: 0.9375, up: true, fine: false) == 1)
        #expect(LevelChange.step(from: 1, up: true, fine: false) == 1)
        #expect(LevelChange.step(from: 0, up: false, fine: false) == 0)
        #expect(LevelChange.step(from: 0.5, up: true, fine: true) == 0.515625)
        #expect(LevelChange.step(from: 0.5, up: false, fine: true) == 0.484375)
        // Down to nothing and back up takes 16 each way, with no step lost to rounding.
        var level = 1.0
        for _ in 0..<16 { level = LevelChange.step(from: level, up: false, fine: false) }
        #expect(level == 0)
        for _ in 0..<15 { level = LevelChange.step(from: level, up: true, fine: false) }
        #expect(level == 0.9375)
    }

    @Test("From between two steps, it goes where macOS's keys go")
    func betweenSteps() {
        // The brightness, by the light in the room, as Control Center logged it on 2026-12-23.
        #expect(LevelChange.step(from: 0.622544, up: true, fine: false) == 0.6875)
        // Up to the next step; down past the last one.
        #expect(LevelChange.step(from: 0.7, up: true, fine: false) == 0.75)
        #expect(LevelChange.step(from: 0.7, up: false, fine: false) == 0.625)
        // What an output rounds is on the step.
        for rounded in [0.8749902, 0.875, 0.8750098, 0.87, 0.88] {
            #expect(LevelChange.step(from: rounded, up: true, fine: false) == 0.9375)
            #expect(LevelChange.step(from: rounded, up: false, fine: false) == 0.8125)
        }
    }

    @Test("Each key is told, pressed, held or let go, alone or with Shift and Option")
    func keys() {
        for (number, name) in [(0, LevelKey.Name.soundUp), (1, .soundDown), (7, .mute), (2, .brighter), (3, .dimmer), (21, .lightUp), (22, .lightDown)] {
            let pressed = LevelKey(subtype: 8, data: number << 16 | 0xA00, flags: [])
            #expect(pressed?.name == name && pressed?.pressed == true && pressed?.again == false && pressed?.fine == false)
            // Held, with Caps Lock and the function key down too.
            let again = LevelKey(subtype: 8, data: number << 16 | 0xA01, flags: [.function, .capsLock])
            #expect(again?.pressed == true && again?.again == true)
            #expect(LevelKey(subtype: 8, data: number << 16 | 0xA00, flags: [.shift, .option])?.fine == true)
            // macOS's own: the level's page in System Settings, mirroring, another display's brightness.
            for flags: NSEvent.ModifierFlags in [.option, .command, .control, [.shift, .command], [.shift, .option, .control]] {
                #expect(LevelKey(subtype: 8, data: number << 16 | 0xA00, flags: flags) == nil)
                // Let go, it's the key that was pressed, whatever is held by then.
                #expect(LevelKey(subtype: 8, data: number << 16 | 0xB00, flags: flags)?.name == name)
            }
            #expect(LevelKey(subtype: 8, data: number << 16 | 0xB00, flags: [])?.pressed == false)
        }
        let kinds = [0, 7, 1, 2, 3, 21, 22].map { LevelKey(subtype: 8, data: $0 << 16 | 0xA00, flags: []) }
        #expect(kinds.map { $0?.kind } == [.volume, .volume, .volume, .display, .display, .keyboard, .keyboard])
        #expect(kinds.map { $0?.up } == [true, false, false, true, false, true, false])
        // Shift alone turns the sound's click round, and means nothing for the brightness.
        #expect(LevelKey(subtype: 8, data: 0xA00, flags: .shift)?.shift == true)
        #expect(LevelKey(subtype: 8, data: 2 << 16 | 0xA00, flags: .shift) == nil)
        // The one that turns the keyboard's light on and off, with which macOS does nothing, play, and another kind of event.
        for key in [23, 16] { #expect(LevelKey(subtype: 8, data: key << 16 | 0xA00, flags: []) == nil) }
        #expect(LevelKey(subtype: 1, data: 0xA00, flags: []) == nil)
        #expect(LevelKey(subtype: 8, data: 0xC00, flags: []) == nil)
    }

    @Test("With every notch out of sight, macOS's banner says the level, uncovered")
    func outOfSight() throws {
        let name = "dev.vibe.Glance.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for key in [Preferences.notchEnabled, Preferences.activityLevels, Preferences.activityFocus] { defaults.set(true, forKey: key) }
        #expect(MenuBarBanners.hides(.level, defaults: defaults, atBench: false, inSight: true))
        #expect(!MenuBarBanners.hides(.level, defaults: defaults, atBench: false, inSight: false))
        #expect(MenuBarBanners.hides(.focus, defaults: defaults, atBench: false, inSight: false))
    }

    @Test("The output, the display and the keyboard's light read as macOS has them")
    func reading() {
        if let output = SoundOutput.current(), let level = output.level {
            #expect((0...1).contains(level))
            #expect(LevelWatch.volume() == (output.isMuted == true ? 0 : level))
        }
        if let display = DisplayServices.only() {
            #expect(DisplayServices.brightness(of: display).map((0...1).contains) == true)
        }
        #expect(KeyboardLight.level.map((0...1).contains) == (KeyboardLight.isThere ? true : nil))
    }
}
