//
//  MonitorBrightness.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import AppKit
import IOKit
import os

/// Turns the brightness of the monitor in focus up and down with the keyboard's own keys, when it's one
/// macOS can't change: macOS then changes the MacBook's own display instead, whichever is in focus
/// (the user, 2026-12-18). Most monitors take their brightness over their cable, by DDC/CI, as their
/// own buttons set it (see `MonitorLine`). Only one that has answered is ever taken over: for any
/// other, for the MacBook's own display and for Apple's, the keys stay macOS's.
///
/// `LevelKeys` hands it each press. It needs Accessibility, as that does.
final class MonitorBrightness: @unchecked Sendable {
    static let shared = MonitorBrightness()

    /// Each monitor found and each level set: `log stream --predicate 'subsystem == "dev.vibe.Glance"
    /// AND category == "monitorBrightness"'`.
    static let log = Logger(subsystem: "dev.vibe.Glance", category: "monitorBrightness")

    /// A monitor that answered.
    private struct Monitor {
        let line: MonitorLine
        /// Its level from 0 to 1, as the keys' steps leave it, which the monitor rounds.
        var level: Double
        /// The same as the monitor has it, out of the most it takes.
        var value: Int
        let most: Int
        /// When that was last known for sure.
        var known: ContinuousClock.Instant
    }

    /// How long a level is taken as known: after it, it's read again, as the monitor's own buttons or
    /// another app may have changed it since.
    private static let fresh: Duration = .seconds(1)
    /// Monitors take a while to answer as they come on, so one that doesn't is asked again after these.
    private static let retries: [Duration] = [.seconds(1), .seconds(3), .seconds(8)]
    /// The longest a press waits to hear which display is in focus; it's macOS's after that.
    private static let longest: DispatchTimeInterval = .milliseconds(200)

    /// Everything said to the monitors goes through here, one at a time.
    private let queue = DispatchQueue(label: "dev.vibe.Glance.monitorBrightness", qos: .userInteractive)
    private let lock = NSLock()
    private var monitors: [CGDirectDisplayID: Monitor] = [:]
    /// Counted up with each look for monitors, so an earlier one's retries stop.
    private var looks = 0
    @MainActor private var started = false

    /// Looks for the monitors now, and again as displays come and go and wake.
    @MainActor func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MonitorBrightness.shared.look()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
            MonitorBrightness.shared.look()
        }
        // The keys are followed once Accessibility is allowed and the notch is on.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MonitorBrightness.shared.followKeys() }
        }
        look()
    }

    /// With no monitor to change, the keys aren't followed for this.
    @MainActor private func followKeys() {
        guard Self.isOn(), lock.withLock({ !monitors.isEmpty }) else { return }
        LevelKeys.shared.start()
    }

    /// With Glance's notch on, wherever its Live Activities show. Not at the bench.
    static func isOn(defaults: UserDefaults = .standard, atBench: Bool = ActivityBench.scene != nil) -> Bool {
        defaults.bool(forKey: Preferences.notchEnabled) && !atBench
    }

    // MARK: Finding the monitors

    private func look(after retries: [Duration] = MonitorBrightness.retries, again: Int? = nil) {
        queue.async { [self] in
            let look = lock.withLock {
                if again == nil { looks += 1 }
                return looks
            }
            guard again == nil || again == look else { return }
            let lines = MonitorLine.all()
            let known = lock.withLock {
                // Gone, or connected anew, which needs its line anew.
                monitors = monitors.filter { lines[$0.key]?.id == $0.value.line.id }
                return Set(monitors.keys)
            }
            var silent = false
            for (display, line) in lines where !known.contains(display) {
                guard let read = line.read() else {
                    silent = true
                    continue
                }
                let monitor = Monitor(line: line, level: Double(read.value) / Double(read.most), value: read.value, most: read.most, known: .now)
                lock.withLock { monitors[display] = monitor }
                Self.log.notice("Display \(display, privacy: .public) takes its brightness over its cable: \(read.value, privacy: .public) of \(read.most, privacy: .public)")
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.followKeys() } }
            guard silent, let wait = retries.first else { return }
            queue.asyncAfter(deadline: .now() + .seconds(Int(wait.components.seconds))) { [self] in
                self.look(after: Array(retries.dropFirst()), again: look)
            }
        }
    }

    // MARK: The keys

    /// The display in focus, if it's a monitor changed here. Asked from the keys' own thread, and only
    /// with such a monitor connected, so that the keys are never held back otherwise.
    func inFocus() -> CGDirectDisplayID? {
        guard Self.isOn(), lock.withLock({ !monitors.isEmpty }) else { return nil }
        let focused = OSAllocatedUnfairLock<CGDirectDisplayID?>(initialState: nil)
        let said = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let id = NotchSpace.focusedDisplay()
                let display = NSScreen.screens.first { $0.notchID == id }?.displayID
                focused.withLock { $0 = display }
            }
            said.signal()
        }
        guard said.wait(timeout: .now() + Self.longest) == .success, let display = focused.withLock({ $0 }) else { return nil }
        return lock.withLock { monitors[display] != nil } ? display : nil
    }

    /// A press of a key on a monitor: a step up or down, shown in the notch as macOS's own levels are.
    func press(_ key: BrightnessKey, on display: CGDirectDisplayID) {
        queue.async { [self] in
            guard var monitor = lock.withLock({ monitors[display] }) else { return }
            if monitor.known.duration(to: .now) > Self.fresh, let read = monitor.line.read(), read.value != monitor.value {
                monitor.value = read.value
                monitor.level = Double(read.value) / Double(monitor.most)
            }
            monitor.level = Self.step(from: monitor.level, up: key.up, fine: key.fine)
            let value = Int((monitor.level * Double(monitor.most)).rounded())
            let level = monitor.level
            if value != monitor.value {
                guard monitor.line.write(value) else {
                    // Not taken: the keys are macOS's again until it answers.
                    lock.withLock { monitors[display] = nil }
                    Self.log.notice("Display \(display, privacy: .public) didn't take \(value, privacy: .public)")
                    look()
                    return
                }
                monitor.value = value
            }
            monitor.known = .now
            lock.withLock { if monitors[display] != nil { monitors[display] = monitor } }
            Self.log.notice("Display \(display, privacy: .public) at \(value, privacy: .public) of \(monitor.most, privacy: .public)")
            DispatchQueue.main.async { MainActor.assumeIsolated { LevelWatch.shared.changed(monitor: level) } }
        }
    }

    /// A step from a level, as macOS's keys change the MacBook's display: a sixteenth, or a quarter of
    /// that with Shift and Option held. From between two steps, on to the next one.
    static func step(from level: Double, up: Bool, fine: Bool) -> Double {
        let steps = fine ? 64.0 : 16.0
        let at = level * steps
        let next = up ? (at + 0.01).rounded(.down) + 1 : (at - 0.01).rounded(.up) - 1
        return min(max(next / steps, 0), 1)
    }
}

