//
//  RecordingWatch.swift
//  Glance
//
//  Created by Gaty on 07/11/2026.
//

import AVFoundation
import AppKit

/// Permission checks are separate from user-requested authorization so review fixtures never
/// need a system prompt or access to another app's interface.
struct RecordingAccess {
    var isGranted: () -> Bool
    var request: () -> Bool

    static let system = RecordingAccess(
        isGranted: { AXIsProcessTrusted() },
        request: {
            MainActor.assumeIsolated { PermissionList.shared.askForAccessibility() }
            return AXIsProcessTrusted()
        }
    )
}

/// How loud the microphone is while a voice memo records, for its waveform: the loudest of each
/// tenth of a second, newest last. Heard as the call's voice is (see `CallVoices`), once the
/// microphone is allowed; nothing is recorded or kept. It runs only while a voice memo records.
@MainActor
final class RecordingLevels: ObservableObject {
    static let shared = RecordingLevels()

    /// From 0 to 1, as many as the open waveform shows.
    @Published private(set) var levels: [CGFloat] = []
    /// What it hears, bass to treble, as the music's waveform shows the music (see `BinnedFFT`):
    /// for a song search, which shows what it listens to as music's bars do. Only with `withBands`.
    @Published private(set) var bands = [Float](repeating: 0, count: AudioLevels.bands)
    var withBands = false
    private var bandAnalyzer: ListeningBands?
    private var bandClock: Timer?
    private var loudest: CGFloat = 0
    private var engine: AVAudioEngine?
    private var clock: Timer?
    /// At the bench: made up, with nothing listened to.
    var madeUp = false
    private var madeUpAt = 0
    /// The song its bars move with while it's made up, as the welcome tour's.
    private var song: PicturedSound?

    /// Hears a song made up, unless it really listens, until it's told to stop.
    func hear(_ song: PicturedSound) -> Bool {
        guard clock == nil else { return false }
        (self.song, madeUp) = (song, true)
        start()
        return true
    }

    func stopHearing(madeUp was: Bool) {
        stop()
        (song, madeUp) = (nil, was)
    }

    /// As many as the open waveform shows, and one more on its way out.
    static let kept = RecordingLook.openRecorded + 1

    func start() {
        guard clock == nil else { return }
        if !madeUp { startMicrophone() }
        if withBands, madeUp {
            // At the bench and in tests, as the made-up song's waveform moves.
            let timer = Timer(timeInterval: 1 / BinnedFFT.readingsPerSecond, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    let now = Date.now.timeIntervalSinceReferenceDate
                    self?.bands = self?.song?.levels(at: now) ?? WaveformGlyph.demoLevels(at: now)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            bandClock = timer
        }
        let timer = Timer(timeInterval: RecordingLook.barTime, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    /// Paused: the waveform stays as it is.
    func pause() {
        clock?.invalidate()
        clock = nil
        bandClock?.invalidate()
        bandClock = nil
        stopMicrophone()
    }

    func stop() {
        pause()
        loudest = 0
        levels = []
        bands = [Float](repeating: 0, count: AudioLevels.bands)
    }

    private func tick() {
        let level = madeUp ? Self.madeUpLevel(madeUpAt) : loudest
        madeUpAt += 1
        loudest = 0
        levels = Array((levels + [level]).suffix(Self.kept))
    }

    /// A voice, as near as made up: about three syllables a second, each rising and falling over a
    /// few bars, the phrase louder and quieter, with a breath every couple of seconds.
    nonisolated static func madeUpLevel(_ step: Int) -> CGFloat {
        let t = Double(step) * RecordingLook.barTime
        if t.truncatingRemainder(dividingBy: 2.6) > 2.1 { return 0 }
        let syllable = pow(abs(sin(t * .pi * 3.1)), 0.7)
        let phrase = 0.6 + 0.4 * sin(t * 1.7)
        let grain = 0.85 + 0.15 * sin(t * 13.7)
        return CGFloat(min(max(syllable * phrase * grain, 0), 1))
    }

    /// A sound's loudness as the waveform shows it: by its decibels, from very quiet to a raised
    /// voice.
    nonisolated static func level(rms: Float) -> CGFloat {
        guard rms > 0 else { return 0 }
        let decibels = 20 * log10(rms)
        return CGFloat(min(max((decibels + 50) / 40, 0), 1))
    }

    private func startMicrophone() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            listen()
        case .notDetermined where !OnboardingWindowController.isOpen:
            Task { [weak self] in
                guard await AVCaptureDevice.requestAccess(for: .audio), self?.clock != nil else { return }
                self?.listen()
            }
        default:
            break
        }
    }

    private func listen() {
        guard engine == nil else { return }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let analyzer = withBands ? ListeningBands(sampleRate: format.sampleRate) { [weak self] bands in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.bands = bands } }
        } : nil
        bandAnalyzer = analyzer
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            analyzer?.append(channel, count: count)
            var sum: Float = 0
            for index in 0..<count { sum += channel[index] * channel[index] }
            let level = Self.level(rms: (sum / Float(count)).squareRoot())
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.loudest = max(self.loudest, level)
                }
            }
        }
        do {
            try engine.start()
            self.engine = engine
        } catch {
            input.removeTap(onBus: 0)
        }
    }

    private func stopMicrophone() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        bandAnalyzer?.stop()
        bandAnalyzer = nil
    }
}

/// What the microphone hears as the music's waveform's bands: the latest `BinnedFFT.size` samples,
/// through Apple's binned FFT, `BinnedFFT.readingsPerSecond` times a second, off the main thread.
final class ListeningBands: @unchecked Sendable {
    private let lock = NSLock()
    private var ring = [Float](repeating: 0, count: BinnedFFT.size)
    private var next = 0
    private var filled = 0
    private let fft: BinnedFFT
    private let queue = DispatchQueue(label: "Glance.ListeningBands", qos: .userInitiated)
    private var timer: DispatchSourceTimer?

