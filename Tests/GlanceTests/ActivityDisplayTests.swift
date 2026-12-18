//
//  ActivityDisplayTests.swift
//  GlanceTests
//
//  Created by Gaty on 15/12/2026.
//

import AppKit
import Combine
import Foundation
import Testing

@testable import Glance

/// With several displays, what comes and goes shows on the one in focus as it comes, and stays there;
/// what goes on for long shows on every one (the user, 2026-12-15).
@MainActor
@Suite("Which display's notch shows an activity", .serialized)
struct ActivityDisplayTests {
    /// The display in focus, changed as a test goes.
    private final class Focus {
        var display: String?
        init(_ display: String?) { self.display = display }
    }

    /// What each display's notch is told to show.
    @MainActor
    private final class Shown {
        var alerts: [String: NotchAlert?] = [:]
        /// How many times each was told, its first time included.
        var times: [String: Int] = [:]
        private var watches: [AnyCancellable] = []

        init(_ activities: Activities, on displays: [String]) {
            for display in displays {
                watches.append(
                    activities.alert(on: display).sink { [unowned self] alert in
                        alerts[display] = .some(alert)
                        times[display, default: 0] += 1
                    })
            }
        }

        func kind(on display: String) -> NotchAlert.Kind? { (alerts[display] ?? nil)?.kind }
    }

    private func alert(_ kind: NotchAlert.Kind, stays: Bool = false) -> NotchAlert {
        NotchAlert(kind: kind, content: .status(symbol: "bolt.fill", tint: .green, text: "Title"), spoken: "Title", stays: stays)
    }

    private let level = NotchAlert(kind: .level, content: .level, spoken: "Sound, 50%", seconds: 0.1)

    @Test("The display in focus, or the first whose notch is in sight where that one's isn't")
    func chosen() {
        let both = ["main", "other"]
        #expect(ActivityDisplay.choose(focused: "main", among: both) { _ in true } == "main")
        #expect(ActivityDisplay.choose(focused: "other", among: both) { _ in true } == "other")
        // Its notch off, or not known.
        #expect(ActivityDisplay.choose(focused: "third", among: both) { _ in true } == "main")
        #expect(ActivityDisplay.choose(focused: nil, among: both) { _ in true } == "main")
        // A full-screen app hides it there.
        #expect(ActivityDisplay.choose(focused: "main", among: both) { $0 != "main" } == "other")
        // Hidden on both, as with the screen locked: where it would be.
        #expect(ActivityDisplay.choose(focused: "other", among: both) { _ in false } == "other")
        #expect(ActivityDisplay.choose(focused: "main", among: []) { _ in true } == nil)
    }

    @Test("What's announced shows on the display in focus only, and stays there as the focus moves")
    func staysPut() {
        let focus = Focus("main")
        let activities = Activities { focus.display }
        let shown = Shown(activities, on: ["main", "other"])
        activities.post(alert(.device))
        #expect(shown.kind(on: "main") == .device)
        #expect(shown.kind(on: "other") == nil)
        focus.display = "other"
        #expect(shown.kind(on: "main") == .device)
        #expect(shown.kind(on: "other") == nil)
        activities.dismiss(.device)
        // The next one goes where the focus is now.
        activities.post(alert(.charging))
        #expect(shown.kind(on: "main") == nil)
        #expect(shown.kind(on: "other") == .charging)
        activities.dismiss(.charging)
    }

    @Test("A timer that's done and an alarm ringing show on every display; everything else on one")
    func everywhere() {
        let kinds: [NotchAlert.Kind] = [
            .charging, .lowBattery, .device, .deviceBattery, .caseBattery, .timerDone, .incomingCall, .focus, .alarm, .level,
        ]
        #expect(kinds.filter(\.showsEverywhere) == [.timerDone, .alarm])
        let activities = Activities { "main" }
        let shown = Shown(activities, on: ["main", "other"])
        activities.post(alert(.timerDone, stays: true))
        #expect(shown.kind(on: "main") == .timerDone)
        #expect(shown.kind(on: "other") == .timerDone)
        activities.dismiss(.timerDone)
        #expect(shown.kind(on: "other") == nil)
    }

