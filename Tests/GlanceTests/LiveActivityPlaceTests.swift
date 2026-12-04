import Foundation
import SwiftUI
import Testing

@testable import Glance

/// Settings > Live Activities' choice of where all show: the notch, the menu bar, or each where picked.
@Suite("Live Activities in the notch, the menu bar, or each where picked", .serialized)
struct LiveActivityPlaceTests {
    private static let suite = "dev.vibe.Glance.tests.live-activity-place"

    private func defaults(_ place: LiveActivityPlace?) -> UserDefaults {
        let defaults = UserDefaults(suiteName: Self.suite)!
        defaults.removePersistentDomain(forName: Self.suite)
        if let place { LiveActivityPlace.choose(place, in: defaults) }
        return defaults
    }

    @Test("Unchosen, it's the notch, as before there was a choice")
    func allFirst() {
        #expect(LiveActivityPlace.current(in: defaults(nil)) == .notch)
        let stray = defaults(nil)
        stray.set("somewhere", forKey: Preferences.liveActivityPlace)
        #expect(LiveActivityPlace.current(in: stray) == .notch)
        #expect(LiveActivityPlace.allCases.map(\.title) == [String(localized: "Notch"), String(localized: "Menu Bar"), String(localized: "Custom")])
    }

    @Test("Notch turns every kind's switch on, and Menu Bar every one off, the song's included")
    func allOrNone() {
        let all = defaults(.notch)
        for key in LiveActivityPlace.switches { #expect(all.bool(forKey: key), "\(key)") }
        #expect(LiveActivityPlace.allowsShortcutsElsewhere(in: all))
        let none = defaults(.menuBar)
        for key in LiveActivityPlace.switches { #expect(!none.bool(forKey: key), "\(key)") }
        #expect(LiveActivityPlace.switches.contains(Preferences.liveActivity))
        #expect(!LiveActivityPlace.allows(Preferences.activityCalls, in: none))
        #expect(!LiveActivityPlace.allowsShortcutsElsewhere(in: none))
        #expect(!LiveActivityPlace.allowsRecognitionsElsewhere(in: none))
    }

    @Test("Custom starts with every kind on, keeps the user's own, and puts them back after Notch or Menu Bar")
    func custom() {
        let defaults = defaults(.custom)
        for key in LiveActivityPlace.switches { #expect(defaults.bool(forKey: key), "\(key)") }
        LiveActivityPlace.setCustom(false, for: [Preferences.activityCalls, Preferences.activityFocus], in: defaults)
        #expect(!defaults.bool(forKey: Preferences.activityCalls))
        LiveActivityPlace.choose(.menuBar, in: defaults)
        LiveActivityPlace.choose(.notch, in: defaults)
        #expect(defaults.bool(forKey: Preferences.activityCalls))
        LiveActivityPlace.choose(.custom, in: defaults)
        #expect(!defaults.bool(forKey: Preferences.activityCalls))
        #expect(!defaults.bool(forKey: Preferences.activityFocus))
        #expect(defaults.bool(forKey: Preferences.liveActivity))
        #expect(LiveActivityPlace.allows(Preferences.activityCalls, in: defaults))
    }

    @Test("The page's picture shows only what shows in the notch")
    func previewFollows() {
        #expect(PreviewActivity.turnedOn(in: defaults(.menuBar), hasBattery: true).isEmpty)
        #expect(PreviewActivity.turnedOn(in: defaults(.notch), hasBattery: true) == PreviewActivity.allCases)
        let custom = defaults(.custom)
        LiveActivityPlace.setCustom(false, for: [Preferences.activityCalls], in: custom)
        #expect(PreviewActivity.turnedOn(in: custom, hasBattery: true) == PreviewActivity.allCases.filter { $0 != .call })
    }

    @Test("macOS's own pills come back for what the notch doesn't show")
    func keptFollowsSwitches() {
        let none = defaults(.menuBar)
        let pills: Set<String> = [
            MenuBarLiveActivities.nowPlayingPill, MenuBarLiveActivities.capture, MenuBarLiveActivities.voiceMemos,
            MenuBarLiveActivities.musicRecognition, MenuBarLiveActivities.shortcutsPill,
        ]
        #expect(MenuBarLiveActivities.hidden(seen: ["com.example.timer"], in: none).isEmpty)
        #expect(MenuBarLiveActivities.hidden(seen: ["com.example.timer"], in: defaults(.notch)) == pills.union(["com.example.timer", MenuBarLiveActivities.airDrop]))
        let custom = defaults(.custom)
        LiveActivityPlace.setCustom(false, for: [Preferences.liveActivity, Preferences.musicTrackPop], in: custom)
        let hidden = MenuBarLiveActivities.hidden(seen: ["com.example.timer"], in: custom)
        #expect(!hidden.contains(MenuBarLiveActivities.nowPlayingPill))
        #expect(!hidden.contains("com.example.timer"))
        #expect(hidden.contains(MenuBarLiveActivities.capture))
    }
}
