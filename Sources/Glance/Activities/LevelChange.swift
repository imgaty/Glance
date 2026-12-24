//
//  LevelChange.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AVFoundation
import AppKit
import CoreAudio
import os

/// A key for the sound or the brightness going down or up, as `LevelKeys` hears it.
struct LevelKey: Equatable {
    /// As IOKit numbers them (NX_KEYTYPE).
    enum Name: Int { case soundUp = 0, soundDown = 1, brighter = 2, dimmer = 3, mute = 7 }

    let name: Name
    /// Pressed, or held; not let go.
    let pressed: Bool
    /// Pressed again by the keyboard, as the key's held.
    let again: Bool
    /// With Shift and Option held, a quarter of a step.
    let fine: Bool
    /// With Shift held alone, the sound's click is made if it's off in Settings, and not if it's on.
    let shift: Bool

    var up: Bool { name == .soundUp || name == .brighter }
    /// What it changes.
    var kind: LevelKind { name == .brighter || name == .dimmer ? .display : .volume }

    /// Nil for any other key, and pressed with any other keys held, which do something else in macOS:
    /// Option opens the level's page in System Settings, Command mirrors the displays, and Control is
    /// for another display's brightness. Let go, it's the same key whatever is held by then.
    init?(subtype: Int16, data: Int, flags: NSEvent.ModifierFlags) {
        // IOKit's NX_SUBTYPE_AUX_CONTROL_BUTTONS: the key in the high half, then 0xA pressed or 0xB let
        // go, and the last bit set as it's repeated.
        guard subtype == 8, let name = Name(rawValue: (data & 0xFFFF_0000) >> 16) else { return nil }
        let state = (data & 0xFF00) >> 8
        guard state == 0xA || state == 0xB else { return nil }
        self.name = name
        pressed = state == 0xA
        again = data & 1 == 1
        let held = flags.intersection([.command, .control, .option, .shift])
        fine = held == [.shift, .option]
        shift = held == .shift
        guard !pressed || held.isEmpty || fine || shift && kind == .volume else { return nil }
    }
}

/// Changes the sound and the brightness as their keys are pressed, in macOS's place, so that only the
/// notch says so. macOS shows a banner for every press that reaches it, which can only be covered, and
/// only with Screen Recording: without it, a level showed twice, and with the notch open, only as the
/// banner (the user, 2026-12-24).
///
/// Each press does what Control Center's own code does with it on macOS 27.4: the same steps, muted at
/// nothing and heard again as it's turned, the same pace while a key's held and the same click. What it
/// can't do as macOS would is left to macOS (see `takes`).
///
/// `LevelKeys` hands it each press. It needs Accessibility, as that does.
final class LevelChange: @unchecked Sendable {
    static let shared = LevelChange()

    /// A call is ringing: the mute key silences that instead, which is macOS's to do. Said by `CallWatch`.
    static let callRings = OSAllocatedUnfairLock(initialState: false)
    /// The longest a press waits to hear whether it's Glance's; it's macOS's after that.
    private static let longest: DispatchTimeInterval = .milliseconds(200)

    /// Every level is changed here, in the order the keys are pressed. The sound follows its keys even
    /// while the notch is busy drawing, and the keys' thread never waits for a level to be set.
    private let queue = DispatchQueue(label: "dev.vibe.Glance.levelChange", qos: .userInteractive)
    /// The key held, and how many more times it's pressed.
    private var held: (key: LevelKey, timer: any DispatchSourceTimer, left: Int)?
    private lazy var clicker = try? AVAudioPlayer(
        contentsOf: URL(fileURLWithPath: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff"))
    /// When it last clicked at full, once a second at most.
    private var clicked: ContinuousClock.Instant?

    // MARK: The keys

    /// A press: whether it's Glance's, and so macOS's no more. Asked from the keys' own thread.
    func press(_ key: LevelKey) -> Bool {
        let answer = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        let answered = DispatchSemaphore(value: 0)
        // Whoever is first settles it: too late, the press has gone on to macOS.
        @Sendable func settle(_ ours: Bool) -> Bool {
            answer.withLock { answer in
                if answer == nil { answer = ours }
                return answer == true
            }
        }
        queue.async { [self] in
            letGo()
            let ours = settle(takes(key))
            answered.signal()
            if ours, change(key) { hold(key) }
        }
        _ = answered.wait(timeout: .now() + Self.longest)
        return settle(false)
    }

    /// A key pressed here is let go.
    func letGo(of key: LevelKey) {
        queue.async { [self] in
            if held?.key.name == key.name { letGo() }
            if key.kind == .volume { click(key) }
        }
    }

    /// The keys aren't heard any more, so neither is letting go of one.
    func stop() { queue.async { [self] in letGo() } }

    /// Held, a key's pressed again at the keyboard's own pace, as macOS does it, by a timer rather than by
    /// what the keyboard repeats: to the end of the range, or for twice as many steps as that has, should
    /// letting go never be heard.
    private func hold(_ key: LevelKey) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + NSEvent.keyRepeatDelay, repeating: NSEvent.keyRepeatInterval)
        timer.setEventHandler { [self] in
            guard let held else { return }
            self.held?.left -= 1
            if !change(held.key) || held.left <= 1 { letGo() }
        }
        held = (key, timer, 2 * (key.fine ? 64 : 16))
        timer.resume()
    }

