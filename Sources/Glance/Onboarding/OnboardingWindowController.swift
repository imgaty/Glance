//
//  OnboardingWindowController.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import Combine
import SwiftUI

/// Whose notch the welcome tour teaches on: the main display's (see `NotchManager`), or a test's own.
@MainActor
protocol TourNotches: AnyObject {
    var tour: NotchController? { get }
    /// Told of the tour's notch, and of the one after it should the display change.
    var tourLanded: ((NotchController) -> Void)? { get set }
    func beginTour()
    /// Makes the tour's notch, out of sight until it lands.
    func readyTour(playing song: NowPlaying)
    func landTour(playing song: NowPlaying)
    func endTour()
    func pointerMoved(_ move: TimeInterval?)
}

/// The welcome tour, shown on first launch: a card in the middle of the main display goes up and becomes the
/// notch, and a smaller one hanging from it teaches one thing at a time (see `TourLessons`).
@MainActor
final class OnboardingWindowController {
    private let permissions = Permissions.shared
    private let access: TourAccess
    /// Where a test that films it has each of its windows instead: behind the desktop. There, they never take
    /// the pointer or the keyboard either.
    private let pictured: ((NSWindow.Level) -> NSWindow.Level)?
    private weak var notches: TourNotches?
    private(set) var lessons: TourLessons?
    private(set) var hello: TourPanel?
    private(set) var guide: TourPanel?
    private let card = TourCardPlace()
    /// The notch the card was made for.
    private weak var cardNotch: NotchController?
    private var watching: Task<Void, Never>?
    private var flight: Task<Void, Never>?
    private var way: Task<Void, Never>?
    private var asks: Task<Void, Never>?
    private var monitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var switches: AnyCancellable?
    /// When the first card comes out of the splash the welcome makes, on the display's own clock.
    private var pours: Double?
    /// The app in use before the tour took the keyboard, or since.
    private var inUse: NSRunningApplication?

    init(access: TourAccess? = nil, pictured: ((NSWindow.Level) -> NSWindow.Level)? = nil) {
        self.access = access ?? .real
        self.pictured = pictured
    }

    /// While it's open, Glance asks for nothing the tour doesn't, as the microphone for a call that's on: it
    /// waits for the next.
    static private(set) var isOpen = false

    // MARK: From the middle of the display up to the notch

    func show(at notches: TourNotches) {
        // Asked again, it begins anew.
        if Self.isOpen { leave() }
        flight?.cancel()
        hello?.orderOut(nil)
        guard let screen = NSScreen.screens.first else { return }
        Self.isOpen = true

        self.notches = notches
        if pictured == nil { TourCalm.shared.begin() }
        hideOwn(true)
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { inUse = front }
        notches.beginTour()
        permissions.refresh()
        var asking = access
        asking.ask = { [weak self, access] permissions, permission in
            guard let self else { return }
            takeKeyboard()
            onItsDisplay { access.ask(permissions, permission) }
        }
        let lessons = TourLessons(permissions: permissions, access: asking, tray: .shared) { [weak self] in
            self?.notches?.pointerMoved(nil)
            self?.takeClicks()
        } ended: { [weak self] in
            self?.finish()
        }
        self.lessons = lessons
        notches.tourLanded = { [weak self] in self?.hang(from: $0) }

        let resting = NotchController.resting(on: screen)
        let place = TourHelloPlace(
            resting: resting.size, center: resting.centerX - screen.frame.minX, hasCamera: resting.camera, screen: screen.frame.size)
        let view = TourHello(place: place) { [weak self] in
            Task {
                await self?.ready(place)
                self?.goUp(place) {
                    self?.notches?.landTour(playing: lessons.song)
                    lessons.start()
                }
            }
        }
        let hello = TourPanel(frame: screen.frame, content: NotchHostingView(rootView: view))
        self.hello = hello
        // The lessons' card measures all it says: before anything moves, not as the welcome lands in the notch.
        _ = TourCard.width
        present(hello)
        DispatchQueue.main.async { place.phase = .here }
        watch()
        way = Task {
            // Once it's in, and nothing moves.
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            await ready(place)
        }
    }

