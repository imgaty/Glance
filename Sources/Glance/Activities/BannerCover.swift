//
//  BannerCover.swift
//  Glance
//
//  Created by Gaty on 04/12/2026.
//

import AppKit
import ScreenCaptureKit
import os

/// On macOS 27.3 the menu bar holds its banners where it put them: moved out of sight, the AirPods
/// banner is back within 20 ms, every time, for as long as it shows (seen 2026-12-04, 49 and 85 moves
/// in 1.5 s). So every banner is covered instead, whatever the notch says of it (see `covers`), by a
/// window of Glance's above it showing what's behind the banner, pictured anew about 15 times a second
/// (see `Mirror`): ScreenCaptureKit pictures the
/// screen without the menu bar's app, whose windows the banner is one of, and the cover is left out of
/// every picture of the screen, its own included, so it never pictures itself. The app is found among
/// every window's, not only those on the screen, where it has none until the banner's made (see
/// `askContent`). Clicks go through it.
///
/// Each banner is said to come before its window is made, which is time to start picturing and put
/// the cover up first. audioaccessoryd logs `PostingBanner: Type Connected, Name …` about 290 ms
/// ahead of AirPods connecting, and `Low Battery banner: …` about 170 ms ahead of them or their case
/// running low (seen 2026-12-09, when both low battery banners showed, uncovered). Control Center logs
/// `Did activate assertion for …` about 35 ms ahead of every banner it really shows, naming its kind,
/// which is all there is for a Focus or the Mac running low (the Focus banner showed beside the notch
/// on 2026-12-09). A banner hangs under the Sound item in the menu bar, or in the middle of the
/// display (a device's seen in both on 2026-12-04, the sound's under Sound on 2026-12-10, where it
/// showed a moment before its window was found, as only the middle was covered for it), so both
/// places are covered until the banner's own window says where it is; then only the window is,
/// until it's gone. Without Screen Recording or Accessibility nothing is covered, as before.
@MainActor
final class BannerCover {
    static let shared = BannerCover()

    /// Each banner covered, how soon and for how long:
    /// `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "bannerCover"'`.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "bannerCover")
    nonisolated static let predicate =
        #"(process == "audioaccessoryd" AND (eventMessage BEGINSWITH "PostingBanner: Type" OR eventMessage BEGINSWITH "Low Battery banner: "))"#
        + #" OR (process == "ControlCenter" AND eventMessage BEGINSWITH "Did activate assertion for ")"#
    /// Every banner the notch says too.
    nonisolated static let banners: [MenuBarBanners.Banner] = [.device, .lowBattery, .focus]
    /// The menu bar's own app, whose windows are left out of the cover's picture.
    nonisolated static let menuBarAgent = "com.apple.MenuBarAgent"
    /// The banner's window as the menu bar made it on 2026-12-04, bigger than what shows in it.
    nonisolated static let bannerSize = CGSize(width: 367, height: 151)
    /// Room round a place the banner is expected, for the point it's rounded to.
    nonisolated static let margin: CGFloat = 2
    /// How long a banner has to come after it's said to: it took 290 ms on 2026-12-04.
    nonisolated static let comesWithin: Duration = .milliseconds(1500)
    /// Past this the cover goes whatever happens: the banner's timeout is 4 s.
    nonisolated static let longest: Duration = .seconds(8)

    private var started = false
    private var wanted = false
    private var process: Process?
    private var restart: Task<Void, Never>?
    /// What ScreenCaptureKit knows of the screen, fetched ahead, as it takes a while.
    private var content: SCShareableContent?

    /// The banner being covered, from when it's said to come until it's gone.
    private var current: Covering?
    private var nextNumber = 0

    // MARK: Following audioaccessoryd

