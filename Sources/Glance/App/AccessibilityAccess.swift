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

/// Has Glance allowed in Accessibility's list in System Settings, and puts that away once it is. Asked, macOS
/// 27.4 no longer shows a question that leads there: Glance is only among those its Add button offers, with
/// nothing on screen (the user, 2026-12-24).
@MainActor
final class AccessibilityList {
    static let shared = AccessibilityList()

    /// Tests have their own, so that nothing is asked of this Mac.
    struct System {
        var ask: () -> Void = SpotifyMenu.askForPermission
        var isAllowed: () -> Bool = { AXIsProcessTrusted() }
        /// macOS's question is up, with its own button to the list.
        var isAsking: () -> Bool = { PermissionDialog.shown().contains(where: \.accessibility) }
        /// The System Settings that are open, by their process.
        var open: () -> Set<pid_t> = { Set(NSRunningApplication.runningApplications(withBundleIdentifier: settingsApp).map(\.processIdentifier)) }
        var show: () -> Void = { NSWorkspace.shared.open(place) }
        var quit: (pid_t) -> Void = { NSRunningApplication(processIdentifier: $0)?.terminate() }
        /// How long macOS's question is waited for, how often the answer is looked for, and how long the list
        /// stays in sight with Glance allowed.
        var pauses: (question: Duration, look: Duration, seen: Duration) = (
            // Where macOS still asks, its question can take a while to come.
            addsApps ? .seconds(1) : .seconds(3), .milliseconds(250), .milliseconds(600)
        )
    }

    nonisolated private static let settingsApp = "com.apple.systempreferences"
    /// As macOS's own question opens it (27.4).
    nonisolated static let place = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!
    /// Given up on by then: nothing quits System Settings long after.
    private static let patience: Duration = .seconds(600)

    /// From macOS 27.4 the list, called System & App Protection Override, has only the apps added to it.
    nonisolated static var addsApps: Bool { if #available(macOS 27.4, *) { true } else { false } }

    private let system: System
    private(set) var following: Task<Void, Never>?
    /// Those opened for this, the last time it was asked for too.
    private var opened: Set<pid_t> = []

    init(system: System = System()) { self.system = system }

    func ask() {
        following?.cancel()
        // One the user had open stays.
        let before = system.open().subtracting(opened)
        system.ask()
        following = Task {
            let clock = ContinuousClock(), start = clock.now
            while !system.isAsking() {
                guard clock.now - start < system.pauses.question else {
                    if !system.isAllowed() { system.show() }
                    break
                }
                try? await Task.sleep(for: system.pauses.look)
                guard !Task.isCancelled else { return }
            }
            while !system.isAllowed() {
                // Only those from before it's allowed: Glance opens one of its own after, out of sight.
                opened = system.open().subtracting(before)
                try? await Task.sleep(for: system.pauses.look)
                guard !Task.isCancelled, clock.now - start < Self.patience else { return }
            }
            guard !opened.isEmpty else { return }
            try? await Task.sleep(for: system.pauses.seen)
            guard !Task.isCancelled else { return }
            opened.forEach(system.quit)
            opened = []
        }
    }
}
