//
//  ClockActivity.swift
//  Glance
//
//  Created by Gaty on 23/10/2026.
//

import AppKit
import ApplicationServices
import os

/// macOS's own timer and stopwatch, from the Clock app, Control Center or Siri, which count beside
/// the camera as the iPhone's do in the Dynamic Island. macOS shares them with no other app, but
/// keeps them in its settings: each timer's length, and when it ends, what's left of it while paused,
/// or when it rang; and when the stopwatch started, and what was on it. They're read from there every
/// second while one shows, every three otherwise, unless they're turned off in Settings. A timer
/// that rings says so, as the iPhone's Timer does when it's done, in place of macOS's own alert:
/// while the notch is on, with Accessibility, that alert is stopped as it shows, and Glance rings
/// with the timer's chime instead (see `TimerChime`), until it's stopped or repeated in the notch.
/// Otherwise macOS's alert chimes beside it, and stopping or repeating it in the notch stops or
/// repeats macOS's alert, and the other way round.
///
/// While a timer shows, the menu bar's own is taken out, through Accessibility, so it isn't shown
/// twice, unless Hide in menu bar is off. They're paused, resumed, cancelled, started again and
/// reset with Clock's own buttons for them (see `control(_:)`).
@MainActor
final class ClockActivity: ObservableObject {
    static let shared = ClockActivity()

    @Published private(set) var timer: NotchTimer.State?
    /// Its label, as named in Clock; none if it wasn't given one.
    @Published private(set) var timerTitle: String?
    @Published private(set) var stopwatch: Stopwatch?
    /// A restart stays beside its Stop control until Clock confirms it, or the person retries.
    enum RepeatState {
        case idle, pending, failed

        var status: String? {
            switch self {
            case .idle: nil
            case .pending: String(localized: "Restarting…")
            case .failed: String(localized: "Couldn't restart")
            }
        }
    }
    @Published private(set) var repeatState = RepeatState.idle
    /// The timer that rang last, while it says so, to start it again, and when it rang.
    /// Its alert stays out of sight for as long as the notch says it's rung, to be answered from there.
    @Published private(set) var rang: (length: TimeInterval, title: String?, date: Date)? {
        didSet {
            if rang == nil { repeatState = .idle }
            if rang != nil, !benched, UserDefaults.standard.bool(forKey: Preferences.notchEnabled) {
                NotificationWindow.shared.hold(.timer)
            } else if rang == nil, !benched {
                NotificationWindow.shared.letGo(.timer)
            }
        }
    }
    /// Rung in place of macOS's alert, when it's taken away.
    private let chime = TimerChime()
    /// When the timer whose alert Glance stopped, to ring itself, rang: macOS notes it as answered.
    private var silenced: Date?
    /// The identifier in Clock of the timer that rang last.
    private var rangID: String?
    /// Reads again the moment the timer showing ends, so its ring is caught as it starts.
    private var ringCheck: Task<Void, Never>?
    private var repeatTask: Task<Void, Never>?
    private var repeatRequest: UUID?
    /// Whether Glance may press Clock's buttons, which macOS allows only with Accessibility.
    @Published private(set) var canControl = ActivityBench.scene != nil || AXIsProcessTrusted()

    /// Seeded clocks only change their local state, including their ringing alert. They never ask
    /// for Accessibility or answer a real Clock notification.
    private var benched = ActivityBench.scene != nil

    private let activities: Activities
    /// An isolated preview can supply a delayed or failed restart without touching Clock.
    private let repeatAction: (@MainActor (TimeInterval, String?) async -> Found?)?
    private var poll: Timer?
    private var changes: ClockChanges?
    private var lastRead = Date.distantPast
    /// What a press makes of the timer and the stopwatch, shown at once, until macOS's own says so,
    /// or for a few seconds, if Clock never does.
    private var expectedTimer: (state: NotchTimer.State?, until: Date)?
    private var expectedStopwatch: (state: Stopwatch?, until: Date)?
    /// When a timer last rang, so each rings once.
    private var lastRing: Date?
    /// Clock, opened hidden by Glance, kept open a while for the next press, and quit after.
    private var openedClock = false
    private var quitClock: Task<Void, Never>?
    /// The timer showing's id, which Clock knows it by.
    private var shownID: String?
    /// When to look for the menu bar's own timer again, to take it out.
    private var nextHide = Date.distantPast

    /// Where macOS keeps its timers and stopwatch.
    private static let domain = "com.apple.mobiletimerd" as CFString
    /// The menu bar's own name for its timer.
    static let menuExtra = "com.apple.menuextra.timer"