    init(sampleRate: Double, publish: @escaping @Sendable ([Float]) -> Void) {
        fft = BinnedFFT(sampleRate: sampleRate)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1 / BinnedFFT.readingsPerSecond)
        timer.setEventHandler { [weak self] in
            guard let self, let window = latest() else { return }
            publish(fft.levels(window))
        }
        self.timer = timer
        timer.resume()
    }

    /// From the audio thread.
    func append(_ samples: UnsafePointer<Float>, count: Int) {
        lock.withLock {
            for index in 0..<count {
                ring[next] = samples[index]
                next = (next + 1) % ring.count
            }
            filled = min(filled + count, ring.count)
        }
    }

    /// The window, oldest first, once there's a whole one.
    func latest() -> [Float]? {
        lock.withLock {
            guard filled == ring.count else { return nil }
            return Array(ring[next...] + ring[..<next])
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }
}

/// A voice memo being recorded in Voice Memos, as the iPhone's own shows in the Dynamic Island: from
/// when it starts until it's done, its waveform and its time; opened, a button to stop it. Voice
/// Memos tells other apps nothing of it, so it's known by Voice Memos using the microphone, as a
/// call in another app is (see `CallAudio`), and told apart from paused by its own Resume button,
/// found by the name Voice Memos gives it in the Mac's language.
@MainActor
final class VoiceMemoWatch: ObservableObject {
    static let shared = VoiceMemoWatch()

    @Published private(set) var canControl: Bool
    private let access: RecordingAccess
    private let isEnabled: @MainActor () -> Bool
    private let finishRecording: () -> Void

    init(access: RecordingAccess = .system, isEnabled: (@MainActor () -> Bool)? = nil, finishRecording: (() -> Void)? = nil) {
        self.access = access
        self.isEnabled = isEnabled ?? { Self.enabled }
        canControl = access.isGranted()
        self.finishRecording =
            finishRecording ?? {
                guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundle).first,
                    let done = Self.button(Self.done, in: app)
                else { return }
                AXUIElementPerformAction(done, kAXPressAction as CFString)
            }
    }

    @Published private(set) var memo: VoiceMemo? {
        didSet { follow(memo) }
    }
    /// The one going, shown here or not: left to the menu bar, it's still followed, without listening
    /// to it, so chosen for the notch again it shows how long it's really been.
    private var going: VoiceMemo?
    /// At the bench: made up.
    private var benching = false
    private var clock: Timer?
    private var asking = false

    static let bundle = "com.apple.VoiceMemos"
    /// What records for it, as Core Audio names them: the app, and its service.
    nonisolated static let recorders = ["com.apple.VoiceMemos", "com.apple.voicememod"]
    static let app = URL(fileURLWithPath: "/System/Applications/VoiceMemos.app")

    /// Looks once a second, while Voice Memos is open.
    func start() {
        guard clock == nil, ActivityBench.scene == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
    }

    /// Shown, or left to the menu bar, as soon as it's chosen.
    func settingsChanged() {
        guard !benching else { return }
        let shown = isEnabled() ? going : nil
        if shown != memo { memo = shown }
    }

    private static var enabled: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: Preferences.activityVoiceMemos) && defaults.bool(forKey: Preferences.notchEnabled)
            && LiveActivityPlace.allows(Preferences.activityVoiceMemos, in: defaults)
    }

    private func look() {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundle).first else {
            going = nil
            return settingsChanged()
        }
        guard !asking else { return }
        asking = true
        // Asked away from the thread that draws the notch, as Core Audio's answers wait on macOS's
        // sound service.
        CallAudio.asking.async {
            let recording = CallAudio.bundlesOnMicrophone().contains { bundle in Self.recorders.contains { bundle.hasPrefix($0) } }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.asking = false
                    self.heard(recording: recording, app: app)
                }
            }
        }
    }

    private func heard(recording: Bool, app: NSRunningApplication) {
        canControl = access.isGranted()
        // Its buttons are only looked for while one is going and the microphone has stopped.
        let looks = canControl && !recording && going != nil
        let resume = looks && Self.button(Self.resume, in: app) != nil
        let done = looks && !resume && Self.button(Self.done, in: app) != nil
        heard(recording: recording, resume: resume, done: done, at: .now)
    }

    /// What Voice Memos is doing: noted, and shown where the notch shows voice memos.
    func heard(recording: Bool, resume: Bool, done: Bool, at now: Date) {
        going = Self.next(after: going, recording: recording, resume: resume, done: done, at: now, controlsAvailable: canControl)
        guard isEnabled() else { return settingsChanged() }
        if !recording && !canControl {
            // Losing access cannot tell us whether it paused or finished. Keep the last known
            // state, but don't keep listening to the microphone when Voice Memos isn't using it.
            RecordingLevels.shared.pause()
        }
        if going != memo {
            memo = going
        } else if recording {
            follow(memo)
        }
    }

    /// The voice memo now, from whether Voice Memos is using the microphone and which of its
    /// buttons show: paused while its Resume button does, and going on, paused or about to record
    /// again, for as long as its Done button does. Resumed, Voice Memos swaps Resume for Pause a
    /// moment before the microphone comes back, and that's not the end of it.
    nonisolated static func next(after memo: VoiceMemo?, recording: Bool, resume: Bool, done: Bool, at now: Date, controlsAvailable: Bool = true) -> VoiceMemo? {
        if !recording && !controlsAvailable { return memo }
        switch (recording, memo) {
        case (true, .recording?):
            return memo
        case (true, .paused(let length)?):
            return .recording(since: now - length)
        case (true, nil):
            return .recording(since: now)
        case (false, .recording(let since)?):
            if resume { return .paused(length: now.timeIntervalSince(since)) }
            return done ? memo : nil
        case (false, .paused?):
            return resume || done ? memo : nil
        case (false, nil):
            return nil
        }
    }

    /// Voice Memos' own buttons' names, in the Mac's language.
    static var resume: String { SystemNotices.words("AX_RESUME", table: "Localizable", of: app) }
    static var done: String { SystemNotices.words("AX_DONE_BUTTON", table: "Localizable", of: app) }

    /// One of Voice Memos' buttons, by its name.
    static func button(_ name: String, in app: NSRunningApplication) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.3)
        let windows = SystemNotices.value(element, kAXWindowsAttribute) as? [AXUIElement] ?? []
        for window in windows {
            let found = SystemNotices.findAll(in: window) { element in
                guard SystemNotices.value(element, kAXRoleAttribute) as? String == kAXButtonRole else { return false }
                return [kAXDescriptionAttribute, kAXTitleAttribute].contains { SystemNotices.value(element, $0) as? String == name }
            }
            if let button = found.first { return button }
        }
        return nil
    }

    /// Stops it, as Voice Memos' own Done button does, which keeps it.
    func stop() {
        if benching { return ActivityBench.shared.stopped(.voiceMemo) }
        canControl = access.isGranted() || access.request()
        guard canControl else { return }
        finishRecording()
    }

    /// A made-up one, at the bench, or none.
    func bench(_ memo: VoiceMemo?) {
        benching = true
        canControl = true
        RecordingLevels.shared.madeUp = true
        self.memo = memo
    }

    /// The waveform listens while it records, holds while it's paused, and stops with it.
    private func follow(_ memo: VoiceMemo?) {
        RecordingLevels.shared.madeUp = benching
        switch memo {
        case .recording?: RecordingLevels.shared.start()
        case .paused?: RecordingLevels.shared.pause()
        case nil: RecordingLevels.shared.stop()
        }
    }
}

