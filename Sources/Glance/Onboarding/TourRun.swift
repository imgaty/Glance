//
//  TourRun.swift
//  Glance
//
//  Created by Gaty on 26/12/2026.
//

import AppKit
import SwiftUI

/// Every outline of the tour's liquid on one of its ways, worked out before it leaves: followed anew for each frame
/// as it went, it dropped a third of them, and more as desktops slid (the user, 2026-12-26: "still lags").
final class TourFrames: Sendable {
    // Never changed once made.
    nonisolated(unsafe) let paths: [CGPath]
    /// In seconds.
    let lasts: Double
    /// Where the words on it are by each of them, and when those come in or go.
    let moves: [CATransform3D]
    let fade: Fade?

    struct Fade {
        let shows: Bool
        /// In seconds, from when it leaves.
        let after: Double, takes: Double
    }

    /// Two for each frame of the fastest display, so none falls between two.
    private static let rate = 240.0

    /// `path`: by the seconds since it left. `appears`: with nothing there until it leaves; `goes`: nor once it's over.
    init(lasts: Double, appears: Bool = false, goes: Bool = false, fade: Fade? = nil, words: (@Sendable (Double) -> CGAffineTransform)? = nil, path: @Sendable (Double) -> Path) {
        let count = max(Int((lasts * Self.rate).rounded(.up)), 1)
        (self.lasts, self.fade) = (lasts, fade)
        moves = words.map { words in (0..<count).map { CATransform3DMakeAffineTransform(words(Double($0) / Double(count) * lasts)) } } ?? []
        let nothing = CGMutablePath() as CGPath
        var paths = [CGPath](repeating: nothing, count: count)
        paths.withUnsafeMutableBufferPointer { made in
            nonisolated(unsafe) let made = made
            DispatchQueue.concurrentPerform(iterations: count) { made[$0] = path(Double($0) / Double(count) * lasts).cgPath }
        }
        if appears { paths[0] = nothing }
        if goes { paths.append(nothing) }
        self.paths = paths
    }
}

/// One of them on its way, from a moment on the display's own clock: what two windows draw of it goes together,
/// whatever Glance has to do meanwhile.
struct TourRun: Equatable {
    let frames: TourFrames
    /// By `CACurrentMediaTime`.
    let begins: Double

    /// A few frames from now, so its start isn't missed, and the words on it, which SwiftUI folds from its next frame
    /// on, are never behind it: they stuck out of its sides.
    static var soon: Double { CACurrentMediaTime() + 0.04 }

    static func == (one: TourRun, other: TourRun) -> Bool { one.frames === other.frames && one.begins == other.begins }
}

/// The tour's black: what it is while still, and over that a way it's on, which WindowServer plays by itself.
struct TourBlack<Still: Shape>: View, Animatable {
    var still: Still
    let run: TourRun?

    var animatableData: Still.AnimatableData {
        get { still.animatableData }
        set { still.animatableData = newValue }
    }

    var body: some View { Black(path: still.path(in: .zero).cgPath, run: run).allowsHitTesting(false).accessibilityHidden(true) }

    private struct Black: NSViewRepresentable {
        let path: CGPath
        let run: TourRun?

        func makeNSView(context: Context) -> TourBlackView { TourBlackView() }
        func updateNSView(_ view: TourBlackView, context: Context) { view.show(path, run) }
    }
}

final class TourBlackView: NSView {
    private let black = CAShapeLayer()
    private var run: TourRun?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        black.fillColor = .black
        layer?.addSublayer(black)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        black.contentsScale = window?.backingScaleFactor ?? 2
    }

    func show(_ path: CGPath, _ run: TourRun?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        black.path = path
        guard run != self.run else { return }
        self.run = run
        guard let run else { return black.removeAnimation(forKey: "run") }
        let plays = CAKeyframeAnimation(keyPath: "path")
        plays.values = run.frames.paths
        // Each stays until the next: drops part and run together, so no outline is a bend of the one before.
        plays.calculationMode = .discrete
        plays.duration = run.frames.lasts
        plays.beginTime = black.convertTime(run.begins, from: nil)
        plays.fillMode = .backwards
        plays.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        black.add(plays, forKey: "run")
    }
}

/// The words on the tour's black, moved and faded along with it by WindowServer too, so they keep up with it however
/// busy Glance is. What changes in them has to be seen from within `content`, by what it observes: told from out here,
/// it changes with no transition.
struct TourServed<Content: View>: NSViewRepresentable {
    let run: TourRun?
    /// Whether they're there without one.
    let shows: Bool
    @ViewBuilder let content: Content

    func makeNSView(context: Context) -> TourServedView { TourServedView(rootView: root(context)) }

    func updateNSView(_ view: TourServedView, context: Context) {
        view.rootView = root(context)
        view.show(run, shows: shows)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TourServedView, context: Context) -> CGSize? { nsView.size }

    /// What's set around it is passed on one by one. All at once (`\.self`), SwiftUI kept to what it had read out here, over
    /// what the pictures set for themselves: right to left, their pointer was gone and the lyrics' was cut off.
    private func root(_ context: Context) -> AnyView {
        let around = context.environment
        return AnyView(
            content
                .environment(\.layoutDirection, around.layoutDirection)
                .environment(\.locale, around.locale)
                .environment(\.colorScheme, around.colorScheme)
                .environment(\.controlActiveState, around.controlActiveState)
                .buttonBorderShape(.capsule))
    }
}

