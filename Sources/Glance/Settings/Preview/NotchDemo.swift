//
//  NotchDemo.swift
//  Glance
//
//  Created by Gaty on 16/10/2026.
//

import AppKit
import SwiftUI

/// A scene the notch's picture plays by itself, round after round, for the welcome tour and the
/// pictures of Glance: what a feature does, shown rather than told. The README's GIFs are recorded
/// from these.
enum NotchDemo {
    /// Open on the player, turning from one layout to the other and back.
    case layouts
    /// A photo dragged up to the closed notch, which opens with its two places to drop; let go on
    /// Keep in Tray, not AirDrop, the photo joins the front of the tray, and the notch closes as the
    /// pointer leaves.
    case dropInTray
    /// Fingers on the trackpad, drawn on the notch as they'd touch it, making one gesture round
    /// after round as the real notch answers it (see `NotchGesture`).
    case gesture(NotchGesture)
}

/// The notch's gestures, as the Opening page lists them under its Gestures switch, each with what
/// it does and how it's made, as Trackpad settings names its gestures.
enum NotchGesture: CaseIterable, Hashable {
    /// Two fingers across the open player.
    case songs
    /// Two fingers up the open notch.
    case close
    /// Two fingers up what the closed notch shows: it steps away for a moment.
    case putAway
    /// Three fingers across the open notch, turning its page, with the tray on.
    case tools

    var title: String {
        switch self {
        case .songs: String(localized: "Change songs")
        case .close: String(localized: "Close the notch")
        case .putAway: String(localized: "Put away a Live Activity")
        case .tools: String(localized: "Go between tools")
        }
    }

    var how: String {
        switch self {
        case .songs: String(localized: "Swipe left or right with two fingers")
        case .close: String(localized: "Swipe up with two fingers")
        case .putAway: String(localized: "Swipe up on it with two fingers")
        case .tools: String(localized: "Swipe left or right with three fingers, or scroll holding Shift")
        }
    }

    /// Fingers it takes, drawn side by side.
    var fingers: Int { self == .tools ? 3 : 2 }

    /// Those there are: going between tools only with the tray on.
    static func all(tray: Bool) -> [NotchGesture] { tray ? allCases : allCases.filter { $0 != .tools } }

    /// Which way fingers go across the notch for the tray, or the next song, as the real notch takes
    /// them on this Mac: 1 to the right, -1 to the left.
    @MainActor static var towardTray: CGFloat {
        towardTray(natural: scrollsNaturally, rightToLeft: NotchController.readsRightToLeft)
    }

    /// Whether this Mac scrolls naturally, as Trackpad settings keep it: on unless it's turned off.
    nonisolated static var scrollsNaturally: Bool {
        UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
    }

    /// To the right with natural scrolling, to the left without; the other way round where the notch
    /// reads right to left, as its pages are.
    nonisolated static func towardTray(natural: Bool, rightToLeft: Bool) -> CGFloat {
        natural != rightToLeft ? 1 : -1
    }
}

/// Plays a demo over the notch's picture: moves the notch, and draws the pointer and what it
/// carries, as macOS draws a drag. With Reduce Motion on, it plays nothing: the picture rests as
/// it is.
struct NotchDemoScene: View {
    let demo: NotchDemo
    @ObservedObject var model: NotchModel
    let size: CGSize
    let geometry: SettingsPreview.Geometry
    /// The made-up tray, which the drop takes from and gives back to; the real one, never.
    @Environment(\.tray) private var demoTray
    /// The song pictured, which changing songs changes only if it's made up.
    @EnvironmentObject private var nowPlaying: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tip: CGPoint?
    @State private var carried: TrayItem?
    /// Over a place that takes the drop: the pointer shows the green plus, as it does to copy.
    @State private var copying = false
    @State private var letGo = false
    /// Where the fingers touch, for the gestures demo, and how much they show.
    @State private var touches: [CGPoint] = []
    @State private var touching = false
    @AppStorage(Preferences.tray) private var trayOn = true

