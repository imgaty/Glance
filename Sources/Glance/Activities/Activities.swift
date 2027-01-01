//
//  Activities.swift
//  Glance
//
//  Created by Gaty on 16/10/2026.
//

import AppKit
import Combine
import SwiftUI

/// A moment the Mac announces beside the camera, drawn as the iPhone's Dynamic Island draws its
/// own: plugged in, low on battery, AirPods connecting, a timer done. It takes the closed notch's sides over for a few seconds, then whatever was there
/// comes back.
struct NotchAlert: Identifiable, Equatable {
    enum Kind: CaseIterable {
        case charging, lowBattery, device, deviceBattery, caseBattery, timerDone, incomingCall, focus, alarm, level, control

        /// A device or its case running low: its ring red.
        var runsLow: Bool { self == .deviceBattery || self == .caseBattery }
        /// With a button of its own to reach, which a timed one can't take away.
        var hasButton: Bool { self == .lowBattery }
        /// Shown by macOS's own view, with a control that takes the pointer: a level's slider, Low Power Mode's button.
        var hasMacControl: Bool { self == .level || self == .lowBattery }
        /// A timer or an alarm going off, which shows on every display, as it did while it ran.
        var showsEverywhere: Bool { self == .timerDone || self == .alarm }
        /// While the welcome tour teaches at the notch too: a battery or a Focus can wait.
        var showsInTour: Bool { [.incomingCall, .timerDone, .alarm, .level].contains(self) }
    }

    /// What shows on either side of the camera.
    enum Content: Equatable {
        /// A device connecting, as AirPods do: the device itself turning in 3D on the left; its
        /// battery as a ring on the right, when it tells it.
        case device(model: Headphones, battery: Int?)
        /// The Mac's battery: a word on the left, its level and a battery on the right.
        case battery(title: String, level: BatteryLevel)
        /// The Mac's battery running low, as tall as the Alarm, with a button to turn on Low Power
        /// Mode (see `LowBatteryView`).
        case lowBattery(percent: Int)
        /// A state, as a Focus is shown on the iPhone and the Mac: its symbol in its color on the left,
        /// the state's word in the same color on the right. On, the symbol sits on white when it
        /// extends; off, on its color, faintly.
        case status(symbol: String, tint: Color, text: String, on: Bool = true)
        /// A call coming in, as tall as the Alarm: the caller, and to decline or accept it.
        case incomingCall(CallShown)
        /// A timer that's done, as the Alarm goes off: its symbol shaking, its length and its name, and
        /// buttons to start it again or stop it.
        case timerDone(length: TimeInterval, name: String)
        /// An alarm ringing, as iOS 27's Clock shows one in the Dynamic Island (see `AlarmRingingView`).
        /// Its state is read live from the alarm; its name is here for its width.
        case alarm(title: String)
        /// The sound or the brightness changed by its keys, as macOS's own banner shows it, taller than
        /// the notch. What it shows is read live, as it changes in place (see `LevelActivity`).
        case level
        /// An app that began to control the Mac: macOS's symbol for it on the left, the app's icon on the right.
        case control(AppControl)
    }

    /// Taller than the notch, as the Dynamic Island's Alarm is, for what's to be acted on.
    var tall: Bool {
        switch content {
        case .timerDone, .lowBattery, .incomingCall, .alarm, .level: true
        default: false
        }
    }

    /// Kept by a later one telling of the same thing, which changes it in place as it shows.
    fileprivate(set) var id = UUID()
    /// When it was made, for what it shows of when it happened.
    let shownAt = Date.now
    let kind: Kind
    let content: Content
    /// What VoiceOver says of it.
    let spoken: String
    /// How long it shows, as long as the Dynamic Island shows AirPods arriving, from when it starts
    /// to open until it starts to fold; one that stays shows until it's dismissed.
    var seconds: Double = 2.82
    var stays = false
    /// One that stays goes by itself this long after it shows, as `expired` puts it away; nil for
    /// one that stays until it's answered, as a call does.
    var expires: Double?
    var expired: (@MainActor () -> Void)?
    /// Waits while its button is being reached.
    var waitsToBeReached: Bool { kind.hasButton }
    /// A device's name, as it extends under the pointer.
    var name: String?
    /// Which product it is, by its Bluetooth ID, where that's known, for macOS's own film of it.
    var product: Int?
    /// The display whose notch shows it, chosen as it first shows (see `ActivityDisplay`); nil for
    /// every one.
    var display: String?

    static func == (a: NotchAlert, b: NotchAlert) -> Bool { a.id == b.id }

