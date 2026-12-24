//
//  ControlCarrier.swift
//  Glance
//
//  Created by Gaty on 22/12/2026.
//

import AppKit
import SwiftUI

/// Arranging the player's two buttons by hand, as the Mac's own Customize Toolbar arranges a toolbar's: a
/// control is carried from its row to either side of the player in the picture above, from one side to the
/// other, or off it. The picture keeps up: both sides show they can take it, the one it's over makes room,
/// and let go there, it settles into the player's own symbol.
@MainActor
@Observable
final class ControlCarrier {
    /// What's carried, and the side of the player it was taken off, if it was there.
    private(set) var carried: PlayerSlot?
    private(set) var from: ControlPlace?
    /// The side it's over, which takes it if it's let go.
    private(set) var over: ControlPlace?
    /// The side it's settling into, whose symbol shows once it's there.
    private(set) var landing: ControlPlace?
    /// The sides with nothing on them in the picture meanwhile: where it came from, and where it's over.
    private(set) var gaps: Set<ControlPlace> = []
    /// The side just given a control, lit for a moment.
    private(set) var given: ControlPlace?
    /// The side given one last: a click gives the other next (see `ControlSides.place(for:after:)`).
    private(set) var last: ControlPlace?
    /// How what's carried is drawn, over the window.
    private(set) var drawn: Drawn?

    struct Drawn: Equatable {
        let control: PlayerSlot
        /// In the window, from its top left.
        var place: CGPoint
        var scale: CGFloat = 1
        var opacity = 1.0
        var lifted = false
    }

    /// The picture in its window, and the player in the picture.
    @ObservationIgnored let picture = WindowAnchor()
    @ObservationIgnored var places: PlayerPlaces?
    @ObservationIgnored private let put: (PlayerSlot, ControlPlace?) -> Void
    @ObservationIgnored private var origin = CGPoint.zero
    @ObservationIgnored private var window: CarryWindow?
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var fading: Task<Void, Never>?
    @ObservationIgnored private var escape: Any?

    init(put: @escaping (PlayerSlot, ControlPlace?) -> Void = { ControlSides.chosen.put($0, on: $1) }) {
        self.put = put
    }

    /// One's being carried by hand, or on its way to its place.
    var isBusy: Bool { drawn != nil }
    func isDrawn(_ control: PlayerSlot?) -> Bool { control != nil && drawn?.control == control }

    /// The player's sides as the picture has them meanwhile, with room made for what's carried; nil with
    /// nothing under way.
    func sides(with chosen: ControlSides) -> ControlSides? {
        guard !gaps.isEmpty else { return nil }
        var sides = chosen
        for place in gaps { sides[place] = .empty }
        return sides
    }

    // MARK: A click

    /// Puts a control in the player, or takes it out; whether it's there now.
    @discardableResult
    func toggle(_ control: PlayerSlot, in sides: ControlSides) -> Bool {
        guard sides.place(of: control) == nil else {
            put(control, nil)
            return false
        }
        let place = sides.place(for: control, after: last)
        put(control, place)
        light(place)
        return true
    }

