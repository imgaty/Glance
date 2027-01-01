//
//  AccessibilityAccess.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit

/// Starts what's always going with Accessibility as soon as that's allowed. Each looked for itself only as
/// something else happened: macOS's banners went unseen by Glance for a minute (the user, 2026-12-23).
@MainActor
final class AccessibilityAccess: NSObject {
    static let shared = AccessibilityAccess()

    /// macOS tells every app that its list of those allowed changed, a moment before the change can be read.
    private static let listChanged = Notification.Name("com.apple.accessibility.api")
    private static let pauses: [Duration] = [.zero, .milliseconds(200), .milliseconds(300), .milliseconds(500), .seconds(1)]

    /// Whether Glance may control every app, as taking a key on its way to macOS takes. Since macOS 27.3 one may be
    /// allowed by itself, and `AXIsProcessTrusted` says yes to that too.
    nonisolated static var isWhole: Bool {
        guard #available(macOS 27.3, *) else { return AXIsProcessTrusted() }
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary)
    }

    /// Off in tests, which would hear this Mac's own swipes and keys.
    private var watching = false
    private var looking: Task<Void, Never>?

    func watch() {
        guard !watching else { return }
        watching = true
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(changed), name: Self.listChanged, object: nil, suspensionBehavior: .deliverImmediately)
        look()
    }

    @objc private func changed() {
        looking?.cancel()
        looking = Task {
            for pause in Self.pauses {
                try? await Task.sleep(for: pause)
                guard !Task.isCancelled else { return }
                look()
            }
        }
    }

    /// What's going already stays as it is.
    func look() {
        guard watching else { return }
        // They're taken in another way without it.
        LevelKeyMap.shared.update()
        guard AXIsProcessTrusted() else { return }
        NotchSwipes.shared.start()
        MenuBarBanners.shared.follow()
        if MonitorBrightness.isOn() { LevelKeys.shared.start() }
    }
}
