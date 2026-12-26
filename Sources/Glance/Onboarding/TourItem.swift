//
//  TourItem.swift
//  Glance
//
//  Created by Gaty on 26/12/2026.
//

import AppKit

/// A menu bar item of Glance's that shows one of macOS's own pills (see `ApplePill`). macOS places it, brings it in and takes
/// it away as any other, asks for a copy of it for every menu bar there is, and says when it's pressed. All that's seen of it,
/// and what a press does, is the pill's own code's. A pill itself macOS lets only Apple's programs have there, and what's in any
/// other app's Live Activity it keeps as a picture (the user, 2026-12-25: "call what apple does").
@available(macOS 27.3, *)
@MainActor
final class TourItem: NSObject, @MainActor NSStatusItemExpandedInterfaceDelegate {
    private let item: NSStatusItem, pill: ApplePill
    private let own = LiveView(), copies = NSHashTable<LiveView>.weakObjects()
    /// The one that's pressed: only that menu bar's opens.
    private var pressed: LiveView
    private var clicks: [Any] = []
    private var wasOpen = false
    /// When its card last closed.
    private var closed: ContinuousClock.Instant?

    init(_ pill: ApplePill) {
        self.pill = pill
        pressed = own
        item = NSStatusBar.system.statusItem(withLength: pill.pill?.size.width ?? 0)
        super.init()
        // With a place of its own among the items, not that of Glance's.
        item.autosaveName = "Tour"
        // Private: who's asked for each menu bar's copy, which would else be a picture that stands still.
        if item.responds(to: NSSelectorFromString("setDelegate:")) { item.setValue(self, forKey: "delegate") }
        item.expandedInterfaceDelegate = self
        guard let button = item.button else { return }
        button.setAccessibilityLabel(pill.kind.name)
        own.frame = button.bounds
        own.autoresizingMask = [.width, .height]
        button.addSubview(own)
        follow()
    }

    /// As wide as the pill, which changes with what's in it, and open for as long as it says.
    private func follow() {
        withObservationTracking {
            if let width = pill.pill?.size.width, width != item.length { item.length = width }
            show()
            if wasOpen, !pill.isOpen { close() }
            wasOpen = pill.isOpen
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    private var views: [LiveView] { [own] + copies.allObjects }

    private func show() { for view in views { view.show(view === pressed ? pill.pill : pill.copy ?? pill.pill) } }

    func remove() {
        close()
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

    func statusItem(_ item: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        // The press that closes it is never one that opens it again.
        if let closed, .now - closed < .seconds(0.3) { return session.cancel() }
        let pointer = NSEvent.mouseLocation, views = views
        // From the keyboard, or by VoiceOver, it's the item itself.
        pressed = views.first { $0.place?.contains(pointer) == true } ?? own
        guard let place = pressed.place else { return session.cancel() }
        show()
        let other = views.first { $0 !== pressed }?.place
        pill.click(.pill, at: .init(own: ApplePill.Place.fromTop(place), copy: other.map(ApplePill.Place.fromTop), isDark: pressed.isDark))
        watchClicks()
    }

    /// macOS tells of no click once it's open, not even on the pill, and leaves closing it to who opened it.
    private func watchClicks() {
        guard clicks.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        clicks = [
            NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in MainActor.assumeIsolated { self?.click() } },
            NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                MainActor.assumeIsolated { self?.click() }
                return event
            },
        ].compactMap { $0 }
    }

    private func click() {
        let pointer = NSEvent.mouseLocation
        // One on the card is the card's.
        guard let card = pill.card, !card.contains(pointer) else { return }
        pill.click(pressed.place?.contains(pointer) == true ? .pill : .elsewhere)
    }

    func statusItemDidEndExpandedInterfaceSession(_ item: NSStatusItem, animated: Bool) {
        if pill.isOpen { pill.click(.elsewhere) }
    }

    /// Its card is closed, so macOS's part in it is over too.
    private func close() {
        guard !clicks.isEmpty else { return }
        clicks.forEach(NSEvent.removeMonitor)
        clicks = []
        closed = .now
        item.expandedInterfaceSession?.cancel()
    }
}

/// What's in a helper's layer, here as it goes on there, in the middle. The pointer goes through it.
@available(macOS 27.3, *)
final class LiveView: NSView {
    /// Private: a layer that shows another program's.
    private let host = (NSClassFromString("CALayerHost") as? CALayer.Type)?.init()
    private var size = CGSize.zero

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

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Where it is on the screen: as wide as what's in it, and as high as the menu bar.
    var place: CGRect? {
        guard let window else { return nil }
        let middle = window.convertToScreen(convert(bounds, to: nil)).midX
        return CGRect(x: middle - size.width / 2, y: window.frame.minY, width: size.width, height: window.frame.height)
    }

    var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