    @Test("A level changed on one display leaves what another shows as it is, and takes its place only on its own")
    func levelElsewhere() async throws {
        let focus = Focus("main")
        let activities = Activities { focus.display }
        let shown = Shown(activities, on: ["main", "other"])
        activities.post(alert(.incomingCall, stays: true))
        focus.display = "other"
        let times = shown.times["main"]
        activities.level(level)
        #expect(shown.kind(on: "main") == .incomingCall)
        #expect(shown.kind(on: "other") == .level)
        // Once it goes the call is still there, never having left.
        try await settle { activities.alert?.kind == .incomingCall }
        #expect(shown.kind(on: "main") == .incomingCall)
        #expect(shown.kind(on: "other") == nil)
        #expect(shown.times["main"] == times)

        // On the same display, it takes its place and gives it back.
        focus.display = "main"
        activities.level(level)
        #expect(shown.kind(on: "main") == .level)
        #expect(shown.kind(on: "other") == nil)
        // It comes back where it was, whatever display is in focus by then.
        focus.display = "other"
        try await settle { activities.alert?.kind == .incomingCall }
        #expect(shown.kind(on: "main") == .incomingCall)
        #expect(shown.kind(on: "other") == nil)
        activities.dismiss(.incomingCall)
    }

    /// The user, 2026-12-18: changed on one display, then on another, it stayed on the first.
    @Test("A level changed again from another display goes there, and what it took the place of comes back")
    func levelFollows() async throws {
        let focus = Focus("main")
        let activities = Activities { focus.display }
        let shown = Shown(activities, on: ["main", "other"])
        activities.level(level)
        #expect(shown.kind(on: "main") == .level)
        focus.display = "other"
        activities.level(level)
        #expect(shown.kind(on: "main") == nil)
        #expect(shown.kind(on: "other") == .level)
        try await settle { activities.alert == nil }
    }

    @Test("A level moved to another display gives back what it took the place of on the one it left")
    func levelFollowsOverCall() async throws {
        let focus = Focus("main")
        let activities = Activities { focus.display }
        let shown = Shown(activities, on: ["main", "other"])
        activities.post(alert(.incomingCall, stays: true))
        activities.level(level)
        #expect(shown.kind(on: "main") == .level)
        #expect(shown.kind(on: "other") == nil)
        focus.display = "other"
        activities.level(level)
        #expect(shown.kind(on: "main") == .incomingCall)
        #expect(shown.kind(on: "other") == .level)
        // Changed again where it is, it stays.
        activities.level(level)
        #expect(shown.kind(on: "other") == .level)
        try await settle { activities.alert?.kind == .incomingCall }
        #expect(shown.kind(on: "main") == .incomingCall)
        #expect(shown.kind(on: "other") == nil)
        activities.dismiss(.incomingCall)
    }

    @Test("A call answered or swiped away while a level shows elsewhere goes at once")
    func dismissedMeanwhile() {
        let focus = Focus("main")
        let activities = Activities { focus.display }
        let shown = Shown(activities, on: ["main", "other"])
        activities.post(alert(.incomingCall, stays: true))
        focus.display = "other"
        activities.level(level)
        activities.dismiss(.incomingCall)
        #expect(shown.kind(on: "main") == nil)
        #expect(shown.kind(on: "other") == .level)
        #expect(activities.waiting.isEmpty)
    }

    @Test("What shows on a display that's unplugged goes to the one in focus")
    func unplugged() {
        let focus = Focus("other")
        let activities = Activities { focus.display }
        let shown = Shown(activities, on: ["main", "other"])
        activities.post(alert(.incomingCall, stays: true))
        #expect(shown.kind(on: "other") == .incomingCall)
        activities.displaysChanged(to: ["main", "other"])
        #expect(shown.kind(on: "other") == .incomingCall)
        focus.display = "main"
        activities.displaysChanged(to: ["main"])
        #expect(shown.kind(on: "main") == .incomingCall)
        activities.dismiss(.incomingCall)
    }

    @Test("What's next in line counts only where it would show")
    func nextInLine() {
        let focus = Focus("main")
        let activities = Activities { focus.display }
        #expect(!activities.nextShows(on: "main"))
        activities.post(alert(.device, stays: true))
        activities.post(alert(.charging))
        focus.display = "other"
        #expect(!activities.nextShows(on: "main"))
        #expect(activities.nextShows(on: "other"))
        activities.post(alert(.timerDone))
        activities.dismiss(.charging)
        #expect(activities.nextShows(on: "main") && activities.nextShows(on: "other"))
        activities.dismiss(.timerDone)
        activities.dismiss(.device)
    }

