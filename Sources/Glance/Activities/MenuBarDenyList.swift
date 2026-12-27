//
//  MenuBarDenyList.swift
//  Glance
//
//  Created by Gaty on 25/11/2026.
//

import Foundation

/// Keeps macOS's own Live Activities out of the menu bar. MenuBarAgent leaves out the Live
/// Activities of every app on a list it reads, `MenuBarDeniedLiveActivityBundleIDs`, from its own
/// preferences, which fall back on the global domain, the one place another app can write it, and
/// it follows the list at once, both ways: a pill goes the moment its app goes on, and one under way
/// comes back the moment it comes off. Glance adds apps to the list there while they should be
/// hidden, and later takes out only the ones it added, so a list the user keeps stays as it was.
/// What it added is remembered, so a Glance that didn't quit cleanly takes them out at its next
/// launch. No Accessibility is needed, and no System Settings opens.
///
/// Hidden this way, an app's Live Activity is gone from the menu bar altogether: AirDrop's, the
/// request someone nearby sends included, so a request brings it back until it's answered (see
/// `AirDropRequests`), and a call's, so it's hidden only while the notch shows the call itself.
@MainActor
struct MenuBarDenyList {
    /// MenuBarAgent's key, as its tuning keys are named: the group, then the setting.
    nonisolated static let key = "MenuBarDeniedLiveActivityBundleIDs"
    /// The apps Glance added to the list, in Glance's own preferences.
    nonisolated static let addedKey = "menuBarDeniedLiveActivities"

    /// The apps this one puts on the list and takes off it, apart from the others'.
    let apps: Set<String>
    let store: Store

    init(apps: Set<String>, store: Store = .system) {
        self.apps = apps
        self.store = store
    }

    struct Store {
        /// MenuBarAgent's list, nil when there's none.
        var list: () -> [String]?
        var setList: ([String]?) -> Void
        var added: () -> [String]
        var setAdded: ([String]) -> Void

        static var system: Self {
            let key = MenuBarDenyList.key as CFString
            return Self(
                list: {
                    CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
                },
                setList: { list in
                    CFPreferencesSetValue(key, list as CFArray?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                    CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                },
                added: { UserDefaults.standard.stringArray(forKey: MenuBarDenyList.addedKey) ?? [] },
                setAdded: { added in
                    if added.isEmpty {
                        UserDefaults.standard.removeObject(forKey: MenuBarDenyList.addedKey)
                    } else {
                        UserDefaults.standard.set(added, forKey: MenuBarDenyList.addedKey)
                    }
                })
        }
    }

    /// Whether AirDrop's is wanted hidden: while the hider hides, and Glance's own `AirDrop` switch
    /// is on, so what comes in over AirDrop still shows somewhere, or AirDrop is to show nowhere.
    nonisolated static func hides(_ hiding: Bool, in defaults: UserDefaults = .standard) -> Bool {
        hiding && LiveActivityPlace.silences(Preferences.activityAirDrop, in: defaults)
    }

    /// Whether it's hidden now: as wanted, but only while a request would be seen (see
    /// `AirDropRequests`), and never while one waits for an answer, as macOS's Live Activity is
    /// the only place it shows.
    nonisolated static func hides(wanted: Bool, requestsSeen: Bool, asking: Bool) -> Bool {
        wanted && requestsSeen && !asking
    }

    /// Puts the apps on the list, or takes off those Glance put there. Only writes when something
    /// changes, so it can run as often as the settings are looked at.
    func apply(hiding: Bool) { apply(hidden: hiding ? apps : []) }

    /// Puts on the list those of its apps that should be hidden, and takes off those Glance put
    /// there that no longer should be. Other apps Glance put there, AirDrop's and a call's, come and
    /// go apart, and stay as they are.
    func apply(hidden: Set<String>) {
        let wanted = hidden.intersection(apps)
        let list = store.list() ?? []
        var added = store.added()
        let missing = wanted.subtracting(list).sorted()
        let stale = added.filter { apps.contains($0) && !wanted.contains($0) }
        guard !missing.isEmpty || !stale.isEmpty else { return }
        // Remembered first: should Glance stop between the two, it still takes them out later.
        if missing.contains(where: { !added.contains($0) }) {
            added += missing.filter { !added.contains($0) }
            store.setAdded(added)
        }
        let kept = list.filter { !stale.contains($0) } + missing
        if kept != list { store.setList(kept.isEmpty ? nil : kept) }
        if !stale.isEmpty { store.setAdded(added.filter { !stale.contains($0) }) }
    }
}
