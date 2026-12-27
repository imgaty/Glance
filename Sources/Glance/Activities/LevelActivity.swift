//
//  LevelActivity.swift
//  Glance
//
//  Created by Gaty on 10/12/2026.
//

import AppKit
import CoreAudio
import SwiftUI
import os

/// What the Mac's keys turn up and down that macOS 27.3 shows in a banner of its own: the sound, the
/// display's brightness and the keyboard's. Each is drawn as SystemBannerUI draws it, read from its
/// code (see `LevelLayout`).
enum LevelKind: String, CaseIterable, Equatable {
    case volume, display, keyboard

    /// The name Control Center gives its banner in the log (see `LevelWatch`).
    var banner: String {
        switch self {
        case .volume: "VolumeSystemBannerContent"
        case .display: "DisplayBrightnessSystemBannerContent"
        case .keyboard: "KeyboardBrightnessSystemBannerContent"
        }
    }

    /// Its symbol at a level, as SystemBannerUI picks it, drawn filled where there's a filled one: the
    /// speaker crossed out below a thousandth, then a wave more from a third and from two thirds; the
    /// small sun or the keyboard's small light below a third.
    func symbol(at value: Double) -> String {
        switch self {
        case .volume:
            if value < 0.001 { return "speaker.slash" }
            if value < 0.333 { return "speaker.wave.1" }
            if value < 0.667 { return "speaker.wave.2" }
            return "speaker.wave.3"
        case .display: return value < 0.333 ? "sun.min" : "sun.max"
        case .keyboard: return value < 0.333 ? "light.min" : "light.max"
        }
    }

    /// Where the symbol sits in its column: the speaker against the leading edge, as its waves grow
    /// away from it, and level by the middle of its capitals, so the crossed-out one sits a point
    /// lower and three waves a quarter higher (as SystemBannerUI places them, 2026-12-10); the sun
    /// and the keyboard's light in the middle.
    var alignment: Alignment { self == .volume ? Alignment(horizontal: .leading, vertical: .levelCapCenter) : .center }

    /// How far the symbol is moved up, as SystemBannerUI moves the sun half a point.
    var lift: CGFloat { self == .display ? 0.5 : 0 }

    /// Its name as macOS's banner gives it, in the Mac's language, from SystemBannerUI's own words, or Glance's
    /// on a macOS that has none.
    @MainActor var name: String {
        let key =
            switch self {
            case .volume: "Sound"
            case .display: "Display"
            case .keyboard: "Keyboard Brightness"
            }
        let name = SystemNotices.words(key, table: "SystemBannerUI", of: URL(fileURLWithPath: "/System/Library/PrivateFrameworks/SystemBannerUI.framework"))
        return name == key ? Bundle.main.localizedString(forKey: key, value: key, table: nil) : name
    }
}

/// What the level shows: which, how far up from 0 to 1, and how many times its symbol has bounced.
struct LevelShown: Equatable {
    var kind: LevelKind
    var value: Double
    /// Counted up each time the level reaches either end from somewhere else, as SystemBannerUI
    /// bounces its symbol then; pressed again at the end, it doesn't.
    var bounces = 0
    /// The sound's output, pictured in place of the speaker when macOS's banner pictures it (see
    /// `AudioOutput.bannerSymbol`); nil for the speaker.
    var device: String? = nil

    /// The symbol it shows: the output's own, or the kind's for the level.
    var symbol: String { kind == .volume ? device ?? kind.symbol(at: value) : kind.symbol(at: value) }

    /// How big it's drawn: an output's own picture smaller than the speaker, as SystemBannerUI draws
    /// it, 21 points to 26 (its `reducedSize`, set when Control Center gives it a device's image).
    var symbolSize: CGFloat { kind == .volume && device != nil ? LevelLayout.deviceSize : LevelLayout.symbolSize }

    /// Said as macOS says it: the name, then the level in percent.
    @MainActor var spoken: String { "\(kind.name), \(Int((value * 100).rounded()).formatted(.percent))" }

