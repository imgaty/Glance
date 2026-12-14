import AppKit

/// A named item from the public Shortcuts command-line catalog, known by its UUID, never its name.
struct ShortcutDefinition: Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let name: String

    static func catalog(_ output: String) throws -> [ShortcutDefinition] {
        var result: [ShortcutDefinition] = []
        var ids: Set<UUID> = []
        for line in output.split(whereSeparator: \.isNewline) {
            let text = String(line)
            guard text.hasSuffix(")"), let separator = text.range(of: " (", options: .backwards),
                let id = UUID(uuidString: String(text[separator.upperBound..<text.index(before: text.endIndex)]))
            else { throw ShortcutError.invalidCatalog }
            let name = String(text[..<separator.lowerBound])
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ShortcutError.invalidCatalog }
            if ids.insert(id).inserted { result.append(.init(id: id, name: name)) }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum ShortcutError: Error { case invalidCatalog, unavailable }

struct ShortcutRun: Identifiable, Equatable, Sendable {
    enum State: Equatable, Sendable {
        case starting, running, stopping, stopDelayed
        case completed, stopped, endedAfterStop, failed

        var active: Bool { [.starting, .running, .stopping, .stopDelayed].contains(self) }
        var title: String {
            switch self {
            case .starting: String(localized: "Starting Shortcut…")
            case .running: String(localized: "Running Shortcut")
            case .stopping: String(localized: "Stopping Shortcut…")
            case .stopDelayed: String(localized: "Shortcut Is Still Running")
            case .completed: String(localized: "Shortcut Complete")
            case .stopped: String(localized: "Shortcut Stopped")
            case .endedAfterStop: String(localized: "Shortcut Run Ended")
            case .failed: String(localized: "Shortcut Couldn't Finish")
            }
        }
    }

    let id: UUID
    /// The shortcut, by its name once Shortcuts' catalog has given it.
    var shortcut: ShortcutDefinition
    let startedAt: Date
    /// The published progress it's followed by (see `ShortcutProgressWatch`), which also stops it:
    /// every run is started outside Glance (Terminal, the Shortcuts app, the menu bar, an
    /// automation). Nil only for the bench's and Settings' fixtures.
    var elsewhere: Int?
    /// Whether Shortcuts said which shortcut it is; it may not.
    var identified = true
    var state: State = .starting
    var message: String?
    /// How far it's got, as Shortcuts publishes it (see `ShortcutProgressWatch`); nil until it says.
    var progress: Double?

    var canStop: Bool { state == .running || state == .stopDelayed }
    /// Over with nothing more to see in the notch: done or stopped. One that failed stays, to be
    /// read.
    var closesByItself: Bool { state == .completed || state == .stopped || state == .endedAfterStop }
    var spoken: String { "\(shortcut.name), \(state.title)" }

    /// Entirely local presentation data for Settings and the isolated activity bench.
    static func fixture(state: State = .running, ordinal: Int = 0) -> ShortcutRun {
        let id = UUID(uuidString: ordinal == 0 ? "00000000-0000-0000-0000-000000000101" : "00000000-0000-0000-0000-000000000102")!
        let definition = ShortcutDefinition(
            id: UUID(uuidString: ordinal == 0 ? "00000000-0000-0000-0000-000000000201" : "00000000-0000-0000-0000-000000000202")!,
            name: ordinal == 0 ? String(localized: "Morning Routine") : String(localized: "Organize Notes"))
        var run = ShortcutRun(id: id, shortcut: definition, startedAt: Date(timeIntervalSince1970: 1_800_000_000), state: state)
        if state == .failed { run.message = String(localized: "The shortcut couldn't complete its action.") }
        return run
    }
}

struct ShortcutShown: Equatable {
    var run: ShortcutRun
    /// The shortcut's color and icon, once Shortcuts has given them.
    var look: ShortcutLook? = nil
    /// What shows: its own look, or a new shortcut's until then.
    var shownLook: ShortcutLook { look ?? .newShortcut }
    var status: String { run.state.title }
    var spoken: String { run.spoken }
}

/// Where runs' shortcuts are named from: Shortcuts' catalog.
@MainActor
protocol ShortcutRunning {
    func catalog() async throws -> [ShortcutDefinition]
}

/// Reads Shortcuts' catalog through Apple's public command-line tool, to name runs started
/// elsewhere.
@MainActor
final class ShortcutCLI: ShortcutRunning {
    func catalog() async throws -> [ShortcutDefinition] {
        try await Task.detached(priority: .utility) {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list", "--show-identifiers"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 10, execute: timeout)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timeout.cancel()
            guard process.terminationReason == .exit, process.terminationStatus == 0,
                data.count <= 2_000_000, let text = String(data: data, encoding: .utf8)
            else { throw ShortcutError.unavailable }
            return try ShortcutDefinition.catalog(text)
        }.value
    }
}

/// Tracks shortcuts' runs, all started outside Glance (the Shortcuts app, Terminal, other apps), as
/// Shortcuts publishes them (see `ShortcutProgressWatch`). Concurrent runs of the same shortcut have
/// distinct identities and Stop actions. No input-wait state is inferred.
@MainActor
final class ShortcutActivity: ObservableObject {
    static let shared = ShortcutActivity(
        isEnabled: { UserDefaults.standard.object(forKey: Preferences.activityShortcuts) as? Bool ?? true },
        showsElsewhere: { LiveActivityPlace.allowsShortcutsElsewhere() }, recognitionBegan: { SystemRecognitionWatch.shared.lastBegan })
    @Published private(set) var runs: [ShortcutRun] = []
    @Published private(set) var shown: ShortcutShown?
    private let source: any ShortcutRunning
    private let live: Bool
    private let isEnabled: () -> Bool
    /// Whether runs, all started outside Glance, show in the notch; the bench's always do.
    private let showsElsewhere: () -> Bool
    /// When a song search macOS began last started listening (see `SystemRecognitionWatch`).
    private let recognitionBegan: () -> Date?
    /// Runs started elsewhere that were song searches, shown as music recognition, not as shortcuts.
    private var absorbed: [Int] = []
    /// A song search's run has ended: Control Center's search is over, whatever it found.
    var absorbedEnded: @MainActor () -> Void = {}
    /// Stops a run started elsewhere, by its published progress.
    private let cancelPublication: @MainActor (Int) -> Void
    private let stopDelay: Duration
    private var settingsObserver: NSObjectProtocol?
    private var benched = false
    private var benchDismissed: () -> Void = {}
    private(set) var benchActions: [String] = []
    private var simulated: Bool { benched || (live && ActivityBench.scene != nil) }
    private var pendingStops: [UUID: Task<Void, Never>] = [:]
    private var selected: UUID?
    private var catalogCache: [ShortcutDefinition] = []

    /// How long a run that's done, or that you stopped, shows how it ended before it goes, as the
    /// iPhone's shortcut leaves the Dynamic Island once its check is in. One that failed stays, to
    /// be read.
    private let closeDelay: Duration
    private var closing: [UUID: Task<Void, Never>] = [:]
    /// Which run each published progress belongs to.
    private var progressRuns: [Int: UUID] = [:]

    init(
        source: (any ShortcutRunning)? = nil, stopDelay: Duration = .seconds(8), closeDelay: Duration = .seconds(1.8),
        isEnabled: @escaping () -> Bool = { true }, showsElsewhere: @escaping () -> Bool = { true },
        recognitionBegan: @escaping () -> Date? = { nil }, cancelPublication: (@MainActor (Int) -> Void)? = nil
    ) {
        self.source = source ?? ShortcutCLI()
        live = source == nil
        self.stopDelay = stopDelay
        self.closeDelay = closeDelay
        self.isEnabled = isEnabled
        self.showsElsewhere = showsElsewhere
        self.recognitionBegan = recognitionBegan
        self.cancelPublication = cancelPublication ?? { ShortcutProgressWatch.shared.cancel($0) }
    }

    /// Closes a run that's over by itself, if it should (see `closeDelay`).
    private func closeLater(_ id: UUID) {
        guard let run = runs.first(where: { $0.id == id }), run.closesByItself else { return }
        closing[id]?.cancel()
        closing[id] = Task { [weak self, closeDelay] in
            try? await Task.sleep(for: closeDelay)
            guard !Task.isCancelled, let self else { return }
            closing[id] = nil
            dismiss(id)
        }
    }

    /// Display preferences never stop or forget a run; they only change what shows.
    func start() {
        guard settingsObserver == nil else { return }
        if live, !simulated {
            ShortcutProgressWatch.shared.changed = { [weak self] event in self?.progress(event) }
            ShortcutProgressWatch.shared.start()
        }
        settingsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
    }

    func settingsChanged() { publish() }

    func bench(_ runs: [ShortcutRun], selected: UUID? = nil, onDismiss: @escaping () -> Void = {}) {
        pendingStops.values.forEach { $0.cancel() }
        pendingStops = [:]
        benched = true
        benchActions = []
        benchDismissed = onDismiss
        self.runs = runs
        self.selected = selected ?? runs.first?.id
        publish()
    }

    func stop(_ id: UUID) {
        guard let index = runs.firstIndex(where: { $0.id == id }), runs[index].canStop else { return }
        if simulated {
            runs[index].state = .stopped
            benchActions.append("stop:\(id.uuidString)")
            publish()
            closeLater(id)
            return
        }
        guard let publication = runs[index].elsewhere else { return }
        // As Shortcuts' own Stop: the run's progress cancelled, which it ends on.
        runs[index].state = .stopping
        publish()
        cancelPublication(publication)
        guard runs.first(where: { $0.id == id })?.state == .stopping else { return }
        pendingStops[id]?.cancel()
        pendingStops[id] = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: stopDelay)
            guard !Task.isCancelled, let index = runs.firstIndex(where: { $0.id == id }), runs[index].state == .stopping
            else { return }
            runs[index].state = .stopDelayed
            publish()
        }
    }

    /// What Shortcuts published about a run.
    func progress(_ event: ShortcutProgressWatch.Event) {
        switch event {
        case .began(let publication, let shortcut, let fraction): progressChanged(publication: publication, shortcut: shortcut, fraction: fraction)
        case .progressed(let publication, let fraction):
            // Only one already told for: one left out as it began stays out.
            guard progressRuns[publication] != nil else { return }
            progressChanged(publication: publication, shortcut: nil, fraction: fraction)
        case .ended(let publication, let cancelled):
            if absorbed.contains(publication) {
                absorbed.removeAll { $0 == publication }
                absorbedEnded()
            }
            progressEnded(publication: publication, cancelled: cancelled)
        }
    }

    /// A run's published progress came out, changed or went away (nil): a new one shows as its own
    /// run.
    func progressChanged(publication: Int, shortcut: UUID?, fraction: Double?) {
        guard let fraction else { return progressEnded(publication: publication, cancelled: false) }
        guard fraction.isFinite else { return }
        let shown = min(max(fraction, 0), 1)
        if let id = progressRuns[publication] {
            guard let index = runs.firstIndex(where: { $0.id == id }), runs[index].state.active else { return }
            runs[index].progress = shown
            return publish()
        }
        beganElsewhere(publication: publication, shortcut: shortcut, fraction: shown)
    }

    /// A run started outside Glance: shown as its own run, by its name once Shortcuts' catalog
    /// gives it, stopped through its progress.
    /// One begun with Menu Bar chosen is followed too, as Notch can be chosen while it runs (see
    /// `publish`).
    private func beganElsewhere(publication: Int, shortcut: UUID?, fraction: Double) {
        guard !benched else { return }
        // Control Center's Recognize Music runs as a shortcut no one saved: a song search, which the
        // notch shows as music recognition (see `SystemRecognitionWatch`).
        if shortcut == nil, Self.isSongSearch(begunAt: recognitionBegan(), runAt: .now) {
            absorbed.append(publication)
            return
        }
        let name = shortcut.flatMap { id in catalogCache.first { $0.id == id }?.name } ?? String(localized: "Shortcut")
        var run = ShortcutRun(id: UUID(), shortcut: ShortcutDefinition(id: shortcut ?? UUID(), name: name), startedAt: .now, state: .running)
        run.elsewhere = publication
        run.identified = shortcut != nil
        run.progress = fraction
        runs.append(run)
        progressRuns[publication] = run.id
        // It takes the notch from a run that's over; one still going keeps it.
        if selected.flatMap({ id in runs.first { $0.id == id } })?.state.active != true { selected = run.id }
        publish()
        if let shortcut, !catalogCache.contains(where: { $0.id == shortcut }) { loadName(of: shortcut) }
    }

    /// How close together a song search's listening and an unnamed run's start are, for the run to
    /// be that search: Control Center's came 80 ms apart on macOS 27.3, told once its name has been
    /// waited for (see `ShortcutRunPairing.wait`).
    static let songSearchWindow: TimeInterval = 2.5

    static func isSongSearch(begunAt began: Date?, runAt run: Date) -> Bool {
        guard let began else { return false }
        return abs(run.timeIntervalSince(began)) <= songSearchWindow
    }

    /// A song search macOS began started listening: an unnamed run started elsewhere a moment ago
    /// was that search, and goes from the notch, which shows it as music recognition instead.
    func absorbRecent() {
        let now = Date.now
        let searches = runs.filter { run in
            run.elsewhere != nil && !run.identified && run.state.active && Self.isSongSearch(begunAt: now, runAt: run.startedAt)
        }
        guard !searches.isEmpty else { return }
        for run in searches {
            if let publication = run.elsewhere {
                absorbed.append(publication)
                progressRuns[publication] = nil
            }
            runs.removeAll { $0.id == run.id }
            if selected == run.id { selected = nil }
        }
        publish()
    }

    /// Stops the song searches taken from shortcuts' runs, as Cancel on their music recognition does.
    func stopAbsorbed() {
        absorbed.forEach(cancelPublication)
    }

    /// Reads Shortcuts' catalog again for a shortcut it didn't have, and names its runs.
    private func loadName(of shortcut: UUID) {
        Task { [weak self] in
            guard let self, let entries = try? await source.catalog() else { return }
            catalogCache = entries
            guard let name = entries.first(where: { $0.id == shortcut })?.name else { return }
            for index in runs.indices where runs[index].elsewhere != nil && runs[index].shortcut.id == shortcut {
                runs[index].shortcut = ShortcutDefinition(id: shortcut, name: name)
            }
            publish()
        }
    }

    /// A run's progress went away: it's over, stopped if it was cancelled, done otherwise.
    func progressEnded(publication: Int, cancelled: Bool) {
        guard let id = progressRuns.removeValue(forKey: publication), let index = runs.firstIndex(where: { $0.id == id }),
            runs[index].elsewhere != nil, runs[index].state.active
        else { return }
        if cancelled {
            runs[index].state = .stopped
        } else {
            runs[index].state = .completed
            runs[index].progress = 1
        }
        pendingStops.removeValue(forKey: id)?.cancel()
        publish()
        closeLater(id)
    }

    /// A run still going can't be dismissed: Done comes once it's over.
    func dismiss(_ id: UUID) {
        guard let run = runs.first(where: { $0.id == id }), !run.state.active else { return }
        runs.removeAll { $0.id == id }
        pendingStops.removeValue(forKey: id)?.cancel()
        closing.removeValue(forKey: id)?.cancel()
        if selected == id { selected = nil }
        publish()
        if benched, runs.isEmpty { benchDismissed() }
    }

    func openShortcuts() {
        if simulated {
            benchActions.append("openShortcuts")
            return
        }
        if !NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app")),
            let index = runs.firstIndex(where: { $0.id == selected })
        {
            runs[index].message = String(localized: "Couldn't Open Shortcuts")
            publish()
        }
    }

    private func publish() {
        guard benched || isEnabled() else {
            shown = nil
            return
        }
        let elsewhere = showsElsewhere()
        let showing = runs.filter { $0.elsewhere == nil || elsewhere }
        let run =
            selected.flatMap { id in showing.first { $0.id == id } }
            ?? showing.first(where: { $0.state.active }) ?? showing.last
        selected = run?.id
        shown = run.map { ShortcutShown(run: $0, look: $0.identified ? look(for: $0.shortcut) : nil) }
    }

    /// The shortcut's look: one of Shortcuts' colors on the bench, never asking Shortcuts; read from
    /// Shortcuts for a real run, the notch updating once it's in.
    private func look(for shortcut: ShortcutDefinition) -> ShortcutLook? {
        if simulated { return .fixture }
        guard live else { return nil }
        if let look = ShortcutLooks.shared.look(for: shortcut.id) { return look }
        ShortcutLooks.shared.load(shortcut.id) { [weak self] in self?.publish() }
        return nil
    }
}