    var body: some View {
        let side = Shelf.icon * geometry.scale
        ZStack(alignment: .topLeading) {
            if let tip {
                if let carried, let demoTray {
                    // As Finder drags a file: its picture, a little see-through, under the pointer.
                    TrayItemPicture(item: carried, tray: demoTray, side: side)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        .opacity(letGo ? 0 : 0.82)
                        .scaleEffect(letGo ? 0.4 : 1)
                        .position(x: tip.x - 6, y: tip.y + side / 2 - 10)
                }
                let cursor = copying ? NSCursor.dragCopy : NSCursor.arrow
                let image = cursor.image, hot = cursor.hotSpot
                Image(nsImage: image)
                    .frame(width: image.size.width, height: image.size.height)
                    .position(x: tip.x - hot.x + image.size.width / 2, y: tip.y - hot.y + image.size.height / 2)
            }
            // As the trackpad's own pictures show a touch: a soft, see-through fingertip.
            let finger = Self.finger(scale: geometry.scale)
            ForEach(touches.indices, id: \.self) { i in
                Circle()
                    .fill(.white.opacity(0.42))
                    .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: 1))
                    .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                    .frame(width: finger, height: finger)
                    .scaleEffect(touching ? 1 : 1.25)
                    .opacity(touching ? 1 : 0)
                    .position(touches[i])
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: "\(demo) \(size.width) \(size.height) \(reduceMotion)") {
            guard !reduceMotion else { return }
            switch demo {
            case .layouts: await switchLayouts()
            case .dropInTray: await dropInTray()
            case .gesture(let gesture): await play(gesture)
            }
        }
    }

    // MARK: Layouts

    /// Every couple of seconds the other layout, reshaping the notch in place, as choosing it does.
    private func switchLayouts() async {
        while await wait(2.2) {
            withAnimation(.spring(response: 0.5, dampingFraction: 1)) { model.use(model.layout == .top ? .side : .top) }
        }
    }

    // MARK: Gestures

    /// A fingertip's width, on the notch's scale.
    static func finger(scale: CGFloat) -> CGFloat { max(14, 30 * scale) }

    /// Round after round, the gesture and what it does, as the real notch answers it, with a rest
    /// after it.
    private func play(_ gesture: NotchGesture) async {
        let showedActivity = model.activity
        defer {
            touches = []
            touching = false
            model.nudge = 0
            model.stretch = 0
            model.pageStretch = 0
            if model.activity != showedActivity { model.activity = showedActivity }
        }
        let s = geometry.scale
        var round = 0
        while !Task.isCancelled {
            switch gesture {
            case .songs:
                // Across the player, the way the real notch takes them on this Mac: it leans after
                // the fingers, and part way the next song comes on, or the one before, and it springs
                // back. Next, back, the one before, back: the songs either side.
                guard await openOnPlayer() else { return }
                let open = geometry.rect(.open)
                let forward = [true, false, false, true][round % 4]
                round += 1
                let way = forward ? NotchGesture.towardTray : -NotchGesture.towardTray
                // It leans toward the page on the left for the next song, as the real notch does.
                let lean: CGFloat = (forward ? -14 : 14) * (NotchController.readsRightToLeft ? -1 : 1)
                var changed = false
                guard
                    await swipe(
                        gesture, from: CGPoint(x: open.midX - way * 46 * s, y: open.midY + 8 * s), by: CGSize(width: way * 92 * s, height: 0),
                        step: { t in
                            guard !changed else { return }
                            guard t < 0.6 else {
                                changed = true
                                changeSong(forward: forward)
                                withAnimation(NotchMotion.spring(response: 0.4, dampingFraction: 0.6)) { model.nudge = 0 }
                                return
                            }
                            withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.86)) { model.nudge = lean * Self.ease(t / 0.6) }
                        })
                else { return }
                guard await wait(1.6) else { return }

            case .close:
                // Up on the open notch: it stretches up after the fingers, then closes, and opens
                // again for the next round.
                guard await openOnPlayer() else { return }
                let open = geometry.rect(.open)
                guard
                    await swipe(
                        gesture, from: CGPoint(x: open.midX, y: open.maxY - 26 * s), by: CGSize(width: 0, height: -54 * s),
                        step: { t in
                            withAnimation(NotchMotion.feedback) { model.stretch = NotchController.rubberBand(-40 * Self.ease(t)) }
                        })
                else { return }
                model.close()
                withAnimation(NotchMotion.feedback) { model.stretch = 0 }
                guard await wait(1.4) else { return }

            case .putAway:
                // Up on what the closed notch shows: it steps away for a moment, and comes back.
                if model.state != .closed {
                    model.close()
                    guard await wait(0.9) else { return }
                }
                let closed = geometry.rect(.closed)
                guard await swipe(gesture, from: CGPoint(x: closed.midX, y: closed.maxY + 10 * s), by: CGSize(width: 0, height: -26 * s))
                else { return }
                model.changeActivityPresentation(animation: IslandMotion.fold) { model.activity = false }
                guard await wait(1.5) else { return }
                model.changeActivityPresentation(animation: IslandMotion.open) { model.activity = true }
                guard await wait(1.4) else { return }

            case .tools:
                // Three fingers across the open notch turn its page, and back, going the way the
                // real notch takes them on this Mac.
                guard trayOn else { return }
                guard await openOnPlayer() else { return }
                for page in [NotchPage.tray, .player] {
                    let open = geometry.rect(.open)
                    let way = page == .tray ? NotchGesture.towardTray : -NotchGesture.towardTray
                    guard
                        await swipe(
                            gesture, from: CGPoint(x: open.midX - way * 46 * s, y: open.midY + 8 * s), by: CGSize(width: way * 92 * s, height: 0),
                            step: { t in
                                withAnimation(ToolMotion.tracking) { model.pageStretch = abs(NotchController.pageLean(way * 80 * Self.ease(t))) }
                            })
                    else { return }
                    model.turn(to: page)
                    withAnimation(ToolMotion.release) { model.pageStretch = 0 }
                    guard await wait(1.3) else { return }
                }
            }
        }
    }

    /// The next song comes on in the picture, or the one before, from the pictured song's album; only
    /// if it's made up, so the song the Mac plays never changes.
    private func changeSong(forward: Bool) {
        guard nowPlaying.isDemo else { return }
        let around = FeaturedSong.tour.around(nowPlaying.title)
        guard let song = forward ? around.next : around.previous else { return }
        nowPlaying.playPictured(song)
    }

    /// Open on the player, as a round starts. Whether it got there before the demo ended.
    private func openOnPlayer() async -> Bool {
        guard model.state != .open || model.page != .player else { return true }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { model.turn(to: .player, animated: false) }
        if model.state != .open { model.open() }
        return await wait(0.9)
    }

    /// The fingers come down, move together by `offset` as a hand does, and lift; partway, `step`
    /// hears how far along they are. Whether it got there before the demo ended.
    private func swipe(_ gesture: NotchGesture, from start: CGPoint, by offset: CGSize, step: (Double) -> Void = { _ in }) async -> Bool {
        let gap = Self.finger(scale: geometry.scale) * 1.15
        let count = gesture.fingers
        // Side by side, the middle ones a little higher, as fingertips rest.
        let places = (0..<count).map { i -> CGPoint in
            let x = (CGFloat(i) - CGFloat(count - 1) / 2) * gap
            let lift: CGFloat = count == 3 && i == 1 ? -gap * 0.2 : (count == 2 && i == 1 ? -gap * 0.1 : 0)
            return CGPoint(x: start.x + x, y: start.y + lift)
        }
        touches = places
        withAnimation(.easeOut(duration: 0.18)) { touching = true }
        guard await wait(0.3) else { return false }
        let move = HandMove(from: .zero, to: CGPoint(x: offset.width, y: offset.height), corrects: false)
        let started = Date.now
        let seconds = 0.55
        while true {
            let t = min(Date.now.timeIntervalSince(started) / seconds, 1)
            let shift = move.point(at: t)
            touches = places.map { CGPoint(x: $0.x + shift.x, y: $0.y + shift.y) }
            step(t)
            if t >= 1 { break }
            try? await Task.sleep(for: .milliseconds(16))
            if Task.isCancelled { return false }
        }
        withAnimation(.easeIn(duration: 0.2)) { touching = false }
        return await wait(0.1)
    }

    /// Smooth at both ends.
    private static func ease(_ t: Double) -> CGFloat {
        let t = CGFloat(min(max(t, 0), 1))
        return t * t * (3 - 2 * t)
    }

    // MARK: Dropping in the tray

    /// The round: up from below straight to Keep in Tray, the notch opening for the drop on the way
    /// as the pointer comes within reach of it; let go, a rest on the tray, then away, the notch
    /// closing behind.
    private func dropInTray() async {
        guard let tray = demoTray, let photo = tray.items.first(where: { $0.kind == .files }) else { return }
        // Taken out while it's carried; put back however the round ends.
        var out = false
        defer {
            tip = nil
            carried = nil
            copying = false
            if out { putBack(tray) }
            // Ended partway, as when the tour moves on: no places to drop are left behind.
            model.dropping = false
            model.dropTarget = nil
        }
        while !Task.isCancelled {
            // Open, as the tour's last step left it: closed first, as the pointer leaving closes it.
            if model.state != .closed {
                model.close()
                guard await wait(0.6) else { return }
            }
            // Closed, its places to drop ready for when it opens.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                model.state = .closed
                model.page = .tray
                model.dropping = true
                model.dropTarget = nil
            }
            tray.remove(photo.id)
            out = true
            carried = photo
            letGo = false
            let closed = geometry.rect(.closed), open = geometry.rect(.open)
            let keep = CGRect(x: open.minX, y: open.minY + open.height * 0.25, width: open.width / 2, height: open.height * 0.7)
            let side = Shelf.icon * geometry.scale
            let from = CGPoint(x: size.width * 0.76, y: size.height + 24)
            // The photo over Keep in Tray's symbol, leaving its name in sight.
            let zone = CGPoint(x: open.minX + open.width * 0.26 + 6, y: open.minY + open.height * 0.5 - side / 2 + 10)
            // As on screen: within reach of the notch, it opens for the drop, without the pointer
            // stopping.
            let reach = NotchController.dropReach * geometry.scale
            guard
                await glide(
                    HandMove(from: from, to: zone), over: 1.5,
                    step: { point in
                        if model.state == .closed, closed.distance(to: point) < reach { model.open() }
                        copying = model.state == .open && keep.contains(point)
                        // Keep in Tray lights only once the photo's over it.
                        if (model.dropTarget == .keep) != copying {
                            withAnimation(.smooth(duration: 0.25)) { model.dropTarget = copying ? .keep : nil }
                        }
                    }),
                await wait(0.45)
            else { return }

            withAnimation(.easeIn(duration: 0.18)) { letGo = true }
            copying = false
            withAnimation(.smooth(duration: 0.3)) { model.dropping = false }
            withAnimation(.smooth(duration: 0.35)) { putBack(tray) }
            out = false
            // The hand eases off the button, and the pointer drifts a little.
            let rest = CGPoint(x: zone.x + 3, y: zone.y + 4)
            guard await glide(HandMove(from: zone, to: rest, corrects: false), over: 0.35), await wait(1.1) else { return }
            carried = nil

            let away = CGPoint(x: size.width * 0.6, y: size.height + 30)
            guard await glide(HandMove(from: rest, to: away, flicks: true), over: 0.6, at: 0.4, do: { model.close() }) else { return }
            tip = nil
            guard await wait(0.3) else { return }
        }
    }

    /// The photo back at the front of the tray, as a drop puts it, not chosen.
    private func putBack(_ tray: Tray) {
        tray.undoRemove()
        tray.deselect()
    }

    /// The pointer moved by hand from one place to another (see HandMove); partway, if asked,
    /// something happens. Whether it got there before the demo ended.
    private func glide(
        _ move: HandMove, over seconds: Double, step: (CGPoint) -> Void = { _ in }, at moment: Double = 2,
        do action: () -> Void = {}
    ) async -> Bool {
        let start = Date.now
        var acted = false
        while true {
            let s = min(Date.now.timeIntervalSince(start) / seconds, 1)
            let point = move.point(at: s)
            tip = point
            step(point)
            if s >= moment, !acted {
                acted = true
                action()
            }
            if s >= 1 { return true }
            try? await Task.sleep(for: .milliseconds(16))
            if Task.isCancelled { return false }
        }
    }

    private func wait(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }
}

