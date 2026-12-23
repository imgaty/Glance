//
//  Permissions.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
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

    @Published private(set) var powerControl: State = PowerModeSettings.isReady ? .granted : .notDetermined

    private var watching = false
    private let defaults: UserDefaults
    private var automationReads: [String: Int] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        musicControl = Self.rememberedAutomation(for: PlayerScripting.music, in: defaults)
        spotifyControl = Self.rememberedAutomation(for: PlayerScripting.spotify, in: defaults)
    }

    /// Reads them now, and whenever Glance comes forward.
    func start() {
        refresh()
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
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

    /// What TCC answers that copy, for audio capture, Accessibility and Screen Recording, which reads
    /// a FaceTime or phone call off macOS's popup.
    nonisolated static func printStatus() {
        print(preflight(audioService), preflight(accessibilityService), preflight(screenService))
    }

    /// Reads audio capture and Accessibility again. TCC's answers in this app never change, so it
    /// asks a fresh copy of Glance, which macOS answers as Glance; tests, which can't start one, get
    /// this app's answers. Starts the waveform once audio capture is newly allowed.
    @discardableResult
    static func recheck() async -> (audio: State, accessibility: State) {
        let codes = await freshCodes() ?? (preflight(audioService), preflight(accessibilityService))
        let audio = state(codes.audio)
        if audio != audioCapture {
            audioCapture = audio
            if audio == .granted { AudioLevels.shared.permissionChanged() }
        }
        // Allowed is read live; turned off in Settings only through TCC.
        let accessibility: State = SpotifyMenu.allowed ? .granted : codes.accessibility == 1 ? .denied : .notDetermined
        // Before anyone's told it's allowed, so what needs it works by then.
        if accessibility == .granted { AccessibilityAccess.shared.look() }
        return (audio, accessibility)
    }

    func refresh() {
        powerControl = PowerModeSettings.isReady ? .granted : .notDetermined
        Task {
            let fresh = await Self.recheck()
            audio = fresh.audio
            accessibility = fresh.accessibility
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
        AudioLevels.shared.requestPermission { [weak self] in self?.refresh() }
    }

    /// Spotify's row asks for both: control first, then Accessibility, for Repeat One.
    func requestSpotify() {
        guard spotifyControl != .granted else { return askForAccessibility() }
        requestControl(of: PlayerScripting.spotify) { [weak self] in
            if self?.spotifyControl == .granted { self?.askForAccessibility() }
        }
    }

    /// Accessibility on its own, for the tray: pasting with a double-click, and three fingers on the
    /// notch.
    func requestAccessibility() {
        askForAccessibility()
    }

    /// macOS shows its prompt only once; after that, Settings is the way.
    private func askForAccessibility() {
        guard accessibility == .notDetermined else { return }
        SpotifyMenu.askForPermission()
    }

    /// Asks to control an app. macOS can only ask while the app runs, so one that doesn't is opened first,
    /// out of sight; just opened, it answers once it's ready.
    func requestControl(of app: String, then answered: (() -> Void)? = nil) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        let ask: @Sendable () -> Void = {
            let state = Self.automation(app, ask: true)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.automationReads[app, default: 0] += 1
                    self.set(state, for: app)
                    answered?()
                }
            }
        }
        guard let opening = Self.opening(isRunning: PlayerScripting.isRunning(app)) else { return DispatchQueue.global().async(execute: ask) }
        NSWorkspace.shared.openApplication(at: url, configuration: opening) { opened, _ in
            if let opened { Self.keepHidden(opened) }
            ask()
        }
    }

    /// How an app is opened to be asked about; nil for one that runs, which is asked as it is. Opened again,
    /// it came forward, and macOS's question with it, on whatever display its window was (the user,
    /// 2026-12-23).
    nonisolated static func opening(isRunning: Bool) -> NSWorkspace.OpenConfiguration? {
        guard !isRunning else { return nil }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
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
        case audio, music, spotify, accessibility
    }

    /// Asks for a permission. One turned down is first forgotten, as macOS asks only once.
    func allow(_ permission: Permission) {
        let ask = { [weak self] in
            guard let self else { return }
            switch permission {
            case .audio: requestAudio()
            case .music: requestControl(of: PlayerScripting.music)
            case .spotify: requestSpotify()
            case .accessibility: askForAccessibility()
            }
        }
        var turnedDown: [String] = []
        switch permission {
        case .audio: if audio == .denied { turnedDown = [Self.audioReset] }
        case .music: if musicControl == .denied { turnedDown = [Self.automationReset] }
        case .spotify:
            if spotifyControl == .denied { turnedDown.append(Self.automationReset) }
            if accessibility == .denied { turnedDown.append(Self.accessibilityReset) }
        case .accessibility: if accessibility == .denied { turnedDown = [Self.accessibilityReset] }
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
        case .music, .spotify: reset([Self.automationReset])
        case .accessibility: reset([Self.accessibilityReset])
        }
    }

    nonisolated private static let audioReset = "AudioCapture"
    nonisolated private static let accessibilityReset = "Accessibility"
    nonisolated private static let automationReset = "AppleEvents"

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
                    self.refresh()
                    done()
                }
            }
        }
    }

    func openSettings(for state: KeyPath<Permissions, State>) {
        let pane = state == \.audio ? "Privacy_ScreenCapture" : state == \.accessibility ? "Privacy_Accessibility" : "Privacy_Automation"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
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
    nonisolated private static func automation(_ app: String, ask: Bool) -> State? {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil else { return .notInstalled }
        guard PlayerScripting.isRunning(app) else { return nil }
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

    private static func state(_ code: Int32) -> State {
        switch code {
        case 0: .granted
        case 1: .denied
        default: .notDetermined
        }
    }

    /// 0 allowed, 1 denied, 2 not asked yet.
    nonisolated private static func preflight(_ service: String) -> Int32 {
        typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
        guard let framework = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY),
            let symbol = dlsym(framework, "TCCAccessPreflight")
        else { return 2 }
        return unsafeBitCast(symbol, to: Preflight.self)(service as CFString, nil)
    }

    /// The codes a fresh copy of Glance prints; nil when this isn't Glance.app, as in tests.
    nonisolated private static func freshCodes() async -> (audio: Int32, accessibility: Int32)? {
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
                answered.resume(returning: codes.count >= 2 ? (codes[0], codes[1]) : nil)
            }
            do { try process.run() } catch { answered.resume(returning: nil) }
        }
    }
}