    /// Whether `next` tells of the same thing as this one, changed since: a Focus, the Mac's battery,
    /// or a device by its name. As this one shows, it changes in place, rather than showing after it
    /// (the user, 2026-12-17: a Focus turned on and off quickly).
    func isChanged(by next: NotchAlert) -> Bool {
        guard kind == next.kind else { return false }
        switch kind {
        case .focus, .charging, .lowBattery: return true
        case .device, .deviceBattery, .caseBattery: return name == next.name
        case .timerDone, .incomingCall, .alarm, .level, .control: return false
        }
    }

    /// Whether it shows the same as `other`, which may be it, changed in place.
    func showsSame(as other: NotchAlert) -> Bool {
        id == other.id && content == other.content && spoken == other.spoken && name == other.name
    }
}

/// A battery, as its symbol shows it: how full, and whether it's charging.
struct BatteryLevel: Equatable {
    var percent: Int
    var charging: Bool
    /// Low Power Mode is on.
    var lowPower = false

    /// Green, or red at 20% and below, charging or not; yellow in Low Power Mode.
    var color: Color { lowPower ? BatteryColor.yellow : percent <= 20 ? BatteryColor.red : BatteryColor.green }
}

/// A battery's colors, measured, one of each wherever a battery shows.
enum BatteryColor {
    static let green = Color(.sRGB, red: 0x45 / 255, green: 0xE2 / 255, blue: 0x74 / 255)
    static let red = Color.p3(0xEB, 0x5B, 0x5F)
    static let yellow = Color.p3(0xF5, 0xC8, 0x51)
}

/// What's announced shows one thing at a time, the latest: it ends the one before it, which doesn't
/// come back (the user, 2026-12-21: "if something plays while other was playing the previous one ends").
/// Only what's still going on until it's answered, as a call coming in, keeps its place: what's
/// announced meanwhile waits, the same kind again taking its place in line. It shows in the notch of
/// the display in focus, or, a timer or an alarm going off, in every one.
@MainActor
final class Activities: ObservableObject {
    static let shared = Activities()

    @Published private(set) var alert: NotchAlert?
    /// What a level took the notch from, until it's back: on the other displays it never went.
    @Published private var interrupted: (alert: NotchAlert, by: String)?
    /// What still goes on behind a level, as a call coming in: next, with no rest between them.
    private var cutShort: NotchAlert.ID?
    /// Where what's announced now shows.
    private let place: @MainActor () -> String?
    private(set) var waiting: [NotchAlert] = []
    private var shownTask: Task<Void, Never>?
    /// Between one and the next, the notch rests a moment; what's announced then waits its turn.
    private var resting = false
    /// When the Mac last woke: what reconnects as it wakes isn't news, for a little while.
    private(set) var wokeAt = Date.distantPast
    private var watches: [AnyObject] = []

    init(place: @escaping @MainActor () -> String? = { ActivityDisplay.shared.current() }) {
        self.place = place
    }

    /// What's announced, as one display's notch shows it.
    func alert(on display: String) -> AnyPublisher<NotchAlert?, Never> {
        $alert.combineLatest($interrupted)
            .map { alert, interrupted in
                if let alert, alert.display == nil || alert.display == display { return alert }
                guard let interrupted, interrupted.by != display else { return nil }
                return interrupted.alert.display == nil || interrupted.alert.display == display ? interrupted.alert : nil
            }
            .removeDuplicates { old, new in
                guard let old, let new else { return old == nil && new == nil }
                return old.showsSame(as: new)
            }
            .eraseToAnyPublisher()
    }

    /// The displays with a notch changed: what shows where there's none any more goes where it would
    /// show now.
    func displaysChanged(to notches: [String]) {
        func gone(_ alert: NotchAlert) -> Bool { alert.display.map { !notches.contains($0) } ?? false }
        for index in waiting.indices where gone(waiting[index]) { waiting[index].display = nil }
        if interrupted.map({ gone($0.alert) }) == true { interrupted = nil }
        guard let alert, !alert.kind.showsEverywhere, gone(alert) || alert.display == nil else { return }
        self.alert?.display = place()
    }

    /// Whether the next in line would show on a display, after what's just gone from it.
    func nextShows(on display: String) -> Bool {
        guard let next = waiting.first else { return false }
        return next.kind.showsEverywhere || (next.display ?? place() ?? display) == display
    }

