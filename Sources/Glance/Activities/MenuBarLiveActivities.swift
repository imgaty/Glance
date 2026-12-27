//
//  MenuBarLiveActivities.swift
//  Glance
//
//  Created by Gaty on 07/11/2026.
//

import AppKit
import ApplicationServices

/// Hides macOS's own Live Activities in the menu bar while the notch shows Live Activities, and
/// brings them back the moment it no longer does: Menu Bar chosen, the notch turned off, or Glance
/// quitting, unless only to be opened again (see `stop`). Their apps go on MenuBarAgent's list of apps it leaves out (see `MenuBarDenyList`),
/// which it follows at once, both ways, a Live Activity already under way included: the apps Glance
/// knows, and any other whose pill shows while hiding, remembered from then on, but those that
/// would leave something showing nowhere (see `kept`). AirDrop's comes back while a request waits
/// for an answer (see `AirDropRequests`).
///
/// Earlier versions turned off the apps' switches in System Settings > Menu Bar > Live Activities
/// instead. macOS stops a Live Activity whose switch is off, and a switch turned back on brings it
/// back only once the app starts a new one, so a song already playing stayed out of the menu bar
/// after Menu Bar was chosen. The switches they turned off are turned back on through a hidden
/// System Settings, and none is turned off again.
@MainActor
final class MenuBarLiveActivities {
    static let shared = MenuBarLiveActivities()
    /// Whether the notch is where Live Activities show: on, on a display with a notch, with Notch
    /// chosen in Show in.
    var active: () -> Bool = { false }
    private let dependencies: Dependencies
    private var intent: Intent?
    private var retries = RetrySchedule()

    init(dependencies: Dependencies? = nil) {
        self.dependencies = dependencies ?? .system
    }

    private static let pane = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!
    private static let settingsApp = "com.apple.systempreferences"
    /// The switches an earlier version turned off, by the names System Settings shows them by.
    static let turnedOffKey = "menuBarLiveActivitiesTurnedOff"
    /// The apps whose pills showed while hiding, other than those Glance knows.
    static let seenKey = "menuBarLiveActivityApps"

    private var timer: Timer?
    private var working = false
    /// The System Settings Glance has open, hidden, if any: quit with Glance if Glance quits first.
    private static var opened: NSRunningApplication?
    /// Openings of System Settings asked for that haven't come back yet: until one does, nothing
    /// can quit it.
    private static var launching = 0
    /// Set once Glance starts quitting: nothing goes back on the list after that (see `finish`).
    private var stopping = false
    /// Set as Glance quits to be opened again: the list's left as it is, for the new copy to take on.
    private var handingOver = false
    /// Calls of `reconcile` that have returned, to tell when one asked for is over.
    private var passes = 0
    private var settingObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    /// How long System Settings' switches are waited for.
    private nonisolated static let patience: Duration = .seconds(20)

    /// Now Playing's pill's app.
    nonisolated static let nowPlayingPill = "com.apple.MediaRemoteUIService"
    /// Screenshot's pill's app.
    nonisolated static let capture = "com.apple.screencaptureui"
    /// Clock's pill's app.
    nonisolated static let clockPill = "com.apple.ClockAngel"
    nonisolated static let voiceMemos = "com.apple.VoiceMemos"
    nonisolated static let musicRecognition = "com.apple.musicrecognition.mac"
    nonisolated static let shortcutsPill = "com.apple.WorkflowKit.ShortcutsViewService"
    nonisolated static let airDrop = "com.apple.Sharing.AirDropUI"
    /// macOS 27.4's own pill of the apps that control the Mac, or read its keyboard and mouse (see `AppControl`).
    nonisolated static let controlPill = "com.apple.accessibility.AXVisualSupportAgent"

    /// macOS's own apps whose Live Activities the notch shows, or follows when they're begun
    /// elsewhere: on the list from the start, before any pill of theirs has shown.
    nonisolated static let known: Set<String> = [nowPlayingPill, capture, voiceMemos, musicRecognition, shortcutsPill, controlPill]

