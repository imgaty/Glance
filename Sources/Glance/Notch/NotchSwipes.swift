//
//  NotchSwipes.swift
//  Glance
//
//  Created by Gaty on 12/10/2026.
//

import AppKit
import os

/// Three fingers sideways on the open notch turn its page, instead of moving to another desktop.
/// macOS keeps that swipe for itself and gives apps no word of it, so while the pointer is on a notch
/// the fingers are read from the trackpad itself, and macOS's own swipes are held back from when three
/// of them land there until they've all lifted (see `Trackpads`). It takes no permission.
///
/// Where Accessibility is allowed, there's a second way: a tap on the session's events sees the Dock's
/// swipe events go by, and keeps back the ones of a swipe that starts on the open notch. The notch goes
/// by those where its fingers can't be read, or macOS's swipes not be held back. Neither way is
/// documented, so after an update of macOS each stands in for the other. Anywhere else, every swipe goes
/// through untouched. The tap sees every trackpad gesture on the Mac, so it runs on a thread of its own:
/// whatever Glance is doing, no swipe or scroll anywhere waits for it.
///
/// The Dock's swipe events and their fields have the numbers macOS 26 and 27 use, as the open source iss
/// (github.com/joshuarli/iss) found them.
final class NotchSwipes: @unchecked Sendable {
    static let shared = NotchSwipes()

    /// A swipe on the notch as it goes, as a pull down on the notch is followed.
    enum Motion: Equatable, Sendable {
        case began
        /// How far since last told, as a share of a whole swipe, toward the page on the right.
        case moved(CGFloat)
        /// The same, down.
        case movedDown(CGFloat)
        /// Let go, flicked toward the page on the right, or the left, or not at all.
        case ended(flick: Bool?)
    }

    @MainActor var onSwipe: ((Motion) -> Void)?

    private let lock = NSLock()
    /// Where each open notch takes swipes, in the session's points (from the top left of the main
    /// display), set by the notches as they open and close.
    private var regions: [ObjectIdentifier: CGRect] = [:]
    private var thread: Thread?
    private var tap: CFMachPort?
    private var loop: CFRunLoop?
    /// On the tap's thread only: a swipe on the notch is under way, and how far it had come when
    /// last told.
    private var tracking = false
    /// It's the tap that tells of it, as the notch hasn't its fingers.
    private var tells = false
    private var progress = 0.0
    /// Whose region the swipe under way began in.
    private var owner: ObjectIdentifier?

    /// The fingers the notch has on a trackpad, from three of them landing with the pointer on it until
    /// they've all lifted. Two that scroll already go on to, as anywhere else, when a third touches.
    private struct Hand {
        let swipes: MacSwipes
        let owner: ObjectIdentifier
        var fingers = 0
        var swipe: FingerSwipe
        /// macOS goes on taking them, so the notch leaves them to it, until they've all lifted.
        var isLost = false
        /// How often the trackpad looked while there were enough of them.
        var looks = 0
    }

    /// Each trackpad tells on a thread of its own: one hand at a time.
    private let hand = OSAllocatedUnfairLock<Hand?>(uncheckedState: nil)
    /// Two fingers going together on each trackpad.
    private let pairs = OSAllocatedUnfairLock<[ObjectIdentifier: FingerSwipe]>(uncheckedState: [:])
    /// The pointer is on a notch, so the trackpads are read.
    @MainActor private var reads = false
    /// The scroll under way is of three fingers the notch has, or glides on from them.
    @MainActor private var scrollsAlong = false
    /// How often AppKit gave a notch's window three fingers or more since the last hand. It documents doing so, where reading
    /// them off the trackpad isn't documented, but not whether it does with another app in front, as there is beside the
    /// notch, nor with fingers macOS swipes with. The log has it beside the trackpad's own looks, to tell whether it's enough.
    @MainActor private var given = 0
    /// Who takes swipes on their own region themselves, rather than the notches.
    @MainActor private var takers: [ObjectIdentifier: (Motion) -> Void] = [:]

