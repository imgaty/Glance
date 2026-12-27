//
//  MenuBarDenyListTests.swift
//  GlanceTests
//
//  Created by Gaty on 25/11/2026.
//

import Foundation
import Testing

@testable import Glance

@Suite("MenuBarAgent's list of apps it leaves out")
@MainActor
struct MenuBarDenyListTests {
    private static let airDrop = "com.apple.Sharing.AirDropUI"

    @Test("Hiding puts AirDrop on the list and remembers it; turning off takes it off and leaves no list")
    func hideAndRestore() {
        let store = FakeDenyStore()
        let list = MenuBarDenyList(apps: [Self.airDrop], store: store.store)
        list.apply(hiding: true)
        #expect(store.list == [Self.airDrop])
        #expect(store.added == [Self.airDrop])
        list.apply(hiding: false)
        #expect(store.list == nil)
        #expect(store.added.isEmpty)
    }

    @Test("A list the user keeps stays as it was, around what Glance adds")
    func keepsUsersList() {
        let store = FakeDenyStore()
        store.list = ["com.example.app"]
        let list = MenuBarDenyList(apps: [Self.airDrop], store: store.store)
        list.apply(hiding: true)
        #expect(store.list == ["com.example.app", Self.airDrop])
        list.apply(hiding: false)
        #expect(store.list == ["com.example.app"])
    }

    @Test("AirDrop already on the user's own list is never taken off")
    func alreadyListed() {
        let store = FakeDenyStore()
        store.list = [Self.airDrop]
        let list = MenuBarDenyList(apps: [Self.airDrop], store: store.store)
        list.apply(hiding: true)
        list.apply(hiding: false)
        #expect(store.list == [Self.airDrop])
        #expect(store.listWrites == 0)
    }

    @Test("macOS's pill of the apps in control is hidden while the notch shows App Control, back once it doesn't, and gone from both once it's hidden")
    func controlPill() {
        let suite = "dev.vibe.Glance.tests.control-pill"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let pill = MenuBarLiveActivities.controlPill, store = FakeDenyStore()
        func apply() {
            MenuBarDenyList(apps: MenuBarLiveActivities.known, store: store.store).apply(hidden: MenuBarLiveActivities.hidden(seen: [], in: defaults))
        }
        LiveActivityPlace.choose(.notch, in: defaults)
        apply()
        #expect(store.list?.contains(pill) == true)
        // Left out of the notch, alone.
        LiveActivityPlace.choose(.custom, in: defaults)
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.activityControl], in: defaults)
        apply()
        #expect(store.list?.contains(pill) == false && store.list?.contains(MenuBarLiveActivities.nowPlayingPill) == true)
        #expect(!store.added.contains(pill))
        LiveActivityPlace.setCustom(.hide, for: [Preferences.activityControl], in: defaults)
        apply()
        #expect(store.list?.contains(pill) == true && store.added.contains(pill) && !defaults.bool(forKey: Preferences.activityControl))
    }

    @Test("Looking again changes nothing, so it can run on every check")
    func idempotent() {
        let store = FakeDenyStore()
        let list = MenuBarDenyList(apps: [Self.airDrop], store: store.store)
        for _ in 0..<3 { list.apply(hiding: true) }
        #expect(store.listWrites == 1)
        for _ in 0..<3 { list.apply(hiding: false) }
        #expect(store.listWrites == 2)
        #expect(store.list == nil)
    }

    @Test("Taken off the list by someone else while hiding, AirDrop goes back on")
    func putBack() {
        let store = FakeDenyStore()
        let list = MenuBarDenyList(apps: [Self.airDrop], store: store.store)
        list.apply(hiding: true)
        store.list = nil
        list.apply(hiding: true)
        #expect(store.list == [Self.airDrop])
        #expect(store.added == [Self.airDrop])
    }

    @Test("What a Glance that didn't quit cleanly added comes off at the next launch")
    func staleAfterCrash() {
        let store = FakeDenyStore()
        store.list = ["com.example.app", Self.airDrop]
        store.added = [Self.airDrop]
        MenuBarDenyList(apps: [Self.airDrop], store: store.store).apply(hiding: false)
        #expect(store.list == ["com.example.app"])
        #expect(store.added.isEmpty)
    }

    @Test("Setting which apps are hidden takes off only those Glance put there that no longer are")
    func setsExactly() {
        let store = FakeDenyStore()
        store.list = ["com.example.app"]
        let others = MenuBarDenyList(apps: [Self.airDrop], store: store.store)
        others.apply(hiding: true)
        let apps: Set<String> = [MenuBarLiveActivities.nowPlayingPill, MenuBarLiveActivities.capture, "com.example.timer"]
        let list = MenuBarDenyList(apps: apps, store: store.store)
        list.apply(hidden: apps)
        #expect(Set(store.list ?? []) == apps.union(["com.example.app", Self.airDrop]))
        // Glance's own Now Playing switch turned off: macOS's Now Playing comes back, the rest stay.
        list.apply(hidden: apps.subtracting([MenuBarLiveActivities.nowPlayingPill]))
        #expect(!(store.list ?? []).contains(MenuBarLiveActivities.nowPlayingPill))
        #expect(Set(store.added) == [Self.airDrop, MenuBarLiveActivities.capture, "com.example.timer"])
        // Apps it doesn't look after are never put on the list by it.
        list.apply(hidden: ["com.example.other"])
        #expect(store.list == ["com.example.app", Self.airDrop])
        #expect(store.added == [Self.airDrop])
        let writes = store.listWrites
        list.apply(hidden: [])
        #expect(store.listWrites == writes)
    }

    @Test("AirDrop's stays while Glance's own AirDrop switch is off, so a request still shows somewhere")
    func keptWithoutGlancesAirDrop() {
        let suite = "dev.vibe.Glance.tests.deny-list"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for (hiding, airDrop) in [(true, true), (true, false), (false, true), (false, false)] {
            defaults.set(airDrop, forKey: Preferences.activityAirDrop)
            #expect(MenuBarDenyList.hides(hiding, in: defaults) == (hiding && airDrop), "hiding \(hiding), AirDrop \(airDrop)")
        }
    }

    @Test("Glance hides AirDrop only while the notch shows Live Activities with the switch on", arguments: [false, true])
    func followsSettings(byPlace: Bool) async {
        let fake = DenyListSettings()
        let manager = fake.manager()
        await manager.reconcile()
        #expect(fake.calls.last == true)
        if byPlace { fake.active = false } else { fake.hiding = false }
        await manager.reconcile()
        #expect(fake.calls.last == false)
    }

    @Test("Hiding AirDrop needs no Accessibility, as no System Settings is opened for it")
    func withoutAccessibility() async {
        let fake = DenyListSettings()
        fake.trusted = false
        let manager = fake.manager()
        await manager.reconcile()
        #expect(fake.calls.last == true)
        #expect(fake.opens == 0)
    }

    @Test("Quitting takes AirDrop off the list at once, and nothing after puts it back")
    func quitRestores() async {
        let fake = DenyListSettings()
        let manager = fake.manager()
        await manager.reconcile()
        #expect(fake.calls.last == true)
        // Quitting starts while the notch still shows Live Activities.
        manager.stop()
        let stopped = fake.calls.count
        #expect(fake.calls.last == false)
        await manager.reconcile()
        await manager.finish(within: .milliseconds(500), launchTime: .zero)
        #expect(fake.calls.count > stopped)
        #expect(!fake.calls[stopped...].contains(true))
    }
}

