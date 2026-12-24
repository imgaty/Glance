//
//  ScreenSharing.swift
//  Glance
//
//  Created by Gaty on 09/12/2026.
//

import AppKit
import os

/// The screen shared by another app, as macOS 27.3 shows it in the menu bar's Audio and Video pill:
/// a blue screen with a person in it, while a call app shares the screen or any app captures it. With
/// it, every app the pill lists then, as the pill is hidden while the notch shows this, and its panel
/// switches between them (the user, 2026-12-23, with Discord sharing and Glance listening for the
/// call's waveform).
struct ScreenSharing: Equatable {
    struct App: Equatable {
        /// What puts an app in the pill's list, by Control Center's names for it, the most telling
        /// first. The sound of other apps, or where the Mac is, doesn't on its own.
        enum Use: String, CaseIterable {
            case screen = "scr", camera = "cam", microphone = "mic"
        }

        let name: String
        let bundle: String
        var uses: Set<Use> = [.screen]

        var shares: Bool { uses.contains(.screen) }
        /// The one its symbol and its color stand for.
        var use: Use { Use.allCases.first(where: uses.contains) ?? .screen }
        /// What it's doing, in macOS's own words for it.
        var doing: String {
            switch use {
            case .screen: String(localized: "Currently Sharing")
            case .camera: uses.contains(.microphone) ? String(localized: "Camera & Microphone") : String(localized: "Camera")
            case .microphone: String(localized: "Microphone")
            }
        }
    }

    /// Those sharing the screen, in the order they started, then the others, in theirs.
    let apps: [App]

    /// The names of those sharing as one line: "Discord", or "Discord and Zoom".
    var names: String { ListFormatter.localizedString(byJoining: apps.filter(\.shares).map(\.name)) }

    /// The one chosen, while it's there, or else the first.
    func app(_ chosen: String?) -> App? { apps.first { $0.bundle == chosen } ?? apps.first }
}

/// Control Center's list of what each app is using now, which it logs for its menu bar indicators
/// whenever it changes (`com.apple.controlcenter`, `sensor-indicators`), and from which the Audio and
/// Video pill is drawn: `Sorted active attributions from SystemStatus update: [[mic] Discord
/// (com.hnc.Discord), [scr] Discord (com.hnc.Discord), …]`, `[]` once nothing is (read 2026-12-09).
/// `scr` is the screen, `cam` the camera, `mic` the microphone, `aud` sound heard, `loc` the location:
/// all it has, by its code (macOS 27.3).
enum SensorAttributions {
    static let prefix = "Sorted active attributions from SystemStatus update: "
    /// What the screen is captured for.
    static let screen = ScreenSharing.App.Use.screen.rawValue

    struct Attribution: Equatable {
        let kind: String
        let name: String
        let bundle: String
    }

    /// Each one in a line of Control Center's, or nil for any other line. A name can hold brackets of
    /// its own: the bundle is the last before the next one or the end. A program that isn't an app
    /// has none, `[scr] drawn ()` (2026-12-13), which once swallowed the entry after it.
    static func parse(_ message: String) -> [Attribution]? {
        guard message.hasPrefix(prefix) else { return nil }
        let list = message.dropFirst(prefix.count)
        guard list.hasPrefix("["), list.hasSuffix("]") else { return nil }
        let inside = String(list.dropFirst().dropLast())
        let entry = #/\[([a-z]+)\] (.*?) \(([^()\s]*)\)(?=, \[[a-z]+\] |$)/#
        return inside.matches(of: entry).map { Attribution(kind: String($0.output.1), name: String($0.output.2), bundle: String($0.output.3)) }
    }

    /// The apps the pill lists for a line, once each, with what each uses. Left out are `recorders`,
    /// macOS's screen recording, which shows as its own activity; programs that aren't apps, which have
    /// no app to show; and pictures of the screen taken by Glance's `own` apps, such as `BannerCover`'s.
    /// Glance listening, as it does to draw a call's waveform, is listed as any app is.
    static func apps(in message: String, recorders: Set<String>, own: Set<String>) -> [ScreenSharing.App]? {
        guard let attributions = parse(message) else { return nil }
        var apps: [ScreenSharing.App] = []
        for attribution in attributions where !attribution.bundle.isEmpty && !recorders.contains(attribution.bundle) {
            guard let use = ScreenSharing.App.Use(rawValue: attribution.kind), use != .screen || !own.contains(attribution.bundle) else { continue }
            if let index = apps.firstIndex(where: { $0.bundle == attribution.bundle }) {
                apps[index].uses.insert(use)
            } else {
                apps.append(ScreenSharing.App(name: attribution.name, bundle: attribution.bundle, uses: [use]))
            }
        }
        return apps
    }
}

