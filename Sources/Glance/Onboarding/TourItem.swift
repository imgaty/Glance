//
//  TourItem.swift
//  Glance
//
//  Created by Gaty on 26/12/2026.
//

import AppKit

/// A menu bar item of Glance's that shows one of macOS's own pills (see `ApplePill`), or another in its place. macOS places
/// it, brings it in and takes it away as any other, and asks for a copy of it for every menu bar there is. All that's seen of
/// it, and what a press does, is the pill's own code's. A pill itself macOS lets only Apple's programs have there, and what's
/// in any other app's Live Activity it keeps as a picture (the user, 2026-12-25: "call what apple does").
@available(macOS 27.3, *)
@MainActor
final class TourItem: NSObject {
    private let item: NSStatusItem, card = PillCard()
    private var pill: ApplePill
    private let own = LiveView(), copies = NSHashTable<LiveView>.weakObjects()
    /// The one that's pressed: only that menu bar's opens.
    private var pressed: LiveView
    private var presses: PillPresses?
    /// Down on the pill since the last press, and not up again yet.
    private var isDown = false
    private var clicks: [Any] = []
    /// When a press elsewhere last closed its card.
    private var closed: ContinuousClock.Instant?
    /// How many it has shown, as it follows only the last.
    private var count = 0

    init(_ pill: ApplePill) {
        self.pill = pill
        pressed = own
        item = NSStatusBar.system.statusItem(withLength: pill.pill?.size.width ?? 0)
        super.init()
        // With a place of its own among the items, not that of Glance's.
        item.autosaveName = "Tour"
        // Private: who's asked for each menu bar's copy, which would else be a picture that stands still.
        if item.responds(to: NSSelectorFromString("setDelegate:")) { item.setValue(self, forKey: "delegate") }
        if let button = item.button {
            // From the keyboard and by VoiceOver. The pointer's own are taken before they come to it.
            (button.target, button.action) = (self, #selector(press))
            own.frame = button.bounds
            own.autoresizingMask = [.width, .height]
            button.addSubview(own)
        }
        own.pressed = { [weak self] in self?.press() }
        presses = PillPresses { [weak self] in
            self?.place(at: $0)
        } told: { [weak self] in
            self?.take($0)
        }
        show(pill)
    }

    /// This one from here on, in the same place.
    func show(_ pill: ApplePill) {
        // The one before isn't left pressed.
        take(.up)
        (self.pill, pressed, count) = (pill, own, count + 1)
        item.button?.setAccessibilityLabel(pill.kind.name)
        follow(count)
    }

    /// As wide as the pill, which changes with what's in it, and with buttons on its card for as long as that's open.
    private func follow(_ count: Int) {
        guard count == self.count else { return }
        withObservationTracking {
            if let width = pill.pill?.size.width, width != item.length { item.length = width }
            draw()
            presses?.follow()
            card.show(pill.buttons, on: pill.card)
            pill.isOpen ? watchClicks() : ignoreClicks()
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow(count) }
        }
    }

    private var views: [LiveView] { [own] + copies.allObjects }

    private func draw() { for view in views { view.show(view === pressed ? pill.pill : pill.copy ?? pill.pill) } }

    func remove() {
        count += 1
        ignoreClicks()
        presses?.remove()
        card.show([], on: nil)
        NSStatusBar.system.removeStatusItem(item)
    }

    @objc(createReplicantViewOfStatusItem:) private func copy(of item: NSStatusItem) -> NSView {
        let view = LiveView()
        view.frame = CGRect(origin: .zero, size: pill.pill?.size ?? .zero)
        view.show(pill.copy ?? pill.pill)
        copies.add(view)
        return view
    }

    // MARK: Pressed

    /// Of the pill that's there, in whichever menu bar.
    private func place(at point: CGPoint) -> CGRect? { views.lazy.compactMap(\.place).first { $0.contains(point) } }

    /// macOS has every press come to the item itself, wherever the copy is that it was on.
    @objc private func press() { take(.pill) }

    /// The pill's own code has it open or close as the pointer goes down on it, and lights it up until that's up again.
    private func take(_ click: ApplePill.Click) {
        if click == .up {
            guard isDown else { return }
            isDown = false
            return pill.click(.up)
        }
        // The one that closes it is never one that opens it again.
        if let closed, .now - closed < .seconds(0.3) { return }
        let pointer = NSEvent.mouseLocation, there = views.first { $0.place?.contains(pointer) == true } ?? own
        // On another display than the one it's open on, it only closes.
        guard !pill.isOpen || there === pressed else { return pill.click(.elsewhere) }
        pressed = there
        draw()
        guard let place = there.place else { return }
        let other = views.first { $0 !== there }?.place
        isDown = click == .down
        pill.click(click, at: .init(own: ApplePill.Place.fromTop(place), copy: other.map(ApplePill.Place.fromTop), isDark: there.isDark))
    }

