//
//  MenuTitles.swift
//  Glance
//
//  Created by Gaty on 27/12/2026.
//

import AppKit
import os

/// Has the app's titles in one display's menu bar keep clear of the closed notch, as macOS has them keep clear of the
/// camera: the space between them grows and shrinks with what's going on beside it, and they slide there (the user,
/// 2026-12-27). An alert, a new song's name and the open notch go over them, as they're soon gone.
///
/// macOS sets the titles round a place no app can change, so they stay where they are and are shown aside (see
/// `MenuTitleStage`), in each of the display's desktops (see `MenuTitleBar`). A click opens the menu whose title is
/// really there, so as the pointer comes up to them they slide back, and the notch draws in to the camera should one of
/// them be under it. Where they are is found in stills of the menu bar alone (see `MenuBarStill`), as the closed notch
/// changes, as another app comes to the front, and every two seconds meanwhile.
@MainActor
final class MenuTitles {
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "menuTitles")
    static var isAvailable: Bool { MenuBarStill.isAvailable && MenuTitleStage.isAvailable && NotchSpace.placesWindows }

    private let screen: NSScreen
    /// The camera's housing and the closed notch with nothing in it, in points from the display's left edge, as every
    /// place here is.
    private let camera: ClosedRange<CGFloat>?
    private let bare: ClosedRange<CGFloat>
    private let rightToLeft: Bool
    /// The notch draws in to the camera, or back out.
    private let drawIn: (Bool) -> Void

    /// What the titles keep clear of. Nil for the camera alone, as macOS has them already.
    private var notch: ClosedRange<CGFloat>?

    /// The titles in each desktop's menu bar, and the desktop in sight, unless it's a full-screen app's: its menu bar
    /// only comes with the pointer up at it.
    private var bars: [UInt64: MenuTitleBar] = [:]
    private var desktop: UInt64?
    private var bar: MenuTitleBar? { desktop.flatMap { bars[$0] } }
    /// Those of the last few apps to be in front here.
    private var known: [(app: pid_t, picture: MenuTitlePicture)] = []

    private var looking: Task<Void, Never>?
    private var lookingAtOthers: Task<Void, Never>?
    private var check: Timer?
    private var watches: [NSObjectProtocol] = []

    /// The pointer is up at the titles, or one of their menus is open.
    private(set) var inUse = false
    private var leaving: Timer?
    private var lastMove: (point: CGPoint, time: TimeInterval)?

    init(screen: NSScreen, camera: ClosedRange<CGFloat>?, bare: ClosedRange<CGFloat>, rightToLeft: Bool, drawIn: @escaping (Bool) -> Void) {
        self.screen = screen
        self.camera = camera
        self.bare = bare
        self.rightToLeft = rightToLeft
        self.drawIn = drawIn
    }

    // MARK: What they keep clear of

    /// The closed notch with what's going on, whatever's over it for a moment. They slide to where it leaves them.
    func keepClear(of place: ClosedRange<CGFloat>) {
        // With a camera, the bare notch is the camera's place, which macOS has them clear of already.
        let isBare = camera != nil && place.lowerBound > bare.lowerBound - 1 && place.upperBound < bare.upperBound + 1
        let place = isBare ? nil : place
        guard place != notch else { return }
        guard place != nil else { return stop() }
        let isCurrent = notch != nil
        notch = place
        // At once, along with the notch, if they were just seen.
        if isCurrent { bars.values.forEach { settle($0, slides: $0 === bar) } }
        watch(true)
        look()
        if !isCurrent { lookAtOthers() }
    }

    /// Back where macOS has them: at once if the notch is, to be made anew.
    func stop(atOnce: Bool = false) {
        notch = nil
        leave()
        looking?.cancel()
        looking = nil
        lookingAtOthers?.cancel()
        lookingAtOthers = nil
        watch(false)
        bars.values.forEach { settle($0, slides: !atOnce && $0 === bar) }
    }

    /// Has the titles of a desktop go where they go now, if they aren't there or on their way.
    private func settle(_ bar: MenuTitleBar, slides: Bool, afresh: Bool = false) {
        let aside = inUse && bar === self.bar ? nil : notch.flatMap { bar.picture?.shifts(camera: camera, bare: bare, notch: $0) }
        bar.set(aside: aside, slides: slides, afresh: afresh)
    }

    // MARK: Where they are

    private func watch(_ on: Bool) {
        guard on != (check != nil) else { return }
        let center = NSWorkspace.shared.notificationCenter
        guard on else {
            check?.invalidate()
            check = nil
            watches.forEach(center.removeObserver)
            watches = []
            return
        }
        // An app can change its titles at any time, and nothing says so.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        check = timer
        func when(_ name: Notification.Name, _ then: @escaping @MainActor (MenuTitles, NSRunningApplication?) -> Void) -> NSObjectProtocol {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { if let self { then(self, app) } }
            }
        }
        watches = [
            // One with no menus of its own leaves the last one's there.
            when(NSWorkspace.didActivateApplicationNotification) { $0.look(after: $1?.activationPolicy == .regular ? $1?.processIdentifier : nil) },
            when(NSWorkspace.activeSpaceDidChangeNotification) { titles, _ in titles.look() },
            // The one in front in another desktop, maybe.
            when(NSWorkspace.didTerminateApplicationNotification) { titles, _ in titles.lookAtOthers() },
        ]
    }

    /// How long to wait before each look for another app's titles: longer and longer, as it may only be starting.
    nonisolated private static let looks: [Duration] = [8, 8, 8, 8, 16, 16, 32, 64, 128, 256].map { .milliseconds($0) }
    /// How long after another app's or desktop's to look again, as the last of them may come after the first.
    private static let looksAgain = [0.06, 0.15, 0.3, 0.6, 1.2]

    /// Finds the titles in sight in a still, away from the main thread: once, or, with another app in `front` here,
    /// until those of the one before it have gone. They're up about 10 ms after it comes to the front.
    private func look(after front: pid_t? = nil) {
        guard notch != nil else { return }
        let desktops = NotchSpace.desktops(of: screen.notchID), arrived = desktops.shown != desktop
        if arrived { arrive(at: desktops.shown) }
        // Gone, or on another display.
        for gone in bars.keys where !desktops.all.contains(gone) { bars.removeValue(forKey: gone)?.clear() }
        let isNew = front != nil && front != bar?.app
        guard let desktop, !inUse, isNew || looking == nil else { return }
        looking?.cancel()
        let display = BannerCover.flipped(screen.frame), camera = camera, rightToLeft = rightToLeft, before = isNew && !arrived ? bar?.picture : nil
        looking = Task.detached(priority: .userInitiated) { [weak self] in
            let windows = BannerCover.shownWindows(), isMenuOpen = Self.isMenuOpen(on: display, among: windows)
            // Its windows tell whether it's this display's menu bar that has it.
            let window = front.flatMap { front in windows.first { $0.app == front && $0.level == 0 } }
            let isHere = window.map { display.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            var before = before
            if let front, before != nil, isHere == true { await self?.change(to: front) }
            if isHere == false { before = nil }
            var found: MenuTitlePicture?
            if !isMenuOpen, let bar = MenuBarStill.menuBars(of: display, among: windows)[desktop] {
                found = MenuBarStill.titles(in: bar, camera: camera, rightToLeft: rightToLeft)
                for wait in Self.looks {
                    guard let before, found?.isSame(as: before) == true, !Task.isCancelled else { break }
                    try? await Task.sleep(for: wait)
                    found = MenuBarStill.titles(in: bar, camera: camera, rightToLeft: rightToLeft)
                }
            }
            await self?.saw(found, on: desktop, front: front, isHere: isHere, isMenuOpen: isMenuOpen, isNew: isNew)
        }
        guard arrived || isNew else { return }
        for time in Self.looksAgain { DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in self?.look() } }
    }

    /// Another desktop is in sight, or a full-screen app. Its titles have been where they go since it was last looked at.
    private func arrive(at desktop: UInt64?) {
        leave()
        let last = bar
        self.desktop = desktop
        if let last { settle(last, slides: false) }
        looking?.cancel()
        looking = nil
    }

    /// The menu bar in sight is another app's: its titles are shown where they go right away, if they've been seen
    /// before. Otherwise all are left where macOS has them until they're found, as those that were there would show
    /// pieces of the new ones.
    private func change(to front: pid_t) {
        guard !Task.isCancelled, let bar, bar.app != front else { return }
        bar.take(known.last { $0.app == front }?.picture, of: front)
        settle(bar, slides: false, afresh: true)
    }

    private func saw(_ found: MenuTitlePicture?, on desktop: UInt64, front: pid_t?, isHere: Bool?, isMenuOpen: Bool, isNew: Bool) {
        guard !Task.isCancelled else { return }
        looking = nil
        guard notch != nil, !inUse, desktop == self.desktop else { return }
        // Opened from the keyboard, it hangs from where its title really is.
        guard !isMenuOpen else { return use() }
        let bar = bars[desktop] ?? MenuTitleBar(desktop: desktop, screen: screen)
        bars[desktop] = bar
        // Others than those shown aside take their places as they are. With none aside, they slide there.
        let isSame = isSame(found, bar.picture), slides = !isNew && (isSame || !bar.isShown)
        // With no window to tell by, they're the app's in front if they changed.
        let app = (isHere ?? !isSame ? front : nil) ?? bar.app
        if isSame { bar.app = app } else { bar.take(found, of: app) }
        if let app = bar.app, let picture = bar.picture {
            known.removeAll { $0.app == app }
            known.append((app, picture))
            if known.count > 8 { known.removeFirst() }
        }
        settle(bar, slides: slides, afresh: !isSame)
    }

    /// Those in the menu bars of the display's other desktops, which are there to be seen, though out of sight. They're
    /// set aside too, so that a desktop comes into view with its titles where they go.
    private func lookAtOthers() {
        let desktops = NotchSpace.desktops(of: screen.notchID), others = desktops.all.filter { $0 != desktops.shown }
        guard notch != nil, !others.isEmpty else { return }
        let display = BannerCover.flipped(screen.frame), camera = camera, rightToLeft = rightToLeft
        lookingAtOthers?.cancel()
        lookingAtOthers = Task.detached(priority: .utility) { [weak self] in
            let bars = MenuBarStill.menuBars(of: display, among: BannerCover.shownWindows(orNot: true))
            for desktop in others {
                guard !Task.isCancelled, let bar = bars[desktop] else { continue }
                await self?.saw(MenuBarStill.titles(in: bar, camera: camera, rightToLeft: rightToLeft), outOfSightOn: desktop)
            }
        }
    }

    private func saw(_ found: MenuTitlePicture?, outOfSightOn desktop: UInt64) {
        guard !Task.isCancelled, notch != nil, desktop != self.desktop else { return }
        let bar = bars[desktop] ?? MenuTitleBar(desktop: desktop, screen: screen), isSame = isSame(found, bar.picture)
        bars[desktop] = bar
        if !isSame { bar.take(found, of: nil) }
        settle(bar, slides: false, afresh: !isSame)
    }

    private func isSame(_ one: MenuTitlePicture?, _ other: MenuTitlePicture?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return one.isSame(as: other)
    }

    // MARK: Used

    /// How long before the pointer would be at the menu bar, as fast as it's going, the titles start back.
    nonisolated static let ahead: TimeInterval = 0.12
    /// How long they stay once it's gone, or its menu; and with it there, still.
    private static let (staysFor, restsFor): (TimeInterval, TimeInterval) = (0.3, 3)
    /// How far off a title the pointer's still at it, half of what's between two.
    private static let around: CGFloat = 10

    /// The pointer went somewhere on the screen, on the notch or not.
    func pointerMoved(to point: CGPoint, onNotch: Bool, at time: TimeInterval = CACurrentMediaTime()) {
        let last = lastMove
        lastMove = (point, time)
        guard let bar, let picture = bar.picture, inUse || bar.isShown else { return }
        let place = CGRect(x: screen.frame.minX, y: screen.frame.maxY - picture.size.height, width: picture.size.width, height: picture.size.height + 8)
        let x = Self.arrival(at: place, point, from: last?.point, after: last.map { time - $0.time } ?? 0).map { $0 - screen.frame.minX }
        if !onNotch, let x, isAtTitle(x, of: picture, goals: bar.goals) {
            use()
            wait(Self.restsFor)
        } else if inUse, leaving.map({ $0.timeInterval != Self.staysFor }) ?? true {
            wait(Self.staysFor)
        }
    }

    /// Whether a place in the menu bar is at a title, where it's shown or where macOS has it; or, with one in use,
    /// anywhere from the first to the last.
    private func isAtTitle(_ x: CGFloat, of picture: MenuTitlePicture, goals: [CGFloat]) -> Bool {
        let places = zip(picture.titles, goals).flatMap { title, goal in
            [title.place, title.place.lowerBound + goal...title.place.upperBound + goal]
        }
        .map { $0.lowerBound - Self.around...$0.upperBound + Self.around }
        if inUse, let first = places.map(\.lowerBound).min(), let last = places.map(\.upperBound).max() { return (first...last).contains(x) }
        return notch?.contains(x) != true && places.contains { $0.contains(x) }
    }

    /// Where along the menu bar the pointer is, or is about to be.
    nonisolated static func arrival(at bar: CGRect, _ point: CGPoint, from last: CGPoint?, after passed: TimeInterval) -> CGFloat? {
        if bar.contains(point) { return point.x }
        guard let last, passed > 0, passed < 0.1, point.y > last.y, point.y < bar.minY else { return nil }
        let wait = (bar.minY - point.y) / (point.y - last.y) * passed, x = point.x + (point.x - last.x) / passed * wait
        return wait <= ahead && x > bar.minX && x < bar.maxX ? x : nil
    }

    private func use() {
        guard !inUse, let bar, let picture = bar.picture else { return }
        inUse = true
        looking?.cancel()
        looking = nil
        if let notch, picture.titles.contains(where: { $0.place.overlaps(notch) }) { drawIn(true) }
        settle(bar, slides: true)
        wait(Self.staysFor)
    }

    private func wait(_ time: TimeInterval) {
        leaving?.invalidate()
        // Repeating, as with a menu open it's asked again.
        let timer = Timer(timeInterval: time, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !Self.isMenuOpen(on: BannerCover.flipped(self.screen.frame), among: BannerCover.shownWindows()) else { return }
                self.leave()
                if let bar = self.bar { self.settle(bar, slides: true) }
                // Their app may have changed them meanwhile.
                self.look()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        leaving = timer
    }

    private func leave() {
        leaving?.invalidate()
        leaving = nil
        guard inUse else { return }
        inUse = false
        drawIn(false)
    }

    /// Whether a menu hangs from a display's menu bar.
    nonisolated static func isMenuOpen(on display: CGRect, among windows: [BannerCover.Shown]) -> Bool {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return windows.contains { $0.level == level && $0.frame.minY < display.minY + 60 && display.contains(CGPoint(x: $0.frame.midX, y: $0.frame.minY + 1)) }
    }
}
