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
/// comes. With no width, Control Center, which draws the pill, asks for no width either, and
/// MenuBarAgent takes no notice of that, so a new pill never has a size and is given no place: there's
/// nothing to see, to cover or to click. Read in both programs' code on macOS 27.4 and seen in the menu
/// bar, the screen captured with the setting at 0 (2026-12-27).
///
/// For the same reason a pill that's up already keeps the size it had, its symbol cut in half by the
/// room it no longer has, until what it shows ends. So it's to have gone first (see
/// `SharingPillCover.room`).
///
/// As with its list of apps (see `MenuBarDenyList`), the setting falls back on the global domain, the
/// one place another app can write it, and is followed at once, both ways. The other Live Activities
/// take that form too, but only with several in the menu bar at once, and then the notch has them;
/// alone, a pill is measured by its two ends, which this leaves be, so Clock's stays for a ringing
/// alarm. macOS's orange or purple dot isn't part of the pill, and stays.
@MainActor
struct SharingPillRoom {
    /// MenuBarAgent's key, as its tuning keys are named: the group, the form, then the setting.
    nonisolated static let key = "HostedSceneMetricsMinimalMaximumContentWidth"

    let store: Store

    init(store: Store = .system) { self.store = store }

    struct Store {
        /// MenuBarAgent's setting, nil when there's none.
        var width: () -> Double?
        var setWidth: (Double?) -> Void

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
                })
        }
    }

    /// Whether the pill has no room.
    var isGone: Bool { store.width() == 0 }

    /// Takes the pill's room away, or gives it back. A width of 0 is always Glance's: macOS has none of
    /// its own, and one left by a copy that didn't quit cleanly, or that had all it kept erased as it
    /// was opened again, is given back like any other. Any other width is someone's own, and left as it
    /// is. Only writes when something changes. Whether the pill has no room now.
    @discardableResult
    func apply(hiding: Bool) -> Bool {
        let width = store.width()
        if hiding {
            if width == nil { store.setWidth(0) }
            return width == nil || width == 0
        }
        if width == 0 { store.setWidth(nil) }
        return false
    }
}