    /// Covers each AirPods banner from now on, while the notch says the same.
    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { BannerCover.shared.update() }
        }
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { BannerCover.shared.fetchContent() }
        }
        center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { BannerCover.shared.stop() }
        }
        // What ScreenCaptureKit knew of the screen before it slept doesn't name its displays as they
        // wake: on 2026-12-09 the AirPods banner said to come as the display woke went uncovered.
        for woke in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: woke, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { BannerCover.shared.fetchContent() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) {
            note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.menuBarAgent else { return }
            // Its new windows belong to a new app, which the old picture wouldn't leave out.
            MainActor.assumeIsolated { BannerCover.shared.fetchContent() }
        }
        update()
    }

    /// Glance is quitting.
    func stop() {
        wanted = false
        end()
        finish("Glance quit")
    }

    /// Whether macOS's banners are covered: every one, whatever the notch says of it, while the notch
    /// is on. The user, 2026-12-11: "I don't want to see any banner."
    nonisolated static func covers(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Preferences.notchEnabled)
    }

    private func update() {
        let on = Self.covers()
        guard on != wanted else { return }
        wanted = on
        if on {
            launch()
            fetchContent()
            findSound()
        } else {
            end()
            content = nil
        }
    }

    private func launch() {
        guard wanted, process == nil else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = ["stream", "--style", "ndjson", "--predicate", Self.predicate]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let buffer = LineBuffer()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            let messages = buffer.lines(adding: chunk).compactMap(Self.message)
            let announced = messages.compactMap(Self.announced)
            guard !announced.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { for banner in announced { BannerCover.shared.said(banner) } } }
        }
        process.terminationHandler = { _ in
            pipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async { MainActor.assumeIsolated { BannerCover.shared.ended() } }
        }
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            scheduleRestart()
            return
        }
        self.process = process
        Self.log.notice("Following audioaccessoryd's banners")
    }

    private func end() {
        restart?.cancel()
        let process = self.process
        self.process = nil
        process?.terminate()
    }

    /// log stopped on its own: it's started again, as banners would go uncovered meanwhile.
    private func ended() {
        guard process?.isRunning != true else { return }
        process = nil
        scheduleRestart()
    }

    private func scheduleRestart() {
        guard wanted else { return }
        restart?.cancel()
        restart = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.launch()
        }
    }

    fileprivate func fetchContent() {
        guard wanted, CGPreflightScreenCaptureAccess() else { return }
        Task {
            let fetched = try? await Self.askContent()
            guard self.wanted else { return }
            self.content = fetched
        }
    }

    /// A log line's words.
    nonisolated static func message(_ line: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        return object["eventMessage"] as? String
    }

    /// What kind of banner audioaccessoryd says it's posting, and for which device:
    /// `PostingBanner: Type Connected, Name Airpods Pro, Addr …, PID 0x2024, Timeout 4.000`.
    nonisolated static func posted(_ message: String) -> (type: String, name: String)? {
        let prefix = "PostingBanner: Type "
        guard message.hasPrefix(prefix) else { return nil }
        let rest = message.dropFirst(prefix.count)
        guard let comma = rest.range(of: ", Name ") else { return nil }
        let type = String(rest[..<comma.lowerBound])
        let afterName = rest[comma.upperBound...]
        let name = afterName.range(of: ", Addr ").map { String(afterName[..<$0.lowerBound]) } ?? String(afterName)
        return (type, name)
    }

    /// AirPods running low, or their case, as audioaccessoryd says it's about to show them:
    /// `Low Battery banner: DA 40:B3:…, PID 8228, Col 0, Name 'Airpods Pro', Battery 10% (Case)`.
    nonisolated static func lowBatteryName(_ message: String) -> String? {
        let prefix = "Low Battery banner: "
        guard message.hasPrefix(prefix), let start = message.range(of: ", Name '") else { return nil }
        let rest = message[start.upperBound...]
        // A name can hold an apostrophe: up to the last quote before the battery.
        let end = rest.range(of: "', Battery ", options: .backwards)?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    /// A banner said to come, what it is and whom it's for, from a line of audioaccessoryd's or Control
    /// Center's; nil for any other. Every banner is covered (see `covers`), those asking for something
    /// too, to move the sound or to pair, and any kind the notch has nothing for, its kind then its
    /// name. Control Center names each banner it shows by its kind, then what it says:
    /// `Did activate assertion for FocusModeSystemBannerContent(activity.name: Reduce Interruptions, isOn: false)`.
    nonisolated static func announced(_ message: String) -> (banner: MenuBarBanners.Banner?, name: String)? {
        if let posted = posted(message) { return (.device, posted.name) }
        if let name = lowBatteryName(message) { return (.device, name) }
        let prefix = "Did activate assertion for "
        guard message.hasPrefix(prefix) else { return nil }
        let content = message.dropFirst(prefix.count)
        func field(_ name: String) -> String? {
            guard let start = content.range(of: "(\(name): ") ?? content.range(of: ", \(name): ") else { return nil }
            let rest = content[start.upperBound...]
            let end = rest.firstIndex { $0 == "," || $0 == ")" } ?? rest.endIndex
            return String(rest[..<end])
        }
        if content.hasPrefix("SmartRoutingSystemBannerContent(") || content.hasPrefix("ListeningModeSystemBannerContent(") {
            return (.device, field("title") ?? "")
        }
        if content.hasPrefix("AccessorySystemBannerContent(") { return (.device, field("title") ?? "an accessory") }
        if content.hasPrefix("LowBatterySystemBannerContent(") { return (.lowBattery, "the Mac") }
        if content.hasPrefix("FocusModeSystemBannerContent(") { return (.focus, field("activity.name") ?? "a Focus") }
        guard let kind = content.range(of: "SystemBannerContent(") else { return nil }
        return (nil, String(content[..<kind.lowerBound]))
    }

    private func said(_ banner: (banner: MenuBarBanners.Banner?, name: String)) {
        guard Self.covers() else { return }
        guard AXIsProcessTrusted() else {
            Self.log.notice("Banner for \(banner.name, privacy: .public) not covered: no Accessibility")
            return
        }
        // What ScreenCaptureKit knows is only had with Screen Recording: asking again takes 17 ms.
        guard content != nil || CGPreflightScreenCaptureAccess() else {
            Self.log.notice("Banner for \(banner.name, privacy: .public) not covered: no Screen Recording")
            return
        }
        cover(banner.name)
    }

    // MARK: Where the banner goes

    /// Where the banner is expected, in screen points from the top left of the main display: under
    /// the Sound item, as wide as the display allows, and in the middle of its display, where it went
    /// on 2026-12-04 at 14:01 though Sound was in the menu bar. Without the Sound item, the middle of
    /// the display the menu bar's on.
    nonisolated static func expected(sound: CGRect?, displays: [CGRect], menuBarHeight: (CGRect) -> CGFloat, size: CGSize = bannerSize)
        -> [CGRect]
    {
        // The item's own frame stops short of the menu bar's bottom, where the banner starts.
        guard let display = sound.flatMap({ sound in displays.first { $0.contains(CGPoint(x: sound.midX, y: sound.midY)) } }) ?? displays.first
        else { return [] }
        let top = display.minY + menuBarHeight(display)
        let middle = CGRect(x: (display.midX - size.width / 2).rounded(.down), y: top, width: size.width, height: size.height)
        guard let sound, display.contains(CGPoint(x: sound.midX, y: sound.midY)) else { return [middle] }
        let x = min(max((sound.midX - size.width / 2).rounded(.down), display.minX), display.maxX - size.width)
        let under = CGRect(x: x, y: top, width: size.width, height: size.height)
        return under == middle ? [under] : [under, middle]
    }

    /// The Sound item in the menu bar, by Accessibility. Its element is kept: found again, it takes
    /// about 100 ms of the time there is before the banner shows, read again, a millisecond or two.
    nonisolated static func soundItem() -> CGRect? {
        if let item = soundElement.withLockUnchecked({ $0 }), let frame = frame(of: item) { return frame }
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgent).first?.processIdentifier else {
            return nil
        }
        let app = AXUIElementCreateApplication(agent)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let bar = SystemNotices.value(app, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        let item = SystemNotices.findAll(in: bar as! AXUIElement) {
            SystemNotices.value($0, "AXIdentifier") as? String == "com.apple.menuextra.sound"
        }.first
        soundElement.withLockUnchecked { $0 = item }
        return item.flatMap(frame)
    }

    nonisolated private static let soundElement = OSAllocatedUnfairLock<AXUIElement?>(uncheckedState: nil)

    nonisolated private static func frame(of element: AXUIElement) -> CGRect? {
        guard let frame = SystemNotices.value(element, "AXFrame"), CFGetTypeID(frame) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(frame as! AXValue, .cgRect, &rect)
        return rect.width > 0 ? rect : nil
    }

    /// Each display, in screen points from the top left of the main display, the menu bar's first.
    nonisolated static func displays() -> [CGRect] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        let main = CGMainDisplayID()
        return ids.sorted { ($0 == main ? 0 : 1) < ($1 == main ? 0 : 1) }.map { CGDisplayBounds($0) }
    }

    /// How tall the menu bar is on a display, from what windows may use of it.
    static func menuBarHeight(_ display: CGRect) -> CGFloat {
        guard let screen = NSScreen.screens.first(where: { flipped($0.frame) == display }) else { return NSStatusBar.system.thickness }
        let height = screen.frame.maxY - screen.visibleFrame.maxY
        return height > 0 ? height : NSStatusBar.system.thickness
    }

    /// A rectangle in AppKit's screen coordinates, from the bottom left of the main display, turned to
    /// points from its top left, or back.
    static func flipped(_ rect: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Which of ScreenCaptureKit's displays is the one at a frame, to the point.
    nonisolated static func displayIndex(at frame: CGRect, among frames: [CGRect]) -> Int? {
        frames.firstIndex { $0.integral == frame.integral }
    }

    /// How many times ScreenCaptureKit is asked for the screen's displays and the menu bar's app as a
    /// banner's picturing starts, 100 ms apart, before the banner goes uncovered.
    nonisolated static let askings = 5

    /// What ScreenCaptureKit knows of the screen: every window, on the screen or not. Asked for those
    /// on the screen only, it left the menu bar's app out whenever no banner showed, all its windows
    /// being off the screen then; nothing was left out of the picture, so the banner came into it and
    /// each cover showed the banner over itself, logged as covered (found 2026-12-09). All windows
    /// took 54 ms to know, against 45.
    nonisolated static func askContent() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    }

    /// The strip under the menu bar of the main display pictured for a while as a banner's cover
    /// pictures it, with no cover shown: how many pictures came. For the test that no capture pill
    /// comes with them.
    static func pictureStrip(for duration: Duration) async -> Int {
        guard let display = displays().first else { return 0 }
        let strip = CGRect(x: display.minX, y: display.minY + menuBarHeight(display), width: display.width, height: bannerSize.height + margin)
        let mirror = Mirror(strip: strip, display: display)
        let agent = NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgent).first?.processIdentifier
        let picturing = Task.detached(priority: .userInitiated) { await mirror.start(content: nil, display: display, menuBar: agent) }
        try? await Task.sleep(for: duration)
        mirror.stop()
        await picturing.value
        return mirror.pictures
    }

    /// Which of ScreenCaptureKit's apps is the menu bar's, as it runs now when that's known: one that's
    /// quit since leaves nothing out.
    nonisolated static func menuBarAppIndex(among apps: [(bundle: String, pid: pid_t)], running pid: pid_t?) -> Int? {
        apps.firstIndex { $0.bundle == menuBarAgent && (pid == nil || $0.pid == pid) }
    }

    /// A window of the menu bar's made since it was said to come: the banner, if it hangs from the
    /// menu bar inside the strip. Moved out of sight for a moment, as `MenuBarBanners` does, it isn't.
    nonisolated static func isBanner(_ frame: CGRect, in strip: CGRect) -> Bool {
        abs(frame.minY - strip.minY) <= 3 && frame.height < 400 && strip.insetBy(dx: -1, dy: -4).contains(frame)
    }

    /// The banners the menu bar has made since one was said to come, as its windows on the screen are
    /// read again and again. A banner can take another's place: on 2026-12-10, as AirPods connected,
    /// their listening mode's banner came first and their Connected banner took its place 200 ms
    /// later, showing uncovered for 4 s once the first had gone, as only the first was followed. So
    /// each new one is covered too, and the cover stays while any of them shows.
    struct Banners {
        let existing: Set<CGWindowID>
        let strip: CGRect
        private(set) var known: [CGWindowID]

        init(existing: Set<CGWindowID>, strip: CGRect, known: [CGWindowID] = []) {
            self.existing = existing
            self.strip = strip
            self.known = known
        }

        /// The windows on the screen now, read: where each banner new to it hangs, and whether any it
        /// knows still shows.
        mutating func read(_ windows: [(id: CGWindowID, frame: CGRect)]) -> (new: [CGRect], showing: Bool) {
            var new: [CGRect] = []
            for window in windows where !existing.contains(window.id) && !known.contains(window.id) && BannerCover.isBanner(window.frame, in: strip) {
                known.append(window.id)
                new.append(window.frame)
            }
            let onScreen = Set(windows.map(\.id))
            return (new, known.contains(where: onScreen.contains))
        }
    }

    // MARK: Covering

    /// Covers a banner said to come, under the Sound item, where a device's and the sound's have hung,
    /// and in the middle of the display, where a Focus's has, both until its window says where it is.
    /// One said while another's covered may come anywhere, so both places are covered again at once.
    private func cover(_ name: String) {
        if let current {
            current.renew()
            place(current, for: name, again: true)
            return
        }
        nextNumber += 1
        let said = ContinuousClock.now
        let displays = Self.displays()
        // The display Sound was on last, as the picture can't wait for it to be read again.
        guard let display = lastDisplay.flatMap({ last in displays.first { $0 == last } }) ?? displays.first else { return }
        // The display's whole width, as tall as the banner: any place along it can be covered at once.
        let top = display.minY + Self.menuBarHeight(display)
        let strip = CGRect(x: display.minX, y: top, width: display.width, height: Self.bannerSize.height + Self.margin)
        let covering = Covering(number: nextNumber, name: name, strip: strip, display: display, said: said)
        current = covering
        covering.start(content: content)
        if content == nil { fetchContent() }
        place(covering, for: name, again: false)
    }

    /// The places a banner's expected, covered: the middle at once, and under the Sound item once
    /// it's read, which takes a few milliseconds.
    private func place(_ covering: Covering, for name: String, again: Bool) {
        let strip = covering.strip
        let display = covering.display
        let top = strip.minY
        for place in Self.expected(sound: nil, displays: [display], menuBarHeight: { _ in top - display.minY }) { covering.add(place) }
        let displays = Self.displays()
        let heights = displays.map { Self.menuBarHeight($0) }
        Task.detached(priority: .userInitiated) {
            let sound = Self.soundItem()
            let places = Self.expected(sound: sound, displays: displays) { display in
                heights[displays.firstIndex(of: display) ?? 0]
            }
            await MainActor.run {
                let shown = places.filter { strip.contains($0) }
                for place in shown { covering.add(place) }
                if let sound, let other = displays.first(where: { $0.contains(CGPoint(x: sound.midX, y: sound.midY)) }) {
                    BannerCover.shared.lastDisplay = other
                }
                Self.log.notice(
                    "Banner for \(name, privacy: .public) said to come\(again ? " while one's covered" : "", privacy: .public): covering \(shown.map { "\($0)" }.joined(separator: " and "), privacy: .public)"
                )
                if shown.count < places.count {
                    Self.log.notice("Sound is on another display than the one pictured: the banner waits for its window")
                }
            }
        }
    }

    /// The display the Sound item was last on.
    private var lastDisplay: CGRect?

    /// The Sound item found ahead, for the first banner's sake.
    private func findSound() {
        Task.detached(priority: .utility) {
            guard let sound = Self.soundItem() else { return }
            let display = Self.displays().first { $0.contains(CGPoint(x: sound.midX, y: sound.midY)) }
            await MainActor.run { BannerCover.shared.lastDisplay = display }
        }
    }

    fileprivate func finish(_ why: String, of covering: Covering? = nil) {
        guard let current, covering == nil || covering === current else { return }
        self.current = nil
        current.close(why)
    }
}