    private func light(_ place: ControlPlace) {
        last = place
        withAnimation(.easeOut(duration: 0.12)) { given = place }
        fading?.cancel()
        fading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.45))
            guard let self, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.4)) { self.given = nil }
        }
    }

    // MARK: Carrying one

    /// Lifts a control off its row or, with `from`, off the player, from where it is to the pointer, both
    /// in the window, from its top left.
    func lift(_ control: PlayerSlot, from place: ControlPlace?, at origin: CGPoint, to pointer: CGPoint, over window: NSWindow?) {
        end()
        self.origin = origin
        drawn = Drawn(control: control, place: origin)
        if let window { self.window = CarryWindow(over: window, carrying: self) }
        watchEscape()
        withAnimation(Self.motion(.easeOut(duration: 0.12))) {
            carried = control
            from = place
            gaps = Set([place].compactMap(\.self))
        }
        withAnimation(Self.motion(.spring(response: 0.24, dampingFraction: 0.78))) {
            drawn?.place = pointer
            drawn?.scale = 1.3
            drawn?.lifted = true
        }
        move(to: pointer)
    }

    func move(to pointer: CGPoint) {
        guard carried != nil else { return }
        // Close behind the pointer, so that it still comes up to it from its row.
        withAnimation(.interactiveSpring(response: 0.09, dampingFraction: 0.9)) { drawn?.place = pointer }
        let side = self.side(under: pointer)
        if side != over {
            comeOver(side)
            // As macOS taps when what's dragged lines up with where it goes.
            if side != nil { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        // Off the player, letting go takes it out, as off a toolbar.
        (from != nil && side == nil ? NSCursor.disappearingItem : NSCursor.arrow).set()
    }

    /// The side it's come over makes room for it.
    private func comeOver(_ side: ControlPlace?) {
        withAnimation(Self.motion(.smooth(duration: 0.2))) {
            over = side
            gaps = Set([from, side].compactMap(\.self))
        }
    }

    /// Into the side it's over; or, off the player, out of it; or back where it came from.
    func letGo() {
        guard let control = carried else { return }
        let side = over, came = from
        stopCarrying()
        if let side, side != came {
            // What it changes places with shows as it lands, too.
            put(control, side)
            settle(into: side)
            light(side)
        } else if came != nil, side == nil {
            put(control, nil)
            gaps = []
            withAnimation(.easeIn(duration: 0.2)) {
                drawn?.scale = 0.4
                drawn?.opacity = 0
            }
            finish(after: 0.22)
        } else {
            goBack(to: came)
        }
    }

    /// Nothing changes: it goes back where it came from.
    func cancel() {
        guard carried != nil else { return }
        let came = from
        stopCarrying()
        goBack(to: came)
    }

    private func stopCarrying() {
        NSCursor.arrow.set()
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
        withAnimation(Self.motion(.smooth(duration: 0.25))) {
            carried = nil
            from = nil
            over = nil
        }
    }

    /// Down onto its place in the player, giving way to the player's own symbol there.
    private func settle(into side: ControlPlace) {
        landing = side
        guard let target = middle(of: side), !Self.reducesMotion else {
            withAnimation(.easeOut(duration: 0.2)) {
                drawn?.opacity = 0
                arrive()
            }
            return finish(after: 0.22)
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            drawn?.place = target
            drawn?.scale = 0.8
            drawn?.lifted = false
        }
        finish(after: 0.42) { [weak self] in
            try? await Task.sleep(for: .seconds(0.13))
            guard let self, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { self.drawn?.opacity = 0 }
            withAnimation(.smooth(duration: 0.24)) { self.arrive() }
        }
    }

    /// The player's own symbols show, where they are now.
    private func arrive() {
        landing = nil
        gaps = []
    }

    private func goBack(to side: ControlPlace?) {
        landing = side
        withAnimation(Self.motion(.smooth(duration: 0.2))) { gaps = Set([side].compactMap(\.self)) }
        withAnimation(Self.motion(.spring(response: 0.34, dampingFraction: 0.88))) {
            drawn?.place = origin
            drawn?.scale = side == nil ? 1 : 0.8
            drawn?.lifted = false
        }
        finish(after: 0.36) { [weak self] in
            guard side != nil else { return }
            try? await Task.sleep(for: .seconds(0.16))
            guard let self, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { self.drawn?.opacity = 0 }
            withAnimation(.smooth(duration: 0.24)) { self.arrive() }
        }
    }

    private func finish(after seconds: Double, meanwhile: @escaping () async -> Void = {}) {
        ending = Task { [weak self] in
            let start = ContinuousClock.now
            await meanwhile()
            guard !Task.isCancelled else { return }
            try? await Task.sleep(until: start + .seconds(seconds), clock: .continuous)
            guard let self, !Task.isCancelled else { return }
            self.end()
        }
    }

    /// Whatever was under way is over, at once.
    private func end() {
        ending?.cancel()
        ending = nil
        if carried != nil { stopCarrying() }
        if landing != nil || !gaps.isEmpty { arrive() }
        drawn = nil
        window?.leave()
        window = nil
    }

    // MARK: Where things are

    /// The middle of the button on a side, in the window.
    private func middle(of side: ControlPlace) -> CGPoint? {
        guard let places, let frame = picture.frame else { return nil }
        return CGPoint(x: frame.minX + places[side].x, y: frame.minY + places[side].y)
    }

    /// The side a point of the window is over: the half of the player it's in, or a little around it, inside
    /// the picture.
    private func side(under point: CGPoint) -> ControlPlace? {
        guard let places, let frame = picture.frame, let left = middle(of: .left), let right = middle(of: .right) else { return nil }
        let reach = places.player.offsetBy(dx: frame.minX, dy: frame.minY).insetBy(dx: -Self.reach, dy: -Self.reach)
        guard frame.contains(point), reach.contains(point) else { return nil }
        return point.x < (left.x + right.x) / 2 ? .left : .right
    }

    /// How near the player is near enough.
    private static let reach: CGFloat = 24

    private func watchEscape() {
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.cancel() }
            return nil
        }
    }

    private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private static func motion(_ animation: Animation) -> Animation? { reducesMotion ? nil : animation }
}

