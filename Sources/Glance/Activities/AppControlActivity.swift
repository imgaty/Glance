//
//  AppControlActivity.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import SwiftUI

/// The apps that control the Mac now, or read its keyboard and mouse, told of as another begins to.
/// macOS 27.4 shows them in the menu bar for as long as they do, which with a clipboard or a window
/// manager is always; the notch says it once, as an app begins (the user, 2026-12-24: "put it on the
/// notch"), and opens to them all. macOS's own pill is hidden while it does (see `MenuBarLiveActivities`;
/// the user, the same day: "other ones are showing even if on the notch"), and shows with Menu Bar
/// chosen, or App Control turned off.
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

        /// macOS's own words, in its language.
        @MainActor var words: String { before?.words ?? SystemNotices.words(reach.rawValue, table: "Localizable", of: AppControl.agent) }
        @MainActor var icon: NSImage { AppRow.icon(path: path) }

        /// Brings it forward, as an app sharing the screen comes from its icon in the notch.
        @MainActor func open() {
            guard path.hasSuffix(".app") || path.hasSuffix(".app/") else { return }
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

    /// The one that has just begun, then the others, the latest first.
    let apps: [App]

    /// The one the row's turned to, while it's there, or else the first.
    func app(_ chosen: pid_t?) -> App? { apps.first { $0.pid == chosen } ?? apps.first }

    /// How long it shows beside the camera: as a Focus does.
    static let shows = FocusChange.shows
    static let blue = Color.blue

    fileprivate static let agent = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/UniversalAccess.framework/Versions/A/Resources/AXVisualSupportAgent.app")
    /// Only from macOS 27.4 is there such a thing to tell.
    static let isTold: Bool = { if #available(macOS 27.4, *) { true } else { false } }()

    @MainActor var alert: NotchAlert {
        let app = apps.first, name = app?.name ?? ""
        return NotchAlert(kind: .control, content: .control(self), spoken: "\(name), \(app?.words ?? "")", seconds: Self.shows, name: name)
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

/// The apps macOS's own pill lists besides those at it now: all that controlled another app, or the keyboard and
/// mouse, since the Mac was logged in to. It keeps them in its accessibility settings; its log says nothing of those that
/// began before Glance did (the user, 2026-12-25: "menubar shows 3 app controls, notch showed only vorssaint").
struct AppControlPast: Equatable, Sendable {
    let bundle: String
    let name: String
    let path: String
    let before: AppControl.Before

    /// None from before the Mac last started: `boot` is this start's own name.
    static func read(_ data: Data, boot: String?) -> [AppControlPast] {
        guard let state = try? PropertyListDecoder().decode(State.self, from: data), boot == nil || state.session.bootSessionUUID == boot else { return [] }
        var order: [String] = [], uses: [String: [Use]] = [:]
        for use in state.usage.sorted(by: { $0.usage.lastUsageTime > $1.usage.lastUsageTime }) {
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

    static func now() -> [AppControlPast] {
        guard let data = UserDefaults(suiteName: "com.apple.universalaccess")?.data(forKey: "DisplayInUseState") else { return [] }
        return read(data, boot: boot)
    }

    /// Told from the processes, which have numbers above 0, and the same each time it's asked for.
    var number: pid_t { -1000 - pid_t(path.hashValue & 0xFFFFFF) }

    private static let boot: String? = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var name = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &name, &size, nil, 0) == 0 else { return nil }
        return String(cString: name)
    }()

    /// What macOS calls the keyboard and the mouse as a whole.
    private static let everywhere = "*allApps"

    private struct State: Decodable {
        struct Session: Decodable { let bootSessionUUID: String }
        let session: Session
        let usage: [Use]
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

/// Tells of each app once for as long as it runs: macOS drops one that's quiet for a while, and adds it
/// again as it next does something.
@MainActor
final class AppControlWatch {
    static let shared = AppControlWatch()

    /// The app a process is, or nil for one that's gone or not to be told of.
    var app: (pid_t) -> (name: String, path: String)? = AppControlWatch.running
    /// Those with a hold on the keyboard or the mouse: they're on macOS's list for as long as they have it,
    /// so those there before Glance opened are known without reading hours of its log, 9 s of work.
    var holding: () -> [(pid: pid_t, reach: AppControl.Reach)] = AppControlWatch.taps
    /// Those macOS lists though they aren't at it any more.
    var past: () -> [AppControlPast] = AppControlPast.now
    /// A process as macOS's log has it, by its number and which of those that had it.
    var client: (pid_t) -> String = AppControlWatch.numbered
    /// The welcome tour has the notch, which shows nothing of this then: it's told once that's over.
    var isTouring: () -> Bool = { OnboardingWindowController.isOpen }
    /// Those macOS has added since, the latest first.
    private var now: [AppControl.App] = []
    private var told: Set<String> = []
    private var waits = false
    private var onChange: ((AppControl) -> Void)?
    private var reader: LogFeed.Reader?
    private var retry: Task<Void, Never>?
    /// How long the notch takes to be there, as Glance opens or the tour ends.
    private let settles: Double

    init(settles: Double = 1.5) { self.settles = settles }

    func start(onChange: @escaping (AppControl) -> Void) {
        self.onChange = onChange
        follow()
    }

    private func follow() {
        guard AppControl.isTold, reader == nil else { return }
        // What went on unheard may have ended.
        now = []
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
        guard case .began(let reach) = line.event, let app = named(line.pid, reach) else { return }
        now.insert(app, at: 0)
        guard told.insert(line.client).inserted else { return }
        tell(everyone)
    }

    /// Those who began before Glance listened: macOS's log says so once, as they begin, which can be days before
    /// (the user, 2026-12-25: "not showing on the notch when its running").
    func catchUp(onChange: ((AppControl) -> Void)? = nil) {
        if let onChange { self.onChange = onChange }
        let everyone = everyone, new = everyone.filter { $0.before == nil && told.insert(client($0.pid)).inserted }
        guard !new.isEmpty else { return }
        tell(new + everyone.filter { !new.contains($0) })
    }

    private func tell(_ apps: [AppControl.App]) {
        waits = isTouring()
        if !waits, !apps.isEmpty { onChange?(AppControl(apps: apps)) }
    }

    /// The notch is back at what it does: those still in control are told of, if any began meanwhile.
    func tourEnded() {
        guard waits else { return }
        settled { if !$0.active.isEmpty { $0.tell($0.everyone) } }
    }

    /// All macOS lists, the latest first: those at it now, then those that were before.
    private var everyone: [AppControl.App] {
        let active = active
        func place(_ path: String) -> String { URL(filePath: path).standardizedFileURL.path }
        let there = Set(active.map { place($0.path) })
        return active
            + past().filter { !there.contains(place($0.path)) && $0.bundle != Bundle.main.bundleIdentifier && !Self.isApples($0.path) }.map {
                AppControl.App(pid: $0.number, name: $0.name, path: $0.path, reach: .controls, before: $0.before)
            }
    }

    /// Those macOS has told of, and any others with a hold on the keyboard or the mouse.
    private var active: [AppControl.App] {
        now.filter { app($0.pid) != nil }
            + holding().filter { held in !now.contains { $0.pid == held.pid } }.compactMap { held in
                named(held.pid, held.reach).flatMap { Self.isApples($0.path) ? nil : $0 }
            }
    }

    private func named(_ pid: pid_t, _ reach: AppControl.Reach) -> AppControl.App? {
        app(pid).map { AppControl.App(pid: pid, name: $0.name, path: $0.path, reach: reach) }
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

    /// The size it's drawn at for its ink to be this tall, and how wide it is then.
    @MainActor static func ink(height: CGFloat) -> (size: CGFloat, width: CGFloat) {
        guard let (_, ink) = drawn, ink.height > 0 else { return (height, height) }
        return (100 * height / ink.height, ink.width * height / ink.height)
    }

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

/// Clicked, or pointed at: a row of every app that controls the Mac, as the screen shared opens to those
/// sharing it (the user, 2026-12-24: "put the image on the right, text on the left, keep the elements the
/// same size as in other live activities ... and make a ways to see multiple"). Pressing an icon turns the
/// row to it, and pressing the lit one brings its app forward.
struct AppControlExtendedView: View {
    let control: AppControl
    /// The one it's turned to; none, the one that has just begun.
    let chosen: pid_t?
    var hovered: AlertButton?
    let camera: CGFloat
    let restingHeight: CGFloat
    var press: (AppControl.App) -> Void = { _ in }
    @Environment(\.hasCamera) private var hasCamera

    /// As tall as the symbol of a screen shared.
    @MainActor private static var ink: (size: CGFloat, width: CGFloat) { AppControlMark.ink(height: RecordingLook.openShareInk.ink.height) }

    @MainActor private static func entry(_ app: AppControl.App) -> AppRow.Entry { AppRow.Entry(name: app.name, doing: app.words, symbol: ink.width) }

    @MainActor static func width(of control: AppControl, chosen: pid_t?, restingHeight h: CGFloat, camera: CGFloat, hasCamera: Bool) -> CGFloat {
        AppRow.width(of: control.app(chosen).map(entry), among: control.apps.count, camera: camera, hasCamera: hasCamera, restingHeight: h)
    }

    /// Each side of the camera.
    @MainActor static func wing(for control: AppControl, chosen: pid_t? = nil, restingHeight h: CGFloat, closedWidth: CGFloat, hasCamera: Bool = true) -> CGFloat {
        ((width(of: control, chosen: chosen, restingHeight: h, camera: closedWidth, hasCamera: hasCamera) - closedWidth) / 2).rounded(.up)
    }

    var body: some View {
        let h = restingHeight, width = camera + Self.wing(for: control, chosen: chosen, restingHeight: h, closedWidth: camera, hasCamera: hasCamera) * 2
        if let app = control.app(chosen) {
            ZStack {
                AppRowWords(
                    entry: Self.entry(app), color: AppControl.blue, width: width, camera: camera, restingHeight: h, among: control.apps.count,
                    baseline: AppRow.baseline(control.apps.map(\.name), restingHeight: h)
                ) {
                    AppControlMark(size: Self.ink.size).accessibilityHidden(true)
                }
                // One into the other, as the screen shared turns to another app.
                .id(app)
                .transition(.opacity)
                icons(lit: app)
                    .padding(.trailing, TimerLayout.buttonEdge(h))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(width: width, height: TimerLayout.rowHeight(h))
        }
    }

    /// Those that show when there are more than there's room for: the lit one in the middle, or as near
    /// it as the row's ends allow, so pressing the last in sight brings the next.
    static func shown(of count: Int, lit: Int) -> Range<Int> {
        let first = min(max(lit - AppRow.most / 2, 0), max(count - AppRow.most, 0))
        return first..<min(first + AppRow.most, count)
    }

    @ViewBuilder private func icons(lit: AppControl.App) -> some View {
        let side = TimerLayout.content(restingHeight), count = control.apps.count
        let shown = Self.shown(of: count, lit: control.apps.firstIndex(of: lit) ?? 0)
        let row = HStack(spacing: 0) {
            ForEach(Array(control.apps.enumerated()), id: \.element) { index, app in
                let isLit = app == lit, button = AlertButton.app(app)
                AppRowIcon(icon: app.icon, side: side, lit: isLit, hovered: hovered == button)
                    .reportsFrame(shown.contains(index) ? button : nil, fills: false)
                    .spokenButton(isLit ? String(localized: "Open \(app.name)") : app.name) { press(app) }
                    .accessibilityAddTraits(count > 1 && isLit ? .isSelected : [])
            }
        }
        if count > AppRow.most {
            row
                .offset(x: AppRow.fade - CGFloat(shown.lowerBound) * side)
                .frame(width: AppRow.icons(count, restingHeight: restingHeight) + AppRow.fade * 2, alignment: .leading)
                .mask { AppRowFade() }
                .padding(.horizontal, -AppRow.fade)
        } else {
            row
        }
    }
}
