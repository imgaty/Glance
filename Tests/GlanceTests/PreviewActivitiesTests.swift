//
//  PreviewActivitiesTests.swift
//  GlanceTests
//
//  Created by Gaty on 04/11/2026.
//

import Foundation
import Testing

@testable import Glance

/// What the picture on the Live Activities page shows: only what's turned on there.
@Suite("Live Activities page's picture")
struct PreviewActivitiesTests {
    private func defaults(_ values: [String: Bool] = [:]) -> UserDefaults {
        let defaults = UserDefaults(suiteName: "PreviewActivitiesTests-\(UUID().uuidString)")!
        values.forEach { defaults.set($1, forKey: $0) }
        return defaults
    }

    @Test("Everything shows at first, in the order of the page's switches")
    func everything() {
        #expect(
            PreviewActivity.turnedOn(in: defaults(), hasBattery: true) == [
                .announcement, .charging, .lowBattery, .device, .call, .airDrop, .screenRecording, .screenSharing, .voiceMemo, .timer, .stopwatch, .alarm, .focus, .level, .recognition, .shortcut, .control,
            ])
    }

    @Test("Something turned off doesn't show")
    func turnedOff() {
        let shown = PreviewActivity.turnedOn(
            in: defaults([Preferences.activityDevices: false, Preferences.activityStopwatch: false]), hasBattery: true)
        #expect(shown == [.announcement, .charging, .lowBattery, .call, .airDrop, .screenRecording, .screenSharing, .voiceMemo, .timer, .alarm, .focus, .level, .recognition, .shortcut, .control])
    }

    @Test("The Shortcuts preference excludes only its own inert preview")
    func shortcutsDisabled() {
        let shown = PreviewActivity.turnedOn(in: defaults([Preferences.activityShortcuts: false]), hasBattery: true)
        #expect(!shown.contains(.shortcut))
        #expect(shown.contains(.recognition))
        #expect(shown.contains(.alarm))
    }

    @Test("A new song's name shows only with the cover and waveform on")
    func announcement() {
        let shown = PreviewActivity.turnedOn(in: defaults([Preferences.liveActivity: false]), hasBattery: true)
        #expect(!shown.contains(.announcement))
    }

    @Test("Each switch on the page shows its own activity as it's turned on, including Calls")
    @MainActor
    func switches() {
        #expect(ActivitiesPage.previews.compactMap(\.shows) == PreviewActivity.allCases)
        #expect(ActivitiesPage.previews.first { $0.key == Preferences.activityCalls }.map { $0.shows == .call } == true)
    }

    @Test("What's made up is as a real one: a call can be ended, a shortcut is part of the way, and an AirDrop goes on")
    @MainActor func asReal() async throws {
        #expect(ActivityTurns.call(since: .now).canEnd)
        #expect(ActivityTurns.shortcut.run.progress.map { (0.1..<0.9).contains($0) } == true)
        let sent = (0..<60).map { ActivityTurns.sent(after: Double($0 * $0)) }
        #expect(sent == sent.sorted() && sent.allSatisfy { (0.1..<1).contains($0) })
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .current, hasCamera: true)
        let comes = Task { await ActivityTurns(model: model, holds: 30).show(.airDrop, song: .demo(.tour, looksUpSong: false)) }
        defer { comes.cancel() }
        try await settle("No AirDrop") { model.airdrop != nil }
        let first = try #require(model.airdrop).fraction
        try await settle("It stands still") { model.airdrop.map { $0.fraction > first } == true }
    }

    @Test("The battery's show only on a Mac with one")
    func battery() {
        let shown = PreviewActivity.turnedOn(in: defaults(), hasBattery: false)
        #expect(shown == [.announcement, .device, .call, .airDrop, .screenRecording, .screenSharing, .voiceMemo, .timer, .stopwatch, .alarm, .focus, .level, .recognition, .shortcut, .control])
    }
}
