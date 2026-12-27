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
    case announcement, charging, lowBattery, device, call, airDrop, screenRecording, screenSharing, voiceMemo, timer, stopwatch, alarm, focus, level, recognition, shortcut, control

    var key: String {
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
        case .control: Preferences.activityControl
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
            case .control: on(activity.key) && AppControl.isTold
            }
        }
    }
}

/// One activity's turn in the picture, and where it shows: the notch, or the menu bar, as macOS shows
/// its own there.
struct PreviewTurn: Equatable {
    let activity: PreviewActivity
    let inMenuBar: Bool

    /// The turns of a round: those chosen, each where its kind shows, or else all there are, where
    /// they show, and none for a kind that shows nowhere. The notch's come first, so the picture goes over to the menu bar once a round.
    /// Charging has none in the menu bar: how macOS says it there isn't known. Before macOS 27.3 none has.
    static func round(
        of chosen: [PreviewActivity]? = nil, in defaults: UserDefaults = .standard, hasBattery: Bool, hasMenuBar: Bool = LiveActivityPlace.hasMenuBar
    ) -> [PreviewTurn] {
        let inNotch = PreviewActivity.turnedOn(in: defaults, hasBattery: true)
        let place = LiveActivityPlace.current(in: defaults)
        func showsInMenuBar(_ activity: PreviewActivity) -> Bool {
            guard place != .notch else { return false }
            // What's playing shows where its kind does, whether or not a new song's name does.
            guard activity == .announcement else { return !inNotch.contains(activity) }
            return place == .menuBar || defaults.object(forKey: Preferences.liveActivity) as? Bool == false
        }
        let all = (chosen ?? PreviewActivity.allCases.filter { (hasBattery || ![.charging, .lowBattery].contains($0)) && ($0 != .control || AppControl.isTold) })
            .filter { !LiveActivityPlace.hides($0.key, in: defaults) }
        let notch = all.filter { !showsInMenuBar($0) && (chosen != nil || inNotch.contains($0)) }
        var menuBar: [PreviewActivity] = []
        for activity in all.filter({ hasMenuBar && showsInMenuBar($0) }) {
            let shown = activity == .charging ? .lowBattery : activity
            if !menuBar.contains(shown) { menuBar.append(shown) }
        }
        return notch.map { PreviewTurn(activity: $0, inMenuBar: false) } + menuBar.map { PreviewTurn(activity: $0, inMenuBar: true) }
    }
}

extension SettingsPreview {
    /// The picture moves along the screen from the notch to the menu bar's end, and back.
    func turnPicture(toMenuBar shown: Bool) {
        guard showsMenuBar != shown else { return }
        withAnimation(Self.menuBarSlide) { showsMenuBar = shown }
    }

    /// As long as a page takes to slide in, without a bounce.
    private static let menuBarSlide = Animation.spring(response: 0.65, dampingFraction: 1)

    private static let menuBarFade = Animation.easeInOut(duration: 0.25)

    /// Round after round until it's cancelled, starting with the one given, or only those a row
    /// chose. While the notch is open under the pointer, it waits. Nothing here touches anything real.
    func playActivities(song: NowPlaying, startingAt first: PreviewActivity?, only chosen: [PreviewActivity]? = nil) async {
        let hasBattery = BatteryWatch.hasBattery
        var next = chosen == nil ? first : nil
        while !Task.isCancelled {
            let round = PreviewTurn.round(of: chosen, hasBattery: hasBattery)
            if round.isEmpty {
                // Hidden: the notch as it is with nothing to show.
                turnPicture(toMenuBar: false)
                await pause(1)
            }
            let start = next.flatMap { first in round.firstIndex { $0.activity == first } } ?? 0
            next = nil
            for turn in round.dropFirst(start) {
                // Moved or turned off while its turn came; one chosen shows whether it's on or not.
                guard PreviewTurn.round(of: chosen, hasBattery: hasBattery).contains(turn) else { continue }
                turnPicture(toMenuBar: turn.inMenuBar)
                while !turn.inMenuBar, model.state != .closed, !Task.isCancelled { await pause(0.3) }
                guard !Task.isCancelled else { return }
                if turn.inMenuBar { await showInMenuBar(turn.activity) } else { await turns.show(turn.activity, song: song) }
                await pause(restsBetween)
                guard !Task.isCancelled else { return }
            }
        }
    }

