//
//  TourMenuBar.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import SwiftUI

/// A Live Activity in the menu bar itself, for the welcome tour to show it where it would be with Menu Bar
/// picked: left of every icon, as far from them as macOS's own Live Activities are, and coming and going as those do.
///
/// An item of Glance's own holds its room there, with nothing in it: macOS 27.4 shows a picture of what's in an
/// item, which left out the pill's black (the user, 2026-12-24: "the menubar preview breaks"). So the pill is over
/// it, in a window on each display with a menu bar. What macOS only announces is its own banner, on the tour's
/// display (see `TourBanner`).
@MainActor
final class TourMenuBar {
    /// The tour's, for the pill of what's playing.
    var song: NowPlaying?
    private var room: NSStatusItem?
    private var shown: PreviewActivity?
    private var pills: [TourPill] = []
    private var banner: TourBanner?
    /// The last ones, while they still go: macOS has one at a time.
    private var going: [TourBanner] = []
    /// The Mac's icons are known only while they're watched, and a banner hangs from one.
    private var watchesIcons = false {
        didSet { if watchesIcons != oldValue { watchesIcons ? MenuBarItems.shared.watch() : MenuBarItems.shared.unwatch() } }
    }
    private var following: Task<Void, Never>?
    private var leaving: Task<Void, Never>?
    private var presses: Task<Void, Never>?
    private var size = CGSize.zero
    private var card: (opened: TourPillCard, pill: TourPill)?
    private var clicks: [Any] = []
    /// How far its room begins from the end of the menu bar, the same on every display and for every size.
    private var edge: CGFloat?

    /// Nil takes it away. Its room stays for the next one, so nothing beside it moves in between. `start` is when a
    /// call, a timer or a recording began.
    func show(_ activity: PreviewActivity?, since start: Date = .now) {
        guard activity != shown else { return }
        following?.cancel()
        leaving?.cancel()
        presses?.cancel()
        fold()
        pills.forEach { $0.leave() }
        if let banner {
            going.append(banner)
            banner.leave { [weak self] in self?.going.removeAll { $0 === banner } }
        }
        (pills, banner, shown) = ([], nil, activity)
        if activity != nil { watchesIcons = true }
        guard let activity, let pill = pill(activity, since: start) else {
            leave(after: 0.7)
            if let activity { announce(activity) }
            return
        }
        size = NSHostingView(rootView: pill).fittingSize
        let isNew = room == nil
        if let room { room.length = size.width } else { room = NSStatusBar.system.statusItem(withLength: size.width) }
        // Only to be there: nothing opens from it.
        room?.button?.isEnabled = false
        following = Task { [weak self] in
            if isNew { await self?.settle() }
            guard !Task.isCancelled else { return }
            self?.place(pill) { self?.press($0, activity, since: start) }
            // It goes where the icons beside it push it.
            while self != nil {
                try? await Task.sleep(for: .seconds(0.4))
                guard !Task.isCancelled else { return }
                self?.follow()
            }
        }
    }

    /// It's open, or the pointer is on it.
    var isHeld: Bool { card != nil || banner?.hasPointer == true || pills.contains { $0.frame.contains(NSEvent.mouseLocation) } }

    // MARK: Opened

