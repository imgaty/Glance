//
//  AlarmActivity.swift
//  Glance
//
//  Created by Gaty on 14/11/2026.
//

import AppKit
import ApplicationServices

struct AlarmShown: Equatable {
    var alarm: AlarmActivity.Alarm
    var sourceAvailable = true
    var pending: AlarmActivity.Action?
    var failure: String?
    /// When it started ringing, the time shown above its name.
    var rangAt: Date?

    func canPerform(_ action: AlarmActivity.Action) -> Bool {
        sourceAvailable && pending == nil && alarm.actions.contains(action)
    }

    var spoken: String {
        sourceAvailable ? String(localized: "Alarm, \(alarm.title)") : String(localized: "Alarm status unavailable, \(alarm.title)")
    }
}

/// The compact contract observed through MenuBarAgent on macOS 27. A Clock provider can also
/// display a timer or stopwatch, so its provider identifier alone is not an alarm capability.
struct AlarmPillSnapshot: Equatable, Sendable {
    static let identifier = "live-activity-pill-com.apple.ClockAngel"
    var identifier: String
    var symbols: [String]
    var texts: [String]

    var title: String? {
        guard identifier == Self.identifier, symbols == ["alarm.fill"], texts.count == 1 else { return nil }
        let title = texts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }
}

/// A successful absence or changed native content starts a new presentation identity. A failed
/// read does neither. This is an observation identity, never an invented Clock alarm UUID.
struct AlarmPillLedger<Key: Hashable> {
    private var known: [Key: AlarmActivity.Alarm] = [:]

    mutating func read(_ snapshots: [(Key, AlarmPillSnapshot)]?) -> AlarmActivity.Reading {
        guard let snapshots else { return .unavailable }
        var next: [Key: AlarmActivity.Alarm] = [:]
        var alarms: [AlarmActivity.Alarm] = []
        for (key, snapshot) in snapshots {
            guard let title = snapshot.title, next[key] == nil else { continue }
            let alarm: AlarmActivity.Alarm
            if let previous = known[key], previous.title == title {
                alarm = previous
            } else {
                // No Stop/Snooze was observed on this compact element. Open Clock remains useful.
                alarm = .init(id: "menu-alarm:\(UUID())", title: title, actions: [])
            }
            next[key] = alarm
            alarms.append(alarm)
        }
        known = next
        return .available(alarms, observedIDs: Set(alarms.map(\.id)))
    }
}

/// Clock's currently displayed alarm alerts. Native notifications remain visible and own their
/// sound and lifetime; an acknowledged button press never invents a snoozed countdown.
@MainActor
final class AlarmActivity: ObservableObject {
    static let shared = AlarmActivity(isEnabled: {
        (UserDefaults.standard.object(forKey: Preferences.activityAlarms) as? Bool ?? true)
            && (UserDefaults.standard.object(forKey: Preferences.notchEnabled) as? Bool ?? true)
            && LiveActivityPlace.allows(Preferences.activityAlarms)
    })

    enum Action: String, Hashable, Sendable {
        case snooze, stop

        var title: String {
            switch self {
            case .snooze: String(localized: "Snooze")
            case .stop: String(localized: "Stop")
            }
        }

        var progress: String {
            switch self {
            case .snooze: String(localized: "Snoozing…")
            case .stop: String(localized: "Stopping…")
            }
        }
    }

