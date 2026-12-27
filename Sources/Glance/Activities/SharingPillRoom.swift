//
//  SharingPillRoom.swift
//  Glance
//
//  Created by Gaty on 27/12/2026.
//

import Foundation

/// Keeps macOS's pill for the microphone and a shared screen out of the menu bar altogether, by taking
/// away its room there. MenuBarAgent measures that pill as a Live Activity's smallest form, no wider
/// than a setting of its own says, `HostedSceneMetricsMinimalMaximumContentWidth`, 45 points as it
/// comes; one with no width is never given a place, so there's nothing to see, to cover or to click.
/// Read from MenuBarAgent's code on macOS 27.4 (2026-12-27), its own reading of the setting run with a
/// 0 in it. As with its list of apps (see `MenuBarDenyList`), the setting falls back on the global
/// domain, the one place another app can write it, and is followed at once, both ways.
///
/// The other Live Activities take that form too, but only with several in the menu bar at once, and
/// then the notch has them; alone, a pill is measured by its two ends, which this leaves be, so Clock's
/// stays for a ringing alarm. macOS's orange or purple dot isn't part of the pill, and stays.
@MainActor
struct SharingPillRoom {
    /// MenuBarAgent's key, as its tuning keys are named: the group, the form, then the setting.
    nonisolated static let key = "HostedSceneMetricsMinimalMaximumContentWidth"
    /// Set in Glance's own preferences while Glance has the room taken away, so one that didn't quit
    /// cleanly gives it back at its next launch.
    nonisolated static let takenKey = "menuBarSharingPillRoomTaken"

    let store: Store

    init(store: Store = .system) { self.store = store }

    struct Store {
        /// MenuBarAgent's setting, nil when there's none.
        var width: () -> Double?
        var setWidth: (Double?) -> Void
        var taken: () -> Bool
        var setTaken: (Bool) -> Void

        static var system: Self {
            let key = SharingPillRoom.key as CFString
            return Self(
                width: {
                    let value = CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                    return (value as? NSNumber)?.doubleValue ?? (value as? NSString)?.doubleValue
                },
                setWidth: { width in
                    CFPreferencesSetValue(key, width as CFNumber?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                    CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                },
                taken: { UserDefaults.standard.bool(forKey: SharingPillRoom.takenKey) },
                setTaken: { taken in
                    if taken {
                        UserDefaults.standard.set(true, forKey: SharingPillRoom.takenKey)
                    } else {
                        UserDefaults.standard.removeObject(forKey: SharingPillRoom.takenKey)
                    }
                })
        }
    }

    /// Takes the pill's room away, or gives back what Glance took: a width someone set themselves is
    /// left as it is. Only writes when something changes. Whether the pill has no room now.
    @discardableResult
    func apply(hiding: Bool) -> Bool {
        let width = store.width()
        if hiding {
            guard width == nil else { return width == 0 }
            // Remembered first: should Glance stop between the two, it still gives it back later.
            if !store.taken() { store.setTaken(true) }
            store.setWidth(0)
            return true
        }
        guard store.taken() else { return width == 0 }
        if width == 0 { store.setWidth(nil) }
        store.setTaken(false)
        return false
    }
}