final class TourServedView: NSHostingView<AnyView> {
    private var run: TourRun?
    /// Asked for once, as every step's card is one size: asked for as one step gives way to the next, SwiftUI has that one
    /// there at once, over the one that fades.
    private(set) lazy var size = fittingSize

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func show(_ run: TourRun?, shows: Bool) {
        let seen: CGFloat = run?.frames.fade?.shows ?? shows ? 1 : 0
        if alphaValue != seen { alphaValue = seen }
        guard run != self.run, let layer else { return }
        self.run = run
        for key in ["words", "fade"] { layer.removeAnimation(forKey: key) }
        guard let run, let fade = run.frames.fade else { return }
        let begins = layer.convertTime(run.begins, from: nil)
        let moves = CAKeyframeAnimation(keyPath: "transform")
        moves.values = run.frames.moves.map { NSValue(caTransform3D: $0) }
        moves.calculationMode = .discrete
        moves.duration = run.frames.lasts
        moves.beginTime = begins
        moves.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        layer.add(moves, forKey: "words")
        let fades = CABasicAnimation(keyPath: "opacity")
        (fades.fromValue, fades.toValue) = (1 - seen, seen)
        fades.duration = fade.takes
        fades.beginTime = begins + fade.after
        fades.fillMode = .backwards
        fades.timingFunction = CAMediaTimingFunction(name: fade.shows ? .easeOut : .easeIn)
        layer.add(fades, forKey: "fade")
    }
}

/// The dark behind the welcome, which comes and goes by itself as well.
struct TourDim: NSViewRepresentable {
    let dark: Double
    /// How long it takes to get there.
    let takes: Double

    func makeNSView(context: Context) -> TourDimView { TourDimView() }
    func updateNSView(_ view: TourDimView, context: Context) { view.show(dark, over: takes) }
}

final class TourDimView: NSView {
    private let black = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        black.backgroundColor = .black
        black.opacity = 0
        layer?.addSublayer(black)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        black.frame = bounds
        CATransaction.commit()
    }

    func show(_ dark: Double, over takes: Double) {
        guard black.opacity != Float(dark) else { return }
        let fades = CABasicAnimation(keyPath: "opacity")
        fades.fromValue = black.presentation()?.opacity ?? black.opacity
        fades.duration = takes
        fades.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        black.opacity = Float(dark)
        CATransaction.commit()
        black.add(fades, forKey: "fade")
    }
}

/// Whether desktops are sliding, or about to be, by the fingers that slide them (see `NotchSwipes.follow`): what only
/// Glance can move holds still for as long, which leaves macOS less to draw meanwhile.
@MainActor
final class TourCalm: ObservableObject {
    static let shared = TourCalm()

    @Published private(set) var isSliding = false
    private var ends: Task<Void, Never>?
    private var watch: NSObjectProtocol?
    /// How long macOS takes to bring the desktop in once it's let go, at the most: 0.9 s in its log.
    private static let settles = 1.1

    func begin() {
        guard watch == nil else { return }
        watch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TourCalm.shared.arrived() }
        }
        NotchSwipes.shared.follow { TourCalm.shared.touched($0) }
    }

    func end() {
        NotchSwipes.shared.follow(nil)
        if let watch { NSWorkspace.shared.notificationCenter.removeObserver(watch) }
        watch = nil
        ends?.cancel()
        isDown = false
        if isSliding { isSliding = false }
    }

    private var isDown = false

    /// Three fingers or more are on the trackpad for macOS, and not for the notch, or no longer.
    func touched(_ down: Bool) {
        guard down != isDown else { return }
        isDown = down
        ends?.cancel()
        if down {
            if !isSliding { isSliding = true }
        } else {
            over(in: Self.settles)
        }
    }

    /// The desktop slid to is there.
    private func arrived() { if isSliding, !isDown { over(in: 0.05) } }

    private func over(in wait: Double) {
        ends?.cancel()
        ends = Task {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, isSliding else { return }
            isSliding = false
        }
    }
}

/// Keyframes played round after round, held where they are while desktops slide, and on from there.
struct TourLoop<Value, Content: View>: View {
    let timeline: KeyframeTimeline<Value>
    @ViewBuilder let content: (Value) -> Content
    @ObservedObject private var calm = TourCalm.shared
    @State private var clock = Clock()

    init(
        _ initial: Value, @ViewBuilder content: @escaping (Value) -> Content, @KeyframesBuilder<Value> keyframes: () -> some Keyframes<Value>
    ) {
        timeline = KeyframeTimeline(initialValue: initial, content: keyframes)
        self.content = content
    }

    var body: some View {
        TimelineView(.animation(paused: calm.isSliding)) { now in
            content(timeline.value(time: clock.gone(at: now.date, held: calm.isSliding).truncatingRemainder(dividingBy: max(timeline.duration, 0.01))))
        }
    }

    /// The time it has played for.
    final class Clock {
        private var began: Date?, held: Date?

        func gone(at now: Date, held isHeld: Bool) -> Double {
            let start = began ?? now
            began = start
            if isHeld {
                held = held ?? now
            } else if let since = held {
                began = start + now.timeIntervalSince(since)
                held = nil
            }
            return max((held ?? now).timeIntervalSince(began ?? now), 0)
        }
    }
}
