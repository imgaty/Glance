//
//  Trackpad.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import IOKit
import IOKit.hidsystem
import os

/// The Mac's trackpads, finger by finger, as macOS's own gestures read them. It takes no permission, where
/// catching swipes on their way to the Dock takes Accessibility, which macOS 27.4 only gives an app added to its
/// list by hand (the user, 2026-12-24: "glance still asks me to add the glance to the thing to allow 3 finger
/// slide").
///
/// MultitouchSupport isn't documented. A finger is as macOS 26 and 27 lay it out, and a trackpad that gives
/// places off its own surface isn't heard.
final class Trackpads: @unchecked Sendable {
    static let shared = Trackpads { NotchSwipes.shared.touched($0, at: $1, on: $2) }

    /// `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "trackpads"'`.
    static let log = Logger(subsystem: "dev.vibe.Glance", category: "trackpads")

    /// Which finger, and where from the trackpad's bottom left corner, in millimeters.
    struct Finger: Equatable, Sendable {
        let id: Int32
        let x: Double, y: Double
    }

    struct Pad: Sendable {
        /// In millimeters.
        let size: CGSize
        let swipes: MacSwipes
    }

    fileprivate typealias Device = UnsafeMutableRawPointer
    fileprivate typealias Heard = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32

    /// The fingers on a trackpad each time it looks, some 125 times a second while there are any, and once more
    /// as the last lifts: on a thread of its own.
    private let heard: @Sendable ([Finger], _ time: Double, Pad) -> Void
    private let pads = OSAllocatedUnfairLock(uncheckedState: [Device: Pad]())
    /// When the held one last looked.
    private let lastLook = OSAllocatedUnfairLock(initialState: 0.0)
    /// Starting and stopping takes some milliseconds, which the pointer isn't kept waiting for.
    private let queue = DispatchQueue(label: "dev.vibe.Glance.trackpads", qos: .userInteractive)
    // These on the queue only.
    private var running: CFArray?
    private var wanted = false
    private var held: Pad?
    /// Counts the glides waited for.
    private var glides = 0
    /// No fingers are held any more, but what they scrolled may still glide.
    private let gliding = OSAllocatedUnfairLock(initialState: false)
    private static let longestGlide = 4.0

    init(heard: @escaping @Sendable ([Finger], _ time: Double, Pad) -> Void) { self.heard = heard }

    /// Listens to every trackpad there is, or to none, once no fingers are held any more.
    func listen(_ on: Bool) {
        queue.async { [self] in
            wanted = on
            settle()
        }
    }

    /// Holds back macOS's own swipes with that many fingers, until they're given back.
    func hold(_ pad: Pad, fingers: Int) {
        queue.async { [self] in
            guard running != nil else { return heard([], lastLook.withLock { $0 }, pad) }
            endGlide()
            pad.swipes.hold(fingers: fingers)
            guard held == nil else { return }
            held = pad
            watch()
        }
    }

    /// Now, or where the fingers scrolled, once that has glided to its end or another lands: macOS stops a scroll, and
    /// its glide, whenever its swipes are turned off or on.
    func giveBack(afterGlide: Bool) {
        queue.async { [self] in
            guard afterGlide, held != nil else { return letGo() }
            endGlide()
            gliding.withLock { $0 = true }
            let glide = glides
            queue.asyncAfter(deadline: .now() + Self.longestGlide) { [self] in if glides == glide { letGo() } }
        }
    }

    /// Another finger, as what the last ones scrolled may still glide.
    private func landed() {
        queue.async { [self] in if gliding.withLock({ $0 }) { letGo() } }
    }

    private func endGlide() {
        glides += 1
        gliding.withLock { $0 = false }
    }

    /// Before Glance quits, macOS has its swipes again.
    func quit() {
        queue.sync {
            wanted = false
            letGo()
        }
    }

    private func letGo() {
        endGlide()
        held?.swipes.giveBack()
        held = nil
        settle()
    }

    private func settle() {
        if wanted, running == nil { start() } else if !wanted, held == nil, running != nil { stop() }
    }