    /// Pressed, it opens under itself, and folds pressed again, or anywhere but on its card.
    private func press(_ pill: TourPill, _ activity: PreviewActivity, since start: Date) {
        let wasOpen = card?.pill === pill
        fold()
        guard !wasOpen else { return }
        let opened = TourPillOpened(activity, since: start, song: song) { [weak self] in self?.fold() }
        card = (TourPillCard(opened, under: pill.frame, on: pill.screen, menuBar: NotchController.resting(on: pill.screen).menuBar), pill)
        pill.isOpen = true
        clicks = [
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.foldOutside() } },
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.foldOutside() }
                return event
            },
        ].compactMap { $0 }
    }

    private func foldOutside() {
        let pointer = NSEvent.mouseLocation
        guard let card, !card.opened.frame.contains(pointer), !card.pill.frame.contains(pointer) else { return }
        fold()
    }

    private func fold() {
        card?.opened.fold()
        card?.pill.isOpen = false
        card = nil
        clicks.forEach(NSEvent.removeMonitor)
        clicks = []
    }

    private func pill(_ activity: PreviewActivity, since start: Date) -> AnyView? {
        if activity == .announcement { return song.map { AnyView(NowPlayingPill().environmentObject($0)) } }
        return MenuBarPill(activity, since: start).map { AnyView($0) }
    }

    private func announce(_ activity: PreviewActivity) {
        following = Task { [weak self] in
            while self?.going.isEmpty == false {
                try? await Task.sleep(for: .seconds(0.02))
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled, let self, let screen = NSScreen.screens.first else { return }
            if activity == .level { presses = ActivityTurns.turnUpSound() }
            banner = TourBanner(activity, on: screen)
        }
    }

    /// For good: what's beside it closes up as it goes.
    func end() {
        show(nil)
        watchesIcons = false
        leave(after: 0)
    }

    private func leave(after wait: Double) {
        leaving?.cancel()
        leaving = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self, let room = self.room else { return }
            NSStatusBar.system.removeStatusItem(room)
            (self.room, self.edge) = (nil, nil)
        }
    }

    // MARK: Its place

    /// macOS gives the room its place a moment after it's asked for: once it's twice the same, it's that.
    private func settle() async {
        for _ in 0..<20 {
            try? await Task.sleep(for: .seconds(0.02))
            guard !Task.isCancelled else { return }
            let before = edge
            edge = measured
            if edge != nil, edge == before { return }
        }
    }

    /// Nil until it's up in a menu bar.
    private var measured: CGFloat? {
        guard let frame = room?.button?.window?.frame, let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }),
            frame.maxY > screen.frame.maxY - 2
        else { return nil }
        // Whatever macOS leaves around what's in it.
        return (NotchController.readsRightToLeft ? frame.midX - screen.frame.minX : screen.frame.maxX - frame.midX) - size.width / 2
    }

    /// Its middle on a display, or nil for none: not over a full-screen app, but for the tour's own display.
    private func place(on screen: NSScreen, full: Set<String>) -> CGPoint? {
        let resting = NotchController.resting(on: screen), isTours = screen == NSScreen.screens.first
        guard isTours || !full.contains(screen.notchID) else { return nil }
        let notch = resting.centerX - resting.size.width / 2...resting.centerX + resting.size.width / 2
        let x = Self.middle(
            size.width, edge: edge, on: screen.frame.minX...screen.frame.maxX, notch: notch, isMirrored: NotchController.readsRightToLeft, always: isTours)
        return x.map { CGPoint(x: $0, y: screen.frame.maxY - resting.menuBar / 2) }
    }

    /// How far across a menu bar the middle of one as wide as that is, as far from the end of every one, and nil
    /// where that would be under the notch. With `always` it's right beside the notch then, as it is while macOS
    /// has no room for it.
    static func middle(
        _ width: CGFloat, edge: CGFloat?, on bar: ClosedRange<CGFloat>, notch: ClosedRange<CGFloat>, isMirrored: Bool, always: Bool
    ) -> CGFloat? {
        let beside = isMirrored ? notch.lowerBound - width / 2 - 8 : notch.upperBound + width / 2 + 8
        guard let edge else { return always ? beside : nil }
        let x = isMirrored ? bar.lowerBound + edge + width / 2 : bar.upperBound - edge - width / 2
        guard isMirrored ? x > beside : x < beside else { return x }
        return always ? beside : nil
    }

    /// The displays with a menu bar.
    private static var screens: [NSScreen] { NSScreen.screensHaveSeparateSpaces ? NSScreen.screens : Array(NSScreen.screens.prefix(1)) }

    private func place(_ pill: AnyView, pressed: @escaping (TourPill) -> Void) {
        let full = NotchSpace.fullScreenDisplays()
        pills = Self.screens.compactMap { screen in place(on: screen, full: full).map { TourPill(pill, size: size, on: screen, at: $0) } }
        pills.forEach {
            $0.pressed = pressed
            $0.come()
        }
    }

    private func follow() {
        // Less than a point is only macOS rounding its room for another size.
        guard let now = measured, abs(now - (edge ?? .infinity)) > 1 else { return }
        edge = now
        for pill in pills { place(on: pill.screen, full: []).map(pill.move) }
    }
}

/// One in its place in a display's menu bar: over that, and under the notch.
///
/// It comes in as macOS 27.4 brings an item into the menu bar, and leaves as it takes one out (read from
/// MenuBarAgent's `MenuBarItemTransition`): from half its size and seen through, about its middle, on a spring that goes
/// a little over.
@MainActor
final class TourPill {
    let screen: NSScreen
    private let size: CGSize
    private let presence = Presence()
    private let window: TourPanel
    /// Over the menu bar and its items. The notch itself is one above.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.75)
    /// Until it's gone, as good as.
    private static let leaves = 0.5
    /// Room round it for how far it goes over.
    private static let margin: CGFloat = 4

    final class Presence: ObservableObject {
        @Published var isIn = false
        @Published fileprivate var isOpen = false
    }

    /// Its card is open under it.
    var isOpen: Bool {
        get { presence.isOpen }
        set { presence.isOpen = newValue }
    }
    /// Wherever it's pressed, as the button goes down.
    var pressed: (TourPill) -> Void = { _ in }

    private final class Pressed: NSHostingView<TourPillView> {
        var act: () -> Void = {}

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { act() }
    }

