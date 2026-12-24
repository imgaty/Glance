//
//  AccessibilityAccess.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit

/// Starts what's always going with Accessibility as soon as that's allowed. Each looked for itself only as
/// something else happened, the swipes as the notch opened: allowed while it was open already, as in the
/// welcome tour, three fingers still moved between desktops till it was closed and opened again, and macOS's
/// banners went unseen by Glance for a minute (the user, 2026-12-23).
@MainActor
final class AccessibilityAccess: NSObject {
    static let shared = AccessibilityAccess()

    /// macOS tells every app that its list of those allowed changed, a moment before the change can be read.
    private static let listChanged = Notification.Name("com.apple.accessibility.api")
    private static let pauses: [Duration] = [.zero, .milliseconds(200), .milliseconds(300), .milliseconds(500), .seconds(1)]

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
        guard watching, AXIsProcessTrusted() else { return }
        NotchSwipes.shared.start()
        MenuBarBanners.shared.follow()
        if MonitorBrightness.isOn() { LevelKeys.shared.start() }
    }
}