    private static let typeField = CGEventField(rawValue: 55)!
    private static let hidTypeField = CGEventField(rawValue: 110)!
    private static let motionField = CGEventField(rawValue: 123)!
    private static let progressField = CGEventField(rawValue: 124)!
    private static let velocityXField = CGEventField(rawValue: 129)!
    private static let velocityYField = CGEventField(rawValue: 130)!
    private static let phaseField = CGEventField(rawValue: 132)!
    private static let gestureType: Int64 = 29
    private static let dockType: Int64 = 30
    private static let dockSwipe: Int64 = 23
    private static let horizontal: Int64 = 1, vertical: Int64 = 2
    private static let began: Int64 = 1, changed: Int64 = 2, ended: Int64 = 4, cancelled: Int64 = 8
    /// macOS 27 reports a swipe's direction the other way round from 26, and wants the Dock to see
    /// the end of every swipe.
    private static let isTwentySeven = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27

    /// Glance itself, and not its tests: with theirs, the sound, brightness and playback keys, and swipes, would
    /// wait for as long as a test is busy, and macOS 27.4 lists each program that hears them.
    static let isGlance = Bundle.main.bundleIdentifier == "dev.vibe.Glance"

    /// Taps once Accessibility is allowed; asked again as soon as it is (see `AccessibilityAccess`),
    /// and each time the notch opens. Taken away and allowed again, the old tap stays off, so a new
    /// one takes its place.
    @MainActor func start() {
        guard Self.isGlance, AXIsProcessTrusted() else { return }
        lock.lock()
        defer { lock.unlock() }
        if let tap, !CGEvent.tapIsEnabled(tap: tap) {
            CFMachPortInvalidate(tap)
            if let loop { CFRunLoopStop(loop) }
            (self.tap, loop, thread) = (nil, nil, nil)
        }
        guard thread == nil else { return }
        let thread = Thread { [self] in run() }
        thread.name = "Glance notch swipes"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
    }

    /// Whether the trackpads are read: for a notch the pointer is on, and all through the welcome tour.
    @MainActor private func listen(_ on: Bool) {
        let on = on || following != nil
        guard Self.isGlance, on != reads else { return }
        reads = on
        Trackpads.shared.listen(on)
    }

    /// Hears when three fingers or more are down for macOS's own swipes, and when they've all lifted.
    @MainActor func follow(_ told: (@MainActor (Bool) -> Void)?) {
        following = told
        listen(false)
    }

    @MainActor private var following: ((Bool) -> Void)?
    /// They're down for macOS.
    private let theirs = OSAllocatedUnfairLock(initialState: false)

    /// Where a notch takes swipes while it's open, in AppKit's screen points; nil once it closes.
    /// `take` hears the swipes that begin there, in place of `onSwipe`.
    @MainActor func set(_ zone: CGRect?, for owner: AnyObject, take: ((Motion) -> Void)? = nil) {
        takers[ObjectIdentifier(owner)] = zone == nil ? nil : take
        let height = NSScreen.screens.first?.frame.height ?? 0
        let region = zone.map { CGRect(x: $0.minX, y: height - $0.maxY, width: $0.width, height: $0.height) }
        let pointer = NSEvent.mouseLocation
        lock.lock()
        regions[ObjectIdentifier(owner)] = region
        let on = regions.values.contains { $0.contains(CGPoint(x: pointer.x, y: height - pointer.y)) }
        lock.unlock()
        listen(on)
    }

    // MARK: The trackpads

