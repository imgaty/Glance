//
//  PreviewActivities.swift
//  Glance
//
//  Created by Gaty on 04/11/2026.
//

import AppKit
import SwiftUI

/// What the picture on the Live Activities page shows besides what's playing, in the order of the
/// page's switches: each turned on there, made up, one after another.
enum PreviewActivity: CaseIterable {
    case announcement, charging, lowBattery, device, call, airDrop, screenRecording, screenSharing, voiceMemo, timer, stopwatch, alarm, focus, level, recognition, shortcut

    private var key: String {
        switch self {
        case .announcement: Preferences.musicTrackPop
        case .charging: Preferences.activityCharging
        case .lowBattery: Preferences.activityLowBattery
        case .device: Preferences.activityDevices
        case .call: Preferences.activityCalls
        case .airDrop: Preferences.activityAirDrop
        case .timer: Preferences.activityClockTimers
        case .stopwatch: Preferences.activityStopwatch
        case .screenRecording: Preferences.activityScreenRecording
        case .screenSharing: Preferences.activityScreenSharing
        case .voiceMemo: Preferences.activityVoiceMemos
        case .alarm: Preferences.activityAlarms
        case .focus: Preferences.activityFocus
        case .level: Preferences.activityLevels
        case .recognition: Preferences.activityRecognition
        case .shortcut: Preferences.activityShortcuts
        }
    }

    /// Those to show now: what's turned on, a new song's name only with the cover and waveform, and
    /// the battery's only on a Mac with one.
    static func turnedOn(in defaults: UserDefaults = .standard, hasBattery: Bool) -> [PreviewActivity] {
        // In the menu bar, what macOS shows there itself isn't in the notch's picture.
        func on(_ key: String) -> Bool { (defaults.object(forKey: key) as? Bool ?? true) && LiveActivityPlace.allows(key, in: defaults) }
        return allCases.filter { activity in
            switch activity {
            case .announcement: on(activity.key) && on(Preferences.liveActivity)
            case .charging, .lowBattery: on(activity.key) && hasBattery
            case .device, .call, .airDrop, .timer, .stopwatch, .screenRecording, .screenSharing, .voiceMemo, .alarm, .focus, .level, .recognition, .shortcut: on(activity.key)
            }
        }
    }
}

extension SettingsPreview {
    /// How long the picture rests between one and the next.
    private static let between = 1.6
    /// How long what stays by itself on screen, like a timer, shows here.
    private static let held = 4.0

    /// Round after round until it's cancelled, starting with the one given, or only those a row
    /// chose. While the notch is open under the pointer, it waits. Nothing here touches anything real.
    func playActivities(song: NowPlaying, startingAt first: PreviewActivity?, only chosen: [PreviewActivity]? = nil) async {
        let hasBattery = BatteryWatch.hasBattery
        var next = chosen == nil ? first : nil
        while !Task.isCancelled {
            let round = chosen ?? PreviewActivity.turnedOn(hasBattery: hasBattery)
            if round.isEmpty { await pause(1) }
            let start = next.flatMap(round.firstIndex(of:)) ?? 0
            next = nil
            for activity in round.dropFirst(start) {
                while model.state != .closed, !Task.isCancelled { await pause(0.3) }
                guard !Task.isCancelled else { return }
                // Turned off while its turn came; one chosen shows whether it's on or not.
                guard chosen != nil || PreviewActivity.turnedOn(hasBattery: hasBattery).contains(activity) else { continue }
                await show(activity, song: song)
                await pause(Self.between)
                guard !Task.isCancelled else { return }
            }
        }
    }

