//
//  MenuBarLiveActivitiesTests.swift
//  GlanceTests
//
//  Created by Gaty on 11/11/2026.
//

import Foundation
import Testing

@testable import Glance

@Suite("Native Live Activities settings")
struct MenuBarLiveActivitiesTests {
    @Test("The tour hides nothing before hiding has begun, so no test of it changes the Mac's own list")
    @MainActor func tourBeforeHiding() {
        let system = FakeActivitySettings()
        let manager = system.manager()
        manager.tour(true)
        #expect(system.lists.isEmpty)
        #expect(!MenuBarLiveActivities.tours)
    }

    /// The user, 2026-12-24: "other live activities running by the mac are showing as well".
    @Test("While the tour shows its own, the Mac's are hidden wherever they're to show")
    func tourHidesAll() {
        let apps: Set<String> = [MenuBarLiveActivities.nowPlayingPill, MenuBarLiveActivities.controlPill]
        for (hiding, active) in [(true, true), (true, false), (false, false)] {
            #expect(MenuBarLiveActivities.Intent(hiding: hiding, active: active, tours: true, apps: apps).hidden == apps)
            #expect(MenuBarLiveActivities.Intent(hiding: hiding, active: active, apps: apps).hidden == (hiding && active ? apps : []))
        }
    }

    @Test("Labeled native switches stay in section order and ignore surrounding controls")
    func switches() {
        var reader = MenuBarLiveActivities.SectionReader(heading: "Live Activities")
        #expect(reader.read(role: "AXSwitch", labels: ["Unrelated"], value: nil) == nil)
        #expect(reader.read(role: "AXHeading", labels: ["Live Activities"], value: nil) == nil)
        #expect(reader.read(role: "AXStaticText", labels: [], value: "Follow ongoing activity") == nil)
        #expect(reader.read(role: "AXSwitch", labels: ["Now Playing"], value: nil) == "Now Playing")
        #expect(reader.read(role: "AXCheckBox", labels: ["", "Screenshot"], value: nil) == "Screenshot")
        #expect(reader.read(role: "AXButton", labels: ["Menu Bar Controls"], value: nil) == nil)
        #expect(reader.read(role: "AXSwitch", labels: ["Other setting"], value: nil) == nil)
        #expect(reader.finished)
    }

    @Test("Legacy checkboxes use their preceding labels and stop at the next heading")
    func checkboxes() {
        var reader = MenuBarLiveActivities.SectionReader(heading: "Actividades en directo")
        #expect(reader.read(role: "AXHeading", labels: [], value: "Actividades en directo") == nil)
        #expect(reader.read(role: "AXStaticText", labels: [], value: "Reproducción") == nil)
        #expect(reader.read(role: "AXCheckBox", labels: [], value: nil) == "Reproducción")
        #expect(reader.read(role: "AXCheckBox", labels: [], value: nil) == nil)
        #expect(reader.read(role: "AXHeading", labels: ["Next section"], value: nil) == nil)
        #expect(reader.finished)
    }

    @Test("A failed or unconfirmed restore remains saved while successful or needless restores are removed")
    func restore() {
        var result = MenuBarLiveActivities.SwitchResult(hidden: ["Now Playing", "Screenshot", "Shortcuts", "Missing app"])
        result.record(name: "Now Playing", outcome: .submitted(confirmed: false))
        #expect(result.failed)
        #expect(result.hidden == ["Now Playing", "Screenshot", "Shortcuts", "Missing app"])
        result.record(name: "Screenshot", outcome: .unchanged)
        #expect(result.hidden == ["Now Playing", "Shortcuts", "Missing app"])
        result.record(name: "Shortcuts", outcome: .failed)
        result.record(name: "Now Playing", outcome: .submitted(confirmed: true))
        #expect(result.hidden == ["Shortcuts", "Missing app"])
    }