    /// Before Glance quits, and as it opens, should it have been stopped halfway: macOS has its swipes.
    @MainActor func watch() {
        guard Self.isGlance else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            MacSwipes.putBack()
            Trackpads.check()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            Trackpads.shared.quit()
        }
    }

    /// The fingers on a trackpad, on its own thread. A hand is the notch's by where the pointer is as the
    /// third finger lands, once and for all of it.
    func touched(_ fingers: [Trackpads.Finger], at time: Double, on pad: Trackpads.Pad) {
        let least = pad.swipes.least
        let scrolls = pairs.withLockUnchecked { $0[ObjectIdentifier(pad.swipes), default: FingerSwipe(least: 2)].goesOn(with: fingers, at: time) }
        hand.withLockUnchecked { hand in
            if hand == nil, !scrolls, FingerSwipe.together(fingers).count >= least, let owner = CGEvent(source: nil).flatMap({ claimant(of: $0.location) }) {
                hand = Hand(swipes: pad.swipes, owner: owner, swipe: FingerSwipe(least: least))
            }
            guard var now = hand, now.swipes === pad.swipes else { return }
            if fingers.count > now.fingers, now.fingers < 4 {
                now.fingers = fingers.count
                Trackpads.shared.hold(pad, fingers: now.fingers)
            }
            if FingerSwipe.together(fingers).count >= least { now.looks += 1 }
            if !now.isLost { for motion in now.swipe.read(fingers, at: time) { tell(motion, to: now.owner) } }
            hand = fingers.isEmpty ? nil : now
            guard fingers.isEmpty else { return }
            Trackpads.shared.giveBack(afterGlide: now.swipe.kind != .swipe)
            DispatchQueue.main.async { [self, looks = now.looks] in MainActor.assumeIsolated { compare(looks) } }
        }
        let isNotchs = hand.withLockUnchecked { $0.map { !$0.isLost } ?? false }
        if leftAlone(fingers, least: least, isNotchs: isNotchs) {
            let top = fingers.map(\.y).max() ?? 0, apart = Int(fingers.map { top - $0.y }.max() ?? 0), together = FingerSwipe.together(fingers).count
            Trackpads.log.notice(
                "\(fingers.count, privacy: .public) fingers on a notch left to macOS: \(together, privacy: .public) together, \(apart, privacy: .public) mm up and down, two scrolling \(scrolls, privacy: .public)")
        }
        let change: Bool? = theirs.withLock { down in
            let now = !fingers.isEmpty && !isNotchs && (down || FingerSwipe.together(fingers).count >= least)
            defer { down = now }
            return down == now ? nil : now
        }
        guard let change else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { NotchSwipes.shared.following?(change) } }
    }

    /// Whether they're enough, on a notch, and still macOS's: once for as long as any touch.
    private func leftAlone(_ fingers: [Trackpads.Finger], least: Int, isNotchs: Bool) -> Bool {
        isToldOf.withLock { told in
            guard !fingers.isEmpty else {
                told = false
                return false
            }
            guard !told, !isNotchs, fingers.count >= least, CGEvent(source: nil).flatMap({ claimant(of: $0.location) }) != nil else { return false }
            told = true
            return true
        }
    }
    private let isToldOf = OSAllocatedUnfairLock(initialState: false)

    /// A gesture on a notch's window, with the fingers that make it.
    @MainActor func given(_ gesture: NSEvent) {
        if gesture.touches(matching: .touching, in: nil).count > 2 { given += 1 }
    }

    @MainActor private func compare(_ looks: Int) {
        Trackpads.log.notice("the trackpad gave \(looks, privacy: .public) looks at them, AppKit \(self.given, privacy: .public)")
        given = 0
    }

    /// macOS's own swipes stay on for the fingers a hand has: a page would turn as the desktops slide.
    func lost(_ pad: Trackpads.Pad) {
        hand.withLockUnchecked { hand in
            guard var now = hand, now.swipes === pad.swipes, !now.isLost else { return }
            if !now.swipe.read([], at: .infinity).isEmpty { tell(.ended(flick: nil), to: now.owner) }
            now.isLost = true
            hand = now
        }
    }

    /// With its swipes held back, macOS has three fingers scroll what's under them. The notch goes by the
    /// fingers themselves, so that scroll is none of its own, nor what it glides on for, until it turns out
    /// that two of them scroll beside one that rests. With `onceSure`, it's its own until they swipe.
    @MainActor func isTheirs(_ scroll: NSEvent, onceSure: Bool = false) -> Bool {
        guard scroll.momentumPhase.isEmpty else { return scrollsAlong }
        switch hand.withLockUnchecked({ $0?.swipe.kind }) {
        case .swipe: scrollsAlong = true
        case .unknown: scrollsAlong = !onceSure
        case .scroll: scrollsAlong = false
        case nil: if scroll.phase == .began || scroll.phase == .mayBegin || scroll.phase.isEmpty { scrollsAlong = false }
        }
        return scrollsAlong
    }

    // MARK: The tap

    private func run() {
        let mask = CGEventMask(1 << Self.gestureType) | CGEventMask(1 << Self.dockType)
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                callback: notchSwipesCallback, userInfo: nil)
        else {
            // Not allowed after all: asked again next time.
            lock.lock()
            thread = nil
            lock.unlock()
            return
        }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        // Kept once it's on, so `start` never takes a new one for one turned off.
        lock.lock()
        self.tap = tap
        loop = CFRunLoopGetCurrent()
        lock.unlock()
        CFRunLoopRun()
    }

    private func claimant(of point: CGPoint) -> ObjectIdentifier? {
        lock.lock()
        defer { lock.unlock() }
        return regions.first { $0.value.contains(point) }?.key
    }

    /// Whether a swipe goes toward the desktop, or page, on the right.
    private static func isRight(_ value: Double) -> Bool {
        isTwentySeven ? value < 0 : value > 0
    }

    private func tell(_ motion: Motion, to owner: ObjectIdentifier?) {
        DispatchQueue.main.async { [self] in MainActor.assumeIsolated { (owner.flatMap { takers[$0] } ?? onSwipe)?(motion) } }
    }

    func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        // Turned off for being slow, or by the system: back on, unless Accessibility was taken away.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            tracking = false
            lock.lock()
            let tap = tap
            lock.unlock()
            if let tap, AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) }
            return event
        }
        let kind = event.getIntegerValueField(Self.typeField)
        if kind == Self.dockType, event.getIntegerValueField(Self.hidTypeField) == Self.dockSwipe,
            case let motion = event.getIntegerValueField(Self.motionField), motion == Self.horizontal || motion == Self.vertical
        {
            let sideways = motion == Self.horizontal
            switch event.getIntegerValueField(Self.phaseField) {
            case Self.began:
                // Decided once, where the swipe starts: on the open notch, it's the notch's. Its fingers tell of it
                // themselves, unless macOS goes on taking them; one it began before it was held back is only kept
                // from the Dock.
                owner = CGEvent(source: nil).flatMap { claimant(of: $0.location) }
                tracking = owner != nil
                tells = tracking && hand.withLockUnchecked { $0?.isLost ?? true }
                progress = 0
                if tells { tell(.began, to: owner) }
                // Anywhere else, sideways, it's about to slide the desktops.
                if !tracking, sideways { DispatchQueue.main.async { MainActor.assumeIsolated { NotchSpace.mayStartSwitching(surely: true) } } }
                return tracking ? nil : event
            case Self.changed where tracking:
                let now = event.getDoubleValueField(Self.progressField)
                let moved = now - progress
                progress = now
                // Up has the sign of right.
                let toward = CGFloat(Self.isRight(moved) ? abs(moved) : -abs(moved))
                if tells, moved != 0 { tell(sideways ? .moved(toward) : .movedDown(-toward), to: owner) }
                return nil
            case Self.ended where tracking:
                let velocity = event.getDoubleValueField(Self.velocityXField)
                if tells { tell(.ended(flick: velocity == 0 || !sideways ? nil : Self.isRight(velocity)), to: owner) }
                tracking = false
                guard Self.isTwentySeven else { return nil }
                // Its end, made still, so the Dock closes the swipe without moving anywhere.
                event.setDoubleValueField(Self.velocityXField, value: 0)
                event.setDoubleValueField(Self.velocityYField, value: 0)
                event.setDoubleValueField(Self.progressField, value: 0)
                return event
            case Self.cancelled where tracking:
                if tells { tell(.ended(flick: nil), to: owner) }
                tracking = false
                return nil
            default:
                return tracking ? nil : event
            }
        }
        // The gesture events that go along with a swipe on the notch.
        if kind == Self.gestureType, tracking { return nil }
        return event
    }
}

/// Called on the tap's own thread.
private func notchSwipesCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    NotchSwipes.shared.handle(type, event).map { Unmanaged.passUnretained($0) }
}