/// Where the player and its two buttons are in a picture of it, in the picture's points, from the left.
struct PlayerPlaces: Equatable {
    var player: CGRect
    var left: CGPoint
    var right: CGPoint

    subscript(place: ControlPlace) -> CGPoint { place == .left ? left : right }

    /// The side whose button a point is on.
    func side(at point: CGPoint, within reach: CGFloat) -> ControlPlace? {
        ControlPlace.allCases.first { hypot(self[$0].x - point.x, self[$0].y - point.y) <= reach }
    }
}

/// The player's two sides in the picture while a control is carried: a soft circle where each button goes,
/// brighter under what's carried, and the one just given a control lit a moment, as the pointer lights a
/// button in the notch.
struct ControlWells: View {
    let carrier: ControlCarrier
    let places: PlayerPlaces
    /// Preview points per screen point.
    let scale: CGFloat

    var body: some View {
        ZStack {
            ForEach(ControlPlace.allCases) { side in
                let under = carrier.over == side || carrier.landing == side
                let shown = under ? 0.24 : carrier.given == side ? 0.18 : carrier.carried != nil ? 0.1 : 0
                Circle()
                    .fill(.white.opacity(shown))
                    .frame(width: NowPlayingView.hitbox * scale, height: NowPlayingView.hitbox * scale)
                    .scaleEffect(under ? 1.12 : 1)
                    .position(places[side])
            }
        }
        // From the left, as its places are told, where SwiftUI turns them round with the page.
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: places, initial: true) { carrier.places = places }
    }
}

/// Where a view is in its window, whichever hosting view it's in: Settings' rows and the picture above them
/// are in two.
@MainActor
final class WindowAnchor {
    fileprivate(set) weak var view: NSView?

    var window: NSWindow? { view?.window }
    /// From the window's top left, as SwiftUI tells places.
    var frame: CGRect? {
        guard let view, let window = view.window else { return nil }
        let rect = view.convert(view.bounds, to: nil)
        return CGRect(x: rect.minX, y: window.frame.height - rect.maxY, width: rect.width, height: rect.height)
    }

    fileprivate struct Marker: NSViewRepresentable {
        let anchor: WindowAnchor

        final class Unclickable: NSView {
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
        }

        func makeNSView(context: Context) -> NSView {
            let view = Unclickable()
            anchor.view = view
            return view
        }

        func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
    }
}

extension View {
    /// Tells `anchor` where this is in its window.
    func anchored(to anchor: WindowAnchor) -> some View { background { WindowAnchor.Marker(anchor: anchor) } }
}

/// What's carried is drawn in a clear window of its own, over the whole of the one it's carried in and a
/// little more, as macOS draws what's dragged: above every part of the page, and free to leave it.
private final class CarryWindow: NSPanel {
    private static let margin: CGFloat = 80

    init(over window: NSWindow, carrying carrier: ControlCarrier) {
        super.init(
            contentRect: window.frame.insetBy(dx: -Self.margin, dy: -Self.margin), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        level = window.level
        appearance = window.effectiveAppearance
        let host = NSHostingView(rootView: Carried(carrier: carrier, margin: Self.margin))
        host.sizingOptions = []
        contentView = host
        window.addChildWindow(self, ordered: .above)
        // Drawn where it's lifted from before it moves from there.
        host.layoutSubtreeIfNeeded()
        displayIfNeeded()
    }

    func leave() {
        parent?.removeChildWindow(self)
        orderOut(nil)
    }

    private struct Carried: View {
        let carrier: ControlCarrier
        let margin: CGFloat
        /// The page's, which some symbols turn round with.
        @Environment(\.layoutDirection) private var layoutDirection

        var body: some View {
            GeometryReader { _ in
                if let drawn = carrier.drawn {
                    ControlDisc(control: .slot(drawn.control))
                        .environment(\.layoutDirection, layoutDirection)
                        .shadow(color: .black.opacity(drawn.lifted ? 0.4 : 0), radius: 6, y: 3)
                        .scaleEffect(drawn.scale)
                        .opacity(drawn.opacity)
                        .position(x: drawn.place.x + margin, y: drawn.place.y + margin)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }
}