    /// macOS tells of none that isn't on the pill.
    private func watchClicks() {
        guard clicks.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        clicks = [
            NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in MainActor.assumeIsolated { self?.click(event) } },
            NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                MainActor.assumeIsolated { self?.click(event) }
                return event
            },
        ].compactMap { $0 }
    }

    private func ignoreClicks() {
        clicks.forEach(NSEvent.removeMonitor)
        clicks = []
    }

    private func click(_ event: NSEvent) {
        // Where it was: the pointer may be further on by now. In no window of Glance's, it's a place on the screen already.
        let place = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        // One on the card, or on what's open from it, is the card's, and one on the pill the pill's own.
        guard pill.card?.frame.contains(place) == false, !card.isOpen(at: place), !views.contains(where: { $0.place?.contains(place) == true }) else { return }
        closed = .now
        pill.click(.elsewhere)
    }
}

/// Clear, over the menu bar where the pill is, for as long as the pointer is on that, and takes the presses there. macOS lights
/// up any app's item that's pressed, 10 points wider than what's in it on either side, and has no way for the app to say
/// otherwise (read from MenuBarAgent, 27.4). So none reaches the item, and all that's lit is the pill, by its own code (the
/// user, 2026-12-31: "the menubar pill click state is wider than pill itself").
@available(macOS 27.3, *)
@MainActor
final class PillPresses {
    let panel: TourPanel
    private let find: (CGPoint) -> CGRect?
    private let view: Clear
    private var monitors: [Any] = []

    /// `find` tells where the pill is that a place on the screen is on.
    init(level: NSWindow.Level = TourBanner.level, over find: @escaping (CGPoint) -> CGRect?, told: @escaping (ApplePill.Click) -> Void) {
        (self.find, view) = (find, Clear(told))
        panel = TourPanel(frame: .zero, content: view)
        panel.ignoresMouseEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.setAccessibilityElement(false)
        panel.level = level
        panel.orderFrontRegardless()
        view.left = { [weak self] in self?.follow() }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in MainActor.assumeIsolated { self?.follow() } },
            NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                MainActor.assumeIsolated { self?.follow() }
                return event
            },
        ].compactMap { $0 }
    }

    /// Where the pointer is, or the pill has gone. What's down on it stays its own until it's up again.
    func follow(_ pointer: CGPoint = NSEvent.mouseLocation) {
        guard !view.isDown else { return }
        // Windows are whole points wide.
        let place = find(pointer)?.integral
        if let place, place != panel.frame { panel.setFrame(place, display: false) }
        if panel.ignoresMouseEvents != (place == nil) { panel.ignoresMouseEvents = place == nil }
    }

    func remove() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        view.letGo()
        panel.orderOut(nil)
    }

    private final class Clear: NSView {
        private let told: (ApplePill.Click) -> Void
        private(set) var isDown = false
        var left: () -> Void = {}

        init(_ told: @escaping (ApplePill.Click) -> Void) {
            self.told = told
            super.init(frame: .zero)
            setAccessibilityElement(false)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseExited(with event: NSEvent) { left() }

        override func mouseDown(with event: NSEvent) {
            isDown = true
            told(.down)
        }

        override func mouseUp(with event: NSEvent) { letGo() }

        /// Wherever that is, as macOS takes it (an `NSPressGestureRecognizer`), or as it goes in the middle of a press.
        func letGo() {
            guard isDown else { return }
            isDown = false
            told(.up)
            left()
        }
    }
}

/// Glance's own buttons over those Apple draws on an open card, clear, in a window one level over the card's: none of what's
/// pressed there reaches Apple's. Under it, as they were at first, no press reached them (the user, 2026-12-27: "the buttons
/// dont work on any of them"). What opens from one is macOS's own popover, with what Apple's code draws for it inside.
@available(macOS 27.3, *)
@MainActor
final class PillCard {
    private(set) var panel: TourPanel?
    private(set) var popover: NSPopover?

