import AppKit
import Testing
import os

@testable import Glance

@MainActor
@Suite("Remembered automation access")
struct PermissionsTests {
    @Test("Closing a player keeps its last grant across launches")
    func closed() {
        let name = "PermissionsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let first = Permissions(defaults: defaults)
        first.set(Permissions.automationState(noErr), for: PlayerScripting.spotify)
        first.set(Permissions.automationState(OSStatus(procNotFound)), for: PlayerScripting.spotify)
        #expect(first.spotifyControl == .granted)
        let restarted = Permissions(defaults: defaults)
        #expect(restarted.spotifyControl == .granted)
        restarted.set(.denied, for: PlayerScripting.spotify)
        restarted.set(nil, for: PlayerScripting.spotify)
        #expect(restarted.spotifyControl == .denied)
    }

    @Test("Any answer from the app means the question got through; no answer decides nothing")
    func answers() {
        #expect(Permissions.automationState(noErr) == .granted)
        // `get` of something the app doesn't have: the app's own error.
        #expect(Permissions.automationState(OSStatus(errAENoSuchObject)) == .granted)
        #expect(Permissions.automationState(OSStatus(errAETimeout)) == nil)
        #expect(Permissions.automationState(OSStatus(connectionInvalid)) == nil)
    }

    @Test("A new consent decision replaces remembered access, but a missing process does not")
    func decisions() {
        #expect(Permissions.automationState(OSStatus(errAEEventWouldRequireUserConsent)) == .notDetermined)
        #expect(Permissions.automationState(OSStatus(errAEEventNotPermitted)) == .denied)
        #expect(Permissions.automationState(OSStatus(procNotFound)) == nil)
        let name = "PermissionsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let permissions = Permissions(defaults: defaults)
        permissions.set(nil, for: PlayerScripting.spotify)
        #expect(permissions.spotifyControl == .notDetermined)
        permissions.set(.granted, for: PlayerScripting.spotify)
        permissions.set(.notDetermined, for: PlayerScripting.spotify)
        #expect(Permissions(defaults: defaults).spotifyControl == .notDetermined)
    }

    /// Spotify, open on another display, came forward with macOS's question (the user, 2026-12-23).
    @Test("An app that's open is asked as it is; one that isn't is opened first, out of sight and behind")
    func openedToAsk() throws {
        for app in [PlayerScripting.spotify, PlayerScripting.music] {
            #expect(Permissions.opening(app, isRunning: true) == nil)
            let opening = try #require(Permissions.opening(app, isRunning: false))
            #expect(!opening.activates && opening.hides)
        }
    }

    /// Left in full screen, it went back to that as it opened, in front of everything (the user, 2026-12-26).
    @Test("Spotify is opened without its window, which nothing else needs")
    func openedWithoutWindow() throws {
        #expect(try #require(Permissions.opening(PlayerScripting.spotify, isRunning: false)).arguments == ["--minimized"])
        #expect(try #require(Permissions.opening(PlayerScripting.music, isRunning: false)).arguments.isEmpty)
    }

    /// Spotify, just opened by the welcome, wasn't reached at once: macOS asked nothing, System Settings opened and
    /// Allow had to be pressed again (the user, 2026-12-27).
    @Test("An app that can't be reached yet, as one just opened, is asked again until it answers", arguments: [Permissions.State.granted, .denied])
    func askedUntilReached(_ answer: Permissions.State) async {
        let asks = OSAllocatedUnfairLock(initialState: 0)
        let state = await Permissions.answer(every: .milliseconds(1)) {
            asks.withLock {
                $0 += 1
                return $0 < 40 ? nil : answer
            }
        }
        #expect(state == answer && asks.withLock { $0 } == 40)
    }

    @Test("Reached with no question from macOS, it's asked a few times more, then left to its list in System Settings")
    func askedInVain() async {
        let asks = OSAllocatedUnfairLock(initialState: 0)
        let state = await Permissions.answer(every: .milliseconds(1)) {
            asks.withLock { $0 += 1 }
            return .notDetermined
        }
        #expect(state == .notDetermined && (2...20).contains(asks.withLock { $0 }))
    }

    @Test("A question that was up and went without an answer isn't asked again by itself")
    func askedOnce() async {
        let asks = OSAllocatedUnfairLock(initialState: 0)
        let state = await Permissions.answer(every: .milliseconds(1)) {
            asks.withLock { $0 += 1 }
            Thread.sleep(forTimeInterval: 1.1)
            return .notDetermined
        }
        #expect(state == .notDetermined && asks.withLock { $0 } == 1)
    }

    @Test("Asked for again, the last request is the one that goes on")
    func askedAnew() async {
        var wanted = 3
        let asks = OSAllocatedUnfairLock(initialState: 0)
        let state = await Permissions.answer(
            every: .milliseconds(1),
            while: {
                wanted -= 1
                return wanted > 0
            }
        ) {
            asks.withLock { $0 += 1 }
            return nil
        }
        #expect(state == nil && asks.withLock { $0 } == 3)
    }

    @Test("Screenshots are looked for where Screenshot saves them; a folder macOS doesn't guard leaves the Desktop")
    func captureFolder() {
        let home = "/Users/someone"
        #expect(CaptureFolder.guarding(nil, home: home) == .desktop)
        #expect(CaptureFolder.guarding("~/Downloads/Shots", home: home) == .downloads)
        #expect(CaptureFolder.guarding(home + "/Documents", home: home) == .documents)
        #expect(CaptureFolder.guarding(home + "/Documents-old", home: home) == .desktop)
        #expect(CaptureFolder.guarding(home + "/Library/Caches/Other", home: home) == .desktop)
        #expect(CaptureFolder.downloads.reset == "SystemPolicyDownloadsFolder")
    }
}
