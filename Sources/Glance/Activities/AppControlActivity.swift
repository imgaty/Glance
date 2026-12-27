//
//  AppControlActivity.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import OSLog
import SwiftUI

/// The apps that control the Mac now, or read its keyboard and mouse. macOS 27.4 shows them in the menu
/// bar for as long as any does, which with a clipboard or a window manager is always, and so does the
/// notch (the user, 2026-12-24: "put it on the notch"; 2026-12-27, of it said only as an app began: it
/// "doesnt show on the notch"). Anything else going on has the notch first (see `NotchModel.controlLast`),
/// with an app that begins said over it for a moment, and it opens to a row of them all. macOS's own pill
/// is hidden while it does (see `MenuBarLiveActivities`; the user, 2026-12-24: "other ones are showing even
/// if on the notch"), and shows with Menu Bar chosen, or App Control turned off.
struct AppControl: Equatable, Sendable {
    /// Which it is, in macOS's words for it.
    enum Reach: String, Sendable {
        /// It can press, type and click.
        case controls = "liveActivity.detail.broadAccess"
        /// It hears what's typed and clicked.
        case listens = "liveActivity.detail.keyboardEvents"
    }

    struct App: Hashable, Sendable {
        let pid: pid_t
        let name: String
        /// Where it is, for its icon.
        let path: String
        let reach: Reach
        /// What it did before, for one that isn't at it any more; nil while it is.
        var before: Before?

        var id: String { String(pid) }
        /// macOS's own words, in its language.
        @MainActor var words: String { before?.words ?? SystemNotices.words(reach.rawValue, table: "Localizable", of: AppControl.agent) }
        @MainActor var icon: NSImage { AppRow.icon(path: path) }

        /// Whether it's an app, which can be brought forward, rather than a program alone, as a script's.
        var opens: Bool { path.hasSuffix(".app") || path.hasSuffix(".app/") }

        /// Brings it forward, as an app sharing the screen comes from its icon in the notch.
        @MainActor func open() {
            guard opens else { return }
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// What an app had to do with others since the Mac was logged in to, as macOS sums it up under its name.
    struct Before: Hashable, Sendable {
        /// It heard, or made up, what's typed and clicked, whichever app that was for.
        let everywhere: Bool
        /// The apps it used, the latest first.
        let used: [String]

        @MainActor var words: String {
            let others = used.count - (everywhere ? 0 : 1)
            func text(_ key: String) -> String { SystemNotices.words("liveActivity.detail.\(key)", table: "Localizable", of: AppControl.agent) }
            if everywhere {
                return others > 0 ? String.localizedStringWithFormat(text("accessedKeyboardEventsMore"), others) : text("accessedKeyboardEvents")
            }
            let first = used.first ?? ""
            return others > 0 ? String.localizedStringWithFormat(text("accessedMore"), first, others) : String.localizedStringWithFormat(text("accessed"), first)
        }
    }

    /// Those in control now, the one that began last first, then the others macOS lists, which were before.
    let apps: [App]

    /// The one the row's turned to, while it's there, or else the first.
    func app(_ chosen: String?) -> App? { apps.first { $0.id == chosen } ?? apps.first }

    /// How long one that begins is said over something else: as a Focus is.
    static let shows = FocusChange.shows
    static let blue = Color.blue

    fileprivate static let agent = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/UniversalAccess.framework/Versions/A/Resources/AXVisualSupportAgent.app")
    /// Only from macOS 27.4 is there such a thing to tell.
    static let isTold: Bool = { if #available(macOS 27.4, *) { true } else { false } }()

    /// The app that began last, and what it can do, for VoiceOver.
    @MainActor var spoken: String { apps.first.map { "\($0.name), \($0.words)" } ?? "" }

    @MainActor var alert: NotchAlert {
        NotchAlert(kind: .control, content: .control(self), spoken: spoken, seconds: Self.shows, name: apps.first?.name ?? "")
    }

    /// macOS's symbol for it, from the app that shows its own.
    @MainActor static func symbol(size: CGFloat) -> NSImage? {
        (Bundle(url: agent)?.image(forResource: "autonomous-control") ?? SystemSymbol.image("cursorarrow.rays"))?
            .withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
    }

    /// Two made up, for the pictures in Settings and the bench.
    @MainActor static let example = AppControl(apps: [
        example("/System/Applications/Automator.app", .controls, pid: -1), example("/System/Applications/Utilities/Script Editor.app", .listens, pid: -2),
    ])

    @MainActor private static func example(_ path: String, _ reach: Reach, pid: pid_t) -> App {
        App(pid: pid, name: FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""), path: path, reach: reach)
    }
}

/// What macOS logs as an app joins those it shows, or leaves them.
struct AppControlLine: Equatable, Sendable {
    enum Event: Equatable, Sendable {
        case began(AppControl.Reach), ended
    }

