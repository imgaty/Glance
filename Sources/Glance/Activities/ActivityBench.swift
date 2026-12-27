//
//  ActivityBench.swift
//  Glance
//
//  Created by Gaty on 31/10/2026.
//

import AppKit
import os
import SwiftUI

/// One live activity alone on the notch, to try it, or two together, the most the notch shows: a
/// build made from source, started with `--bench airdrop` or `--bench airdrop+timer`, shows them
/// made up, round after round, and nothing else. Everything
/// else is off for as long as it runs, in a domain that's never saved, so Settings stay as they are;
/// the notch opens only to the activity's own view, never to the player; and its buttons only
/// change what's made up, so nothing real is pressed. A number after its name is how long each round
/// lasts, in seconds. Opened again without it, Glance is as it was.
@MainActor
final class ActivityBench {
    static let shared = ActivityBench()
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "bench")

    enum Scene: String, CaseIterable {
        case focus
        /// Made-up presses of the sound and brightness keys, nothing real changed.
        case levels
        /// The made-up song, the player opened from it and closed again and again, as a click would.
        case musicOpened
        /// The made-up song with its background, the player opened and turned to the tray and back
        /// again and again, as a swipe turns it.
        case musicPaging
        /// The player open, the Sound slider swept up and down as a drag moves it, timing how long the
        /// notch takes to keep up. Only ever the made-up player's volume: no app's is changed.
        case volumeSweep
        /// The player open, its Sound slider changing a made-up player that takes its volume as
        /// slowly as Music does, for a drag to be tried and timed with nothing real changed.
        case volumeSlider
        /// The made-up song's lyrics with a pause in the singing between two verses, for its dots and
        /// the lines moving on; Show Lyrics is pressed in the player.
        case lyrics
        case music, airdrop, airdropSend, airdropAsk, timer, stopwatch, call, charging, lowBattery, headphones, deviceBattery, caseBattery
        /// A call in one state, held for the round: coming in, swiped away while it rings, going out,
        /// going on, with someone whose name is too long and for over an hour, with a number, in an app
        /// that says nothing about it, and with nothing read from macOS's popup.
        case callRinging, callSwiped, callOutgoing, callOngoing, callLong, callNumber, callOtherApp, callUnread
        /// A call through the iPhone as macOS 27.3 shows it, read off a stand-in for its banner and
        /// followed through the lines Control Center writes in the log: ringing, answered, over.
        case callBanner
        /// A call placed on the Mac, followed through the lines the call service and Control Center
        /// write in the log: dialled to a made-up contact, answered, over.
        case callPlaced
        /// The screen recorded: counting down, recording until it's stopped, saved; and each state held
        /// for the round.
        case screenRecording, screenCountdown, screenSaving, screenSaved
        /// Stopped with the tray keeping recordings, so straight into it; and never saved, its
        /// thumbnail dragged away, each held for the round.
        case screenSavedToTray, screenNotSaved
        /// The screen shared by another app, until it's stopped, and by two at once.
        case screenSharing, screenSharingTwo
        /// A voice memo recorded until it's stopped, and one paused.
        case voiceMemo, voiceMemoPaused
        case alarm, alarmNoSnooze, alarmUnavailable, alarmPending, alarmFailed
        /// Local invocation snapshots only; these scenarios never execute a user shortcut.
        case shortcut, shortcutStarting, shortcutStopping, shortcutStopDelayed, shortcutComplete, shortcutStopped, shortcutEndedAfterStop, shortcutFailed, shortcutConcurrent
        /// The apps in control of the Mac.
        case control
        case recognition, recognitionFound, recognitionFoundOpen, recognitionPermission, recognitionMatch, recognitionNoMatch, recognitionDenied, recognitionRestricted, recognitionOffline, recognitionFailed, recognitionCancelled
        /// AirDrop alone, nothing made up: for real files, coming in or going out.
        case airdropReal
        /// Low Battery made up, its button the real one: it changes the Mac's Low Power Mode.
        case lowBatteryReal

        var playsMusic: Bool { self == .music || self == .musicOpened || self == .musicPaging || self == .volumeSweep || self == .volumeSlider || self == .lyrics }

        /// Said for a moment, with no view of its own to open to.
        var announces: Bool { [.charging, .lowBattery, .lowBatteryReal, .headphones, .deviceBattery, .caseBattery, .focus, .levels].contains(self) }

        /// How the menu names it, in English, as the menu is only in builds made from source.
        var title: String {
            switch self {
            case .focus: "Focus Change"
            case .control: "App Control"
            case .levels: "Volume and Brightness"
            case .music: "Music"
            case .musicOpened: "Music, Opened and Closed"
            case .musicPaging: "Music, Player and Tray"
            case .volumeSweep: "Sound Slider, Swept"
            case .volumeSlider: "Sound Slider, Made-Up Player"
            case .lyrics: "Lyrics, With a Pause"
            case .call: "Whole Call"
            case .callRinging: "Ringing"
            case .callBanner: "From the Menu Bar Banner"
            case .callPlaced: "Placed on the Mac"
            case .callSwiped: "Ringing, Swiped Away"
            case .callOutgoing: "Calling"
            case .callOngoing: "On a Call"
            case .callLong: "Long Name, Over an Hour"
            case .callNumber: "A Number"
            case .callOtherApp: "Another App"
            case .callUnread: "Popup Not Read"
            case .screenRecording: "Screen Recording"
            case .screenCountdown: "Countdown"
            case .screenSaving: "Saving"
            case .screenSaved: "Saved"
            case .screenSavedToTray: "Saved to the Tray"
            case .screenNotSaved: "Not Saved"
            case .screenSharing: "Screen Sharing"
            case .screenSharingTwo: "Screen Sharing, Two Apps Listed"
            case .voiceMemo: "Voice Memo"
            case .voiceMemoPaused: "Voice Memo, Paused"
            case .airdrop: "Coming In"
            case .airdropSend: "Going Out"
            case .airdropAsk: "Asking to Share"
            case .airdropReal: "Real Files, Nothing Made Up"
            case .timer: "Timer"
            case .stopwatch: "Stopwatch"
            case .shortcut: "Running Shortcut"
            case .shortcutStarting: "Starting Shortcut"
            case .shortcutStopping: "Stopping Shortcut"
            case .shortcutStopDelayed: "Shortcut Still Running"
            case .shortcutComplete: "Shortcut Complete"
            case .shortcutStopped: "Shortcut Stopped"
            case .shortcutEndedAfterStop: "Shortcut Ended After Stop"
            case .shortcutFailed: "Shortcut Failed"
            case .shortcutConcurrent: "Concurrent Shortcuts"
            case .recognition: "Recognizing Music"
            case .recognitionPermission: "Recognition Permission"
            case .recognitionFound: "Listening, Then Found"
            case .recognitionFoundOpen: "Found While Open, Then Closed"
            case .recognitionMatch: "Recognized Song"
            case .recognitionNoMatch: "No Song Found"
            case .recognitionDenied: "Microphone Denied"
            case .recognitionRestricted: "Microphone Restricted"
            case .recognitionOffline: "Recognition Offline"
            case .recognitionFailed: "Recognition Failed"
            case .recognitionCancelled: "Recognition Cancelled"
            case .alarm: "Alarm"
            case .alarmNoSnooze: "Alarm Without Snooze"
            case .alarmUnavailable: "Alarm Status Unavailable"
            case .alarmPending: "Alarm Action Pending"
            case .alarmFailed: "Alarm Action Failed"
            case .charging: "Charging"
            case .lowBattery: "Low Battery"
            case .lowBatteryReal: "Low Battery, Real Button"
            case .headphones: "Headphones"
            case .deviceBattery: "Headphones Low"
            case .caseBattery: "Case Low"
            }
        }

        /// The menu's groups, each under its label, in the order the notch takes them.
        static let groups: [(label: String, scenes: [Scene])] = [
            ("Calls", [.call, .callRinging, .callSwiped, .callOutgoing, .callOngoing, .callLong, .callNumber, .callOtherApp, .callUnread, .callBanner, .callPlaced]),
            ("Recording", [.screenRecording, .screenCountdown, .screenSaving, .screenSaved, .screenSavedToTray, .screenNotSaved, .screenSharing, .screenSharingTwo, .voiceMemo, .voiceMemoPaused]),
            ("Music", [.music, .musicOpened, .musicPaging, .volumeSweep, .volumeSlider, .lyrics]),
            ("AirDrop", [.airdrop, .airdropSend, .airdropAsk, .airdropReal]),
            ("Clock", [.timer, .stopwatch, .alarm, .alarmNoSnooze, .alarmUnavailable, .alarmPending, .alarmFailed]),
            (
                "Music Recognition",
                [
                    .recognition, .recognitionFound, .recognitionFoundOpen, .recognitionPermission, .recognitionMatch, .recognitionNoMatch, .recognitionDenied,
                    .recognitionRestricted,
                    .recognitionOffline, .recognitionFailed, .recognitionCancelled,
                ]
            ),
            ("Shortcuts", [.shortcut, .shortcutStarting, .shortcutStopping, .shortcutStopDelayed, .shortcutComplete, .shortcutStopped, .shortcutEndedAfterStop, .shortcutFailed, .shortcutConcurrent]),
            ("App Control", [.control]),
            ("Announced", [.focus, .levels, .charging, .lowBattery, .lowBatteryReal, .headphones, .deviceBattery, .caseBattery]),
        ]

        /// What can be tried beside another: all but those that touch something real.
        static var seconds: [Scene] { allCases.filter { $0 != .airdropReal && $0 != .lowBatteryReal } }
    }

    /// The most the notch shows at once.
    nonisolated static let most = 2

    /// The scenes and each round's seconds, from the arguments Glance was started with.
    nonisolated static func parse(_ arguments: [String]) -> (scenes: [Scene], seconds: Double)? {
        guard let flag = arguments.firstIndex(of: "--bench"), flag + 1 < arguments.count else { return nil }
        let names = arguments[flag + 1].split(separator: "+").map(String.init)
        let scenes = names.compactMap(Scene.init(rawValue:))
        guard !scenes.isEmpty, scenes.count == names.count, scenes.count <= most else { return nil }
        let seconds = arguments.dropFirst(flag + 2).first.flatMap(Double.init) ?? 300
        return (scenes, max(seconds, 1))
    }

    /// Only in a build made from source.
    private nonisolated static let chosen: (scenes: [Scene], seconds: Double)? =
        Bundle.main.object(forInfoDictionaryKey: "GlanceSourceDirectory") == nil ? nil : parse(CommandLine.arguments)

    nonisolated static var scenes: [Scene] { chosen?.scenes ?? [] }
    nonisolated static var scene: Scene? { scenes.first }
    /// What's shown is made up, rather than only alone.
    nonisolated static var fakes: Bool { !scenes.isEmpty && !scenes.contains(.airdropReal) }
    /// Low Power Mode is only said, and the Mac's stays as it is.
    nonisolated static var fakesPower: Bool { !scenes.isEmpty && !scenes.contains(.lowBatteryReal) }
    /// The notch can open to the player: unless what's tried stays, with nothing to open to but itself.
    nonisolated static var opensToPlayer: Bool { scenes.isEmpty || scenes.contains { $0.announces || $0.playsMusic } }
    /// The made-up song plays in place of what's really playing.
    nonisolated static var playsMusic: Bool { scenes.contains { $0.playsMusic } }
    private var length: Double { Self.chosen?.seconds ?? 300 }

    /// Between one round and the next.
    private static let rest = 3.0
    /// What was stopped, from its own button or swiped away, each till its next round.
    private var ended: Set<NotchModel.Activity> = []
    private var runs: [Task<Void, Never>] = []
    private var callAnswered = false

    /// Everything off but what's tried, unsaved.
    func isolate() {
        guard Self.scene != nil else { return }
        var off: [String: Any] = [:]
        for key in [
            Preferences.liveActivity, Preferences.musicTrackPop, Preferences.lyrics, Preferences.tray, Preferences.swipeToSkip,
            Preferences.activityAlarms, Preferences.activityFocus, Preferences.activityLevels, Preferences.activityCharging, Preferences.activityLowBattery, Preferences.activityDevices, Preferences.activityAirDrop,
            Preferences.activityClockTimers, Preferences.activityStopwatch, Preferences.activityScreenRecording, Preferences.activityVoiceMemos,
            Preferences.activityScreenSharing, Preferences.activityRecognition, Preferences.activityShortcuts, Preferences.activityControl,
        ] { off[key] = false }
        if Self.scenes.contains(.airdropReal) { off[Preferences.activityAirDrop] = true }
        if Self.playsMusic { off[Preferences.liveActivity] = true }
        if Self.scenes.contains(.lyrics) { off[Preferences.lyrics] = true }
        if Self.scenes.contains(.musicPaging) {
            off[Preferences.tray] = true
            off[Preferences.sameLook] = true
            off[Preferences.musicBackground] = MusicBackground.tint.rawValue
        }
        let shortcutScenes: Set<Scene> = [
            .shortcut, .shortcutStarting, .shortcutStopping, .shortcutStopDelayed, .shortcutComplete, .shortcutStopped, .shortcutEndedAfterStop, .shortcutFailed, .shortcutConcurrent,
        ]
        if Self.scenes.contains(where: shortcutScenes.contains) { off[Preferences.activityShortcuts] = true }
        Self.keep(off)
    }

    private static func keep(_ values: [String: Any]) {
        let defaults = UserDefaults.standard
        let name = UserDefaults.argumentDomain
        // A domain can only be set once it's gone.
        let arguments = defaults.volatileDomain(forName: name)
        defaults.removeVolatileDomain(forName: name)
        defaults.setVolatileDomain(arguments.merging(values) { _, new in new }, forName: name)
    }

    func start() {
        guard runs.isEmpty else { return }
        runs = Self.scenes.map { scene in Task { await play(scene) } }
    }

    /// Glance started again on other scenes, or as usual with none. It waits for this one to go, as
    /// `open` otherwise ignores the arguments.
    static func change(to scenes: [Scene]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        let bench = scenes.isEmpty ? "" : " --args --bench \"$1\""
        let names = scenes.map(\.rawValue).joined(separator: "+")
        process.arguments = ["-c", "sleep 1; exec /usr/bin/open \"$0\"\(bench)", Bundle.main.bundlePath, names]
        try? process.run()
        NSApp.terminate(nil)
    }

    /// Its round is over, from its own button or swiped away: the next one comes after a moment.
    func stopped(_ activity: NotchModel.Activity) {
        ended.insert(activity)
    }

    /// The made-up AirDrop request's answer, from its own Decline or Accept.
    private var airDropAnswer: AirDropAnswer.Choice?

    func answered(_ choice: AirDropAnswer.Choice) {
        airDropAnswer = choice
    }

    private func play(_ scene: Scene) async {
        switch scene {
        case .airdropReal, .music: break
        case .musicOpened: await musicOpened()
        case .musicPaging: await musicPaging()
        case .volumeSweep: await volumeSweep()
        case .lyrics:
            await wait(2)
            NotificationCenter.default.post(name: Self.openNotch, object: nil)
        case .volumeSlider:
            AppVolume.shared.followBenchPlayer()
            await wait(2)
            NotificationCenter.default.post(name: Self.openNotch, object: nil)
        case .airdrop: await airDrop(sending: false)
        case .airdropSend: await airDrop(sending: true)
        case .airdropAsk: await airDropAsk()
        case .timer: await timer()
        case .stopwatch: await stopwatch()
        case .recognition, .recognitionFound, .recognitionFoundOpen, .recognitionPermission, .recognitionMatch, .recognitionNoMatch, .recognitionDenied, .recognitionRestricted,
            .recognitionOffline, .recognitionFailed, .recognitionCancelled:
            await recognition(scene)
        case .shortcut, .shortcutStarting, .shortcutStopping, .shortcutStopDelayed, .shortcutComplete, .shortcutStopped, .shortcutEndedAfterStop, .shortcutFailed, .shortcutConcurrent:
            await shortcuts(scene)
        case .alarm, .alarmNoSnooze, .alarmUnavailable, .alarmPending, .alarmFailed: await alarm(scene)
        case .call: await call()
        case .callBanner: await callBanner()
        case .callPlaced: await callPlaced()
        case .callRinging, .callSwiped, .callOutgoing, .callOngoing, .callLong, .callNumber, .callOtherApp, .callUnread: await callState(scene)
        case .screenRecording: await screenRecording()
        case .screenCountdown, .screenSaving: await screenState(scene)
        case .screenSaved, .screenSavedToTray, .screenNotSaved: await screenState(scene)
        case .screenSharing, .screenSharingTwo: await screenSharing(two: scene == .screenSharingTwo)
        case .voiceMemo: await voiceMemo(paused: false)
        case .voiceMemoPaused: await voiceMemo(paused: true)
        case .focus: await announce([{ Self.focus() }], every: 6)
        case .control: await control()
        case .levels: await levels()
        case .charging: await announce(Self.charging(), every: 6)
        case .lowBattery, .lowBatteryReal: await announce(Self.lowBatteries(), every: 10)
        case .headphones: await announce(Self.headphones(), every: 6)
        case .deviceBattery: await announce(Self.deviceBatteries(), every: 6)
        case .caseBattery: await announce(Self.caseBatteries(), every: 6)
        }
    }

    /// The keys pressed as macOS steps them, by sixteenths: the sound up to full and once more,
    /// then down to nothing, bouncing at each end; the display's brightness up; the keyboard's down.
    /// Each stops long enough to fold away. Only what's shown changes.
    private func levels() async {
        let presses: [(LevelKind, [Int])] = [
            (.volume, Array(10...16) + [16, 16]), (.volume, Array((0...6).reversed())),
            (.display, Array(3...9)), (.keyboard, Array((4...16).reversed())),
        ]
        while !Task.isCancelled {
            for (kind, steps) in presses {
                for step in steps {
                    LevelActivity.shared.changed(kind, to: Double(step) / 16)
                    await wait(0.25)
                }
                await wait(2.5)
                guard !Task.isCancelled else { return }
            }
        }
    }

    static func focus() -> NotchAlert {
        FocusChange(name: String(localized: "Work"), symbol: "person.lanyardcard.fill", state: .on, stateText: String(localized: "On")).alert(kind: .focus)
    }

    private func wait(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// Waits, or less once the notch's own buttons answer or end the made-up call.
    private func callWait(_ seconds: Double, until done: () -> Bool) async {
        let end = Date.now + seconds
        while !done(), Date.now < end, !Task.isCancelled { await wait(0.2) }
    }

    /// Waits out a round, or until it's stopped.
    private func round(of activity: NotchModel.Activity) async {
        ended.remove(activity)
        let end = Date.now + length
        while !ended.contains(activity), Date.now < end, !Task.isCancelled { await wait(0.2) }
    }

    // MARK: Activities that stay

    /// A file coming in or going out, its ring filling over the round; stopped, the next one starts.
    private func airDrop(sending: Bool) async {
        let picture = Self.photo()
        let watch = AirDropWatch.shared
        while !Task.isCancelled {
            ended.remove(.airdrop)
            let id = UUID().uuidString, start = Date.now
            var fraction = 0.0
            while !ended.contains(.airdrop), fraction < 1, !Task.isCancelled {
                fraction = min(Date.now.timeIntervalSince(start) / length, 1)
                let recipient = sending ? "iPhone" : nil
                watch.bench(AirDropShown(id: id, sender: "iPhone", preview: picture, fraction: fraction, sending: sending, recipient: recipient))
                await wait(0.1)
            }
            // In, it shows a moment full.
            if !ended.contains(.airdrop) { await wait(1.2) }
            watch.bench(nil)
            await wait(Self.rest)
        }
    }

    /// Someone nearby asking to share a photo, until it's answered or the round is over: accepted, it
    /// comes in over a few seconds; declined, or left, it goes, and the next one asks after a moment.
    private func airDropAsk() async {
        let picture = Self.photo()
        let watch = AirDropWatch.shared
        while !Task.isCancelled {
            ended.remove(.airdrop)
            airDropAnswer = nil
            let id = UUID().uuidString
            watch.bench(AirDropShown(id: id, sender: "iPhone", preview: picture, fraction: 0, canStop: false, asking: true))
            let end = Date.now + length
            while airDropAnswer == nil, !ended.contains(.airdrop), Date.now < end, !Task.isCancelled { await wait(0.2) }
            if airDropAnswer == .accept {
                let start = Date.now
                var fraction = 0.0
                while !ended.contains(.airdrop), fraction < 1, !Task.isCancelled {
                    fraction = min(Date.now.timeIntervalSince(start) / 4, 1)
                    watch.bench(AirDropShown(id: id, sender: "iPhone", preview: picture, fraction: fraction))
                    await wait(0.1)
                }
                if !ended.contains(.airdrop) { await wait(1.2) }
            }
            watch.bench(nil)
            await wait(Self.rest)
        }
    }

    /// A timer of the round's length, which rings at the end; cancelled, or answered, it starts
    /// again.
    private func timer() async {
        let clock = ClockActivity.shared
        while !Task.isCancelled {
            ended.remove(.timer)
            clock.bench(timer: .running(until: .now + length, total: length))
            while !ended.contains(.timer), !Task.isCancelled, clock.timer != nil || clock.rang != nil {
                if case .running(let until, let total) = clock.timer, until <= .now { clock.benchRing(length: total) }
                await wait(0.2)
            }
            clock.bench(timer: nil)
            await wait(Self.rest)
        }
    }

    /// The stopwatch, running for as long as it's left to; reset, it starts again.
    private func stopwatch() async {
        let clock = ClockActivity.shared
        while !Task.isCancelled {
            ended.remove(.stopwatch)
            clock.bench(stopwatch: .running(since: .now))
            while !ended.contains(.stopwatch), !Task.isCancelled, clock.stopwatch != nil { await wait(0.2) }
            clock.bench(stopwatch: nil)
            await wait(Self.rest)
        }
    }

    // MARK: Recordings

    /// The screen recorded as on the iPhone: three seconds counted down, then recording for the
    /// round or until it's stopped, a moment saving, then saved, and again.
    private func screenRecording() async {
        let watch = ScreenRecordingWatch.shared
        while !Task.isCancelled {
            watch.bench(.countdown(from: 3, until: .now + 3))
            await wait(3)
            let start = Date.now
            watch.bench(.recording(since: start))
            await round(of: .screenRecording)
            let length = Date.now.timeIntervalSince(start)
            watch.bench(.saving(length: length))
            await wait(1.5)
            watch.bench(Self.saved(length: length))
            await wait(ScreenRecordingWatch.savedFor)
            watch.bench(nil)
            await wait(Self.rest)
        }
    }

    /// The countdown again and again, or a recording being saved, held for the round.
    private func screenState(_ scene: Scene) async {
        let watch = ScreenRecordingWatch.shared
        while !Task.isCancelled {
            if scene == .screenCountdown {
                watch.bench(.countdown(from: 3, until: .now + 3))
                await wait(4)
            } else {
                switch scene {
                case .screenSaved: watch.bench(Self.saved())
                case .screenSavedToTray: watch.bench(Self.saved(folder: ScreenRecordingWatch.trayName))
                case .screenNotSaved: watch.bench(.notSaved(length: 11))
                default: watch.bench(.saving(length: 11))
                }
                await round(of: .screenRecording)
                watch.bench(nil)
                await wait(Self.rest)
            }
        }
    }

    /// The screen shared by a made-up call for the round, or until its app's icon is pressed.
    private func screenSharing(two: Bool) async {
        let watch = ScreenSharingWatch.shared
        while !Task.isCancelled {
            watch.bench(two ? Self.sharingTwoFixture : Self.sharingFixture)
            await round(of: .screenSharing)
            watch.bench(nil)
            await wait(Self.rest)
        }
    }

    /// The apps in control for the round, or until one is opened from its icon.
    private func control() async {
        let watch = AppControlWatch.shared
        while !Task.isCancelled {
            watch.bench(AppControl.example)
            await round(of: .control)
            watch.bench(nil)
            await wait(Self.rest)
        }
    }

    /// FaceTime sharing the screen, as macOS's own call app; and Glance listening with it, as it does to
    /// draw a call's waveform.
    static let sharingFixture = ScreenSharing(apps: [ScreenSharing.App(name: "FaceTime", bundle: "com.apple.FaceTime")])
    static let sharingTwoFixture = ScreenSharing(
        apps: sharingFixture.apps + [ScreenSharing.App(name: "Glance", bundle: "dev.vibe.Glance", uses: [.microphone])])

    /// Saved, with one of macOS's own pictures for its first frame.
    private static func saved(length: TimeInterval = 11, folder: String? = nil) -> ScreenRecording {
        .saved(length: length, folder: folder ?? FileManager.default.displayName(atPath: NSHomeDirectory() + "/Desktop"), preview: photo())
    }

    /// A voice memo recording for the round, or until it's stopped; or paused at 20 seconds.
    private func voiceMemo(paused: Bool) async {
        let watch = VoiceMemoWatch.shared
        while !Task.isCancelled {
            watch.bench(paused ? .paused(length: 20) : .recording(since: .now))
            await round(of: .voiceMemo)
            watch.bench(nil)
            await wait(Self.rest)
        }
    }

    /// The sound on one speaker after another, a round each.
    /// A call made up: coming in, then going on, then over; again and again. Its buttons do as they
    /// would: Accept answers it at once, Decline and End finish it.
    private func call() async {
        let watch = CallWatch.shared
        while !Task.isCancelled {
            ended.remove(.call)
            callAnswered = false
            watch.bench(Self.madeUpCall(.ringing))
            let answer = Date.now + 8
            while !ended.contains(.call), !callAnswered, Date.now < answer, !Task.isCancelled { await wait(0.2) }
            if !ended.contains(.call) {
                Activities.shared.dismiss(.incomingCall)
                watch.bench(Self.madeUpCall(.connected(since: .now), canEnd: true))
                await round(of: .call)
            }
            watch.bench(nil)
            await wait(2)
        }
    }

    /// One state of a call, held for the round. Coming in, Accept moves on to going on.
    private func callState(_ scene: Scene) async {
        let watch = CallWatch.shared
        while !Task.isCancelled {
            ended.remove(.call)
            callAnswered = false
            switch scene {
            case .callRinging, .callSwiped:
                watch.bench(Self.madeUpCall(.ringing))
                if scene == .callSwiped { Activities.shared.dismiss(.incomingCall) }
                let end = Date.now + length
                while !ended.contains(.call), !callAnswered, Date.now < end, !Task.isCancelled { await wait(0.2) }
                if callAnswered {
                    watch.bench(Self.madeUpCall(.connected(since: .now), canEnd: true))
                    await round(of: .call)
                }
            case .callOutgoing:
                watch.bench(Self.madeUpCall(.calling, canEnd: true))
                await round(of: .call)
            case .callOngoing:
                watch.bench(Self.madeUpCall(.connected(since: .now), canEnd: true))
                await round(of: .call)
            case .callLong:
                watch.bench(Self.madeUpCall(.connected(since: .now - 3_725), canEnd: true, name: "Alexandra Montgomery-Fitzgerald"))
                await round(of: .call)
            case .callNumber:
                watch.bench(Self.madeUpCall(.connected(since: .now), canEnd: true, name: "+351 912 345 678"))
                await round(of: .call)
            case .callOtherApp:
                watch.bench(CallShown(name: "Zoom", over: "Zoom", app: "us.zoom.xos", phase: .connected(since: .now)))
                await round(of: .call)
            case .callUnread:
                watch.bench(CallShown(name: "Phone", over: "Phone", app: CallAudio.phone, phase: .connected(since: .now)))
                await round(of: .call)
            default: return
            }
            watch.bench(nil)
            await wait(2)
        }
    }

    private static func madeUpCall(_ phase: CallShown.Phase, canEnd: Bool = false, name: String = "Alex Morgan") -> CallShown {
        CallShown(name: name, over: "Phone", app: CallAudio.phone, phase: phase, canEnd: canEnd, line: phase == .ringing ? "mobile" : nil)
    }

    /// A made-up call's Accept was pressed.
    func answered() {
        callAnswered = true
    }

    private func recognition(_ scene: Scene) async {
        let activity = MusicRecognitionActivity.shared
        let state: MusicRecognitionActivity.State =
            switch scene {
            case .recognitionPermission: .requestingPermission
            case .recognitionMatch: .match(.init(title: "Example Song", artist: "Example Artist", musicURL: URL(string: "https://music.apple.com/")))
            case .recognitionNoMatch: .noMatch
            case .recognitionDenied: .denied
            case .recognitionRestricted: .restricted
            case .recognitionOffline: .failure(.connection)
            case .recognitionFailed: .failure(.recognition)
            case .recognitionCancelled: .cancelled
            default: .recognizing
            }
        while !Task.isCancelled {
            activity.bench(state)
            if scene == .recognitionFound || scene == .recognitionFoundOpen {
                // Listening a while, then the song it found, its cover with it, as one search; for
                // the other, opened while it listens, and closed a while after it found it.
                if scene == .recognitionFoundOpen {
                    await wait(1)
                    NotificationCenter.default.post(name: Self.openNotch, object: nil)
                    await wait(3)
                } else {
                    await wait(4)
                }
                activity.benchFound(
                    .init(title: "Example Song", artist: "Example Artist", artworkURL: URL(string: "https://example.com/cover.jpg"), musicURL: URL(string: "https://music.apple.com/")),
                    cover: Self.exampleCover)
                if scene == .recognitionFoundOpen {
                    await wait(3.5)
                    NotificationCenter.default.post(name: Self.closeNotch, object: nil)
                }
            }
            await round(of: .recognition)
            activity.bench(.idle)
            await wait(Self.rest)
        }
    }

    /// A call read off a stand-in for macOS 27.3's call banner, as `CallLiveActivity` reads the real
    /// one, then told answered and over by the lines Control Center writes in the log. Accept answers
    /// it, Decline or End ends it; otherwise it's answered after a while and over a while later.
    private func callBanner() async {
        CallWatch.shared.benchFromBanner()
        while !Task.isCancelled {
            guard let banner = Self.standInBanner() else { return }
            ended.remove(.call)
            callAnswered = false
            CallLiveActivity.shared.simulateLog(#"{"eventMessage":"resolvedStatusChangedForCall <TUProxyCall p=com.apple.coretelephony svc=Telephony> isoCC=pt stat=Ringing tStat=0"}"#)
            CallLiveActivity.shared.simulate(banner: banner)
            await callWait(8) { callAnswered || ended.contains(.call) }
            if !ended.contains(.call) {
                CallLiveActivity.shared.simulateLog(#"{"eventMessage":"resolvedStatusChangedForCall <TUProxyCall p=com.apple.coretelephony svc=Telephony> isoCC=pt stat=Active tStat=0"}"#)
                await callWait(12) { ended.contains(.call) }
            }
            CallLiveActivity.shared.simulateLog(#"{"eventMessage":"Incoming message of type CallDisconnected from destination"}"#)
            await wait(Self.rest)
        }
    }

    /// A call placed on the Mac, as `CallLiveActivity` follows a real one: the call service names who
    /// it's to, Control Center says it's being placed, answered, then over. End ends it; otherwise
    /// it's answered after a while and over a while later.
    private func callPlaced() async {
        CallWatch.shared.benchFromBanner()
        while !Task.isCancelled {
            ended.remove(.call)
            CallLiveActivity.shared.simulateLog(
                #"{"eventMessage":"dialRequest: <TUDialRequest dialType=Normal> displayContext: <TUCallDisplayContext 0x1 name=Sam Taylor personNameComponents=<NSPersonNameComponents: 0x2> {givenName = Sam} label=mobile> stat=Idle"}"#)
            CallLiveActivity.shared.simulateLog(#"{"eventMessage":"resolvedStatusChangedForCall <TUProxyCall p=com.apple.coretelephony svc=Telephony> isoCC=pt stat=Sending tStat=0"}"#)
            await callWait(8) { ended.contains(.call) }
            if !ended.contains(.call) {
                CallLiveActivity.shared.simulateLog(#"{"eventMessage":"resolvedStatusChangedForCall <TUProxyCall p=com.apple.coretelephony svc=Telephony> isoCC=pt stat=Active tStat=0"}"#)
                await callWait(12) { ended.contains(.call) }
            }
            CallLiveActivity.shared.simulateLog(#"{"eventMessage":"resolvedStatusChangedForCall <TUProxyCall p=com.apple.coretelephony svc=Telephony> isoCC=pt stat=Disconnected tStat=0"}"#)
            await wait(Self.rest)
        }
    }

    /// macOS 27.3's call banner, as recorded on 2026-11-29, with a made-up caller: their initials in
    /// a circle, their name over "From Your iPhone", and the red and green buttons.
    static func standInBanner() -> CGImage? {
        let banner = HStack(spacing: 10) {
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.55), Color(white: 0.35)], startPoint: .top, endPoint: .bottom))
                .frame(width: 44, height: 44)
                .overlay { Text(verbatim: "ST").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white) }
            VStack(alignment: .leading, spacing: 2) {
                // One line each, cut off rather than wrapped, as the real banner's.
                Text(verbatim: "Sam Taylor").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(verbatim: "From Your iPhone").font(.system(size: 11)).foregroundStyle(Color(white: 0.6)).lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            Circle().fill(Color(red: 235 / 255, green: 86 / 255, blue: 79 / 255)).frame(width: 38, height: 38)
                .overlay { Image(systemName: "phone.down.fill").foregroundStyle(.white) }
            Circle().fill(Color(red: 104 / 255, green: 206 / 255, blue: 103 / 255)).frame(width: 38, height: 38)
                .overlay { Image(systemName: "phone.fill").foregroundStyle(.white) }
        }
        .padding(.horizontal, 12)
        .frame(width: 285, height: 70)
        .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        let renderer = ImageRenderer(content: banner)
        renderer.scale = 2
        return renderer.cgImage
    }

    /// The player opened as a click opens it, a while, then closed, for its cover and timeline.
    private func musicOpened() async {
        while !Task.isCancelled {
            await wait(2.5)
            NotificationCenter.default.post(name: Self.openNotch, object: nil)
            await wait(4)
            NotificationCenter.default.post(name: Self.closeNotch, object: nil)
        }
    }

    /// The player opened, turned to the tray and back, a while on each, and closed, for the
    /// background as the pages turn.
    private func musicPaging() async {
        while !Task.isCancelled {
            await wait(2.5)
            NotificationCenter.default.post(name: Self.openNotch, object: nil)
            await wait(2)
            NotificationCenter.default.post(name: Self.turnPage, object: NotchPage.tray)
            await wait(2.5)
            NotificationCenter.default.post(name: Self.turnPage, object: NotchPage.player)
            await wait(2.5)
            NotificationCenter.default.post(name: Self.closeNotch, object: nil)
        }
    }

    /// Moves the volume 60 times a second for three seconds, as a drag does, and writes in the log how
    /// far behind each move came: the notch redrawing for each holds up the next.
    private func volumeSweep() async {
        await wait(2)
        NotificationCenter.default.post(name: Self.openNotch, object: nil)
        await wait(1.5)
        let clock = ContinuousClock()
        while !Task.isCancelled {
            // The made-up player is no app's: nothing is sent anywhere.
            guard AppVolume.shared.app == nil else { return }
            var gaps: [Double] = []
            var last = clock.now
            for tick in 0..<180 {
                try? await Task.sleep(for: .milliseconds(16))
                let now = clock.now
                gaps.append(Double((now - last).components.attoseconds) / 1e15 + Double((now - last).components.seconds) * 1000)
                last = now
                AppVolume.shared.set(0.5 + 0.5 * sin(Double(tick) / 20))
            }
            gaps.sort()
            Self.log.notice("Volume sweep: median \(gaps[gaps.count / 2], format: .fixed(precision: 1)) ms, 90th \(gaps[gaps.count * 9 / 10], format: .fixed(precision: 1)) ms, slowest \(gaps.last ?? 0, format: .fixed(precision: 1)) ms between moves")
            await wait(2)
        }
    }

    /// The made-up song for the lyrics scene: three lines, eight seconds without singing, and four
    /// more, played round and round.
    static let lyricsSong: DemoSong = {
        var song = DemoSong()
        song.timing = [
            (10, "Streetlights fold into the river"), (14.5, "Every color starts to shiver"), (19, "We drive until the night runs thin"),
            (31, "Oh, lights over water"), (35.5, "Carry us farther"), (40, "Hold on, the city's glowing"), (44.5, "Wherever we're going"),
        ]
        song.loop = 8...48
        return song
    }()

    /// Asks the notch on the screen to open or close, as a click would, for a scene that's tried
    /// opened and closed.
    static let openNotch = Notification.Name("GlanceBenchOpenNotch")
    static let closeNotch = Notification.Name("GlanceBenchCloseNotch")
    /// Asks the open notch to turn to the page sent, as a swipe would.
    static let turnPage = Notification.Name("GlanceBenchTurnPage")

    /// A made-up cover: a soft diagonal of two colors.
    private static let exampleCover: NSImage = {
        let side = 300
        let image = NSImage(size: CGSize(width: side, height: side))
        image.lockFocus()
        NSGradient(colors: [NSColor(red: 0.95, green: 0.45, blue: 0.3, alpha: 1), NSColor(red: 0.35, green: 0.2, blue: 0.7, alpha: 1)])?
            .draw(in: CGRect(x: 0, y: 0, width: side, height: side), angle: -45)
        image.unlockFocus()
        return image
    }()

    private func shortcuts(_ scene: Scene) async {
        let activity = ShortcutActivity.shared
        let state: ShortcutRun.State =
            switch scene {
            case .shortcutStarting: .starting
            case .shortcutStopping: .stopping
            case .shortcutStopDelayed: .stopDelayed
            case .shortcutComplete: .completed
            case .shortcutStopped: .stopped
            case .shortcutEndedAfterStop: .endedAfterStop
            case .shortcutFailed: .failed
            default: .running
            }
        while !Task.isCancelled {
            var runs = [ShortcutRun.fixture(state: state)]
            if scene == .shortcutConcurrent { runs.append(.fixture(ordinal: 1)) }
            activity.bench(runs, onDismiss: { [weak self] in self?.stopped(.shortcut) })
            await round(of: .shortcut)
            activity.bench([])
            await wait(Self.rest)
        }
    }

    static func alarmFixture(id: String = "preview-alarm") -> AlarmShown {
        AlarmShown(alarm: .init(id: id, title: String(localized: "Morning"), actions: [.snooze, .stop]))
    }

    private func alarm(_ scene: Scene) async {
        let watch = AlarmActivity.shared
        while !Task.isCancelled {
            var shown = Self.alarmFixture(id: UUID().uuidString)
            switch scene {
            case .alarmNoSnooze: shown.alarm = .init(id: shown.alarm.id, title: shown.alarm.title, actions: [.stop])
            case .alarmUnavailable: shown.sourceAvailable = false
            case .alarmPending: shown.pending = .snooze
            case .alarmFailed: shown.failure = String(localized: "Clock hasn't confirmed the change. Try again or open Clock.")
            default: break
            }
            watch.bench(shown)
            await round(of: .alarm)
            watch.bench(nil)
            await wait(Self.rest)
        }
    }

    // MARK: Activities that are announced

    /// One after another, for as long as it runs.
    private func announce(_ alerts: [@MainActor () async -> NotchAlert], every seconds: Double) async {
        var index = 0
        while !Task.isCancelled {
            Activities.shared.post(await alerts[index % alerts.count]())
            index += 1
            await wait(seconds)
        }
    }

    private static func charging() -> [@MainActor () async -> NotchAlert] {
        [(5, false), (19, true), (64, false), (100, false)].enumerated().map { index, level in
            {
                let title = index == 3 ? "Plugged In" : "Charging"
                let battery = BatteryLevel(percent: level.0, charging: index != 3, lowPower: level.1)
                return NotchAlert(kind: .charging, content: .battery(title: title, level: battery), spoken: "\(title), \(level.0) percent")
            }
        }
    }

    private static func lowBatteries() -> [@MainActor () async -> NotchAlert] {
        [20, 10, 5].map { percent in
            {
                if fakesPower { LowPowerMode.shared.bench(false) }
                return BatteryWatch.lowBattery(BatteryWatch.Reading(percent: percent, onPower: false, charging: false))
            }
        }
    }

    private static func headphones() -> [@MainActor () async -> NotchAlert] {
        let airPods: [Headphones] = [.airpodsPro, .airpodsPro2, .airpodsPro3, .airpods, .airpods3, .airpodsMax]
        let beats = Headphones.allCases.filter { !airPods.contains($0) && !$0.isChargingCase }
        func clips(_ models: [Headphones]) -> [@MainActor () async -> NotchAlert] {
            let levels = [88, 54, 21, 100, 12]
            return models.enumerated().map { index, model in
                {
                    _ = await DeviceTurn.prepare(model)
                    let name = model.rawValue.replacingOccurrences(of: "-", with: " ").capitalized
                        .replacingOccurrences(of: "Airpods", with: "AirPods")
                    return DeviceWatch.alert(name: name, model: model, battery: levels[index % levels.count])
                }
            }
        }
        // Each kind in turn, the widest first, so that all of them come round soon.
        let order = beats.reversed().enumerated().flatMap { index, model in
            index < airPods.count ? [model, airPods[index]] : [model]
        }
        return clips(order)
    }

    private static func deviceBatteries() -> [@MainActor () async -> NotchAlert] {
        [(Headphones.airpodsPro2, 20), (.airpodsPro2, 10), (.beatsSolo4, 20), (.beatsSolo4, 10)]
            .map { model, level in
                {
                    _ = await DeviceTurn.prepare(model)
                    return DeviceWatch.lowBattery(name: model.rawValue, model: model, battery: level)
                }
            }
    }

    /// Each case in turn, at 20% or 10%.
    private static func caseBatteries() -> [@MainActor () async -> NotchAlert] {
        Headphones.allCases.filter(\.isChargingCase).enumerated().map { index, model in
            {
                _ = await DeviceTurn.prepare(model)
                let name = model.rawValue.replacingOccurrences(of: "-case", with: "").replacingOccurrences(of: "-", with: " ").capitalized
                    .replacingOccurrences(of: "Airpods", with: "AirPods")
                return DeviceWatch.caseLowBattery(name: name, model: model, battery: index.isMultiple(of: 2) ? 20 : 10)
            }
        }
    }

    /// One of macOS's own desktop pictures, as a photo sent over AirDrop would be.
    static func photo() -> NSImage? { photoFile.flatMap { NSImage(contentsOf: $0) } }

    static let photoFile: URL? = {
        let folder = URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.first { NSImage(contentsOf: $0) != nil }
    }()
}