    init(activities: Activities? = nil, repeatAction: (@MainActor (TimeInterval, String?) async -> Found?)? = nil) {
        self.activities = activities ?? .shared
        self.repeatAction = repeatAction
        if repeatAction != nil {
            benched = true
            canControl = true
        }
    }

    func start() {
        guard poll == nil, !benched else { return }
        // Every second while one shows; every three otherwise, which is soon enough to notice one start.
        let poll = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.timer != nil || self.stopwatch != nil || Date.now.timeIntervalSince(self.lastRead) > 2.9 else { return }
                self.read()
            }
        }
        poll.tolerance = 0.2
        RunLoop.main.add(poll, forMode: .common)
        self.poll = poll
        // And as soon as Clock keeps something new.
        changes = ClockChanges { [weak self] in self?.read() }
        // Chosen for the notch or the menu bar, they come or go at once.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.readWith != Self.shown else { return }
                self.read()
            }
        }
        read()
    }

    /// Whether the notch shows the timer and the stopwatch.
    private static var shown: [Bool] {
        [Preferences.activityClockTimers, Preferences.activityStopwatch].map { UserDefaults.standard.bool(forKey: $0) && LiveActivityPlace.allows($0) }
    }
    /// What that was as they were last read.
    private var readWith: [Bool] = []

    private func read() {
        guard !benched else { return }
        lastRead = .now
        readWith = Self.shown
        let defaults = UserDefaults.standard
        CFPreferencesAppSynchronize(Self.domain)
        let timers =
            defaults.bool(forKey: Preferences.activityClockTimers) && LiveActivityPlace.allows(Preferences.activityClockTimers, in: defaults)
            ? Self.kept("MTTimers") : []
        let current = Self.timer(in: timers)
        var nextTimer = current?.state
        shownID = current?.id
        if current?.title != timerTitle { timerTitle = current?.title }
        if let expected = expectedTimer {
            if Date.now < expected.until, !Self.alike(nextTimer, expected.state) {
                nextTimer = expected.state
            } else {
                expectedTimer = nil
            }
        }
        if nextTimer != timer { timer = nextTimer }
        noticeRing(in: timers)
        if case .running(let until, _) = nextTimer, until.timeIntervalSinceNow < 1.5, ringCheck == nil {
            ringCheck = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(max(until.timeIntervalSinceNow, 0) + 0.1))
                // macOS notes it rang a moment after it ends.
                for _ in 0..<5 where self?.rang == nil {
                    self?.read()
                    try? await Task.sleep(for: .milliseconds(150))
                }
                self?.ringCheck = nil
            }
        }

        var nextStopwatch =
            defaults.bool(forKey: Preferences.activityStopwatch) && LiveActivityPlace.allows(Preferences.activityStopwatch, in: defaults)
            ? Stopwatch.current(in: Self.kept("MTStopwatches")) : nil
        if let expected = expectedStopwatch {
            if Date.now < expected.until, !Stopwatch.alike(nextStopwatch, expected.state) {
                nextStopwatch = expected.state
            } else {
                expectedStopwatch = nil
            }
        }
        if nextStopwatch != stopwatch { stopwatch = nextStopwatch }

        let trusted = AXIsProcessTrusted()
        if trusted != canControl { canControl = trusted }
        if nextTimer != nil, defaults.bool(forKey: Preferences.clockTimerHidesMenuBar), Date.now >= nextHide {
            nextHide = .now + 3
            Self.hideMenuBarTimer()
        }
    }

    private static func kept(_ key: String) -> [[String: Any]] {
        (CFPreferencesCopyAppValue(key as CFString, domain) as? [String: Any])?[key] as? [[String: Any]] ?? []
    }

    /// A timer macOS keeps: how it stands, the id Clock knows it by, and its label.
    typealias Found = (state: NotchTimer.State, id: String?, title: String?)

    /// The timer to show of those macOS keeps: the running one ending first; otherwise the one
    /// paused last. Its label is the one given it in Clock; Clock's placeholder for an unnamed one
    /// isn't.
    static func timer(in kept: [[String: Any]], at now: Date = .now) -> Found? {
        var running: (until: Date, total: TimeInterval, id: String?, title: String?)?
        var paused: (left: TimeInterval, total: TimeInterval, changed: Date, id: String?, title: String?)?
        for entry in kept {
            guard let timer = entry["$MTTimer"] as? [String: Any], let total = timer["MTTimerDuration"] as? TimeInterval else { continue }
            let fire = timer["MTTimerFireTime"] as? [String: Any]
            let id = timer["MTTimerID"] as? String
            let title = title(of: timer)
            switch timer["MTTimerState"] as? Int {
            // Running: when it ends.
            case 3:
                guard let until = (fire?["$MTTimerDate"] as? [String: Any])?["MTTimerTimeDate"] as? Date, until > now else { continue }
                if running.map({ until < $0.until }) ?? true { running = (until, total, id, title) }
            // Paused: what's left.
            case 2:
                guard let left = (fire?["$MTTimerTimeInterval"] as? [String: Any])?["MTTimerTimeInterval"] as? TimeInterval, left > 0 else {
                    continue
                }
                let changed = timer["MTTimerLastModifiedDate"] as? Date ?? .distantPast
                if paused.map({ changed > $0.changed }) ?? true { paused = (left, total, changed, id, title) }
            default: continue
            }
        }
        if let running {
            return (.running(until: running.until, total: max(running.total, running.until.timeIntervalSince(now))), running.id, running.title)
        }
        if let paused { return (.paused(left: paused.left, total: max(paused.total, paused.left)), paused.id, paused.title) }
        return nil
    }

    private static func title(of timer: [String: Any]) -> String? {
        (timer["MTTimerTitle"] as? String)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty || $0 == "CURRENT_TIMER" ? nil : $0 }
    }

    /// The timer that rang last of those macOS keeps, and when: the moment it ends, macOS stops it
    /// and notes when it rang.
    static func lastRung(in kept: [[String: Any]]) -> Rung? {
        kept.compactMap { entry -> Rung? in
            guard let timer = entry["$MTTimer"] as? [String: Any], let fired = timer["MTTimerFiredDate"] as? Date,
                let length = timer["MTTimerDuration"] as? TimeInterval
            else { return nil }
            // Once its alert is stopped or closed, macOS notes when.
            let dismissed = (timer["MTTimerDismissedDate"] as? Date).map { $0 >= fired } ?? false
            let tone = ((timer["MTTimerSound"] as? [String: Any])?["$MTSound"] as? [String: Any])?["MTSoundToneID"] as? String
            return Rung(date: fired, length: length, title: title(of: timer), dismissed: dismissed, tone: tone, id: timer["MTTimerID"] as? String)
        }
        .max { $0.date < $1.date }
    }

    /// A timer that rang: when, its length and label, whether its alert has been answered, the tone it
    /// rings with, as macOS names it ("system:Radial"), and its identifier in Clock.
    struct Rung {
        var date: Date
        var length: TimeInterval
        var title: String?
        var dismissed: Bool
        var tone: String?
        var id: String?
    }

    /// A timer that has just rung says so, as the iPhone's does: once, and only if it rang just now,
    /// not one that rang before Glance looked.
    private func noticeRing(in timers: [[String: Any]]) {
        guard let rung = Self.lastRung(in: timers) else { return }
        defer { lastRing = rung.date }
        // Stopped or repeated in macOS's own alert: no longer said here either; unless it was Glance
        // that stopped it, to ring in its place.
        if let rang, rung.date == rang.date, rung.dismissed, silenced != rung.date, repeatState == .idle {
            self.rang = nil
            chime.stop()
            activities.dismiss(.timerDone)
            return
        }
        guard let lastRing, rung.date > lastRing, Date.now.timeIntervalSince(rung.date) < 30, !rung.dismissed else { return }
        say(rung)
        ringInstead(of: rung)
    }

    private func say(_ rung: Rung) {
        if rang?.date != rung.date {
            repeatTask?.cancel()
            repeatTask = nil
            repeatRequest = nil
            repeatState = .idle
            // A failed or pending repeat may have outlived its expiry callback. Retire its
            // presentation before its buttons can address this newer ring; other kinds stay queued.
            if rang != nil { activities.dismiss(.timerDone) }
        }
        rang = (rung.length, rung.title, rung.date)
        rangID = rung.id
        let name = rung.title ?? String(localized: "Timer")
        var alert = NotchAlert(kind: .timerDone, content: .timerDone(length: rung.length, name: name), spoken: String(localized: "\(name) done"), stays: true)
        // Rung and said, it goes by itself, its chime with it, as Stop would put it away.
        alert.expires = Self.ringsFor
        let alertID = alert.id
        alert.expired = { [weak self] in
            guard let self else { return }
            guard rang?.date == rung.date else {
                activities.dismiss(id: alertID)
                return
            }
            // An accepted command owns its lifetime. Neither a slow reply nor a failed restart
            // takes away the person's chance to stop or retry it when the old deadline arrives.
            guard repeatState == .idle else { return }
            dismissRing()
        }
        activities.post(alert)
    }

    /// How long a timer that's done is said, ringing, before it goes by itself: long enough to reach
    /// Repeat.
    static let ringsFor: TimeInterval = 10

    // MARK: At the bench (see `ActivityBench`)

    func bench(timer next: NotchTimer.State?) {
        benched = true
        canControl = true
        timer = next
    }

    func bench(stopwatch next: Stopwatch?) {
        benched = true
        canControl = true
        stopwatch = next
    }

    /// Rings as a timer does, with Clock's first sound.
    func benchRing(length: TimeInterval, title: String? = nil) {
        benched = true
        canControl = true
        timer = nil
        say(Rung(date: .now, length: length, title: title, dismissed: false, tone: nil))
        chime.play(tone: nil)
    }

    /// While the notch is on, with Accessibility, macOS's alert for the timer that has just rung is
    /// stopped as it shows, which stops its chime, and the notch rings in its place, with the same
    /// tone: its notification, or since macOS 27.3 its card in the menu bar (see `ClockMenuBar`). If
    /// it never shows, macOS's own rings as before.
    private func ringInstead(of rung: Rung) {
        guard AXIsProcessTrusted(), UserDefaults.standard.bool(forKey: Preferences.notchEnabled) else { return }
        silenced = rung.date
        Task { @MainActor in
            // It shows a moment after the timer ends.
            for _ in 0..<40 {
                // Answered in the notch meanwhile.
                guard rang?.date == rung.date else { return }
                if await Self.dismissInMenuBar(rung.id, opening: false) || Self.answerAlert(.stop, title: rung.title) {
                    // Stopped in the notch as it was answered, it's not to ring any more.
                    if rang?.date == rung.date { chime.play(tone: rung.tone) }
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            silenced = nil
        }
    }

    // MARK: Pressing Clock's buttons

    /// Pauses or resumes the timer showing, as its own button in Clock does: macOS lets no other app
    /// do it. It shows paused or running at once, as Clock will have it. Without Accessibility, macOS
    /// asks for it, in its own words, with a way to its settings.
    func toggleTimer() {
        guard let timer, allowed() else { return }
        switch timer {
        case .running(let until, let total): expect(timer: .paused(left: max(until.timeIntervalSinceNow, 0), total: total))
        case .paused(let left, let total): expect(timer: .running(until: .now + left, total: total))
        }
        control(.toggleTimer)
    }

    func cancelTimer() {
        guard timer != nil, allowed() else { return }
        expect(timer: nil)
        control(.cancelTimer)
    }

    /// Repeat is complete only when Clock reports a new running timer. An acknowledged press on
    /// an old notification is not enough; retry through Clock's editor if it didn't start anything.
    func repeatTimer() {
        guard let rang, repeatRequest == nil else { return }
        guard allowed() else {
            setRepeatState(.failed)
            return
        }
        if benched, repeatAction == nil {
            self.rang = nil
            chime.stop()
            activities.dismiss(.timerDone)
            timerTitle = rang.title
            expect(timer: .running(until: .now + rang.length, total: rang.length))
            return
        }
        let request = UUID()
        repeatRequest = request
        setRepeatState(.pending)
        repeatTask = Task { @MainActor in
            defer {
                if repeatRequest == request {
                    repeatTask = nil
                    repeatRequest = nil
                }
            }
            guard !Task.isCancelled else { return }
            let started: Found?
            if let repeatAction {
                started = await repeatAction(rang.length, rang.title)
            } else {
                CFPreferencesAppSynchronize(Self.domain)
                let before = Self.kept("MTTimers")
                started = await Self.performTimerRepeat(
                    notification: { Self.answerAlert(.again, title: rang.title) },
                    editor: { await self.performControl(.repeatTimer(length: rang.length, title: rang.title), timer: nil) },
                    readBack: { wait in
                        await Self.waitForRepeatedTimer(length: rang.length, title: rang.title, before: before, wait: wait)
                    })
            }
            guard !Task.isCancelled, repeatRequest == request, self.rang?.date == rang.date else { return }
            guard let started else {
                setRepeatState(.failed)
                return
            }
            self.rang = nil
            chime.stop()
            activities.dismiss(.timerDone)
            expectedTimer = nil
            shownID = started.id
            timerTitle = started.title
            timer = started.state
        }
    }

    private func setRepeatState(_ state: RepeatState) {
        repeatState = state
        guard !benched, let status = state.status else { return }
        let spoken = state == .failed ? String(localized: "Couldn't restart the timer. Try Repeat again or open Clock.") : status
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// The timer that rang, no longer said, and its chime stopped: macOS's own alert for it, or the
    /// notch's in its place.
    func dismissRing() {
        guard let rang else { return }
        repeatTask?.cancel()
        repeatTask = nil
        repeatRequest = nil
        self.rang = nil
        chime.stop()
        activities.dismiss(.timerDone)
        guard !benched, AXIsProcessTrusted() else { return }
        _ = Self.answerAlert(.stop, title: rang.title)
        let id = rangID
        Task { _ = await Self.dismissInMenuBar(id, opening: true) }
    }

    /// Dismisses a timer that's over in the menu bar, where macOS 27.3 says so, off the thread that
    /// draws the notch. One dismissed already has nothing there to press.
    private static func dismissInMenuBar(_ id: String?, opening: Bool) async -> Bool {
        guard let id else { return false }
        return await Task.detached(priority: .userInitiated) { await ClockMenuBar.press(ClockMenuBar.dismiss, timer: id, opening: opening && !isDismissed(id)) }.value
    }

    /// Whether Clock has a timer by this identifier.
    nonisolated static func isTimer(_ id: String) -> Bool {
        entries().contains { ($0["MTTimerID"] as? String)?.caseInsensitiveCompare(id) == .orderedSame }
    }

    /// Whether a timer that rang has been dismissed, in Clock's own record.
    private nonisolated static func isDismissed(_ id: String) -> Bool {
        guard let timer = entries().first(where: { $0["MTTimerID"] as? String == id }), let fired = timer["MTTimerFiredDate"] as? Date else { return true }
        return (timer["MTTimerDismissedDate"] as? Date).map { $0 >= fired } ?? false
    }

    private nonisolated static func entries() -> [[String: Any]] {
        let domain = "com.apple.mobiletimerd" as CFString
        CFPreferencesAppSynchronize(domain)
        let kept = CFPreferencesCopyAppValue("MTTimers" as CFString, domain) as? [String: Any]
        return (kept?["MTTimers"] as? [[String: Any]] ?? []).compactMap { $0["$MTTimer"] as? [String: Any] }
    }

    /// Clock's alert for a timer that has rung, in Notification Center, answered as its own buttons
    /// do: Repeat, or Stop, which stops its chime. Named in the system's language; in another than
    /// English, found by their place, between Show Details and Close. Whether it was there.
    private static func answerAlert(_ button: AlertButton, title: String?) -> Bool {
        let alerts = SystemNotices.showing(from: SystemNotices.name(of: Self.clock))
        // The one for this timer, by its label, when it has one.
        let alert =
            alerts.first { alert in
                title.map { SystemNotices.words(of: alert).hasSuffix($0) } ?? true
            } ?? alerts.first
        guard let alert else { return false }
        // Show Details, Repeat, Stop and Close.
        return button == .again
            ? SystemNotices.press("Repeat", fromEnd: 3, on: alert) : SystemNotices.press("Stop", fromEnd: 2, on: alert)
    }

    /// Starts or stops the stopwatch, as its Start and Stop button does.
    func startStopStopwatch() {
        guard let stopwatch, allowed() else { return }
        let elapsed = stopwatch.elapsed()
        expect(stopwatch: stopwatch.isRunning ? .stopped(elapsed: elapsed) : .running(since: .now - elapsed))
        control(.stopwatch(identifiers: ["StartStopButton"]))
    }

    /// Back to 0:00, shown at once. While it runs, it starts over and keeps running: Clock's Lap
    /// would change nothing the notch shows, so it's stopped, reset and started again with Clock's
    /// own buttons. Stopped, it's reset, as its Reset button does.
    func resetStopwatch() {
        guard let stopwatch, allowed() else { return }
        guard stopwatch.isRunning else {
            expect(stopwatch: nil)
            return control(.stopwatch(identifiers: ["LapResetButton"]))
        }
        // At 0:00 for the moment Clock takes to press its three buttons, so it doesn't step back once
        // Clock's own start is read; expected long enough for Clock to be opened first.
        expect(stopwatch: .running(since: .now + 0.6), for: 8)
        control(.stopwatch(identifiers: ["StartStopButton", "LapResetButton", "StartStopButton"]))
    }

    private func allowed() -> Bool {
        if benched { return true }
        let allowed = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        if allowed != canControl { canControl = allowed }
        return allowed
    }

    private func expect(timer next: NotchTimer.State?) {
        expectedTimer = (next, .now + 4)
        timer = next
    }

    private func expect(stopwatch next: Stopwatch?, for seconds: TimeInterval = 4) {
        expectedStopwatch = (next, .now + seconds)
        stopwatch = next
    }

    /// Both running, both paused, or both gone.
    private static func alike(_ a: NotchTimer.State?, _ b: NotchTimer.State?) -> Bool {
        switch (a, b) {
        case (nil, nil), (.running?, .running?), (.paused?, .paused?): true
        default: false
        }
    }

    private enum Control {
        case toggleTimer, cancelTimer
        case repeatTimer(length: TimeInterval, title: String?)
        /// The stopwatch's buttons, one after another, by the names Clock gives them in any language.
        case stopwatch(identifiers: [String])
    }

    private static let clock = URL(fileURLWithPath: "/System/Applications/Clock.app")
    private static let clockID = "com.apple.clock"
    private static let repeatLog = Logger(subsystem: "dev.vibe.Glance", category: "clockRepeat")

    /// Clock is opened, hidden, if it isn't already, and shown for a moment, without coming forward,
    /// as its buttons answer only then; then hidden again. Its window comes and goes behind every
    /// other. If Glance opened it, it's kept open half a minute, so the next press is as quick, then
    /// quit.
    private func control(_ control: Control) {
        guard !benched else { return }
        let id = shownID
        let timerExpectation = expectedTimer?.until
        let stopwatchExpectation = expectedStopwatch?.until
        Task { @MainActor in
            let pressed = await performControl(control, timer: id)
            if !pressed {
                // A failed older request must not discard a newer button press's prediction.
                switch control {
                case .toggleTimer, .cancelTimer, .repeatTimer:
                    if expectedTimer?.until == timerExpectation { expectedTimer = nil }
                case .stopwatch:
                    if expectedStopwatch?.until == stopwatchExpectation { expectedStopwatch = nil }
                }
            }
            read()
        }
    }

    private func performControl(_ control: Control, timer id: String?) async -> Bool {
        guard !Task.isCancelled else { return false }
        quitClock?.cancel()
        if NSRunningApplication.runningApplications(withBundleIdentifier: Self.clockID).isEmpty {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.hides = true
            config.addsToRecentItems = false
            _ = try? await NSWorkspace.shared.openApplication(at: Self.clock, configuration: config)
            openedClock = true
        }
        var pressed = false
        if !Task.isCancelled, let clock = NSRunningApplication.runningApplications(withBundleIdentifier: Self.clockID).first {
            pressed = await Self.press(control, timer: id, in: clock)
            // A different editor length or unavailable action is left for the person to resolve.
            if !Task.isCancelled, !pressed, case .repeatTimer = control {
                openedClock = false
                clock.unhide()
                clock.activate()
            }
        }
        if openedClock {
            quitClock?.cancel()
            quitClock = Task { @MainActor in
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                openedClock = false
                // Unless it has been brought forward since, to be used.
                let clock = NSRunningApplication.runningApplications(withBundleIdentifier: Self.clockID).first
                if clock?.isHidden == true { clock?.terminate() }
            }
        }
        return pressed
    }

    /// Read-back is authoritative even when AX accepted a command. An unchanged timer that was
    /// already running before Repeat isn't confirmation of another one being started.
    static func repeatedTimer(in kept: [[String: Any]], before: [[String: Any]], length: TimeInterval, title: String?, at now: Date = .now) -> Found? {
        let previous = before.compactMap { timer(in: [$0], at: now) }
        return kept.compactMap { timer(in: [$0], at: now) }.first { candidate in
            guard case .running(let until, let total) = candidate.state, total == length, candidate.title == title else { return false }
            return !previous.contains { old in
                guard case .running(let oldUntil, _) = old.state else { return false }
                return old.id == candidate.id && oldUntil == until
            }
        }
    }

    static func performTimerRepeat(
        notification: () -> Bool, editor: () async -> Bool, readBack: (_ wait: Bool) async -> Found?
    ) async -> Found? {
        guard !Task.isCancelled else { return nil }
        let accepted = notification()
        repeatLog.info("Notification Repeat acknowledged: \(accepted)")
        let notified = await readBack(accepted)
        guard !Task.isCancelled else { return nil }
        if let notified {
            repeatLog.info("Notification Repeat confirmed by Clock")
            return notified
        }
        let editorAccepted = await editor()
        repeatLog.info("Editor Start acknowledged: \(editorAccepted)")
        guard !Task.isCancelled else { return nil }
        let started = await readBack(true)
        guard !Task.isCancelled else { return nil }
        repeatLog.info("Editor restart confirmed by Clock: \(started != nil)")
        return started
    }

    private static func waitForRepeatedTimer(length: TimeInterval, title: String?, before: [[String: Any]], wait: Bool) async -> Found? {
        for attempt in 0..<(wait ? 20 : 1) {
            guard !Task.isCancelled else { return nil }
            CFPreferencesAppSynchronize(domain)
            if let started = repeatedTimer(in: kept("MTTimers"), before: before, length: length, title: title) { return started }
            if attempt < 19, wait { try? await Task.sleep(for: .milliseconds(100)) }
        }
        return nil
    }

    /// Presses the button in Clock, with Clock shown for the moment it takes. Whether it succeeded.
    private static func press(_ control: Control, timer id: String?, in clock: NSRunningApplication) async -> Bool {
        let app = AXUIElementCreateApplication(clock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        // Its window, once it's open.
        var window: AXUIElement?
        for _ in 0..<30 {
            guard !Task.isCancelled else { return false }
            window = (value(app, kAXWindowsAttribute) as? [AXUIElement])?.first
            if window != nil { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let window, !Task.isCancelled else { return false }
        let hidden = clock.isHidden
        if hidden {
            AXUIElementSetAttributeValue(app, kAXHiddenAttribute as CFString, kCFBooleanFalse)
            try? await Task.sleep(for: .milliseconds(150))
        }
        let pressed = await press(control, timer: id, in: window)
        try? await Task.sleep(for: .milliseconds(250))
        if hidden { AXUIElementSetAttributeValue(app, kAXHiddenAttribute as CFString, kCFBooleanTrue) }
        return pressed
    }

    /// A restart depends on every earlier command succeeding: if Stop fails, LapReset would
    /// record a lap instead of resetting. The action is injected so this sequence can be checked
    /// against a fake clock without launching or controlling the real app.
    static func performStopwatchCommands(_ identifiers: [String], action: (String, Int) async -> AXError) async -> Bool {
        guard !identifiers.isEmpty else { return false }
        for (index, identifier) in identifiers.enumerated() {
            guard await action(identifier, index) == .success else { return false }
        }
        return true
    }

    /// Clock's picker is an AXGroup. Its buttons can have a wrapper group with the same identifier,
    /// which must not be mistaken for the actionable element.
    enum ControlTarget {
        case timerPicker, button(String)

        func matches(identifier: String?, role: String?) -> Bool {
            switch self {
            case .timerPicker: identifier == "TimePicker" && role == kAXGroupRole
            case .button(let target): identifier == target && role != nil && role != kAXGroupRole
            }
        }
    }

    private static func press(_ control: Control, timer id: String?, in window: AXUIElement) async -> Bool {
        guard !Task.isCancelled else { return false }
        func identified(_ target: ControlTarget) -> (AXUIElement) -> Bool {
            { target.matches(identifier: value($0, kAXIdentifierAttribute) as? String, role: value($0, kAXRoleAttribute) as? String) }
        }
        switch control {
        case .toggleTimer, .cancelTimer:
            let row = await onAnyPage(in: window) {
                value($0, kAXRoleAttribute) as? String == kAXGroupRole && id != nil && value($0, kAXIdentifierAttribute) as? String == id
            }
            guard let row else { return false }
            if case .toggleTimer = control {
                // The button on its row: Pause, or Resume.
                let button = (value(row, kAXChildrenAttribute) as? [AXUIElement] ?? []).first {
                    value($0, kAXRoleAttribute) as? String == kAXButtonRole
                }
                guard let button else { return false }
                return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
            } else {
                // Its row's own action, which takes the timer away.
                var actions: CFArray?
                AXUIElementCopyActionNames(row, &actions)
                guard let remove = (actions as? [String])?.first(where: { $0.hasPrefix("Name:") }) else { return false }
                return AXUIElementPerformAction(row, remove as CFString) == .success
            }
        case .repeatTimer(let length, let title):
            // Clock keeps the length last started; its Start beside it starts it again.
            guard let picker = await onAnyPage(in: window, find: identified(.timerPicker)),
                (value(picker, kAXValueAttribute) as? String).flatMap(seconds) == length,
                let parent = value(picker, kAXParentAttribute)
            else { return false }
            let group = parent as! AXUIElement
            guard !Task.isCancelled else { return false }
            if let label = find(in: group, where: { value($0, kAXRoleAttribute) as? String == kAXTextFieldRole }) {
                let current = (value(label, kAXValueAttribute) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if current != (title ?? "") {
                    let result = AXUIElementSetAttributeValue(label, kAXValueAttribute as CFString, (title ?? "") as CFString)
                    repeatLog.info("Editor label write AX result: \(result.rawValue)")
                    guard result == .success else { return false }
                    // Changing the label rebuilds Clock's SwiftUI controls; don't press the old Start.
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
            guard !Task.isCancelled,
                let freshPicker = find(in: window, where: identified(.timerPicker)),
                (value(freshPicker, kAXValueAttribute) as? String).flatMap(seconds) == length,
                let freshParent = value(freshPicker, kAXParentAttribute)
            else { return false }
            let freshGroup = freshParent as! AXUIElement
            if let label = find(in: freshGroup, where: { value($0, kAXRoleAttribute) as? String == kAXTextFieldRole }) {
                let actual = (value(label, kAXValueAttribute) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                repeatLog.info("Editor label read-back matches: \(actual == (title ?? ""))")
                guard actual == (title ?? "") else { return false }
            } else if title != nil {
                return false
            }
            guard let start = find(in: freshGroup, where: identified(.button("PauseResumeButton"))) else { return false }
            return AXUIElementPerformAction(start, kAXPressAction as CFString) == .success
        case .stopwatch(let identifiers):
            return await performStopwatchCommands(identifiers) { identifier, index in
                // Each found again once Clock has answered the last: it makes its buttons anew.
                if index > 0 { try? await Task.sleep(for: .milliseconds(150)) }
                guard let button = await onAnyPage(in: window, find: identified(.button(identifier))) else { return .noValue }
                return AXUIElementPerformAction(button, kAXPressAction as CFString)
            }
        }
    }

    /// "00:05:00", as Clock's picker reads, in seconds.
    static func seconds(_ reading: String) -> TimeInterval? {
        let parts = reading.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 3 else { return nil }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }

    /// What's looked for, on the page it's on, which Clock is turned to if it's on another.
    private static func onAnyPage(in window: AXUIElement, find match: @escaping (AXUIElement) -> Bool) async -> AXUIElement? {
        if let found = find(in: window, where: match) { return found }
        // Its pages are the toolbar's choices.
        let pages = findAll(in: window) { value($0, kAXRoleAttribute) as? String == kAXRadioButtonRole }
        for page in pages {
            guard !Task.isCancelled else { return nil }
            guard AXUIElementPerformAction(page, kAXPressAction as CFString) == .success else { continue }
            try? await Task.sleep(for: .milliseconds(200))
            if let found = find(in: window, where: match) { return found }
        }
        return nil
    }

    private static func value(_ element: AXUIElement, _ name: String) -> AnyObject? {
        SystemNotices.value(element, name)
    }

    private static func find(in element: AXUIElement, where match: (AXUIElement) -> Bool) -> AXUIElement? {
        findAll(in: element, where: match).first
    }

    private static func findAll(in element: AXUIElement, where match: (AXUIElement) -> Bool) -> [AXUIElement] {
        SystemNotices.findAll(in: element, where: match)
    }

    /// Takes the menu bar's own timer out, as its menu's Remove from Menu Bar does: the notch shows
    /// it. macOS keeps that choice; the timer comes back to the menu bar from its settings.
    private static func hideMenuBarTimer() {
        guard AXIsProcessTrusted(),
            let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first
        else { return }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        // Never kept waiting by the menu bar.
        AXUIElementSetMessagingTimeout(app, 0.1)
        guard let bar = value(app, kAXExtrasMenuBarAttribute) else { return }
        let groups = value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []
        let items = groups.flatMap { [$0] + (value($0, kAXChildrenAttribute) as? [AXUIElement] ?? []) }
        guard let item = items.first(where: { value($0, kAXIdentifierAttribute) as? String == menuExtra }) else { return }
        var actions: CFArray?
        AXUIElementCopyActionNames(item, &actions)
        // Its own action, named in the system's language, beside Press and Show Menu.
        guard let remove = (actions as? [String])?.first(where: { $0.hasPrefix("Name:") }) else { return }
        AXUIElementPerformAction(item, remove as CFString)
    }
}

/// Says when Clock's timers or stopwatch change: macOS tells every app observing another's settings,
/// 50 ms after Clock's button was pressed (measured 2026-12-19).
private final class ClockChanges: NSObject {
    private static let keys = ["MTTimers", "MTStopwatches"]
    private let defaults = UserDefaults(suiteName: "com.apple.mobiletimerd")
    private let changed: @MainActor () -> Void

    init(_ changed: @escaping @MainActor () -> Void) {
        self.changed = changed
        super.init()
        for key in Self.keys { defaults?.addObserver(self, forKeyPath: key, options: [], context: nil) }
    }

    deinit {
        for key in Self.keys { defaults?.removeObserver(self, forKeyPath: key) }
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async { [changed] in MainActor.assumeIsolated { changed() } }
    }
}