    /// Its process, and which of those that had its number.
    let client: String
    let pid: pid_t
    let event: Event

    static let signature = "event=diu v=1 side=agent"
    static let predicate = #"process == "AXVisualSupportAgent" AND eventMessage BEGINSWITH "\#(signature)""#

    static func read(_ message: String) -> AppControlLine? {
        guard message.hasPrefix(signature) else { return nil }
        var fields: [Substring: Substring] = [:]
        for field in message.split(separator: " ") {
            let parts = field.split(separator: "=", maxSplits: 1)
            if parts.count == 2, fields[parts[0]] == nil { fields[parts[0]] = parts[1] }
        }
        guard let client = fields["client"], let pid = client.split(separator: ".").first.flatMap({ pid_t($0) }), pid > 0 else { return nil }
        switch fields["result"] {
        case "added": return AppControlLine(client: String(client), pid: pid, event: .began(fields["activity"] == "listening" ? .listens : .controls))
        case "removed", "expired": return AppControlLine(client: String(client), pid: pid, event: .ended)
        default: return nil
        }
    }
}

/// An app macOS's own pill lists besides those at it now, as it lists all that controlled another app, or the keyboard and
/// mouse, since the Mac was logged in to (the user, 2026-12-25: "menubar shows 3 app controls, notch showed only
/// vorssaint").
struct AppControlPast: Equatable, Sendable {
    let bundle: String
    let name: String
    let path: String
    let before: AppControl.Before

    /// Told from the processes, which have numbers above 0, and the same each time it's asked for.
    var number: pid_t { -1000 - pid_t(path.hashValue & 0xFFFFFF) }
}

/// What macOS saves of App Control in its accessibility settings, which every app can read. Its log names those in control only
/// as they begin, which can be days before Glance opens.
struct AppControlSaved: Equatable, Sendable {
    static let domain = "com.apple.universalaccess", key = "DisplayInUseState"

    /// Those in control, the latest first, each as macOS's log has it (see `AppControlLine.client`). Saved as that changes, and
    /// about every half a minute while any holds on to the keyboard or the mouse.
    var inControl: [String] = []
    /// All that were, the latest first.
    var past: [AppControlPast] = []

    /// Nothing from before the Mac last started: `boot` is this start's own name.
    static func read(_ data: Data, boot: String?) -> AppControlSaved {
        guard let state = try? PropertyListDecoder().decode(State.self, from: data), boot == nil || state.session.bootSessionUUID == boot else {
            return AppControlSaved()
        }
        return AppControlSaved(
            inControl: state.clients.sorted { $0.addedTime > $1.addedTime }.compactMap { client in
                // Its process is the sixth word, and which of those that had its number the eighth.
                let words = client.client.auditToken
                return words.count == 8 ? "\(words[5]).\(words[7])" : nil
            },
            past: past(state.usage))
    }

    private static func past(_ usage: [Use]) -> [AppControlPast] {
        var order: [String] = [], uses: [String: [Use]] = [:]
        for use in usage.sorted(by: { $0.usage.lastUsageTime > $1.usage.lastUsageTime }) {
            if uses[use.source.identityKey] == nil { order.append(use.source.identityKey) }
            uses[use.source.identityKey, default: []].append(use)
        }
        return order.compactMap { key in
            guard let uses = uses[key], let source = uses.first?.source, let path = source.bundlePath else { return nil }
            let used = uses.filter { $0.target.identityKey != everywhere }.map(\.target.displayName).filter { !$0.isEmpty }
            let before = AppControl.Before(everywhere: uses.contains { $0.target.identityKey == everywhere }, used: used)
            guard before.everywhere || !used.isEmpty else { return nil }
            return AppControlPast(bundle: key.hasPrefix("bundle:") ? String(key.dropFirst(7)) : key, name: source.displayName, path: path, before: before)
        }
    }

