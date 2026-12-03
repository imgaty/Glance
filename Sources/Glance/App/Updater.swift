//
//  Updater.swift
//  Glance
//
//  Created by Gaty on 11/10/2026.
//

import AppKit
import Sparkle

/// Check for Updates…, through Sparkle: it reads the appcast (`updater/appcast.xml`) uploaded with
/// Glance's latest GitHub release, and downloads a newer release's disk image, installing it once its
/// signature matches the key in Info.plist. By default it looks once a day, downloads on its own,
/// and installs when Glance quits. release.sh makes the releases.
@MainActor
final class Updater: NSObject, ObservableObject {
    static let shared = Updater()

    /// False in builds without an update key, which can't check.
    @Published private(set) var isAvailable = false
    /// False while a check is underway, and when the updater isn't available.
    @Published private(set) var canCheck = false
    /// The version of a newer release Sparkle found that isn't installed yet: the menu bar icon has a
    /// dot, and Check for Updates… reads Update…, until it's installed, skipped or no longer offered.
    /// Kept between launches, so the dot doesn't wait for the next day's check.
    @Published private(set) var foundVersion: String?

    /// Looking every day, downloading and installing, all without asking.
    var updatesAutomatically: Bool {
        get { controller?.updater.automaticallyDownloadsUpdates ?? false }
        set {
            objectWillChange.send()
            controller?.updater.automaticallyChecksForUpdates = newValue
            controller?.updater.automaticallyDownloadsUpdates = newValue
        }
    }

    private var controller: SPUStandardUpdaterController?
    private var canCheckWatch: NSKeyValueObservation?

    /// Builds made before the update key existed have none to check signatures against, and Sparkle
    /// would greet them with an error, so they leave it off.
    func start() {
        guard controller == nil, Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        isAvailable = true
        found(Self.waiting(UserDefaults.standard.string(forKey: Preferences.updateFound), installed: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String))
        canCheckWatch = controller.updater.observe(\.canCheckForUpdates, options: [.initial]) { [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheck = can }
        }
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// A release found earlier, if it's still newer than the version running, which it isn't once
    /// it's installed. Compared as Sparkle compares versions.
    nonisolated static func waiting(_ found: String?, installed: String?) -> String? {
        guard let found, let installed else { return nil }
        return SUStandardVersionComparator.default.compareVersion(installed, toVersion: found) == .orderedAscending ? found : nil
    }

    func found(_ version: String?) {
        foundVersion = version
        if let version {
            UserDefaults.standard.set(version, forKey: Preferences.updateFound)
        } else {
            UserDefaults.standard.removeObject(forKey: Preferences.updateFound)
        }
    }
}

/// What Sparkle found, for the dot and Update…. Nothing here changes how updates are looked for,
/// downloaded or installed, so releases and the appcast stay as every installed version reads them.
extension Updater: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.versionString
        Task { @MainActor in self.found(version) }
    }

    /// Up to date, or the newest release needs a newer macOS, or was skipped.
    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Task { @MainActor in self.found(nil) }
    }

    nonisolated func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem, state: SPUUserUpdateState) {
        guard choice == .skip else { return }
        Task { @MainActor in self.found(nil) }
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    /// Glance lives in the menu bar, so a found update waits quietly rather than taking the focus
    /// from whatever app is in front.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
