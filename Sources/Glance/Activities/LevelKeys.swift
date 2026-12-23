//
//  LevelKeys.swift
//  Glance
//
//  Created by Gaty on 12/12/2026.
//

import AppKit
import os

/// Holds back a press of the sound's or the brightness's keys until macOS's banner for it is covered
/// (see `BannerCover`), a tenth of a second at most times, and only as no cover is up yet: macOS puts
/// the banner on the screen 55 to 75 ms after it says so, and the cover's first picture takes about
/// 95 ms when none was taken for a while, so 2 of 9 showed for a moment, 7 and 36 ms, on 2026-12-12.
/// The press then goes on as it was: macOS still changes the level. Only the brightness's, with a
/// monitor in focus that macOS can't change, goes no further: Glance changes that monitor's (see
/// `MonitorBrightness`).
///
/// A tap on the session's events, as `NotchSwipes` has, for these keys' kind of event only and on a
/// thread of its own. It needs Accessibility, as the cover does.
final class LevelKeys: @unchecked Sendable {
    static let shared = LevelKeys()

    /// The longest a press waits, should the picture be slow.
    static let longest: Duration = .milliseconds(200)
    /// NSEvent's system-defined events, which CGEventType has no name for.
    private static let systemDefined: UInt32 = 14

    private let lock = NSLock()
    private var thread: Thread?
    private var tap: CFMachPort?
    private var loop: CFRunLoop?
    /// The brightness's keys, up or down, taken from macOS as they were pressed, so that letting go of
    /// one doesn't reach it either. On the tap's thread alone.
    private var taken: Set<Bool> = []

    /// Taps once Accessibility is allowed; asked again as soon as it is (see `AccessibilityAccess`), and as
    /// the settings change. Taken away and allowed again, the old tap stays off: a new one takes its place.
    @MainActor func start() {
        guard AXIsProcessTrusted() else { return }
        lock.withLock {
            if let tap, !CGEvent.tapIsEnabled(tap: tap) {
                CFMachPortInvalidate(tap)
                if let loop { CFRunLoopStop(loop) }
                (self.tap, loop, thread) = (nil, nil, nil)
            }
            guard thread == nil else { return }
            let thread = Thread { [self] in run() }
            thread.name = "Glance level keys"
            thread.qualityOfService = .userInteractive
            self.thread = thread
            thread.start()
        }
    }

    private func run() {
        let told: CGEventTapCallBack = { _, type, event, _ in
            LevelKeys.shared.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(1 << Self.systemDefined),
                callback: told, userInfo: nil)
        else {
            lock.withLock { thread = nil }
            return
        }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        // Kept once it's on, so `start` never takes a new one for one turned off.
        lock.withLock { (self.tap, loop) = (tap, CFRunLoopGetCurrent()) }
        CFRunLoopRun()
    }

    /// Whether an event goes no further.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        // Turned off for being slow, or by the system: back on, unless Accessibility was taken away.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = lock.withLock({ tap }), AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == Self.systemDefined, let event = NSEvent(cgEvent: event) else { return false }
        if let key = BrightnessKey(subtype: event.subtype.rawValue, data: event.data1, flags: event.modifierFlags), takes(key) { return true }
        guard BannerCover.covers(.level), let kind = Self.pressed(subtype: event.subtype.rawValue, data: event.data1) else { return false }
        let began = ContinuousClock.now
        let covered = DispatchSemaphore(value: 0)
        // Named by its kind, as Control Center names the banner after it: the brightness's goes where
        // the display brightness's comes.
        DispatchQueue.main.async { MainActor.assumeIsolated { BannerCover.shared.cover(ahead: .level, kind.rawValue) { covered.signal() } } }
        let late = covered.wait(timeout: .now() + .milliseconds(Int(Self.longest.components.attoseconds / 1_000_000_000_000_000))) == .timedOut
        let held = ContinuousClock.now - began
        if late || held > .milliseconds(5) {
            BannerCover.log.notice("Key held \(Covering.ms(held), privacy: .public)\(late ? ", not covered yet" : "", privacy: .public)")
        }
        return false
    }

    /// Whether a key for the display's brightness is for a monitor Glance changes, the one in focus.
    private func takes(_ key: BrightnessKey) -> Bool {
        guard key.pressed else { return taken.remove(key.up) != nil }
        guard let display = MonitorBrightness.shared.inFocus() else {
            taken.remove(key.up)
            return false
        }
        taken.insert(key.up)
        MonitorBrightness.shared.press(key, on: display)
        return true
    }

    /// Whether an event is a press of a key for the sound or the brightness, the display's or the
    /// keyboard's.
    static func presses(subtype: Int16, data: Int) -> Bool { pressed(subtype: subtype, data: data) != nil }

    /// Which level an event presses a key for, if it's a press of one.
    static func pressed(subtype: Int16, data: Int) -> LevelKind? {
        // IOKit's NX_SUBTYPE_AUX_CONTROL_BUTTONS, the key in the high half, then 0xA for down.
        guard subtype == 8, (data & 0xFF00) >> 8 == 0xA else { return nil }
        // NX_KEYTYPE: sound up, down and mute; brightness up and down; keyboard's light up, down, toggled.
        switch (data & 0xFFFF_0000) >> 16 {
        case 0, 1, 7: return .volume
        case 2, 3: return .display
        case 21, 22, 23: return .keyboard
        default: return nil
        }
    }
}
