//
//  NotchPreview.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI

/// The notch itself, live, at the top of the display's screen as it is on it: in the menu bar, over
/// a window open below it, with the camera housing on a display that has one, and as large as on it,
/// or as large as its layout fits: the same in every picture (the user,
/// 2026-12-22). The pointer works it as on screen: it swells as the pointer nears, opens and
/// closes, and what's in it answers the pointer too. Interactive, it rests closed, to be opened;
/// otherwise it rests open, and goes back to that once the pointer leaves the picture. With the
/// lyrics open, it stays as large, the screen under it still in sight, and the picture moves over to
/// show them, cutting off the player's far end (the user, 2026-12-20: drawn back to fit it all in,
/// the words were squashed; drawn larger, the notch ran off the picture's bottom).
struct NotchPreview: View {
    @ObservedObject var model: NotchModel
    @EnvironmentObject private var preview: SettingsPreview
    let display: String
    let top: ScreenTop
    var interactive = false
    /// Interactive, the pointer shows where to open it now and then.
    var hintsOpening = true
    /// The page behind holds still.
    var still = false
    /// A scene it plays by itself, round after round; while it plays, the pointer leaves the notch
    /// be.
    var demo: NotchDemo?
    /// Told when the pointer comes and goes, even over a scene, for one that gives way to it.
    var pointerOver: Binding<Bool>?
    /// The menu bar's right end, live too, in the same long picture of the screen, with what's chosen to
    /// show there: `preview.showsMenuBar` moves the picture along to it from the notch, and back.
    var menuBar = false
    /// The player's two buttons can be arranged in it, by carrying one off its place, or another onto it
    /// (see `ControlCarrier`).
    var arranges = false
    @EnvironmentObject private var nowPlaying: NowPlaying
    @AppStorage(Preferences.liveActivity) private var liveActivity = true
    @AppStorage(Preferences.liveActivityPlace) private var place = LiveActivityPlace.notch
    @AppStorage(LiveActivityPlace.hiddenKey) private var hidden = ""
    @AppStorage(Preferences.openTrigger) private var trigger = OpenTrigger.click
    private var controls = ChosenControls()
    @State private var pressing = false
    /// A button's been carried off its place since the mouse went down.
    @State private var carrying = false
    @GestureState private var dragging = false
    /// The pointer is over the picture: the pointer showing how gives way.
    @State private var hovering = false
    /// The menu bar's end is in the picture, or still on its way out of it.
    @State private var menuBarInSight = false
    /// What's playing is in the menu bar's picture, or still there as the picture leaves it.
    @State private var songInMenuBar = false
    /// When the pointer showing how set off, which it and the notch both go by.
    @State private var hintStart = Date.now
    @Environment(\.notchPaused) private var paused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let hinting = interactive && hintsOpening && demo == nil && !paused && !hovering && !pressing
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                let width = proxy.size.width
                let full = Self.scale(on: model.layout, closed: model.closedSize)
                // From the notch to the menu bar's end, drawn back as far as shows it whole.
                let span = ScreenSpan(shown: width / full, room: MenuBarEnd.room)
                let barScale = width / span.menuBarShown
                // The farthest back it's ever drawn.
                let least = Self.farthest(in: width, closed: model.closedSize)
                let lyricsOpen = model.showsLyrics && model.state == .open
                let scale = preview.showsMenuBar && !lyricsOpen ? barScale : full
                // As far as shows the lyrics' end, its body's edge 12 points in from the picture's
                // side; the screen behind is wider each side by as much as it could ever need.
                let reach = max(0, (model.openSize.width + model.lyricsWidth) * full / 2 + 12 - width / 2)
                let needed = max(0, model.metrics(for: .open).bodyWidth * full / 2 + 12 - width / 2)
                let toLyrics = lyricsOpen ? min(needed, reach) : 0
                // Or as far as brings the screen's end to the picture's. Both are at the end the page
                // reads toward, so the screen moves the other way, and from the left, as places in the
                // picture are told, that's right in a language read from the right.
                let toEnd = preview.showsMenuBar ? (span.end - span.cut) * barScale - width / 2 : toLyrics
                let shift = layoutDirection == .rightToLeft ? toEnd : -toEnd
                let beyond = span.end - top.size.width / 2
                let geometry = SettingsPreview.Geometry(
                    rect: { state in
                        let m = model.metrics(for: state, housingPhase: state != .open)
                        return CGRect(
                            x: proxy.size.width / 2 - m.totalWidth * scale / 2 + shift, y: top.edge * scale,
                            width: m.totalWidth * scale, height: m.height * scale)
                    }, scale: scale,
                    bubble: {
                        guard model.detached != nil else { return nil }
                        let h = model.closedSize.height
                        let m = model.metrics(for: .closed)
                        let out = m.bodyWidth / 2 - m.fold + h * IslandBubble.gap
                        let x = proxy.size.width / 2 + shift + (layoutDirection == .rightToLeft ? -out - h : out) * scale
                        return CGRect(x: x - 4 * scale, y: (top.edge - 2) * scale, width: (h + 8) * scale, height: (h + 6) * scale)
                    })
                // Pointer coordinates pass through the same transform as the picture, including
                // intermediate animation frames, rather than using the destination scale early.
                // All of the screen's width, for the picture to move along.
                let sceneWidth = max((width + reach * 2) / least, span.end * 2)
                let sceneGeometry = SettingsPreview.Geometry(
                    rect: { state in
                        let m = model.metrics(for: state, housingPhase: state != .open)
                        return CGRect(x: sceneWidth / 2 - m.totalWidth / 2, y: top.edge, width: m.totalWidth, height: m.height)
                    }, scale: 1,
                    bubble: {
                        guard model.detached != nil else { return nil }
                        let h = model.closedSize.height
                        let m = model.metrics(for: .closed)
                        let out = m.bodyWidth / 2 - m.fold + h * IslandBubble.gap
                        let x = sceneWidth / 2 + (layoutDirection == .rightToLeft ? -out - h : out)
                        return CGRect(x: x - 4, y: top.edge - 2, width: h + 8, height: h + 6)
                    })
                ZStack(alignment: .top) {
                    // Laid out once, as much of it as is ever seen, so drawing back only scales it: laid
                    // out afresh at each scale, the page, menu bar and window behind the notch all moved
                    // with the animation, and held it still for a third of a second. The page is drawn
                    // for the screen's own size, the largest it's ever seen.
                    ScreenPicture(top: top, size: CGSize(width: sceneWidth, height: proxy.size.height / least), framed: width / full, menuBar: menuBarLife, beyond: beyond) {
                        ApplePage(scrolls: !still)
                    } notch: {
                        // Its sizes change as a whole: drawn smaller, the glass otherwise loses its place
                        // as the notch changes size, and stays there.
                        NotchView(model: model, display: display)
                            .environment(\.activityPreview, true)
                            .environment(\.picturedButtons, picturedButtons)
                            .environment(\.picturedOutput, preview.picturedOutput)
                            .geometryGroup()
                    }
                    // Followed over the whole picture, the notch included, so what's in the notch still
                    // gets the pointer and the clicks.
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active = phase { pointerOver?.wrappedValue = true } else { pointerOver?.wrappedValue = false }
                        guard demo == nil else { return }
                        switch phase {
                        case .active(let p):
                            hovering = true
                            preview.pointer(at: p, sceneGeometry)
                        case .ended:
                            hovering = false
                            preview.pointer(at: nil, sceneGeometry)
                        }
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                if demo == nil, !pressing {
                                    pressing = true
                                    preview.press(at: drag.startLocation, sceneGeometry)
                                }
                            }
                            .onEnded { drag in
                                guard pressing else { return }
                                pressing = false
                                preview.release(at: drag.location, sceneGeometry)
                            }
                    )
                    .modifier(ScreenScale(scale: scale, edge: top.edge, displayScale: displayScale))
                    // SwiftUI turns this round with the page itself.
                    .offset(x: -toEnd)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    // What's above the edge, let down a part of a pixel, is more of it.
                    .background(alignment: .top) { Color.black.frame(height: 2) }
                    .clipped()
                    if interactive, hintsOpening {
                        let path = hintPath(proxy.size, geometry)
                        TryItPointer(from: path.from, to: path.to, active: hinting, start: hintStart, trigger: trigger)
                    }
                    if arranges {
                        ControlWells(carrier: preview.carrier, places: geometry.places(of: model, rightToLeft: layoutDirection == .rightToLeft), scale: scale)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    if let demo {
                        // Each demo a scene of its own, so the fingers the last one lifts as it
                        // stops, fading away, are never the ones the next has just put down.
                        NotchDemoScene(demo: demo, model: model, size: proxy.size, geometry: geometry)
                            .id("\(demo)")
                            .transition(.opacity.animation(.easeOut(duration: 0.2)))
                    }
                }
                .anchored(to: preview.carrier.picture)
                .simultaneousGesture(arranging(scale: scale), including: arranges ? .all : .subviews)
                .onChange(of: span.shown, initial: true) { preview.screenShown = span.shown }
                // The notch answers the pointer showing how, as it answers the real one.
                .task(id: "\(hinting) \(trigger) \(proxy.size.width) \(proxy.size.height)") {
                    guard hinting else { return }
                    await demonstrate(along: hintPath(proxy.size, geometry), geometry)
                }

            }
        }
        .onChange(of: demo, initial: true) { preview.playingDemo = demo }
        // Over without being let go, or with the page turned, what's carried goes back.
        .onChange(of: dragging) {
            guard !dragging else { return }
            if carrying { preview.carrier.cancel() }
            carrying = false
        }
        .onChange(of: arranges) { if !arranges { preview.carrier.cancel() } }
        .task(id: preview.showsMenuBar) {
            if !preview.showsMenuBar, menuBarInSight { try? await Task.sleep(for: .seconds(1)) }
            if !Task.isCancelled { menuBarInSight = preview.showsMenuBar }
        }
        // As on screen: closed, the notch shows what's playing only while something plays.
        .onChange(of: "\(nowPlaying.isPlaying) \(songShowsInNotch) \(ObjectIdentifier(model).hashValue)", initial: true) {
            model.changeActivityPresentation { model.activity = nowPlaying.isPlaying && songShowsInNotch }
        }
        // There, it goes only once the picture has left.
        .onChange(of: "\(songShowsInMenuBar) \(menuBarInSight)", initial: true) { songInMenuBar = songShowsInMenuBar || songInMenuBar && menuBarInSight }
        // As on screen: while a song plays, the waveform in the open player shows its lyrics.
        .onChange(of: "\(nowPlaying.isSong) \(ObjectIdentifier(model).hashValue)", initial: true) {
            model.songPlaying = nowPlaying.isSong
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the notch")
        .accessibilityHint(interactive ? String(localized: "Try opening the notch.") : "")
        .accessibilityAddTraits(.isImage)
    }

    /// The player's outer buttons, with one shown in use, or as they're being arranged.
    private var picturedButtons: PicturedButtons? {
        if arranges, let sides = preview.carrier.sides(with: controls.sides) { return PicturedButtons(sides: sides) }
        return preview.choice?.control.map { .with($0, in: controls.sides, after: preview.carrier.last) }
    }

    /// Carries one of the player's buttons off its place, to the other side or out of the player.
    private func arranging(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($dragging) { _, dragging, _ in dragging = true }
            .onChanged { drag in
                let carrier = preview.carrier
                guard let frame = carrier.picture.frame, let places = carrier.places else { return }
                func inWindow(_ point: CGPoint) -> CGPoint { CGPoint(x: frame.minX + point.x, y: frame.minY + point.y) }
                guard !carrying else { return carrier.move(to: inWindow(drag.location)) }
                // What's under the mouse as it went down: only a button that's there and shows now.
                guard model.state == .open, model.page == .player, carrier.carried == nil,
                    let side = places.side(at: drag.startLocation, within: NowPlayingView.hitbox / 2 * scale), controls.sides[side] != .empty,
                    !(side == .left && controls.dj.wrappedValue && nowPlaying.djPlaying)
                else { return }
                carrying = true
                carrier.lift(controls.sides[side], from: side, at: inWindow(places[side]), to: inWindow(drag.location), over: carrier.picture.window)
            }
            .onEnded { _ in if carrying { preview.carrier.letGo() } }
    }

    /// Whether what's playing shows in the notch: where it's chosen to, or to be put away.
    private var songShowsInNotch: Bool { liveActivity || demo == .gesture(.putAway) }
    private var songShowsInMenuBar: Bool {
        LiveActivityPlace.hasMenuBar && (place == .menuBar || !liveActivity && !LiveActivityPlace.hidden(hidden).contains(Preferences.liveActivity))
    }

    /// What the menu bar's end shows, while it can be seen.
    private var menuBarLife: MenuBarLife? {
        guard menuBar || preview.showsMenuBar || menuBarInSight else { return nil }
        return MenuBarLife(shows: preview.menuBarActivity, playing: nowPlaying.isPlaying && (songShowsInMenuBar || songInMenuBar))
    }

    /// What every picture is drawn to the scale of: a page's, a little wider and as tall, and, in
    /// miniature, each choice's (see `NotchThumbnail`).
    static let size = CGSize(width: 440, height: 230)

    /// How large the screen is drawn in a picture: its own size, or the one the layout fits.
    static func scale(on layout: PlayerLayout, closed: CGSize) -> CGFloat {
        min(1, size.width / (layout.size(closed: closed).width + PlayerLayout.cornerRadius * 2 + 12))
    }

    /// The least of those there can be, drawn back to the menu bar's end too.
    private static func farthest(in width: CGFloat, closed: CGSize) -> CGFloat {
        PlayerLayout.allCases.map { scale(on: $0, closed: closed) }.reduce(width / ScreenSpan.mostMenuBar, min)
    }

    /// Where the pointer showing how sets off and where it rests, up on the notch.
    private func hintPath(_ size: CGSize, _ geometry: SettingsPreview.Geometry) -> (from: CGPoint, to: CGPoint) {
        let notch = geometry.rect(.closed)
        return (CGPoint(x: notch.midX + 34, y: min(size.height * 0.64, notch.maxY + 130)), CGPoint(x: notch.midX, y: notch.maxY - 5 * geometry.scale))
    }

    /// Moves the notch with the pointer showing how, round after round, as the real pointer moves
    /// it: nearing, it swells; on it, it peeks and opens as set (resting on it, or with a click, or
    /// one and then the other), and gives no tap; once the pointer goes, it closes. What's in the
    /// notch answers it too.
    private func demonstrate(along path: (from: CGPoint, to: CGPoint), _ geometry: SettingsPreview.Geometry) async {
        let start = Date.now
        hintStart = start
        preview.feelsOpening = false
        var pressed = false
        defer {
            model.demoPointer = nil
            preview.feelsOpening = true
            preview.holdsHoverOpening = false
            if pressed { preview.cancelPress() }
        }
        while !Task.isCancelled {
            let elapsed = Date.now.timeIntervalSince(start)
            let t = elapsed.truncatingRemainder(dividingBy: TryItPointer.period)
            let clicks = TryItPointer.clicks(round: Int(elapsed / TryItPointer.period), trigger: trigger)
            // Showing a click, resting on it doesn't open it first.
            preview.holdsHoverOpening = clicks && trigger == .both
            let step = TryItPointer.step(at: t, clicks: clicks)
            let tip = TryItPointer.point(from: path.from, to: path.to, at: reduceMotion ? 1 : step.travel)
            let shown = step.opacity > 0.5
            // In the notch's own points, while it's over the notch.
            let notch = geometry.rect(model.state)
            let inside = shown && notch.contains(tip)
            let pointer = inside ? CGPoint(x: (tip.x - notch.minX) / geometry.scale, y: (tip.y - notch.minY) / geometry.scale) : nil
            if model.demoPointer != pointer { model.demoPointer = pointer }
            preview.pointer(at: shown ? tip : nil, geometry)
            let down = clicks && t >= TryItPointer.clickTime && t < TryItPointer.releaseTime
            if down != pressed {
                pressed = down
                down ? preview.press(at: tip, geometry) : preview.release(at: tip, geometry)
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }
}

/// The screen pictured from the notch at its middle to the menu bar's right end, for a picture that moves
/// between the two: a picture's width apart, whatever the display's own, so the one's out of sight as the
/// other's in it, with no more screen between them than that (the user, 2026-12-22: "i can see both at the
/// same time", and then, further apart, "too wide").
struct ScreenSpan: Equatable {
    /// How much of the screen's width shows round the notch, and at the menu bar's end.
    let shown: CGFloat
    let menuBarShown: CGFloat
    /// How much of the end is left out, for what shows left of its icons to be in the picture: one with
    /// more icons than there's room for gives up the last of them.
    let cut: CGFloat

    /// `room`: how much of the menu bar's end there is to see (see `MenuBarEnd.room`).
    init(shown: CGFloat, room: CGFloat) {
        self.shown = shown
        menuBarShown = max(shown, min(room, Self.mostMenuBar))
        cut = max(0, room - menuBarShown)
    }

    /// From the notch's middle to the screen's right end.
    var end: CGFloat { shown / 2 + menuBarShown + cut }

    /// The most of the screen's width that shows at the menu bar's end, enough for ten icons or so: any
    /// further back and they're too small.
    static let mostMenuBar: CGFloat = 680
}

/// Draws the screen to scale from the middle of its top, let down by the part of a pixel that puts
/// the screen's own top on a whole one, at every scale on the way to another. Between two, the
/// edge above the screen and the notch under it each covered only part of the same row of pixels,
/// and the desktop showed through as a thin line along the notch's top.
struct ScreenScale: GeometryEffect {
    var scale: CGFloat
    /// How far down the screen's top is, in its own points.
    let edge: CGFloat
    let displayScale: CGFloat

    var animatableData: CGFloat {
        get { scale }
        set { scale = newValue }
    }

    /// How far down the picture is let.
    var drop: CGFloat {
        let seam = edge * scale * displayScale
        return (seam.rounded(.up) - seam) / displayScale
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: size.width / 2 * (1 - scale), ty: drop))
    }
}