    static func now() -> AppControlSaved {
        guard let data = UserDefaults(suiteName: domain)?.data(forKey: key) else { return AppControlSaved() }
        return read(data, boot: boot)
    }

    private static let boot: String? = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var name = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &name, &size, nil, 0) == 0 else { return nil }
        return String(cString: name)
    }()

    /// What macOS calls the keyboard and the mouse as a whole.
    private static let everywhere = "*allApps"

    /// Either list in another shape, as another macOS may have it, leaves the other as it is.
    private struct State: Decodable {
        struct Session: Decodable { let bootSessionUUID: String }
        let session: Session
        let clients: [Client]
        let usage: [Use]

        enum CodingKeys: CodingKey { case session, clients, usage }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            session = try values.decode(Session.self, forKey: .session)
            clients = (try? values.decode([Client].self, forKey: .clients)) ?? []
            usage = (try? values.decode([Use].self, forKey: .usage)) ?? []
        }
    }
    private struct Client: Decodable {
        struct Process: Decodable { let auditToken: [UInt32] }
        let client: Process
        let addedTime: Double
    }
    private struct Use: Decodable {
        struct Party: Decodable {
            let identityKey: String
            let displayName: String
            let bundlePath: String?
        }
        struct Times: Decodable { let lastUsageTime: Double }
        let source: Party
        let target: Party
        let usage: Times
    }
}

/// Follows the apps in control, for the notch to show for as long as any is, and tells of each once for as long as it
/// runs: macOS drops one that's quiet for a while, and adds it again as it next does something.
@MainActor
final class AppControlWatch: ObservableObject {
    static let shared = AppControlWatch()

    /// Those in control, then the others macOS lists. None with nobody in control, or while the notch isn't to show it.
    @Published private(set) var control: AppControl?

    /// What's followed: `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "appControl"'`.
    private static let log = Logger(subsystem: "dev.vibe.Glance", category: "appControl")

    /// The app a process is, or nil for one that's gone or not to be told of.
    var app: (pid_t) -> (name: String, path: String)? = AppControlWatch.running
    /// Those with a hold on the keyboard or the mouse: they're on macOS's list for as long as they have it.
    var holding: () -> [(pid: pid_t, reach: AppControl.Reach)] = AppControlWatch.taps
    /// What macOS has saved of them, and of those that were before.
    var saved: () -> AppControlSaved = AppControlSaved.now
    /// A process as macOS's log has it, by its number and which of those that had it.
    var client: (pid_t) -> String = AppControlWatch.numbered
    /// The notch is where App Control shows, rather than macOS's own pill.
    var isShown: () -> Bool = AppControlWatch.enabled
    /// The welcome tour has the notch, which shows nothing of this then: it's told once that's over.
    var isTouring: () -> Bool = { OnboardingWindowController.isOpen }
    /// Those macOS's log has added since, the latest first.
    private var now: [AppControl.App] = []
    /// What macOS last saved, and which of those in control have stopped since.
    private var kept = AppControlSaved()
    private var stopped: Set<String> = []
    private var wasShown = false
    private var told: Set<String> = []
    private var waits = false
    private var benching = false
    private var onChange: ((AppControl) -> Void)?
    private var reader: LogFeed.Reader?
    private var retry: Task<Void, Never>?
    private var savedChanges: SettingsChanges?
    /// How long the notch takes to be there, as Glance opens or the tour ends.
    private let settles: Double

    init(settles: Double = 1.5) { self.settles = settles }

