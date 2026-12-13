//
//  ScreenSharing.swift
//  Glance
//
//  Created by Gaty on 09/12/2026.
//

import AppKit
import os

/// The screen shared by another app, as macOS 27.3 shows it in the menu bar's Audio and Video pill:
/// a blue screen with a person in it, while a call app shares the screen or any app captures it.
/// Which apps, in the order they started.
struct ScreenSharing: Equatable {
    struct App: Equatable {
        let name: String
        let bundle: String
    }

    let apps: [App]

    /// Their names as one line: "Discord", or "Discord and Zoom".
    var names: String { ListFormatter.localizedString(byJoining: apps.map(\.name)) }
}

/// Control Center's list of what each app is using now, which it logs for its menu bar indicators
/// whenever it changes (`com.apple.controlcenter`, `sensor-indicators`), and from which the Audio and
/// Video pill is drawn: `Sorted active attributions from SystemStatus update: [[mic] Discord
/// (com.hnc.Discord), [scr] Discord (com.hnc.Discord), …]`, `[]` once nothing is (read 2026-12-09).
/// `scr` is the screen, `mic` the microphone, `aud` sound heard, `loc` the location.
enum SensorAttributions {
    static let prefix = "Sorted active attributions from SystemStatus update: "
    /// What the screen is captured for.
    static let screen = "scr"

    struct Attribution: Equatable {
        let kind: String
        let name: String
        let bundle: String
    }

    /// Each one in a line of Control Center's, or nil for any other line. A name can hold brackets of
    /// its own: the bundle is the last before the next one or the end.
    static func parse(_ message: String) -> [Attribution]? {
        guard message.hasPrefix(prefix) else { return nil }
        let list = message.dropFirst(prefix.count)
        guard list.hasPrefix("["), list.hasSuffix("]") else { return nil }
        let inside = String(list.dropFirst().dropLast())
        let entry = #/\[([a-z]+)\] (.*?) \(([^()\s]+)\)(?=, \[[a-z]+\] |$)/#
        return inside.matches(of: entry).map { Attribution(kind: String($0.output.1), name: String($0.output.2), bundle: String($0.output.3)) }
    }

    /// The apps capturing the screen in a line, once each, but those left out: Glance's own pictures,
    /// such as `BannerCover`'s, and macOS's screen recording, which shows as its own activity.
    static func sharing(in message: String, ignoring ignored: Set<String>) -> [ScreenSharing.App]? {
        guard let attributions = parse(message) else { return nil }
        var apps: [ScreenSharing.App] = []
        for attribution in attributions where attribution.kind == screen && !ignored.contains(attribution.bundle) {
            guard !apps.contains(where: { $0.bundle == attribution.bundle }) else { continue }
            apps.append(ScreenSharing.App(name: attribution.name, bundle: attribution.bundle))
        }
        return apps
    }
}

/// Which apps share the screen, from Control Center's lines as they come. One that captures the screen
/// for a moment, as a screenshot does, never shows: it shows once it's shared for `startAfter`. One
/// sharing drops out of the list now and then for a few milliseconds (Discord's, 17 ms, 2026-12-09),
/// so it ends once it's been gone for `endAfter`.
struct SharingTracker {
    static let startAfter: TimeInterval = 1
    static let endAfter: TimeInterval = 1.5

    private struct Run {
        var app: ScreenSharing.App
        let start: Date
        var goneSince: Date?
        var shown = false
    }

    private var runs: [String: Run] = [:]

    /// Control Center's list said these share the screen then.
    mutating func heard(_ apps: [ScreenSharing.App], at date: Date) {
        for app in apps {
            if runs[app.bundle] == nil {
                runs[app.bundle] = Run(app: app, start: date)
            } else {
                runs[app.bundle]?.goneSince = nil
                runs[app.bundle]?.app = app
            }
        }
        for (bundle, run) in runs where run.goneSince == nil && !apps.contains(where: { $0.bundle == bundle }) {
            runs[bundle]?.goneSince = date
        }
    }

    /// What shows now: those shared long enough, until they've been gone long enough.
    mutating func settle(at now: Date) -> ScreenSharing? {
        for (bundle, run) in runs {
            if let gone = run.goneSince {
                if now.timeIntervalSince(gone) >= Self.endAfter || !run.shown { runs[bundle] = nil }
            } else if !run.shown, now.timeIntervalSince(run.start) >= Self.startAfter {
                runs[bundle]?.shown = true
            }
        }
        let shown = runs.values.filter(\.shown).sorted { ($0.start, $0.app.bundle) < ($1.start, $1.app.bundle) }
        return shown.isEmpty ? nil : ScreenSharing(apps: shown.map(\.app))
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
/// already shared. While the notch shows it, the pill is covered (see `SharingPillCover`).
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
    nonisolated static var ignored: Set<String> { screenshot.union([Bundle.main.bundleIdentifier ?? "dev.vibe.Glance", "dev.vibe.Glance"]) }

    private var tracker = SharingTracker()
    private var started = false
    private var wanted = false
    private var benching = false
    private var process: Process?
    private var restart: Task<Void, Never>?
    private var clock: Timer?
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
        let process = self.process
        self.process = nil
        process?.terminate()
        clock?.invalidate()
        clock = nil
        tracker = SharingTracker()
        if sharing != nil { sharing = nil }
    }

    private func launch() {
        guard wanted, process == nil else { return }
        generation += 1
        let generation = self.generation
        heardLive = false
        tracker = SharingTracker()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = ["stream", "--style", "ndjson", "--predicate", Self.predicate]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let lines = SharingLines()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            let messages = lines.adding(chunk).compactMap(Self.message)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for message in messages { ScreenSharingWatch.shared.heard(message.text, at: .now, generation: generation, live: true) }
                }
            }
        }
        process.terminationHandler = { _ in
            pipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async { MainActor.assumeIsolated { ScreenSharingWatch.shared.ended(generation) } }
        }
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            scheduleRestart()
            return
        }
        self.process = process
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
        guard generation == self.generation, process?.isRunning != true else { return }
        process = nil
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
        guard generation == self.generation, wanted, let apps = SensorAttributions.sharing(in: message, ignoring: Self.ignored) else { return }
        if live { heardLive = true }
        tracker.heard(apps, at: date)
        if live { publish() }
    }

    private func publish() {
        let now = Date.now
        let next = tracker.settle(at: now)
        if next != sharing {
            Self.log.notice("Screen sharing: \(next?.apps.map(\.bundle).joined(separator: ", ") ?? "none", privacy: .public)")
            sharing = next
        }
        clock?.invalidate()
        clock = nil
        guard let change = tracker.nextChange() else { return }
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
    nonisolated static func timestamp(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        return formatter.date(from: text)
    }

    /// Brings an app sharing the screen forward, a window of its own opened again if none shows, as
    /// it's there the sharing is stopped. At the bench, the made-up one stops.
    func open(_ app: ScreenSharing.App) {
        if benching { return ActivityBench.shared.stopped(.screenSharing) }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundle) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Made up, at the bench, or none.
    func bench(_ sharing: ScreenSharing?) {
        benching = true
        self.sharing = sharing
    }
}

/// Bytes from log, read off the main thread, cut into lines.
private final class SharingLines: @unchecked Sendable {
    private var pending = Data()

    func adding(_ chunk: Data) -> [Data] {
        pending.append(chunk)
        var lines: [Data] = []
        while let end = pending.firstIndex(of: 0x0A) {
            lines.append(Data(pending[pending.startIndex..<end]))
            pending.removeSubrange(pending.startIndex...end)
        }
        return lines
    }
}
