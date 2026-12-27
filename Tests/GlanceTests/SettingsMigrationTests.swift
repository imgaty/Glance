//
//  SettingsMigrationTests.swift
//  GlanceTests
//
//  Created by Gaty on 04/12/2026.
//

import Foundation
import Testing

@testable import Glance

/// Settings from an earlier version brought onto this one's: what's gone deleted, what moved moved,
/// what this version can't read deleted, once for each change, and never a choice it reads.
@Suite("Settings from an earlier version", .serialized)
@MainActor
struct SettingsMigrationTests {
    static let display = "37D8832A-2D66-02CA-B9F7-8F30A301B230"
    static let otherDisplay = "E3291AA3-785E-40D6-AEC1-2DF3A5E75F10"

    /// A defaults domain of its own for `body`, deleted afterwards.
    private func withDomain(_ test: String, _ body: (UserDefaults, String) throws -> Void) throws {
        let name = "dev.vibe.Glance.tests.settings-migration-" + test
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults, name)
    }

    private nonisolated static func shortcut(_ key: String = "3") throws -> Data {
        try JSONEncoder().encode(KeyCombo(keyCode: 20, modifiers: 768, key: key))
    }

    @Test("An earlier version's settings come out with this version's keys and values")
    func earlierVersion() throws {
        try withDomain("earlier") { defaults, name in
            func stored(_ key: String) -> Any? { defaults.persistentDomain(forName: name)?[key] }
            let display = { Preferences.key($0, for: Self.display) }
            let otherDisplay = { Preferences.key($0, for: Self.otherDisplay) }
            let style = "notchStyle:" + Self.display
            let earlier: [String: Any] = [
                Preferences.onboardingDone: true,
                // Gone.
                "notchPage": "tray", "notchStyle": "notch", style: "island", "activityConnectivity": false,
                "swipeToSwitchReversed": true, "activityPrint": false, "musicWaveformLyrics": true, "carriedOverFromNotch": true,
                // Moved.
                Preferences.musicBackground: "spotlight", display(Preferences.musicBackground): "spotlight", Preferences.settingsPane: "music",
                NotchModel.orderKey: ["printing", "music", "airplay", "call"],
                LiveActivityPlace.customKey: ["activityPrint": false, Preferences.activityCalls: false],
                // Not readable.
                Preferences.openTrigger: "press", Preferences.musicLayout: 3, Preferences.glassDarkness: 4.0, display(Preferences.glassBlur): "blurry",
                Preferences.hoverDelay: -1.0, Preferences.trayClipboardKeep: "forever", Preferences.lyrics: "yes", Preferences.shortcutTray: Data("nope".utf8),
                Preferences.musicHiddenApps: 42, display(Preferences.hideInFullScreen): 0.5, Preferences.liveActivityPlace: "island",
                // Chosen, and readable.
                Preferences.musicRightButton: PlayerSlot.lyrics.rawValue, Preferences.trayDragOut: TrayDragOut.remove.rawValue,
                display(Preferences.glassDarkness): 0.3, otherDisplay(Preferences.musicBackground): MusicBackground.spotlight.rawValue,
                otherDisplay(Preferences.hideInFullScreen): false, Preferences.haptics: true, Preferences.shortcutMusic: try Self.shortcut(),
                Preferences.musicSeenApps: "com.apple.Music,com.spotify.client", Preferences.clickDelay: 0.3,
                LiveActivityPlace.hiddenKey: Preferences.activityControl,
                // Not Glance's settings, or read elsewhere.
                "NSWindow Frame Settings": "100 100 600 400 0 0 1512 949 ", "SUHasLaunchedBefore": true,
                "automationPermission.com.apple.Music": true, Preferences.showOnExternalDisplays: false,
                Preferences.defaultsVersion: 3, Preferences.everyLiveActivityShown: true,
            ]
            for (key, value) in earlier { defaults.set(value, forKey: key) }

            Preferences.migrateSettings(defaults, domain: name)

            for key in ["notchPage", "notchStyle", style, "activityConnectivity", "swipeToSwitchReversed", "activityPrint", "musicWaveformLyrics", "carriedOverFromNotch"] {
                #expect(stored(key) == nil, "\(key)")
            }
            #expect(stored(Preferences.musicBackground) as? String == MusicBackground.tint.rawValue)
            #expect(stored(display(Preferences.musicBackground)) as? String == MusicBackground.tint.rawValue)
            #expect(stored(Preferences.settingsPane) as? String == SettingsPane.player.rawValue)
            #expect(stored(NotchModel.orderKey) as? [String] == ["music", "call"])
            #expect(stored(LiveActivityPlace.customKey) as? [String: Bool] == [Preferences.activityCalls: false])
            for key in [
                Preferences.openTrigger, Preferences.musicLayout, Preferences.glassDarkness, display(Preferences.glassBlur), Preferences.hoverDelay,
                Preferences.trayClipboardKeep, Preferences.lyrics, Preferences.shortcutTray, Preferences.musicHiddenApps, display(Preferences.hideInFullScreen),
                Preferences.liveActivityPlace,
            ] {
                #expect(stored(key) == nil, "\(key)")
            }
            for key in [
                Preferences.onboardingDone, Preferences.musicRightButton, Preferences.trayDragOut, display(Preferences.glassDarkness),
                otherDisplay(Preferences.musicBackground), otherDisplay(Preferences.hideInFullScreen), Preferences.haptics, Preferences.shortcutMusic,
                Preferences.musicSeenApps, Preferences.clickDelay, LiveActivityPlace.hiddenKey, "NSWindow Frame Settings", "SUHasLaunchedBefore", "automationPermission.com.apple.Music",
                Preferences.showOnExternalDisplays, Preferences.defaultsVersion, Preferences.everyLiveActivityShown,
            ] {
                #expect((stored(key) as? NSObject) == (earlier[key] as? NSObject), "\(key)")
            }
            #expect(stored(Preferences.settingsVersion) as? Int == Preferences.settingsChanges.keys.max())

            // Whatever's left of Glance's settings, this version reads.
            let kinds = Preferences.settingKinds
            for (key, value) in defaults.persistentDomain(forName: name) ?? [:] {
                let setting = String(key.prefix { $0 != ":" })
                guard let kind = kinds[setting] else { continue }
                #expect(Preferences.readable(value, as: kind) != nil, "\(key)")
            }
        }
    }

    @Test("Each change is gone through once: a second launch changes nothing, and one run again changes nothing more")
    func once() throws {
        try withDomain("once") { defaults, name in
            defaults.set(true, forKey: Preferences.onboardingDone)
            defaults.set("tray", forKey: "notchPage")
            defaults.set("spotlight", forKey: Preferences.musicBackground)
            defaults.set(["airplay", "timer"], forKey: NotchModel.orderKey)
            defaults.set("press", forKey: Preferences.openTrigger)
            Preferences.migrateSettings(defaults, domain: name)
            let first = NSDictionary(dictionary: defaults.persistentDomain(forName: name) ?? [:])

            Preferences.migrateSettings(defaults, domain: name)
            #expect(NSDictionary(dictionary: defaults.persistentDomain(forName: name) ?? [:]) == first)

            // Even made to go through every change again, there's nothing left to change.
            defaults.set(0, forKey: Preferences.settingsVersion)
            Preferences.migrateSettings(defaults, domain: name)
            #expect(NSDictionary(dictionary: defaults.persistentDomain(forName: name) ?? [:]) == first)

            // Once through, a launch leaves even what an earlier version would have had changed.
            defaults.set("tray", forKey: "notchPage")
            Preferences.migrateSettings(defaults, domain: name)
            #expect(defaults.persistentDomain(forName: name)?["notchPage"] as? String == "tray")
        }
    }

    @Test("A choice this version reads is never changed, in any setting or any display's own")
    func choicesStay() throws {
        try withDomain("choices") { defaults, name in
            func chosen(_ kind: Preferences.SettingKind) throws -> Any {
                switch kind {
                case .bool: return false
                case .fraction: return 0.7
                case .text: return "com.apple.Music,com.spotify.client"
                case .choice(let choices): return try #require(choices.last)
                case .list(let items): return Array(items.reversed())
                case .switches(let keys): return Dictionary(uniqueKeysWithValues: keys.map { ($0, false) })
                case .shortcut: return try Self.shortcut()
                }
            }
            let kinds = Preferences.settingKinds
            for (key, kind) in kinds {
                defaults.set(try chosen(kind), forKey: key)
                if Preferences.ownPerDisplay.contains(key) { defaults.set(try chosen(kind), forKey: Preferences.key(key, for: Self.display)) }
            }
            // Every first choice, too.
            for (key, kind) in kinds {
                guard case .choice(let choices) = kind, let first = choices.first else { continue }
                defaults.set(first, forKey: Preferences.key(key, for: Self.otherDisplay))
            }
            defaults.set(true, forKey: Preferences.onboardingDone)
            let before = defaults.persistentDomain(forName: name) ?? [:]

            Preferences.migrateSettings(defaults, domain: name)

            var after = defaults.persistentDomain(forName: name) ?? [:]
            #expect(after.removeValue(forKey: Preferences.settingsVersion) as? Int == Preferences.settingsChanges.keys.max())
            #expect(NSDictionary(dictionary: after) == NSDictionary(dictionary: before))
        }
    }

    @Test("A new install is only marked as through every change, and still starts as a new install")
    func newInstall() throws {
        try withDomain("new") { defaults, name in
            Preferences.migrateSettings(defaults, domain: name)
            #expect(defaults.persistentDomain(forName: name) as NSDictionary? == [Preferences.settingsVersion: Preferences.settingsChanges.keys.max()!])

            Preferences.keepEarlierDefaults(defaults, domain: name, mac: MacSettings(reducesMotion: true, hapticFeedback: true))
            #expect(defaults.persistentDomain(forName: name)?[Preferences.haptics] as? Bool == true)
            #expect(defaults.persistentDomain(forName: name)?[Preferences.musicBackground] == nil)
        }
    }

    @Test("Someone who had Glance before still keeps their earlier first values, and a moved choice isn't written over")
    func earlierDefaultsStillKept() throws {
        try withDomain("earlier-defaults") { defaults, name in
            func stored(_ key: String) -> Any? { defaults.persistentDomain(forName: name)?[key] }
            defaults.set(true, forKey: Preferences.onboardingDone)
            defaults.set("spotlight", forKey: Preferences.musicBackground)
            defaults.set("press", forKey: Preferences.openTrigger)

            Preferences.migrateSettings(defaults, domain: name)
            Preferences.keepEarlierDefaults(defaults, domain: name)

            #expect(stored(Preferences.musicBackground) as? String == MusicBackground.tint.rawValue)
            #expect(stored(Preferences.openTrigger) as? String == OpenTrigger.both.rawValue)
            #expect(stored(Preferences.musicAccentTimeline) as? Bool == true)
            #expect(stored(Preferences.musicAppBadge) as? Bool == false)
        }
    }

    @Test("A change only moves choices this version doesn't have to ones it does, and only removes settings it doesn't read")
    func changesAreSafe() {
        let kinds = Preferences.settingKinds
        for (version, change) in Preferences.settingsChanges {
            for setting in change.removed {
                #expect(kinds[setting] == nil, "\(version): \(setting)")
            }
            for (setting, moves) in change.moved {
                guard case .choice(let choices) = kinds[setting] else {
                    Issue.record("\(version): \(setting) isn't a choice")
                    continue
                }
                for (old, new) in moves {
                    #expect(!choices.contains(old), "\(version): \(setting) \(old)")
                    #expect(choices.contains(new), "\(version): \(setting) \(new)")
                }
            }
        }
        #expect(Set(Preferences.settingsChanges.keys) == Set(1...(Preferences.settingsChanges.keys.max() ?? 0)))
    }

    @Test("Every setting with a first value says what it holds, so a value it can't hold is found")
    func everySettingHasAKind() {
        Preferences.registerDefaults()
        let registered = UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)
        let kinds = Preferences.settingKinds
        #expect(registered[Preferences.liveActivity] != nil)
        for (key, value) in registered where key.first?.isLowercase == true && !key.contains(".") {
            guard let kind = kinds[key] else {
                Issue.record("\(key) has no kind")
                continue
            }
            #expect(Preferences.readable(value, as: kind) != nil, "\(key)")
        }
    }
}
