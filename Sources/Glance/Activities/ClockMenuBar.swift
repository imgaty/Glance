//
//  ClockMenuBar.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import AppKit
import ApplicationServices
import Combine
import ScreenCaptureKit

/// Clock's Live Activity in macOS 27.3's menu bar, as MenuBarAgent tells Accessibility (read
/// 2026-12-19, a stopwatch and a timer running on two displays). Its pill, `live-activity-pill-
/// com.apple.ClockAngel`, holds the time: a timer's names its text `remaining-time` while it runs, a
/// stopwatch's names it nothing, an alarm's has the symbol `alarm.fill`, or `zzz` snoozed. Pressed, or as a timer
/// ends, it opens a card, a group whose identifier is the timer's own in Clock, with its buttons:
/// `Pause` and `Cancel` while it runs, and `Dismiss` once it's over, when the card closes by itself
/// and the pill stays at zero until it's dismissed. No notification shows for it any more.
enum ClockMenuBar {
    static let pillName = "live-activity-pill-com.apple.ClockAngel"
    static let cardSubrole = "AXLiveActivity"

    /// `other`: a stopwatch, or a timer on its way out.
    enum Kind: Equatable { case timer, alarm, other }

    struct Pill: Equatable {
        let frame: CGRect
        let kind: Kind
    }

    /// What a pill shows, by its symbols' names and its texts'.
    static func kind(symbols: Set<String>, texts: Set<String>) -> Kind {
        if !symbols.isDisjoint(with: ["alarm.fill", "zzz"]) { return .alarm }
        return texts.contains("remaining-time") ? .timer : .other
    }

    /// Clock's pills, on every display's menu bar.
    static func pills() -> [Pill] { elements().pills.compactMap(pill) }

    private static func pill(of item: AXUIElement) -> Pill? {
        var frame = SharingPillCover.frame(of: item) ?? .null
        var symbols: Set<String> = [], texts: Set<String> = []
        for element in SystemNotices.findAll(in: item, where: { _ in true }) {
            if let inner = SharingPillCover.frame(of: element) { frame = frame.union(inner) }
            guard let name = SystemNotices.value(element, kAXIdentifierAttribute) as? String else { continue }
            switch SystemNotices.value(element, kAXRoleAttribute) as? String {
            case kAXImageRole: symbols.insert(name)
            case kAXStaticTextRole: texts.insert(name)
            default: break
            }
        }
        return frame.isNull ? nil : Pill(frame: frame, kind: kind(symbols: symbols, texts: texts))
    }

    /// What a timer's card calls the button that dismisses it once it's over, which stops its sound and
    /// takes it out of the menu bar.
    static let dismiss = "Dismiss"

    /// Presses a button on the card of the timer with this identifier in Clock. If it's closed, it's
    /// opened first, by its pill, if `opening`. Whether it was pressed.
    static func press(_ button: String, timer id: String, opening: Bool) async -> Bool {
        var found = elements()
        if press(button, timer: id, in: found.cards) { return true }
        // The timer's own pill, or one that may be.
        let kinds = opening ? found.pills.map { ($0, pill(of: $0)?.kind) } : []
        guard let pill = kinds.first(where: { $0.1 == .timer })?.0 ?? kinds.first(where: { $0.1 == .other })?.0,
            AXUIElementPerformAction(pill, kAXPressAction as CFString) == .success
        else { return false }
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(100))
            found = elements()
            if press(button, timer: id, in: found.cards) { return true }
        }
        return false
    }

    private static func press(_ button: String, timer id: String, in cards: [AXUIElement]) -> Bool {
        for card in cards {
            let all = SystemNotices.findAll(in: card) { _ in true }
            let named = { (name: String) in all.first { (SystemNotices.value($0, kAXIdentifierAttribute) as? String)?.caseInsensitiveCompare(name) == .orderedSame } }
            guard named(id) != nil, let button = named(button) else { continue }
            return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        }
        return false
    }

    /// Whether a card's open here, under the menu bar.
    static func showsCard(in area: CGRect) -> Bool {
        elements().cards.contains { SharingPillCover.frame(of: $0)?.intersects(area) == true }
    }

    /// Clock's pills, one or two for each display, and the cards open under the menu bar, any app's.
    private static func elements() -> (pills: [AXUIElement], cards: [AXUIElement]) {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return ([], []) }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var roots = SystemNotices.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let bar = SystemNotices.value(app, kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() { roots.append(bar as! AXUIElement) }
        var pills: [AXUIElement] = [], cards: [AXUIElement] = []
        for item in roots.flatMap({ SystemNotices.value($0, kAXChildrenAttribute) as? [AXUIElement] ?? [] }) {
            let name = SystemNotices.value(item, kAXIdentifierAttribute) as? String
            if name == pillName {
                pills.append(item)
            } else if name?.hasPrefix(MenuBarLiveActivities.pillPrefix) != true, SystemNotices.value(item, kAXSubroleAttribute) as? String == cardSubrole {
                cards.append(item)
            }
        }
        return (pills, cards)
    }
}