/// The screen being recorded, as the iPhone's own shows it in the Dynamic Island: its countdown, its
/// red dot while it records, a spinner while it's saved, then where it went. macOS's Screenshot
/// records it, from its toolbar, Control Center or QuickTime Player, and tells other apps nothing,
/// so it's known by its stop button in the menu bar, which shows for as long as it records; and
/// once it's stopped, by its file, as Spotlight finds it. Screenshot's Live Activity authorization
/// must be preserved: denying it can remove the observable recording control without a fallback.
@MainActor
final class ScreenRecordingWatch: ObservableObject {
    static let shared = ScreenRecordingWatch()

    @Published private(set) var recording: ScreenRecording?
    @Published private(set) var canControl: Bool
    enum SavedFileState: Equatable {
        case available, unavailable, openingFailed
    }
    @Published private(set) var savedFileState = SavedFileState.unavailable
    var canOpenSaved: Bool { savedFileState != .unavailable }
    /// The last one saved, which the notch opens.
    private(set) var saved: URL?
    /// At the bench: made up.
    private var benching = false
    private var clock: Timer?
    private var looking = false
    private var lastLook = Date.distantPast
    private var startedAt = Date.distantPast
    private var savingSince = Date.distantPast
    /// The recording left to the menu bar, still followed, so chosen for the notch again it shows how
    /// long it's really been.
    private var leftToMenuBar: ScreenRecording?
    private var files: NSMetadataQuery?
    private let readIndicator: @Sendable () -> String?
    private let isEnabled: @MainActor () -> Bool
    private let captureIsRunning: @MainActor () -> Bool
    private let access: RecordingAccess
    private let stopRecording: () -> Void
    private let findSavedFile: (() -> Void)?
    private let fileIsAvailable: (URL) -> Bool
    private let openFile: (URL) -> Bool
    private let waitForSavedDismissal: @MainActor () async throws -> Void
    private var savedDismissal: Task<Void, Never>?
    private var savedPresentationID = UUID()
    /// Whether macOS's floating thumbnail of a capture is up in a corner of the screen. macOS keeps a
    /// stopped recording back while it is, and saves it only once it goes.
    private let readThumbnail: @Sendable () -> Bool
    /// The recording just stopped, if macOS has saved it where it saves them: by when it was recorded.
    private let findSaved: @Sendable (ClosedRange<Date>) -> URL?
    /// Whether the tray keeps screen recordings, which then go straight into it.
    private let keepsInTray: @MainActor () -> Bool
    /// Copies the recording just stopped into the tray from where macOS keeps it until it's saved:
    /// the tray's copy, or nil if it couldn't.
    private let takeToTray: @MainActor (ClosedRange<Date>) async -> URL?
    private var takingToTray = false
    /// A saved file found, its first picture on its way.
    private var finishing = false
    /// macOS's thumbnail was up while it was being saved, and since when it's been gone.
    private var thumbnailSeen = false
    private var thumbnailGone: Date?
    /// How long after the thumbnail goes it says the recording wasn't saved: shorter in tests.
    var notSavedWait = ScreenRecordingWatch.notSavedAfter