    /// Glance's own (see `TourSong`).
    nonisolated static let glance = "dev.vibe.Glance"

    /// Pills this never hides: Clock's (see `kept`), and Glance's own; and AirDrop's and a call's, which go on the
    /// list and come off it apart.
    nonisolated static let apart: Set<String> = [clockPill, glance, airDrop, CallLiveActivity.bundle]

    /// The pills left showing. Clock's always: Glance reads a ringing alarm from its pill alone, and
    /// with it hidden the alarm would show nowhere, not even as a notification. The others while
    /// the notch doesn't show what they show, as `Menu Bar` or `Custom` says, so it shows in the menu bar,
    /// unless it's to show nowhere.
    nonisolated static func kept(in defaults: UserDefaults = .standard) -> Set<String> {
        var kept: Set<String> = [clockPill]
        let switches = [
            nowPlayingPill: Preferences.liveActivity, capture: Preferences.activityScreenRecording, voiceMemos: Preferences.activityVoiceMemos,
            musicRecognition: Preferences.activityRecognition, shortcutsPill: Preferences.activityShortcuts, controlPill: Preferences.activityControl,
        ]
        for (pill, key) in switches where !LiveActivityPlace.silences(key, in: defaults) { kept.insert(pill) }
        return kept
    }

    /// The apps hidden while the notch shows Live Activities: those Glance knows, but those kept;
    /// those whose pills have shown with `Notch` chosen, as no switch is theirs; and AirDrop's while
    /// the notch shows AirDrop, or nothing is to.
    nonisolated static func hidden(
        seen: Set<String>, in defaults: UserDefaults = .standard, tours: Bool = tours, tourPill: String? = tourPill
    ) -> Set<String> {
        // The tour shows its own, made up, and none of the Mac's beside them (the user, 2026-12-24).
        if tours { return known.union(seen).subtracting(apart).union([airDrop]).filter { $0 != tourPill } }
        let others = LiveActivityPlace.current(in: defaults) == .notch ? seen : []
        var apps = known.union(others).subtracting(apart).subtracting(kept(in: defaults))
        if MenuBarDenyList.hides(true, in: defaults) { apps.insert(airDrop) }
        return apps
    }

    /// While the welcome tour is open, which shows its own Live Activities, in the notch or in the menu bar.
    nonisolated(unsafe) private(set) static var tours = false
    /// The one of macOS's own pills that shows what the tour has made up (see `TourSong`), if any does now.
    nonisolated(unsafe) private(set) static var tourPill: String?

    /// Nothing changes until hiding has begun, which it never does in a test: the list is the Mac's own.
    func tour(_ isOn: Bool, showing pill: String? = nil) {
        guard timer != nil, isOn != Self.tours || pill != Self.tourPill else { return }
        (Self.tours, Self.tourPill) = (isOn, pill)
        check()
    }