    /// The tour's notch and the card that hangs from it, made and drawn before the welcome goes up to it: made as
    /// it touched the notch, they held its splash up for a third of a second (the user, 2026-12-24: "lagging when
    /// animating between the welcome and onboarding").
    private func ready(_ place: TourHelloPlace) async {
        guard let notches, let lessons, notches.tour == nil else { return }
        notches.readyTour(playing: lessons.song)
        guard let notch = notches.tour else { return }
        makeCard(for: notch)
        guide?.level = level(Self.behindNotch)
        guide?.orderFrontRegardless()
        CATransaction.flush()
        // Its way out of the splash the welcome will make, and the welcome's own way there.
        card.splash = (place.flight.moved(to: TourCard.window.width / 2), place.handsOver - place.flight.touch)
        try? await Task.sleep(for: .milliseconds(30))
        await card.prepared()
        _ = await place.prepare()
    }

    /// The card goes up, and the notch is where it ends, from the moment it's touched.
    private func goUp(_ place: TourHelloPlace, then landed: @escaping () -> Void) {
        guard place.phase == .here else { return }
        self.way?.cancel()
        let way = place.flight, isStill = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        flight = Task {
            let frames = isStill ? nil : await place.prepare()
            guard !Task.isCancelled, place.phase == .here else { return }
            // One clock for all of it.
            let begins = TourRun.soon
            place.leaves(frames, at: begins)
            if !isStill { pours = begins + place.handsOver * TourFlight.pace }
            await Self.wait(until: begins + (isStill ? 0.3 : way.takesOver * TourFlight.pace))
            guard !Task.isCancelled else { return }
            // Under the notch from here on, which takes over from it as it swells.
            let left = hello
            hello = nil
            left?.level = level(Self.behindNotch)
            landed()
            // The card draws the rest of the splash with itself, as one, from when it comes out of it: there's nothing
            // left of it here by then.
            try? await Task.sleep(for: .seconds(isStill ? 0.12 : (TourFlight.pours + 0.1) * TourFlight.pace))
            left?.orderOut(nil)
        }
    }

    /// On the display's clock.
    private static func wait(until time: Double) async { try? await Task.sleep(for: .seconds(max(time - CACurrentMediaTime(), 0))) }

    /// The lessons' card, out of the notch once that's out to what it shows.
    private func hang(from notch: NotchController) {
        guard let lessons else { return }
        lessons.take(notch)
        if guide == nil || cardNotch !== notch { makeCard(for: notch) }
        // The display changed under it: already out.
        guard let guide, guide.alphaValue == 0 else { return }
        card.moved = { [weak self] in self?.takeClicks() }
        // macOS's dialogs and System Settings take the keyboard before these.
        switches = lessons.progress.$step.filter(\.takesKeyboard).sink { [weak self] _ in
            if self?.pictured == nil { self?.guide?.makeKey() }
        }
        way = Task {
            // At once, out of the splash the welcome makes, or as the notch gets there.
            await Task.yield()
            guard !Task.isCancelled else { return }
            let pours = pours
            self.pours = nil
            // Told ahead, it comes out by itself on time, whatever the notch has to do as it opens.
            if let pours { card.go(out: true, at: pours) }
            show(guide)
            if let pours { await Self.wait(until: pours) }
            guard !Task.isCancelled else { return }
            card.out = true
            listen()
            try? await Task.sleep(for: .seconds(0.75 * TourFlight.pace))
            guard !Task.isCancelled else { return }
            isHung = true
            card.splash = nil
            keepUnder(access.dialogs())
        }
    }

    /// Under this notch: out of sight until it comes out of it, or in place of the one that's out.
    private func makeCard(for notch: NotchController) {
        guard let lessons else { return }
        cardNotch = notch
        let size = TourCard.window, screen = notch.screenFrame
        let frame = CGRect(x: notch.centerX - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height)
        let host = NotchHostingView(rootView: TourCard(progress: lessons.progress, model: notch.model, place: card, lessons: lessons))
        host.sizingOptions = []
        // Nor does VoiceOver find it there.
        host.setAccessibilityHidden(guide?.alphaValue != 1)
        if let guide {
            guide.contentView = host
            return guide.setFrame(frame, display: true)
        }
        let guide = TourPanel(frame: frame, content: host)
        guide.alphaValue = 0
        guide.ignoresMouseEvents = true
        self.guide = guide
    }

