//
//  Permissions.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import os
import SwiftUI

/// The permissions Glance can ask for, read and requested without side effects. One set for the
/// app, read as Glance starts and again each time it comes forward, as from System Settings, so the
/// permissions show as they are the moment they're opened.
@MainActor
final class Permissions: ObservableObject {
    static let shared = Permissions()

    enum State {
        case granted, denied, notDetermined, notInstalled
    }

    // What can be told at once; the rest as soon as it's read.
    @Published private(set) var audio = Permissions.audioCapture
    @Published private(set) var musicControl = State.notDetermined
    @Published private(set) var spotifyControl = State.notDetermined
    @Published private(set) var accessibility: State = SpotifyMenu.allowed ? .granted : .notDetermined

    /// Screen Recording, which hides macOS's own banners and pills (see `SharingPillCover`).
    @Published private(set) var screen: State = ScreenCapture.isAllowed ? .granted : .notDetermined

    /// Glance's helper for Low Power Mode.
    @Published private(set) var powerControl = PowerModeSettings.state

    /// The folder macOS saves screenshots in. Spotlight leaves out what's in a folder an app may not see,
    /// and says nothing of it, so without this none reaches the tray (2026-12-22: 725 found, or none).
    @Published private(set) var captures = Permissions.state(CaptureFolder.answer()) {
        didSet { if captures == .granted, oldValue != .granted { Tray.shared.lookAgain() } }
    }