    init(
        readIndicator: (@Sendable () -> String?)? = nil,
        isEnabled: (@MainActor () -> Bool)? = nil,
        captureIsRunning: (@MainActor () -> Bool)? = nil,
        access: RecordingAccess = .system,
        stopRecording: (() -> Void)? = nil,
        findSavedFile: (() -> Void)? = nil,
        fileIsAvailable: ((URL) -> Bool)? = nil,
        openFile: ((URL) -> Bool)? = nil,
        waitForSavedDismissal: (@MainActor () async throws -> Void)? = nil,
        readThumbnail: (@Sendable () -> Bool)? = nil,
        findSaved: (@Sendable (ClosedRange<Date>) -> URL?)? = nil,
        keepsInTray: (@MainActor () -> Bool)? = nil,
        takeToTray: (@MainActor (ClosedRange<Date>) async -> URL?)? = nil
    ) {
        // With Screenshot's Live Activity turned off, there's no stop item: the movie being recorded is.
        self.readIndicator = readIndicator ?? { Self.stopItem().map(Self.words) ?? (Self.recordingFileOpen() ? "" : nil) }
        self.isEnabled = isEnabled ?? { Self.enabled }
        self.captureIsRunning = captureIsRunning ?? { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.capture).isEmpty }
        self.access = access
        canControl = access.isGranted()
        self.stopRecording = stopRecording ?? { Self.pressStop() }
        self.findSavedFile = findSavedFile
        self.fileIsAvailable = fileIsAvailable ?? Self.savedFileIsAvailable
        self.openFile = openFile ?? { NSWorkspace.shared.open($0) }
        let savedDelay = Self.savedFor
        self.waitForSavedDismissal = waitForSavedDismissal ?? { try await Task.sleep(for: .seconds(savedDelay)) }
        // With the saved file looked for elsewhere, as in tests, nothing of macOS's own is read either.
        if findSavedFile == nil {
            self.readThumbnail = readThumbnail ?? { Self.thumbnailShowing() }
            self.findSaved = findSaved ?? { Self.savedRecording(recorded: $0) }
            self.keepsInTray = keepsInTray ?? { Tray.keepsScreenshots }
        } else {
            self.readThumbnail = readThumbnail ?? { false }
            self.findSaved = findSaved ?? { _ in nil }
            self.keepsInTray = keepsInTray ?? { false }
        }
        self.takeToTray = takeToTray ?? { await Self.copyToTray(recorded: $0) }
    }

    deinit {
        clock?.invalidate()
        savedDismissal?.cancel()
    }

    nonisolated static let capture = "com.apple.screencaptureui"
    /// Longest it waits for the file once stopped, before it lets it go unsaid, when macOS shows no
    /// thumbnail of it: with one, it waits as long as the thumbnail's up.
    static let savingLimit: TimeInterval = 20
    /// How long after macOS's thumbnail goes a file still may turn up, as Spotlight finds one dragged
    /// into a Finder folder, before it says the recording wasn't saved.
    static let notSavedAfter: TimeInterval = 4
    /// How much earlier than the notch saw it start a recording's file may have been made.
    static let recordedSlack: TimeInterval = 3

    /// Background capture services do not always announce a launch. Keep a light idle check,
    /// and follow active recordings twice a second, without waiting for a running-app change.
    func start() {
        guard clock == nil, ActivityBench.scene == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
        refresh()
    }

    private static var enabled: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: Preferences.activityScreenRecording) && defaults.bool(forKey: Preferences.notchEnabled)
            && LiveActivityPlace.allows(Preferences.activityScreenRecording, in: defaults)
    }

    func refresh() {
        let shows = isEnabled()
        if shows, let left = leftToMenuBar {
            leftToMenuBar = nil
            recording = left
        } else if !shows {
            switch recording {
            case .recording?, .countdown?: leftToMenuBar = recording
            default: break
            }
            if recording != nil { recording = nil }
            // Looked for only while Screenshot runs, or one's still going.
            guard leftToMenuBar != nil || captureIsRunning() else { return }
        }
        guard !benching, !looking else { return }
        if case .saved? = recording { refreshSavedAvailability() }
        canControl = access.isGranted()
        // An unavailable AX tree isn't evidence that a recording stopped. Keep the last known
        // state and explain the permission in its controls until observations are available again.
        guard canControl else { return }
        let now = Date.now
        guard captureIsRunning() || recording != nil || leftToMenuBar != nil || now.timeIntervalSince(lastLook) >= 2 else { return }
        lastLook = now
        looking = true
        let read = readIndicator
        // Being saved, whether macOS's thumbnail still holds it back, and whether it's saved yet.
        let saving = recording?.isSaving == true && !finishing
        let thumbnail = readThumbnail, findSaved = findSaved
        let recorded = startedAt.addingTimeInterval(-Self.recordedSlack)...max(savingSince, startedAt)
        Task { [weak self] in
            let (words, held, file) = await Task.detached { (read(), saving && thumbnail(), saving ? findSaved(recorded) : nil) }.value
            guard let self else { return }
            self.looking = false
            guard !self.benching else { return }
            self.canControl = self.access.isGranted()
            guard self.canControl else { return }
            if self.isEnabled(), self.leftToMenuBar == nil {
                self.update(words: words, at: .now, thumbnail: held, savedFile: file)
            } else {
                // Stopped while it's macOS's to show, it's macOS's to say where it's saved.
                self.leftToMenuBar = words.map { self.next(after: self.leftToMenuBar, words: $0, at: .now) }
            }
        }
    }

    private func update(words: String?, at now: Date, thumbnail: Bool = false, savedFile: URL? = nil) {
        switch (words, recording) {
        case (let words?, let shown):
            let next = next(after: shown, words: words, at: now)
            if next != shown { recording = next }
        case (nil, .recording?) where takingToTray:
            break
        case (nil, .recording(let since)?):
            // Stopped: saved once its file shows up, or straight into the tray.
            savingSince = now
            thumbnailSeen = false
            thumbnailGone = nil
            finishing = false
            let length = now.timeIntervalSince(since)
            if keepsInTray() {
                toTray(length: length, recorded: startedAt.addingTimeInterval(-Self.recordedSlack)...now)
            } else {
                saving(length: length)
            }
        case (nil, .saving?):
            waitForSave(thumbnail: thumbnail, savedFile: savedFile, at: now)
        case (nil, .saved?), (nil, .notSaved?):
            break
        case (nil, .countdown?):
            // Cancelled before it started.
            recording = nil
        case (nil, nil):
            break
        }
    }

    /// One showing in the menu bar, by what its item says: waiting to start, it counts down the seconds
    /// left; recording, it's a stop button.
    private func next(after shown: ScreenRecording?, words: String, at now: Date) -> ScreenRecording {
        if let seconds = Self.countdown(in: words) {
            if case .countdown(let from, _)? = shown { return .countdown(from: max(from, seconds), until: now + Double(seconds)) }
            return .countdown(from: seconds, until: now + Double(seconds))
        }
        if case .recording(let since)? = shown { return .recording(since: since) }
        startedAt = now
        return .recording(since: now)
    }

    /// The one in the menu bar's own tree, looked for there as the menu bar changes, and every time
    /// while there is one.
    nonisolated private static let inMenuBar = MenuBarLook<AXUIElement?> { $0 != nil }

    /// Screenshot's legacy stop item, or its Live Activity in either menu-bar tree. `always` looks
    /// though nothing's changed in the menu bar, as it does while Screenshot runs.
    nonisolated static func stopItem(always: Bool = false) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let always = always || !NSRunningApplication.runningApplications(withBundleIdentifier: capture).isEmpty
        for bundle in [capture, "com.apple.MenuBarAgent"] {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { continue }
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.1)
            let find = {
                first(
                    in: indicatorRoots(of: element),
                    matching: { item in
                        isRecordingControl(
                            role: SystemNotices.value(item, kAXRoleAttribute) as? String,
                            subrole: SystemNotices.value(item, kAXSubroleAttribute) as? String,
                            identifier: SystemNotices.value(item, kAXIdentifierAttribute) as? String
                        )
                    })
            }
            if let item = bundle == capture ? find() : inMenuBar.read(always: always, find) { return item }
            // The older stop button has no identifier, and belongs to Screenshot alone.
            if bundle == capture,
                let bar = SystemNotices.value(element, kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
                let item = first(in: [bar as! AXUIElement], matching: { SystemNotices.value($0, kAXRoleAttribute) as? String == kAXMenuBarItemRole })
            {
                return item
            }
        }
        return nil
    }

    /// Where Screenshot's movie is written while it records: ReplayKit's daemon keeps it open there
    /// from the moment recording starts until it stops, and moves it to where it's saved once it has.
    nonisolated static let recordingsFolder = "/group.com.apple.screencapture/ScreenRecordings/"

    /// Whether Screenshot is recording, read from the files ReplayKit's daemon has open, as Activity
    /// Monitor lists a process's open files: the movie's path alone, never the file. It's what's left
    /// with Screenshot's Live Activity turned off in System Settings, when macOS shows a recording
    /// nowhere else, and only Screenshot's own recordings go there: not a still screenshot, not
    /// another app's capture.
    nonisolated static func recordingFileOpen() -> Bool {
        guard let pid = replayd() else { return false }
        return openPaths(of: pid).contains(where: isScreenshotRecording)
    }

    nonisolated static func isScreenshotRecording(_ path: String) -> Bool {
        path.contains(recordingsFolder) && !path.hasSuffix("/")
    }

    /// Where Screenshot's recorder, and every capture it takes, runs from.
    nonisolated static let recorderPath = "/usr/sbin/screencapture"

    /// Screenshot's recorder: the oldest `screencapture` of the user's still running. Shift-Command-5
    /// pressed again while it records starts another, for the toolbar alone, after it.
    nonisolated static func recorder() -> pid_t? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let listed = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let running = pids.prefix(Int(max(listed, 0))).compactMap { pid -> (pid: pid_t, started: UInt64)? in
            guard pid > 0, isRecorder(pid) else { return nil }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == getuid() else { return nil }
            return (pid, info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
        }
        return oldest(running)
    }

    /// The process that started first.
    nonisolated static func oldest(_ processes: [(pid: pid_t, started: UInt64)]) -> pid_t? {
        processes.min { $0.started < $1.started }?.pid
    }

    nonisolated static func isRecorder(_ pid: pid_t) -> Bool {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return proc_pidpath(pid, &path, UInt32(path.count)) > 0 && String(cString: path) == recorderPath
    }

    nonisolated(unsafe) private static var replaydPID: pid_t = 0

    /// ReplayKit's daemon, which records for Screenshot.
    nonisolated private static func replayd() -> pid_t? {
        func isReplayd(_ pid: pid_t) -> Bool {
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            return proc_pidpath(pid, &path, UInt32(path.count)) > 0 && String(cString: path) == "/usr/libexec/replayd"
        }
        let known = replaydPID
        if known > 0, isReplayd(known) { return known }
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let listed = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard let pid = pids.prefix(Int(max(listed, 0))).first(where: { $0 > 0 && isReplayd($0) }) else { return nil }
        replaydPID = pid
        return pid
    }

    /// The paths of the files a process has open.
    nonisolated private static func openPaths(of pid: pid_t) -> [String] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.size)
        let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, size)
        guard filled > 0 else { return [] }
        return fds.prefix(Int(filled) / MemoryLayout<proc_fdinfo>.size).compactMap { fd in
            guard fd.proc_fdtype == PROX_FDTYPE_VNODE else { return nil }
            var info = vnode_fdinfowithpath()
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, Int32(MemoryLayout<vnode_fdinfowithpath>.size)) > 0 else { return nil }
            return withUnsafePointer(to: info.pvip.vip_path) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
        }
    }

    nonisolated static func isRecordingControl(role: String?, subrole: String?, identifier: String?) -> Bool {
        (role == kAXMenuBarItemRole || subrole == liveActivity) && isRecordingItem(identifier)
    }

    nonisolated private static func indicatorRoots(of app: AXUIElement) -> [AXUIElement] {
        var roots = SystemNotices.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let bar = SystemNotices.value(app, kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() {
            roots.append(bar as! AXUIElement)
        }
        return roots
    }

    /// A first match with bounded work, including trees that repeat the same element.
    nonisolated private static func first(in roots: [AXUIElement], matching match: (AXUIElement) -> Bool) -> AXUIElement? {
        var pending = roots.map { ($0, 0) }, seen = Set<AXUIElement>()
        var next = 0
        let deadline = Date.now.addingTimeInterval(0.5)
        while next < pending.count, seen.count < 750, Date.now < deadline {
            let (element, depth) = pending[next]
            next += 1
            guard seen.insert(element).inserted else { continue }
            if match(element) { return element }
            if depth < 12 {
                pending += (SystemNotices.value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).map { ($0, depth + 1) }
            }
        }
        return nil
    }

    /// A menu bar item that's screen recording's, by its identifier.
    nonisolated static func isRecordingItem(_ identifier: String?) -> Bool {
        guard let identifier = identifier?.lowercased() else { return false }
        return ["screencapture", "screenrecording", "screen-recording", "screenshot"].contains { identifier.contains($0) }
    }

    /// What a menu bar item says.
    nonisolated static func words(_ item: AXUIElement) -> String {
        [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute].compactMap { SystemNotices.value(item, $0) as? String }.joined(separator: " ")
    }

    /// The seconds left before it starts, as Screenshot counts them down: "5s", or a number alone.
    nonisolated static func countdown(in words: String) -> Int? {
        let trimmed = words.trimmingCharacters(in: .whitespaces)
        guard let match = trimmed.firstMatch(of: #/^(\d{1,2})\s?s?$/#) else { return nil }
        return Int(match.1)
    }

    /// Looks for the file it's saved as, as Spotlight finds a new screen recording.
    private func findFile() {
        files?.stop()
        let query = NSMetadataQuery()
        query.predicate = NSPredicate(format: "kMDItemIsScreenRecording == 1 && kMDItemContentCreationDate >= %@", startedAt.addingTimeInterval(-2) as NSDate)
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) { [weak self] note in
            let added = note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] ?? []
            let path = added.compactMap { $0.value(forAttribute: NSMetadataItemPathKey) as? String }.first
            MainActor.assumeIsolated {
                guard let path, case .saving? = self?.recording else { return }
                self?.done(URL(fileURLWithPath: path))
            }
        }
        query.start()
        files = query
    }

    /// Waits for macOS to save it, while its thumbnail holds it back.
    private func saving(length: TimeInterval) {
        recording = .saving(length: length)
        if let findSavedFile { findSavedFile() } else { findFile() }
    }

    /// Being saved: found where macOS saved it, it says so; while macOS's thumbnail is up, it waits,
    /// however long (the user, 2026-12-14: "it should wait"); the thumbnail gone with nothing saved,
    /// dragged into an app or onto the Trash, or deleted, it says it wasn't. With no thumbnail seen
    /// and nothing found, it goes unsaid after `savingLimit`, as before.
    private func waitForSave(thumbnail: Bool, savedFile: URL?, at now: Date) {
        if let savedFile { return done(savedFile) }
        if thumbnail {
            thumbnailSeen = true
            thumbnailGone = nil
            return
        }
        if thumbnailSeen {
            let gone = thumbnailGone ?? now
            thumbnailGone = gone
            if now.timeIntervalSince(gone) > notSavedWait { notSaved() }
        } else if now.timeIntervalSince(savingSince) > Self.savingLimit {
            done(nil)
        }
    }

    /// Straight into the tray, with no wait for macOS to save its own copy where it saves them (the
    /// user, 2026-12-14: skip the check and the Desktop, and go to the tray); macOS still saves it
    /// there too. Should the tray not get it, it waits for macOS's copy instead, as without the tray.
    private func toTray(length: TimeInterval, recorded: ClosedRange<Date>) {
        takingToTray = true
        let take = takeToTray
        Task {
            let copy = await take(recorded)
            self.takingToTray = false
            guard !self.benching, case .recording? = self.recording else { return }
            guard let copy else { return self.saving(length: length) }
            let preview = await Self.firstPicture(of: copy)
            guard !self.benching, case .recording? = self.recording else { return }
            self.presentSaved(file: copy, length: length, folder: Self.trayName, preview: preview)
        }
    }

    /// The tray, as a place a recording is saved to.
    static var trayName: String { String(localized: "Tray") }

    /// Saved, it says where, its square growing into its first picture, for a moment; or, never
    /// found, it just goes.
    private func done(_ file: URL?) {
        files?.stop()
        files = nil
        guard case .saving(let length)? = recording, !finishing else { return }
        guard let file else {
            recording = nil
            return
        }
        finishing = true
        let folder = FileManager.default.displayName(atPath: file.deletingLastPathComponent().path)
        Task {
            let preview = await Self.firstPicture(of: file)
            self.finishing = false
            guard case .saving? = self.recording else { return }
            self.presentSaved(file: file, length: length, folder: folder, preview: preview)
        }
    }

    /// Never saved: it says so, for as long as it would have said where it went.
    private func notSaved() {
        files?.stop()
        files = nil
        guard case .saving(let length)? = recording else { return }
        saved = nil
        savedFileState = .unavailable
        recording = .notSaved(length: length)
        restartSavedDismissal()
    }

    /// Accepts the saved result separately from finding the file and decoding its thumbnail, so
    /// availability and recovery can be checked with a fake file backend.
    func presentSaved(file: URL, length: TimeInterval, folder: String, preview: NSImage?) {
        saved = file
        savedFileState = fileIsAvailable(file) ? .available : .unavailable
        recording = .saved(length: length, folder: folder, preview: preview)
        restartSavedDismissal()
    }

    private static func savedFileIsAvailable(_ file: URL) -> Bool {
        guard file.isFileURL else { return false }
        var directory = ObjCBool(false)
        return FileManager.default.fileExists(atPath: file.path, isDirectory: &directory)
            && !directory.boolValue && FileManager.default.isReadableFile(atPath: file.path)
    }

    func refreshSavedAvailability() {
        guard !benching else { return }
        guard let saved, fileIsAvailable(saved) else {
            showSavedError(.unavailable)
            return
        }
        if savedFileState == .unavailable { savedFileState = .available }
    }

    /// A newly visible error gets its own reading/retry time. Repeated availability polls must
    /// not keep extending it, and an older task must never dismiss a later saved result.
    private func showSavedError(_ state: SavedFileState) {
        guard savedFileState != state else { return }
        savedFileState = state
        if case .saved? = recording { restartSavedDismissal() }
    }

    private func restartSavedDismissal() {
        savedDismissal?.cancel()
        let identity = UUID()
        savedPresentationID = identity
        let wait = waitForSavedDismissal
        savedDismissal = Task { @MainActor [weak self] in
            do { try await wait() } catch { return }
            guard !Task.isCancelled, let self, self.savedPresentationID == identity,
                !self.benching, self.recording?.isSaved == true || self.recording?.isNotSaved == true
            else { return }
            self.savedDismissal = nil
            self.recording = nil
        }
    }

    /// Swiped up while it says where it was saved, or that it wasn't: it goes at once, as it's only
    /// saying how the recording went (the user, 2026-12-14).
    func dismissResult() {
        guard recording?.hasEnded == true else { return }
        savedDismissal?.cancel()
        savedDismissal = nil
        recording = nil
        if benching { ActivityBench.shared.stopped(.screenRecording) }
    }

    /// How long it says where it was saved.
    static let savedFor: TimeInterval = 4

    /// Its first picture, as its thumbnail.
    static func firstPicture(of file: URL) async -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        guard let picture = try? await generator.image(at: .zero).image else { return nil }
        return NSImage(cgImage: picture, size: .zero)
    }

    // MARK: macOS's thumbnail and the saved file

    /// Whether macOS's floating thumbnail of a capture is up: Screenshot's untitled system dialog
    /// holding nothing but the thumbnail's own button (macOS 27.3, read 2026-12-14). It shows for as
    /// long as the thumbnail does, until it's swiped, dragged away, chosen from or let go.
    nonisolated static func thumbnailShowing() -> Bool {
        guard AXIsProcessTrusted(), let app = NSRunningApplication.runningApplications(withBundleIdentifier: capture).first else { return false }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.1)
        return (SystemNotices.value(element, kAXWindowsAttribute) as? [AXUIElement] ?? []).contains { window in
            isThumbnail(
                subrole: SystemNotices.value(window, kAXSubroleAttribute) as? String,
                children: (SystemNotices.value(window, kAXChildrenAttribute) as? [AXUIElement] ?? []).map { SystemNotices.value($0, kAXRoleAttribute) as? String })
        }
    }

    nonisolated static func isThumbnail(subrole: String?, children: [String?]) -> Bool {
        subrole == kAXSystemDialogSubrole && children == [kAXButtonRole]
    }

    /// Where Screenshot keeps a recording, as ReplayKit's daemon writes it, until it's saved: still
    /// there while macOS's thumbnail is up, then moved to where it's saved.
    nonisolated static var recordingsDirectory: URL {
        URL.homeDirectory.appending(path: "Library/Group Containers/group.com.apple.screencapture/ScreenRecordings", directoryHint: .isDirectory)
    }

    /// Where Screenshot saves recordings: the folder chosen in its Options, or the Desktop.
    nonisolated static var saveFolder: URL {
        let defaults = UserDefaults(suiteName: "com.apple.screencapture")
        for key in ["location-screenrecording", "location"] {
            if let path = defaults?.string(forKey: key), !path.isEmpty {
                return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
            }
        }
        return URL.homeDirectory.appending(path: "Desktop", directoryHint: .isDirectory)
    }

    /// The recording, if macOS has saved it where it saves them: a movie made in that time. Found
    /// at once, where Spotlight can take seconds to say.
    nonisolated static func savedRecording(recorded: ClosedRange<Date>) -> URL? {
        // On the Desktop, too, where macOS puts it when the folder chosen can't be used.
        newestMovie(in: saveFolder, recorded: recorded)
            ?? newestMovie(in: URL.homeDirectory.appending(path: "Desktop", directoryHint: .isDirectory), recorded: recorded)
    }

    /// The newest movie in a folder made in that time.
    nonisolated static func newestMovie(in folder: URL, recorded: ClosedRange<Date>) -> URL? {
        let keys: Set<URLResourceKey> = [.creationDateKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "mov" }
            .compactMap { file -> (file: URL, made: Date)? in
                guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true, let made = values.creationDate else { return nil }
                return recorded.contains(made) ? (file, made) : nil
            }
            .max { $0.made < $1.made }?.file
    }

    /// The recording just stopped, copied into the tray from where macOS keeps it until it's saved,
    /// once ReplayKit's daemon has finished writing it: the tray's copy, or nil.
    static func copyToTray(recorded: ClosedRange<Date>) async -> URL? {
        let folder = recordingsDirectory
        for _ in 0..<40 {
            let file = await Task.detached { finishedRecording(in: folder, recorded: recorded) }.value
            if let file { return Tray.shared.addRecording(file, recorded: recorded) }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// The newest recording in the folder made in that time, once nothing writes it any more.
    nonisolated static func finishedRecording(in folder: URL, recorded: ClosedRange<Date>) -> URL? {
        guard let file = newestMovie(in: folder, recorded: recorded) else { return nil }
        let writing = replayd().map { openPaths(of: $0).contains(file.path) } ?? false
        return writing ? nil : file
    }

    /// Stops it, as Screenshot's own Stop does (see `pressStop`).
    func stop() {
        if benching { return ActivityBench.shared.stopped(.screenRecording) }
        canControl = access.isGranted() || access.request()
        guard canControl else { return }
        stopRecording()
    }

    /// Stops it with Command-Control-Escape, the keys the recorder takes to stop while it records:
    /// it finishes the movie and hands it to Screenshot, which shows its thumbnail in the corner as
    /// when its own Stop is clicked (the user, 2026-12-14: "go to the corner and wait regardless").
    /// Screenshot's toolbar, opened only to press its Stop, could still hold the pointer's events as
    /// the recording finished, and macOS then saved it straight away, with no thumbnail. Its own
    /// buttons are pressed only if the recorder is still going a moment later.
    private static func pressStop() {
        guard let recorder = Self.recorder() else { return pressStopButton() }
        postStopKeys()
        Task {
            try? await Task.sleep(for: .seconds(1))
            if Self.isRecorder(recorder), Self.recordingFileOpen() { pressStopButton() }
        }
    }

    /// Escape's key code.
    nonisolated static let escapeKey: CGKeyCode = 53

    /// Command-Control-Escape, pressed and let go.
    private static func postStopKeys() {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let key = CGEvent(keyboardEventSource: source, virtualKey: escapeKey, keyDown: down) else { continue }
            key.flags = [.maskCommand, .maskControl]
            key.post(tap: .cghidEventTap)
        }
    }

    /// Stops it, as macOS's own button in the menu bar does. Where macOS shows the recording as a
    /// Live Activity in the menu bar, as macOS 27.3 does, Screenshot has no button of its own there,
    /// and pressing the Live Activity only opens it: its own Stop Recording button, in what opens,
    /// is pressed as soon as it shows.
    private static func pressStopButton() {
        if let button = Self.openedStopButton() {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
            return
        }
        guard let item = Self.stopItem(always: true) else { return stopFromToolbar() }
        AXUIElementPerformAction(item, kAXPressAction as CFString)
        guard SystemNotices.value(item, kAXSubroleAttribute) as? String == Self.liveActivity else { return }
        Task {
            for _ in 0..<30 {
                if let button = Self.openedStopButton() {
                    AXUIElementPerformAction(button, kAXPressAction as CFString)
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// With nothing in the menu bar to press, Screenshot's own toolbar, which opens with its stop
    /// button while it records, as Shift-Command-5 opens it, is pressed in its place.
    private static func stopFromToolbar() {
        guard recordingFileOpen() else { return }
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.screenshot.launcher")
            ?? URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        Task {
            for _ in 0..<40 {
                if let button = toolbarStopButton() {
                    AXUIElementPerformAction(button, kAXPressAction as CFString)
                    return
                }
                try? await Task.sleep(for: .milliseconds(75))
            }
        }
    }

    /// Screenshot's toolbar's stop button, by its symbol, which is the same in every language.
    static func toolbarStopButton() -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: capture).first else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.1)
        return first(in: SystemNotices.value(element, kAXWindowsAttribute) as? [AXUIElement] ?? []) {
            SystemNotices.value($0, kAXRoleAttribute) as? String == kAXButtonRole && isToolbarStop(SystemNotices.value($0, kAXIdentifierAttribute) as? String)
        }
    }

    nonisolated static func isToolbarStop(_ identifier: String?) -> Bool { identifier == "stop.circle.fill" }

    nonisolated static let liveActivity = "AXLiveActivity"

    /// The recording's Live Activity, opened under the menu bar: its stop button, while it shows.
    static func openedStopButton() -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.1)
        return first(in: indicatorRoots(of: element)) {
            SystemNotices.value($0, kAXRoleAttribute) as? String == kAXButtonRole
                && isOpenedStopButton(SystemNotices.value($0, kAXIdentifierAttribute) as? String)
        }
    }

    /// The stop button in a screen recording's opened Live Activity, by its identifier, which is
    /// the same in every language: "ScreenRecording.BannerView" on macOS 27.3.
    nonisolated static func isOpenedStopButton(_ identifier: String?) -> Bool {
        identifier?.hasPrefix("ScreenRecording.") == true
    }

    /// Opens the one just saved, in the app that opens it.
    @discardableResult
    func openSaved() -> Bool {
        // The bench is a visual simulation, with no file to validate or open.
        if benching { return recording?.isSaved == true && canOpenSaved }
        refreshSavedAvailability()
        guard canOpenSaved, let saved else { return false }
        if openFile(saved) {
            savedFileState = .available
            return true
        }
        showSavedError(fileIsAvailable(saved) ? .openingFailed : .unavailable)
        return false
    }

    /// A made-up one, at the bench, or none.
    func bench(_ recording: ScreenRecording?) {
        benching = true
        canControl = true
        savedDismissal?.cancel()
        savedDismissal = nil
        saved = nil
        savedFileState = recording?.isSaved == true ? .available : .unavailable
        self.recording = recording
    }

}
