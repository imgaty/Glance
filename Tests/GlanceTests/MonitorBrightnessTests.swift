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