    private func letGo() {
        held?.timer.cancel()
        held = nil
    }

    // MARK: The levels

    /// Whether a key's Glance's to answer: with a notch there to show its level, and for what macOS would
    /// change the same way. Left to it are an output that takes no level or can't be muted, a Mac whose
    /// loudest is limited, a call ringing, which the mute key silences, and the brightness with several
    /// displays it can change, as it goes by the keyboard pressed, or held in a reference mode.
    private func takes(_ key: LevelKey) -> Bool {
        guard LevelWatch.shows(), LevelWatch.inSight.withLock({ $0 }) else { return false }
        switch key.name {
        case .mute: return SoundOutput.current()?.isMuted != nil && !Self.callRings.withLock { $0 }
        case .soundUp, .soundDown: return SoundOutput.current()?.canSet == true && !SoundOutput.isLimited
        case .brighter, .dimmer: return DisplayServices.only().map { !DisplayServices.isHeld($0) } == true
        }
    }

    /// Changes a key's level one step, or mutes the sound or brings it back, and shows it; whether holding
    /// the key has it go on.
    private func change(_ key: LevelKey) -> Bool {
        let next: Double
        switch key.name {
        case .mute:
            guard let output = SoundOutput.current(), let muted = output.isMuted else { return false }
            output.mute(!muted)
            show(.volume, at: muted ? output.level ?? 0 : 0)
            return false
        case .soundUp, .soundDown:
            guard let output = SoundOutput.current(), let level = output.level else { return false }
            next = Self.step(from: level, up: key.up, fine: key.fine)
            // Muted at nothing, and heard again as soon as it's turned either way.
            if let muted = output.isMuted, muted != (next == 0) { output.mute(next == 0) }
            output.set(next)
        case .brighter, .dimmer:
            guard let display = DisplayServices.only(), let level = DisplayServices.brightness(of: display) else { return false }
            next = Self.step(from: level, up: key.up, fine: key.fine)
            DisplayServices.change(display, by: next - level)
        }
        show(key.kind, at: next)
        if key.name == .soundUp, next == 1, clicked.map({ $0.duration(to: .now) >= .seconds(1) }) != false {
            clicked = .now
            click(key)
        }
        return key.up ? next < 1 : next > 0
    }

    private func show(_ kind: LevelKind, at level: Double) {
        DispatchQueue.main.async { MainActor.assumeIsolated { LevelWatch.shared.changed(kind, to: level) } }
    }

    /// A step from a level, as macOS's keys take it: a sixteenth, or a quarter of that with Shift and
    /// Option held. The level counts as the 64th it's nearest, and as the step it's on or past, so from
    /// between two steps it goes up to the next one and down past the last one.
    static func step(from level: Double, up: Bool, fine: Bool) -> Double {
        let steps = fine ? 64.0 : 16.0
        let at = ((level + 1.0 / 128) * 64).rounded(.down) / 64
        let next = (at * steps).rounded(.down) + (up ? 1 : -1)
        return min(max(next / steps, 0), 1)
    }

    /// macOS's click as a key for the sound is let go: with `Play feedback when volume is changed` on in
    /// Sound's settings, or with it off and Shift held. Not while it's muted.
    private func click(_ key: LevelKey) {
        guard UserDefaults.standard.bool(forKey: "com.apple.sound.beep.feedback") != key.shift, let output = SoundOutput.current(), output.canSet,
            output.isMuted != true
        else { return }
        clicker?.stop()
        clicker?.play()
    }
}

/// The output the Mac's sound goes to, as its keys change it.
struct SoundOutput {
    private let device: AudioDeviceID

    /// Its level across the channels, `vmvc`, which macOS's own slider and keys set.
    static let mainLevel: AudioObjectPropertySelector = 0x766D_7663

    static func current() -> SoundOutput? {
        var device = AudioDeviceID(0)
        guard AudioProperty.read(AudioProperty.system, kAudioHardwarePropertyDefaultOutputDevice, &device), device != 0 else { return nil }
        return SoundOutput(device: device)
    }

    /// Whether this Mac's loudest is set lower than full, which its own keys keep to.
    static var isLimited: Bool {
        guard let limit = CFPreferencesCopyAppValue("VolumeLimit" as CFString, "com.apple.soundpref" as CFString) as? Double else { return false }
        return limit < 1
    }