    /// Back to what's playing, as the picture rests; in the notch, `atOnce` while it's out of the picture.
    func clearActivities(atOnce: Bool = false) {
        if menuBarActivity != nil { withAnimation(Self.menuBarFade) { menuBarActivity = nil } }
        turns.clear(atOnce: atOnce)
    }

    private var turns: ActivityTurns { ActivityTurns(model: model, rests: restsBetween, holds: showsFor, width: screenShown) }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// As macOS shows it, for a few seconds: it fades in beside what's playing, which is there all
    /// along, or under the menu bar.
    private func showInMenuBar(_ activity: PreviewActivity) async {
        guard activity != .announcement else { return await pause(showsFor) }
        var presses: Task<Void, Never>?
        if activity == .level {
            // The display made brighter a few steps, as its key does.
            let level = LevelActivity.preview
            level.set(LevelShown(kind: .display, value: 6.0 / 16))
            presses = Task {
                for step in 7...10 {
                    try? await Task.sleep(for: .seconds(0.4))
                    guard !Task.isCancelled else { return }
                    level.set(level.shown.changed(to: .display, value: Double(step) / 16, showing: true))
                }
            }
        }
        withAnimation(Self.menuBarFade) { menuBarActivity = activity }
        await pause(showsFor)
        presses?.cancel()
        guard !Task.isCancelled else { return }
        withAnimation(Self.menuBarFade) { menuBarActivity = nil }
    }

}

/// Live Activities made up on a notch, one at a time: on the picture's in Settings, and on the real one in
/// the welcome tour (see `TourRound`). Nothing here touches anything real.
@MainActor
struct ActivityTurns {
    let model: NotchModel
    /// How long the notch rests between one and the next, and how long what stays by itself on screen,
    /// like a timer, shows.
    var rests = 1.6
    var holds = 4.0
    /// How much of the screen's width there is for it.
    var width = CGFloat.infinity
    /// The Focus turned on, or Work.
    var focus: NotchAlert?
    /// The one that shows stays past its time, unless it's only announced.
    var isHeld: () -> Bool = { false }
    /// The one that shows was ended with its own button.
    var isEnded: () -> Bool = { false }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// None of them, whichever shows; but for `alert`, an announcement that isn't made up.
    func clear(atOnce: Bool = false, alert: Bool = true) {
        let model = model
        guard
            alert && model.alert != nil || model.pop || model.airdrop != nil
                || model.timer != nil || model.stopwatch != nil || model.screenRecording != nil || model.screenSharing != nil || model.voiceMemo != nil
                || model.call != nil || model.recognition != nil || model.alarm != nil || model.shortcut != nil || model.control != nil
        else { return }
        model.changeActivityPresentation(animation: atOnce ? nil : IslandMotion.fold) {
            if alert { model.alert = nil }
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
            model.control = nil
        }
    }

    static func call(since start: Date) -> CallShown { CallShown(name: "Alex Morgan", over: "Phone", app: CallAudio.phone, phase: .connected(since: start), canEnd: true) }
    static var airDrop: AirDropShown { AirDropShown(id: "preview", sender: "iPhone", preview: ActivityBench.photo(), fraction: sent(after: 0)) }
    /// How much of something large has come: ever more, but never all of it.
    static func sent(after seconds: Double) -> Double { min(1 - exp(-(max(seconds, 0) + 4) / 20), 0.98) }
    /// Part of the way through, as its ring says.
    static var shortcut: ShortcutShown {
        var run = ShortcutRun.fixture()
        run.progress = 0.4
        return ShortcutShown(run: run)
    }

