//
//  SettingsMigration.swift
//  Glance
//
//  Created by Gaty on 04/12/2026.
//

import Foundation

/// Settings an earlier version kept that this one keeps differently, or not at all, brought onto
/// what this version reads, once for each change (the user, 2026-12-04: "ANY SETTING THAT GOT
/// CHANGED OR MOVED OR ALTERED OR REMOVED"). A setting that's gone is deleted, and a choice that's
/// gone becomes the one that took its place. Then any value this version can't read, of the wrong
/// kind or no longer one of the choices, is deleted, so the setting is its first value again. A
/// value this version reads as it is never changes.
extension Preferences {
    /// What one change did to how settings are kept.
    struct SettingsChange {
        /// Settings that are gone, deleted with each display's own of them.
        var removed: [String] = []
        /// Choices that are gone or renamed, by setting: what each becomes, in each display's own of
        /// the setting too. None of them is a choice this version still has.
        var moved: [String: [String: String]] = [:]
    }

    /// Every change to how settings are kept, numbered in order; each install goes through each
    /// once. Renaming, removing or changing the values of a setting takes a change with the next
    /// number.
    static let settingsChanges: [Int: SettingsChange] = [
        // Everything up to 0.3.0 Live Activities.
        1: SettingsChange(
            removed: [
                // From the builds before 0.1.0: clicking the waveform for the lyrics, and the mark
                // that the settings of Glance's earlier name were brought over.
                "musicWaveformLyrics", "carriedOverFromNotch",
                // 0.2.0's buttons beside the camera, for the player or the tray: the notch opens on
                // the player.
                "notchPage",
                // The Dynamic Island style, for each display without a notch: every display shows
                // the notch.
                "notchStyle",
                // The internet lost and back, and a Personal Hotspot joined.
                "activityConnectivity",
                // Natural scrolling between the player and the tray: Shift and a scroll go the way
                // the Mac scrolls.
                "swipeToSwitchReversed",
                // Printing.
                "activityPrint",
            ],
            moved: [
                // Fullscreen, replaced with Tint, then called Replace glass.
                musicBackground: ["spotlight": MusicBackground.tint.rawValue],
                // The Music page, renamed Player.
                settingsPane: ["music": SettingsPane.player.rawValue],
            ]),
        // Matching the glass of macOS's own Appearance settings: the notch keeps its own glass,
        // darkness and blur.
        2: SettingsChange(removed: ["glassFollowsSystem"]),
        // The player always takes the cover's colors: the choice of the Mac's accent color or one
        // of its colors left Settings.
        3: SettingsChange(removed: ["musicAccentSource"]),
    ]
    /// The last change to how settings are kept that this install has been through.
    static let settingsVersion = "settingsVersion"

    /// What a setting holds.
    enum SettingKind {
        /// On or off.
        case bool
        /// From 0 to 1: a slider's place, or a delay in seconds.
        case fraction
        /// Words: apps, displays or kinds of Live Activity, comma separated.
        case text
        /// One of these, by raw value.
        case choice([String])
        /// Some of these, in order; any other is taken out.
        case list([String])
        /// On or off for each of these; any other is taken out.
        case switches([String])
        /// A keyboard shortcut, as JSON (a KeyCombo).
        case shortcut
    }

