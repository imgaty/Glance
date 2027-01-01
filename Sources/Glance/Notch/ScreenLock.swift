//
//  ScreenLock.swift
//  Glance
//
//  Created by Gaty on 10/12/2026.
//

import AppKit
import os

/// Whether the Mac's screen is locked, as loginwindow tells every app. It counts from the moment the
/// lock screen's shield goes up, which loginwindow says about 75 ms before it says the screen is
/// locked, and before the lock screen fades in (its log, 2026-12-10), until the screen is unlocked and
/// the shield is down again. Read from the session at the start, for Glance opened while locked.
@MainActor
final class ScreenLock: NSObject {
    static let shared = ScreenLock()

    /// What loginwindow has said, in the order it says it: the shield up, the screen locked; on
    /// unlocking, the shield down, the screen unlocked.
    struct State: Equatable {
        var shielded = false
        var screenLocked = false

        var locked: Bool { shielded || screenLocked }

        /// After one of loginwindow's notifications, by its name; the same for any other.
        func heard(_ name: String) -> State {
            var next = self
            switch name {
            case ScreenLock.shieldRaised: next.shielded = true
            case ScreenLock.screenLocked: next.screenLocked = true
            case ScreenLock.shieldLowered: next.shielded = false
            case ScreenLock.screenUnlocked:
                next.screenLocked = false
                next.shielded = false
            default: break
            }
            return next
        }
    }

    nonisolated static let shieldRaised = "com.apple.shieldWindowRaised"
    nonisolated static let screenLocked = "com.apple.screenIsLocked"
    nonisolated static let shieldLowered = "com.apple.shieldWindowLowered"
    nonisolated static let screenUnlocked = "com.apple.screenIsUnlocked"

    private(set) var state: State
    var isLocked: Bool { state.locked }
    /// Told each time the screen locks or unlocks.
    var changed: (@MainActor (Bool) -> Void)?

    private static let log = Logger(subsystem: "dev.vibe.Glance", category: "lock")

    private override init() {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        state = State(screenLocked: session?["CGSSessionScreenIsLocked"] as? Bool == true)
        super.init()
        // Delivered at once: Glance is hardly ever the app in front, and AppKit holds other
        // notifications from other apps back until it is.
        let center = DistributedNotificationCenter.default()
        for name in [Self.shieldRaised, Self.screenLocked, Self.shieldLowered, Self.screenUnlocked] {
            center.addObserver(self, selector: #selector(heard(_:)), name: Notification.Name(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
    }

    @objc nonisolated private func heard(_ note: Notification) {
        let name = note.name.rawValue
        if Thread.isMainThread {
            MainActor.assumeIsolated { take(name) }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { self.take(name) } }
        }
    }

    /// Whether the lock screen is still on screen: loginwindow shows windows only while it's up,
    /// and on unlocking it fades the lock screen out for about a quarter of a second more, after it
    /// says the screen is unlocked (measured, 2026-12-10).
    nonisolated static func lockScreenShowing() -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { $0[kCGWindowOwnerName as String] as? String == "loginwindow" }
    }

    private func take(_ name: String) {
        let was = state.locked
        state = state.heard(name)
        Self.log.notice("\(name, privacy: .public): locked \(self.state.locked, privacy: .public)")
        guard state.locked != was else { return }
        LevelKeyMap.shared.update()
        changed?(state.locked)
    }
}