    private var watching = false
    private let defaults: UserDefaults
    private var automationReads: [String: Int] = [:]
    /// The last request to control an app, by its number, until it's answered or given up on.
    private var requests: [String: Int] = [:]
    private var requestCount = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        musicControl = Self.rememberedAutomation(for: PlayerScripting.music, in: defaults)
        spotifyControl = Self.rememberedAutomation(for: PlayerScripting.spotify, in: defaults)
    }

    /// Reads them now, and whenever Glance comes forward or System Settings goes back, where they're
    /// given and taken.
    func start() {
        refresh()
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.apple.systempreferences" else { return }
            MainActor.assumeIsolated { self?.refresh() }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard [PlayerScripting.music, PlayerScripting.spotify].contains(app?.bundleIdentifier ?? "") else { return }
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    /// Spotify's one row: control through AppleScript, and Accessibility for Repeat One.
    var spotify: State {
        if spotifyControl == .notInstalled { return .notInstalled }
        if spotifyControl == .granted, accessibility == .granted { return .granted }
        if spotifyControl == .denied || accessibility == .denied { return .denied }
        return .notDetermined
    }

    /// Audio capture (Screen & System Audio Recording), which moves the waveform and turns apps
    /// down. macOS only reports it through the private TCC framework, which keeps its first answer
    /// for as long as the app runs, so a change after that is read by `recheck()`.
    private(set) static var audioCapture = state(preflight(audioService))

    /// Passed to a copy of Glance started only to read the permissions afresh; see `recheck()`.
    nonisolated static let statusArgument = "--privacy-status"

    /// What TCC answers that copy, for audio capture, Accessibility, Screen Recording, which hides
    /// macOS's own banners and pills and reads a FaceTime or phone call off its popup, and what Music
    /// keeps.
    nonisolated static func printStatus() {
        print(preflight(audioService), preflight(accessibilityService), preflight(screenService), preflight(libraryService), CaptureFolder.answer())
    }

    /// Reads audio capture and Accessibility again. TCC's answers in this app never change, so it
    /// asks a fresh copy of Glance, which macOS answers as Glance; tests, which can't start one, get
    /// this app's answers. Starts the waveform once audio capture is newly allowed.
    @discardableResult
    static func recheck() async -> (audio: State, accessibility: State, captures: State, screen: State) {
        let codes = await freshCodes() ?? (preflight(audioService), preflight(accessibilityService), 2, 2, CaptureFolder.answer())
        // Allowed in Settings while Glance runs, both work at once, with no need to open it again.
        if codes.screen == 0 { ScreenCapture.allowed() }
        if codes.library == 0 { MusicLibraryAccess.allowed() }
        let audio = state(codes.audio)
        if audio != audioCapture {
            audioCapture = audio
            if audio == .granted {
                AudioLevels.shared.permissionChanged()
                CallVoices.shared.lookAgain()
            }
        }
        // Allowed is read live; turned off in Settings only through TCC.
        let accessibility: State = SpotifyMenu.allowed ? .granted : codes.accessibility == 1 ? .denied : .notDetermined
        // Before anyone's told it's allowed, so what needs it works by then.
        if accessibility == .granted { AccessibilityAccess.shared.look() }
        return (audio, accessibility, state(codes.captures), ScreenCapture.isAllowed ? .granted : state(codes.screen))
    }

    func refresh() {
        powerControl = PowerModeSettings.state
        Task {
            let fresh = await Self.recheck()
            audio = fresh.audio
            accessibility = fresh.accessibility
            captures = fresh.captures
            screen = fresh.screen
        }
        for app in [PlayerScripting.music, PlayerScripting.spotify] {
            let read = (automationReads[app] ?? 0) + 1
            automationReads[app] = read
            DispatchQueue.global().async {
                let state = Self.automation(app, ask: false)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard self.automationReads[app] == read else { return }
                        self.set(state, for: app)
                    }
                }
            }
        }
    }

    /// macOS asks the first time an app starts listening through an audio tap, so this starts one
    /// briefly, then watches for the answer.
    func requestAudio() {
        ask(.audio, isAllowed: { await Self.recheck().audio == .granted }) {
            AudioLevels.shared.requestPermission { [weak self] in self?.refresh() }
        }
    }

    /// The welcome asks for it, saying what for. Left before that, macOS asks as there's first something to hear: without
    /// it the bars never moved, in music or on a call, and nothing said why (the user, 2026-12-26).
    func askToHear() {
        guard Bundle.main.bundleIdentifier == "dev.vibe.Glance", !askedToHear, !OnboardingWindowController.isOpen else { return }
        askedToHear = true
        AudioLevels.shared.requestPermission { [weak self] in self?.refresh() }
    }
    /// Once while Glance is open.
    private var askedToHear = false

    /// The welcome is over, however far it came: what goes on now is listened to, or asked for.
    static func welcomeEnded() {
        AudioLevels.shared.lookAgain()
        CallVoices.shared.lookAgain()
    }

    /// Music's row asks for both: control first, then the words of its songs, which it keeps.
    func requestMusic() {
        requestControl(of: PlayerScripting.music) { [weak self] in
            guard let self, musicControl == .granted, !MusicLibraryAccess.isAllowed else { return }
            ask(
                .media,
                isAllowed: {
                    _ = await Self.recheck()
                    return MusicLibraryAccess.isAllowed
                }, by: MusicLibraryAccess.request)
        }
    }

    /// Spotify's row asks for both: control first, then Accessibility, for Repeat One.
    func requestSpotify() {
        guard spotifyControl != .granted else { return askForAccessibility() }
        requestControl(of: PlayerScripting.spotify) { [weak self] in
            if self?.spotifyControl == .granted { self?.askForAccessibility() }
        }
    }

    /// Asks for one that only a fresh reading tells, and shows it as it is once it's allowed in its list.
    private func ask(_ list: PermissionList.Kind, isAllowed: @escaping () async -> Bool, by request: () -> Void) {
        // Tests, which have no list to open, still ask as Glance would.
        guard Bundle.main.bundleIdentifier == "dev.vibe.Glance" else { return request() }
        PermissionList.shared.ask(list, isAllowed: isAllowed, by: request) { [weak self] in self?.refresh() }
    }

    private func requestScreen() {
        ask(.screen, isAllowed: { await Self.recheck().screen == .granted }, by: ScreenCapture.request)
    }

    /// macOS asks as the folder is first read, which waits for the answer.
    private func requestCaptures() {
        ask(.files, isAllowed: { await Self.recheck().captures == .granted }, by: readCaptures)
    }

    private func readCaptures() {
        let folder = CaptureFolder.current.url.path
        DispatchQueue.global().async {
            let read = (try? FileManager.default.contentsOfDirectory(atPath: folder)) != nil
            DispatchQueue.main.async { MainActor.assumeIsolated { self.captures = read ? .granted : .denied } }
        }
    }

    /// macOS never asks for it: it's on at once, or turned on in Login Items.
    private func requestPower() {
        PowerModeSettings.register()
        refresh()
        guard PowerModeSettings.needsApproval else { return }
        ask(.loginItems, isAllowed: { PowerModeSettings.isReady }) {}
    }

    /// macOS shows its prompt only once, or none at all since 27.4; after that, Settings is the way.
    private func askForAccessibility() {
        guard accessibility == .notDetermined else { return }
        PermissionList.shared.askForAccessibility()
    }

    /// Asks to control an app. macOS can only ask while the app runs, so one that doesn't is opened first,
    /// out of sight.
    func requestControl(of app: String, then answered: (() -> Void)? = nil) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        requestCount += 1
        let request = requestCount, opening = Self.opening(app, isRunning: PlayerScripting.isRunning(app))
        requests[app] = request
        // Its list opens only once the request is over with no question from macOS: an app not asked about yet
        // isn't in it. It opened for Spotify, still starting, which hadn't been asked (the user, 2026-12-27).
        PermissionList.shared.ask(
            .automation,
            isAllowed: { [weak self] in
                guard let self, requests[app] == nil else { return nil }
                return await Task.detached { Self.automation(app, ask: false).map { $0 == .granted } }.value
            }, by: {}
        ) { [weak self] in
            self?.automationReads[app, default: 0] += 1
            self?.set(.granted, for: app)
            answered?()
        }
        Task {
            if let opening, let opened = try? await NSWorkspace.shared.openApplication(at: url, configuration: opening) {
                Self.keepHidden(opened)
            }
            let state = await Self.answer(while: { self.requests[app] == request }) { Self.automation(app, ask: true) }
            automationReads[app, default: 0] += 1
            set(state, for: app)
            // Asked for again meanwhile, that one goes on.
            guard requests[app] == request else { return }
            requests[app] = nil
            answered?()
        }
    }

    /// Asks an app until it answers. One just opened may not be reached yet, and macOS then asks nothing: given up on
    /// there, its question only came with a second press of Allow (the user, 2026-12-27).
    ///
    /// The app has a minute to open. One that's reached with no question from macOS is asked a few times more.
    nonisolated static func answer(
        every pause: Duration = .milliseconds(100), while wanted: @MainActor () -> Bool = { true }, to ask: @escaping @Sendable () -> State?
    ) async -> State? {
        let clock = ContinuousClock()
        var opening = 600, asking = 10
        while true {
            let start = clock.now
            let state = await withCheckedContinuation { answered in DispatchQueue.global().async { answered.resume(returning: ask()) } }
            switch state {
            case nil: opening -= 1
            // Undecided after longer than that, macOS's question was up, and went without an answer.
            case .notDetermined: asking = clock.now - start > .seconds(1) ? 0 : asking - 1
            default: return state
            }
            guard opening > 0, asking > 0, await wanted() else { return state }
            try? await Task.sleep(for: pause)
        }
    }

    /// How an app is opened to be asked about; nil for one that runs, which is asked as it is. Opened again,
    /// it came forward, and macOS's question with it, on whatever display its window was (the user,
    /// 2026-12-23).
    ///
    /// Hidden isn't enough for Spotify: left in full screen, its window goes back to that as it opens, and
    /// the display turns to it (the user, 2026-12-26). So it's opened as it opens itself at login when that's
    /// set to minimized: with no window until it's clicked in the Dock. Spotify never keeps that for next time.
    nonisolated static func opening(_ app: String, isRunning: Bool) -> NSWorkspace.OpenConfiguration? {
        guard !isRunning else { return nil }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        if app == PlayerScripting.spotify { configuration.arguments = ["--minimized"] }
        return configuration
    }

    /// Spotify opened hidden still shows its window once it's ready, over whatever is there, macOS's next
    /// question included (2026-12-23): it's hidden again, once, if that comes within a few seconds.
    nonisolated private static func keepHidden(_ app: NSRunningApplication) {
        Task { @MainActor in
            for _ in 0..<240 {
                try? await Task.sleep(for: .milliseconds(50))
                guard !app.isTerminated else { return }
                if app.isFinishedLaunching, !app.isHidden {
                    app.hide()
                    return
                }
            }
        }
    }

    /// A permission as Settings' switches give and take it.
    enum Permission {
        case audio, music, spotify, accessibility, captures, screen, power
        /// Spotify without Accessibility, which the welcome tour asks for at another stop.
        case spotifyControl
    }

    /// Asks for a permission. One turned down is first forgotten, as macOS asks only once.
    func allow(_ permission: Permission) {
        let ask = { [weak self] in
            guard let self else { return }
            switch permission {
            case .audio: requestAudio()
            case .music: requestMusic()
            case .spotify: requestSpotify()
            case .spotifyControl: requestControl(of: PlayerScripting.spotify)
            case .accessibility: askForAccessibility()
            case .captures: requestCaptures()
            case .screen: requestScreen()
            case .power: requestPower()
            }
        }
        var turnedDown: [String] = []
        switch permission {
        case .audio: if audio == .denied { turnedDown = [Self.audioReset] }
        case .music:
            if musicControl == .denied {
                turnedDown = [Self.automationReset, Self.libraryReset]
            } else if MusicLibraryAccess.answer == .denied {
                turnedDown = [Self.libraryReset]
            }
        case .spotify:
            if spotifyControl == .denied { turnedDown.append(Self.automationReset) }
            if accessibility == .denied { turnedDown.append(Self.accessibilityReset) }
        case .spotifyControl: if spotifyControl == .denied { turnedDown = [Self.automationReset] }
        case .accessibility: if accessibility == .denied { turnedDown = [Self.accessibilityReset] }
        case .captures: if captures == .denied { turnedDown = [CaptureFolder.current.reset] }
        // macOS has it as turned down from the moment it asks.
        case .screen: if screen == .denied { turnedDown = [Self.screenReset] }
        // Never turned down for good: it stays there to be turned on.
        case .power: break
        }
        guard !turnedDown.isEmpty else { return ask() }
        reset(turnedDown, then: ask)
    }

    /// Takes a permission back, as `tccutil reset` does: macOS forgets Glance's answer, so what it
    /// was for stops, and the next request asks again. macOS keeps Glance's control of other apps
    /// as one permission, so taking back Music's takes back Spotify's too, and Spotify's leaves
    /// Accessibility, which has its own switch.
    func remove(_ permission: Permission) {
        switch permission {
        case .audio: reset([Self.audioReset])
        case .music: reset([Self.automationReset, Self.libraryReset])
        case .spotify, .spotifyControl: reset([Self.automationReset])
        case .accessibility: reset([Self.accessibilityReset])
        case .captures: reset([CaptureFolder.current.reset])
        case .screen: reset([Self.screenReset])
        case .power: PowerModeSettings.removeAuthorization()
        }
    }

    nonisolated private static let audioReset = "AudioCapture"
    nonisolated private static let accessibilityReset = "Accessibility"
    nonisolated private static let screenReset = "ScreenCapture"
    nonisolated private static let automationReset = "AppleEvents"
    nonisolated private static let libraryReset = "MediaLibrary"

    /// Has macOS forget Glance's answers for these, then reads them again. Only Glance.app itself
    /// does: tests, run by another app, would reset that app's instead.
    private func reset(_ services: [String], then done: @escaping () -> Void = {}) {
        guard let bundle = Bundle.main.bundleIdentifier, bundle == "dev.vibe.Glance" else { return done() }
        DispatchQueue.global().async {
            for service in services {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                process.arguments = ["reset", service, bundle]
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { continue }
                process.waitUntilExit()
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if services.contains(Self.automationReset) {
                        for app in [PlayerScripting.music, PlayerScripting.spotify]
                        where NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil {
                            self.automationReads[app, default: 0] += 1
                            self.set(.notDetermined, for: app)
                        }
                    }
                    if services.contains(Self.accessibilityReset) { self.accessibility = .notDetermined }
                    if services.contains(Self.audioReset) { self.audio = .notDetermined }
                    if services.contains(CaptureFolder.current.reset) { self.captures = .notDetermined }
                    if services.contains(Self.screenReset) {
                        self.screen = .notDetermined
                        ScreenCapture.forgotten()
                    }
                    if services.contains(Self.libraryReset) { MusicLibraryAccess.forgotten() }
                    self.refresh()
                    done()
                }
            }
        }
    }

    /// A missing process is not a permission decision. Keep the last definitive answer until
    /// macOS can check the running target again, without launching it just to update this row.
    func set(_ reading: State?, for app: String) {
        if let reading, reading != .notInstalled {
            let code = reading == .granted ? 1 : reading == .denied ? 0 : 2
            defaults.set(code, forKey: Self.automationKey(app))
        }
        let state = reading ?? Self.rememberedAutomation(for: app, in: defaults)
        if app == PlayerScripting.music { musicControl = state } else { spotifyControl = state }
    }

    private static func automationKey(_ app: String) -> String { "automationPermission." + app }

    private static func rememberedAutomation(for app: String, in defaults: UserDefaults) -> State {
        guard let code = defaults.object(forKey: automationKey(app)) as? Int else { return .notDetermined }
        return code == 1 ? .granted : code == 0 ? .denied : .notDetermined
    }

    /// What an app's answer says of Glance's permission. macOS stops a question it hasn't allowed,
    /// with one of two errors; any other answer, an error from the app itself included, came from
    /// the app, so the question got through. Nil when nothing came back: the app is closed, or busy.
    nonisolated static func automationState(_ status: OSStatus) -> State? {
        switch status {
        case OSStatus(errAEEventNotPermitted): .denied
        case OSStatus(errAEEventWouldRequireUserConsent): .notDetermined
        case OSStatus(procNotFound), OSStatus(connectionInvalid), OSStatus(errAETimeout), OSStatus(errAEWaitCanceled),
            OSStatus(errAEReplyNotArrived), OSStatus(noPortErr):
            nil
        default: .granted
        }
    }

    /// Asks the app a question Glance asks it anyway, `get sound volume`, and reads the permission
    /// off its answer. Apple's own check, AEDeterminePermissionToAutomateTarget, asks the app too,
    /// and addressed to Spotify by its identifier it waited for good on macOS 27.3 with Spotify 1.3,
    /// for any event and with Glance allowed, leaving a thread waiting each time (2026-12-14). The
    /// question goes to the app's process (see `PlayerScripting.target`), as Spotify answers nothing
    /// sent by its identifier. Only an app that's running can answer. Asking waits while macOS
    /// shows its prompt, so it runs off the main thread.
    ///
    /// One that's still starting is asked nothing but the question itself.
    nonisolated private static func automation(_ app: String, ask: Bool) -> State? {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil else { return .notInstalled }
        guard let running = PlayerScripting.running(app), ask || running.isFinishedLaunching else { return nil }
        var options: NSAppleEventDescriptor.SendOptions = [.waitForReply]
        if !ask { options.insert(withoutAsking) }
        do {
            let reply = try PlayerScripting.volumeEvent(nil, for: app).sendEvent(options: options, timeout: ask ? askingFor : 2)
            return automationState(reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)).map { OSStatus($0.int32Value) } ?? noErr)
        } catch {
            return automationState(OSStatus((error as NSError).code))
        }
    }

    /// `kAEDoNotPromptForUserConsent`: macOS answers in place of a prompt.
    nonisolated private static let withoutAsking = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
    /// How long an answer to macOS's prompt is waited for.
    nonisolated private static let askingFor: TimeInterval = 300

    nonisolated private static let audioService = "kTCCServiceAudioCapture"
    nonisolated private static let accessibilityService = "kTCCServiceAccessibility"
    nonisolated private static let screenService = "kTCCServiceScreenCapture"
    nonisolated fileprivate static let libraryService = "kTCCServiceMediaLibrary"

    nonisolated fileprivate static func state(_ code: Int32) -> State {
        switch code {
        case 0: .granted
        case 1: .denied
        default: .notDetermined
        }
    }

    /// 0 allowed, 1 denied, 2 not asked yet.
    nonisolated fileprivate static func preflight(_ service: String) -> Int32 {
        typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
        guard let framework = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY),
            let symbol = dlsym(framework, "TCCAccessPreflight")
        else { return 2 }
        return unsafeBitCast(symbol, to: Preflight.self)(service as CFString, nil)
    }

    /// The codes a fresh copy of Glance prints; nil when this isn't Glance.app, as in tests.
    nonisolated private static func freshCodes() async -> (audio: Int32, accessibility: Int32, screen: Int32, library: Int32, captures: Int32)? {
        guard Bundle.main.bundleIdentifier == "dev.vibe.Glance", let executable = Bundle.main.executableURL else { return nil }
        let process = Process()
        process.executableURL = executable
        process.arguments = [statusArgument]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        return await withCheckedContinuation { answered in
            process.terminationHandler = { _ in
                let codes = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .split(whereSeparator: \.isWhitespace).compactMap { Int32($0) }
                answered.resume(returning: codes.count >= 5 ? (codes[0], codes[1], codes[2], codes[3], codes[4]) : nil)
            }
            do { try process.run() } catch { answered.resume(returning: nil) }
        }
    }
}

