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
    private let pills = ApplePills()
    private var pill: ApplePill?
    private var item: TourItem?
    /// What plays, as macOS has been told.
    private var told: TourSong?
    private var banner: TourBanner?
    /// The last ones, while they still go: macOS has one at a time.
    private var going: [TourBanner] = []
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
        takePillAway()
        if let banner {
            going.append(banner)
            banner.leave { [weak self] in self?.going.removeAll { $0 === banner } }
        }
        (banner, shown) = (nil, activity)
        guard let activity else { return }
        watchesIcons = true
        if activity == .announcement {
            tellOfSong()
        } else if let kind = ApplePill.Kind(activity) {
            show(kind, since: start)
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

    /// It's open, or the pointer is on it, or by it in the menu bar.
    var isHeld: Bool {
        if banner?.hasPointer == true { return true }
        guard item != nil || told != nil else { return false }
        return Self.hasPointer || pill?.isOpen == true || told != nil && Self.isOpen
    }

    // MARK: Pills

    private func tellOfSong() {
        told = song.flatMap { TourSong($0) }
        following = Task { [weak self] in
            let isThere = await self?.told?.isThere() == true
            guard !Task.isCancelled, let self else { return }
            guard isThere else {
                Self.log.error("There's no telling macOS of a song")
                return takePillAway()
            }
            MenuBarLiveActivities.shared.tour(true, showing: MenuBarLiveActivities.nowPlayingPill)
        }
    }

    private func show(_ kind: ApplePill.Kind, since start: Date) {
        following = Task { [weak self, pills, song] in
            let pill = await pills.next(kind, song, since: start)
            guard !Task.isCancelled, let self else { return pill?.stop() ?? () }
            self.pill = pill
            pill?.leaves = { [weak self] in self?.takePillAway() }
            let isThere = await pill?.isThere() == true
            guard !Task.isCancelled else { return }
            guard isThere, let pill else {
                Self.log.error("This macOS has no \(kind.rawValue, privacy: .public) of its own")
                return takePillAway()
            }
            item = TourItem(pill)
        }
    }

    private func takePillAway() {
        if let told {
            // Unless the tour is over, which has the Mac's own back already.
            if MenuBarLiveActivities.tours { MenuBarLiveActivities.shared.tour(true) }
            told.leave(after: .seconds(0.6))
        }
        item?.remove()
        pill?.stop(after: .seconds(1))
        (told, item, pill) = (nil, nil, nil)
        // The pointer may well come back to it.
        if let song { pills.prepare(song) }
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
    private var monitors: [Any] = []

    /// Nil for what macOS has in the menu bar itself, or doesn't announce.
    init?(_ activity: PreviewActivity, on screen: NSScreen, level: NSWindow.Level = TourBanner.level) {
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