    @Test("Clock's pill always stays; each other one stays while the notch doesn't show what it shows")
    func kept() {
        let suite = "dev.vibe.Glance.tests.kept-live-activities"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let switches = [
            MenuBarLiveActivities.nowPlayingPill: Preferences.liveActivity, MenuBarLiveActivities.capture: Preferences.activityScreenRecording,
            MenuBarLiveActivities.voiceMemos: Preferences.activityVoiceMemos, MenuBarLiveActivities.musicRecognition: Preferences.activityRecognition,
            MenuBarLiveActivities.shortcutsPill: Preferences.activityShortcuts, MenuBarLiveActivities.controlPill: Preferences.activityControl,
        ]
        for key in switches.values { defaults.set(true, forKey: key) }
        #expect(MenuBarLiveActivities.kept(in: defaults) == [MenuBarLiveActivities.clockPill])
        for (pill, key) in switches {
            defaults.set(false, forKey: key)
            #expect(MenuBarLiveActivities.kept(in: defaults) == [MenuBarLiveActivities.clockPill, pill], "\(key)")
            defaults.set(true, forKey: key)
        }
        #expect(AlarmPillSnapshot.identifier == MenuBarLiveActivities.pillPrefix + MenuBarLiveActivities.clockPill)
        #expect(CallLiveActivity.pillIdentifier == MenuBarLiveActivities.pillPrefix + CallLiveActivity.bundle)
    }

    @Test("Hidden with Notch: the apps Glance knows and those whose pills have shown, but Clock's and a call's")
    func hidden() {
        let suite = "dev.vibe.Glance.tests.hidden-live-activities"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        LiveActivityPlace.choose(.notch, in: defaults)
        let seen: Set<String> = ["com.example.timer", MenuBarLiveActivities.clockPill, CallLiveActivity.bundle]
        let all = MenuBarLiveActivities.hidden(seen: seen, in: defaults)
        #expect(all == MenuBarLiveActivities.known.union(["com.example.timer", MenuBarLiveActivities.airDrop]))
    }

    @Test("Choosing Menu Bar or turning the notch off takes every app off the list at once, and Notch puts them back", arguments: [false, true])
    @MainActor func followsPlace(byNotch: Bool) async {
        let settings = FakeActivitySettings()
        let manager = settings.manager()
        await manager.reconcile()
        #expect(settings.lists.last == settings.apps)
        if byNotch { settings.active = false } else { settings.hiding = false }
        await manager.reconcile()
        #expect(settings.lists.last == [])
        settings.active = true
        settings.hiding = true
        await manager.reconcile()
        #expect(settings.lists.last == settings.apps)
        // None of it opens System Settings.
        #expect(settings.opens == 0)
        #expect(settings.writes.isEmpty)
    }

    @Test("A pill that shows while hiding puts its app on the list at once, and it's remembered")
    @MainActor func newApp() async {
        let settings = FakeActivitySettings()
        settings.pills = ["com.example.timer", MenuBarLiveActivities.clockPill, MenuBarLiveActivities.nowPlayingPill]
        let manager = settings.manager()
        await manager.reconcile()
        #expect(settings.seen == ["com.example.timer"])
        #expect(settings.lists.last?.contains("com.example.timer") == true)
        #expect(settings.lists.last?.contains(MenuBarLiveActivities.clockPill) == false)
        // Not looked for while nothing is hidden.
        settings.seen = []
        settings.active = false
        await manager.reconcile()
        #expect(settings.seen.isEmpty)
        #expect(settings.opens == 0)
    }

    @Test("Looking for pills needs Accessibility, but the list doesn't")
    @MainActor func withoutAccessibility() async {
        let settings = FakeActivitySettings()
        settings.trusted = false
        settings.pills = ["com.example.timer"]
        settings.owned = ["Now Playing"]
        await settings.manager().reconcile()
        #expect(settings.lists.last == settings.apps)
        #expect(settings.seen.isEmpty)
        #expect(settings.opens == 0)
    }

    @Test("No switch is turned off; those an earlier version turned off are turned back on once, whatever is chosen", arguments: [false, true])
    @MainActor func restoresEarlierSwitches(active: Bool) async {
        let settings = FakeActivitySettings()
        settings.rows = ["Clock", "Music Recognition", "Now Playing", "Screenshot", "Shortcuts"]
        for name in settings.rows { settings.values[name] = true }
        for name in ["Music Recognition", "Now Playing", "Screenshot", "Shortcuts"] { settings.values[name] = false }
        settings.owned = ["Music Recognition", "Now Playing", "Screenshot", "Shortcuts"]
        settings.active = active
        let manager = settings.manager()
        await manager.reconcile()
        #expect(settings.owned.isEmpty)
        #expect(settings.rows.allSatisfy { settings.values[$0] == true })
        #expect(settings.opens == 1)
        #expect(settings.closes == 1)
        for _ in 0..<3 { await manager.reconcile() }
        #expect(settings.opens == 1)
        #expect(settings.writes.allSatisfy { $0.target })
    }

