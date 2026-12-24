//
//  LogFeed.swift
//  Glance
//
//  Created by Gaty on 21/12/2026.
//

import AppKit

/// macOS's system log as it's written, by one `log stream` for all of Glance. Each of those who read it
/// started one of its own, up to seven, 3 MB apiece (measured 2026-12-21).
@MainActor
final class LogFeed {
    static let shared = LogFeed()

    /// What's read from the log. The one stream has all of it, whoever is reading, so nothing is missed
    /// while a stream starts over for another reader.
    enum Topic: CaseIterable, Sendable {
        case banners, levels, focus, calls, capture, airDrop, menuBar, control

        var predicate: String {
            switch self {
            case .banners: BannerCover.predicate
            case .levels: LevelWatch.predicate
            case .focus: FocusStateLine.predicate
            case .calls: CallLiveActivity.predicate
            case .capture: ScreenSharingWatch.predicate
            case .airDrop: AirDropRequests.predicate
            case .menuBar: StatusItemLog.predicate
            case .control: AppControlLine.predicate
            }
        }

        /// Words only Glance's own streams, of this version or before, look for.
        fileprivate var signature: String {
            switch self {
            case .banners: "PostingBanner: Type"
            case .levels: "Did present banner of type VolumeSystemBannerContent"
            case .focus: FocusStateLine.prefix
            case .calls: "resolvedStatusChangedForCall"
            case .capture: SensorAttributions.prefix
            case .airDrop: "Receive StateMachine"
            case .menuBar: "Creating status item"
            case .control: AppControlLine.signature
            }
        }
    }

    /// One who reads it, until told to stop or until the stream ends by itself.
    @MainActor
    final class Reader {
        fileprivate(set) var isReading = true
        fileprivate let ended: () -> Void
        private weak var feed: LogFeed?

        fileprivate init(of feed: LogFeed, ended: @escaping () -> Void) { (self.feed, self.ended) = (feed, ended) }

        func stop() { feed?.stop(self) }
    }

    /// `log stream` itself, while anyone reads.
    private(set) var stream: Process?
    private var readers: [ObjectIdentifier: Reader] = [:]
    private let sorting = Sorting()
    private var quitting: NSObjectProtocol?
    private var swept = false

    /// Reads a topic from now on: `heard` gets the lines about it, whole and in order, off the main
    /// thread. `ended` is told if the stream ends by itself, and may read again. Nil if it can't be read.
    func read(_ topic: Topic, heard: @escaping @Sendable (Data) -> Void, ended: @escaping () -> Void) -> Reader? {
        guard start() else { return nil }
        let reader = Reader(of: self, ended: ended)
        readers[ObjectIdentifier(reader)] = reader
        sorting.add(ObjectIdentifier(reader), topic: topic, heard: heard)
        return reader
    }

    private func stop(_ reader: Reader) {
        guard readers.removeValue(forKey: ObjectIdentifier(reader)) != nil else { return }
        reader.isReading = false
        sorting.remove(ObjectIdentifier(reader))
        if readers.isEmpty { end() }
    }

    private func start() -> Bool {
        guard stream == nil else { return true }
        endLeftovers()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = ["stream", "--style", "ndjson", "--predicate", Topic.allCases.map { "(\($0.predicate))" }.joined(separator: " OR ")]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let lines = LogLines(), sorting = sorting
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            for line in lines.lines(adding: chunk) { sorting.sort(line) }
        }
        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(process) } }
        }
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return false
        }
        stream = process
        if quitting == nil {
            quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.end() }
            }
        }
        return true
    }

    private func end() {
        let process = stream
        stream = nil
        process?.terminate()
    }

    /// The stream ended by itself, as when the log's own service starts again: everyone reading is told.
    private func ended(_ process: Process) {
        guard stream === process else { return }
        stream = nil
        let told = readers.values
        readers = [:]
        sorting.removeAll()
        told.forEach { $0.isReading = false }
        told.forEach { $0.ended() }
    }

    /// A stream only notices Glance is gone when it next has a line to write, so those of a Glance that
    /// was stopped rather than quit stayed for hours, one topic's after another's. They belong to no app
    /// any more (their parent is `launchd`), which tells them from a stream in use.
    private func endLeftovers() {
        guard !swept else { return }
        swept = true
        let sweep = Process()
        sweep.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        sweep.arguments = ["-P", "1", "-f", Self.leftovers]
        sweep.standardOutput = FileHandle.nullDevice
        sweep.standardError = FileHandle.nullDevice
        try? sweep.run()
    }

    /// What the command line of one of Glance's own streams looks like.
    nonisolated static var leftovers: String {
        "^/usr/bin/log stream --style ndjson --predicate .*(" + Topic.allCases.map(\.signature).joined(separator: "|") + ")"
    }

    /// Hands each line to those who read its topic. The stream's lines come on its own queue, and
    /// readers come and go on the main thread.
    final class Sorting: @unchecked Sendable {
        private struct Listener {
            let topic: Topic
            let heard: @Sendable (Data) -> Void
        }

        private let lock = NSLock()
        private var listeners: [ObjectIdentifier: Listener] = [:]
        /// The topics' own predicates, which `log` takes as these are written.
        private let predicates = Dictionary(uniqueKeysWithValues: Topic.allCases.map { ($0, NSPredicate(format: $0.predicate)) })

        func add(_ id: ObjectIdentifier, topic: Topic, heard: @escaping @Sendable (Data) -> Void) {
            lock.withLock { listeners[id] = Listener(topic: topic, heard: heard) }
        }

        func remove(_ id: ObjectIdentifier) { lock.withLock { _ = listeners.removeValue(forKey: id) } }
        func removeAll() { lock.withLock { listeners = [:] } }

        func sort(_ line: Data) {
            guard let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                let message = entry["eventMessage"] as? String, let path = entry["processImagePath"] as? String
            else { return }
            let said = ["process": (path as NSString).lastPathComponent, "eventMessage": message]
            let topics = Set(predicates.filter { $0.value.evaluate(with: said) }.keys)
            let hearing = lock.withLock { listeners.values.filter { topics.contains($0.topic) } }
            for listener in hearing { listener.heard(line + Data([0x0A])) }
        }
    }
}