    /// From 0 to 1, even while it's muted; nil for one with no level, as most displays have none.
    var level: Double? {
        var level = Float32(0)
        return AudioProperty.read(device, Self.mainLevel, scope: kAudioObjectPropertyScopeOutput, &level) ? Double(level) : nil
    }

    var canSet: Bool { Self.takes(Self.mainLevel, on: device) }

    func set(_ level: Double) { Self.set(Self.mainLevel, on: device, to: Float32(level)) }

    /// Nil where it can't be muted.
    var isMuted: Bool? {
        let channels = Self.mutes(of: device)
        guard !channels.isEmpty else { return nil }
        return channels.contains { channel in
            var address = Self.address(kAudioDevicePropertyMute, channel)
            var on: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &on) == noErr && on != 0
        }
    }

    /// The output the alerts play through goes silent with it, where that's another one.
    func mute(_ on: Bool) {
        var alerts = AudioDeviceID(0)
        _ = AudioProperty.read(AudioProperty.system, kAudioHardwarePropertyDefaultSystemOutputDevice, &alerts)
        for output in alerts == 0 || alerts == device ? [device] : [device, alerts] {
            for channel in Self.mutes(of: output) { Self.set(kAudioDevicePropertyMute, channel, on: output, to: UInt32(on ? 1 : 0)) }
        }
    }

    /// Where an output is muted: as a whole, or by its left and right.
    private static func mutes(of device: AudioDeviceID) -> [AudioObjectPropertyElement] {
        if takes(kAudioDevicePropertyMute, on: device) { return [kAudioObjectPropertyElementMain] }
        var address = address(kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyElementMain)
        var sides: [UInt32] = [1, 2]
        var size = UInt32(MemoryLayout<UInt32>.size * sides.count)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &sides) == noErr else { return [] }
        return sides.filter { takes(kAudioDevicePropertyMute, $0, on: device) }
    }

    private static func address(_ selector: AudioObjectPropertySelector, _ channel: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: channel)
    }

    /// Whether an output has a setting that can be changed.
    private static func takes(
        _ selector: AudioObjectPropertySelector, _ channel: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, on device: AudioDeviceID
    ) -> Bool {
        var address = address(selector, channel)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(device, &address) && AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private static func set<T: BitwiseCopyable>(
        _ selector: AudioObjectPropertySelector, _ channel: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, on device: AudioDeviceID, to value: T
    ) {
        var address = address(selector, channel)
        var value = value
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }
}

/// The brightness of the displays macOS can change, the MacBook's own and Apple's, through the framework
/// its own keys and sliders change it with, which is in no header.
enum DisplayServices {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Change = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static func call<Call>(_ name: String, as call: Call.Type) -> Call? {
        guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
            let symbol = dlsym(framework, name)
        else { return nil }
        return unsafeBitCast(symbol, to: call)
    }
    private static let get = call("DisplayServicesGetBrightness", as: Get.self)
    private static let canChange = call("DisplayServicesCanChangeBrightness", as: CanChange.self)
    /// Goes there smoothly, as the keys do, though it reads as there at once.
    private static let change = call("DisplayServicesSetBrightnessSmooth", as: Change.self)

    static func displays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &displays, &count)
        return Array(displays.prefix(Int(count)))
    }

    /// The one display macOS can change; nil with none, or with several, which it chooses from.
    static func only() -> CGDirectDisplayID? {
        guard let canChange, change != nil else { return nil }
        let able = displays().filter { canChange($0) }
        return able.count == 1 ? able[0] : nil
    }

    static func brightness(of display: CGDirectDisplayID) -> Double? {
        var brightness: Float = 0
        return get?(display, &brightness) == 0 ? Double(brightness) : nil
    }

    static func change(_ display: CGDirectDisplayID, by amount: Double) { _ = change?(display, Float(amount)) }

    private typealias Copy = @convention(c) (AnyObject, Selector, NSString, UInt64) -> Unmanaged<AnyObject>?
    nonisolated(unsafe) private static let client: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil else { return nil }
        return (NSClassFromString("BrightnessSystemClient") as? NSObject.Type)?.init()
    }()

    /// Whether a reference mode chosen for a display holds its brightness, so its keys do nothing.
    static func isHeld(_ display: CGDirectDisplayID) -> Bool {
        let copy = NSSelectorFromString("copyPropertyForKey:andDisplay:")
        guard let client, let method = class_getInstanceMethod(type(of: client), copy) else { return false }
        let read = unsafeBitCast(method_getImplementation(method), to: Copy.self)
        return (read(client, copy, "CBDisplayPresetLockBrightnessUpdates", UInt64(display))?.takeRetainedValue() as? NSNumber)?.boolValue == true
    }
}