    /// Out of the notch and at rest under it: in front of it from then on, as the shadow the open notch casts
    /// also blurs a little what's behind.
    private var isHung = false

    // MARK: And back

    /// Over, however it ended: the card goes back into the notch, which goes back to what it shows.
    private func finish() {
        guard Self.isOpen else { return }
        watching?.cancel()
        way?.cancel()
        isHung = false
        let isUnder = notches?.tour?.model.state != .open && lessons?.progress.step != .activities
        // Down to the camera at once, with nothing in it: it's out again, to what's really on, once all is over (the
        // user, 2026-12-26).
        notches?.tour?.closeAfterLesson()
        notches?.tour?.fold()
        card.leaves = true
        way = Task {
            // The notch shuts first, the card going up with it: only right under it does it flow back in.
            if !isUnder { try? await Task.sleep(for: .seconds(0.2)) }
            guard !Task.isCancelled else { return }
            guide?.level = level(Self.behindNotch)
            let back = notches?.tour.map { card.back(into: $0.model.closedSize) }
            card.out = false
            // Until the last of its splash is still, which is all that moves: a hop of the notch's own cut across it,
            // with a corner on either side.
            try? await Task.sleep(for: .seconds((back?.ends ?? 0) * TourFlight.pace))
            guard !Task.isCancelled else { return }
            leave()
        }
    }

    private func leave() {
        // Seen and closed: later launches skip it.
        if pictured == nil { UserDefaults.standard.set(true, forKey: Preferences.onboardingDone) }
        watching?.cancel()
        way?.cancel()
        asks?.cancel()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        TourCalm.shared.end()
        lessons?.tidy()
        (lessons, switches) = (nil, nil)
        (card.out, card.leaves, card.splash, pours, isHung) = (false, false, nil, nil, false)
        card.stops()
        guide?.orderOut(nil)
        guide = nil
        notches?.tourLanded = nil
        notches?.endTour()
        hideOwn(false)
        Self.isOpen = false
        AppControlWatch.shared.tourEnded()
        if pictured == nil { Permissions.welcomeEnded() }
        giveKeyboardBack()
    }

    /// From the first card to the last, none of the Mac's own Live Activities shows in the menu bar, wherever they're set to
    /// show, but for one that rings (the user, 2026-12-27: "on the onboarding none should show besides the simulated ones").
    private func hideOwn(_ hides: Bool) {
        guard pictured == nil else { return }
        MenuBarLiveActivities.shared.tour(hides)
        SharingPillCover.shared.tour(hides)
    }

    // MARK: Its windows among the others

    /// Over the menu bar and the notch, on every desktop and full-screen app.
    static let over = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
    /// Under the notch it comes out of.
    private static let behindNotch = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
    /// Over everything but what macOS asks with: its dialogs are at the level of modal panels, or lower (see
    /// `keepUnder`).
    static let front = NSWindow.Level(rawValue: NSWindow.Level.modalPanel.rawValue - 1)
    private var inSettings = false
    private var window: NSWindow? { hello ?? guide }

    private func present(_ window: TourPanel) {
        window.level = level(Self.over)
        window.alphaValue = 1
        window.contentView?.setAccessibilityHidden(false)
        window.ignoresMouseEvents = pictured != nil || window === guide
        window.orderFrontRegardless()
        // Return is its own from the start, whatever app was in use.
        takeKeyboard()
    }

    /// Already there, under the notch and out of sight, so only seen now: ordered in again, or Glance made the app in
    /// use, macOS's slide to another desktop stood still for three frames as the welcome turned into it (its own
    /// log; the user, 2026-12-26: "when i move workspaces ... it lags"). The keyboard is passed on from the welcome,
    /// unless another app took it since, as one does on the desktop slid to.
    private func show(_ guide: TourPanel) {
        guide.alphaValue = 1
        guide.contentView?.setAccessibilityHidden(false)
        if !guide.isVisible {
            guide.level = level(Self.behindNotch)
            guide.orderFrontRegardless()
        }
        if pictured == nil, NSApp.isActive { guide.makeKey() }
    }

