//
//  PermissionListTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing

@testable import Glance

@MainActor
struct PermissionListTests {
    /// A System Settings of the test's own: this Mac's is never opened or quit, and nothing is asked of it.
    private final class Mac {
        var allowed = false, asking = false
        var open: Set<pid_t> = []
        var asked = 0, shown = 0
        var quit: [pid_t] = []

        var places: [PermissionList.Kind] = []
        var glance = true

        /// `ownPace`: waiting for as long as Glance does.
        @MainActor func settings(ownPace: Bool = false) -> PermissionList {
            PermissionList(
                system: PermissionList.System(
                    isGlance: { self.glance }, isAsking: { _ in self.asking }, open: { self.open },
                    show: {
                        self.places.append($0)
                        self.shown += 1
                        if self.open.isEmpty { self.open = [7] }
                    },
                    quit: {
                        self.quit.append($0)
                        self.open.remove($0)
                    }, pauses: ownPace ? nil : (.milliseconds(60), .milliseconds(10), .milliseconds(20))))
        }

        @MainActor func ask(_ settings: PermissionList, _ kind: PermissionList.Kind = .accessibility, allowed: @escaping () -> Void = {}) {
            settings.ask(kind, isAllowed: { self.allowed }, by: { self.asked += 1 }, allowed: allowed)
        }
    }

    @Test("With no question from macOS, its list opens in System Settings, which quits once Glance is on in it")
    func opensAndQuits() async throws {
        let mac = Mac(), settings = mac.settings()
        mac.ask(settings)
        #expect(mac.asked == 1 && mac.shown == 0)
        try await settle("Never opened") { mac.shown == 1 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(mac.shown == 1 && mac.quit.isEmpty)
        mac.allowed = true
        await settings.following?.value
        #expect(mac.quit == [7] && mac.shown == 1)
    }

    @Test("macOS's own question leads there where it still asks one, and System Settings opened from it quits too")
    func leavesTheQuestion() async throws {
        let mac = Mac(), settings = mac.settings()
        mac.asking = true
        mac.ask(settings)
        try await Task.sleep(for: .milliseconds(150))
        #expect(mac.shown == 0)
        (mac.asking, mac.open) = (false, [9])
        try await Task.sleep(for: .milliseconds(100))
        mac.allowed = true
        await settings.following?.value
        #expect(mac.shown == 0 && mac.quit == [9])
    }

    @Test("System Settings the user already had open stays open")
    func keepsTheUsers() async throws {
        let mac = Mac(), settings = mac.settings()
        mac.open = [3]
        mac.ask(settings)
        try await settle("Never opened") { mac.shown == 1 }
        mac.allowed = true
        await settings.following?.value
        #expect(mac.quit.isEmpty && mac.open == [3])
    }

    @Test("Asked again, it opens again, and is followed once")
    func asksAgain() async throws {
        let mac = Mac(), settings = mac.settings()
        mac.ask(settings)
        try await settle("Never opened") { mac.shown == 1 }
        // Closed without turning it on.
        mac.open = []
        mac.ask(settings)
        try await settle("Never opened again") { mac.shown == 2 }
        try await Task.sleep(for: .milliseconds(50))
        mac.allowed = true
        await settings.following?.value
        #expect(mac.asked == 2 && mac.quit == [7])
    }

    @Test("Asked again with the list still open from the last time, it still quits once Glance is allowed")
    func asksWhileOpen() async throws {
        let mac = Mac(), settings = mac.settings()
        mac.ask(settings)
        try await settle("Never opened") { mac.shown == 1 }
        try await Task.sleep(for: .milliseconds(50))
        mac.ask(settings)
        try await settle("Never came back to it") { mac.shown == 2 }
        mac.allowed = true
        await settings.following?.value
        #expect(mac.quit == [7])
    }

    @Test("Every permission's own list opens where macOS doesn't ask, and what waited for it goes on", arguments: PermissionList.Kind.allCases)
    func everyList(_ kind: PermissionList.Kind) async throws {
        let mac = Mac(), settings = mac.settings()
        var went = 0
        mac.ask(settings, kind) { went += 1 }
        try await settle("Never opened") { mac.shown == 1 }
        #expect(mac.places == [kind])
        try await Task.sleep(for: .milliseconds(50))
        #expect(went == 0)
        mac.allowed = true
        await settings.following?.value
        #expect(went == 1 && mac.quit == [7])
    }

    @Test("Login Items, which macOS never asks about, opens at once, and closes just after Glance is turned on there")
    func loginItems() async throws {
        let mac = Mac(), settings = mac.settings(ownPace: true)
        mac.ask(settings, .loginItems)
        try await settle("Waited for a question", timeout: .milliseconds(500)) { mac.shown == 1 }
        mac.allowed = true
        try await settle("Never closed", timeout: .seconds(2)) { mac.quit == [7] }
    }

    @Test("A question turned down opens nothing", arguments: PermissionList.Kind.allCases)
    func turnedDown(_ kind: PermissionList.Kind) async throws {
        let mac = Mac(), settings = mac.settings()
        mac.asking = true
        mac.ask(settings, kind)
        try await Task.sleep(for: .milliseconds(40))
        mac.asking = false
        try await Task.sleep(for: .milliseconds(150))
        #expect(mac.shown == 0 && mac.quit.isEmpty)
        settings.following?.cancel()
    }

    @Test("Allowed before the wait is over, nothing opens")
    func allowedAlready() async throws {
        let mac = Mac(), settings = mac.settings()
        mac.allowed = true
        mac.ask(settings)
        await settings.following?.value
        #expect(mac.shown == 0 && mac.quit.isEmpty)
    }

    @Test("While there's no telling whether it's allowed, as with an app still opening, nothing opens")
    func waitsToKnow() async throws {
        let mac = Mac(), settings = mac.settings()
        var answer: Bool?
        settings.ask(.automation, isAllowed: { answer }, by: {})
        try await Task.sleep(for: .milliseconds(200))
        #expect(mac.shown == 0)
        answer = false
        try await settle("Never opened") { mac.shown == 1 }
        settings.following?.cancel()
    }

    @Test("Tests ask this Mac for nothing")
    func neverFromTests() {
        let mac = Mac(), settings = mac.settings()
        mac.glance = false
        mac.ask(settings)
        #expect(mac.asked == 0 && settings.following == nil && !PermissionList.System().isGlance())
    }
}