    struct Alarm: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let actions: Set<Action>
        /// The time it was set for, as macOS writes it, where macOS shows it.
        var time: String? = nil
    }

    enum Reading: Equatable, Sendable {
        case available([Alarm], observedIDs: Set<String>? = nil)
        case unavailable
    }

    /// An injected source must supply its own commands too, so preview controls cannot reach Clock.
    @MainActor
    struct Backend {
        var read: @MainActor () async -> Reading
        var perform: @MainActor (Action, Alarm) async -> Bool
        var openClock: () -> Void

        static var native: Backend {
            let source = Native()
            return Backend(
                read: { await source.read() }, perform: { await source.perform($0, target: $1) },
                openClock: {
                    NSWorkspace.shared.open(Native.clock)
                })
        }
    }

    @Published private(set) var alarms: [Alarm] = [] { didSet { updateShown() } }
    @Published private(set) var isAvailable = false { didSet { updateShown() } }
    @Published private(set) var pending: Action? { didSet { updateShown() } }
    @Published private(set) var failure: String? { didSet { updateShown() } }
    @Published private(set) var shown: AlarmShown?

    var current: Alarm? { alarms.first }

    private let backend: Backend
    private let isEnabled: @MainActor () -> Bool
    private let live: Bool
    private var benched = false
    private var settingsObserver: NSObjectProtocol?
    private var poll: Timer?
    private var reading: Task<Void, Never>?
    private var readingID: UUID?
    private var command: Task<Void, Never>?
    private var commandID: UUID?
    private var request: UUID?
    private var generation = UUID()

    var isRefreshing: Bool { reading != nil }

    init(backend: Backend? = nil, isEnabled: @escaping @MainActor () -> Bool = { true }) {
        self.backend = backend ?? .native
        self.live = backend == nil
        self.isEnabled = isEnabled
    }

    func start() {
        guard settingsObserver == nil else { return }
        settingsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
        settingsChanged()
    }

    func settingsChanged() {
        guard !benched else { return }
        guard isEnabled(), !live || ActivityBench.scene == nil else { return suspendObservation() }
        guard poll == nil else { return }
        refresh()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    /// Stops observing, without dismissing or changing any Clock alarm.
    func stop() {
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        settingsObserver = nil
        suspendObservation()
    }

    private func suspendObservation() {
        poll?.invalidate()
        poll = nil
        generation = UUID()
        reading?.cancel()
        command?.cancel()
        request = nil
        pending = nil
        failure = nil
        alarms = []
        isAvailable = false
    }

    func refresh() {
        guard !benched else { return }
        guard isEnabled(), !live || ActivityBench.scene == nil else { return suspendObservation() }
        // One poll at a time, including a cancelled native read that has not returned yet. Native
        // AX messages cannot be interrupted mid-call; their timeout bounds how long this waits.
        guard reading == nil, command == nil else { return }
        let token = UUID()
        let currentGeneration = generation
        readingID = token
        reading = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if readingID == token {
                    readingID = nil
                    reading = nil
                }
            }
            guard !Task.isCancelled else { return }
            let next = await backend.read()
            guard !Task.isCancelled, generation == currentGeneration else { return }
            guard isEnabled() else { return suspendObservation() }
            apply(next)
        }
    }

    private func apply(_ reading: Reading) {
        switch reading {
        case .unavailable:
            // Keep a known alert clearly unavailable while its source cannot be read. Losing
            // Accessibility or an AX timeout is not proof that the alarm stopped.
            isAvailable = false
        case .available(let found, let observedIDs):
            isAvailable = true
            var next = found
            // A button disappearing or becoming unreadable is not evidence that its alert ended.
            // Keep the known source without actions until a complete snapshot says it disappeared.
            if let current, observedIDs?.contains(current.id) == true, !next.contains(where: { $0.id == current.id }) {
                next.insert(Alarm(id: current.id, title: current.title, actions: []), at: 0)
            }
            let previous = current?.id
            if let previous, let index = next.firstIndex(where: { $0.id == previous }) {
                alarms = [next[index]] + next.enumerated().filter { $0.offset != index }.map(\.element)
            } else {
                alarms = next
            }
            if previous != current?.id { failure = nil }
        }
    }

    func canPerform(_ action: Action) -> Bool {
        isAvailable && pending == nil && current?.actions.contains(action) == true
    }

    func perform(_ action: Action, expectedID: String? = nil) {
        guard canPerform(action), command == nil, let target = current else { return }
        guard expectedID == nil || expectedID == target.id else { return }
        if benched {
            alarms = []
            ActivityBench.shared.stopped(.alarm)
            return
        }
        guard isEnabled(), !live || ActivityBench.scene == nil else { return }
        let token = UUID()
        request = token
        commandID = token
        pending = action
        failure = nil
        let previousRead = reading
        previousRead?.cancel()
        command = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if commandID == token {
                    commandID = nil
                    command = nil
                }
            }
            // Do not overlap reads even for an injected asynchronous backend. The native actor
            // also serializes the complete source-revalidation/action operation off the main actor.
            await previousRead?.value
            guard !Task.isCancelled, request == token else { return }
            let ready = await backend.read()
            guard !Task.isCancelled, request == token else { return }
            guard isEnabled() else { return suspendObservation() }
            apply(ready)
            guard case .available(let alarms, _) = ready else {
                failure = String(localized: "Clock is unavailable. Open Clock to manage this alarm.")
                finish(token)
                return
            }
            guard alarms.contains(target), target.actions.contains(action) else {
                finish(token)
                return
            }
            // Source read-back is authoritative even when AX accepts a stale action or reports an
            // error after delivering it. The command is delivered at most once per activation.
            _ = await backend.perform(action, target)
            let confirmationDeadline = ProcessInfo.processInfo.systemUptime + 3
            for attempt in 0..<20 {
                guard !Task.isCancelled, request == token else { return }
                if ProcessInfo.processInfo.systemUptime >= confirmationDeadline { break }
                let next = await backend.read()
                guard !Task.isCancelled, request == token else { return }
                apply(next)
                if case .available(let alarms, let observedIDs) = next,
                    !(observedIDs ?? Set(alarms.map(\.id))).contains(target.id)
                {
                    finish(token)
                    return
                }
                if attempt < 19 { try? await Task.sleep(for: .milliseconds(100)) }
            }
            guard !Task.isCancelled, request == token else { return }
            if current?.id == target.id {
                failure =
                    current?.actions.contains(action) == true
                    ? String(localized: "Clock hasn't confirmed the change. Try again or open Clock.")
                    : String(localized: "Clock hasn't confirmed the change. Open Clock to check this alarm.")
            }
            finish(token)
        }
    }

    private func finish(_ token: UUID) {
        guard request == token else { return }
        request = nil
        pending = nil
    }

    func openClock() {
        guard !benched, !live || ActivityBench.scene == nil else { return }
        backend.openClock()
    }

    private func updateShown() {
        let previous = shown
        if let current, ringing?.id != current.id { ringing = (current.id, .now) }
        if current == nil { ringing = nil }
        shown = current.map { AlarmShown(alarm: $0, sourceAvailable: isAvailable, pending: pending, failure: failure, rangAt: ringing?.since) }
        announce(from: previous, to: shown)
    }

    /// The alarm ringing now, and since when.
    private var ringing: (id: String, since: Date)?

    /// A new alarm comes in as iOS's does in the Dynamic Island: as tall as the notch's alerts, over
    /// whatever shows, with Snooze and Stop, until it stops ringing. Swiped away, it stays beside the
    /// camera as an activity.
    private func announce(from old: AlarmShown?, to new: AlarmShown?) {
        guard self === AlarmActivity.shared, old?.alarm.id != new?.alarm.id else { return }
        if old != nil { Activities.shared.dismiss(.alarm) }
        guard let new else { return }
        Activities.shared.post(NotchAlert(kind: .alarm, content: .alarm(title: new.alarm.title), spoken: new.spoken, stays: true))
    }

    /// A source-build scene never reaches a native AX source or launches Clock.
    func bench(_ value: AlarmShown?) {
        stop()
        benched = true
        isAvailable = value?.sourceAvailable ?? false
        pending = value?.pending
        failure = value?.failure
        alarms = value.map { [$0.alarm] } ?? []
    }

    /// Classification uses advertised actions, never an action's position. A timer named Alarm
    /// still offers Repeat, and is explicitly excluded. Unrecognized alerts stay in macOS.
    nonisolated static func identifiedAlarm(
        id: String, description: String, appName: String, actionNames: [String],
        snoozeNames: Set<String>, stopNames: Set<String>, repeatNames: Set<String>, alarmNames: Set<String>
    ) -> Alarm? {
        let prefix = appName + ","
        guard description.hasPrefix(prefix), !id.isEmpty else { return nil }
        let labels = Set(actionNames.compactMap(actionLabel))
        guard labels.isDisjoint(with: repeatNames), !labels.isDisjoint(with: stopNames) else { return nil }
        let body = String(description.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = body.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let canSnooze = !labels.isDisjoint(with: snoozeNames)
        guard canSnooze || parts.contains(where: alarmNames.contains) else { return nil }
        let content = parts.first.map(alarmNames.contains) == true ? parts.dropFirst().joined(separator: ", ") : body
        let title = content.isEmpty ? String(localized: "Alarm") : content
        return Alarm(id: id, title: title, actions: canSnooze ? [.snooze, .stop] : [.stop])
    }

    nonisolated static func actionLabel(_ name: String) -> String? {
        guard name.hasPrefix("Name:") else { return nil }
        return String(name.dropFirst(5).prefix { $0 != "," && $0 != "\n" })
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// All AX references stay inside this serial actor. Only Sendable value snapshots cross back
    /// to the main actor; neither drawing the notch nor clicking a button waits synchronously on AX.
    private actor Native {
        static let clock = URL(fileURLWithPath: "/System/Applications/Clock.app")
        static let angel = URL(fileURLWithPath: "/System/Library/CoreServices/ClockAngel.app")

        private lazy var appName = FileManager.default.displayName(atPath: Self.clock.path).replacingOccurrences(of: ".app", with: "")
        private lazy var snoozeNames = names(["Snooze", "snooze"])
        private lazy var stopNames = names(["Stop", "stop", "stop.button"])
        private lazy var repeatNames = names(["Repeat", "repeat"])
        private lazy var alarmNames = names(["Alarm", "alarm.image"])
        private var pills = AlarmPillLedger<String>()
        private enum Source { case menu, notification }
        private var lastSource: Source?
        /// Clock's pills and ringing alarms in the menu bar, looked at every second only while there are any.
        private let menuBar = MenuBarLook<(pills: [(String, AlarmPillSnapshot)], ringing: [Ringing])> { !$0.pills.isEmpty || !$0.ringing.isEmpty }

        private enum Unavailable: Error { case cancelled, timeout, limit, attribute }

        private struct Budget {
            let deadline = ProcessInfo.processInfo.systemUptime + 0.75

            func check() throws {
                guard !Task.isCancelled else { throw Unavailable.cancelled }
                guard ProcessInfo.processInfo.systemUptime < deadline else { throw Unavailable.timeout }
            }

            func prepare(_ element: AXUIElement) throws {
                try check()
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                guard remaining > 0,
                    AXUIElementSetMessagingTimeout(element, Float(min(0.1, remaining))) == .success
                else { throw Unavailable.timeout }
            }
        }

        /// What carries out each action: the element and the Accessibility action to perform on it.
        struct Handle {
            var alarm: Alarm
            var presses: [Action: (element: AXUIElement, action: String)]
        }

        /// A ringing alarm as macOS 27.3 shows it: an expanded Clock activity in the menu bar, its
        /// group named by the alarm's identifier, holding Snooze and Dismiss buttons, the alarm's
        /// name and its time.
        struct Ringing {
            var id: String
            var title: String
            var time: String?
            var buttons: [Action: AXUIElement]
        }

        struct Readback {
            var reading: Reading
            var handles: [Handle] = []
        }

        private func names(_ keys: [String]) -> Set<String> {
            let bundle = Bundle(url: Self.angel)
            return Set(keys.map { bundle?.localizedString(forKey: $0, value: $0, table: "Localizable") ?? $0 })
        }

        func read() -> Reading { snapshot().reading }

        private func snapshot() -> Readback {
            guard AXIsProcessTrusted(), !Task.isCancelled else { return Readback(reading: .unavailable) }
            let menu: Reading
            var ringing: [Ringing] = []
            do {
                let found = try menuBar.read { try collectPills() }
                ringing = found.ringing
                menu = pills.read(found.pills)
            } catch { menu = pills.read(nil) }
            if !ringing.isEmpty {
                // The expanded activity is the alarm itself, with its own Snooze and Dismiss.
                lastSource = .menu
                let handles = ringing.map { found in
                    Handle(
                        alarm: Alarm(id: "menu-alarm:\(found.id)", title: found.title, actions: Set(found.buttons.keys), time: found.time),
                        presses: found.buttons.mapValues { ($0, kAXPressAction as String) })
                }
                return Readback(reading: .available(handles.map(\.alarm)), handles: handles)
            }
            if case .available(let alarms, _) = menu, !alarms.isEmpty {
                lastSource = .menu
                return Readback(reading: menu)
            }
            if lastSource == .menu {
                // Only the same complete source can confirm that a known pill disappeared.
                if case .available = menu { lastSource = nil }
                return Readback(reading: menu)
            }
            do {
                let notices = try collect()
                if case .available(let alarms, _) = notices.reading {
                    lastSource = alarms.isEmpty ? nil : .notification
                    return notices
                }
            } catch {}
            // An unreadable NotificationCenter cannot erase a known notification, but must not
            // prevent a successfully read MenuBarAgent source from beginning its observation.
            return Readback(reading: lastSource == .notification ? .unavailable : menu)
        }

        private func collectPills() throws -> (pills: [(String, AlarmPillSnapshot)], ringing: [Ringing]) {
            let budget = Budget()
            try budget.check()
            guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return ([], []) }
            let app = AXUIElementCreateApplication(agent.processIdentifier)
            // The observed alarm pill is a direct application child, not a NotificationCenter
            // window. Also include the menu extras tree used by other display arrangements.
            var roots = [app]
            var incomplete = false
            do {
                if let windows = try value(app, kAXWindowsAttribute, budget: budget) {
                    guard let windows = windows as? [AXUIElement], windows.count <= 32 else { throw Unavailable.attribute }
                    roots += windows
                }
            } catch { incomplete = true }
            do {
                if let extras = try value(app, kAXExtrasMenuBarAttribute, budget: budget) {
                    guard CFGetTypeID(extras) == AXUIElementGetTypeID() else { throw Unavailable.attribute }
                    roots.append(extras as! AXUIElement)
                }
            } catch { incomplete = true }
            var pending = roots.reversed().map { ($0, 0) }
            var seen = Set<AXUIElement>()
            var found: [(String, AlarmPillSnapshot)] = []
            var ringing: [Ringing] = []
            while let (element, depth) = pending.popLast() {
                try budget.check()
                guard seen.insert(element).inserted else { continue }
                guard seen.count <= 512 else { throw Unavailable.limit }
                var owner: pid_t = 0
                guard AXUIElementGetPid(element, &owner) == .success else { throw Unavailable.attribute }
                if owner == getpid() { continue }
                if let identifier = try value(element, kAXIdentifierAttribute, budget: budget) as? String,
                    identifier.hasPrefix("live-activity-pill-")
                {
                    if identifier == AlarmPillSnapshot.identifier {
                        let snapshot = try pillSnapshot(element, identifier: identifier, budget: budget)
                        found.append(("\(agent.processIdentifier):\(CFHash(element))", snapshot))
                    }
                    // Other apps' rich live activity subtrees are unrelated to an alarm.
                    continue
                }
                if try value(element, kAXSubroleAttribute, budget: budget) as? String == "AXLiveActivity" {
                    // An expanded activity: a ringing alarm's, or another app's, whose unreadable or
                    // large tree says nothing about an alarm. A timer that's over has a Dismiss too.
                    if let alarm = (try? ringingAlarm(element, budget: budget)) ?? nil, !ringing.contains(where: { $0.id == alarm.id }),
                        !ClockActivity.isTimer(alarm.id)
                    {
                        ringing.append(alarm)
                    }
                    continue
                }
                let children = try children(element, budget: budget)
                guard children.isEmpty || depth < 12, seen.count + pending.count + children.count <= 1024 else { throw Unavailable.limit }
                pending += children.reversed().map { ($0, depth + 1) }
            }
            try budget.check()
            // An optional tree failing cannot hide the alarm found in the observed app root.
            // Without a found pill, however, that failure is not proof of source disappearance.
            if incomplete && found.isEmpty && ringing.isEmpty { throw Unavailable.attribute }
            return (found, ringing)
        }

        /// The ringing alarm in an expanded activity, by its buttons' fixed identifiers, or nil when
        /// it has neither Snooze nor Dismiss.
        private func ringingAlarm(_ activity: AXUIElement, budget: Budget) throws -> Ringing? {
            var buttons: [Action: AXUIElement] = [:]
            var texts: [String] = []
            var id: String?
            var pending = [(activity, 0)]
            var seen = Set<AXUIElement>()
            while let (element, depth) = pending.popLast() {
                try budget.check()
                guard seen.insert(element).inserted else { continue }
                guard seen.count <= 64 else { throw Unavailable.limit }
                var owner: pid_t = 0
                guard AXUIElementGetPid(element, &owner) == .success else { throw Unavailable.attribute }
                if owner == getpid() { continue }
                let identifier = try value(element, kAXIdentifierAttribute, budget: budget) as? String
                switch try value(element, kAXRoleAttribute, budget: budget) as? String {
                case kAXButtonRole:
                    if identifier == "Snooze" { buttons[.snooze] = element }
                    if identifier == "Dismiss" { buttons[.stop] = element }
                case kAXStaticTextRole:
                    if let text = try value(element, kAXValueAttribute, budget: budget) as? String { texts.append(text) }
                default:
                    if let identifier, UUID(uuidString: identifier) != nil { id = identifier }
                }
                let children = try children(element, budget: budget)
                guard children.isEmpty || depth < 6 else { throw Unavailable.limit }
                pending += children.reversed().map { ($0, depth + 1) }
            }
            guard !buttons.isEmpty, let id else { return nil }
            // The name, then the time it was set for.
            let title = texts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let time = texts.dropFirst().first?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Ringing(id: id, title: title.isEmpty ? String(localized: "Alarm") : title, time: time?.isEmpty == false ? time : nil, buttons: buttons)
        }

        private func children(_ element: AXUIElement, budget: Budget) throws -> [AXUIElement] {
            guard let children = try value(element, kAXChildrenAttribute, budget: budget) else { return [] }
            guard let children = children as? [AXUIElement] else { throw Unavailable.attribute }
            return children
        }

        private func pillSnapshot(_ pill: AXUIElement, identifier: String, budget: Budget) throws -> AlarmPillSnapshot {
            var symbols: [String] = [], texts: [String] = []
            var pending = [(pill, 0)]
            var seen = Set<AXUIElement>()
            while let (element, depth) = pending.popLast() {
                try budget.check()
                guard seen.insert(element).inserted else { continue }
                guard seen.count <= 64 else { throw Unavailable.limit }
                var owner: pid_t = 0
                guard AXUIElementGetPid(element, &owner) == .success else { throw Unavailable.attribute }
                if owner == getpid() { continue }
                switch try value(element, kAXRoleAttribute, budget: budget) as? String {
                case kAXImageRole:
                    // The native Expanded image has no symbol ID; it advertises no command here.
                    if let symbol = try value(element, kAXIdentifierAttribute, budget: budget) as? String { symbols.append(symbol) }
                case kAXStaticTextRole:
                    guard let text = try value(element, kAXValueAttribute, budget: budget) as? String else { throw Unavailable.attribute }
                    texts.append(text)
                default: break
                }
                let children = try children(element, budget: budget)
                guard children.isEmpty || depth < 6 else { throw Unavailable.limit }
                pending += children.reversed().map { ($0, depth + 1) }
            }
            if symbols.contains("alarm.fill"), texts.count != 1 || texts[0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // An incompletely constructed alarm is not evidence that the previous one ended.
                throw Unavailable.attribute
            }
            return AlarmPillSnapshot(identifier: identifier, symbols: symbols, texts: texts)
        }

        private func value(_ element: AXUIElement, _ attribute: String, budget: Budget) throws -> CFTypeRef? {
            try budget.prepare(element)
            var value: CFTypeRef?
            switch AXUIElementCopyAttributeValue(element, attribute as CFString, &value) {
            case .success:
                try budget.check()
                return value
            case .noValue, .attributeUnsupported:
                return nil
            default:
                throw Unavailable.attribute
            }
        }

        private func collect() throws -> Readback {
            let budget = Budget()
            try budget.check()
            guard AXIsProcessTrusted(),
                let center = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first
            else { return Readback(reading: .unavailable) }
            let app = AXUIElementCreateApplication(center.processIdentifier)
            guard let windows = try value(app, kAXWindowsAttribute, budget: budget) as? [AXUIElement] else { throw Unavailable.attribute }
            guard windows.count <= 32 else { throw Unavailable.limit }
            var waiting = windows.reversed().map { (element: $0, depth: 0) }
            var seen = Set<AXUIElement>()
            var handles: [Handle] = []
            var observedIDs = Set<String>()
            while let (element, depth) = waiting.popLast() {
                try budget.check()
                guard seen.insert(element).inserted else { continue }
                guard seen.count <= 512 else { throw Unavailable.limit }
                // Foreign trees can lead back into Glance. Reading its own AX UI from this worker
                // would execute AppKit off the main thread, so skip those entire subtrees.
                var owner: pid_t = 0
                guard AXUIElementGetPid(element, &owner) == .success else { throw Unavailable.attribute }
                if owner == getpid() { continue }
                let roleValue = try value(element, kAXSubroleAttribute, budget: budget)
                guard roleValue == nil || roleValue is String else { throw Unavailable.attribute }
                let role = roleValue as? String
                if role == "AXNotificationCenterAlert" || role == "AXNotificationCenterBanner" {
                    guard let words = try value(element, kAXDescriptionAttribute, budget: budget) as? String else { throw Unavailable.attribute }
                    if words.hasPrefix(appName + ",") {
                        let identifier = "\(center.processIdentifier):\(CFHash(element))"
                        observedIDs.insert(identifier)
                        try budget.prepare(element)
                        var actionsValue: CFArray?
                        guard AXUIElementCopyActionNames(element, &actionsValue) == .success,
                            let actions = actionsValue as? [String]
                        else { throw Unavailable.attribute }
                        if let alarm = identifiedAlarm(
                            id: identifier, description: words, appName: appName, actionNames: actions,
                            snoozeNames: snoozeNames, stopNames: stopNames, repeatNames: repeatNames, alarmNames: alarmNames)
                        {
                            var presses: [Action: (element: AXUIElement, action: String)] = [:]
                            for action in alarm.actions {
                                let labels = action == .snooze ? snoozeNames : stopNames
                                if let name = actions.first(where: { actionLabel($0).map(labels.contains) == true }) {
                                    presses[action] = (element, name)
                                }
                            }
                            handles.append(Handle(alarm: alarm, presses: presses))
                        }
                    }
                    // The alert itself advertises its actions. Its descendants add no capabilities
                    // and can contain rich content or an entire other app's Accessibility tree.
                    continue
                }
                let childrenValue = try value(element, kAXChildrenAttribute, budget: budget)
                guard childrenValue == nil || childrenValue is [AXUIElement] else { throw Unavailable.attribute }
                let children = childrenValue as? [AXUIElement] ?? []
                let unseen = children.filter { !seen.contains($0) }
                guard unseen.isEmpty || depth < 24, seen.count + waiting.count + unseen.count <= 1024 else { throw Unavailable.limit }
                waiting.append(contentsOf: unseen.reversed().map { ($0, depth + 1) })
            }
            try budget.check()
            return Readback(reading: .available(handles.map(\.alarm), observedIDs: observedIDs), handles: handles)
        }

        func perform(_ action: Action, target: Alarm) -> Bool {
            // No suspension between fresh source validation and dispatch: another AX operation
            // cannot interleave on this actor. Cancellation is rechecked immediately before press.
            guard !Task.isCancelled else { return false }
            let fresh = snapshot()
            guard !Task.isCancelled, case .available = fresh.reading,
                let handle = fresh.handles.first(where: { $0.alarm == target }),
                handle.alarm.actions.contains(action)
            else { return false }
            guard let press = handle.presses[action],
                AXUIElementSetMessagingTimeout(press.element, 0.1) == .success,
                !Task.isCancelled
            else { return false }
            return AXUIElementPerformAction(press.element, press.action as CFString) == .success
        }
    }
}