    init(_ content: some View, size: CGSize, on screen: NSScreen, at place: CGPoint, level: NSWindow.Level = TourPill.level) {
        (self.screen, self.size) = (screen, size)
        let view = Pressed(rootView: TourPillView(content: AnyView(content), presence: presence))
        view.sizingOptions = []
        window = TourPanel(frame: Self.frame(size, at: place), content: view)
        // All of it takes the click, not what's drawn alone; but for a test's.
        window.ignoresMouseEvents = level != Self.level
        window.becomesKeyOnlyIfNeeded = true
        window.setAccessibilityElement(false)
        window.level = level
        window.orderFrontRegardless()
        // Drawn small and clear once, for it to come from there.
        window.displayIfNeeded()
        view.act = { [weak self] in self.map { $0.pressed($0) } }
    }

    private static func frame(_ size: CGSize, at place: CGPoint) -> CGRect {
        CGRect(x: place.x - size.width / 2, y: place.y - size.height / 2, width: size.width, height: size.height).insetBy(dx: -margin, dy: -margin)
    }

    func come() { presence.isIn = true }

    /// Where it's seen.
    var frame: CGRect { window.frame.insetBy(dx: Self.margin, dy: Self.margin) }

    func move(to place: CGPoint) {
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.25
            window.animator().setFrame(Self.frame(size, at: place), display: true)
        }
    }

    func leave() {
        window.ignoresMouseEvents = true
        presence.isIn = false
        // Held until it's gone.
        Task { [window] in
            try? await Task.sleep(for: .seconds(Self.leaves))
            window.orderOut(nil)
        }
    }
}

private struct TourPillView: View {
    let content: AnyView
    @ObservedObject var presence: TourPill.Presence
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content.fixedSize()
            .compositingGroup()
            // Open, its black gives way to the menu bar's own highlight, and what's in it to an arrow back.
            .opacity(presence.isOpen ? 0 : 1)
            .overlay {
                Capsule().fill(.white.opacity(0.18)).frame(height: 24)
                    .overlay { Image(systemName: "chevron.up").font(.system(size: 14, weight: .medium)).foregroundStyle(.white) }
                    .opacity(presence.isOpen ? 1 : 0)
            }
            .animation(presence.isOpen ? TourPillCard.opens : TourPillCard.folds, value: presence.isOpen)
            .scaleEffect(presence.isIn || reduceMotion ? 1 : 0.5)
            .opacity(presence.isIn ? 1 : 0)
            .animation(TourPill.spring, value: presence.isIn)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.activityPreview, true)
            .environment(\.colorScheme, .dark)
            .accessibilityHidden(true)
    }
}

/// A banner of macOS's (see `MacBanner`), in a window as large as macOS gives one, where macOS would put it on a
/// display. With the pointer on it, it's as much in use; the room round it takes nothing.
@MainActor
final class TourBanner {
    private let window: TourPanel
    private let view: NSView
    private let go: (@escaping () -> Void) -> Void
    private var monitors: [Any] = []

    /// Nil for what macOS has in the menu bar itself, or doesn't announce.
    init?(_ activity: PreviewActivity, on screen: NSScreen, level: NSWindow.Level = TourPill.level) {
        guard #available(macOS 27.3, *), let banner = MacBanner(activity) else { return nil }
        let view = NotchHostingView(rootView: banner.view)
        view.sizingOptions = []
        (self.view, go) = (view, { banner.leave(gone: $0) })
        window = TourPanel(
            frame: MacBanners.frame(
                middle: MacBanners.middle(activity), on: screen.frame, menuBar: NotchController.resting(on: screen).menuBar,
                isMirrored: NotchController.readsRightToLeft),
            content: view)
        window.ignoresMouseEvents = true
        window.becomesKeyOnlyIfNeeded = true
        window.setAccessibilityElement(false)
        window.level = level
        window.orderFrontRegardless()
        // A test's is out of reach.
        guard level == TourPill.level else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in MainActor.assumeIsolated { self?.takeClicks() } },
            NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                MainActor.assumeIsolated { self?.takeClicks() }
                return event
            },
        ].compactMap { $0 }
    }

    /// The banner itself, as it's drawn now, or nil once it's closed.
    var frame: CGRect? {
        guard let drawn = view.layer?.sublayers?.first(where: { $0.frame.height > 40 }) else { return nil }
        return window.convertToScreen(view.convert(drawn.frame, to: nil))
    }

    var hasPointer: Bool { frame?.contains(NSEvent.mouseLocation) == true }

    private func takeClicks() {
        // Not in the middle of a drag, which may well go past it.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let takes = hasPointer
        if window.ignoresMouseEvents == takes { window.ignoresMouseEvents = !takes }
    }

    func leave(gone: @escaping () -> Void = {}) {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        window.ignoresMouseEvents = true
        // Held until it's gone.
        go {
            self.window.orderOut(nil)
            gone()
        }
    }
}