    /// Changed to a new level, bouncing at an end it's just reached while it showed: one that comes
    /// already at an end, or another kind taking its place, comes still, as SystemBannerUI bounces
    /// only on a change of the level it shows.
    func changed(to kind: LevelKind, value: Double, showing: Bool, device: String? = nil) -> LevelShown {
        let value = min(max(value, 0), 1)
        var next = LevelShown(kind: kind, value: value, bounces: bounces, device: kind == .volume ? device : nil)
        if showing, kind == self.kind, value != self.value, value <= 0 || value >= 1 { next.bounces += 1 }
        return next
    }
}

/// The sound, the display's brightness or the keyboard's, changed by their keys, shown as macOS 27.3
/// shows it: at once, in place of whatever else the notch shows, which comes back after; pressed
/// again, it changes in place and stays a second more after the last press, as long as macOS's
/// banner does (its timeout is 1 s).
@MainActor
final class LevelActivity: ObservableObject {
    static let shared = LevelActivity()
    /// Made up for the picture in Settings, which never shows the real one.
    static let preview = LevelActivity()

    @Published private(set) var shown = LevelShown(kind: .volume, value: 0)
    /// How long it stays after the last change, as macOS's banner does.
    static let seconds = 1.0

    /// What's shown, as the picture in Settings makes it up: nothing is announced.
    func set(_ shown: LevelShown) {
        if shown != self.shown { self.shown = shown }
    }

    /// A level changed: shown, or changed where it shows, which is the display in focus.
    func changed(_ kind: LevelKind, to value: Double) {
        let showing = Activities.shared.alert?.kind == .level
        let output = AudioOutput.shared
        let device = kind == .volume ? AudioOutput.bannerSymbol(device: output.devices.first { $0.id == output.current }) : nil
        let next = shown.changed(to: kind, value: value, showing: showing, device: device)
        if next != shown { shown = next }
        Activities.shared.level(NotchAlert(kind: .level, content: .level, spoken: next.spoken, seconds: Self.seconds))
    }
}

/// Shows the levels in the notch: those Glance changes itself as their keys are pressed (see
/// `LevelChange`), and those macOS changes, with a banner of its own, as when AirPods are swiped. These it
/// follows through the lines Control Center writes in the system log, one for every press of a key left to
/// it, held ones too (every 83 ms, seen 2026-12-09):
/// `Did present banner of type VolumeSystemBannerContent: true`, and as a banner starts,
/// `Did activate assertion for VolumeSystemBannerContent(value: 0.625, range: 0.0...1.0, isEnabled: true)`.
/// Each level is then read from macOS itself, as the line that says it changed doesn't always say to
/// what: the sound from Core Audio, muted as nothing, the display's brightness from DisplayServices and
/// the keyboard's from CoreBrightness.
@MainActor
final class LevelWatch {
    static let shared = LevelWatch()

