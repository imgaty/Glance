//
//  TourMenuBar.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import OSLog
import SwiftUI

/// The welcome tour's Live Activities in the menu bar, as macOS has its own. What plays is macOS's own pill (see
/// `TourSong`). Those of Apple's other programs macOS lets only them have there, so Glance has a menu bar item show each as
/// Apple's own code draws it (see `TourItem`). What macOS only announces is macOS's own banner, on the tour's display (see
/// `TourBanner`). Not before macOS 27.3, whose menu bar has none.
@available(macOS 27.3, *)
@MainActor
final class TourMenuBar {
    private static let log = Logger(subsystem: "dev.vibe.Glance", category: "tour")
    private var song: NowPlaying?
    private var shown: PreviewActivity?
    private let pills = ApplePills(), clips = TourClips()
    private var pill: ApplePill?
    private var item: TourItem?
    /// What plays, as macOS has been told.
    private var told: TourSong?
    private var banner: TourBanner?
    /// The Mac's icons are known only while they're watched, and a banner hangs from one.
    private var watchesIcons = false {
        didSet { if watchesIcons != oldValue { watchesIcons ? MenuBarItems.shared.watch() : MenuBarItems.shared.unwatch() } }
    }
    private var following: Task<Void, Never>?
    private var presses: Task<Void, Never>?

    /// Before the first.
    func prepare(_ song: NowPlaying) {
        self.song = song
        pills.prepare(song)
    }

    /// Nil takes it away. `start` is when a call, a timer or a recording began.
    func show(_ activity: PreviewActivity?, since start: Date = .now) {
        guard activity != shown else { return }
        following?.cancel()
        presses?.cancel()
        let kind = activity.flatMap(ApplePill.Kind.init), ready = kind.flatMap(pills.ready)
        // From one pill to the next the item stays where it is.
        if ready == nil || item == nil { takePillAway() }
        banner?.leave()
        (banner, shown, isMissing) = (nil, activity, false)
        guard let activity else { return }
        watchesIcons = true
        if activity == .announcement {
            tellOfSong()
        } else if let ready {
            put(ready, since: start)
        } else if let kind {
            wait(for: kind, since: start)
        } else {
            announce(activity)
        }
    }

    /// For good.
    func end() {
        show(nil)
        watchesIcons = false
        pills.forget()
    }

    /// It was ended on its card or closed, or there's none.
    var isOver: Bool { shown == nil || banner?.isShown == false }

    /// This macOS has none of its own, or Apple's code broke off.
    private(set) var isMissing = false

    /// How long macOS has what it only announces show: 4 seconds, or 1 after the last press for the sound. (Read from
    /// MenuBarAgent, 27.4, and its log.) Nil for a Live Activity, which stays.
    static func lasts(_ activity: PreviewActivity) -> Double? {
        guard MacBanners.has(activity) else { return nil }
        return activity == .level ? Double(ActivityTurns.soundSteps.steps.count) * ActivityTurns.soundSteps.every + 1 : 4
    }

    /// It's open, or the pointer is on it, or by it in the menu bar.
    var isHeld: Bool {
        if banner?.hasPointer == true { return true }
        guard item != nil || told != nil else { return false }
        return Self.hasPointer || pill?.isOpen == true || told != nil && Self.isOpen
    }

    // MARK: Pills

    private func tellOfSong() {
        told = song.flatMap { TourSong($0, clips: clips) }
        following = Task { [weak self] in
            let isThere = await self?.told?.isThere() == true
            guard !Task.isCancelled, let self else { return }
            guard isThere else {
                Self.log.error("There's no telling macOS of a song")
                return leave(isMissing: true)
            }
            MenuBarLiveActivities.shared.tour(true, showing: MenuBarLiveActivities.nowPlayingPill)
            try? await Task.sleep(for: .seconds(0.7))
            guard !Task.isCancelled else { return }
            told?.beginAgain()
        }
    }