    func start(onChange: @escaping (AppControl) -> Void) {
        guard AppControl.isTold, ActivityBench.scene == nil, self.onChange == nil else { return }
        self.onChange = onChange
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        // One that quits is out of control at once, whenever macOS says so.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.publish() }
        }
        update()
        follow()
    }

    nonisolated static func enabled() -> Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: Preferences.activityControl) && defaults.bool(forKey: Preferences.notchEnabled)
            && LiveActivityPlace.allows(Preferences.activityControl, in: defaults)
    }

    /// It came to the notch, or left it for the menu bar. Coming, those already in control are told of again: told of only
    /// once, they never showed in a notch picked after they began (the user, 2026-12-27).
    func update() {
        guard !benching, isShown() != wasShown else { return }
        wasShown.toggle()
        savedChanges = wasShown ? SettingsChanges(of: AppControlSaved.domain, keys: [AppControlSaved.key]) { [weak self] in self?.look() } : nil
        look()
        guard wasShown else { return }
        told = []
        settled { $0.catchUp() }
    }

    /// Reads again what macOS saved.
    private func look() {
        kept = isShown() ? saved() : AppControlSaved()
        stopped.formIntersection(kept.inControl)
        publish()
    }

    /// Those in control now, for the notch.
    func publish() {
        guard !benching else { return }
        let active = isShown() ? active : []
        let next = active.isEmpty ? nil : AppControl(apps: listed(after: active))
        guard next != control else { return }
        Self.log.notice("In control: \(active.isEmpty ? "none" : active.map(\.name).joined(separator: ", "), privacy: .public)")
        control = next
    }

    private func follow() {
        guard AppControl.isTold, reader == nil else { return }
        // What went on unheard may have ended.
        (now, stopped) = ([], [])
        look()
        let lines = LogLines(), started = Date.now
        reader = LogFeed.shared.read(.control) { [weak self] data in
            for message in lines.take(data) {
                guard let line = AppControlLine.read(message) else { continue }
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.took(line) } }
            }
        } ended: { [weak self] in
            self?.reader = nil
            self?.again(after: Date.now.timeIntervalSince(started) < 5 ? 60 : 2)
        }
        if reader == nil { again(after: 60) }
        settled { $0.catchUp() }
    }

    private func again(after seconds: Double) {
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.follow()
        }
    }

    private func settled(_ act: @escaping (AppControlWatch) -> Void) {
        Task { [weak self, settles] in
            try? await Task.sleep(for: .seconds(settles))
            if let self { act(self) }
        }
    }

    /// For tests, which have no log to follow.
    func hear(_ line: AppControlLine, onChange: @escaping (AppControl) -> Void) {
        self.onChange = onChange
        took(line)
    }

    private func took(_ line: AppControlLine) {
        now.removeAll { $0.pid == line.pid }
        guard case .began(let reach) = line.event else {
            stopped.insert(line.client)
            return publish()
        }
        stopped.remove(line.client)
        let app = named(line.pid, reach)
        if let app { now.insert(app, at: 0) }
        // The notch has it before it's told of, which it isn't where it already shows.
        publish()
        guard app != nil, isShown(), told.insert(line.client).inserted else { return }
        tell(listed(after: active))
    }

    /// Those who began before Glance listened: macOS's log says so once, as they begin, which can be days before
    /// (the user, 2026-12-25: "not showing on the notch when its running").
    func catchUp(onChange: ((AppControl) -> Void)? = nil) {
        if let onChange { self.onChange = onChange }
        guard isShown() else { return }
        look()
        let active = active, new = active.filter { told.insert(client($0.pid)).inserted }
        guard !new.isEmpty else { return }
        tell(new + listed(after: active).filter { !new.contains($0) })
    }

    private func tell(_ apps: [AppControl.App]) {
        waits = isTouring()
        if !waits, !apps.isEmpty { onChange?(AppControl(apps: apps)) }
    }

    /// The notch is back at what it does: those still in control are told of, if any began meanwhile.
    func tourEnded() {
        guard waits else { return }
        settled {
            let active = $0.isShown() ? $0.active : []
            if !active.isEmpty { $0.tell($0.listed(after: active)) }
        }
    }

    /// All macOS lists: those in control, then those that were before.
    private func listed(after active: [AppControl.App]) -> [AppControl.App] {
        func place(_ path: String) -> String { URL(filePath: path).standardizedFileURL.path }
        let there = Set(active.map { place($0.path) })
        return active
            + kept.past.filter { !there.contains(place($0.path)) && $0.bundle != Bundle.main.bundleIdentifier && !Self.isApples($0.path) }.map {
                AppControl.App(pid: $0.number, name: $0.name, path: $0.path, reach: .controls, before: $0.before)
            }
    }

    /// Those in control, the latest first: those macOS's log has told of, those it had saved that are still there, and any others
    /// with a hold on the keyboard or the mouse.
    private var active: [AppControl.App] {
        let holding = holding()
        var found = now.filter { named($0.pid, $0.reach) == $0 }
        func add(_ pid: pid_t, _ reach: AppControl.Reach) {
            guard !found.contains(where: { $0.pid == pid }), let app = named(pid, reach), !Self.isApples(app.path) else { return }
            found.append(app)
        }
        for saved in kept.inControl where !stopped.contains(saved) {
            // Another process may have its number by now.
            guard let pid = saved.split(separator: ".").first.flatMap({ pid_t($0) }), client(pid) == saved else { continue }
            add(pid, holding.first { $0.pid == pid }?.reach ?? .controls)
        }
        for held in holding { add(held.pid, held.reach) }
        return found
    }

    private func named(_ pid: pid_t, _ reach: AppControl.Reach) -> AppControl.App? {
        app(pid).map { AppControl.App(pid: pid, name: $0.name, path: $0.path, reach: reach) }
    }

    /// Brings an app forward, from its icon; at the bench, the made-up one stops.
    func open(_ app: AppControl.App) {
        if benching { ActivityBench.shared.stopped(.control) } else { app.open() }
    }

    /// Made up, at the bench, or none.
    func bench(_ control: AppControl?) {
        benching = true
        self.control = control
    }

    /// macOS's own programs, which it doesn't show.
    static func isApples(_ path: String) -> Bool {
        path.hasPrefix("/System/") || path.hasPrefix("/Library/Apple/") || path.hasPrefix("/usr/") && !path.hasPrefix("/usr/local/")
    }

    private static func taps() -> [(pid: pid_t, reach: AppControl.Reach)] {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return [] }
        var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        guard CGGetEventTapList(count, &taps, &count) == .success else { return [] }
        // One that can change what's typed is allowed to do more than hear it.
        var reach: [pid_t: AppControl.Reach] = [:]
        for tap in taps.prefix(Int(count)) where tap.enabled && reach[tap.tappingProcess] != .controls {
            reach[tap.tappingProcess] = tap.options == .listenOnly ? .listens : .controls
        }
        return reach.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    private static func numbered(_ pid: pid_t) -> String {
        // `proc_uniqidentifierinfo`, which has no header: which of those that had the number is its ninth word.
        var words = [UInt32](repeating: 0, count: 14)
        guard proc_pidinfo(pid, 17, 1, &words, 56) == 56 else { return "\(pid)" }
        return "\(pid).\(words[8])"
    }

    /// Glance itself isn't news. One that's no app, as a script's, goes by its file.
    private static func running(_ pid: pid_t) -> (name: String, path: String)? {
        guard pid != getpid() else { return nil }
        if let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName, let url = app.bundleURL ?? app.executableURL {
            return app.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : (name, url.path(percentEncoded: false))
        }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        return ((path as NSString).lastPathComponent, path)
    }
}