/// Covers Clock's pill in the menu bar while the notch shows its timer or its stopwatch, as the
/// microphone's is (see `SharingPillCover`). The other apps' are hidden by leaving them out of the menu
/// bar altogether, but with Clock left out an alarm rings nowhere (see `MenuBarLiveActivities.kept`),
/// so its pill stays there, under a picture of what's behind it. An alarm's own pill is never covered.
@MainActor
final class ClockPillCover {
    static let shared = ClockPillCover()

    /// What the notch shows of Clock's: a timer, running, paused or just over, and the stopwatch.
    struct Shown: Equatable {
        var timer = false
        var stopwatch = false
        var any: Bool { timer || stopwatch }
    }

    /// How long a cover stays once its pill's gone, or the notch shows nothing of Clock's any more, as
    /// the pill fades out.
    nonisolated static let fadesWithin: Duration = .seconds(1)
    /// How often the pill's looked for as it comes, and for how long: it came within half a second.
    nonisolated static let comes: Duration = .milliseconds(40)
    nonisolated static let comesWithin: Duration = .seconds(4)

    private var shown = Shown()
    private var shownSince = ContinuousClock.now
    /// What ScreenCaptureKit knows of the screen, fetched as Clock starts something, ahead of its pill.
    private var content: SCShareableContent?
    private var covers: [CGDirectDisplayID: PillCover] = [:]
    private var watching: Task<Void, Never>?
    private var watches: Set<AnyCancellable> = []
    /// The timer to end next, and what covers its card (see `coverCard`).
    private var ending: (date: Date, task: Task<Void, Never>)?