    @Test("A transfer, a run or a search keeps its display until it's over; the next one is placed again")
    func passing() {
        let focus = Focus("main")
        let place = ActivityDisplay()
        place.focused = { focus.display }
        place.notches.send(["main", "other"])
        #expect(place.shows(.airdrop, "first", on: "main") && !place.shows(.airdrop, "first", on: "other"))
        focus.display = "other"
        #expect(place.shows(.airdrop, "first", on: "main") && !place.shows(.airdrop, "first", on: "other"))
        // Each kind has its own place.
        #expect(place.shows(.shortcut, "run", on: "other") && !place.shows(.shortcut, "run", on: "main"))
        // The next file.
        #expect(place.shows(.airdrop, "second", on: "other") && !place.shows(.airdrop, "second", on: "main"))
        // Its display unplugged, or its notch turned off.
        place.notches.send(["main"])
        #expect(place.shows(.airdrop, "second", on: "main"))
        // Over, and another of the same kind.
        place.notches.send(["main", "other"])
        #expect(place.shows(.recognition, on: "other"))
        focus.display = "main"
        #expect(place.shows(.recognition, on: "other"))
        place.ended(.recognition)
        #expect(place.shows(.recognition, on: "main"))
    }

    @Test("A window is on the display most of it covers")
    func frontWindow() {
        // As this desk's: the main display, and a smaller one to its left, a little higher.
        let screens = [CGRect(x: 0, y: 0, width: 2304, height: 1296), CGRect(x: -1512, y: -144, width: 1512, height: 982)]
        #expect(NotchSpace.mostCovered(by: CGRect(x: 100, y: 100, width: 800, height: 600), of: screens) == 0)
        #expect(NotchSpace.mostCovered(by: CGRect(x: -1400, y: 600, width: 800, height: 600), of: screens) == 1)
        // Across both, more of it on the left.
        #expect(NotchSpace.mostCovered(by: CGRect(x: -600, y: 600, width: 800, height: 400), of: screens) == 1)
        #expect(NotchSpace.mostCovered(by: CGRect(x: 9000, y: 9000, width: 10, height: 10), of: screens) == nil)
        #expect(NotchSpace.mostCovered(by: .zero, of: []) == nil)
    }

    @Test("WindowServer's display in focus is one of the Mac's, by the same identifier")
    func systemDisplay() throws {
        let focused = try #require(NotchSpace.focusedDisplay())
        #expect(NSScreen.screens.map(\.notchID).contains(focused))
    }

    @Test("A notch is told only of what's its display's: a file, a search, a call ringing, a recording's result")
    func notch() async throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let here = screen.notchID, place = ActivityDisplay.shared
        let focus = Focus("elsewhere")
        let before = (place.focused, place.inSight, place.notches.value)
        place.focused = { focus.display }
        place.inSight = { _ in true }
        place.notches.send([here, "elsewhere"])
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        let model = controller.model
        defer {
            AirDropWatch.shared.bench(nil)
            CallWatch.shared.bench(nil)
            ScreenRecordingWatch.shared.bench(nil)
            controller.tearDown()
            (place.focused, place.inSight) = (before.0, before.1)
            place.notches.send(before.2)
        }
        func file(_ id: String, _ fraction: Double) -> AirDropShown { AirDropShown(id: id, sender: "iPhone", preview: nil, fraction: fraction) }
        func told(_ show: () -> Void) async {
            show()
            // What fades or folds first is taken away a moment later.
            try? await Task.sleep(for: .seconds(1))
        }

        await told { AirDropWatch.shared.bench(file("a", 0.2)) }
        #expect(model.airdrop == nil)
        focus.display = here
        await told { AirDropWatch.shared.bench(file("a", 0.6)) }
        #expect(model.airdrop == nil, "It moved with the focus")
        await told { AirDropWatch.shared.bench(file("b", 0.1)) }
        #expect(model.airdrop?.id == "b")
        focus.display = "elsewhere"
        await told { AirDropWatch.shared.bench(file("b", 0.9)) }
        #expect(model.airdrop?.fraction == 0.9)
        await told { AirDropWatch.shared.bench(nil) }
        #expect(model.airdrop == nil)

        // Ringing elsewhere, nothing shows here; answered, it's on every display.
        let ringing = CallShown(name: "Ana", over: "FaceTime", app: nil, phase: .ringing)
        await told { CallWatch.shared.bench(ringing) }
        #expect(model.call == nil && model.alert == nil)
        var placed = ringing
        placed.phase = .calling
        await told { CallWatch.shared.bench(placed) }
        #expect(model.call == placed)
        await told { CallWatch.shared.bench(nil) }

        // The screen recorded shows on every display, and where it was saved only on the one in focus.
        await told { ScreenRecordingWatch.shared.bench(.recording(since: .now)) }
        #expect(model.screenRecording != nil)
        await told { ScreenRecordingWatch.shared.bench(.notSaved(length: 12)) }
        #expect(model.screenRecording == nil)
    }
}
