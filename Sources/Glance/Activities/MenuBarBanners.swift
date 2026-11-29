//
//  MenuBarBanners.swift
//  Glance
//
//  Created by Gaty on 30/10/2026.
//

import AppKit
import ApplicationServices

/// macOS's banners under the menu bar, for AirPods, other accessories and a low battery, which Control
/// Center shows in windows of the menu bar's own app and no setting turns off. They're taken off the
/// screen the moment they're made, where the notch says the same, through Accessibility; without
/// it, or for a device the notch doesn't show, they show as before. Its others, for the volume, the
/// brightness, Focus and listening modes, have nothing to do with the notch. The menu bar tells of
/// the window as it's made, on a thread of its own here: its first frames are a matter of
/// milliseconds, and the main thread may be drawing.
final class MenuBarBanners: @unchecked Sendable {
    static let shared = MenuBarBanners()

    /// The menu bar's own app.
    private static let menuBarAgent = "com.apple.MenuBarAgent"
    /// What the notch does with a banner, by the name Accessibility knows it by.
    enum Banner: Equatable {
        /// AirPods or another accessory connecting, running low, or offering the sound back from
        /// another device: it depends what it says, and on the device.
        case device
        case lowBattery

        init?(identifier: String?) {
            guard let identifier else { return nil }
            if identifier == "smart-routing-system-banner" || identifier.hasPrefix("accessory-system-banner-") {
                self = .device
            } else if identifier == "low-battery-system-banner" {
                self = .lowBattery
            } else {
                return nil
            }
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
        follow()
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
        else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) { [self] in attach(to: agent) }
        CFRunLoopWakeUp(runLoop)
    }

    private func attach(to agent: pid_t) {
        guard agent != self.agent else { return }
        var made: AXObserver?
        let told: AXObserverCallback = { _, _, _, _ in MenuBarBanners.shared.changed() }
        guard AXObserverCreate(agent, told, &made) == .success, let made else { return }
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        let app = AXUIElementCreateApplication(agent)
        AXUIElementSetMessagingTimeout(app, 0.25)
        AXObserverAddNotification(made, app, kAXCreatedNotification as CFString, nil)
        AXObserverAddNotification(made, app, kAXWindowCreatedNotification as CFString, nil)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(made), .defaultMode)
        self.agent = agent
        self.app = app
        observer = made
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
            guard let banner = Banner(identifier: values[0] as? String) else { continue }
            last = window
            switch banner {
            case .device:
                let taken = hides ? take(window, backTo: values[1]) : nil
                let shown = lock.withLock { self.shown }
                DispatchQueue.main.async { MainActor.assumeIsolated { shown?(taken) } }
            case .lowBattery:
                guard hidesLowBattery else { continue }
                var point = Self.away
                if let away = AXValueCreate(.cgPoint, &point) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, away) }
                let said = lock.withLock { saidLowBattery }
                DispatchQueue.main.async { MainActor.assumeIsolated { said?() } }
            }
        }
    }

    private var hides: Bool {
        let defaults = UserDefaults.standard
        // At the bench, devices are off, but what's tried isn't to be talked over.
        let devices = defaults.bool(forKey: Preferences.activityDevices) || ActivityBench.scene != nil
        return defaults.bool(forKey: Preferences.notchEnabled) && devices
    }

    private var hidesCalls: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: Preferences.notchEnabled) && defaults.bool(forKey: Preferences.activityCalls)
    }

    /// A Live Activity's banner, taken out of sight at once, as a device's is, and put back unless
    /// it's a call's: kept only its bottom point on the screen, where it shows nothing, so it can
    /// still be pictured. One brought back to be pressed is left where it is.
    private func takeCall(_ window: AXUIElement, backTo place: AnyObject) {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard CFGetTypeID(place) == AXValueGetTypeID(), AXValueGetValue(place as! AXValue, .cgPoint, &origin),
            let sizeValue = SystemNotices.value(window, kAXSizeAttribute), CFGetTypeID(sizeValue) == AXValueGetTypeID(),
            AXValueGetValue(sizeValue as! AXValue, .cgSize, &size), size.height > 1
        else { return }
        let leaves = CallLiveActivity.leavesBanner
        let hides = !leaves && hidesCalls
        if hides {
            var point = CGPoint(x: origin.x, y: 1 - size.height)
            if let away = AXValueCreate(.cgPoint, &point) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, away) }
        }
        let now = hides ? CGPoint(x: origin.x, y: 1 - size.height) : origin
        for _ in 0..<15 {
            if let content = Self.callContent(in: window) {
                let inWindow = CGRect(x: content.minX - now.x, y: content.minY - now.y, width: content.width, height: content.height)
                let onScreen = leaves ? content : nil
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { CallLiveActivity.shared.bannerShown(inWindow: inWindow, windowSize: size, onScreen: onScreen) }
                }
                return
            }
            usleep(20_000)
        }
        // Not a call's: back where it was.
        if hides { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, place) }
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

    private var hidesLowBattery: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: Preferences.notchEnabled) && (defaults.bool(forKey: Preferences.activityLowBattery) || ActivityBench.scene != nil)
    }

    /// Taken away before there's anything to read in it, and put back unless it turns out to be one
    /// the notch says too. What it says, when it stays away.
    private func take(_ banner: AXUIElement, backTo place: AnyObject) -> [String]? {
        var point = Self.away
        guard let away = AXValueCreate(.cgPoint, &point),
            AXUIElementSetAttributeValue(banner, kAXPositionAttribute as CFString, away) == .success
        else { return nil }
        for _ in 0..<25 {
            let words = SystemNotices.findAll(in: banner) { SystemNotices.value($0, kAXRoleAttribute) as? String == kAXStaticTextRole }
            let said = words.compactMap { SystemNotices.value($0, kAXValueAttribute) as? String }
            if Self.showsBattery(said) {
                // This thread can wait: the banner's out of sight meanwhile.
                if Self.notchShows(said, connected: DeviceWatch.readBluetoothReport(), canRender: { DeviceTurn.waitPrepared($0) }) { return said }
                break
            }
            usleep(20_000)
        }
        AXUIElementSetAttributeValue(banner, kAXPositionAttribute as CFString, place)
        return nil
    }

    /// A banner is replaced only for devices it positively names, with or without their owner's
    /// name. An unavailable or unrelated report cannot establish a replacement.
    static func notchShows(
        _ words: [String], connected: [String: DeviceWatch.BluetoothInfo],
        canRender: (Headphones) -> Bool = DeviceTurn.isPrepared
    ) -> Bool {
        let said = Set(words.map { DeviceWatch.shortName($0).lowercased() })
        let named = connected.filter { said.contains(DeviceWatch.shortName($0.key).lowercased()) }.values
        return !named.isEmpty
            && named.allSatisfy { info in
                guard let model = info.model else { return false }
                // Match DeviceWatch.connection: a case at or below20% replaces the connection event.
                if let percent = info.levels.chargingCase, percent <= 20, let chargingCase = model.chargingCase {
                    return (0...100).contains(percent) && canRender(chargingCase)
                }
                guard let percent = [info.levels.left, info.levels.right].compactMap({ $0 }).min() ?? info.levels.main,
                    (0...100).contains(percent)
                else { return false }
                return canRender(model)
            }
    }

    /// AirPods connecting or running low show their level, which is what the notch says; offering
    /// the sound back, they have nothing to tell and something to press.
    static func showsBattery(_ words: [String]) -> Bool {
        words.contains { word in !word.isEmpty && word.allSatisfy { $0.isNumber || $0 == "%" } }
    }
}