    /// Switched off or asleep with fingers on it, a trackpad looks no more: there are none on it then.
    private func watch() {
        let look = lastLook.withLock { $0 }
        queue.asyncAfter(deadline: .now() + 1) { [self] in
            guard let held else { return }
            if lastLook.withLock({ $0 }) != look { return watch() }
            heard([], look + 1, held)
        }
    }

    private func start() {
        guard let calls = Calls.shared, let list = calls.list()?.takeRetainedValue() else { return }
        let swipes = MacSwipes.all()
        for device in Self.devices(in: list) {
            var width: Int32 = 0, height: Int32 = 0, id: UInt64 = 0
            // A Magic Mouse is one of these too, with no such swipes.
            guard IORegistryEntryGetRegistryEntryID(calls.service(device), &id) == KERN_SUCCESS, let its = swipes[id],
                calls.surface(device, &width, &height) == 0, width > 0, height > 0
            else { continue }
            pads.withLockUnchecked { $0[device] = Pad(size: CGSize(width: Double(width) / 100, height: Double(height) / 100), swipes: its) }
            calls.register(device, trackpadHeard)
            _ = calls.start(device, 0)
        }
        running = list
        Self.log.debug("listens to \(self.pads.withLockUnchecked { $0.count }, privacy: .public)")
    }

    private func stop() {
        guard let calls = Calls.shared, let list = running else { return }
        for device in Self.devices(in: list) where pads.withLockUnchecked({ $0.removeValue(forKey: device) }) != nil {
            calls.unregister(device, trackpadHeard)
            _ = calls.stop(device)
        }
        running = nil
        // Its thread may still be on its way out.
        queue.asyncAfter(deadline: .now() + 5) { withExtendedLifetime(list) {} }
    }

    private static func devices(in list: CFArray) -> [Device] {
        (0..<CFArrayGetCount(list)).compactMap { CFArrayGetValueAtIndex(list, $0).map(UnsafeMutableRawPointer.init(mutating:)) }
    }

    fileprivate func hear(_ device: Device, _ touches: UnsafeRawPointer?, _ count: Int, at time: Double) {
        guard let pad = pads.withLockUnchecked({ $0[device] }), let fingers = Self.fingers(in: touches, count: count, on: pad.size) else { return }
        lastLook.withLock { $0 = time }
        if !fingers.isEmpty, gliding.withLock({ $0 }) { landed() }
        heard(fingers, time, pad)
    }

    /// Those that touch it, rather than hover or have just left; nil if they aren't where fingers can be.
    static func fingers(in touches: UnsafeRawPointer?, count: Int, on size: CGSize) -> [Finger]? {
        guard let touches else { return [] }
        var fingers: [Finger] = []
        for index in 0..<count {
            let touch = touches + index * Layout.stride
            guard Layout.touching.contains(touch.load(fromByteOffset: Layout.state, as: Int32.self)) else { continue }
            let x = Double(touch.load(fromByteOffset: Layout.x, as: Float.self)), y = Double(touch.load(fromByteOffset: Layout.y, as: Float.self))
            guard (-0.1...1.1).contains(x), (-0.1...1.1).contains(y) else { return nil }
            fingers.append(Finger(id: touch.load(fromByteOffset: Layout.id, as: Int32.self), x: x * size.width, y: y * size.height))
        }
        return fingers
    }

    /// A finger in what a trackpad gives: its number, whether it touches, and how far across and up it is, from
    /// 0 to 1.
    enum Layout {
        static let stride = 96, id = 16, state = 20, x = 32, y = 36
        /// Coming down, and on it.
        static let touching: ClosedRange<Int32> = 3...4
    }

    /// MultitouchSupport's, which AppKit has loaded already.
    private struct Calls {
        let list: @convention(c) () -> Unmanaged<CFArray>?
        let start: @convention(c) (Device, Int32) -> Int32
        let stop: @convention(c) (Device) -> Int32
        let register: @convention(c) (Device, Heard) -> Void
        let unregister: @convention(c) (Device, Heard) -> Void
        let service: @convention(c) (Device) -> io_service_t
        let surface: @convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32

