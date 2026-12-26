//
//  TourItem.swift
//  Glance
//
//  Created by Gaty on 26/12/2026.
//

import AppKit
import SwiftUI

/// A menu bar item of Glance's that is one of macOS's own pills (see `ApplePill`). macOS places it, brings it in, takes it away
/// and lights it as any other, asks for a copy of it for every menu bar there is, and says when what it opens to is to open and
/// to fold. A pill itself macOS lets only Apple's programs have there, and what's in any other app's Live Activity it keeps as
/// a picture (the user, 2026-12-25: "call what apple does").
@available(macOS 27.3, *)
@MainActor
final class TourItem: NSObject, @MainActor NSStatusItemExpandedInterfaceDelegate {
    private let item: NSStatusItem, pill: ApplePill
    private var card: PillCard?
    private var clicks: [Any] = []
    /// When a click last closed the card.
    private var closed: ContinuousClock.Instant?

    init(_ pill: ApplePill) {
        self.pill = pill
        item = NSStatusBar.system.statusItem(withLength: pill.pill?.size.width ?? 0)
        super.init()
        // With a place of its own among the items, not that of Glance's.
        item.autosaveName = "Tour"
        // Private: who's asked for each menu bar's copy, which would else be a picture that stands still.
        if item.responds(to: NSSelectorFromString("setDelegate:")) { item.setValue(self, forKey: "delegate") }
        item.expandedInterfaceDelegate = self
        guard let button = item.button else { return }
        button.setAccessibilityLabel(pill.kind.name)
        let view = Self.view(PillInMenuBar(pill: pill, opens: true))
        view.frame = button.bounds
        view.autoresizingMask = [.width, .height]
        button.addSubview(view)
        fit()
    }

    /// As wide as the pill, which changes with what's in it.
    private func fit() {
        withObservationTracking {
            if let width = pill.pill?.size.width, width != item.length { item.length = width }
        } onChange: { [weak self] in
            Task { @MainActor in self?.fit() }
        }
    }

    func remove() {
        item.expandedInterfaceSession?.cancel()
        fold(animated: true)
        NSStatusBar.system.removeStatusItem(item)
    }

    @objc(createReplicantViewOfStatusItem:) private func copy(of item: NSStatusItem) -> NSView {
        let view = Self.view(PillInMenuBar(pill: pill, opens: false))
        view.frame = CGRect(origin: .zero, size: pill.pill?.size ?? .zero)
        return view
    }

    private static func view(_ pill: PillInMenuBar) -> NSView {
        let view = Through(rootView: pill)
        view.sizingOptions = []
        return view
    }

    /// The pointer is the item's.
    private final class Through: NSHostingView<PillInMenuBar> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    // MARK: Its card, as macOS says

    func statusItem(_ item: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        // The click that closes it is never one that opens it again.
        if let closed, .now - closed < .seconds(0.3) { return session.cancel() }
        guard let window = item.button?.window, let screen = window.screen, let size = pill.card?.size else { return session.cancel() }
        pill.isOpen = true
        // macOS's own light behind it, which it leaves to who opens.
        item.button?.isHighlighted = true
        card = PillCard(pill, size, under: window.frame, on: screen.frame)
        watchClicks()
    }

    /// macOS tells of no click once it's open, not even on the pill, and leaves closing it to who opened it.
    private func watchClicks() {
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        clicks = [
            NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in MainActor.assumeIsolated { self?.close() } },
            NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                MainActor.assumeIsolated {
                    // One on the card is the card's.
                    guard let self, self.card?.has(event.window) != true else { return }
                    self.close()
                }
                return event
            },
        ].compactMap { $0 }
    }

    private func close() {
        guard let session = item.expandedInterfaceSession else { return }
        closed = .now
        session.cancel()
    }

    func statusItemDidEndExpandedInterfaceSession(_ item: NSStatusItem, animated: Bool) { fold(animated: animated) }

    private func fold(animated: Bool) {
        clicks.forEach(NSEvent.removeMonitor)
        clicks = []
        pill.isOpen = false
        item.button?.isHighlighted = false
        card?.close(animated: animated)
        card = nil
    }
}

/// How macOS brings a pill and its card in, and takes them away: `MenuBarAgentSettings` on macOS 27.4.
private enum PillMotion {
    static let on = Animation.spring(response: 0.5, dampingFraction: 0.8), off = Animation.spring(response: 0.35, dampingFraction: 0.75)

    /// As `off`, for a layer that goes clear.
    static var fade: CAAnimation {
        let fade = CASpringAnimation(perceptualDuration: 0.35, bounce: 0.25)
        fade.keyPath = "opacity"
        fade.fromValue = 1
        fade.duration = fade.settlingDuration
        return fade
    }
}

/// The pill, or, while its card is open, the arrow macOS has in its place.
@available(macOS 27.3, *)
private struct PillInMenuBar: View {
    let pill: ApplePill
    /// It's the one whose card opens, not a copy in another menu bar.
    let opens: Bool

