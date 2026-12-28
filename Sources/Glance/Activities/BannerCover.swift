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
/// in 1.5 s). So each is covered instead, where the notch is to say it (see `covers`), by a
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
/// on 2026-12-09), or the sound and the brightness, whose banner stays a second after each press of
/// their keys, each logged as `Did present banner of type …`, and is covered as long. A banner hangs
/// under the Sound item in the menu bar, or in the middle of the display (a device's seen in both on
/// 2026-12-04, the sound's under Sound on 2026-12-10, where it showed a moment before its window was
/// found, as only the middle was covered for it), so both places are covered until the banner's own
/// window says where it is; then only the window is, until it's gone. Without Screen Recording or
/// Accessibility nothing is covered, as before.
@MainActor
final class BannerCover {
    static let shared = BannerCover()

    /// Each banner covered, how soon and for how long:
    /// `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "bannerCover"'`.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "bannerCover")
    nonisolated static let predicate =
        #"(process == "audioaccessoryd" AND (eventMessage BEGINSWITH "PostingBanner: Type" OR eventMessage BEGINSWITH "Low Battery banner: "))"#
        + #" OR (process == "ControlCenter" AND (eventMessage BEGINSWITH "Did activate assertion for " OR \#(LevelWatch.presented)))"#
        + #" OR (process == "MenuBarAgent" AND eventMessage BEGINSWITH "\#(upPrefix)")"#
        + #" OR (process == "donotdisturbd" AND eventMessage BEGINSWITH "\#(focusPrefix)")"#
    /// What macOS writes as a Focus turns on or off, 107 to 143 ms ahead of Control Center's line for
    /// its banner (5 of 5, 2026-12-10 and 11), which alone comes too late for the cover's first picture.
    nonisolated static let focusPrefix = "Lifetime monitor says active assertions changed"
    /// How the menu bar's line counting the banners up starts (see `up`).
    nonisolated static let upPrefix = "Active system banner assertions did update ["
    /// Every banner the notch says too.
    nonisolated static let banners: [MenuBarBanners.Banner] = [.device, .lowBattery, .focus, .level]
    /// The menu bar's own app, whose windows are left out of the cover's picture.
    nonisolated static let menuBarAgent = "com.apple.MenuBarAgent"
    /// The banner's window as the menu bar made it on 2026-12-04, bigger than what shows in it.
    nonisolated static let bannerSize = CGSize(width: 367, height: 151)
    /// Room round a place the banner is expected, for the point it's rounded to.
    nonisolated static let margin: CGFloat = 2
    /// How long a banner has to come after it's said to: it took 290 ms on 2026-12-04.
    nonisolated static let comesWithin: Duration = .milliseconds(1500)

    private var started = false
    private var wanted = false
    private var reader: LogFeed.Reader?
    private var restart: Task<Void, Never>?
    /// What ScreenCaptureKit knows of the screen, fetched ahead, as it takes a while.
    private var content: SCShareableContent?

    /// The banner being covered, from when it's said to come until it's gone, and what it is.
    private var current: Covering?
    private var kind: MenuBarBanners.Banner?
    /// With more than one display, the others covered too (see `displaysCovered`).
    private var spares: [Covering] = []
    /// Every display covered now, the one expected first.
    private var coverings: [Covering] { (current.map { [$0] } ?? []) + spares }
    private var nextNumber = 0

    // MARK: Following audioaccessoryd

    /// Covers each banner from now on, where the notch is to say it (see `covers`).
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

    /// Whether macOS's banner of a kind is covered: with the notch on and that kind shown there. Set to
    /// the menu bar, its banner is the only place it shows: covered then too, the sound's and the
    /// brightness's showed nowhere (the user, 2026-12-12). A kind the notch has nothing for, nil, is
    /// covered unless `Menu Bar` is chosen, as the user wants no banner beside the notch (2026-12-11).
    nonisolated static func covers(_ kind: MenuBarBanners.Banner?, defaults: UserDefaults = .standard, atBench: Bool = ActivityBench.scene != nil) -> Bool {
        if let kind { return MenuBarBanners.hides(kind, defaults: defaults, atBench: atBench) }
        return defaults.bool(forKey: Preferences.notchEnabled) && LiveActivityPlace.current(in: defaults) != .menuBar
    }