    /// The sound turned up a few steps, as its key does.
    static func turnUpSound() -> Task<Void, Never> {
        let level = LevelActivity.preview
        level.set(LevelShown(kind: .volume, value: 6.0 / 16))
        return Task {
            for step in soundSteps.steps {
                try? await Task.sleep(for: .seconds(soundSteps.every))
                guard !Task.isCancelled else { return }
                level.set(level.shown.changed(to: .volume, value: Double(step) / 16, showing: true))
            }
        }
    }

    /// Which sixteenths it's turned up to, and how long after one another.
    static let soundSteps = (steps: 7...10, every: 0.4)

    /// `start` is when a call, a timer or a recording began, for one that goes on from the menu bar.
    func show(_ activity: PreviewActivity, song: NowPlaying, since start: Date = .now) async {
        switch activity {
        case .focus:
            await say(focus ?? ActivityBench.focus())
        case .control:
            await hold(\.control, AppControl.example)
        case .level:
            let presses = Self.turnUpSound()
            await say(NotchAlert(kind: .level, content: .level, spoken: LevelActivity.preview.shown.spoken, seconds: 2.8))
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
            await hold(\.call, Self.call(since: start))
        case .airDrop:
            let coming = Task { [model] in
                while !Task.isCancelled {
                    model.airdrop?.fraction = Self.sent(after: Date.now.timeIntervalSince(start))
                    try? await Task.sleep(for: .seconds(0.15))
                }
            }
            await hold(\.airdrop, Self.airDrop)
            coming.cancel()
        case .timer:
            let timer = NotchTimer.State.running(until: start + 300, total: 300)
            model.timerWing = SystemActivityView.wing(for: .timer(timer), restingHeight: model.closedSize.height)
            await hold(\.timer, timer)
        case .stopwatch:
            let stopwatch = Stopwatch.running(since: start)
            model.timerWing = SystemActivityView.wing(for: .stopwatch(stopwatch), restingHeight: model.closedSize.height)
            await hold(\.stopwatch, stopwatch)
        case .screenRecording:
            await hold(\.screenRecording, ScreenRecording.recording(since: start))
        case .screenSharing:
            await hold(\.screenSharing, ActivityBench.sharingFixture)
        case .shortcut:
            await hold(\.shortcut, Self.shortcut)
        case .recognition:
            // Its bars move with the song itself, as they do with what it hears.
            let levels = MusicRecognitionActivity.shared.levels, wasMadeUp = levels.madeUp
            let hears = levels.hear(PicturedSound(sound: song.sound, start: Date.now.timeIntervalSinceReferenceDate - 20))
            model.recognitionIdentity = UUID()
            await hold(\.recognition, MusicRecognitionActivity.State.recognizing)
            if hears { levels.stopHearing(madeUp: wasMadeUp) }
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
            await hold(\.voiceMemo, VoiceMemo.recording(since: start))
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
            await pause(rests)
            guard !Task.isCancelled else { return }
        }
        let room = (width - model.closedSize.width) / 2 - 12
        let wing = LiveActivityView.popWing(title: song.title, artist: song.artist, restingHeight: model.closedSize.height)
        model.changeActivityPresentation {
            model.popWing = min(wing, room)
            model.pop = true
        }
        await pause(3.5)
        guard !Task.isCancelled else { return }
        model.changeActivityPresentation(animation: IslandMotion.fold) { model.pop = false }
        while isHeld(), !Task.isCancelled { await pause(0.3) }
        if !wasShown { await pause(rests) }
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
        var left = alert.stays ? holds : alert.seconds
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
        let model = model, end = Date.now + holds
        model.changeActivityPresentation { model[keyPath: activity] = value }
        while .now < end || model.state != .closed || isHeld(), !isEnded(), !Task.isCancelled {
            let left = end.timeIntervalSinceNow
            await pause(left > 0 ? min(left, 0.1) : 0.1)
        }
        guard !Task.isCancelled else { return }
        model.changeActivityPresentation(animation: IslandMotion.fold) { model[keyPath: activity] = nil }
    }
}
