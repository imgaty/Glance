//
//  MenuBarBanners.swift
//  Glance
//
//  Created by Gaty on 30/10/2026.
//

import AppKit
import ApplicationServices
import os

/// macOS's banners under the menu bar, for AirPods, other accessories, a low battery and Focus, which
/// Control Center shows in windows of the menu bar's own app and no setting turns off. They're taken
/// off the screen the moment they're made, where the notch says the same, through Accessibility;
/// without it, or for a device the notch doesn't show, they show as before. On macOS 27.3 the menu bar
/// puts them back, so `BannerCover` covers them too. Those for the sound and the brightness are
/// taken and covered as the notch shows them (see `LevelActivity`); listening modes have nothing in
/// the notch. The menu bar tells of the window as it's made, on a
/// thread of its own here: its first frames are a matter of milliseconds, and the main thread may be
/// drawing.
final class MenuBarBanners: @unchecked Sendable {
    static let shared = MenuBarBanners()

    /// The menu bar's own app.
    private static let menuBarAgent = "com.apple.MenuBarAgent"
    /// Each banner seen, what it said and whether it was kept away:
    /// `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "banners"'`.
    private static let log = Logger(subsystem: "dev.vibe.Glance", category: "banners")
    /// What the notch does with a banner, by the name Accessibility knows it by.
    enum Banner: Equatable {
        /// AirPods or another accessory connecting, running low, or offering the sound back from
        /// another device: it depends what it says, and on the device.
        case device
        case lowBattery
        /// A Focus turning on or off, which the notch says too (see `FocusWatch`).
        case focus
        /// The sound, the display's brightness or the keyboard's, changed by their keys.
        case level

        /// The sound's banner and the brightness's, by their identifiers in macOS 27.3.
        static let levels: Set<String> = ["volume-system-banner", "display-brightness-system-banner", "keyboard-brightness-system-banner"]

        init?(identifier: String?) {
            guard let identifier else { return nil }
            if identifier == "smart-routing-system-banner" || identifier.hasPrefix("accessory-system-banner-") {
                self = .device
            } else if identifier == "low-battery-system-banner" {
                self = .lowBattery
            } else if identifier == FocusBannerSnapshot.identifier {
                self = .focus
            } else if Self.levels.contains(identifier) {
                self = .level
            } else {
                return nil
            }
        }
    }

    /// Whether the notch says what a banner does, so macOS's is kept out of sight: with the notch on
    /// and its live activity on, or hidden, when nothing says it. At the bench, devices, a low battery and Focus are off, but what's
    /// tried isn't to be talked over, so their banners stay out of sight too (the user, 2026-12-14,
    /// of a Focus banner seen while trying a live activity: "it should have been hidden").
    static func hides(
        _ banner: Banner, defaults: UserDefaults = .standard, atBench: Bool = ActivityBench.scene != nil, inSight: Bool = LevelWatch.inSight.withLock { $0 }
    ) -> Bool {
        guard defaults.bool(forKey: Preferences.notchEnabled) else { return false }
        switch banner {
        case .device: return LiveActivityPlace.silences(Preferences.activityDevices, in: defaults) || atBench
        case .lowBattery: return LiveActivityPlace.silences(Preferences.activityLowBattery, in: defaults) || atBench
        case .focus: return LiveActivityPlace.silences(Preferences.activityFocus, in: defaults) || atBench
        case .level: return LevelWatch.silences(defaults: defaults, atBench: atBench, inSight: inSight)
        }
    }

    /// Past any arrangement of displays.
    private static let away = CGPoint(x: -20000, y: -20000)

    private let lock = NSLock()
    private var shown: (@MainActor @Sendable (_ taken: [String]?) -> Void)?
    /// macOS has just said the battery's low, in a banner.
    private var saidLowBattery: (@MainActor @Sendable () -> Void)?

    // The thread's own, from here on.
    private var app: AXUIElement?
    private var agent: pid_t = 0
    private var observer: AXObserver?
    /// The last one seen: each is told of more than once as it's made.
    private var last: AXUIElement?