/// A key for the display's brightness going down or up, as `LevelKeys` hears it.
struct BrightnessKey: Equatable {
    let up: Bool
    /// With Shift and Option held, a quarter of a step.
    let fine: Bool
    /// Pressed, or held; not let go.
    let pressed: Bool

    /// Nil for any other key, and with any other keys held, which do something else in macOS: Option
    /// opens Displays in System Settings, Command mirrors the displays, and Control is for the
    /// brightness of Apple's own monitors.
    init?(subtype: Int16, data: Int, flags: NSEvent.ModifierFlags) {
        // As `LevelKeys.pressed`: the key in the high half, 2 up and 3 down, then 0xA pressed or 0xB let go.
        let key = (data & 0xFFFF_0000) >> 16
        let state = (data & 0xFF00) >> 8
        let held = flags.intersection([.command, .control, .option, .shift])
        guard subtype == 8, key == 2 || key == 3, state == 0xA || state == 0xB, held.isEmpty || held == [.shift, .option] else { return nil }
        up = key == 2
        fine = !held.isEmpty
        pressed = state == 0xA
    }
}

/// The line to one monitor for its settings: DDC/CI, two wires of its cable, which IOKit's AV service
/// for that display writes and reads on Apple silicon. Its calls are IOKit's own but in no header.
///
/// A message is its length with the top bit set, what it says, and a checksum: every byte before it,
/// with the addresses it goes to and comes from, exclusive-or'd.
struct MonitorLine: @unchecked Sendable {
    /// The service's, the same for as long as the monitor stays connected.
    let id: UInt64
    private let service: CFTypeRef

    /// The brightness, among the settings a monitor has (VESA's MCCS).
    static let brightness: UInt8 = 0x10
    /// The monitor's address on the wires, and the one Glance writes from.
    private static let chip: UInt32 = 0x37
    private static let source: UInt32 = 0x51
    /// The time a monitor is given to get its answer ready, and between two messages.
    private static let answering: UInt32 = 50_000
    private static let between: UInt32 = 10_000

    /// The question for a setting.
    static func question(_ setting: UInt8) -> [UInt8] { sealed([0x82, 0x01, setting]) }