    @Test("A switch the user turned off is never turned on")
    @MainActor func preserveUserDisabledSetting() async {
        let settings = FakeActivitySettings()
        settings.values["Now Playing"] = false
        settings.values["Journal"] = false
        let manager = settings.manager()
        await manager.reconcile()
        settings.active = false
        await manager.reconcile()
        #expect(settings.writes.isEmpty)
        #expect(settings.opens == 0)
        #expect(settings.values["Now Playing"] == false)
    }

    @Test("One switch failing to turn back on doesn't hold back the others, and is tried again after a minute")
    @MainActor func restoreBeforeBackoff() async {
        let settings = FakeActivitySettings()
        settings.owned = ["Clock", "Now Playing"]
        settings.values["Clock"] = false
        settings.values["Now Playing"] = false
        settings.failures = ["Clock"]
        let manager = settings.manager()
        await manager.reconcile()
        #expect(settings.values["Now Playing"] == true)
        #expect(settings.owned == ["Clock"])
        #expect(settings.opens == 1)
        await manager.reconcile()
        #expect(settings.opens == 1)
        settings.now += 60
        settings.failures = []
        await manager.reconcile()
        #expect(settings.opens == 2)
        #expect(settings.owned.isEmpty)
        #expect(settings.values["Clock"] == true)
    }

    @Test("Failed discovery keeps ownership and bounds retries while restoration is unavailable")
    @MainActor func failedDiscoveryIsBounded() async {
        let settings = FakeActivitySettings()
        settings.owned = ["Now Playing"]
        settings.values["Now Playing"] = false
        settings.unavailable = true
        let manager = settings.manager()
        await manager.reconcile()
        for _ in 0..<5 { await manager.reconcile() }
        #expect(settings.opens == 1)
        #expect(settings.owned == ["Now Playing"])
        settings.now += 60
        await manager.reconcile()
        #expect(settings.opens == 2)
        #expect(settings.writes.isEmpty)
        // Failing again, it waits twice as long before the next.
        settings.now += 60
        await manager.reconcile()
        #expect(settings.opens == 2)
        settings.now += 60
        await manager.reconcile()
        #expect(settings.opens == 3)
    }

    @Test("An unconfirmed restore stays owned, and is tried again")
    @MainActor func uncertainSubmissionRemainsOwned() async {
        let settings = FakeActivitySettings()
        settings.owned = ["Now Playing"]
        settings.values["Now Playing"] = false
        settings.unconfirmed = ["Now Playing"]
        let manager = settings.manager()
        await manager.reconcile()
        #expect(settings.owned == ["Now Playing"])
        settings.unconfirmed = []
        settings.now += 60
        await manager.reconcile()
        #expect(settings.owned.isEmpty)
        #expect(settings.values["Now Playing"] == true)
    }

    @Test("Quitting takes everything off the list at once, turns back on what an earlier version turned off, and closes the System Settings that took")
    @MainActor func quitRestores() async {
        let settings = FakeActivitySettings()
        settings.owned = ["Now Playing"]
        settings.values["Now Playing"] = false
        settings.unavailable = true
        let manager = settings.manager()
        await manager.reconcile()
        #expect(settings.lists.last == settings.apps)
        settings.unavailable = false
        // Quitting starts while the notch still shows Live Activities.
        manager.stop()
        #expect(settings.lists.last == [])
        let stopped = settings.lists.count
        await manager.finish(within: .seconds(3))
        #expect(settings.writes == [.init(name: "Now Playing", target: true)])
        #expect(settings.owned.isEmpty)
        #expect(settings.opens == 2)
        #expect(settings.closes == 1)
        #expect(settings.lists[stopped...].allSatisfy { $0.isEmpty })
    }