    func start(clock: ClockActivity? = nil) {
        guard watches.isEmpty, ActivityBench.scene == nil else { return }
        let clock = clock ?? .shared
        clock.$timer.map { $0 != nil }.combineLatest(clock.$rang.map { $0 != nil }, clock.$stopwatch.map { $0 != nil })
            .map { Shown(timer: $0 || $1, stopwatch: $2) }
            .removeDuplicates()
            .sink { [weak self] shown in
                MainActor.assumeIsolated { self?.show(shown) }
            }
            .store(in: &watches)
        clock.$timer
            .sink { [weak self] timer in
                MainActor.assumeIsolated {
                    guard case .running(let until, _) = timer else { return self?.timerEnds(at: nil) ?? () }
                    self?.timerEnds(at: until)
                }
            }
            .store(in: &watches)
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.closeAll("Glance quit") } }
            .store(in: &watches)
        // Another Space may have another wallpaper.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.covers.values.forEach { $0.pictureNow() } } }
            .store(in: &watches)
    }

    private func show(_ shown: Shown) {
        if shown.any, !self.shown.any { fetchContent() }
        self.shown = shown
        shownSince = .now
        watch()
    }

    /// Whether a pill is covered: while the notch shows what it does. An alarm's never is, so that one
    /// the notch missed still shows somewhere.
    nonisolated static func covers(_ kind: ClockMenuBar.Kind, shown: Shown) -> Bool {
        switch kind {
        case .timer: shown.timer
        case .other: shown.any
        case .alarm: false
        }
    }

    private func fetchContent() {
        guard Self.hides else { return }
        Task { content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) }
    }

    /// Whether the menu bar's Live Activities are hidden at all, as the other apps' are.
    private static var hides: Bool {
        MenuBarLiveActivities.shared.active() && UserDefaults.standard.bool(forKey: Preferences.hideMenuBarLiveActivities)
            && AXIsProcessTrusted() && CGPreflightScreenCaptureAccess()
    }

    /// Looks for the pills while the notch shows something of Clock's or a cover's up: as they come,
    /// many times a second, then twice a second, as they move and widen.
    private func watch() {
        guard watching == nil, shown.any || !covers.isEmpty else { return }
        watching = Task { [weak self] in
            while !Task.isCancelled {
                let pills = Self.hides ? await Task.detached(priority: .userInitiated) { ClockMenuBar.pills() }.value : []
                guard let self, !Task.isCancelled else { return }
                place(pills)
                guard shown.any || !covers.isEmpty else {
                    watching = nil
                    return
                }
                let coming = ContinuousClock.now - shownSince < Self.comesWithin
                try? await Task.sleep(for: coming ? Self.comes : SharingPillCover.every)
            }
        }
    }

    private func place(_ pills: [ClockMenuBar.Pill]) {
        covers = covers.filter { !$0.value.isClosed }
        let fullScreen = SharingPillCover.fullScreenDisplays()
        for display in Set(NSScreen.screens.compactMap(\.displayNumber)).union(covers.keys) {
            let bounds = CGDisplayBounds(display)
            let pill = pills.first { bounds.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            if let pill, Self.covers(pill.kind, shown: shown), !fullScreen.contains(display) {
                // Within the menu bar: its last point shows the window under it too.
                let area = pill.frame.integral.intersection(bounds)
                if let cover = covers[display] {
                    cover.cover(area, seen: true)
                } else {
                    let cover = PillCover(display: display, bounds: bounds, area: area, seen: true, rests: true)
                    covers[display] = cover
                    cover.start(content: content)
                }
            } else if let cover = covers[display], pill?.kind == .alarm || fullScreen.contains(display) || cover.quiet > Self.fadesWithin {
                cover.close(pill == nil ? "Clock's pill is gone" : "Clock's pill is left to macOS")
                covers[display] = nil
            }
        }
    }

    // MARK: The card of a timer that ends

    /// As a timer ends, macOS 27.3 opens its card under the pill, on the display in focus, and the
    /// notch has it dismissed as it rings instead (see `ClockActivity.ringInstead`): open 150 ms later,
    /// it took 0.8 s to fold away, all of it seen (the user, 2026-12-19). Nothing keeps it from opening
    /// but leaving Clock out of the menu bar, so it's covered, from just before the timer ends.
    /// Covered that long before: it took 0.35 s to be found, pictured and up.
    nonisolated static let ahead: TimeInterval = 1
    /// How long the card's covered for while it's open: the notch has stopped trying to dismiss it by
    /// then, and it's left to say the timer's over.
    nonisolated static let answered: TimeInterval = 4.5
    /// The card's window, as WindowServer has it, in the middle under the pill: its card is 260 by 60
    /// points, and the rest is for its shadow and its spring. Far taller than the card ever is, it's
    /// covered as far down as a banner is.
    nonisolated static let cardSize = CGSize(width: 408, height: 151)

    /// Where the card opens under a pill, kept on its display.
    nonisolated static func cardArea(under pill: CGRect, on display: CGRect, menuBarHeight: CGFloat) -> CGRect {
        let middle = CGRect(origin: CGPoint(x: pill.midX - cardSize.width / 2, y: display.minY + menuBarHeight), size: cardSize)
        let kept = middle.offsetBy(dx: min(display.maxX - middle.maxX, 0) + max(display.minX - middle.minX, 0), dy: 0)
        return middle.union(kept).intersection(display).integral
    }

    /// A timer running to then, or none any more. Paused or cancelled before it ended, its card won't
    /// open; over, what covers its card goes by itself, whatever runs next.
    private func timerEnds(at date: Date?) {
        if let ending {
            if let date, abs(date.timeIntervalSince(ending.date)) < 0.05 { return }
            if ending.date.timeIntervalSinceNow > 0.1 { ending.task.cancel() }
        }
        ending = date.map { date in (date, Task { [weak self] in await self?.coverCard(endingAt: date) }) }
    }

    func coverCard(endingAt end: Date) async {
        try? await Task.sleep(for: .seconds(max(end.timeIntervalSinceNow - Self.ahead, 0)))
        guard !Task.isCancelled, Self.hides,
            let agent = NSRunningApplication.runningApplications(withBundleIdentifier: BannerCover.menuBarAgent).first?.processIdentifier
        else { return }
        let pills = await Task.detached(priority: .userInitiated) { ClockMenuBar.pills() }.value
        guard !Task.isCancelled else { return }
        let fullScreen = SharingPillCover.fullScreenDisplays()
        let own = Mirror.ownWindows()
        var cards: [(area: CGRect, cover: Cover, mirror: Mirror)] = []
        // Accessibility can give a display's pill more than once.
        var covered: Set<CGDirectDisplayID> = []
        for pill in pills where pill.kind != .alarm {
            guard let number = NSScreen.screens.compactMap(\.displayNumber).first(where: { CGDisplayBounds($0).contains(CGPoint(x: pill.frame.midX, y: pill.frame.midY)) }),
                !fullScreen.contains(number), covered.insert(number).inserted
            else { continue }
            let display = CGDisplayBounds(number)
            let area = Self.cardArea(under: pill.frame, on: display, menuBarHeight: BannerCover.menuBarHeight(display))
            let mirror = Mirror(strip: area, display: display)
            let cover = Cover(area: area, strip: area, mirror: mirror)
            mirror.pictured = { DispatchQueue.main.async { MainActor.assumeIsolated { if !mirror.isStopped { cover.show() } } } }
            let content = self.content
            Task.detached(priority: .userInitiated) { await mirror.start(content: content, display: display, menuBar: agent, keeping: own) }
            cards.append((area, cover, mirror))
        }
        defer {
            for card in cards {
                card.mirror.stop()
                card.cover.close()
            }
        }
        // Until it has folded away, or an alarm rings, whose card is never covered.
        let areas = cards.map(\.area)
        var last = ContinuousClock.now
        while !cards.isEmpty, !Task.isCancelled, AlarmActivity.shared.current == nil {
            let open = await Task.detached(priority: .userInitiated) { areas.contains(where: ClockMenuBar.showsCard) }.value
            if open { last = .now }
            let over = Date.now.timeIntervalSince(end)
            if open ? over > Self.answered : over > 1 && ContinuousClock.now - last > Self.fadesWithin { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func closeAll(_ why: String) {
        ending?.task.cancel()
        ending = nil
        watching?.cancel()
        watching = nil
        for cover in covers.values { cover.close(why) }
        covers = [:]
    }
}