    private lazy var runLoop: CFRunLoop = {
        let ready = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var loop: CFRunLoop?
        let thread = Thread {
            loop = CFRunLoopGetCurrent()
            // Something to wait for, or it ends at once.
            RunLoop.current.add(Port(), forMode: .default)
            ready.signal()
            RunLoop.current.run()
        }
        thread.name = "Menu bar banners"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return loop!
    }()

    /// Starts following the menu bar. `shown` is called for each banner, with its words when it's
    /// taken away for the notch to say instead, and nil when it's left.
    func watch(shown: @escaping @MainActor @Sendable (_ taken: [String]?) -> Void) {
        lock.withLock { self.shown = shown }
        followRestarts()
        follow()
    }

    private var followsRestarts = false

    /// The menu bar's app started again, by launchd after it quit, say: its banners come from the new
    /// one, which is followed at once, rather than when headphones next connect.
    private func followRestarts() {
        let first = lock.withLock {
            defer { followsRestarts = true }
            return !followsRestarts
        }
        guard first else { return }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil) {
            note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.menuBarAgent else { return }
            MenuBarBanners.shared.follow()
        }
    }

    /// Told when macOS says the battery's low, for the notch to say so if it hasn't.
    func watchLowBattery(_ said: @escaping @MainActor @Sendable () -> Void) {
        lock.withLock { saidLowBattery = said }
        follow()
    }

    /// With Accessibility allowed since, or the menu bar started again, it's followed anew.
    func follow() {
        guard AXIsProcessTrusted(),
            let agent = NSRunningApplication.runningApplications(withBundleIdentifier: Self.menuBarAgent).first?.processIdentifier
        else {
            Self.log.notice("Not following the menu bar: Accessibility \(AXIsProcessTrusted(), privacy: .public)")
            return
        }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) { [self] in attach(to: agent) }
        CFRunLoopWakeUp(runLoop)
    }

    private func attach(to agent: pid_t) {
        guard agent != self.agent else { return }
        var made: AXObserver?
        let told: AXObserverCallback = { _, _, _, _ in MenuBarBanners.shared.changed() }
        guard AXObserverCreate(agent, told, &made) == .success, let made else {
            Self.log.error("Couldn't follow the menu bar, pid \(agent, privacy: .public)")
            return
        }
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        let app = AXUIElementCreateApplication(agent)
        AXUIElementSetMessagingTimeout(app, 0.25)
        AXObserverAddNotification(made, app, kAXCreatedNotification as CFString, nil)
        AXObserverAddNotification(made, app, kAXWindowCreatedNotification as CFString, nil)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(made), .defaultMode)
        self.agent = agent
        self.app = app
        observer = made
        Self.log.notice("Following the menu bar, pid \(agent, privacy: .public)")
    }

    /// As few trips to the menu bar's app as can be, as each waits its turn while it's busy making
    /// the banner: its windows, then what one is called and where it is, in one go, and it's moved.
    private func changed() {
        guard let app else { return }
        for window in SystemNotices.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            if let last, CFEqual(last, window) { continue }
            var found: CFArray?
            let names = ["AXIdentifier", kAXPositionAttribute] as CFArray
            guard AXUIElementCopyMultipleAttributeValues(window, names, [], &found) == .success,
                let values = found as? [AnyObject], values.count == 2
            else { continue }
            // A Live Activity's banner, a call's among them (see `CallLiveActivity`).
            if values[0] as? String == CallLiveActivity.expandedIdentifier {
                last = window
                takeCall(window, backTo: values[1])
                continue
            }
            // Any banner is covered, should its cover be missing (see `BannerCover.shows`).
            if let name = values[0] as? String, name.contains("system-banner") {
                DispatchQueue.main.async { MainActor.assumeIsolated { BannerCover.shared.shows(BannerCover.kind(of: name), name) } }
            }
            guard let banner = Banner(identifier: values[0] as? String) else { continue }
            last = window
            Self.log.notice("Banner \(values[0] as? String ?? "", privacy: .public)")
            let hides = Self.hides(banner)
            switch banner {
            case .device:
                let taken = hides ? take(window, backTo: values[1]) : nil
                if !hides { Self.log.notice("Device banner left: notch or Devices off") }
                let shown = lock.withLock { self.shown }
                DispatchQueue.main.async { MainActor.assumeIsolated { shown?(taken) } }
            case .lowBattery:
                guard hides else { continue }
                if !Self.move(window, to: Self.away) { Self.log.error("Low battery banner couldn't be moved") }
                let said = lock.withLock { saidLowBattery }
                DispatchQueue.main.async { MainActor.assumeIsolated { said?() } }
            case .focus:
                // What it says is still read where it is (see `FocusWatch`).
                if !hides {
                    Self.log.notice("Focus banner left: notch or Focus off")
                } else if !Self.move(window, to: Self.away) {
                    Self.log.error("Focus banner couldn't be moved")
                }
            case .level:
                if !hides {
                    Self.log.notice("Level banner left: notch or Volume and Brightness off")
                } else if !Self.move(window, to: Self.away) {
                    Self.log.error("Level banner couldn't be moved")
                }
            }
        }
    }

    private var hidesCalls: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: Preferences.notchEnabled) && defaults.bool(forKey: Preferences.activityCalls)
    }

    /// A Live Activity's banner, taken out of sight at once, as a device's is, and put back unless
    /// it's a call's: kept only its bottom point on the screen, where it shows nothing, so it can
    /// still be pictured. One brought back to be pressed is left where it is.
    ///
    /// The menu bar lays the banner out as it opens, which can undo the move: on 2026-12-03 the
    /// window was still where it opened 23 ms after it was moved, so the call's part, worked out from
    /// where the window was meant to be, fell outside it and couldn't be pictured. So the call's part
    /// is found from where the window really is, read at the same time, and the window is moved again
    /// should the menu bar put it back while it opens.
    private func takeCall(_ window: AXUIElement, backTo place: AnyObject) {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard CFGetTypeID(place) == AXValueGetTypeID(), AXValueGetValue(place as! AXValue, .cgPoint, &origin),
            let sizeValue = SystemNotices.value(window, kAXSizeAttribute), CFGetTypeID(sizeValue) == AXValueGetTypeID(),
            AXValueGetValue(sizeValue as! AXValue, .cgSize, &size), size.height > 1
        else { return }
        let leaves = CallLiveActivity.leavesBanner
        let hides = !leaves && hidesCalls
        let away = CGPoint(x: origin.x, y: 1 - size.height)
        if hides, !Self.move(window, to: away) { Self.log.error("Call banner couldn't be moved") }
        for _ in 0..<15 {
            if let content = Self.callContent(in: window), let now = Self.position(of: window),
                let inWindow = Self.part(content, of: CGRect(origin: now, size: size))
            {
                let onScreen = leaves ? content : nil
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { CallLiveActivity.shared.bannerShown(inWindow: inWindow, windowSize: size, onScreen: onScreen) }
                }
                if hides { Self.keepAway(window, at: away) }
                return
            }
            usleep(20_000)
        }
        // Not a call's: back where it was.
        if hides { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, place) }
    }

    /// Where the call's part is in its window, from where both are on the screen; nil when it isn't
    /// inside it, as when one was read before the window moved and the other after.
    static func part(_ content: CGRect, of window: CGRect) -> CGRect? {
        let part = content.offsetBy(dx: -window.minX, dy: -window.minY)
        return CGRect(origin: .zero, size: window.size).insetBy(dx: -1, dy: -1).contains(part) ? part : nil
    }

    /// Moves a window, and says whether Accessibility took it.
    private static func move(_ window: AXUIElement, to point: CGPoint) -> Bool {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }

    /// Where a window is on the screen now.
    private static func position(of window: AXUIElement) -> CGPoint? {
        var point = CGPoint.zero
        guard let value = SystemNotices.value(window, kAXPositionAttribute), CFGetTypeID(value) == AXValueGetTypeID(),
            AXValueGetValue(value as! AXValue, .cgPoint, &point)
        else { return nil }
        return point
    }

    /// Whether a window stands where it was moved, to within a point.
    static func stands(_ position: CGPoint, at point: CGPoint) -> Bool {
        abs(position.x - point.x) < 1 && abs(position.y - point.y) < 1
    }

    /// While the menu bar finishes opening a call's banner, it's moved out of sight again whenever
    /// it's put back, off the banners' thread, which other banners may need meanwhile. The menu bar
    /// opened it in 30 to 45 ms on 2026-12-03; this watches for well over that.
    private static func keepAway(_ window: AXUIElement, at away: CGPoint) {
        nonisolated(unsafe) let window = window
        DispatchQueue.global(qos: .userInteractive).async {
            var movedAgain = 0
            for _ in 0..<30 {
                // Gone, or brought back to be pressed: left alone.
                guard let now = position(of: window), !CallLiveActivity.leavesBanner else { break }
                if !stands(now, at: away), move(window, to: away) { movedAgain += 1 }
                usleep(20_000)
            }
            if movedAgain > 0 { log.notice("Call banner put back as it opened: moved out of sight again \(movedAgain, privacy: .public) times") }
        }
    }

    /// Where the call's part of a banner is, by the name Accessibility gives it.
    static func callContent(in window: AXUIElement) -> CGRect? {
        guard let content = SystemNotices.findAll(in: window, where: { SystemNotices.value($0, kAXDescriptionAttribute) as? String == CallLiveActivity.serviceName }).first,
            let frame = SystemNotices.value(content, "AXFrame"), CFGetTypeID(frame) == AXValueGetTypeID()
        else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(frame as! AXValue, .cgRect, &rect)
        return rect.width > 0 ? rect : nil
    }

    /// Taken away before there's anything to read in it, and put back unless it turns out to be one
    /// the notch says too. What it says, when it stays away.
    private func take(_ banner: AXUIElement, backTo place: AnyObject) -> [String]? {
        var point = Self.away
        guard let away = AXValueCreate(.cgPoint, &point) else { return nil }
        let moved = AXUIElementSetAttributeValue(banner, kAXPositionAttribute as CFString, away)
        guard moved == .success else {
            Self.log.error("Device banner couldn't be moved: \(moved.rawValue, privacy: .public)")
            return nil
        }
        var said: [String] = []
        for _ in 0..<25 {
            let words = SystemNotices.findAll(in: banner) { SystemNotices.value($0, kAXRoleAttribute) as? String == kAXStaticTextRole }
            said = words.compactMap { SystemNotices.value($0, kAXValueAttribute) as? String }
            if Self.showsBattery(said) {
                // This thread can wait: the banner's out of sight meanwhile.
                let report = DeviceWatch.readBluetoothReport()
                if !Self.leftShowing(said, connected: report) {
                    Self.log.notice("Device banner kept away: \(said, privacy: .public)")
                    return said
                }
                Self.log.notice("Device banner left for a device the notch doesn't show: \(said, privacy: .public), report \(report.keys.sorted(), privacy: .public)")
                break
            }
            usleep(20_000)
        }
        if !Self.showsBattery(said) { Self.log.notice("Device banner left, no level in it: \(said, privacy: .public)") }
        AXUIElementSetAttributeValue(banner, kAXPositionAttribute as CFString, place)
        return nil
    }

    /// Whether a device's banner is put back: only for one the report positively names that the
    /// notch never shows, having no maker's model to show, as for AirPods 1 and 2, where macOS's
    /// banner is all there is. Any other stays away, the notch saying the same, even while the
    /// report is slow or unsure or the device's clip isn't ready yet, which the notch waits for:
    /// macOS's banner never shows beside the notch (the user, 2026-12-03: "I also saw the banner
    /// under the menubar. All are unwanted.").
    static func leftShowing(_ words: [String], connected: [String: DeviceWatch.BluetoothInfo]) -> Bool {
        let said = Set(words.map { DeviceWatch.shortName($0).lowercased() })
        let named = connected.filter { said.contains(DeviceWatch.shortName($0.key).lowercased()) }.values
        return !named.isEmpty && named.allSatisfy { $0.model == nil }
    }

    /// AirPods connecting or running low show their level, which is what the notch says; offering
    /// the sound back, they have nothing to tell and something to press.
    static func showsBattery(_ words: [String]) -> Bool {
        words.contains { word in !word.isEmpty && word.allSatisfy { $0.isNumber || $0 == "%" } }
    }
}