    @Test("Quitting to be opened again leaves the list as it is, for the new copy to take on")
    @MainActor func relaunchKeepsList() async {
        let settings = FakeActivitySettings()
        let manager = settings.manager()
        await manager.reconcile()
        #expect(settings.lists.last == settings.apps)
        let before = settings.lists.count
        settings.relaunching = true
        manager.stop()
        await manager.finish(within: .milliseconds(500))
        #expect(settings.lists.count == before)
    }

    @Test("Quitting waits for a System Settings still opening, so none is left behind")
    @MainActor func quitWaitsForOpening() async {
        let settings = FakeActivitySettings()
        settings.owned = ["Now Playing"]
        settings.values["Now Playing"] = false
        settings.openDelay = .milliseconds(300)
        let manager = settings.manager()
        let pass = Task { await manager.reconcile() }
        #expect(await eventually { settings.opens == 1 })
        await manager.finish(within: .seconds(3))
        #expect(settings.closes == settings.opens)
        #expect(settings.owned.isEmpty)
        await pass.value
    }

    @Test("Quitting gives up on a System Settings that takes too long, rather than holding Glance open")
    @MainActor func quitGivesUp() async {
        let settings = FakeActivitySettings()
        settings.owned = ["Now Playing"]
        settings.values["Now Playing"] = false
        settings.active = false
        // Long enough that a busy test run's main-thread stalls still leave the giving up well
        // short of the opening coming back.
        settings.openDelay = .seconds(4)
        let manager = settings.manager()
        let clock = ContinuousClock()
        let start = clock.now
        await manager.finish(within: .milliseconds(200), launchTime: .zero)
        #expect(clock.now - start < .milliseconds(3500))
        #expect(settings.closes == 0)
        // The pass it left still ends on its own.
        #expect(await eventually { settings.closes == 1 })
    }
}

/// The async boundaries match discovery and a press's readback. Nothing here opens System
/// Settings, or reads or writes the real user's preferences or MenuBarAgent's list.
@MainActor
private final class FakeActivitySettings {
    struct Write: Equatable {
        let name: String
        let target: Bool
    }

    var now = Date(timeIntervalSince1970: 1000)
    var hiding = true
    var active = true
    var trusted = true
    var owned: [String] = []
    var rows = ["Clock", "Now Playing", "Journal"]
    var apps: Set<String> = [MenuBarLiveActivities.nowPlayingPill, MenuBarLiveActivities.capture]
    var seen: Set<String> = []
    var pills: Set<String> = []
    var values = ["Now Playing": true, "Clock": true, "Journal": true]
    var failures = Set<String>()
    var unconfirmed = Set<String>()
    var unavailable = false
    /// How long System Settings takes to open, if at all.
    var openDelay: Duration?
    var opens = 0
    var closes = 0
    var writes: [Write] = []
    /// Every list the hider asked for, in order.
    var lists: [Set<String>] = []
    var relaunching = false

    func manager() -> MenuBarLiveActivities {
        let manager = MenuBarLiveActivities(
            dependencies: .init(
                now: { self.now }, hiding: { self.hiding }, owned: { self.owned },
                saveOwned: { self.owned = $0 }, isTrusted: { self.trusted }, apps: { self.apps.union(self.seen) },
                seen: { self.seen }, saveSeen: { self.seen = $0 }, pills: { self.pills },
                openSettings: { await self.open() }, denyList: { self.lists.append($0) }, relaunching: { self.relaunching }))
        manager.active = { self.active }
        return manager
    }

    private func open() async -> MenuBarLiveActivities.SettingsSession? {
        opens += 1
        if let openDelay { try? await Task.sleep(for: openDelay) }
        await Task.yield()
        guard !unavailable else { return nil }
        let rows = rows.map { name in
            MenuBarLiveActivities.SettingsRow(name: name) { await self.turnOn(name) }
        }
        return .init(rows: rows, close: { self.closes += 1 })
    }

    private func turnOn(_ name: String) async -> MenuBarLiveActivities.WriteOutcome {
        if values[name] == true { return .unchanged }
        guard !failures.contains(name) else { return .failed }
        values[name] = true
        writes.append(.init(name: name, target: true))
        await Task.yield()
        return .submitted(confirmed: !unconfirmed.contains(name))
    }
}