    private func update() {
        let on = Self.covers(nil) || Self.banners.contains { Self.covers($0) }
        if on { LevelKeys.shared.start() }
        // Chosen for the menu bar while it shows: it's macOS's from then.
        if current != nil, !Self.covers(kind) { finish("shown in the menu bar now") }
        guard on != wanted else { return }
        wanted = on
        if on {
            launch()
            fetchContent()
            findItems()
        } else {
            end()
            content = nil
        }
    }

    private func launch() {
        guard wanted, reader == nil else { return }
        let buffer = LogLines()
        let reader = LogFeed.shared.read(.banners) { chunk in
            let messages = buffer.lines(adding: chunk).compactMap(Self.message)
            let up = messages.compactMap(Self.up).last
            defer { if let up { DispatchQueue.main.async { MainActor.assumeIsolated { BannerCover.shared.shows(up.banner, up.name) } } } }
            let announced = messages.compactMap(Self.announced)
            let renewed = messages.contains(where: Self.renews)
            guard !announced.isEmpty || renewed else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for banner in announced { BannerCover.shared.said(banner.banner, banner.name) }
                    if renewed { BannerCover.shared.renew() }
                }
            }
        } ended: {
            BannerCover.shared.ended()
        }
        guard let reader else { return scheduleRestart() }
        self.reader = reader
        Self.log.notice("Following audioaccessoryd's banners")
    }

    private func end() {
        restart?.cancel()
        reader?.stop()
        reader = nil
    }

    /// log stopped on its own: it's started again, as banners would go uncovered meanwhile.
    private func ended() {
        reader = nil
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
        guard wanted, ScreenCapture.isAllowed else { return }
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
    /// Center's; nil for any other. Every banner is told (see `covers`), those asking for something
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
        if let level = LevelKind.allCases.first(where: { content.hasPrefix($0.banner + "(") }) { return (.level, level.rawValue) }
        guard let kind = content.range(of: "SystemBannerContent(") else { return nil }
        return (nil, String(content[..<kind.lowerBound]))
    }

    /// A key pressed again while the sound's or the brightness's banner shows, which Control Center
    /// writes for every press: `Did present banner of type VolumeSystemBannerContent: true`. Each
    /// keeps the banner up a second more, so its cover stays as long.
    nonisolated static func renews(_ message: String) -> Bool {
        let prefix = "Did present banner of type "
        guard message.hasPrefix(prefix) else { return false }
        let rest = message.dropFirst(prefix.count)
        return LevelKind.allCases.contains { rest == "\($0.banner): true" }
    }

    /// The level's banner covered stays as long as it's said to again.
    private func renew() {
        for covering in coverings { covering.renew() }
    }

    /// What a banner up now is called, by the menu bar's own count of them, which it writes as one
    /// starts, as it changes while it shows, and as the last one goes:
    /// `Active system banner assertions did update [1]: […, accessibilityIdentifier: Optional("volume-system-banner"), …]`.
    /// A Focus's is about to be as macOS writes of the change. Nil for any other line, and when none is
    /// up.
    nonisolated static func up(_ message: String) -> (banner: MenuBarBanners.Banner?, name: String)? {
        if message.hasPrefix(focusPrefix) { return (.focus, "a Focus") }
        guard message.hasPrefix(upPrefix), let count = Int(message.dropFirst(upPrefix.count).prefix { $0.isNumber }), count > 0 else { return nil }
        guard let name = message.range(of: #"accessibilityIdentifier: Optional(""#) else { return (nil, "a banner") }
        let identifier = String(message[name.upperBound...].prefix { $0 != "\"" })
        return (kind(of: identifier), identifier)
    }

    /// What a banner is, by its identifier: a listening mode's is a device's too, as Control Center's
    /// line for it is taken (see `announced`).
    nonisolated static func kind(of identifier: String) -> MenuBarBanners.Banner? {
        identifier == "listening-mode-system-banner" ? .device : MenuBarBanners.Banner(identifier: identifier)
    }

    /// A banner is up, by the menu bar's count or its window just made: its cover stays, and is put
    /// up again if there's none. On 2026-12-12 the sound's banner was said to come in the very moment
    /// the last one's cover came down, and showed for 5 s, pressed again and again, with nothing to
    /// bring the cover back.
    func shows(_ kind: MenuBarBanners.Banner?, _ name: String) {
        guard Self.covers(kind) else { return }
        if current != nil { renew() } else { said(kind, name) }
    }

    /// A banner is about to be asked for: told once it's covered, or won't be.
    func cover(ahead kind: MenuBarBanners.Banner?, _ name: String, then: @escaping () -> Void) {
        shows(kind, name)
        let all = coverings
        guard !all.isEmpty else { return then() }
        // Every display it may come on, covered.
        var left = all.count
        for covering in all {
            covering.whenCovered {
                left -= 1
                if left == 0 { then() }
            }
        }
    }

    /// Whether a banner can be covered at all.
    var canCover: Bool { AXIsProcessTrusted() && (content != nil || ScreenCapture.isAllowed) }

    private func said(_ kind: MenuBarBanners.Banner?, _ name: String) {
        guard Self.covers(kind) else {
            // It takes the place of the one covered, and is to be seen.
            finish("one for the menu bar came")
            return
        }
        guard AXIsProcessTrusted() else {
            Self.log.notice("Banner for \(name, privacy: .public) not covered: no Accessibility")
            return
        }
        // What ScreenCaptureKit knows is only had with Screen Recording: asking again takes 17 ms.
        guard content != nil || ScreenCapture.isAllowed else {
            Self.log.notice("Banner for \(name, privacy: .public) not covered: no Screen Recording")
            return
        }
        self.kind = kind
        cover(name)
    }

    // MARK: Where the banner goes

    /// Where the banner is expected, in screen points from the top left of the main display: under
    /// one of macOS's items in the menu bar, from the first of them to the display's edge, and in the
    /// middle of their display, where it went on 2026-12-04 at 14:01 though Sound was in the menu bar.
    /// A device's and the sound's hang under Sound, the brightness's and a Focus's under Control
    /// Center, the Mac's low battery under Battery (the menu bar's log, 2026-12-12). Without any item,
    /// the middle of the display the menu bar's on.
    nonisolated static func expected(items: [CGRect], displays: [CGRect], menuBarHeight: (CGRect) -> CGFloat, size: CGSize = bannerSize)
        -> [CGRect]
    {
        func holds(_ display: CGRect, _ item: CGRect) -> Bool { display.contains(CGPoint(x: item.midX, y: item.midY)) }
        // The item's own frame stops short of the menu bar's bottom, where the banner starts.
        guard let display = items.lazy.compactMap({ item in displays.first { holds($0, item) } }).first ?? displays.first else { return [] }
        let top = display.minY + menuBarHeight(display)
        let middle = CGRect(x: (display.midX - size.width / 2).rounded(.down), y: top, width: size.width, height: size.height)
        guard let first = items.filter({ holds(display, $0) }).map(\.midX).min() else { return [middle] }
        let x = min(max((first - size.width / 2).rounded(.down), display.minX), display.maxX - size.width)
        let under = CGRect(x: x, y: top, width: display.maxX - x, height: size.height)
        return under.contains(middle) ? [under] : [under, middle]
    }

    /// macOS's own items in the menu bar, by Accessibility. Their elements are kept: found again, they
    /// take about 100 ms of the time there is before the banner shows, read again, a few. `anew` finds
    /// them again, as one may have been added.
    nonisolated static func items(anew: Bool = false) -> [CGRect] {
        let kept = anew ? [] : itemElements.withLockUnchecked { $0 }
        let frames = kept.compactMap(frame)
        if !kept.isEmpty, frames.count == kept.count { return frames }
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgent).first?.processIdentifier else {
            return []
        }
        let app = AXUIElementCreateApplication(agent)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let bar = SystemNotices.value(app, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        let found = SystemNotices.findAll(in: bar as! AXUIElement) {
            (SystemNotices.value($0, "AXIdentifier") as? String)?.hasPrefix("com.apple.menuextra.") == true
        }.filter { frame(of: $0) != nil }
        itemElements.withLockUnchecked { $0 = found }
        return found.compactMap(frame)
    }

    nonisolated private static let itemElements = OSAllocatedUnfairLock<[AXUIElement]>(uncheckedState: [])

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

    /// A window on the screen: the window server's number for it, its app, its level and its place.
    struct Shown: Equatable {
        var id: CGWindowID
        var app: pid_t
        var level: Int
        var frame: CGRect
    }

    /// The windows on the screen now, or every one there is.
    nonisolated static func shownWindows(orNot: Bool = false) -> [Shown] {
        let windows = CGWindowListCopyWindowInfo(orNot ? [.optionAll] : [.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.compactMap { info in
            guard let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value, let app = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                let level = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, let bounds = info[kCGWindowBounds as String],
                let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary)
            else { return nil }
            return Shown(id: id, app: app, level: level, frame: frame)
        }
    }

    /// Those drawn over a cover here, to be left out of its picture: they show over it as they are
    /// already. Recording part of the screen, macOS dims the rest from above everything; pictured too,
    /// the dimming fell on the cover twice, and it stood out as a black square over the microphone's
    /// pill (the user, 2026-12-21).
    nonisolated static func over(_ area: CGRect, among windows: [Shown], own: pid_t = getpid()) -> [Shown] {
        windows.filter { $0.level > CoverLevel.value && $0.app != own && $0.frame.intersects(area) }
    }

    /// The apps with windows over a cover here and none under it, which are left out whole.
    nonisolated static func appsOver(_ area: CGRect, among windows: [Shown], own: pid_t = getpid()) -> Set<pid_t> {
        let over = Set(over(area, among: windows, own: own).map(\.app))
        return over.subtracting(windows.filter { $0.level <= CoverLevel.value }.map(\.app))
    }

    /// The strip under the menu bar of the main display pictured for a while as a banner's cover
    /// pictures it, with no cover shown: how many pictures came. For the test that no capture pill
    /// comes with them.
    static func pictureStrip(for duration: Duration) async -> Int {
        guard let display = displays().first else { return 0 }
        let strip = CGRect(x: display.minX, y: display.minY + menuBarHeight(display), width: display.width, height: bannerSize.height + margin)
        let mirror = Mirror(strip: strip, display: display)
        let agent = NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgent).first?.processIdentifier
        let picturing = Task.detached(priority: .userInitiated) { await mirror.start(content: nil, display: display, menuBar: agent, keeping: []) }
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

    /// Whether a window of the menu bar's is a banner: hanging from the menu bar, and no taller than the
    /// strip. It's centered under its item, so it can hang past the display's edge: under Control
    /// Center at x 1352 on a display 1512 wide, it ends at 1535, and wasn't taken for a banner until
    /// 2026-12-12, so the brightness's and a Focus's showed. Moved out of sight for a moment, as
    /// `MenuBarBanners` does, it isn't one.
    nonisolated static func isBanner(_ frame: CGRect, in strip: CGRect) -> Bool {
        abs(frame.minY - strip.minY) <= 3 && frame.maxY <= strip.maxY + 4 && frame.width < strip.width / 2
            && (strip.minX...strip.maxX).contains(frame.midX)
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

        /// As one's said to come, with the menu bar's windows then: those as wide as a banner aren't
        /// left out, as it may be up already, or moved out of sight for a moment (see `MenuBarBanners`).
        init(before windows: [(id: CGWindowID, frame: CGRect)], strip: CGRect) {
            self.init(existing: Set(windows.filter { abs($0.frame.width - BannerCover.bannerSize.width) > 2 }.map(\.id)), strip: strip)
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

    /// Covers a banner said to come wherever it may hang (see `expected`), on every display it may
    /// come on (see `displaysCovered`), until its window says where it is. One said while another's
    /// covered may come anywhere, so it's all covered again at once.
    private func cover(_ name: String) {
        let displays = Self.displays()
        let own = Self.ownDisplay(for: name, among: displays, builtIn: Self.builtInDisplay())
        // The display the items were on last, as the picture can't wait for them to be read again.
        let guess = lastDisplay.flatMap { last in displays.first { $0 == last } } ?? displays.first
        let said = ContinuousClock.now
        var fetches = content == nil
        for display in Self.displaysCovered(own: own, guess: guess, among: displays) {
            if let covering = coverings.first(where: { $0.display == display }) {
                covering.expect()
                place(covering, for: name, again: true)
                continue
            }
            nextNumber += 1
            // The display's whole width, as tall as the banner: any place along it can be covered at once.
            let top = display.minY + Self.menuBarHeight(display)
            let strip = CGRect(x: display.minX, y: top, width: display.width, height: Self.bannerSize.height + Self.margin)
            let covering = Covering(
                number: nextNumber, name: name, strip: strip, display: display, said: said, pinned: own != nil || displays.count > 1)
            if current == nil { current = covering } else { spares.append(covering) }
            covering.start(content: content)
            if fetches {
                fetchContent()
                fetches = false
            }
            place(covering, for: name, again: false)
        }
    }

    /// The displays a banner's covered on, from when it's said to come until it's gone: its own, if
    /// it has one, or every display, the one the menu bar's items were last on first. The menu bar
    /// asks for the sound's banner, and others, for no display (`targetDisplayID: nil` in its log),
    /// shows it where it chooses and moves it as another display takes focus: on 2026-12-18, the user
    /// moving between two displays, it came or moved to the one the cover wasn't on three times in a
    /// minute, and showed there uncovered, once for 5 s.
    nonisolated static func displaysCovered(own: CGRect?, guess: CGRect?, among displays: [CGRect]) -> [CGRect] {
        if let own { return [own] }
        guard let guess else { return [] }
        return [guess] + displays.filter { $0 != guess }
    }

    /// Whether a banner was found under another display's cover than this one. Up there, it can be
    /// moved here: macOS moves a banner showing to the display taking focus (on 2026-12-18 at
    /// 18:33:54, the sound's, a second and a half after it came).
    fileprivate func found(besides covering: Covering) -> Bool {
        coverings.contains { $0 !== covering && $0.hasFound }
    }

    /// The places a banner's expected, covered: the middle at once, and under the menu bar's items once
    /// they're read, which takes a few milliseconds. On another display than the one pictured, that
    /// one is pictured instead.
    private func place(_ covering: Covering, for name: String, again: Bool) {
        let strip = covering.strip
        let display = covering.display
        let top = strip.minY
        for place in Self.expected(items: [], displays: [display], menuBarHeight: { _ in top - display.minY }) { covering.add(place) }
        let displays = Self.displays()
        let heights = displays.map { Self.menuBarHeight($0) }
        let pinned = covering.pinned
        Task.detached(priority: .userInitiated) {
            let read = Self.items()
            let on = displays.first { display in read.contains { display.contains(CGPoint(x: $0.midX, y: $0.midY)) } }
            // Pinned to a display the menu bar isn't in focus on, its items are where they are on that
            // one's, as far from its right edge.
            let items = pinned ? on.map { Self.items(read, from: $0, to: display) } ?? [] : read
            let places = Self.expected(items: items, displays: pinned ? [display] : displays) { display in
                heights[displays.firstIndex(of: display) ?? 0]
            }
            await MainActor.run {
                let cover = BannerCover.shared
                if let on {
                    cover.lastDisplay = on
                    if on != display, !pinned, cover.current === covering {
                        cover.finish("the menu bar's items are on another display")
                        cover.cover(name)
                        return
                    }
                }
                let shown = places.filter { strip.contains($0) }
                for place in shown { covering.add(place) }
                Self.log.notice(
                    "Banner for \(name, privacy: .public) said to come\(again ? " while one's covered" : "", privacy: .public): covering \(shown.map { "\($0)" }.joined(separator: " and "), privacy: .public)"
                )
            }
        }
    }

    /// The display the menu bar's items were last on.
    private var lastDisplay: CGRect?

    /// The display a banner comes on whichever display is in focus, if there's more than one: the
    /// display brightness's, on the Mac's own display, whose brightness its keys change. On
    /// 2026-12-16, with another display in focus or not, 13 of 13 came there.
    nonisolated static func ownDisplay(for name: String, among displays: [CGRect], builtIn: CGRect?) -> CGRect? {
        guard name == LevelKind.display.rawValue, displays.count > 1, let builtIn, displays.contains(builtIn) else { return nil }
        return builtIn
    }

    /// The Mac's own display, in screen points from the top left of the main display.
    nonisolated static func builtInDisplay() -> CGRect? {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.first { CGDisplayIsBuiltin($0) != 0 }.map(CGDisplayBounds)
    }

    /// The menu bar's items on one display, where they are on another's: as far from its right edge
    /// and its top, as every display's menu bar shows the same items from the right.
    nonisolated static func items(_ items: [CGRect], from display: CGRect, to other: CGRect) -> [CGRect] {
        guard display != other else { return items }
        return items.map { $0.offsetBy(dx: other.maxX - display.maxX, dy: other.minY - display.minY) }
    }

    /// The menu bar's items found ahead, for the next banner's sake.
    private func findItems() {
        Task.detached(priority: .utility) {
            guard let item = Self.items(anew: true).first else { return }
            let display = Self.displays().first { $0.contains(CGPoint(x: item.midX, y: item.midY)) }
            await MainActor.run { if let display { BannerCover.shared.lastDisplay = display } }
        }
    }

    fileprivate func finish(_ why: String, of covering: Covering? = nil) {
        let closing = coverings.filter { covering == nil || $0 === covering }
        guard !closing.isEmpty else { return }
        spares.removeAll { spare in closing.contains { $0 === spare } }
        if let current, closing.contains(where: { $0 === current }) { self.current = spares.isEmpty ? nil : spares.removeFirst() }
        for each in closing { each.close(why) }
        if current == nil { findItems() }
    }
}

/// One banner covered: the picture of the strip it goes in and the windows showing it.
@MainActor
final class Covering {
    let number: Int
    let name: String
    /// The display's strip under the menu bar the banner shows in, in screen points.
    let strip: CGRect
    let display: CGRect
    let said: ContinuousClock.Instant
    /// When a banner was last said to come or to show, and when the one still to be made was said to
    /// come, none once it's made. Changed on the main thread only, and read off it.
    nonisolated private let word: OSAllocatedUnfairLock<(last: ContinuousClock.Instant, awaited: ContinuousClock.Instant?)>
    private var covers: [Cover] = []
    /// Told once the covers are up, or won't be.
    private var untilCovered: [() -> Void] = []
    /// Where the banners were found: the covers are kept to these once none's expected elsewhere.
    private var found: [CGRect] = []
    private let mirror: Mirror
    private var watching: Task<Void, Never>?
    private var shownAfter: Duration?
    /// Over: nothing's covered any more, whatever comes late.
    private var closed = false

    /// Kept to its display, wherever the menu bar's in focus (see `BannerCover.ownDisplay` and
    /// `BannerCover.displaysCovered`).
    let pinned: Bool
    /// Whether a banner's window was found under it.
    var hasFound: Bool { !found.isEmpty }

    fileprivate init(number: Int, name: String, strip: CGRect, display: CGRect, said: ContinuousClock.Instant, pinned: Bool = false) {
        self.pinned = pinned
        self.number = number
        self.name = name
        self.strip = strip
        self.display = display
        self.said = said
        word = OSAllocatedUnfairLock(initialState: (said, said))
        mirror = Mirror(strip: strip, display: display)
    }

    /// Said to show still.
    func renew() {
        word.withLock { $0.last = .now }
    }

    /// Another banner said to come.
    func expect() {
        word.withLock { $0 = (.now, .now) }
    }

    /// Whether one said to come, or to show, a moment ago may not be on the screen yet.
    nonisolated private var waits: Bool { ContinuousClock.now - word.withLock { $0.last } < BannerCover.comesWithin }

    /// The part of the strip that covers a place.
    private func area(covering place: CGRect) -> CGRect {
        let rect = place.insetBy(dx: -BannerCover.margin, dy: 0)
        return CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + BannerCover.margin).intersection(strip).integral
    }

    /// A place covered, kept inside the strip; `alone` by a cover of its own, though a bigger one holds
    /// it already.
    func add(_ place: CGRect, alone: Bool = false) {
        guard !closed else { return }
        let area = area(covering: place)
        guard !area.isNull, !covers.contains(where: { alone ? $0.area == area : $0.area.contains(area) }) else { return }
        let cover = Cover(area: area, strip: strip, mirror: mirror)
        covers.append(cover)
        if mirror.hasPicture { cover.show() }
    }

    func start(content: SCShareableContent?) {
        // A banner up already is covered too, as when what it's said by comes late.
        var banners = BannerCover.Banners(before: Self.menuBarWindows(), strip: strip)
        for frame in banners.read(Self.menuBarWindows()).new {
            found.append(frame)
            add(frame, alone: true)
        }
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
        let own = Mirror.ownWindows()
        Task.detached(priority: .userInitiated) { await mirror.start(content: content, display: display, menuBar: agent, keeping: own) }
        guard let agent else {
            BannerCover.shared.finish("no menu bar", of: self)
            return
        }
        // Off the main thread, which may be drawing: the menu bar's windows are read every 10 ms while
        // one's to be made, and less often while it shows, for as long as it does.
        watching = Task.detached(priority: .userInitiated) { [self, banners] in
            var banners = banners
            var missing = 0
            while !Task.isCancelled {
                let read = banners.read(Self.menuBarWindows(of: agent))
                for frame in read.new { await MainActor.run { self.seen(frame) } }
                let awaited = word.withLock { $0.awaited }
                if let awaited, ContinuousClock.now - awaited >= BannerCover.comesWithin { await MainActor.run { self.late(awaited) } }
                missing = read.showing || waits ? 0 : missing + 1
                if missing >= 2 {
                    if await MainActor.run(body: { self.over() }) { return }
                    missing = 0
                }
                try? await Task.sleep(for: .milliseconds(awaited == nil ? 50 : 10))
            }
        }
    }

    /// Nothing shows any more: uncovered, unless another was said to come or to show meanwhile, which
    /// only happens on the main thread, as this does.
    private func over() -> Bool {
        guard !closed else { return true }
        guard !waits else { return false }
        BannerCover.shared.finish(found.isEmpty ? "no banner came" : "banner gone", of: self)
        return true
    }

    /// The one said to come wasn't made: where it was expected is left, unless it came on another
    /// display, from where it can be moved here (see `BannerCover.found(besides:)`).
    private func late(_ awaited: ContinuousClock.Instant) {
        guard !closed, word.withLock({ word in
            guard word.awaited == awaited else { return false }
            word.awaited = nil
            return true
        }) else { return }
        if found.isEmpty, BannerCover.shared.found(besides: self) { return }
        trim()
    }

    /// The first picture: the covers go up.
    private func pictured() {
        guard !closed, shownAfter == nil else { return }
        let after = ContinuousClock.now - said
        shownAfter = after
        for cover in covers { cover.show() }
        CATransaction.flush()
        tellCovered()
        BannerCover.log.notice("Banner \(self.number, privacy: .public) covered \(Self.ms(after), privacy: .public) after it was said to come")
    }

    func whenCovered(_ then: @escaping () -> Void) {
        if closed || shownAfter != nil { then() } else { untilCovered.append(then) }
    }

    private func tellCovered() {
        let told = untilCovered
        untilCovered = []
        for tell in told { tell() }
    }

    /// Where a banner really is: covered there, and nowhere else but where others were found, as one
    /// can take another's place.
    private func seen(_ frame: CGRect) {
        guard !closed else { return }
        let another = !found.isEmpty
        found.append(frame)
        add(frame, alone: true)
        word.withLock { $0.awaited = nil }
        trim()
        BannerCover.log.notice(
            "Banner \(self.number, privacy: .public)\(another ? ", another," : "", privacy: .public) made at \("\(frame)", privacy: .public), \(Self.ms(.now - self.said), privacy: .public) after it was said to come"
        )
    }

    /// Only where banners were found stays covered: places away from them are left at once, and a wide
    /// one over them once their own covers have surely been drawn, so nothing shows in between.
    private func trim() {
        let areas = found.map(area(covering:))
        drop { cover in !areas.contains(where: cover.area.intersects) }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self, !self.closed, self.word.withLock({ $0.awaited }) == nil else { return }
            let areas = self.found.map(self.area(covering:))
            self.drop { cover in !areas.contains(cover.area) }
        }
    }

    private func drop(_ left: (Cover) -> Bool) {
        covers.removeAll { cover in
            guard left(cover) else { return false }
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
        tellCovered()
        let shown = shownAfter.map { "covered after \(Self.ms($0))" } ?? "never covered"
        BannerCover.log.notice(
            "Banner \(self.number, privacy: .public) for \(self.name, privacy: .public) on the display at \("\(self.display.origin)", privacy: .public): \(why, privacy: .public), \(shown, privacy: .public), for \(Self.ms(.now - self.said), privacy: .public), \(self.mirror.pictures, privacy: .public) pictures"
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

/// A window above the banner showing its part of the strip's picture. While one's up, the notch is
/// above it, as it may be opening in the same place (see `NotchPanel.overCovers`).
@MainActor
final class Cover {
    static let level = CoverLevel.value
    /// How many are up.
    private static var up = 0 {
        didSet { if (up > 0) != (oldValue > 0) { NotchPanel.overCovers(up > 0) } }
    }

    let area: CGRect
    private var isUp = false
    private let window: NSPanel
    private let image = CALayer()
    private let mirror: Mirror

    init(area: CGRect, strip: CGRect, mirror: Mirror) {
        self.area = area
        self.mirror = mirror
        window = NSPanel(contentRect: BannerCover.flipped(area), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Self.level)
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
        if !isUp {
            isUp = true
            Self.up += 1
        }
        window.orderFrontRegardless()
    }

    func close() {
        mirror.remove(image)
        window.orderOut(nil)
        window.close()
        guard isUp else { return }
        isUp = false
        Self.up -= 1
    }
}

/// Pictures of the strip, without the menu bar's windows nor the notch, which is above the covers and
/// would show in them a moment late (seen 2026-12-19, as a timer ended), taken one after another and
/// given to each cover's layer as they come, off the main thread, which may be drawing. Still pictures, never a
/// stream: macOS shows its screen-capture pill in the menu bar for as long as an app streams the
/// screen, from about 0.3 s in, as Control Center opens an "AV" session for it (`audioVideoLA` in its
/// log), so the stream that showed each banner's cover until 2026-12-10 put that pill up beside every
/// banner it covered (the user saw it as AirPods connected). A still picture opens no such session:
/// 100 taken back to back, 4.5 s of them, lit nothing (measured 2026-12-10), and the strip comes in
/// about 65 ms (the main display's whole width).
final class Mirror: @unchecked Sendable {
    let strip: CGRect
    let scale: CGFloat
    private let lock = NSLock()
    private var layers: [CALayer] = []
    private var stopped = false
    private var still: CGImage?
    private var pictureCount = 0
    var pictured: (@Sendable () -> Void)?
    var failed: (@Sendable (String) -> Void)?

    var hasPicture: Bool { lock.withLock { pictureCount > 0 } }
    var isStopped: Bool { lock.withLock { stopped } }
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

    /// Glance's other windows on the screen, as its settings: they're in the pictures. A window
    /// can answer with a number that isn't the window server's, 2³² (seen in four crashes on
    /// 2026-12-20), which no window has: it's left out, never turned into an id.
    @MainActor static func ownWindows() -> [CGWindowID] {
        (NSApp?.windows ?? []).filter { $0.isVisible && !($0 is NotchPanel) && $0.sharingType != .none && $0.windowNumber > 0 }
            .compactMap { CGWindowID(exactly: $0.windowNumber) }
    }

    /// `keeping`: Glance's own windows to be in the pictures (see `ownWindows`).
    func start(content known: SCShareableContent?, display frame: CGRect, menuBar pid: pid_t?, keeping: [CGWindowID]) async {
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
        // One of Glance's own windows opened since isn't known, and would be left out with the notch.
        func knowsOwn(_ content: SCShareableContent?) -> Bool { Set(keeping).isSubset(of: content?.windows.map(\.windowID) ?? []) }
        // Drawn over the cover already (see `BannerCover.over`).
        let over = BannerCover.appsOver(strip, among: BannerCover.shownWindows())
        func knowsOver(_ content: SCShareableContent?) -> Bool { over.isSubset(of: content?.applications.map(\.processID) ?? []) }
        var content = knowsOwn(known) && knowsOver(known) ? known : nil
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
        let filter = SCContentFilter(
            display: display, excludingApplications: [menuBar] + content.applications.filter { $0.processID == getpid() || over.contains($0.processID) },
            exceptingWindows: content.windows.filter { keeping.contains($0.windowID) })
        // A screenshot's own configuration, not a stream's: with that one, a picture of a display has no
        // window's shadow, nor the light line around each window that macOS draws with it, whatever it's
        // asked for. The cover then turned that line dark at the top of the app in front, which the user
        // saw as a black bar under the menu bar (found 2026-12-12). This one's is the screen, to the pixel.
        let configuration = SCScreenshotConfiguration()
        configuration.sourceRect = strip.offsetBy(dx: -frame.minX, dy: -frame.minY)
        configuration.width = Int((strip.width * scale).rounded())
        configuration.height = Int((strip.height * scale).rounded())
        configuration.showsCursor = false
        configuration.ignoreShadows = false
        configuration.dynamicRange = .sdr
        var failedInARow = 0
        while lock.withLock({ !stopped }) {
            let began = ContinuousClock.now
            do {
                let output = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
                guard let image = output.sdrImage else { throw CocoaError(.featureUnsupported) }
                show(image)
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

/// The level every cover is at, above the menu bar, its banners and the notch.
enum CoverLevel {
    static let value = Int(CGWindowLevelForKey(.screenSaverWindow))
}