/// How a hand moves a pointer, rather than how a machine would: a quick main movement along a slight
/// arc, fastest early on, that lands a little short of the place and to one side, then a small,
/// slower correction onto it. Leaving, a flick that speeds up as it goes, with no place to land.
struct HandMove {
    let from: CGPoint
    let to: CGPoint
    /// Lands short and corrects; otherwise it lands right where it's going, as a small move does.
    var corrects = true
    var flicks = false

    /// The share of the time the main movement takes; the correction takes the rest.
    static let main = 0.76

    /// Where the pointer is, a share of the way through the time.
    func point(at s: Double) -> CGPoint {
        let s = min(max(s, 0), 1)
        let dx = to.x - from.x, dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length > 0 else { return to }
        // Along the way, and across it, to its left.
        let along = CGPoint(x: dx / length, y: dy / length)
        let across = CGPoint(x: -along.y, y: along.x)
        if flicks {
            // Off the picture: a slight arc, speeding up.
            return arc(from, to, bow: 0.06 * length, across: across, at: s * s)
        }
        guard corrects else { return arc(from, to, bow: 0, across: across, at: Self.reach(s)) }
        // Short of the place by a few points, and aside by fewer.
        let short = min(0.05 * length, 9), aside = min(0.03 * length, 5)
        let landing = CGPoint(x: to.x - along.x * short + across.x * aside, y: to.y - along.y * short + across.y * aside)
        if s < Self.main {
            return arc(from, landing, bow: 0.1 * length, across: across, at: Self.reach(s / Self.main))
        }
        return arc(landing, to, bow: 0, across: across, at: Self.reach((s - Self.main) / (1 - Self.main)))
    }

    /// From one point to another, bowed to one side at its middle by as much as asked.
    private func arc(_ a: CGPoint, _ b: CGPoint, bow: CGFloat, across: CGPoint, at t: Double) -> CGPoint {
        let t = CGFloat(t), u = 1 - t
        let control = CGPoint(x: (a.x + b.x) / 2 + across.x * bow, y: (a.y + b.y) / 2 + across.y * bow)
        return CGPoint(x: u * u * a.x + 2 * u * t * control.x + t * t * b.x, y: u * u * a.y + 2 * u * t * control.y + t * t * b.y)
    }

    /// How far through a reach, a share of the way through its time: quick to get going and slow to
    /// settle (minimum jerk), its speed peaking a little early, as a hand's does.
    static func reach(_ x: Double) -> Double {
        let t = pow(min(max(x, 0), 1), 0.8)
        return t * t * t * (10 - 15 * t + 6 * t * t)
    }
}