/// Which apps share the screen, and which others the pill lists with them, from Control Center's lines
/// as they come. One that captures the screen for a moment, as a screenshot does, never shows: it shows
/// once it's shared for `startAfter`. One sharing drops out of the list now and then for a few
/// milliseconds (Discord's, 17 ms, 2026-12-09), so it ends once it's been gone for `endAfter`. The camera
/// and the microphone are followed the same way, each on its own.
struct SharingTracker {
    static let startAfter: TimeInterval = 1
    static let endAfter: TimeInterval = 1.5

    private struct Key: Hashable {
        let bundle: String
        let use: ScreenSharing.App.Use
    }

    private struct Run {
        var name: String
        let start: Date
        var goneSince: Date?
        var shown = false
    }

    private var runs: [Key: Run] = [:]

    /// Control Center's list said these were in use then.
    mutating func heard(_ apps: [ScreenSharing.App], at date: Date) {
        var listed: Set<Key> = []
        for app in apps {
            for use in app.uses {
                let key = Key(bundle: app.bundle, use: use)
                listed.insert(key)
                if runs[key] == nil { runs[key] = Run(name: app.name, start: date) }
                runs[key]?.goneSince = nil
                runs[key]?.name = app.name
            }
        }
        for (key, run) in runs where run.goneSince == nil && !listed.contains(key) { runs[key]?.goneSince = date }
    }

    /// What shows now, while the screen's shared: what's been in use long enough, until it's been gone
    /// long enough.
    mutating func settle(at now: Date) -> ScreenSharing? {
        for (key, run) in runs {
            if let gone = run.goneSince {
                if now.timeIntervalSince(gone) >= Self.endAfter || !run.shown { runs[key] = nil }
            } else if !run.shown, now.timeIntervalSince(run.start) >= Self.startAfter {
                runs[key]?.shown = true
            }
        }
        let shown = runs.filter(\.value.shown)
        guard shown.contains(where: { $0.key.use == .screen }) else { return nil }
        let apps = Dictionary(grouping: shown, by: \.key.bundle).map { bundle, runs in
            let first = runs.min { $0.value.start < $1.value.start }
            let shares = runs.first { $0.key.use == .screen }
            return (
                shares: shares != nil, start: (shares ?? first)?.value.start ?? now,
                app: ScreenSharing.App(name: first?.value.name ?? "", bundle: bundle, uses: Set(runs.map(\.key.use)))
            )
        }
        return ScreenSharing(
            apps: apps.sorted { ($0.shares ? 0 : 1, $0.start, $0.app.bundle) < ($1.shares ? 0 : 1, $1.start, $1.app.bundle) }.map(\.app))
    }

    /// When what shows could next change with nothing more heard.
    func nextChange() -> Date? {
        runs.values.compactMap { run in
            if let gone = run.goneSince { return run.shown ? gone + Self.endAfter : nil }
            return run.shown ? nil : run.start + Self.startAfter
        }
        .min()
    }
}

/// The screen being shared, by Control Center's list (see `SensorAttributions`), read as `log stream`
/// gives it, about as soon as the pill shows. As Glance starts, the last hour's lines say what's
/// already shared. It shows in one place: the notch shows it while the pill can be covered (see
/// `SharingPillCover`), and until then it's the pill's alone, with macOS asked for what covering it
/// needs (the user, 2026-12-23: it "shows both on notch and menubar").
@MainActor
final class ScreenSharingWatch: ObservableObject {
    static let shared = ScreenSharingWatch()

    @Published private(set) var sharing: ScreenSharing?

    /// What's followed: `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "screenSharing"'`.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "screenSharing")
    nonisolated static let predicate = #"process == "ControlCenter" AND eventMessage BEGINSWITH "\#(SensorAttributions.prefix)""#
    /// How far back Glance looks as it starts: about 4 s of reading.
    nonisolated static let history = "1h"
    /// macOS's screen recording, Glance's own activity. The list has it by the app its toolbar is or
    /// as `Screenshot (com.apple.systemuiserver)`, as macOS 27.3 does (the user's, 2026-12-13).
    nonisolated static let screenshot: Set<String> = ["com.apple.screencaptureui", "com.apple.systemuiserver"]
    /// How often it's checked whether the pill can be covered by now, while the screen's shared and it can't.
    nonisolated static let looksAgain: TimeInterval = 2

    private var tracker = SharingTracker()
    private var started = false
    private var wanted = false
    private var benching = false
    private var reader: LogFeed.Reader?
    private var restart: Task<Void, Never>?
    private var clock: Timer?
    /// The screen's shared, and the pill can't be covered.
    private var waiting = false
    /// Glance's Settings, for its own icon.
    var openSettings: (() -> Void)?
    /// Lines heard live since the stream started, after which what the history says is old.
    private var heardLive = false
    private var generation = 0