/// The folder macOS guards that screenshots and screen recordings are saved in: the Desktop, unless
/// another was chosen in Screenshot's options.
enum CaptureFolder: Equatable {
    case desktop, downloads, documents

    static var current: CaptureFolder {
        guarding(UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), home: URL.homeDirectory.path)
    }

    /// One macOS doesn't guard needs no access, but the Desktop is still where they go when that one's
    /// gone or can't be used, as with a folder another app had chosen (2026-12-22).
    static func guarding(_ location: String?, home: String) -> CaptureFolder {
        guard let location else { return .desktop }
        let path = location.hasPrefix("~") ? home + location.dropFirst() : location
        func holds(_ folder: String) -> Bool { path == home + folder || path.hasPrefix(home + folder + "/") }
        return holds("/Downloads") ? .downloads : holds("/Documents") ? .documents : .desktop
    }

    private var name: String {
        switch self {
        case .desktop: "Desktop"
        case .downloads: "Downloads"
        case .documents: "Documents"
        }
    }

    var url: URL { URL.homeDirectory.appending(path: name, directoryHint: .isDirectory) }
    /// As Finder names it, in the Mac's language.
    var title: String { FileManager.default.displayName(atPath: url.path) }
    /// What `tccutil` calls it.
    var reset: String { "SystemPolicy\(name)Folder" }

    /// What macOS says of it: 0 allowed, 1 denied, 2 not asked yet. Full Disk Access covers it too.
    static func answer() -> Int32 {
        Permissions.preflight("kTCCServiceSystemPolicyAllFiles") == 0 ? 0 : Permissions.preflight("kTCCService" + current.reset)
    }
}