    var body: some View {
        let isOpen = opens && pill.isOpen
        ZStack {
            if let layer = pill.pill { LiveLayer(layer: layer).opacity(isOpen ? 0 : 1) }
            if isOpen { Image(systemName: "chevron.up").font(.system(size: 14, weight: .medium)).transition(.opacity) }
        }
        .animation(isOpen ? PillMotion.on : PillMotion.off, value: isOpen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

/// What's in a helper's layer, here as it goes on there. The pointer goes through it.
@available(macOS 27.3, *)
private struct LiveLayer: NSViewRepresentable {
    let layer: ApplePill.Layer
    /// How round what's in it is cut.
    var corners = 0.0

    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ view: Host, context: Context) { view.show(layer.number, corners: corners) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? { layer.size }

    final class Host: NSView {
        /// Private: a layer that shows another program's.
        private let host = (NSClassFromString("CALayerHost") as? CALayer.Type)?.init()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.cornerCurve = .continuous
            guard let host else { return }
            host.anchorPoint = .zero
            layer?.addSublayer(host)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        func show(_ number: UInt32, corners: CGFloat) {
            if host?.value(forKey: "contextId") as? UInt32 != number { host?.setValue(number, forKey: "contextId") }
            layer?.cornerRadius = corners
            layer?.masksToBounds = corners > 0
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// The card a pill opens to, under it and on glass, as macOS has its own: what the app draws is there at once, the glass comes
/// in behind it, and both go together. The keyboard stays with the app in front.
@available(macOS 27.3, *)
@MainActor
private final class PillCard {
    /// How far it's under the menu bar, how near it gets to the display's sides, and room for the glass's edge.
    private static let gap = 1.0, clear = 8.0, edge = 8.0
    private let window: TourPanel, whole = NSView()

    init(_ pill: ApplePill, _ size: CGSize, under item: CGRect, on screen: CGRect) {
        let x = min(max(item.midX - size.width / 2, screen.minX + Self.clear), screen.maxX - Self.clear - size.width)
        let frame = CGRect(x: x - Self.edge, y: item.minY - Self.gap - size.height - Self.edge, width: size.width + 2 * Self.edge, height: size.height + Self.edge)
        window = TourPanel(frame: frame, content: NSView())
        window.title = pill.kind.name
        window.level = .popUpMenu
        window.becomesKeyOnlyIfNeeded = true
        // Clicks go to it, even where it's clear.
        window.ignoresMouseEvents = false
        // macOS has all in its own as on a dark Mac, whichever this is.
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NotchHostingView(rootView: CardOnGlass(pill: pill))
        host.sizingOptions = []
        for (view, on) in [(whole, window.contentView), (host, whole)] {
            view.frame = CGRect(origin: .zero, size: frame.size)
            view.autoresizingMask = [.width, .height]
            on?.addSubview(view)
        }
        whole.wantsLayer = true
        window.orderFrontRegardless()
    }

    func has(_ window: NSWindow?) -> Bool { window === self.window }

    /// As one layer: in SwiftUI, what's lighter than the glass under it would turn dark as it fades.
    func close(animated: Bool) {
        window.ignoresMouseEvents = true
        guard animated, let layer = whole.layer else { return window.orderOut(nil) }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [window] in window.orderOut(nil) }
        layer.add(PillMotion.fade, forKey: "fade")
        layer.opacity = 0
        CATransaction.commit()
    }
}

@available(macOS 27.3, *)
private struct CardOnGlass: View {
    let pill: ApplePill

    var body: some View {
        if let card = pill.card {
            let corners = min(card.size.height / 2, 24)
            LiveLayer(layer: card, corners: corners)
                .accessibilityLabel(pill.kind.name)
                .overlay(alignment: .topLeading) { buttons }
                .background { CardGlass(corners: corners) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // Places are from the left, whichever way is read.
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var buttons: some View {
        ForEach(Array(pill.buttons.enumerated()), id: \.offset) { _, button in
            Button(action: button.press) { Color.clear.contentShape(.circle) }
                .buttonStyle(.plain)
                .accessibilityLabel(button.name)
                .frame(width: button.place.width, height: button.place.height)
                .offset(x: button.place.minX, y: button.place.minY)
        }
    }
}

/// Under what the app draws, not round it, or that would come in with it. It's the glass macOS has a card on: regular, as light
/// or dark as it's told whatever's behind it, and with no shadow. SwiftUI keeps the last two to itself (see `FadingGlass`);
/// without them it's the regular one.
private struct CardGlass: View {
    let corners: CGFloat
    @State private var isIn = false

    private static let glass: Glass = {
        let parts = ["$s7SwiftUI6_GlassV8adaptiveyACSbF", "$s7SwiftUI6_GlassV15excludingShadowyACSbF"]
        guard parts.allSatisfy({ dlsym(UnsafeMutableRawPointer(bitPattern: -2), $0) != nil }), FadingGlass.laidOutAsGlass else { return .regular }
        return Glass.regular.privateAdaptive(false).privateExcludingShadow(true)
    }()

    var body: some View {
        ZStack {
            if isIn { Color.clear.glassEffect(Self.glass, in: .rect(cornerRadius: corners, style: .continuous)).glassEffectTransition(.materialize) }
        }
        .animation(PillMotion.on, value: isIn)
        .onAppear { isIn = true }
        .accessibilityHidden(true)
    }
}

/// SwiftUI's own, for `CardGlass`: public only for the weak link (see `FadingGlass`).
extension Glass {
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV8adaptiveyACSbF")
    public func privateAdaptive(_ on: Bool) -> Glass
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV15excludingShadowyACSbF")
    public func privateExcludingShadow(_ on: Bool) -> Glass
}