/// Showing where to try the notch, as Apple's own videos of the Mac show it: the Mac's real arrow
/// pointer comes in at the middle of the picture, glides up to the notch on a gentle curve, the way
/// a hand moves a pointer, and rests on it; to show a click, it clicks, with a circle around it as
/// macOS shows clicks in screen recordings. Opened by hovering, it only rests; by clicking, it
/// clicks; by either, it does one and then the other. The notch answers it as it answers the real
/// pointer (NotchPreview moves it along). It fades away and comes again. It gives way while the
/// pointer is over the picture; with Reduce Motion it rests where it goes.
private struct TryItPointer: View {
    /// Where the pointer's tip starts and where it rests.
    let from: CGPoint
    let to: CGPoint
    let active: Bool
    /// When it set off.
    let start: Date
    /// How the notch opens, which it shows.
    let trigger: OpenTrigger
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cursor = NSCursor.arrow
    static let period = 3.4
    /// When, after it sets off, it presses, and lets go.
    static let clickTime = 1.6
    static let releaseTime = 1.75

    /// Whether a round clicks: never when hovering opens the notch, always when clicking does, and
    /// every other round when either does.
    static func clicks(round: Int, trigger: OpenTrigger) -> Bool {
        switch trigger {
        case .hover: false
        case .click: true
        case .both: round % 2 == 1
        }
    }