/// macOS's symbol for an app in control, its ink in the middle of its place, or, in the menu bar, where
/// macOS has it.
struct AppControlMark: View {
    let size: CGFloat
    var centered = true

    var body: some View {
        if let symbol = AppControl.symbol(size: size) {
            Image(nsImage: symbol).renderingMode(.template).foregroundStyle(AppControl.blue)
                .offset(centered ? Self.toMiddle(size) : .zero)
        }
    }

    /// How large its ink is, drawn at this size.
    @MainActor static func ink(size: CGFloat) -> CGSize {
        guard let (_, ink) = drawn, ink.height > 0 else { return CGSize(width: size, height: size) }
        return CGSize(width: ink.width * size / 100, height: ink.height * size / 100)
    }

    /// The size it's drawn at for its ink to be this tall.
    @MainActor static func size(inkHeight height: CGFloat) -> CGFloat { height * height / max(ink(size: height).height, 1) }

    @MainActor private static func toMiddle(_ size: CGFloat) -> CGSize {
        guard let (whole, ink) = drawn else { return .zero }
        return CGSize(width: (whole.width / 2 - ink.midX) * size / 100, height: (whole.height / 2 - ink.midY) * size / 100)
    }

    /// Its picture at 100 points, and where the ink is in it.
    @MainActor private static let drawn = AppControl.symbol(size: 100).map { ($0.size, SystemActivityView.ink(of: $0)) }
}