    /// The watches that announce, each following its setting.
    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.wokeAt = .now }
        }
        let battery = BatteryWatch(), devices = DeviceWatch()
        battery.start()
        devices.start()
        watches = [battery, devices]
        AirDropWatch.shared.start()
        CallWatch.shared.start()
        ScreenRecordingWatch.shared.start()
        ScreenSharingWatch.shared.start()
        SharingPillCover.shared.start()
        ClockPillCover.shared.start()
        MenuBarLiveActivities.shared.start()
        VoiceMemoWatch.shared.start()
        AlarmActivity.shared.start()
        MusicRecognitionActivity.shared.start()
        ShortcutActivity.shared.start()
        // A song search begun from Control Center, Siri or another app shows as music recognition.
        // Glance's own search records through the same service; one it only shows doesn't.
        SystemRecognitionWatch.shared.isOwn = { MusicRecognitionActivity.shared.isWorking && !MusicRecognitionActivity.shared.mirroring }
        SystemRecognitionWatch.shared.began = {
            ShortcutActivity.shared.absorbRecent()
            MusicRecognitionActivity.shared.follow()
        }
        SystemRecognitionWatch.shared.ended = { MusicRecognitionActivity.shared.followedEnded() }
        ShortcutActivity.shared.absorbedEnded = { MusicRecognitionActivity.shared.followedEnded() }
        MusicRecognitionActivity.shared.goingElsewhere = { SystemRecognitionWatch.shared.goingSince }
        MusicRecognitionActivity.shared.stopFollowed = { ShortcutActivity.shared.stopAbsorbed() }
        ShortcutProgressWatch.shared.published = { SystemRecognitionWatch.shared.lookClosely() }
        SystemRecognitionWatch.shared.start()
        LevelWatch.shared.start()
        MonitorBrightness.shared.start()
        FocusWatch.shared.start { [weak self] change in
            guard ActivityBench.scene == nil,
                UserDefaults.standard.bool(forKey: Preferences.notchEnabled),
                UserDefaults.standard.bool(forKey: Preferences.activityFocus)
            else { return }
            self?.post(change.alert(kind: .focus))
        }
        AppControlWatch.shared.start { [weak self] control in self?.post(control.alert) }
    }

    /// Just woken, things reconnecting are expected, not announced.
    var settling: Bool { Date.now.timeIntervalSince(wokeAt) < 10 }

    func post(_ alert: NotchAlert) {
        if let shown = self.alert, shown.isChanged(by: alert) {
            var alert = alert
            alert.id = shown.id
            alert.display = shown.display
            return show(alert)
        }
        if self.alert.map(givesWay) ?? !resting { return show(alert) }
        if let index = waiting.firstIndex(where: { $0.kind == alert.kind }) {
            waiting[index] = alert
        } else {
            waiting.append(alert)
        }
        // A short line: older news goes first, never what's still going on.
        while waiting.count > 3, let oldest = waiting.firstIndex(where: { !$0.stays }) { waiting.remove(at: oldest) }
    }

    /// Whether what shows ends as something else comes: not while it stays until it's answered, its
    /// button is being reached, or it's over one that stays, which is next.
    private func givesWay(_ shown: NotchAlert) -> Bool {
        !keepsPlace(shown) && !waiting.contains(where: \.stays)
    }

    private func keepsPlace(_ shown: NotchAlert) -> Bool {
        shown.stays || (shown.waitsToBeReached && (Self.assisted || holding?() == true)) || (shown.kind == .level && holding?() == true)
    }

    /// Something else takes the notch, as a new song's name does: what's announced ends for it.
    /// Whether the notch is free: not with one that keeps its place, or others in line.
    func giveWay() -> Bool {
        guard let alert else { return !resting }
        guard givesWay(alert), waiting.isEmpty else { return false }
        next()
        return true
    }

    /// A level the keys changed (see `LevelActivity`): shown at once, as macOS's banner takes the
    /// island over, in place of what shows, which ends, or, still going on as a call coming in is,
    /// goes back to the front of the line to show again after it. Changed again while it shows, it stays a while longer, on the display in focus now.
    func level(_ alert: NotchAlert) {
        if self.alert?.kind == .level {
            moveLevel()
            return keep(.level, for: alert.seconds, holds: false)
        }
        waiting.removeAll { $0.kind == .level }
        let kept = self.alert.flatMap { keepsPlace($0) ? $0 : nil }
        let shown = kept ?? (self.alert == nil ? interrupted?.alert : nil)
        if let kept { waiting.insert(kept, at: 0) }
        cutShort = kept?.id
        resting = false
        var alert = alert
        alert.display = place()
        // Before it shows, so the other displays never see what it interrupts go.
        interrupted = shown.flatMap { shown in alert.display.map { (shown, $0) } }
        show(alert)
    }

    /// The level shows on another display than the one in focus: it goes there, as macOS's banner
    /// does, and what it took the place of comes back on the display it left. Changed on one display
    /// and then on another, it stayed on the first (the user, 2026-12-18).
    private func moveLevel() {
        guard let shown = alert, shown.kind == .level, let display = place(), shown.display != display else { return }
        // What it interrupted first, so the display it leaves is never left with nothing.
        if let interrupted { self.interrupted = (interrupted.alert, display) }
        alert?.display = display
    }

    /// What shows, of this kind, stays a while longer: what was done on it is seen.
    func keep(_ kind: NotchAlert.Kind, for seconds: Double, holds: Bool = true) {
        guard let alert, alert.kind == kind, !alert.stays else { return }
        shownTask?.cancel()
        shownTask = Task { [weak self] in
            await self?.wait(seconds, for: alert)
            if holds { await self?.waitWhileReached(alert) }
            guard !Task.isCancelled else { return }
            self?.next()
        }
    }

    /// Waits as long as an announcement shows. A level's time stands still with the pointer on it, or its slider
    /// held, as under macOS's banner, so it's never gone from under the finger.
    private func wait(_ seconds: Double, for alert: NotchAlert) async {
        // To the frame, as the Dynamic Island's: the system would otherwise wake it when it suits.
        guard alert.kind == .level, let holding else {
            try? await Task.sleep(for: .seconds(seconds), tolerance: .zero)
            return
        }
        var left = Duration.seconds(seconds), last = ContinuousClock.now
        while left > .zero, !Task.isCancelled {
            try? await Task.sleep(for: min(left, .milliseconds(50)), tolerance: .zero)
            let now = ContinuousClock.now
            if !holding() { left -= last.duration(to: now) }
            last = now
        }
    }

    /// Whether the pointer's on the notch showing one, from the notches.
    var holding: (() -> Bool)?

    /// VoiceOver or Switch Control, which take longer to reach a button than an announcement shows.
    static var assisted: Bool { NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled }

    /// One with a button, as Low Battery's, stays while it's being reached: with VoiceOver or Switch
    /// Control on, until it's put away, and while the pointer's on it.
    private func waitWhileReached(_ alert: NotchAlert) async {
        while alert.waitsToBeReached, Self.assisted || holding?() == true {
            try? await Task.sleep(for: .seconds(0.5))
            if Task.isCancelled { return }
        }
    }

    /// One that stays, of this kind, goes; or one waiting.
    func dismiss(_ kind: NotchAlert.Kind) {
        waiting.removeAll { $0.kind == kind }
        if interrupted?.alert.kind == kind { interrupted = nil }
        guard alert?.kind == kind else { return }
        next()
    }

    /// One announcement, by name: a later one of the same kind keeps its place.
    func dismiss(id: NotchAlert.ID) {
        waiting.removeAll { $0.id == id }
        if interrupted?.alert.id == id { interrupted = nil }
        guard alert?.id == id else { return }
        next()
    }

    private func show(_ new: NotchAlert) {
        var alert = new
        // Interrupted, it comes back where it was.
        if !alert.kind.showsEverywhere, alert.display == nil { alert.display = place() }
        self.alert = alert
        if alert.kind != .level { interrupted = nil }
        // Said to VoiceOver too, which can't see the notch change.
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: alert.spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        shownTask?.cancel()
        if alert.stays {
            guard let expires = alert.expires else { return }
            shownTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(expires))
                // Not while it's being reached: its buttons may be just about to be pressed.
                while !Task.isCancelled, Self.assisted || self?.holding?() == true {
                    try? await Task.sleep(for: .seconds(0.5))
                }
                guard !Task.isCancelled, let self, self.alert?.id == alert.id else { return }
                if let expired = alert.expired { expired() } else { self.next() }
            }
            return
        }
        shownTask = Task { [weak self] in
            await self?.wait(alert.seconds, for: alert)
            await self?.waitWhileReached(alert)
            guard !Task.isCancelled else { return }
            self?.next()
        }
    }

    /// The next in line, after a moment with the notch at rest between them.
    private func next() {
        shownTask?.cancel()
        if alert?.kind == .level, let cutShort, waiting.first?.id == cutShort { return show(waiting.removeFirst()) }
        alert = nil
        guard !waiting.isEmpty else { return interrupted = nil }
        resting = true
        shownTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard let self, !Task.isCancelled else { return }
            self.resting = false
            if !self.waiting.isEmpty { self.show(self.waiting.removeFirst()) }
        }
    }
}

extension Color {
    /// A color as the iPhone's own screenshots hold it, in Display P3, from its 0 to 255 values.
    static func p3(_ red: Int, _ green: Int, _ blue: Int) -> Color {
        Color(.displayP3, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }
}