    /// Back to what's playing, as the picture rests.
    func clearActivities() {
        let model = model
        guard
            model.alert != nil || model.pop || model.airdrop != nil
                || model.timer != nil || model.stopwatch != nil || model.screenRecording != nil || model.screenSharing != nil || model.voiceMemo != nil
                || model.call != nil || model.recognition != nil || model.alarm != nil || model.shortcut != nil
        else { return }
        model.changeActivityPresentation(animation: IslandMotion.fold) {
            model.alert = nil
            model.pop = false
            model.airdrop = nil
            model.call = nil
            model.timer = nil
            model.stopwatch = nil
            model.screenRecording = nil
            model.screenSharing = nil
            model.voiceMemo = nil
            model.alarm = nil
            model.recognition = nil
            model.recognitionIdentity = nil
            model.shortcut = nil
        }
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private func show(_ activity: PreviewActivity, song: NowPlaying) async {
        switch activity {
        case .focus:
            await say(ActivityBench.focus())
        case .level:
            // The sound turned up a few steps, as its key does.
            let level = LevelActivity.preview
            level.set(LevelShown(kind: .volume, value: 6.0 / 16))
            let presses = Task {
                for step in 7...10 {
                    try? await Task.sleep(for: .seconds(0.4))
                    guard !Task.isCancelled else { return }
                    level.set(level.shown.changed(to: .volume, value: Double(step) / 16, showing: true))
                }
            }
            await say(NotchAlert(kind: .level, content: .level, spoken: level.shown.spoken, seconds: 2.8))
            presses.cancel()
        case .announcement:
            await announce(song)
        case .charging:
            let level = BatteryLevel(percent: 64, charging: true)
            await say(NotchAlert(kind: .charging, content: .battery(title: String(localized: "Charging"), level: level), spoken: String(localized: "Charging, 64 percent")))
        case .lowBattery:
            await say(BatteryWatch.lowBattery(BatteryWatch.Reading(percent: 20, onPower: false, charging: false)))
        case .device:
            _ = await DeviceTurn.prepare(.airpodsPro2)
            guard !Task.isCancelled else { return }
            await say(DeviceWatch.alert(name: "AirPods Pro", model: .airpodsPro2, battery: 88))
        case .call:
            await hold(\.call, CallShown(name: "Alex Morgan", over: "Phone", app: CallAudio.phone, phase: .connected(since: .now)))
        case .airDrop:
            await hold(\.airdrop, AirDropShown(id: "preview", sender: "iPhone", preview: ActivityBench.photo(), fraction: 0.35))
        case .timer:
            let timer = NotchTimer.State.running(until: .now + 300, total: 300)
            model.timerWing = SystemActivityView.wing(for: .timer(timer), restingHeight: model.closedSize.height)
            await hold(\.timer, timer)
        case .stopwatch:
            let stopwatch = Stopwatch.running(since: .now)
            model.timerWing = SystemActivityView.wing(for: .stopwatch(stopwatch), restingHeight: model.closedSize.height)
            await hold(\.stopwatch, stopwatch)
        case .screenRecording:
            await hold(\.screenRecording, ScreenRecording.recording(since: .now))
        case .screenSharing:
            await hold(\.screenSharing, ActivityBench.sharingFixture)
        case .shortcut:
            await hold(\.shortcut, ShortcutShown(run: .fixture()))
        case .recognition:
            model.recognitionIdentity = UUID()
            await hold(\.recognition, MusicRecognitionActivity.State.recognizing)
        case .alarm:
            // Ringing, as it comes in: the tall alert over everything, as the iPhone's Clock shows it.
            let alarm = ActivityBench.alarmFixture()
            model.alarm = alarm
            await say(NotchAlert(kind: .alarm, content: .alarm(title: alarm.alarm.title), spoken: alarm.spoken, stays: true))
            model.alarm = nil
        case .voiceMemo:
            // Its sound made up, unless a real one is being recorded.
            let madeUp = VoiceMemoWatch.shared.memo == nil
            if madeUp {
                RecordingLevels.shared.madeUp = true
                RecordingLevels.shared.start()
            }
            await hold(\.voiceMemo, VoiceMemo.recording(since: .now))
            if madeUp, VoiceMemoWatch.shared.memo == nil { RecordingLevels.shared.stop() }
        }
    }

    /// A new song's name, in the wings widened for it, no wider than the picture: a longer title or
    /// artist scrolls, as it does on screen. Its row chosen with Now Playing turned off, what's playing
    /// comes in first, as any chosen row shows whether it's on or not, and goes again after.
    private func announce(_ song: NowPlaying) async {
        let model = model
        let wasShown = model.activity
        defer { if !wasShown { model.changeActivityPresentation(animation: IslandMotion.fold) { model.activity = false } } }
        if !wasShown {
            model.changeActivityPresentation { model.activity = true }
            await pause(Self.between)
            guard !Task.isCancelled else { return }
        }
        let room = (PreviewHeader.width / NotchPreview.scale(for: PreviewHeader.width, model: model) - model.closedSize.width) / 2 - 12
        let wing = LiveActivityView.popWing(title: song.title, artist: song.artist, restingHeight: model.closedSize.height)
        model.changeActivityPresentation {
            model.popWing = min(wing, room)
            model.pop = true
        }
        await pause(3.5)
        guard !Task.isCancelled else { return }
        model.changeActivityPresentation(animation: IslandMotion.fold) { model.pop = false }
        if !wasShown { await pause(Self.between) }
    }

    /// Something the Mac announces, as the notch says it: what's beside the camera folds first, and
    /// opens again after. One with an extended view extends clicked, or with the pointer resting on
    /// it, and stays as long again, as on screen.
    private func say(_ alert: NotchAlert) async {
        let model = model
        let wing = SystemActivityView.wing(for: alert, restingHeight: model.closedSize.height, closedWidth: model.closedSize.width)
        let extended = NotchController.extendedWing(for: alert, closed: model.closedSize)
        model.changeActivityPresentation {
            model.alertWing = wing
            model.alert = alert
            if let extended { model.alertExtendedWing = extended } else { model.alertExtended = false }
        }
        var left = alert.stays ? Self.held : alert.seconds
        var wasExtended = false, wasLeft = false
        while left > 0, !Task.isCancelled {
            await pause(0.1)
            left -= 0.1
            // Left by the pointer, it stays extended a while, then shows beside the camera again.
            let isLeft = model.alertExtended && model.state == .closed
            if isLeft, !wasLeft {
                left = NotchController.lingers + NotchController.compactAgain
            } else if model.alertExtended, !wasExtended || (wasLeft && !isLeft) {
                left = alert.seconds
            }
            (wasExtended, wasLeft) = (model.alertExtended, isLeft)
        }
        guard !Task.isCancelled else { return }
        model.changeActivityPresentation(animation: IslandMotion.fold) {
            model.alert = nil
            model.alertExtended = false
        }
    }

    /// An activity that stays on screen, here for a few seconds.
    private func hold<Value>(_ activity: ReferenceWritableKeyPath<NotchModel, Value?>, _ value: Value) async {
        let model = model
        model.changeActivityPresentation { model[keyPath: activity] = value }
        await pause(Self.held)
        while model.state != .closed, !Task.isCancelled { await pause(0.3) }
        guard !Task.isCancelled else { return }
        model.changeActivityPresentation(animation: IslandMotion.fold) { model[keyPath: activity] = nil }
    }
}