/// One banner covered: the picture of the strip it goes in and the windows showing it.
@MainActor
private final class Covering {
    let number: Int
    let name: String
    /// The display's strip under the menu bar the banner shows in, in screen points.
    let strip: CGRect
    let display: CGRect
    let said: ContinuousClock.Instant
    /// When it was last said to show, which keeps it covered up to `BannerCover.longest` after.
    nonisolated private let lastSaid: OSAllocatedUnfairLock<ContinuousClock.Instant>
    private var covers: [Cover] = []
    /// Where the banners were found: the covers are kept to these once none's expected elsewhere.
    private var found: [CGRect] = []
    private let mirror: Mirror
    private var watching: Task<Void, Never>?
    private var shownAfter: Duration?
    /// Over: nothing's covered any more, whatever comes late.
    private var closed = false

    init(number: Int, name: String, strip: CGRect, display: CGRect, said: ContinuousClock.Instant) {
        self.number = number
        self.name = name
        self.strip = strip
        self.display = display
        self.said = said
        lastSaid = OSAllocatedUnfairLock(initialState: said)
        mirror = Mirror(strip: strip, display: display)
    }

    /// Said to show again: covered as long again.
    func renew() {
        lastSaid.withLock { $0 = .now }
    }

    /// A place covered, kept inside the strip.
    func add(_ place: CGRect) {
        guard !closed else { return }
        let rect = place.insetBy(dx: -BannerCover.margin, dy: 0)
        let area = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + BannerCover.margin).intersection(strip)
        guard !area.isNull, !covers.contains(where: { $0.area.contains(area) }) else { return }
        let cover = Cover(area: area.integral, strip: strip, mirror: mirror)
        covers.append(cover)
        if mirror.hasPicture { cover.show() }
    }

    func start(content: SCShareableContent?) {
        let existing = Set(Self.menuBarWindows().map(\.id))
        let agent = NSRunningApplication.runningApplications(withBundleIdentifier: BannerCover.menuBarAgent).first?.processIdentifier
        let number = self.number
        mirror.pictured = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.pictured() } }
        }
        mirror.failed = { [weak self] error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    BannerCover.log.error("Banner \(number, privacy: .public) couldn't be pictured: \(error, privacy: .public)")
                    BannerCover.shared.finish("not pictured", of: self)
                    // Known afresh for the next one.
                    BannerCover.shared.fetchContent()
                }
            }
        }
        let mirror = self.mirror
        let display = self.display
        Task.detached(priority: .userInitiated) { await mirror.start(content: content, display: display, menuBar: agent) }
        guard let agent else {
            BannerCover.shared.finish("no menu bar", of: self)
            return
        }
        let strip = self.strip
        let said = self.said
        // Off the main thread, which may be drawing: the menu bar's windows are read every 10 ms.
        watching = Task.detached(priority: .userInitiated) { [self] in
            var found: (id: CGWindowID, frame: CGRect)?
            while !Task.isCancelled, found == nil, ContinuousClock.now - said < BannerCover.comesWithin {
                found = Self.menuBarWindows(of: agent).first { !existing.contains($0.id) && BannerCover.isBanner($0.frame, in: strip) }
                if found == nil { try? await Task.sleep(for: .milliseconds(10)) }
            }
            guard !Task.isCancelled else { return }
            guard let found else {
                await MainActor.run { BannerCover.shared.finish("no banner came", of: self) }
                return
            }
            await MainActor.run { self.seen(found.frame) }
            var banners = BannerCover.Banners(existing: existing, strip: strip, known: [found.id])
            var missing = 0
            var wasWaiting = true
            while !Task.isCancelled, ContinuousClock.now - lastSaid.withLock({ $0 }) < BannerCover.longest, missing < 2 {
                let read = banners.read(Self.menuBarWindows(of: agent))
                for frame in read.new { await MainActor.run { self.another(frame) } }
                // One said a moment ago may not be made yet; once it's late, its places are left.
                let waiting = ContinuousClock.now - lastSaid.withLock({ $0 }) < BannerCover.comesWithin
                if wasWaiting, !waiting { await MainActor.run { self.trim() } }
                wasWaiting = waiting
                missing = read.showing || waiting ? 0 : missing + 1
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !Task.isCancelled else { return }
            let why = missing >= 2 ? "banner gone" : "covered as long as it may be"
            await MainActor.run { BannerCover.shared.finish(why, of: self) }
        }
    }

    /// The first picture: the covers go up.
    private func pictured() {
        guard !closed, shownAfter == nil else { return }
        let after = ContinuousClock.now - said
        shownAfter = after
        for cover in covers { cover.show() }
        BannerCover.log.notice("Banner \(self.number, privacy: .public) covered \(Self.ms(after), privacy: .public) after it was said to come")
    }

    /// Where the banner really is: covered there, and nowhere else.
    private func seen(_ frame: CGRect) {
        guard !closed else { return }
        found.append(frame)
        add(frame)
        trim()
        BannerCover.log.notice(
            "Banner \(self.number, privacy: .public) made at \("\(frame)", privacy: .public), \(Self.ms(.now - self.said), privacy: .public) after it was said to come"
        )
    }

    /// Another banner made while the first shows, which may take its place: covered too, and the
    /// places it was expected at are left.
    private func another(_ frame: CGRect) {
        guard !closed else { return }
        found.append(frame)
        add(frame)
        trim()
        BannerCover.log.notice(
            "Banner \(self.number, privacy: .public): another made at \("\(frame)", privacy: .public), \(Self.ms(.now - self.said), privacy: .public) after it was said to come"
        )
    }

    /// Only where banners were found stays covered.
    private func trim() {
        let places = found.map { $0.insetBy(dx: -BannerCover.margin, dy: 0) }
        covers.removeAll { cover in
            guard !places.contains(where: cover.area.intersects) else { return false }
            cover.close()
            return true
        }
    }

    func close(_ why: String) {
        closed = true
        watching?.cancel()
        mirror.stop()
        for cover in covers { cover.close() }
        covers = []
        let shown = shownAfter.map { "covered after \(Self.ms($0))" } ?? "never covered"
        BannerCover.log.notice(
            "Banner \(self.number, privacy: .public) for \(self.name, privacy: .public): \(why, privacy: .public), \(shown, privacy: .public), for \(Self.ms(.now - self.said), privacy: .public), \(self.mirror.pictures, privacy: .public) pictures"
        )
    }

    nonisolated static func ms(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        return String(format: "%.0f ms", Double(seconds) * 1000 + Double(attoseconds) / 1e15)
    }

    /// The menu bar's windows on the screen now.
    nonisolated static func menuBarWindows(of agent: pid_t? = nil) -> [(id: CGWindowID, frame: CGRect)] {
        let pid =
            agent ?? NSRunningApplication.runningApplications(withBundleIdentifier: BannerCover.menuBarAgent).first?.processIdentifier
        guard let pid, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid, let id = info[kCGWindowNumber as String] as? CGWindowID,
                let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return (id, frame)
        }
    }
}