/// An app's icon with the square itself this large, which is four fifths of its picture.
struct AppControlIcon: View {
    let app: AppControl.App
    let side: CGFloat

    var body: some View {
        Image(nsImage: app.icon)
            .resizable()
            .frame(width: side / 0.8, height: side / 0.8)
            .frame(width: side, height: side)
    }
}

/// Beside the camera: macOS's symbol at one end and, at the other, the app that took control last (the user, 2026-12-24:
/// "put the image on the right, text on the left, keep the elements the same size as in other live activities").
struct AppControlCompactView: View {
    let control: AppControl
    let restingHeight: CGFloat

    /// Each side of the camera, as wide as its symbol and its icon need.
    static func wing(restingHeight h: CGFloat) -> CGFloat { LiveActivityView.inset + SystemActivityView.side(h) + LiveActivityView.cameraGap }

    var body: some View {
        let side = SystemActivityView.side(restingHeight)
        ZStack {
            // It fills more of its size than other symbols do.
            AppControlMark(size: LiveActivityView.textSize(for: restingHeight))
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let app = control.apps.first {
                AppControlIcon(app: app, side: side)
                    .id(app.path)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, LiveActivityView.inset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(control.spoken)
    }
}

/// Opened: a row of every app macOS lists, as the screen shared opens to those sharing it (the user, 2026-12-24:
/// "make a ways to see multiple"; see `AppRow`).
struct AppControlRow: View {
    let control: AppControl
    /// The one it's turned to; none, the one that took control last.
    let turnedTo: String?
    let restingHeight: CGFloat
    let camera: CGFloat
    let width: CGFloat
    var revealed = true
    /// How wide the notch is closed, if it shows App Control there, and grows out of that.
    var closedWidth: CGFloat?
    let turn: (String?) -> Void
    let open: (AppControl.App) -> Void

    /// Its symbol as tall as a shared screen's.
    @MainActor private static var size: CGFloat { AppControlMark.size(inkHeight: RecordingLook.openShareInk.ink.height) }

    @MainActor private static func entry(_ app: AppControl.App) -> AppRow.Entry {
        AppRow.Entry(
            id: app.id, name: app.name, doing: app.words, color: AppControl.blue, ink: AppControlMark.ink(size: size), icon: app.icon, opens: app.opens)
    }

    @MainActor static func width(of control: AppControl, turnedTo: String?, restingHeight h: CGFloat, camera: CGFloat, hasCamera: Bool) -> CGFloat {
        AppRow.width(of: control.app(turnedTo).map(entry), among: control.apps.count, camera: camera, hasCamera: hasCamera, restingHeight: h)
    }

    var body: some View {
        let h = restingHeight, closed = AppControlMark.ink(size: LiveActivityView.textSize(for: h))
        AppRowView(
            apps: control.apps.map(Self.entry), turnedTo: turnedTo, closedInk: closed,
            closedEdge: LiveActivityView.inset + (SystemActivityView.side(h) - closed.width) / 2,
            restingHeight: h, camera: camera, width: width, revealed: revealed, closedWidth: closedWidth, turn: turn
        ) { id in
            if let app = control.apps.first(where: { $0.id == id }) { open(app) }
        } symbol: { _ in
            AppControlMark(size: Self.size).accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(control.spoken)
    }
}