    private func takeKeyboard() {
        guard pictured == nil else { return }
        AppWindows.comeForward()
        window?.makeKey()
    }

    /// macOS asks on the display in focus, which can be another than the tour's: its windows are on every
    /// desktop, so neither a click on them nor the keyboard brings it along (the user, 2026-12-24: "i was doing
    /// it on the external and the prompt showed on the mac").
    private func onItsDisplay(_ ask: @escaping () -> Void) {
        guard pictured == nil, let display = window?.screen?.notchID, NotchSpace.focusedDisplay() != display else { return ask() }
        asks?.cancel()
        asks = Task {
            // Glance coming forward can take it back to where it was, so until it has stayed a moment.
            var stayed = 0
            for _ in 0..<12 where stayed < 3 {
                NotchSpace.focus(on: display)
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled else { return }
                stayed = NotchSpace.focusedDisplay() == display ? stayed + 1 : 0
            }
            ask()
        }
    }

    /// With no window left, Glance would stay the app in use with nothing but its menus to show for it.
    private func giveKeyboardBack() {
        guard pictured == nil, NSApp.isActive, let inUse, !inUse.isTerminated,
            !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) })
        else { return }
        Self.handOver(to: inUse)
    }

    private func level(_ level: NSWindow.Level) -> NSWindow.Level { pictured?(level) ?? level }

    /// For as long as the tour is open. While something's asked for, the answer is read every couple of
    /// seconds: macOS doesn't tell of one.
    private func watch() {
        watching = Task {
            var looks = 0
            while !Task.isCancelled {
                let dialogs = access.dialogs()
                keepUnder(dialogs)
                lessons?.look(dialogs)
                looks += 1
                if lessons?.progress.current != nil, looks % 6 == 0 { permissions.refresh() }
                takeClicks()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// Accessibility's dialog is a window like any app's, which the tour in front would hide: while it's up, the
    /// tour goes right under it, and back under should a click raise it. With another app's window over it, the
    /// tour stays in front, never hidden along with it, and the dialog is brought back as soon as the tour is
    /// the window in use.
    private func keepUnder(_ dialogs: [PermissionDialog]) {
        guard let window, window.isVisible, hello != nil || isHung else { return }
        let low = dialogs.first { $0.level < Self.front.rawValue }
        let asked = lessons?.progress.current != nil
        let level = level(Self.level(under: low ?? dialogs.first, asked: asked, inSettings: inSettings))
        if window.level != level { window.level = level }
        guard let low else { return fetchedAt = .distantPast }
        if low.covered {
            guard NSApp.isActive, !inSettings, fetchedAt.timeIntervalSinceNow < -2 else { return }
            fetchedAt = .now
            Self.bringForward(low)
        } else if level.rawValue == low.level, !inSettings {
            window.order(.below, relativeTo: low.number)
        }
    }

    private var fetchedAt = Date.distantPast

    /// `inSettings`: System Settings is the app in use, to turn on what was asked for, and isn't covered.
    static func level(under dialog: PermissionDialog?, asked: Bool, inSettings: Bool) -> NSWindow.Level {
        guard asked || dialog != nil else { return over }
        let level = asked && inSettings ? .normal : front
        guard let dialog, !dialog.covered, dialog.level < level.rawValue else { return level }
        return NSWindow.Level(rawValue: dialog.level)
    }

    /// Only the app that shows a window can put it in front of the others.
    static func bringForward(_ dialog: PermissionDialog) {
        guard let app = NSRunningApplication(processIdentifier: dialog.pid) else { return }
        handOver(to: app)
    }

    private static func handOver(to app: NSRunningApplication) {
        NSApp.yieldActivation(to: app)
        app.activate(from: .current, options: [])
    }

    // MARK: The pointer

    /// The card's window is larger than the card: what's under the rest of it, the notch first, has the clicks
    /// and drops made there.
    private func takeClicks() {
        guard let guide, pictured == nil else { return }
        let pointer = NSEvent.mouseLocation, frame = card.frame
        let on = frame.contains(CGPoint(x: pointer.x - guide.frame.minX, y: guide.frame.maxY - pointer.y))
        if guide.ignoresMouseEvents == on { guide.ignoresMouseEvents = !on }
    }

    private func listen() {
        guard monitors.isEmpty, pictured == nil else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .scrollWheel]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in MainActor.assumeIsolated { self?.heard(event) } },
            NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                MainActor.assumeIsolated { self?.heard(event) }
                return event
            },
        ].compactMap { $0 }
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            (
                workspace,
                workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.inSettings = app?.bundleIdentifier == "com.apple.systempreferences"
                        // One with a place in the Dock, so none of macOS's own that ask.
                        if let app, app != .current, app.activationPolicy == .regular, !self.inSettings { self.inUse = app }
                        self.keepUnder(self.access.dialogs())
                    }
                }
            ),
            // Three fingers off the notch go to another desktop.
            (
                workspace,
                workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { if self?.lessons?.progress.step == .pages { self?.lessons?.missed() } }
                }
            ),
        ]
    }

    /// How far fingers have gone in one swipe.
    private var swiped: CGFloat = 0

    private func heard(_ event: NSEvent) {
        guard event.type == .scrollWheel else { return takeClicks() }
        guard lessons?.scrolled(event) == false else { return }
        guard event.momentumPhase.isEmpty, !event.phase.isEmpty else { return }
        if event.phase == .began { swiped = 0 }
        swiped += abs(event.scrollingDeltaX) + abs(event.scrollingDeltaY)
        if swiped > 40 { lessons?.missed() }
    }
}