    /// Each level read: `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "levels"'`.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "levels")
    /// Control Center's line for each press, for these banners only.
    nonisolated static let presented = LevelKind.allCases.map { #"eventMessage BEGINSWITH "Did present banner of type \#($0.banner):""# }.joined(separator: " OR ")
    nonisolated static let predicate =
        #"process == "ControlCenter" AND (\#(presented) OR "# + LevelKind.allCases.map { #"eventMessage BEGINSWITH "Did activate assertion for \#($0.banner)(""# }.joined(separator: " OR ") + ")"

    private var reader: LogFeed.Reader?
    private var retry: Task<Void, Never>?
    private var settle: Task<Void, Never>?
    private var started = false

    /// Shows each level from now on, while the notch and its switch are on.
    func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LevelWatch.shared.update() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LevelWatch.shared.end() }
        }
        update()
    }

    /// Whether the notch shows the levels, and so covers macOS's banners for them: with the notch on
    /// and its switch on. Not at the bench, where they're made up.
    nonisolated static func shows(defaults: UserDefaults = .standard, atBench: Bool = ActivityBench.scene != nil) -> Bool {
        defaults.bool(forKey: Preferences.notchEnabled) && defaults.bool(forKey: Preferences.activityLevels) && !atBench
    }

    /// Whether macOS's banners for them are kept away: while a notch in sight shows them, or nothing is to.
    nonisolated static func silences(
        defaults: UserDefaults = .standard, atBench: Bool = ActivityBench.scene != nil, inSight: Bool = LevelWatch.inSight.withLock { $0 }
    ) -> Bool {
        guard !atBench, defaults.bool(forKey: Preferences.notchEnabled) else { return false }
        return LiveActivityPlace.hides(Preferences.activityLevels, in: defaults) || inSight && shows(defaults: defaults, atBench: atBench)
    }

    /// Whether any notch is in sight to show them: with each hidden under a full-screen app, they're left
    /// to macOS and its banner. Said by `NotchManager`, for the keys' own thread too.
    nonisolated static let inSight = OSAllocatedUnfairLock(initialState: true)

    private func update() {
        if Self.shows() { launch() } else { end() }
    }

    private func launch() {
        guard reader == nil else { return }
        let lines = LogLines()
        reader = LogFeed.shared.read(.levels) { data in
            let said = lines.take(data).compactMap(Self.said)
            guard !said.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { for line in said { LevelWatch.shared.took(line) } } }
        } ended: {
            LevelWatch.shared.ended()
        }
        guard reader != nil else { return scheduleRetry() }
        Self.log.notice("Following Control Center's level banners")
    }

    private func end() {
        retry?.cancel()
        reader?.stop()
        reader = nil
    }

    /// log stopped by itself: started again in a moment, while it's wanted.
    private func ended() {
        reader = nil
        scheduleRetry()
    }

    private func scheduleRetry() {
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, Self.shows() else { return }
            self?.launch()
        }
    }

    /// Which level a line of Control Center's says changed, and to what when it says: nil for any
    /// other line.
    nonisolated static func said(_ message: String) -> (kind: LevelKind, value: Double?)? {
        for prefix in ["Did present banner of type ", "Did activate assertion for "] where message.hasPrefix(prefix) {
            let rest = message.dropFirst(prefix.count)
            guard let kind = LevelKind.allCases.first(where: { rest.hasPrefix($0.banner + ":") || rest.hasPrefix($0.banner + "(") }) else { return nil }
            if rest.hasPrefix(kind.banner + ":"), !rest.hasSuffix(": true") { return nil }
            guard let start = rest.range(of: "(value: ") else { return (kind, nil) }
            let digits = rest[start.upperBound...].prefix { $0.isNumber || $0 == "." }
            return (kind, Double(digits))
        }
        return nil
    }

    /// A level macOS changed, with a banner of its own.
    private func took(_ line: (kind: LevelKind, value: Double?)) {
        guard Self.shows(), Self.inSight.withLock({ $0 }), let value = Self.read(line.kind) ?? line.value else {
            Self.log.notice("\(line.kind.rawValue, privacy: .public) changed: not read")
            return
        }
        // Said in one place only: where the banner can't be covered, it's there (the user, 2026-12-24).
        guard BannerCover.shared.canCover else {
            Self.log.notice("\(line.kind.rawValue, privacy: .public) at \(value, privacy: .public): left to its banner")
            return
        }
        show(line.kind, at: value)
    }

    private func show(_ kind: LevelKind, at value: Double) {
        Self.log.notice("\(kind.rawValue, privacy: .public) at \(value, privacy: .public)")
        LevelActivity.shared.changed(kind, to: value)
        // Read again once the change has settled, should the first read have come before it, or the level
        // not have been taken. What an output rounds is no change.
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, Activities.shared.alert?.kind == .level, LevelActivity.shared.shown.kind == kind,
                let settled = Self.read(kind), abs(settled - LevelActivity.shared.shown.value) > 1.0 / 128
            else { return }
            Self.log.notice("\(kind.rawValue, privacy: .public) settled at \(settled, privacy: .public)")
            LevelActivity.shared.changed(kind, to: settled)
        }
    }

    /// A level Glance changed itself as its key was pressed (see `LevelChange`), which has no banner.
    func changed(_ kind: LevelKind, to value: Double) {
        guard Self.shows() else { return }
        show(kind, at: value)
    }

    /// The brightness of a monitor Glance changed itself (see `MonitorBrightness`), of which Control
    /// Center says nothing: shown as the MacBook's is, with nothing to read again.
    func changed(monitor value: Double) {
        settle?.cancel()
        guard Self.shows() else { return }
        LevelActivity.shared.changed(.display, to: value)
    }

    // MARK: Reading the levels

    /// A level as macOS has it now, from 0 to 1.
    nonisolated static func read(_ kind: LevelKind) -> Double? {
        switch kind {
        case .volume: volume()
        case .display: displayBrightness()
        case .keyboard: keyboardBrightness()
        }
    }

    /// The sound's level on the output it goes to, as its Sound menu shows it; nothing when muted.
    nonisolated static func volume() -> Double? {
        var device = AudioDeviceID(0)
        guard AudioProperty.read(AudioProperty.system, kAudioHardwarePropertyDefaultOutputDevice, &device), device != 0 else { return nil }
        func value<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, channel: AudioObjectPropertyElement, _ initial: T) -> T? {
            var address = AudioProperty.address(selector, scope: kAudioObjectPropertyScopeOutput)
            address.mElement = channel
            guard AudioObjectHasProperty(device, &address) else { return nil }
            var result = initial
            var size = UInt32(MemoryLayout<T>.size)
            return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &result) == noErr ? result : nil
        }
        if value(kAudioDevicePropertyMute, channel: kAudioObjectPropertyElementMain, UInt32(0)) == 1 { return 0 }
        if let level = value(SoundOutput.mainLevel, channel: kAudioObjectPropertyElementMain, Float32(0)) { return Double(level) }
        if let level = value(kAudioDevicePropertyVolumeScalar, channel: kAudioObjectPropertyElementMain, Float32(0)) { return Double(level) }
        let channels = [1, 2].compactMap { value(kAudioDevicePropertyVolumeScalar, channel: $0, Float32(0)) }
        return channels.isEmpty ? nil : Double(channels.reduce(0, +)) / Double(channels.count)
    }

    /// The brightness of the display the keys change: the Mac's own, or the main display's.
    nonisolated static func displayBrightness() -> Double? {
        let main = CGMainDisplayID()
        func place(_ display: CGDirectDisplayID) -> Int { CGDisplayIsBuiltin(display) != 0 ? 0 : display == main ? 1 : 2 }
        return DisplayServices.displays().sorted { place($0) < place($1) }.lazy.compactMap(DisplayServices.brightness).first
    }

    private typealias BrightnessForKeyboard = @convention(c) (AnyObject, Selector, UInt64) -> Float
    nonisolated(unsafe) private static let keyboardClient: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil,
            let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type
        else { return nil }
        return type.init()
    }()
    nonisolated private static let keyboardLock = NSLock()

    /// The keyboard's backlight, the Mac's own keyboard's first.
    nonisolated static func keyboardBrightness() -> Double? {
        keyboardLock.withLock {
            guard let client = keyboardClient else { return nil }
            let copyIDs = NSSelectorFromString("copyKeyboardBacklightIDs")
            let brightness = NSSelectorFromString("brightnessForKeyboard:")
            guard client.responds(to: copyIDs), let method = class_getInstanceMethod(type(of: client), brightness),
                let ids = client.perform(copyIDs)?.takeRetainedValue() as? [NSNumber], let first = ids.first
            else { return nil }
            let read = unsafeBitCast(method_getImplementation(method), to: BrightnessForKeyboard.self)
            return Double(read(client, brightness, first.uint64Value))
        }
    }
}