    func start() {
        guard !started, ActivityBench.scene == nil else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ScreenSharingWatch.shared.update() }
        }
        center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ScreenSharingWatch.shared.stop() }
        }
        update()
    }

    nonisolated static var enabled: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: Preferences.activityScreenSharing) && defaults.bool(forKey: Preferences.notchEnabled)
            && LiveActivityPlace.allows(Preferences.activityScreenSharing, in: defaults)
    }

    private func update() {
        guard !benching else { return }
        let on = Self.enabled
        guard on != wanted else { return }
        wanted = on
        if on {
            launch()
        } else {
            stop()
        }
    }

    private func stop() {
        wanted = false
        restart?.cancel()
        reader?.stop()
        reader = nil
        clock?.invalidate()
        clock = nil
        tracker = SharingTracker()
        waiting = false
        if sharing != nil { sharing = nil }
    }

    private func launch() {
        guard wanted, reader == nil else { return }
        generation += 1
        let generation = self.generation
        heardLive = false
        tracker = SharingTracker()
        let lines = LogLines()
        let reader = LogFeed.shared.read(.capture) { chunk in
            let messages = lines.lines(adding: chunk).compactMap(Self.message)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for message in messages { ScreenSharingWatch.shared.heard(message.text, at: .now, generation: generation, live: true) }
                }
            }
        } ended: {
            ScreenSharingWatch.shared.ended(generation)
        }
        guard let reader else { return scheduleRestart() }
        self.reader = reader
        Self.log.notice("Following Control Center's list of what captures the screen")
        readHistory(generation)
    }

    /// What's already shared as Glance starts: Control Center's lines of the last hour, in order.
    private func readHistory(_ generation: Int) {
        Task.detached(priority: .utility) {
            let messages = Self.history(Self.predicate)
            await MainActor.run {
                let watch = ScreenSharingWatch.shared
                guard watch.generation == generation, !watch.heardLive else { return }
                for message in messages { watch.heard(message.text, at: message.date ?? .now, generation: generation, live: false) }
                watch.publish()
            }
        }
    }

    nonisolated private static func history(_ predicate: String) -> [(text: String, date: Date?)] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = ["show", "--last", history, "--style", "ndjson", "--predicate", predicate]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data.split(separator: 0x0A).compactMap { message(Data($0)) }
    }

    private func ended(_ generation: Int) {
        guard generation == self.generation else { return }
        reader = nil
        scheduleRestart()
    }

    private func scheduleRestart() {
        guard wanted else { return }
        restart?.cancel()
        restart = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.launch()
        }
    }

    private func heard(_ message: String, at date: Date, generation: Int, live: Bool) {
        guard generation == self.generation, wanted, let apps = Self.apps(in: message) else { return }
        if live { heardLive = true }
        tracker.heard(apps, at: date)
        if live { publish() }
    }

    /// The apps in a line of Control Center's, Glance's own pictures and macOS's recorder left out.
    nonisolated static func apps(in message: String) -> [ScreenSharing.App]? {
        SensorAttributions.apps(in: message, recorders: screenshot, own: SharingPillCover.own)
    }

    /// Where a share shows: in the notch while macOS's pill can be covered, or else in the pill alone.
    nonisolated static func shown(_ shared: ScreenSharing?, covers: Bool) -> ScreenSharing? { covers ? shared : nil }

    private func publish() {
        let now = Date.now
        let shared = tracker.settle(at: now)
        let covers = SharingPillCover.isAllowed
        let next = Self.shown(shared, covers: covers)
        if next != sharing {
            Self.log.notice("Screen sharing: \(next?.apps.map { "\($0.bundle) \($0.use.rawValue)" }.joined(separator: ", ") ?? "none", privacy: .public)")
            sharing = next
        }
        let waits = shared != nil && !covers
        if waits != waiting {
            waiting = waits
            if waits { Self.log.notice("The screen's shared, and left to macOS's pill, which Glance isn't allowed to cover") }
        }
        if waits { SharingPillCover.askToCover() }
        clock?.invalidate()
        clock = nil
        guard let change = [tracker.nextChange(), waits ? now + Self.looksAgain : nil].compactMap(\.self).min() else { return }
        let timer = Timer(timeInterval: max(change.timeIntervalSince(now), 0.05), repeats: false) { _ in
            MainActor.assumeIsolated { ScreenSharingWatch.shared.publish() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    /// A log line's words and when it was written.
    nonisolated static func message(_ line: Data) -> (text: String, date: Date?)? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let text = object["eventMessage"] as? String else { return nil }
        return (text, (object["timestamp"] as? String).flatMap(timestamp))
    }

    /// log's time: `2026-12-09 22:47:29.588826+0000`.
    nonisolated static func timestamp(_ text: String) -> Date? { logTime.date(from: text) }

    /// Made once, as an hour of history can have many lines.
    private nonisolated static let logTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        return formatter
    }()

    /// Brings an app forward, a window of its own opened again if none shows, as it's there what it's
    /// doing is stopped: for Glance, its Settings. At the bench, the made-up share stops.
    func open(_ app: ScreenSharing.App) {
        if benching { return ActivityBench.shared.stopped(.screenSharing) }
        if SharingPillCover.own.contains(app.bundle), let openSettings { return openSettings() }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundle) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Made up, at the bench, or none.
    func bench(_ sharing: ScreenSharing?) {
        benching = true
        self.sharing = sharing
    }
}
