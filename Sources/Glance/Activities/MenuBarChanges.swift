//
//  MenuBarChanges.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import AppKit
import ApplicationServices

/// When the menu bar last changed, so what's looked for in it all day, an alarm ringing, a recording,
/// an app's Live Activity, is looked for once it changes rather than every second or so: each look
/// goes through everything the menu bar holds, every other app's items too, and those looks were
/// nearly all Glance did with nothing going on. The menu bar tells of a Live Activity's pill within
/// 90 ms of its starting, as of its going, and otherwise says nothing (seen on macOS 27.3).
final class MenuBarChanges: @unchecked Sendable {
    static let shared = MenuBarChanges()

    /// The menu bar's own app.
    private static let menuBarAgent = "com.apple.MenuBarAgent"
    /// What it's told of: something new in it, and something gone.
    private static let told = [kAXCreatedNotification, kAXWindowCreatedNotification, kAXUIElementDestroyedNotification]

    private let lock = NSLock()
    private var changed = Date.distantPast
    private let following = NSLock()
    private var agent: pid_t = 0
    private var observer: AXObserver?

    /// When it last changed, or nil while it can't be followed, as without Accessibility. Followed
    /// from the first time it's asked, and anew should the menu bar start again.
    var last: Date? {
        guard follow() else { return nil }
        return lock.withLock { changed }
    }

    private func follow() -> Bool {
        following.withLock {
            guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: Self.menuBarAgent).first?.processIdentifier else { return false }
            guard agent != self.agent else { return true }
            let changes: AXObserverCallback = { _, _, _, _ in MenuBarChanges.shared.hasChanged() }
            var made: AXObserver?
            guard AXIsProcessTrusted(), AXObserverCreate(agent, changes, &made) == .success, let made else { return false }
            let app = AXUIElementCreateApplication(agent)
            AXUIElementSetMessagingTimeout(app, 0.25)
            for name in Self.told where AXObserverAddNotification(made, app, name as CFString, nil) != .success { return false }
            if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
            observer = made
            self.agent = agent
            hasChanged()
            return true
        }
    }

    private func hasChanged() {
        lock.withLock { changed = .now }
    }
}

/// Something looked for in the menu bar again and again: what was found last stands until the menu bar
/// changes. One found that's followed, as a recording is until it stops, is looked at every time.
final class MenuBarLook<Found>: @unchecked Sendable {
    /// How long after a change it's still looked for: what shows is put together over a moment.
    static var settles: TimeInterval { 3 }
    /// How long it goes without a look though nothing's said to have changed, should that go unsaid.
    static var atMost: TimeInterval { 15 }

    private let changed: () -> Date?
    private let now: () -> Date
    private let follows: (Found) -> Bool
    private let lock = NSLock()
    private var last: (found: Found, at: Date)?

    /// `follows` says whether what's found is looked at every time.
    init(changed: @escaping () -> Date? = { MenuBarChanges.shared.last }, now: @escaping () -> Date = { .now }, follows: @escaping (Found) -> Bool) {
        self.changed = changed
        self.now = now
        self.follows = follows
    }

    /// What `look` finds, or what it found last if nothing's changed since. `always` looks regardless.
    func read(always: Bool = false, _ look: () throws -> Found) rethrows -> Found {
        // Asked before looking, as what changes meanwhile is for the next look.
        let changed = changed(), now = now()
        if !always, let changed, let last = lock.withLock({ last }), last.at >= changed + Self.settles, now < last.at + Self.atMost { return last.found }
        lock.withLock { last = nil }
        let found = try look()
        if !follows(found) { lock.withLock { last = (found, now) } }
        return found
    }
}
