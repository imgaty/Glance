//
//  PermissionList.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import ServiceManagement

/// Asks for a permission the way this Mac does, whichever macOS it has: with macOS's own question, or, where
/// none comes, with the permission's list open in System Settings, put away once Glance is allowed in it.
/// macOS 27.4 stopped asking for Accessibility, so what needed it did nothing, with nothing on screen (the
/// user, 2026-12-24); this waits to see whether macOS asks rather than knowing which version does. Only for
/// what someone pressed: nothing opens System Settings by itself.
@MainActor
final class PermissionList {
    static let shared = PermissionList()

    /// Each list, by its name in a link to System Settings.
    enum Kind: String, CaseIterable {
        case accessibility = "Privacy_Accessibility"
        case screen = "Privacy_ScreenCapture"
        case audio = "Privacy_AudioCapture"
        case automation = "Privacy_Automation"
        case files = "Privacy_FilesAndFolders"
        case media = "Privacy_Media"
        case microphone = "Privacy_Microphone"
        case pasteboard = "Privacy_Pasteboard"
        /// What runs in the background, Glance's helper among it: a page of its own, which macOS opens itself.
        case loginItems

        @discardableResult func open() -> Bool {
            if self == .loginItems {
                SMAppService.openSystemSettingsLoginItems()
                return true
            }
            return NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?" + rawValue)!)
        }

        /// macOS tells at once whether Glance is allowed; the others take a fresh copy of Glance to tell (see
        /// `Permissions.recheck`).
        fileprivate var isTold: Bool { [.accessibility, .loginItems].contains(self) }
    }

    /// Tests have their own, so that nothing is asked of this Mac.
    struct System {
        /// Glance itself, and not the tests, run by another app.
        var isGlance: () -> Bool = { Bundle.main.bundleIdentifier == "dev.vibe.Glance" }
        /// macOS's question is up, Accessibility's or another's.
        var isAsking: (Kind) -> Bool = { kind in
            PermissionDialog.shown().contains { $0.accessibility ? [.accessibility, .screen].contains(kind) : ![.accessibility, .loginItems].contains(kind) }
        }
        /// The System Settings that are open, by their process.
        var open: () -> Set<pid_t> = { Set(NSRunningApplication.runningApplications(withBundleIdentifier: settingsApp).map(\.processIdentifier)) }
        var show: (Kind) -> Void = { $0.open() }
        var quit: (pid_t) -> Void = { NSRunningApplication(processIdentifier: $0)?.terminate() }
        /// How long macOS's question is waited for, how often the answer is looked for, and how long the list
        /// stays in sight with Glance allowed.
        var pauses: (question: Duration, look: Duration, seen: Duration)?
    }

    nonisolated private static let settingsApp = "com.apple.systempreferences"
    /// Given up on by then: nothing quits System Settings long after.
    private static let patience: Duration = .seconds(600)

    /// From macOS 27.4 Accessibility's list, called System & App Protection Override, has only the apps added
    /// to it.
    nonisolated static var addsApps: Bool { if #available(macOS 27.4, *) { true } else { false } }

    private let system: System
    private(set) var following: Task<Void, Never>?
    /// Those opened for this, the last time something was asked for too.
    private var opened: Set<pid_t> = []

    init(system: System = System()) { self.system = system }

    /// Where macOS is known not to ask, its question isn't waited for as long, or at all.
    private func pauses(for kind: Kind) -> (question: Duration, look: Duration, seen: Duration) {
        let question: Duration =
            switch kind {
            case .loginItems: .zero
            case .accessibility where Self.addsApps: .seconds(1)
            default: .seconds(3)
            }
        return system.pauses ?? (question, .milliseconds(kind.isTold ? 250 : 1000), .milliseconds(600))
    }

    /// `request` has macOS ask. `isAllowed` is nil while there's no telling, as with Spotify still opening, and
    /// nothing opens until there is. `allowed` follows Glance being allowed in the list this opened.
    func ask(
        _ kind: Kind, isAllowed: @escaping () async -> Bool?, by request: () -> Void, allowed: @escaping () -> Void = {}
    ) {
        guard system.isGlance() else { return }
        following?.cancel()
        // One the user had open stays.
        let before = system.open().subtracting(opened)
        let pauses = pauses(for: kind)
        request()
        following = Task {
            let clock = ContinuousClock(), start = clock.now
            var showed = false
            while !system.isAsking(kind) {
                if clock.now - start >= pauses.question, let answer = await isAllowed() {
                    guard !Task.isCancelled else { return }
                    // Late, on a busy Mac, the question may have come while that was read.
                    showed = !answer && !system.isAsking(kind)
                    if showed { system.show(kind) }
                    break
                }
                guard !Task.isCancelled, clock.now - start < Self.patience else { return }
                // A question can be answered between two looks, so these are always close.
                try? await Task.sleep(for: min(pauses.look, .milliseconds(250)))
                guard !Task.isCancelled else { return }
            }
            while true {
                // With System Settings closed there's nothing to put away, so only what's told at once is read.
                if kind.isTold || !opened.isEmpty, await isAllowed() == true { break }
                guard !Task.isCancelled else { return }
                // Only those from before it's allowed: Glance opens one of its own after, out of sight.
                opened = system.open().subtracting(before)
                try? await Task.sleep(for: pauses.look)
                guard !Task.isCancelled, clock.now - start < Self.patience else { return }
            }
            guard !Task.isCancelled else { return }
            if !opened.isEmpty {
                try? await Task.sleep(for: pauses.seen)
                guard !Task.isCancelled else { return }
                opened.forEach(system.quit)
                opened = []
            }
            if showed { allowed() }
        }
    }

    /// Accessibility, which what needs it reads as it goes.
    func askForAccessibility() {
        ask(.accessibility, isAllowed: { AXIsProcessTrusted() }, by: SpotifyMenu.askForPermission)
    }
}