/// A window above the banner showing its part of the strip's picture.
@MainActor
private final class Cover {
    let area: CGRect
    private let window: NSPanel
    private let image = CALayer()
    private let mirror: Mirror

    init(area: CGRect, strip: CGRect, mirror: Mirror) {
        self.area = area
        self.mirror = mirror
        window = NSPanel(contentRect: BannerCover.flipped(area), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        window.ignoresMouseEvents = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // Out of every picture of the screen, the cover's own among them.
        window.sharingType = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary, .transient]
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.hidesOnDeactivate = false
        let view = NSView(frame: NSRect(origin: .zero, size: area.size))
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        // The strip's picture, placed so its part under this window shows: from the bottom left.
        image.anchorPoint = .zero
        image.frame = CGRect(x: strip.minX - area.minX, y: area.maxY - strip.maxY, width: strip.width, height: strip.height)
        image.contentsGravity = .resize
        image.contentsScale = mirror.scale
        image.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
        view.layer?.addSublayer(image)
        window.contentView = view
        mirror.add(image)
    }

    func show() {
        window.orderFrontRegardless()
    }

    func close() {
        mirror.remove(image)
        window.orderOut(nil)
        window.close()
    }
}

/// Pictures of the strip, without the menu bar's windows, taken one after another and given to each
/// cover's layer as they come, off the main thread, which may be drawing. Still pictures, never a
/// stream: macOS shows its screen-capture pill in the menu bar for as long as an app streams the
/// screen, from about 0.3 s in, as Control Center opens an "AV" session for it (`audioVideoLA` in its
/// log), so the stream that showed each banner's cover until 2026-12-10 put that pill up beside every
/// banner it covered (the user saw it as AirPods connected). A still picture opens no such session:
/// 100 taken back to back, 4.5 s of them, lit nothing (measured 2026-12-10), and the strip comes in
/// about 65 ms (the main display's whole width).
private final class Mirror: @unchecked Sendable {
    let strip: CGRect
    let scale: CGFloat
    private let colorSpace: CFString?
    private let lock = NSLock()
    private var layers: [CALayer] = []
    private var stopped = false
    private var still: CGImage?
    private var pictureCount = 0
    var pictured: (@Sendable () -> Void)?
    var failed: (@Sendable (String) -> Void)?