    var body: some View {
        let image = Self.cursor.image
        // The tip, from the image's top left, as the cursor's hot spot is given.
        let hot = Self.cursor.hotSpot
        TimelineView(.animation(paused: !active)) { context in
            let elapsed = context.date.timeIntervalSince(start)
            let t = elapsed.truncatingRemainder(dividingBy: Self.period)
            let step = Self.step(at: reduceMotion ? 1.4 : t, clicks: Self.clicks(round: Int(elapsed / Self.period), trigger: trigger))
            let tip = Self.point(from: from, to: to, at: step.travel)
            ZStack(alignment: .topLeading) {
                Circle()
                    .fill(.white.opacity(0.22))
                    .strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
                    .shadow(color: .black.opacity(0.25), radius: 2)
                    .frame(width: 22, height: 22)
                    .scaleEffect(step.circleScale)
                    .opacity(step.circle)
                    .position(tip)
                Image(nsImage: image)
                    .frame(width: image.size.width, height: image.size.height)
                    .scaleEffect(step.press, anchor: UnitPoint(x: hot.x / image.size.width, y: hot.y / image.size.height))
                    .position(x: tip.x - hot.x + image.size.width / 2, y: tip.y - hot.y + image.size.height / 2)
                    .opacity(step.opacity)
            }
        }
        // From the left, as its places are told, where SwiftUI turns them round with the page.
        .environment(\.layoutDirection, .leftToRight)
        .opacity(active ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: active)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Along a gentle curve, bowing out to the side it comes from, as a pointer moved by hand.
    static func point(from: CGPoint, to: CGPoint, at s: CGFloat) -> CGPoint {
        let bend = CGPoint(x: (from.x + to.x) / 2 + (from.x - to.x) * 0.9, y: (from.y + to.y) / 2)
        let u = 1 - s
        return CGPoint(
            x: u * u * from.x + 2 * u * s * bend.x + s * s * to.x,
            y: u * u * from.y + 2 * u * s * bend.y + s * s * to.y)
    }

    /// One round: in at the middle, up to the notch, a rest, a click (if it clicks), gone, a pause.
    static func step(at t: Double, clicks: Bool) -> (travel: CGFloat, press: CGFloat, circle: Double, circleScale: CGFloat, opacity: Double) {
        func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
        func ease(_ x: Double) -> CGFloat {
            let x = clamp(x)
            return CGFloat(x * x * (3 - 2 * x))
        }
        // A hand's reach: quick to get going, slow to settle (minimum jerk).
        let r = clamp((t - 0.25) / 1.0)
        let travel = CGFloat(r * r * r * (10 - 15 * r + 6 * r * r))
        // The click: pressed at 1.6 s, let go at 1.75 s.
        let press: CGFloat = t < 1.6 ? 1 : t < 1.68 ? 1 - 0.1 * ease((t - 1.6) / 0.08) : 0.9 + 0.1 * ease((t - 1.75) / 0.12)
        let circle: Double = t < 1.6 ? 0 : t < 1.7 ? clamp((t - 1.6) / 0.1) : 1 - clamp((t - 1.8) / 0.3)
        let circleScale: CGFloat = t < 1.7 ? 0.6 + 0.4 * ease((t - 1.6) / 0.1) : 1 + 0.15 * ease((t - 1.8) / 0.3)
        let opacity: Double = t < 0.25 ? t / 0.25 : t < 2.25 ? 1 : 1 - clamp((t - 2.25) / 0.3)
        return clicks ? (travel, press, circle, circleScale, opacity) : (travel, 1, 0, 1, opacity)
    }
}

/// A choice's picture: the one above in miniature, the notch as large in it, open in a layout,
/// playing what's playing, in the look of the display shown there (or with a given background). It plays
/// as the notch does while its page shows, its waveform, clock and colors moving, and a new layout reshapes
/// it as it reshapes the preview above.
struct NotchThumbnail: View {
    let layout: PlayerLayout
    let display: String
    let top: ScreenTop
    let background: MusicBackground?
    @StateObject private var model: NotchModel
    @Environment(\.shownPage) private var shownPage
    @Environment(\.settingsPage) private var page