        static let shared: Calls? = {
            guard let framework = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY) else { return nil }
            func find<T>(_ name: String, as type: T.Type) -> T? { dlsym(framework, name).map { unsafeBitCast($0, to: type) } }
            guard let list = find("MTDeviceCreateList", as: (@convention(c) () -> Unmanaged<CFArray>?).self),
                let start = find("MTDeviceStart", as: (@convention(c) (Device, Int32) -> Int32).self),
                let stop = find("MTDeviceStop", as: (@convention(c) (Device) -> Int32).self),
                let register = find("MTRegisterContactFrameCallback", as: (@convention(c) (Device, Heard) -> Void).self),
                let unregister = find("MTUnregisterContactFrameCallback", as: (@convention(c) (Device, Heard) -> Void).self),
                let service = find("MTDeviceGetService", as: (@convention(c) (Device) -> io_service_t).self),
                let surface = find(
                    "MTDeviceGetSensorSurfaceDimensions",
                    as: (@convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self)
            else { return nil }
            return Calls(list: list, start: start, stop: stop, register: register, unregister: unregister, service: service, surface: surface)
        }()
    }
}

/// Called on a trackpad's own thread.
private func trackpadHeard(device: UnsafeMutableRawPointer?, touches: UnsafeRawPointer?, count: Int32, time: Double, frame: Int32) -> Int32 {
    if let device { Trackpads.shared.hear(device, touches, Int(count), at: time) }
    return 0
}

/// macOS's own swipes with three fingers or more on one trackpad, between desktops and to Mission Control, held
/// back for as long as the notch has the fingers. They're turned off as Trackpad settings turns them off: macOS's
/// gestures are told, through the trackpad's own input service, and go by it at once, in 5 ms, for the fingers
/// already down too. Any app may; only the kind of client it takes isn't documented. What's chosen in settings is
/// kept apart from it, and never touched.
final class MacSwipes: @unchecked Sendable {
    static let three = ["TrackpadThreeFingerHorizSwipeGesture", "TrackpadThreeFingerVertSwipeGesture"]
    static let four = ["TrackpadFourFingerHorizSwipeGesture", "TrackpadFourFingerVertSwipeGesture"]
    private static let drag = "TrackpadThreeFingerDrag"

    /// How many it takes to swipe: where three fingers drag, as Accessibility settings offers, a fourth.
    let least: Int
    /// The service answers nothing once this is gone.
    private let client: IOHIDEventSystemClient
    private let service: IOHIDServiceClient
    /// Those turned off, as they were.
    private var held: [String: Int] = [:]

    private init(client: IOHIDEventSystemClient, service: IOHIDServiceClient) {
        (self.client, self.service) = (client, service)
        least = Self.read(Self.drag, of: service) ?? 0 == 0 ? 3 : 4
    }

    /// Every trackpad's, by its number in the registry.
    static func all() -> [UInt64: MacSwipes] {
        guard let client = make?(kCFAllocatorDefault, passive, nil)?.takeRetainedValue() else { return [:] }
        match?(client, ["DeviceUsagePage": kHIDPage_Digitizer, "DeviceUsage": trackpad] as CFDictionary)
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        return services.reduce(into: [:]) { all, service in
            guard read(three[0], of: service) != nil, let id = IOHIDServiceClientGetRegistryID(service) as? UInt64 else { return }
            all[id] = MacSwipes(client: client, service: service)
        }
    }

    func hold(fingers: Int) {
        for key in fingers > 3 ? Self.three + Self.four : Self.three where held[key] == nil {
            guard let on = Self.read(key, of: service), on != 0, set(key, to: 0) else { continue }
            held[key] = on
        }
        Trackpads.log.notice("holds back \(self.held.count, privacy: .public) of macOS's swipes")
    }

    func giveBack() {
        guard !held.isEmpty else { return }
        for (key, on) in held { set(key, to: on) }
        held = [:]
        Trackpads.log.notice("macOS has its swipes again")
    }