/// Whether Glance may see the screen. macOS gives an app that's running the answer it had when it was
/// opened, and offers to open it again; a fresh copy of Glance hears the new one (see
/// `Permissions.recheck`), so nobody has to.
enum ScreenCapture {
    /// Allowed, or taken back in Settings, since Glance was opened; nil, as it was then.
    private static let since = OSAllocatedUnfairLock<Bool?>(initialState: nil)
    @MainActor private static var asked = false

    static var isAllowed: Bool { since.withLock { $0 } ?? CGPreflightScreenCaptureAccess() }

    static func allowed() { since.withLock { $0 = true } }
    static func forgotten() { since.withLock { $0 = false } }

    /// macOS asks once; after that, System Settings is the way.
    static func request() { CGRequestScreenCaptureAccess() }

    /// Asked for as it's first needed, once while Glance is open.
    @MainActor static func askOnce() {
        guard !asked else { return }
        asked = true
        request()
    }
}

/// The words Music keeps of the songs it plays, which macOS guards as part of the user's media
/// library, asking as they're first read. Glance leaves them be until Music is turned on in the
/// welcome tour or in Settings, so macOS never asks out of nowhere.
enum MusicLibraryAccess {
    private static let known = OSAllocatedUnfairLock<Permissions.State?>(initialState: nil)

    /// What macOS said last; not installed, with nothing of Music's there to ask about. Tests, run by another app, may.
    static var answer: Permissions.State {
        guard Bundle.main.bundleIdentifier == "dev.vibe.Glance" else { return .granted }
        return known.withLock { known in
            let answer = known ?? Permissions.state(Permissions.preflight(Permissions.libraryService))
            known = answer
            return answer
        }
    }
    static var isAllowed: Bool { answer == .granted }

    static func allowed() { known.withLock { $0 = .granted } }
    static func forgotten() { known.withLock { $0 = .notDetermined } }

    /// macOS asks as the folder is read, which waits for the answer.
    static func request() {
        guard !isAllowed else { return }
        DispatchQueue.global().async {
            let answer: Permissions.State
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: MusicLyrics.cache.path)
                answer = .granted
            } catch {
                answer = (error as? CocoaError)?.code == .fileReadNoPermission ? .denied : .notInstalled
            }
            known.withLock { $0 = answer }
        }
    }
}
