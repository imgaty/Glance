//
//  AccessibilityListTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing
@testable import Glance

@MainActor
struct AccessibilityListTests {
    /// A System Settings of the test's own: this Mac's is never opened or quit, and nothing is asked of it.
    private final class Mac {
        var allowed = false, asking = false
        var open: Set<pid_t> = []
        var asked = 0, shown = 0
        var quit: [pid_t] = []

        @MainActor func settings() -> AccessibilityList {
            AccessibilityList(
                system: AccessibilityList.System(
                    ask: { self.asked += 1 }, isAllowed: { self.allowed }, isAsking: { self.asking }, open: { self.open },
                    show: {
                        self.shown += 1
                        if self.open.isEmpty { self.open = [7] }
                    },
                    quit: {
                        self.quit.append($0)
                        self.open.remove($0)
                    }, pauses: (.milliseconds(60), .milliseconds(10), .milliseconds(20))))
        }
    }

    @Test("With no question from macOS, its list opens in System Settings, which quits once Glance is on in it")
    func opensAndQuits() async throws {
        let mac = Mac(), settings = mac.settings()
        settings.ask()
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
        settings.ask()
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
        settings.ask()
        try await settle("Never opened") { mac.shown == 1 }
        mac.allowed = true
        await settings.following?.value
        #expect(mac.quit.isEmpty && mac.open == [3])
    }

    @Test("Asked again, it opens again, and is followed once")
    func asksAgain() async throws {
        let mac = Mac(), settings = mac.settings()
        settings.ask()
        try await settle("Never opened") { mac.shown == 1 }
        // Closed without turning it on.
        mac.open = []
        settings.ask()
        try await settle("Never opened again") { mac.shown == 2 }
        try await Task.sleep(for: .milliseconds(50))
        mac.allowed = true
        await settings.following?.value
        #expect(mac.asked == 2 && mac.quit == [7])
    }

    @Test("Asked again with the list still open from the last time, it still quits once Glance is allowed")
    func asksWhileOpen() async throws {
        let mac = Mac(), settings = mac.settings()
        settings.ask()
        try await settle("Never opened") { mac.shown == 1 }
        try await Task.sleep(for: .milliseconds(50))
        settings.ask()
        try await settle("Never came back to it") { mac.shown == 2 }
        mac.allowed = true
        await settings.following?.value
        #expect(mac.quit == [7])
    }

    @Test("It opens at Accessibility's list")
    func place() {
        #expect(AccessibilityList.place.scheme == "x-apple.systempreferences" && AccessibilityList.place.query == "Privacy_Accessibility")
    }
}