    /// Back on, should Glance have been stopped with fingers on the notch.
    static func putBack() {
        for (id, swipes) in all() {
            let entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id))
            guard entry != 0 else { continue }
            defer { IOObjectRelease(entry) }
            let kept = IORegistryEntryCreateCFProperty(entry, "MultitouchPreferences" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
            for (key, on) in lost(now: { read($0, of: swipes.service) }, kept: { kept?[$0] as? Int }) { swipes.set(key, to: on) }
        }
    }

    /// Those that are off, but on where macOS keeps what's chosen in settings, and what they are there.
    static func lost(now: (String) -> Int?, kept: (String) -> Int?) -> [String: Int] {
        (three + four).reduce(into: [:]) { lost, key in
            if now(key) == 0, let on = kept(key), on != 0 { lost[key] = on }
        }
    }

    @discardableResult
    private func set(_ key: String, to value: Int) -> Bool { IOHIDServiceClientSetProperty(service, key as CFString, value as CFNumber) }

    private static func read(_ key: String, of service: IOHIDServiceClient) -> Int? {
        IOHIDServiceClientCopyProperty(service, key as CFString) as? Int
    }

    private typealias Make = @convention(c) (CFAllocator?, Int32, CFDictionary?) -> Unmanaged<IOHIDEventSystemClient>?
    private typealias Match = @convention(c) (IOHIDEventSystemClient, CFDictionary?) -> Void
    private static let anywhere = UnsafeMutableRawPointer(bitPattern: -2)
    private static let make = dlsym(anywhere, "IOHIDEventSystemClientCreateWithType").map { unsafeBitCast($0, to: Make.self) }
    private static let match = dlsym(anywhere, "IOHIDEventSystemClientSetMatching").map { unsafeBitCast($0, to: Match.self) }
    /// The kind that hears no events, as Trackpad settings has it.
    private static let passive: Int32 = 2
    /// What a trackpad is, among what reads fingers.
    private static let trackpad = 12
}

/// Three fingers or more going one way together, followed as macOS follows its own swipes with them: how far they
/// go before it starts, how much more a fast one counts, how long a whole one is, when one let go is a flick and how
/// long a finger lands, lifts and rests are its own, read from the gesture code of macOS 27.4.
struct FingerSwipe {
    /// In millimeters, and millimeters a second.
    static let starts = 2.0, whole = 65.0, fast = 15.0
    static let power = 0.2
    /// How long one let go is taken to go on for.
    static let glides = 0.5
    /// In seconds: how far apart fingers land together, how long one can be gone without having lifted, and how long
    /// all of them are still for to have rested.
    static let landing = 0.09, lost = 0.045, rest = 0.25
    /// Fingertips next to each other are never further apart up and down than this; a thumb resting under them is.
    static let reach = 30.0

    /// What the fingers do, told once they've gone far enough since the last of them landed, for as long as they neither
    /// lift nor rest: swipe together, or something of macOS's, as two that scroll beside one that rests.
    enum Kind { case unknown, swipe, scroll }

    /// How many fingers it takes.
    let least: Int
    private(set) var kind = Kind.unknown
    /// One is under way: let go, what's left of its fingers makes no other until they've lifted or rested.
    private var isOn = false
    private var sideways = true
    private var last: [Int32: Trackpads.Finger] = [:]
    private var time = 0.0
    /// When the last of them landed, or it started; when they last went on; and when there were last enough of them.
    private var began = 0.0, wentOn = 0.0, wereEnough = 0.0
    /// How far they've gone before it starts, together and each, and since they last went on.
    private var gone = CGVector.zero, each: [Int32: CGVector] = [:], crept = CGVector.zero
    /// How far this one has come, of a whole swipe, and how fast it's going, in those a second.
    private var progress = 0.0, speed = 0.0

    init(least: Int = 3) { self.least = least }

    /// The fingertips that go together: those near the one furthest up.
    static func together(_ fingers: [Trackpads.Finger]) -> [Trackpads.Finger] {
        let top = fingers.map(\.y).max() ?? 0
        return fingers.filter { top - $0.y < reach }
    }

