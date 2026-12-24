//
//  NotchSwipes.swift
//  Glance
//
//  Created by Gaty on 12/10/2026.
//

import AppKit

/// Three fingers sideways on the open notch turn its page, instead of moving to another desktop.
/// macOS keeps that swipe for itself and gives apps no word of it, so it's caught on its way to the
/// Dock: a tap on the session's events sees the Dock's swipe events go by, and keeps back the ones
/// of a swipe that starts on the open notch. Anywhere else, every swipe goes through untouched.
/// It needs Accessibility, as any tap that holds events back does; without it, Shift and a scroll
/// still turn the page.
///
/// The tap sees every trackpad gesture on the Mac, so it runs on a thread of its own: whatever
/// Glance is doing, no swipe or scroll anywhere waits for it.
///
/// The Dock's swipe events and their fields aren't documented; their numbers are those macOS 26
/// and 27 use, as the open source iss (github.com/joshuarli/iss) found them.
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
    private var progress = 0.0
    /// Whose region the swipe under way began in.
    private var owner: ObjectIdentifier?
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

    /// Where a notch takes swipes while it's open, in AppKit's screen points; nil once it closes.
    /// `take` hears the swipes that begin there, in place of `onSwipe`.
    @MainActor func set(_ zone: CGRect?, for owner: AnyObject, take: ((Motion) -> Void)? = nil) {
        takers[ObjectIdentifier(owner)] = zone == nil ? nil : take
        let height = NSScreen.screens.first?.frame.height ?? 0
        let region = zone.map { CGRect(x: $0.minX, y: height - $0.maxY, width: $0.width, height: $0.height) }
        lock.lock()
        regions[ObjectIdentifier(owner)] = region
        lock.unlock()
    }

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

    private func tell(_ motion: Motion) {
        let owner = owner
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let swipes = NotchSwipes.shared
                (owner.flatMap { swipes.takers[$0] } ?? swipes.onSwipe)?(motion)
            }
        }
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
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
                // Decided once, where the swipe starts: on the open notch, it's the notch's.
                owner = CGEvent(source: nil).flatMap { claimant(of: $0.location) }
                tracking = owner != nil
                progress = 0
                if tracking { tell(.began) }
                // Anywhere else, sideways, it's about to slide the desktops.
                if !tracking, sideways { DispatchQueue.main.async { MainActor.assumeIsolated { NotchSpace.mayStartSwitching(surely: true) } } }
                return tracking ? nil : event
            case Self.changed where tracking:
                let now = event.getDoubleValueField(Self.progressField)
                let moved = now - progress
                progress = now
                // Up has the sign of right.
                let toward = CGFloat(Self.isRight(moved) ? abs(moved) : -abs(moved))
                if moved != 0 { tell(sideways ? .moved(toward) : .movedDown(-toward)) }
                return nil
            case Self.ended where tracking:
                let velocity = event.getDoubleValueField(Self.velocityXField)
                tell(.ended(flick: velocity == 0 || !sideways ? nil : Self.isRight(velocity)))
                tracking = false
                guard Self.isTwentySeven else { return nil }
                // Its end, made still, so the Dock closes the swipe without moving anywhere.
                event.setDoubleValueField(Self.velocityXField, value: 0)
                event.setDoubleValueField(Self.velocityYField, value: 0)
                event.setDoubleValueField(Self.progressField, value: 0)
                return event
            case Self.cancelled where tracking:
                tell(.ended(flick: nil))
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