    /// Every setting, with what it holds; each display's own of a setting holds what the setting
    /// does. A key that isn't here, such as what macOS and the updater keep, is left as it is.
    @MainActor
    static var settingKinds: [String: SettingKind] {
        func choice<Choice: CaseIterable & RawRepresentable>(_: Choice.Type) -> SettingKind where Choice.RawValue == String {
            .choice(Choice.allCases.map(\.rawValue))
        }
        var kinds: [String: SettingKind] = [
            musicBackground: choice(MusicBackground.self), musicLayout: choice(PlayerLayout.self),
            musicLeftButton: choice(PlayerSlot.self), musicRightButton: choice(PlayerSlot.self), openTrigger: choice(OpenTrigger.self),
            trayClipboardKeep: choice(ClipboardKeep.self), trayDragOut: choice(TrayDragOut.self), liveActivityPlace: choice(LiveActivityPlace.self),
            settingsPane: choice(SettingsPane.self),
            glassDarkness: .fraction, glassBlur: .fraction, hoverDelay: .fraction, clickDelay: .fraction,
            notchHiddenDisplays: .text, musicHiddenApps: .text, musicSeenApps: .text, trayIgnoredApps: .text,
            shortcutMusic: .shortcut, shortcutTray: .shortcut,
            NotchModel.orderKey: .list(NotchModel.Activity.allCases.map(\.rawValue)),
            LiveActivityPlace.customKey: .switches(LiveActivityPlace.switches), LiveActivityPlace.hiddenKey: .text,
        ]
        let bools =
            [
                showOnExternalDisplays, sameLook, notchEnabled, hideInFullScreen, haptics, swipeToOpen, swipeToSkip, swipeToSwitch,
                liveActivity, lyrics, musicAnimatedArtwork, musicShowsNewApps, musicAppBadge, musicAccentTimeline, musicDJButton, tray, trayClipboard,
                trayScreenshots, clockTimerHidesMenuBar, hideMenuBarLiveActivities,
            ] + ActivitiesPage.previews.map(\.key)
        for key in bools { kinds[key] = .bool }
        return kinds
    }

    /// The settings a display keeps its own of, under `key(_:for:)`.
    static var ownPerDisplay: [String] { perDisplay + [hideInFullScreen] }

    /// Goes through each change to how settings are kept that this install hasn't been through,
    /// then deletes every value this version can't read. It goes by what's stored in `domain`
    /// alone, as the values registered at launch would hide what was never set. A new install has
    /// nothing to change and is marked as through every change. Runs at launch before anything
    /// reads a setting, and before `keepEarlierDefaults`, which it leaves the welcome tour's mark
    /// and every valid look to tell an earlier install by.
    @MainActor
    static func migrateSettings(_ defaults: UserDefaults = .standard, domain: String? = Bundle.main.bundleIdentifier) {
        guard let domain else { return }
        let done = defaults.persistentDomain(forName: domain)?[settingsVersion] as? Int ?? 0
        let latest = settingsChanges.keys.max() ?? 0
        guard done < latest else { return }
        /// The setting a key is of: itself, or the one a display keeps its own of.
        func setting(_ key: String) -> String { String(key.prefix { $0 != ":" }) }

        for version in settingsChanges.keys.sorted() where version > done {
            guard let change = settingsChanges[version] else { continue }
            for (key, value) in defaults.persistentDomain(forName: domain) ?? [:] {
                let setting = setting(key)
                if change.removed.contains(setting) {
                    defaults.removeObject(forKey: key)
                } else if let old = value as? String, let new = change.moved[setting]?[old] {
                    defaults.set(new, forKey: key)
                }
            }
        }

        let kinds = settingKinds
        for (key, value) in defaults.persistentDomain(forName: domain) ?? [:] {
            let setting = setting(key)
            guard key == setting || ownPerDisplay.contains(setting), let kind = kinds[setting] else { continue }
            switch readable(value, as: kind) {
            case nil: defaults.removeObject(forKey: key)
            case let list as [String] where list != value as? [String]: defaults.set(list, forKey: key)
            case let switches as [String: Bool] where switches != value as? [String: Bool]: defaults.set(switches, forKey: key)
            default: break
            }
        }
        defaults.set(latest, forKey: settingsVersion)
    }

    /// What of a stored value this version reads as `kind`: all of it, some of a list, or nil.
    static func readable(_ value: Any, as kind: SettingKind) -> Any? {
        switch kind {
        case .bool: return value as? Bool
        case .fraction: return (value as? Double).flatMap { (0...1).contains($0) ? $0 : nil }
        case .text: return value as? String
        case .choice(let choices): return (value as? String).flatMap { choices.contains($0) ? $0 : nil }
        case .list(let items): return (value as? [String])?.filter(items.contains)
        case .switches(let keys): return (value as? [String: Bool])?.filter { keys.contains($0.key) }
        case .shortcut: return (value as? Data).flatMap { try? JSONDecoder().decode(KeyCombo.self, from: $0) }.map { _ in value }
        }
    }
}