    /// What the fingers did since the last look.
    mutating func read(_ all: [Trackpads.Finger], at now: Double) -> [NotchSwipes.Motion] {
        let fingers = Self.together(all), since = now - time, before = last
        (last, time) = (Dictionary(fingers.map { ($0.id, $0) }) { $1 }, now)
        if fingers.count >= least { wereEnough = now }
        if isOn, fingers.count < 2 || now - wereEnough > Self.lost {
            isOn = false
            return [.ended(flick: flick)]
        }
        guard fingers.count > 1 else { return [] }
        let lands = kind == .unknown && fingers.contains { before[$0.id] == nil }
        if before.count < 2 || !isOn && (lands || now - wentOn > Self.rest) { startOver(at: now) }
        let steps = fingers.compactMap { finger in before[finger.id].map { (finger.id, CGVector(dx: finger.x - $0.x, dy: finger.y - $0.y)) } }
        guard steps.count > 1, since > 0, since < 0.2 else { return [] }
        let step = CGVector(dx: steps.map(\.1.dx).reduce(0, +) / Double(steps.count), dy: steps.map(\.1.dy).reduce(0, +) / Double(steps.count))
        crept = CGVector(dx: crept.dx + step.dx, dy: crept.dy + step.dy)
        if hypot(crept.dx, crept.dy) > Self.starts / 4 { (wentOn, crept) = (now, .zero) }
        let quick = hypot(step.dx, step.dy) / since, counts = quick > Self.fast ? pow(quick / Self.fast, Self.power) : 1
        let way = CGVector(dx: step.dx * counts, dy: step.dy * counts)
        if isOn { return steps.count < least ? [] : follow(way, in: since) }
        guard kind == .unknown else { return [] }
        gone = CGVector(dx: gone.dx + way.dx, dy: gone.dy + way.dy)
        for (id, step) in steps { each[id, default: .zero] = CGVector(dx: each[id, default: .zero].dx + step.dx, dy: each[id, default: .zero].dy + step.dy) }
        guard max(abs(gone.dx), abs(gone.dy)) > Self.starts else { return [] }
        sideways = abs(gone.dx) >= abs(gone.dy)
        // A pinch, or two that scroll beside one that rests or drifts, isn't a swipe.
        let along = each.values.map { sideways ? $0.dx * (gone.dx < 0 ? -1 : 1) : $0.dy * (gone.dy < 0 ? -1 : 1) }
        let mean = along.reduce(0, +) / Double(along.count)
        guard steps.count >= least, along.filter({ $0 > max(Self.starts / 2, mean) / 2 }).count >= least else {
            // The last of them to land may only just have set off.
            if mean > Self.starts * 2, now - began > Self.landing { kind = .scroll }
            return []
        }
        (isOn, kind, began) = (true, .swipe, now)
        return [.began] + follow(way, in: since)
    }

    private mutating func startOver(at now: Double) {
        (kind, began, wentOn, gone, each, crept, progress, speed) = (.unknown, now, now, .zero, [:], .zero, 0, 0)
    }

    /// Of two that scroll, whether they go on to as another finger lands. macOS has them, unless it landed along with
    /// them or they've rested since.
    mutating func goesOn(with fingers: [Trackpads.Finger], at now: Double) -> Bool {
        _ = read(fingers, at: now)
        return isOn && now - began > Self.landing && now - wentOn < Self.rest
    }

    /// Toward the page on the right is the fingers going left, as macOS has it; down is down.
    private mutating func follow(_ moved: CGVector, in since: Double) -> [NotchSwipes.Motion] {
        let share = -(sideways ? moved.dx : moved.dy) / Self.whole
        progress += share
        speed += (share / since - speed) * min(since / 0.03, 1)
        return share == 0 ? [] : [sideways ? .moved(share) : .movedDown(share)]
    }

    /// Whether it was going fast enough to go the rest of the way, and which: only sideways ones say.
    private var flick: Bool? {
        guard sideways else { return nil }
        let ends = progress + speed * Self.glides * (progress * speed < 0 ? 0.25 : 1)
        return abs(ends) > 0.5 && ends * progress > 0 ? ends > 0 : nil
    }
}