/// MenuBarAgent's list and what Glance remembers adding, kept in memory.
@MainActor
private final class FakeDenyStore {
    var list: [String]?
    var added: [String] = []
    var listWrites = 0

    var store: MenuBarDenyList.Store {
        .init(
            list: { self.list },
            setList: {
                self.list = $0
                self.listWrites += 1
            },
            added: { self.added },
            setAdded: { self.added = $0 })
    }
}

/// The settings the hider reads, with no switch rows, recording what it asks of the list.
@MainActor
private final class DenyListSettings {
    var hiding = true
    var active = true
    var trusted = true
    var opens = 0
    var calls: [Bool] = []

    func manager() -> MenuBarLiveActivities {
        let manager = MenuBarLiveActivities(
            dependencies: .init(
                now: { Date(timeIntervalSince1970: 1000) }, hiding: { self.hiding }, owned: { [] }, saveOwned: { _ in },
                isTrusted: { self.trusted }, apps: { [MenuBarLiveActivities.airDrop] }, seen: { [] }, saveSeen: { _ in },
                pills: { [] },
                openSettings: {
                    self.opens += 1
                    return .init(rows: [], close: {})
                },
                denyList: { self.calls.append($0.contains(MenuBarLiveActivities.airDrop)) }))
        manager.active = { self.active }
        return manager
    }
}

/// A call's Live Activity and AirDrop's are kept off the menu bar apart.
@Suite("Menu bar list, two apps apart")
struct MenuBarDenyListApartTests {
    @Test("Taking a call's off the list leaves AirDrop's, and the other way round")
    @MainActor func apart() {
        let store = FakeDenyStore()
        let airDrop = MenuBarDenyList(apps: ["com.apple.Sharing.AirDropUI"], store: store.store)
        let call = MenuBarDenyList(apps: [CallLiveActivity.bundle], store: store.store)
        airDrop.apply(hiding: true)
        call.apply(hiding: true)
        #expect(Set(store.list ?? []) == ["com.apple.Sharing.AirDropUI", CallLiveActivity.bundle])
        call.apply(hiding: false)
        #expect(store.list == ["com.apple.Sharing.AirDropUI"])
        #expect(store.added == ["com.apple.Sharing.AirDropUI"])
        airDrop.apply(hiding: false)
        #expect(store.list == nil)
    }
}