    private func put(_ pill: ApplePill, since start: Date) {
        self.pill?.hide()
        self.pill = pill
        pill.show(since: start)
        pill.leaves = { [weak self, weak pill] in self?.leave(isMissing: pill?.isOver != false) }
        if let item { item.show(pill) } else { item = TourItem(pill) }
    }

    /// The step has only just begun.
    private func wait(for kind: ApplePill.Kind, since start: Date) {
        following = Task { [weak self, pills, song] in
            let pill = await pills.pill(kind, song), isThere = await pill?.isThere() == true
            guard !Task.isCancelled, let self else { return }
            if isThere, let pill { return put(pill, since: start) }
            Self.log.error("This macOS has no \(kind.rawValue, privacy: .public) of its own")
            leave(isMissing: true)
        }
    }

    /// It's over by itself, before the next is asked for.
    private func leave(isMissing: Bool) {
        (shown, self.isMissing) = (nil, isMissing)
        takePillAway()
    }

    private func takePillAway() {
        if let told {
            // Unless the tour is over, which has the Mac's own back already.
            if MenuBarLiveActivities.tours { MenuBarLiveActivities.shared.tour(true) }
            told.leave(after: .seconds(0.6))
        }
        pill?.hide()
        item?.remove()
        (told, item, pill) = (nil, nil, nil)
    }

    /// In the part of the menu bar that has them.
    private static var hasPointer: Bool {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) else { return false }
        let resting = NotchController.resting(on: screen), far = resting.size.width / 2
        guard pointer.y > screen.frame.maxY - resting.menuBar else { return false }
        return NotchController.readsRightToLeft ? pointer.x < resting.centerX - far : pointer.x > resting.centerX + far
    }

    /// macOS's own player is a window of the menu bar's own program, taller than the menu bar.
    private static var isOpen: Bool {
        let agents = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").map(\.processIdentifier))
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains {
            guard let owner = $0[kCGWindowOwnerPID] as? pid_t, agents.contains(owner), let bounds = $0[kCGWindowBounds] as? [String: CGFloat] else { return false }
            return (bounds["Height"] ?? 0) > 50 && (bounds["Width"] ?? 0) < 600
        }
    }

    // MARK: Banners

    /// While the last one may still be going.
    private func announce(_ activity: PreviewActivity) {
        guard let screen = NSScreen.screens.first else { return }
        if activity == .level { presses = ActivityTurns.turnUpSound() }
        banner = TourBanner(activity, on: screen)
    }
}

/// A banner of macOS's (see `MacBanner`), in a window as large as macOS gives one, where macOS would put it on a
/// display. With the pointer on it, it's as much in use; the room round it takes nothing.
@MainActor
final class TourBanner {
    /// Over the menu bar and its items. The notch itself is one above.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)

    private let window: TourPanel
    private let view: NSView
    private let go: (@escaping () -> Void) -> Void
    private let isUp: () -> Bool
    private var monitors: [Any] = []

    /// Nil for what macOS has in the menu bar itself, or doesn't announce.
    init?(_ activity: PreviewActivity, on screen: NSScreen, level: NSWindow.Level = TourBanner.level) {
        guard #available(macOS 27.3, *), let banner = MacBanner(activity) else { return nil }
        let view = NotchHostingView(rootView: banner.view)
        view.sizingOptions = []
        (self.view, go, isUp) = (view, { banner.leave(gone: $0) }, { banner.isShown })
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
        guard level == Self.level else { return }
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

    /// Until it's closed with its own button.
    var isShown: Bool { isUp() }

    private func takeClicks() {
        // Not in the middle of a drag, which may well go past it.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let takes = hasPointer
        if window.ignoresMouseEvents == takes { window.ignoresMouseEvents = !takes }
    }

    func leave() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        window.ignoresMouseEvents = true
        // Held until it's gone. Closed with its own button, it's on its way already.
        let isGoing = !isShown
        go {
            guard isGoing else { return self.window.orderOut(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.window.orderOut(nil) }
        }
    }
}