    /// The message that changes a setting.
    static func change(_ setting: UInt8, to value: Int) -> [UInt8] {
        sealed([0x84, 0x03, setting, UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
    }

    private static func sealed(_ message: [UInt8]) -> [UInt8] { message + [message.reduce(0x6E ^ 0x51, ^)] }

    /// What a monitor answered for a setting: its value and the most it takes; nil when it has no such
    /// setting or the answer came broken.
    static func answer(_ bytes: [UInt8], for setting: UInt8) -> (value: Int, most: Int)? {
        guard bytes.count == 11, bytes[0] == 0x6E, bytes[1] == 0x88, bytes[2] == 0x02, bytes[3] == 0, bytes[4] == setting,
            bytes.dropLast().reduce(0x50, ^) == bytes[10]
        else { return nil }
        let most = Int(bytes[6]) << 8 | Int(bytes[7])
        let value = Int(bytes[8]) << 8 | Int(bytes[9])
        return most > 0 ? (min(value, most), most) : nil
    }

    /// The brightness now. Takes about 60 ms.
    func read() -> (value: Int, most: Int)? {
        guard let calls = Self.calls else { return nil }
        for _ in 0..<3 {
            var question = Self.question(Self.brightness)
            guard calls.write(service, Self.chip, Self.source, &question, UInt32(question.count)) == kIOReturnSuccess else {
                usleep(Self.between)
                continue
            }
            usleep(Self.answering)
            var bytes = [UInt8](repeating: 0, count: 11)
            if calls.read(service, Self.chip, Self.source, &bytes, UInt32(bytes.count)) == kIOReturnSuccess,
                let answer = Self.answer(bytes, for: Self.brightness)
            {
                return answer
            }
            usleep(Self.between)
        }
        return nil
    }

    /// Changes the brightness; whether the message went. Sent twice, as monitors miss one now and then
    /// and don't say.
    func write(_ value: Int) -> Bool {
        guard let calls = Self.calls else { return false }
        var sent = false
        for _ in 0..<2 {
            var change = Self.change(Self.brightness, to: value)
            if calls.write(service, Self.chip, Self.source, &change, UInt32(change.count)) == kIOReturnSuccess { sent = true }
            usleep(Self.between)
        }
        return sent
    }

    // MARK: Which is whose

    /// The part of the Mac that drives a display, in its place in IOKit's registry, such as `dispext0`
    /// in `IOService:/AppleARMPE/arm-io@10F00000/AppleH16GFamilyIO/dispext0@84000000/IOMobileFramebufferShim`.
    static func driver(of place: String) -> String? {
        place.split(separator: "/").first { $0.hasPrefix("dispext") }.map { String($0.prefix { $0 != "@" }) }
    }

    /// Whether a service, by its place in the registry, is for what that part drives:
    /// `.../dispext0:dcpav-service-epic:0/DCPAVServiceProxy`.
    static func serves(_ place: String, driver: String) -> Bool { place.contains("/\(driver):") }

    /// Every monitor's line, by its display.
    static func all() -> [CGDirectDisplayID: MonitorLine] {
        guard let calls else { return [:] }
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        let drivers: [(CGDirectDisplayID, String)] = ids.prefix(Int(count)).compactMap { id in
            guard CGDisplayIsBuiltin(id) == 0, let info = calls.info(id)?.takeRetainedValue() as? [String: Any],
                let place = info["IODisplayLocation"] as? String, let driver = driver(of: place)
            else { return nil }
            return (id, driver)
        }
        guard !drivers.isEmpty else { return [:] }
        var services = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &services) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(services) }
        var lines: [CGDirectDisplayID: MonitorLine] = [:]
        while case let service = IOIteratorNext(services), service != 0 {
            defer { IOObjectRelease(service) }
            var path = [CChar](repeating: 0, count: MemoryLayout<io_string_t>.size)
            var id: UInt64 = 0
            guard IORegistryEntryGetPath(service, kIOServicePlane, &path) == KERN_SUCCESS, IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
                let display = drivers.first(where: { serves(String(cString: path), driver: $0.1) })?.0,
                let line = calls.create(nil, service)?.takeRetainedValue()
            else { continue }
            lines[display] = MonitorLine(id: id, service: line)
        }
        return lines
    }

    private struct Calls {
        typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
        typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
        typealias Info = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
        let create: Create
        let read: Transfer
        let write: Transfer
        let info: Info
    }

    private static let calls: Calls? = {
        guard let ioKit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
            let coreDisplay = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
            let create = dlsym(ioKit, "IOAVServiceCreateWithService"), let read = dlsym(ioKit, "IOAVServiceReadI2C"),
            let write = dlsym(ioKit, "IOAVServiceWriteI2C"), let info = dlsym(coreDisplay, "CoreDisplay_DisplayCreateInfoDictionary")
        else { return nil }
        return Calls(
            create: unsafeBitCast(create, to: Calls.Create.self), read: unsafeBitCast(read, to: Calls.Transfer.self),
            write: unsafeBitCast(write, to: Calls.Transfer.self), info: unsafeBitCast(info, to: Calls.Info.self))
    }()
}

extension NSScreen {
    /// Its display, as Core Graphics numbers it while it's connected.
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}