    func start() {
        guard ActivityBench.scene == nil, timer == nil else { return }
        // A new app's pill can show at any moment, and is looked for once the menu bar changes.
        let timer = Timer(timeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { MenuBarLiveActivities.shared.check() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Choosing Notch or Menu Bar, or turning the notch off or on, shows or hides them at once.
        settingObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let shared = MenuBarLiveActivities.shared
                guard shared.currentIntent() != shared.intent else { return }
                shared.check()
            }
        }
        // A request someone sends over AirDrop brings macOS's AirDrop back at once, and its answer
        // hides it again.
        AirDropRequests.shared.changed = { MenuBarLiveActivities.shared.refreshIntent() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { _ = Self.opened?.forceTerminate() }
        }
        // Off a full-screen app, System Settings' window opens where it can be seen.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                MenuBarLiveActivities.shared.retries = RetrySchedule()
                MenuBarLiveActivities.shared.check()
            }
        }
        check()
    }

    /// Puts on the list or takes off it what should be now, at once, then looks for a new app's pill
    /// and switches still to turn back on. Nothing here waits on the thread that draws the notch.
    private func check() {
        guard !stopping else { return }
        refreshIntent()
        guard !working else { return }
        Task { await reconcile() }
    }

    private func currentIntent() -> Intent {
        Intent(hiding: dependencies.hiding(), active: active(), tours: Self.tours, apps: dependencies.apps())
    }

    @discardableResult
    private func refreshIntent() -> Intent {
        let latest = currentIntent()
        intent = latest
        // Needs neither Accessibility nor System Settings, so it never waits on a pass, and every
        // check puts back what someone else took off. Once Glance is quitting, nothing goes back on,
        // and quitting to be opened again leaves the list as it is.
        if !handingOver { dependencies.denyList(stopping ? [] : latest.hidden) }
        return latest
    }

    /// One pass: a pill showing while hiding puts its app on the list too, and the switches an
    /// earlier version turned off are turned back on, waiting longer after each failure.
    func reconcile() async {
        defer { passes &+= 1 }
        refreshIntent()
        guard !working, dependencies.isTrusted() else { return }
        working = true
        defer { working = false }
        if refreshIntent().hidesAny, !stopping { await lookForNewApps() }
        await restoreSwitches()
    }

    /// A pill that shows while hiding, other than those meant to, is an app's Glance didn't know: it
    /// goes on the list at once, and stays known, so it's hidden from the start next time.
    private func lookForNewApps() async {
        let seen = dependencies.seen()
        let new = await dependencies.pills().subtracting(Self.known).subtracting(Self.apart).subtracting(seen)
        guard !new.isEmpty, !stopping else { return }
        dependencies.saveSeen(seen.union(new))
        refreshIntent()
    }

    /// Turns back on, in a hidden System Settings, the switches an earlier version turned off. One
    /// the user turned off stays as it is, as it was never Glance's.
    private func restoreSwitches() async {
        let restoring = retries.due(dependencies.owned(), now: dependencies.now())
        guard !restoring.isEmpty else { return }
        guard let session = await dependencies.openSettings() else {
            retries.finished(restoring, remaining: dependencies.owned(), failed: true, now: dependencies.now())
            return
        }
        var result = SwitchResult(hidden: dependencies.owned())
        for row in session.rows where restoring.contains(row.name) {
            result.record(name: row.name, outcome: await row.turnOn())
            dependencies.saveOwned(result.hidden)
        }
        await session.close()
        retries.finished(restoring, remaining: result.hidden, failed: result.failed, now: dependencies.now())
    }

    /// Whether quitting has anything to wait for: switches still to turn back on, or a System
    /// Settings Glance is opening or has open.
    var unfinished: Bool {
        working || Self.launching > 0 || Self.opened != nil
            || (timer != nil && !dependencies.owned().isEmpty && dependencies.isTrusted())
    }

    /// Glance is quitting: everything comes off the list at once, so macOS's own show again even
    /// if Glance is made to quit straight away, and no pass starts on its own any more, as one
    /// started now would open System Settings after Glance had gone, with nothing left to quit it.
    /// Quitting to be opened again (see `Relaunch`), the list stays as it is: the new copy finds what
    /// it would hide already hidden, and as what Glance added is remembered, it takes them on as its
    /// own, as it does after a Glance that didn't quit cleanly.
    func stop() {
        guard !stopping else { return }
        stopping = true
        handingOver = dependencies.relaunching()
        timer?.invalidate()
        timer = nil
        if let settingObserver { NotificationCenter.default.removeObserver(settingObserver) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        settingObserver = nil
        spaceObserver = nil
        // Quitting doesn't wait out a failure's backoff.
        retries = RetrySchedule()
        if !handingOver { dependencies.denyList([]) }
    }

    /// Glance is quitting, the notch gone: turns back on any switch an earlier version turned off,
    /// then makes sure the System Settings that took is gone. Gives up after `time`; past it, an
    /// opening already asked for still gets `launchTime` to come back, as only then can it be quit.
    func finish(within time: Duration = .seconds(3), launchTime: Duration = .seconds(2)) async {
        stop()
        let clock = ContinuousClock()
        let deadline = clock.now + time
        // Twice: a pass under way may have begun before the switches were due again.
        for _ in 0..<2 where clock.now < deadline {
            let before = passes
            Task { await reconcile() }
            while clock.now < deadline, passes == before || working {
                try? await Task.sleep(for: .milliseconds(20))
            }
            if dependencies.owned().isEmpty { break }
        }
        let last = clock.now + launchTime
        while clock.now < last, Self.launching > 0 {
            try? await Task.sleep(for: .milliseconds(20))
        }
        Self.opened?.forceTerminate()
    }

    /// The apps whose pills show (see `pills()`), looked for once the menu bar changes.
    nonisolated private static let shownPills = MenuBarLook<Set<String>> { _ in false }

    /// The apps whose pills show, in either native menu bar tree.
    nonisolated static func pills() -> Set<String> {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return [] }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var roots = SystemNotices.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let bar = SystemNotices.value(app, kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() { roots.append(bar as! AXUIElement) }
        var pending = roots.map { ($0, 0) }, seen = Set<AXUIElement>(), found = Set<String>()
        let deadline = Date.now.addingTimeInterval(1)
        while let (element, depth) = pending.popLast(), seen.count < 1500, Date.now < deadline {
            guard seen.insert(element).inserted else { continue }
            if let identifier = SystemNotices.value(element, kAXIdentifierAttribute) as? String, identifier.hasPrefix(pillPrefix) {
                found.insert(String(identifier.dropFirst(pillPrefix.count)))
            }
            if depth < 12 { pending += (SystemNotices.value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).map { ($0, depth + 1) } }
        }
        return found
    }

    /// What MenuBarAgent names a Live Activity's pill by, before the app's bundle ID.
    nonisolated static let pillPrefix = "live-activity-pill-"

    /// The section's heading, in the Mac's language, as System Settings words it.
    nonisolated private static var sectionName: String {
        let bundle = Bundle(path: "/System/Library/ExtensionKit/Extensions/ControlCenterSettings.appex")
        return bundle?.localizedString(forKey: "Live Activities", value: "Live Activities", table: "Localizable") ?? "Live Activities"
    }

    /// Opens a separate hidden Settings instance, leaving the user's own window alone.
    private static func openSettings() async -> SettingsSession? {
        guard let settings = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.settingsApp) else { return nil }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        // Beside any the user has open, which may be on another Space, and left as it is.
        configuration.createsNewApplicationInstance = true
        launching += 1
        let instance = try? await NSWorkspace.shared.open([Self.pane], withApplicationAt: settings, configuration: configuration)
        // Kept before it counts as back, so quitting finds one or the other.
        if let instance { opened = instance }
        launching -= 1
        guard let instance else { return nil }
        instance.hide()
        let pid = instance.processIdentifier
        let rows = await Task.detached { () -> [(name: String, box: AXUIElement)] in
            let clock = ContinuousClock()
            let deadline = clock.now + Self.patience
            while clock.now < deadline {
                try? await Task.sleep(for: .milliseconds(250))
                let rows = Self.rows(in: pid)
                if !rows.isEmpty { return rows }
            }
            return []
        }.value
        guard !rows.isEmpty else {
            await quit(instance)
            return nil
        }
        return SettingsSession(
            rows: rows.map { settingRow(name: $0.name, box: $0.box) },
            close: {
                try? await Task.sleep(for: .milliseconds(300))
                await quit(instance)
            })
    }

    /// Quits the System Settings Glance opened, and makes sure it's gone: one still loading can let
    /// the request to quit pass, and would stay open, hidden, for good.
    private static func quit(_ instance: NSRunningApplication) async {
        defer { if opened == instance { opened = nil } }
        instance.terminate()
        for _ in 0..<12 {
            if instance.isTerminated { return }
            try? await Task.sleep(for: .milliseconds(250))
            if !instance.isTerminated { instance.terminate() }
        }
        if !instance.isTerminated { instance.forceTerminate() }
    }

    private nonisolated static func settingRow(name: String, box: AXUIElement) -> SettingsRow {
        SettingsRow(name: name) {
            await Task.detached {
                var state = SystemNotices.value(box, kAXValueAttribute) as? Int
                if state == 1 { return WriteOutcome.unchanged }
                guard state == 0, AXUIElementPerformAction(box, kAXPressAction as CFString) == .success else { return .failed }
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(75))
                    state = SystemNotices.value(box, kAXValueAttribute) as? Int
                    if state == 1 { break }
                }
                return .submitted(confirmed: state == 1)
            }.value
        }
    }

    struct Intent: Equatable, Sendable {
        /// The switch.
        var hiding: Bool
        /// Whether the notch shows Live Activities.
        var active: Bool
        /// The welcome tour shows its own, wherever they're to show: the Mac's never show beside them, with Menu Bar
        /// picked either.
        var tours = false
        /// The apps hidden while hiding (see `hidden(seen:in:)`).
        var apps: Set<String>
        var hidesAny: Bool { hiding && active || tours }
        /// The apps on MenuBarAgent's list now.
        var hidden: Set<String> { hidesAny ? apps : [] }
    }

    /// When each switch still to turn back on may be tried again: a failed pass waits twice as long
    /// as the last before the next, from a minute up to half an hour, so System Settings isn't
    /// opened again and again for nothing.
    struct RetrySchedule {
        private var restoreAfter: [String: Date] = [:]
        private var failures = 0
        private var delay: TimeInterval { min(60 * pow(2, Double(max(failures - 1, 0))), 30 * 60) }

        func due(_ owned: [String], now: Date) -> Set<String> {
            Set(owned.filter { now >= (restoreAfter[$0] ?? .distantPast) })
        }

        mutating func finished(_ restoring: Set<String>, remaining: [String], failed: Bool, now: Date) {
            let unrestored = restoring.contains { remaining.contains($0) }
            failures = failed || unrestored ? failures + 1 : 0
            for name in restoring {
                restoreAfter[name] = remaining.contains(name) ? now + delay : nil
            }
        }
    }

    enum WriteOutcome: Sendable {
        case unchanged, submitted(confirmed: Bool), failed
    }

    struct SettingsRow: Sendable {
        let name: String
        let turnOn: @Sendable () async -> WriteOutcome
    }

    struct SettingsSession {
        let rows: [SettingsRow]
        let close: @MainActor () async -> Void
    }

    struct Dependencies {
        var now: @MainActor () -> Date
        var hiding: @MainActor () -> Bool
        var owned: @MainActor () -> [String]
        var saveOwned: @MainActor ([String]) -> Void
        var isTrusted: @MainActor () -> Bool
        /// The apps hidden while hiding.
        var apps: @MainActor () -> Set<String>
        /// The apps whose pills showed while hiding, other than those Glance knows.
        var seen: @MainActor () -> Set<String>
        var saveSeen: @MainActor (Set<String>) -> Void
        /// The apps whose pills show.
        var pills: @MainActor () async -> Set<String>
        var openSettings: @MainActor () async -> SettingsSession?
        /// Puts these apps on MenuBarAgent's list, and takes off it those Glance put there that
        /// aren't among them.
        var denyList: @MainActor (_ hidden: Set<String>) -> Void = { _ in }
        /// Whether Glance is quitting to be opened again.
        var relaunching: @MainActor () -> Bool = { false }

        @MainActor static var system: Self {
            let seen = { Set(UserDefaults.standard.stringArray(forKey: MenuBarLiveActivities.seenKey) ?? []) }
            return Self(
                now: { .now },
                hiding: { tours || UserDefaults.standard.bool(forKey: Preferences.hideMenuBarLiveActivities) },
                owned: { UserDefaults.standard.stringArray(forKey: MenuBarLiveActivities.turnedOffKey) ?? [] },
                saveOwned: { owned in
                    if owned.isEmpty {
                        UserDefaults.standard.removeObject(forKey: MenuBarLiveActivities.turnedOffKey)
                    } else {
                        UserDefaults.standard.set(owned, forKey: MenuBarLiveActivities.turnedOffKey)
                    }
                },
                isTrusted: { AXIsProcessTrusted() },
                apps: { MenuBarLiveActivities.hidden(seen: seen()) },
                seen: seen,
                saveSeen: { UserDefaults.standard.set($0.sorted(), forKey: MenuBarLiveActivities.seenKey) },
                pills: { await Task.detached { MenuBarLiveActivities.shownPills.read { MenuBarLiveActivities.pills() } }.value },
                openSettings: { await MenuBarLiveActivities.openSettings() },
                denyList: { hidden in
                    // AirDrop's is hidden only while a request would be seen, and none waits for an answer.
                    let wanted = hidden.contains(MenuBarLiveActivities.airDrop), requests = AirDropRequests.shared
                    requests.follow(wanted)
                    MenuBarDenyList(apps: [MenuBarLiveActivities.airDrop])
                        .apply(hiding: MenuBarDenyList.hides(wanted: wanted, requestsSeen: requests.ready, asking: requests.asking))
                    MenuBarDenyList(apps: MenuBarLiveActivities.known.union(seen())).apply(hidden: hidden)
                },
                relaunching: { Relaunch.quitting })
        }
    }

    /// The switches still to turn back on after a pass: one turned on, or found on, is done; one
    /// that failed, or that System Settings didn't list, stays for the next.
    struct SwitchResult {
        var hidden: [String]
        var failed = false

        mutating func record(name: String, outcome: WriteOutcome) {
            switch outcome {
            case .unchanged, .submitted(confirmed: true): hidden.removeAll { $0 == name }
            case .submitted(confirmed: false), .failed: failed = true
            }
        }
    }

    /// Recent systems label the switch itself. Earlier systems place a text label before a
    /// checkbox. In either case, stop at the next heading or section button.
    struct SectionReader {
        let heading: String
        private(set) var inside = false
        private(set) var finished = false
        private var precedingLabel: String?

        mutating func read(role: String, labels: [String], value: String?) -> String? {
            guard !finished else { return nil }
            if !inside {
                inside = role == "AXHeading" && (labels + [value ?? ""]).contains(heading)
                return nil
            }
            switch role {
            case "AXButton", "AXHeading": finished = true
            case "AXStaticText": precedingLabel = value
            case "AXSwitch", "AXCheckBox":
                let name = labels.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? precedingLabel
                precedingLabel = nil
                return name
            default: break
            }
            return nil
        }
    }

    nonisolated private static func rows(in pid: pid_t) -> [(name: String, box: AXUIElement)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var pending = (SystemNotices.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).reversed().map { ($0, 0) }
        var seen = Set<AXUIElement>(), rows: [(name: String, box: AXUIElement)] = []
        var section = SectionReader(heading: sectionName)
        let deadline = Date.now.addingTimeInterval(2)
        while let (element, depth) = pending.popLast(), seen.count < 3000, Date.now < deadline {
            guard seen.insert(element).inserted else { continue }
            let role = SystemNotices.value(element, kAXRoleAttribute) as? String ?? ""
            let relevant = section.inside || role == "AXHeading"
            let labels = relevant ? [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { SystemNotices.value(element, $0) as? String } : []
            let value = relevant ? SystemNotices.value(element, kAXValueAttribute) as? String : nil
            if let name = section.read(role: role, labels: labels, value: value) { rows.append((name, element)) }
            if section.finished { return rows }
            if depth < 40 {
                pending += (SystemNotices.value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).reversed().map { ($0, depth + 1) }
            }
        }
        // A partial tree must not silently count as a complete restore.
        return section.finished ? rows : []
    }
}
