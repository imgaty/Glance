//
//  MonitorBrightnessTests.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import AppKit
import Testing

@testable import Glance

@Suite("The brightness keys change the monitor in focus")
struct MonitorBrightnessTests {
    @Test("The question and the change are as DDC/CI writes them")
    func messages() {
        #expect(MonitorLine.question(0x10) == [0x82, 0x01, 0x10, 0xAC])
        #expect(MonitorLine.change(0x10, to: 50) == [0x84, 0x03, 0x10, 0x00, 0x32, 0x9A])
        // Past one byte.
        #expect(MonitorLine.change(0x10, to: 0x0123).prefix(5) == [0x84, 0x03, 0x10, 0x01, 0x23])
    }

    @Test("An answer gives the level and the most, and a broken one nothing")
    func answers() {
        // An ASUS VG289Q1A's own, at its brightest (2026-12-19).
        let asus: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x64, 0xA4]
        let read = MonitorLine.answer(asus, for: 0x10)
        #expect(read?.value == 100 && read?.most == 100)
        // For another setting, with a byte changed, saying it has no such setting, or empty.
        #expect(MonitorLine.answer(asus, for: 0x12) == nil)
        var broken = asus
        broken[9] = 0x32
        #expect(MonitorLine.answer(broken, for: 0x10) == nil)
        var none = asus
        none[3] = 0x01
        none[10] ^= 0x01
        #expect(MonitorLine.answer(none, for: 0x10) == nil)
        #expect(MonitorLine.answer([UInt8](repeating: 0, count: 11), for: 0x10) == nil)
        #expect(MonitorLine.answer([], for: 0x10) == nil)
    }

    @Test("A monitor's line is found by the part of the Mac that drives it")
    func lines() {
        let first = "IOService:/AppleARMPE/arm-io@10F00000/AppleH16GFamilyIO/dispext0@84000000/IOMobileFramebufferShim"
        let own = "IOService:/AppleARMPE/arm-io@10F00000/AppleH16GFamilyIO/disp0@8000000/IOMobileFramebufferShim"
        #expect(MonitorLine.driver(of: first) == "dispext0")
        #expect(MonitorLine.driver(of: own) == nil)
        let line = "IOService:/AppleARMPE/arm-io@10F00000/AppleH16GFamilyIO/dcpext0@86E00000/AFKEPInterfaceServiceKextV2/dispext0:dcpav-service-epic:0/DCPAVServiceProxy"
        #expect(MonitorLine.serves(line, driver: "dispext0"))
        #expect(!MonitorLine.serves(line, driver: "dispext1"))
        #expect(!MonitorLine.serves(line.replacingOccurrences(of: "dispext0:", with: "dispext01:"), driver: "dispext0"))
    }

    @Test("A press is a sixteenth, a quarter of that with Shift and Option, and stops at the ends")
    func steps() {
        #expect(MonitorBrightness.step(from: 1, up: false, fine: false) == 0.9375)
        #expect(MonitorBrightness.step(from: 0.9375, up: true, fine: false) == 1)
        #expect(MonitorBrightness.step(from: 1, up: true, fine: false) == 1)
        #expect(MonitorBrightness.step(from: 0, up: false, fine: false) == 0)
        #expect(MonitorBrightness.step(from: 0.5, up: true, fine: true) == 0.515625)
        // From between two steps, on to the next.
        #expect(MonitorBrightness.step(from: 0.7, up: true, fine: false) == 0.75)
        #expect(MonitorBrightness.step(from: 0.7, up: false, fine: false) == 0.6875)
        // Down to nothing and back up takes 16 each way, with no step lost to rounding.
        var level = 1.0
        for _ in 0..<16 { level = MonitorBrightness.step(from: level, up: false, fine: false) }
        #expect(level == 0)
        for _ in 0..<15 { level = MonitorBrightness.step(from: level, up: true, fine: false) }
        #expect(level == 0.9375)
    }

    @Test("Only the display brightness's keys are taken, alone or with Shift and Option")
    func keys() {
        let up = BrightnessKey(subtype: 8, data: 2 << 16 | 0xA00, flags: [])
        #expect(up?.up == true && up?.fine == false && up?.pressed == true)
        let released = BrightnessKey(subtype: 8, data: 3 << 16 | 0xB00, flags: [])
        #expect(released?.up == false && released?.pressed == false)
        // Held, which repeats the press; with Caps Lock and the function key down too.
        #expect(BrightnessKey(subtype: 8, data: 3 << 16 | 0xA01, flags: [.function, .capsLock])?.pressed == true)
        #expect(BrightnessKey(subtype: 8, data: 2 << 16 | 0xA00, flags: [.shift, .option])?.fine == true)
        // macOS's own: Displays in System Settings, mirroring, Apple's monitors.
        for flags: NSEvent.ModifierFlags in [.option, .command, .control, .shift] {
            #expect(BrightnessKey(subtype: 8, data: 2 << 16 | 0xA00, flags: flags) == nil)
        }
        // The sound's, the keyboard's light's, and another kind of event.
        for key in [0, 1, 7, 21, 22, 23] { #expect(BrightnessKey(subtype: 8, data: key << 16 | 0xA00, flags: []) == nil) }
        #expect(BrightnessKey(subtype: 1, data: 2 << 16 | 0xA00, flags: []) == nil)
    }

    @Test("With the notch off, or at the bench, the keys are macOS's")
    func off() throws {
        let name = "dev.vibe.Glance.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: Preferences.notchEnabled)
        #expect(MonitorBrightness.isOn(defaults: defaults, atBench: false))
        #expect(!MonitorBrightness.isOn(defaults: defaults, atBench: true))
        defaults.set(false, forKey: Preferences.notchEnabled)
        #expect(!MonitorBrightness.isOn(defaults: defaults, atBench: false))
    }
}