    /// Nothing, once it's closed.
    func show(_ buttons: [ApplePill.CardButton], on card: ApplePill.Card?) {
        guard let card else {
            closeMenu()
            panel?.orderOut(nil)
            panel = nil
            return
        }
        let panel = panel ?? TourPanel(frame: card.frame, content: Card { [weak self] in self?.closeMenu() })
        // The same ones as long as there are as many: one may just be pressed.
        while let last = panel.contentView?.subviews.last, let count = panel.contentView?.subviews.count, count > buttons.count { last.removeFromSuperview() }
        while let view = panel.contentView, view.subviews.count < buttons.count { view.addSubview(Press()) }
        for (view, button) in zip(panel.contentView?.subviews ?? [], buttons) { (view as? Press)?.show(button) { [weak self] in self?.press(button, $0) } }
        if let popover, let menu = buttons.compactMap(\.menu).first { show(menu, in: popover) }
        if panel.frame != card.frame { panel.setFrame(card.frame, display: false) }
        panel.level = .init(card.level + 1)
        guard self.panel == nil else { return }
        self.panel = panel
        panel.becomesKeyOnlyIfNeeded = true
        // Said outright, or a click on what's clear goes on to what's under it.
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
    }

    /// Any press closes what's open, and on what it's open from that's all of it.
    private func press(_ button: ApplePill.CardButton, _ view: NSView) {
        let wasOpen = popover != nil
        closeMenu()
        if let menu = button.menu, !wasOpen { open(menu, from: view) }
        button.press()
    }

    /// What's in it is there to do with a call that's going on, so all a press does in it is close it, as on the real one.
    private func open(_ menu: ApplePill.Layer, from button: NSView) {
        let shown = LiveView(), press = Press(), holder = NSViewController(), popover = NSPopover()
        shown.frame.size = menu.size
        press.show(.init(name: String(localized: "Close"), place: shown.bounds)) { [weak self] _ in self?.closeMenu() }
        press.autoresizingMask = [.width, .height]
        shown.addSubview(press)
        holder.view = shown
        popover.contentViewController = holder
        show(menu, in: popover)
        // The card is dark in both looks, and what's in this too.
        (popover.behavior, popover.appearance) = (.applicationDefined, NSAppearance(named: .darkAqua))
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: button.isFlipped ? .maxY : .minY)
        self.popover = popover
    }

    private func show(_ menu: ApplePill.Layer, in popover: NSPopover) {
        (popover.contentViewController?.view as? LiveView)?.show(menu)
        if popover.contentSize != menu.size { popover.contentSize = menu.size }
    }

    private func closeMenu() {
        popover?.close()
        popover = nil
    }

    /// Whether a place on the screen is on what's open from the card.
    func isOpen(at point: CGPoint) -> Bool {
        guard let view = popover?.contentViewController?.view, let window = view.window else { return false }
        return window.convertToScreen(view.convert(view.bounds, to: nil)).contains(point)
    }

    private final class Card: NSView {
        private let pressed: () -> Void

        init(_ pressed: @escaping () -> Void) {
            self.pressed = pressed
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { pressed() }
    }

    private final class Press: NSButton {
        private var does: (NSView) -> Void = { _ in }

        init() {
            super.init(frame: .zero)
            (title, isBordered, isTransparent, target, action) = ("", false, true, self, #selector(press))
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        func show(_ button: ApplePill.CardButton, _ does: @escaping (NSView) -> Void) {
            (frame, self.does) = (button.place, does)
            setAccessibilityLabel(button.name)
        }

        @objc private func press() { does(self) }

        /// The first click counts, as Glance is hardly ever the app in front.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// What's in a helper's layer, here as it goes on there, in the middle.
@available(macOS 27.3, *)
final class LiveView: NSView {
    /// Private: a layer that shows another program's.
    private let host = (NSClassFromString("CALayerHost") as? CALayer.Type)?.init()
    private var size = CGSize.zero
    var pressed: () -> Void = {}

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(false)
        guard let host else { return }
        host.anchorPoint = .zero
        layer?.addSublayer(host)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ shown: ApplePill.Layer?) {
        guard let shown else { return }
        if host?.value(forKey: "contextId") as? UInt32 != shown.number { host?.setValue(shown.number, forKey: "contextId") }
        guard size != shown.size else { return }
        size = shown.size
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host?.position = CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
        CATransaction.commit()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { pressed() }

    /// Where it is on the screen: as wide as what's in it, and as high as the menu bar.
    var place: CGRect? {
        guard let window else { return nil }
        let middle = window.convertToScreen(convert(bounds, to: nil)).midX
        return CGRect(x: middle - size.width / 2, y: window.frame.minY, width: size.width, height: window.frame.height)
    }

    var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