/// One of the tour's windows: clear but for the card in it, and with the keyboard without Glance having to be
/// the app in use.
final class TourPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(frame: CGRect, content: NSView) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = String(localized: "Welcome to Glance")
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        contentView = content
    }

    /// In a layer like the notch's, on the display rather than on its desktops: joining them all, it slid away with
    /// each (the user, 2026-12-25: "related to the monitor not the workspace, like the notch").
    override func orderFrontRegardless() {
        leaving?.cancel()
        super.orderFrontRegardless()
        NotchSpace.add(self, underLock: true)
    }

    /// Clear at once, and only then gone, still in its layer: taken out of it, macOS puts it on every desktop, and as
    /// those slid the last of the liquid stood there until they were done (the user, 2026-12-26: "it freezes").
    override func orderOut(_ sender: Any?) {
        guard isVisible else { return super.orderOut(sender) }
        alphaValue = 0
        ignoresMouseEvents = true
        leaving?.cancel()
        leaving = Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            super.orderOut(nil)
        }
    }

    private var leaving: Task<Void, Never>?

    /// Its buttons are as bright as in the window in use, even with macOS's dialog, or another app, in use.
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }

    /// Up over the menu bar too.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Settings and onboarding bring in the Dock icon and menu bar, which leave with the last of them.
@MainActor
enum AppWindows {
    /// Shows the window in front of every app's windows, with Glance the app in use. Glance is
    /// rarely the active app (it runs in the background), and asked politely, macOS can take a
    /// second or more to let it come forward, the window drawn behind meanwhile, gray: asked for by
    /// the user, it comes forward at once.
    static func bringForward(_ window: NSWindow) {
        // Said outright, every click on the window is the window's, whatever is drawn there. Left to
        // macOS, one on a cover in a picture could go through to the app behind, and Glance lost its place.
        window.ignoresMouseEvents = false
        NSApp.setActivationPolicy(.regular)
        window.orderFrontRegardless()
        window.makeKey()
        comeForward()
        // Just after turning into an app with a Dock icon, macOS can let the first request go by.
        DispatchQueue.main.async {
            guard window.isVisible else { return }
            if !NSApp.isActive { comeForward() }
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// Glance made the app in use, whatever app is: only ever for what the user asked for.
    static func comeForward() {
        NSApp.activate(ignoringOtherApps: true)
    }

    static func didClose(_ window: NSWindow) {
        DispatchQueue.main.async {
            let othersOpen = NSApp.windows.contains { $0 !== window && $0.isVisible && $0.styleMask.contains(.titled) }
            guard !othersOpen else { return }
            NSApp.setActivationPolicy(.accessory)
            // Once the window has given up its pages, what only they showed goes too.
            DispatchQueue.main.async {
                Wallpapers.shared.letGo()
                ApplePage.letGo()
            }
        }
    }
}