    var hasPicture: Bool { lock.withLock { pictureCount > 0 } }
    /// How many pictures have been shown.
    var pictures: Int { lock.withLock { pictureCount } }

    /// The soonest a picture is taken after the one before began: a picture usually takes longer.
    static let every: Duration = .milliseconds(33)
    /// Pictures that may fail in a row, the last one staying meanwhile, before the cover gives up.
    static let failures = 3

    @MainActor init(strip: CGRect, display: CGRect) {
        self.strip = strip
        let screen = NSScreen.screens.first { BannerCover.flipped($0.frame) == display }
        scale = screen?.backingScaleFactor ?? 2
        colorSpace = screen?.colorSpace?.cgColorSpace?.name
    }

    func add(_ layer: CALayer) {
        lock.withLock {
            layers.append(layer)
            if let still { layer.contents = still }
        }
    }

    func remove(_ layer: CALayer) {
        lock.withLock { layers.removeAll { $0 === layer } }
    }

    func start(content known: SCShareableContent?, display frame: CGRect, menuBar pid: pid_t?) async {
        func display(in content: SCShareableContent?) -> SCDisplay? {
            guard let content, let index = BannerCover.displayIndex(at: frame, among: content.displays.map(\.frame)) else { return nil }
            return content.displays[index]
        }
        func menuBar(in content: SCShareableContent?) -> SCRunningApplication? {
            guard let content,
                let index = BannerCover.menuBarAppIndex(among: content.applications.map { ($0.bundleIdentifier, $0.processID) }, running: pid)
            else { return nil }
            return content.applications[index]
        }
        var content = known
        var problem = "no display at \(frame)"
        // What was known can be from before the displays changed or slept, as on 2026-12-09 when the
        // banner came as the display woke, or from before the menu bar's app started again: asked
        // again, a few times while a display wakes, well within the time the banner takes to come.
        for attempt in 0..<BannerCover.askings where (display(in: content) == nil || menuBar(in: content) == nil) && lock.withLock({ !stopped }) {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            do {
                content = try await BannerCover.askContent()
                problem = display(in: content) == nil ? "no display at \(frame)" : "the menu bar's app unknown, so the banner would be in the picture"
            } catch {
                problem = "\(error)"
            }
        }
        // Without the menu bar's app to leave out, the cover would show the banner: left uncovered.
        guard let content, let display = display(in: content), let menuBar = menuBar(in: content) else {
            if lock.withLock({ !stopped }) { failed?(problem) }
            return
        }
        let filter = SCContentFilter(display: display, excludingApplications: [menuBar], exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = strip.offsetBy(dx: -frame.minX, dy: -frame.minY)
        configuration.width = Int((strip.width * scale).rounded())
        configuration.height = Int((strip.height * scale).rounded())
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        if let colorSpace { configuration.colorSpaceName = colorSpace }
        var failedInARow = 0
        while lock.withLock({ !stopped }) {
            let began = ContinuousClock.now
            do {
                show(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration))
                failedInARow = 0
            } catch {
                failedInARow += 1
                // The first picture failing leaves nothing to cover with; later ones, the last stays.
                if !hasPicture || failedInARow >= Self.failures {
                    if lock.withLock({ !stopped }) { failed?("\(error)") }
                    return
                }
            }
            let next = began + Self.every
            if ContinuousClock.now < next { try? await Task.sleep(until: next) }
        }
    }

    private func show(_ image: CGImage) {
        let first: Bool = lock.withLock {
            guard !stopped else { return false }
            still = image
            pictureCount += 1
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in layers { layer.contents = image }
            CATransaction.commit()
            return pictureCount == 1
        }
        if first { pictured?() }
    }

    func stop() {
        lock.withLock {
            stopped = true
            layers = []
            still = nil
        }
    }
}

/// Bytes from log, read off the main thread, cut into lines.
private final class LineBuffer: @unchecked Sendable {
    private var pending = Data()
    func lines(adding chunk: Data) -> [Data] {
        pending.append(chunk)
        var lines: [Data] = []
        while let end = pending.firstIndex(of: 0x0A) {
            lines.append(Data(pending[pending.startIndex..<end]))
            pending.removeSubrange(pending.startIndex...end)
        }
        return lines
    }
}