    init(layout: PlayerLayout, display: String, background: MusicBackground? = nil) {
        let top = ScreenTop(NSScreen.with(id: display) ?? NSScreen.main)
        self.layout = layout
        self.display = display
        self.top = top
        self.background = background
        _model = StateObject(wrappedValue: .picture(of: top, layout: layout))
    }

    var body: some View {
        let hidden = page != nil && shownPage.map { $0.page != page } == true
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                let small = proxy.size.width / NotchPreview.size.width
                let scales = PlayerLayout.allCases.map { NotchPreview.scale(on: $0, closed: top.notch) * small }
                let most = scales.max() ?? small, least = scales.min() ?? small
                let scale = NotchPreview.scale(on: model.layout, closed: top.notch) * small
                // As much of the screen as either layout shows, so that a new one only draws it back.
                let screen = CGSize(width: proxy.size.width / least, height: proxy.size.height / least)
                ZStack(alignment: .top) {
                    // What's under the notch never changes; the notch does, all the time.
                    StillScreen(top: top, size: screen, scale: most) { ApplePage.Still() }
                        .scaleEffect(1 / most, anchor: .top)
                        .frame(width: screen.width, height: screen.height, alignment: .top)
                    ScreenPicture(top: top, size: screen, still: false) {
                        EmptyView()
                    } notch: {
                        NotchView(model: model, display: display, background: background)
                            .allowsHitTesting(false)
                            .environment(\.notchPaused, hidden)
                            .environment(\.notchThumbnail, true)
                    }
                }
                .scaleEffect(scale, anchor: .top)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                // Drawn at the picture's own size, rather than drawn large and shrunk, which leaves
                // the text and edges jagged.
                .drawingGroup()
            }
        }
        .allowsHitTesting(false)
        // A new layout reshapes the same notch, rather than building the picture again, which took a
        // moment felt in the click that chose it; on a page not shown, once its page shows.
        .onChange(of: "\(layout) \(hidden)") {
            guard !hidden, model.layout != layout else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 1)) { model.use(layout) }
        }
        .accessibilityHidden(true)
    }
}
