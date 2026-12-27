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
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.activityCalls, Preferences.activityFocus], in: defaults)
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

    /// The user, 2026-12-27: "add another that is just hide so it never shows nor alerts the user in anyway".
    @Test("Hidden, a kind is off and stays so for Custom, until it's put somewhere again or all go to the notch in the tour")
    func hides() {
        let defaults = defaults(.custom), control = [Preferences.activityControl]
        func at(_ keys: [String]) -> KindPlace { LiveActivityPlace.custom(keys, in: defaults) }
        #expect(at(control) == .notch && KindPlace.allCases.map(\.title) == [String(localized: "Notch"), String(localized: "Menu Bar"), String(localized: "Hide")])
        LiveActivityPlace.setCustom(.hide, for: control, in: defaults)
        LiveActivityPlace.setCustom(.hide, for: [Preferences.liveActivity, Preferences.musicTrackPop], in: defaults)
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.activityFocus], in: defaults)
        #expect(at(control) == .hide && at([Preferences.liveActivity, Preferences.musicTrackPop]) == .hide && at([Preferences.activityFocus]) == .menuBar)
        #expect(!defaults.bool(forKey: Preferences.activityControl) && LiveActivityPlace.silences(Preferences.activityControl, in: defaults))
        #expect(!LiveActivityPlace.silences(Preferences.activityFocus, in: defaults) && LiveActivityPlace.silences(Preferences.activityCalls, in: defaults))
        // Neither of the others hides anything, and Custom has it hidden again.
        for place in [LiveActivityPlace.menuBar, .notch] {
            LiveActivityPlace.choose(place, in: defaults)
            #expect(!LiveActivityPlace.hides(Preferences.activityControl, in: defaults))
            #expect(LiveActivityPlace.silences(Preferences.activityControl, in: defaults) == (place == .notch))
        }
        LiveActivityPlace.choose(.custom, in: defaults)
        #expect(at(control) == .hide && at([Preferences.activityCalls]) == .notch)
        LiveActivityPlace.setCustom(.menuBar, for: control, in: defaults)
        #expect(at(control) == .menuBar && at([Preferences.liveActivity]) == .hide)
        LiveActivityPlace.setCustom(.notch, for: control, in: defaults)
        #expect(at(control) == .notch)
        // The welcome tour's Menu Bar and back leaves it hidden; from Notch, nothing is any more.
        LiveActivityPlace.turn(on: false, in: defaults)
        LiveActivityPlace.turn(on: true, in: defaults)
        #expect(LiveActivityPlace.current(in: defaults) == .custom && at([Preferences.liveActivity]) == .hide)
        LiveActivityPlace.choose(.notch, in: defaults)
        LiveActivityPlace.turn(on: true, in: defaults)
        LiveActivityPlace.choose(.custom, in: defaults)
        #expect(LiveActivityPlace.switches.allSatisfy { at([$0]) == .notch })
    }

    @Test("macOS's own never comes for a moment as a kind is hidden, or shown in the notch again")
    @MainActor
    func hidesAtOnce() {
        let defaults = defaults(.custom), key = Preferences.activityControl
        var gaps = 0
        let watch = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: defaults, queue: nil) { _ in
            if !LiveActivityPlace.silences(key, in: defaults) { gaps += 1 }
        }
        defer { NotificationCenter.default.removeObserver(watch) }
        for _ in 0..<2 {
            LiveActivityPlace.setCustom(.hide, for: [key], in: defaults)
            LiveActivityPlace.setCustom(.notch, for: [key], in: defaults)
        }
        #expect(gaps == 0)
        LiveActivityPlace.setCustom(.menuBar, for: [key], in: defaults)
        #expect(gaps > 0)
    }

    @Test("Every kind can be hidden but the three that ring, which would go on ringing with nothing there to answer or stop them")
    @MainActor
    func whatRings() {
        #expect(ActivitiesPage.kinds.filter { !$0.places.contains(.hide) }.map(\.id) == [Preferences.activityCalls, Preferences.activityClockTimers, Preferences.activityAlarms])
        #expect(ActivitiesPage.kinds.allSatisfy { $0.places.starts(with: [.notch, .menuBar]) })
    }

    @Test("The picture shows each kind where it shows: in the notch, in the menu bar, or some in each")
    func pictured() {
        let notch = PreviewTurn.round(in: defaults(.notch), hasBattery: true)
        #expect(notch == PreviewActivity.allCases.map { PreviewTurn(activity: $0, inMenuBar: false) })
        let menuBar = PreviewTurn.round(in: defaults(.menuBar), hasBattery: true)
        #expect(menuBar.allSatisfy { $0.inMenuBar })
        #expect(Set(menuBar.map(\.activity)) == Set(PreviewActivity.allCases).subtracting([.charging]))
        #expect(menuBar.count == Set(menuBar.map(\.activity)).count)
        let some = defaults(.custom)
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.activityCalls], in: some)
        let round = PreviewTurn.round(in: some, hasBattery: true)
        #expect(round.filter { $0.inMenuBar } == [PreviewTurn(activity: .call, inMenuBar: true)])
        #expect(round.last?.inMenuBar == true)
        #expect(!round.contains(PreviewTurn(activity: .call, inMenuBar: false)))
        // Hidden, it's in neither, chosen or not.
        LiveActivityPlace.setCustom(.hide, for: [Preferences.activityFocus], in: some)
        LiveActivityPlace.setCustom(.hide, for: [Preferences.liveActivity, Preferences.musicTrackPop], in: some)
        #expect(PreviewTurn.round(in: some, hasBattery: true) == round.filter { ![.focus, .announcement].contains($0.activity) })
        #expect(PreviewTurn.round(of: [.focus], in: some, hasBattery: true).isEmpty && PreviewTurn.round(of: [.announcement], in: some, hasBattery: true).isEmpty)
    }

    @Test("A kind picked out shows where it does, and the battery, plugged in, as running low in the menu bar")
    func picturedChoice() {
        #expect(PreviewTurn.round(of: [.timer], in: defaults(.notch), hasBattery: true) == [PreviewTurn(activity: .timer, inMenuBar: false)])
        #expect(PreviewTurn.round(of: [.timer], in: defaults(.menuBar), hasBattery: true) == [PreviewTurn(activity: .timer, inMenuBar: true)])
        #expect(
            PreviewTurn.round(of: [.charging, .lowBattery], in: defaults(.menuBar), hasBattery: true) == [PreviewTurn(activity: .lowBattery, inMenuBar: true)])
    }

    @Test("The page's picture shows only what shows in the notch")
    func previewFollows() {
        #expect(PreviewActivity.turnedOn(in: defaults(.menuBar), hasBattery: true).isEmpty)
        #expect(PreviewActivity.turnedOn(in: defaults(.notch), hasBattery: true) == PreviewActivity.allCases)
        let custom = defaults(.custom)
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.activityCalls], in: custom)
        #expect(PreviewActivity.turnedOn(in: custom, hasBattery: true) == PreviewActivity.allCases.filter { $0 != .call })
    }

    /// The user, 2026-12-12: "make sure they all show as intended when switched to either one and back".
    @Test("Each kind's own pill and banner in macOS is hidden with Notch, shows with Menu Bar, and is hidden with Hide, switched either way and back")
    @MainActor
    func everyKindBothWays() {
        /// What macOS shows of each kind itself, by its switch.
        let pills: [String: String] = [
            Preferences.liveActivity: MenuBarLiveActivities.nowPlayingPill, Preferences.activityAirDrop: MenuBarLiveActivities.airDrop,
            Preferences.activityScreenRecording: MenuBarLiveActivities.capture, Preferences.activityVoiceMemos: MenuBarLiveActivities.voiceMemos,
            Preferences.activityRecognition: MenuBarLiveActivities.musicRecognition, Preferences.activityShortcuts: MenuBarLiveActivities.shortcutsPill,
            Preferences.activityControl: MenuBarLiveActivities.controlPill,
        ]
        let banners: [String: MenuBarBanners.Banner] = [
            Preferences.activityDevices: .device, Preferences.activityLowBattery: .lowBattery, Preferences.activityFocus: .focus, Preferences.activityLevels: .level,
        ]
        let defaults = defaults(nil)
        defaults.set(true, forKey: Preferences.notchEnabled)
        func check(_ hidden: (String) -> Bool, nowhere: [String] = [], _ place: Comment) {
            let denied = MenuBarLiveActivities.hidden(seen: [], in: defaults)
            for (key, pill) in pills { #expect(denied.contains(pill) == hidden(key), place) }
            for (key, banner) in banners {
                #expect(BannerCover.covers(banner, defaults: defaults, atBench: false) == hidden(key), place)
                #expect(MenuBarBanners.hides(banner, defaults: defaults, atBench: false) == hidden(key), place)
            }
            for key in LiveActivityPlace.switches {
                let shows = hidden(key) && !nowhere.contains(key)
                #expect((defaults.bool(forKey: key) && LiveActivityPlace.allows(key, in: defaults)) == shows, place)
            }
        }
        for _ in 0..<2 {
            LiveActivityPlace.choose(.notch, in: defaults)
            check({ _ in true }, "Notch")
            LiveActivityPlace.choose(.menuBar, in: defaults)
            check({ _ in false }, "Menu Bar")
        }
        LiveActivityPlace.choose(.custom, in: defaults)
        for kind in ActivitiesPage.kinds {
            LiveActivityPlace.setCustom(.menuBar, for: kind.keys, in: defaults)
            check({ !kind.keys.contains($0) }, "Custom without \(kind.id)")
            if kind.places.contains(.hide) {
                LiveActivityPlace.setCustom(.hide, for: kind.keys, in: defaults)
                check({ _ in true }, nowhere: kind.keys, "Custom with \(kind.id) hidden")
            }
            LiveActivityPlace.setCustom(.notch, for: kind.keys, in: defaults)
            check({ _ in true }, "Custom with all")
        }
    }

    @Test("macOS's own pills come back for what the notch doesn't show")
    func keptFollowsSwitches() {
        let none = defaults(.menuBar)
        let pills: Set<String> = [
            MenuBarLiveActivities.nowPlayingPill, MenuBarLiveActivities.capture, MenuBarLiveActivities.voiceMemos,
            MenuBarLiveActivities.musicRecognition, MenuBarLiveActivities.shortcutsPill, MenuBarLiveActivities.controlPill,
        ]
        #expect(MenuBarLiveActivities.hidden(seen: ["com.example.timer"], in: none).isEmpty)
        #expect(MenuBarLiveActivities.hidden(seen: ["com.example.timer"], in: defaults(.notch)) == pills.union(["com.example.timer", MenuBarLiveActivities.airDrop]))
        let custom = defaults(.custom)
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.liveActivity, Preferences.musicTrackPop], in: custom)
        let hidden = MenuBarLiveActivities.hidden(seen: ["com.example.timer"], in: custom)
        #expect(!hidden.contains(MenuBarLiveActivities.nowPlayingPill))
        #expect(!hidden.contains("com.example.timer"))
        #expect(hidden.contains(MenuBarLiveActivities.capture))
    }
}
