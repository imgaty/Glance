//
//  PointerShrink.swift
//  Glance
//
//  Created by Gaty on 09/12/2026.
//

import AppKit

/// The pointer shrinking away into the closed notch as it touches it, and growing back as it
/// leaves, as the Mac's own island has macOS draw it, while the island swells (the user,
/// 2026-12-09, from the new MacBook Pro). WindowServer does it there (macOS 27.3,
/// `WSCACursorManager::centerhud_intersection_changed`): once any pixel of the arrow at least 90%
/// opaque touches the island, the arrow shrinks toward where it touches to a thousandth of its size on
/// Core Animation's spring of 0.3 seconds with no bounce, and grows back on the same spring once
/// none does. Leaving before it has finished shrinking, it grows back in the time it had been
/// shrinking, but no less than 0.05 seconds; and while it grows, it's never smaller than a smooth
/// step of how far it is from the island, over 64 points. Flung up against the top of the screen
/// under the island, it's gone at once, with no spring. And whatever of it is on the island is
/// hidden under it, so moved fast onto it, the arrow slides under it as it shrinks.
///
/// macOS does this for its island alone, so Glance sets the pointer itself, a frame at a time, at
/// each size: the arrow as the user has it, read from the screen as it starts shrinking, colors
/// and all. A background app can set the pointer only with WindowServer's
/// `SetsCursorInBackground` on for its connection, which Glance turns on only while the pointer
/// is shrunk or changing size.
@MainActor
final class PointerShrink: NSObject {
    /// WindowServer's numbers: the spring both ways (`cursor_animation_shrink_duration`,
    /// `cursor_animation_grow_duration`, `cursor_animation_spring_bounce`), how small it gets
    /// (`cursor_animation_shrink_scale`), the shortest growth back, how far from the island it's
    /// back to its size however its spring is doing (`cursor_roi_padding_sw_to_hw`, "scale_clamp"),
    /// which of its pixels count as touching (`cursor_intersection_alpha_threshold`), and how
    /// upward a fling is to be gone at once (`top_bar_vertical_dot_threshold`).
    nonisolated static let duration = 0.3
    nonisolated static let smallest = 0.001
    nonisolated static let shortestGrowth = 0.05
    nonisolated static let reach: CGFloat = 64
    nonisolated static let opaque: CGFloat = 0.9
    nonisolated static let upward: CGFloat = 0.75

    /// Where it shrinks into, in the screen's points, or nothing while it shouldn't.
    private let shapes: () -> [Shape]
    /// Only Glance itself sets the pointer: a test drives the notch with made-up pointers, and the
    /// real one stays as it is.
    nonisolated static let live = Bundle.main.bundleURL.pathExtension == "app"

    /// Where the pointer is, the pointer on screen, and how it's set: the system's, but not in a test.
    private let pointer: () -> CGPoint
    private let current: () -> NSCursor?
    private let setCursor: (NSCursor?, Double) -> Void
    private var state = State()
    private var frames: CADisplayLink?
    /// When a frame last drew it, or the frames started, and for when it drew it.
    private var drewFrame = 0.0
    private var frameTarget = 0.0
    /// The pointer as it was when it started shrinking, and drawn since, by size and where it
    /// shrinks toward.
    private var base: NSCursor?
    private var cursors: [Drawn: NSCursor] = [:]
    private var shown: Drawn?
    /// Where it touches, from its point, in points down from it at the pointer's own size: it
    /// shrinks toward there, and grows back from there, as WindowServer anchors it where it touches
    /// (`animate_intersection_anchor_points_to_layer`). Leaving, that's where it last touched, at the
    /// notch's edge.
    private var anchor = CGPoint.zero
    private var inBackground = false
    private var pointerSize: (scale: CGFloat, read: Double)?
    private var screenList: (screens: [(frame: CGRect, rate: Int)], read: Double)?
    /// Where the pointer was, and how it last moved, to tell a fling.
    private var last: CGPoint?
    private var motion = CGVector.zero
    /// Where the pointer has been lately, and when, to tell where it is as the picture shows.
    private var trail: [(time: Double, point: CGPoint)] = []

    init(
        shapes: @escaping () -> [Shape], pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        current: (() -> NSCursor?)? = nil, setCursor: ((NSCursor?, Double) -> Void)? = nil
    ) {
        self.shapes = shapes
        self.pointer = pointer
        self.current = current ?? (Self.live ? { NSCursor.currentSystem } : { NSCursor.arrow })
        self.setCursor = setCursor ?? (Self.live ? { cursor, _ in (cursor ?? NSCursor.arrow).set() } : { _, _ in })
    }

    /// The pointer moved, to `point` if known, or what's under it changed: it starts shrinking or
    /// growing if it should. Shrunk, it's set again, as something else may have set the pointer
    /// since. While it changes size, the screen's frames draw it, each for when it shows, and moves
    /// only tell how it moves, unless the frames are late, as the first can be by tens of
    /// milliseconds: then the move draws it, so the notch is cut from it where it is.
    func moved(to point: CGPoint? = nil) {
        guard frames == nil else {
            let now = CACurrentMediaTime()
            if now - drewFrame > 1.5 * frameInterval {
                step(at: point ?? pointer(), time: max(now, frameTarget))
            } else {
                track(point ?? pointer())
            }
            return
        }
        step(at: point ?? pointer(), again: true)
        if state.changing(at: CACurrentMediaTime()) { follow() }
    }

    /// Whether it's touching the notch, shrunk or shrinking.
    var touching: Bool { state.touching }

    /// Whether the arrow, its point at `point`, touches any of `shapes`, at the pointer's size: as
    /// it does, it shrinks, and the notch swells.
    func touches(_ point: CGPoint, _ shapes: [Shape]) -> Bool {
        Self.touches(pointer: point, arrow: Self.arrowShape, scale: pointerScale(at: CACurrentMediaTime()), shapes: shapes)
    }

    /// Back to its size at once, as when the notch goes away.
    func stop() {
        frames?.invalidate()
        frames = nil
        state = State()
        show(1)
    }

    private func follow() {
        let pointer = pointer()
        guard frames == nil, let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        let link = screen.displayLink(target: self, selector: #selector(nextFrame(_:)))
        link.add(to: .main, forMode: .common)
        frames = link
        drewFrame = CACurrentMediaTime()
    }

    @objc private func nextFrame(_ link: CADisplayLink) {
        drewFrame = CACurrentMediaTime()
        frameTarget = link.targetTimestamp
        step(at: pointer(), time: link.targetTimestamp)
        guard !state.changing(at: link.targetTimestamp) else { return }
        frames?.invalidate()
        frames = nil
    }

    private func track(_ pointer: CGPoint) {
        if let last, pointer != last { motion = CGVector(dx: pointer.x - last.x, dy: pointer.y - last.y) }
        if pointer != last || trail.isEmpty {
            let now = CACurrentMediaTime()
            trail.removeAll { now - $0.time > 0.05 }
            trail.append((now, pointer))
        }
        last = pointer
    }

    /// Where the pointer will be `lead` seconds on, going on as it has over the last 25 ms: where
    /// it is, once it hasn't moved for 20. The picture shows a frame after it's set, and the pointer
    /// moves on under it, so the notch is cut from it where the pointer will be by then.
    private func ahead(of pointer: CGPoint, by lead: Double) -> CGPoint {
        let now = CACurrentMediaTime()
        guard let newest = trail.last, now - newest.time < 0.02,
            let oldest = trail.first(where: { newest.time - $0.time <= 0.025 }), newest.time - oldest.time > 0.002
        else { return pointer }
        let scale = lead / (newest.time - oldest.time)
        let ahead = CGPoint(x: pointer.x + (newest.point.x - oldest.point.x) * scale, y: pointer.y + (newest.point.y - oldest.point.y) * scale)
        return Self.onScreen(ahead, from: pointer, screens: screens.map(\.frame))
    }

    /// Where the pointer can be on its way to `point`: it stops at the edges of the screen it's on,
    /// unless another screen goes on from there.
    nonisolated static func onScreen(_ point: CGPoint, from pointer: CGPoint, screens: [CGRect]) -> CGPoint {
        guard !screens.contains(where: { $0.contains(point) }),
            let screen = screens.first(where: { $0.contains(pointer) })
                ?? screens.first(where: { $0.insetBy(dx: -1, dy: -1).contains(pointer) })
        else { return point }
        return CGPoint(x: min(max(point.x, screen.minX), screen.maxX), y: min(max(point.y, screen.minY), screen.maxY))
    }

    private func step(at pointer: CGPoint, time: Double = CACurrentMediaTime(), again: Bool = false) {
        track(pointer)
        let shapes = shapes(), arrow = Self.arrowShape, size = pointerScale(at: time)
        // A press on the notch keeps it as it is; something dragged onto it, the button held from
        // elsewhere, isn't the arrow.
        let contact = Self.contact(pointer: pointer, arrow: arrow, scale: size, shapes: shapes)
        var touching = contact != nil && (state.touching || NSEvent.pressedMouseButtons == 0)
        // Only the arrow shrinks, as it is on screen as it touches: not a text cursor or a hand.
        if touching, !state.touching, shown == nil {
            base = current().flatMap { Self.isArrow($0) ? $0 : nil }
            cursors = [:]
            touching = base != nil
        }
        if touching, let contact { anchor = contact }
        let flung = touching && Self.flung(pointer: pointer, motion: motion, arrow: arrow, scale: size, shapes: shapes)
        state.touch(touching, at: time, flung: flung)
        let frame = Self.frame(of: pointer, arrow: arrow, scale: size)
        let distance = shapes.map { Self.distance(from: frame, to: $0) }.min()
        // On a frame, it shows at the frame's time; set on a move, at the screen's next frame.
        let now = CACurrentMediaTime(), lead = time > now ? time - now : frameInterval
        show(state.scale(at: time, distance: distance), again: again, at: ahead(of: pointer, by: lead), under: shapes)
    }

    /// How long a frame of the screen the pointer is on lasts.
    private var frameInterval: Double {
        let pointer = pointer(), screens = screens
        let rate = screens.first(where: { $0.frame.contains(pointer) })?.rate ?? screens.first?.rate ?? 60
        return 1 / Double(max(rate, 1))
    }

    /// The screens and their frame rates, asked for at most once a second: asked for on every
    /// frame, the picture comes too late for it.
    private var screens: [(frame: CGRect, rate: Int)] {
        let now = CACurrentMediaTime()
        if let screenList, now - screenList.read < 1 { return screenList.screens }
        let screens = NSScreen.screens.map { ($0.frame, $0.maximumFramesPerSecond) }
        screenList = (screens, now)
        return screens
    }

    // MARK: Drawing the arrow

    /// A size, by thousandths, where it shrinks toward, by quarter points, and where the notch
    /// covers it, in its picture's quarter points.
    private struct Drawn: Hashable {
        var step: Int
        var x: Int
        var y: Int
        var under: [Int] = []
    }

    /// The arrow at a size, drawn around its point, its point at `point`, with whatever of it is on
    /// `shapes` hidden under them. Back at its size and off them, it's the system's own again, and
    /// Glance stops setting the pointer from the background.
    ///
    /// Near the Mac's island, WindowServer stops using the display's own pointer and draws the arrow
    /// itself, under the island (`SLCADisplay::supports_hardware_cursor`, off while
    /// `cursor_in_centerhud`), so the island covers what of it is on it: moved fast onto the island,
    /// the arrow slides under it as it shrinks, and never shows over it (the user's film of the
    /// island, 120 frames a second). Touching, it's drawn even at its size, for that.
    private func show(_ scale: Double, again: Bool = false, at point: CGPoint? = nil, under shapes: [Shape] = []) {
        let step = Int((min(max(scale, 0), 1) * 1000).rounded())
        // Less than a pixel's worth is nothing at all, whatever's over it.
        let visible = CGFloat(step) / 1000 * NSCursor.arrow.image.size.height >= 0.5
        let under =
            visible && (step < 1000 || state.touching)
            ? point.map { Self.covering(shapes, pointer: $0, scale: pointerScale(at: CACurrentMediaTime())) } ?? [] : []
        guard step < 1000 || !under.isEmpty else {
            if shown != nil { setCursor(nil, 1) }
            shown = nil
            setInBackground(false)
            return
        }
        setInBackground(true)
        let drawn = Drawn(
            step: step, x: Int((anchor.x * 4).rounded()), y: Int((anchor.y * 4).rounded()),
            under: under.flatMap { [$0.rect.minX, $0.rect.minY, $0.rect.width, $0.rect.height, $0.radius].map { Int(($0 * 4).rounded()) } })
        guard drawn != shown || again else { return }
        shown = drawn
        if cursors.count > 300 { cursors = [:] }
        let toward = CGPoint(x: CGFloat(drawn.x) / 4, y: CGFloat(drawn.y) / 4)
        let cursor =
            cursors[drawn] ?? Self.arrow(base ?? NSCursor.arrow, at: Double(step) / 1000, toward: toward, pixels: pixels, under: under)
        // Cut where the notch is, it's for this place alone.
        if under.isEmpty { cursors[drawn] = cursor }
        setCursor(cursor, Double(step) / 1000)
    }

    /// The shapes over the arrow's picture, its point at `pointer`, at the pointer's size, in the
    /// picture's own points, counted up from its bottom as it's drawn. macOS puts the picture's point
    /// where the pointer is, and makes it as big again as the pointer.
    nonisolated static func covering(_ shapes: [Shape], pointer: CGPoint, scale: CGFloat) -> [Shape] {
        let arrow = NSCursor.arrow, size = arrow.image.size, spot = arrow.hotSpot
        let picture = CGRect(
            x: pointer.x - spot.x * scale, y: pointer.y - (size.height - spot.y) * scale, width: size.width * scale,
            height: size.height * scale)
        return shapes.filter { $0.rect.intersects(picture) }.map { shape in
            Shape(
                rect: CGRect(
                    x: spot.x + (shape.rect.minX - pointer.x) / scale, y: size.height - spot.y + (shape.rect.minY - pointer.y) / scale,
                    width: shape.rect.width / scale, height: shape.rect.height / scale),
                radius: shape.radius / scale)
        }
    }

    /// Pixels a point for the pointer's picture: the sharpest screen's, as big again as
    /// Accessibility makes the pointer, which macOS scales its picture by.
    private var pixels: CGFloat {
        let screen = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        return min(max((screen * pointerScale(at: CACurrentMediaTime())).rounded(.up), 1), 10)
    }

    /// The pointer as it was, at a size, shrunk toward a place on it, `toward` from its point in
    /// points down, which stays where it is. It's drawn at the system arrow's size, whatever size its
    /// picture came in, as macOS makes it bigger itself for Accessibility, on a picture as big as the
    /// arrow's with its point where the arrow's is, so the pointer's point stays where it is too.
    ///
    /// It's drawn there and then, `pixels` a point, smoothly, into a bitmap of its own: WindowServer
    /// passes over a pointer drawn only when asked for that looks to it like the one before, as the
    /// smallest do to one another, and the last it took, a speck of the arrow's white outline, stays
    /// on screen where the pointer should be gone (seen on macOS 27.3, the user, 2026-12-09).
    ///
    /// Where `under` covers it, in the picture's points up from its bottom, it isn't drawn.
    nonisolated static func arrow(_ pointer: NSCursor, at scale: Double, toward: CGPoint = .zero, pixels: CGFloat = 2, under: [Shape] = [])
        -> NSCursor
    {
        let arrow = NSCursor.arrow, size = arrow.image.size, spot = arrow.hotSpot
        let s = CGFloat(min(max(scale, 0), 1))
        let fixed = CGPoint(x: spot.x + toward.x, y: spot.y + toward.y)
        let image = NSImage(size: size)
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: max(Int((size.width * pixels).rounded(.up)), 1),
                pixelsHigh: max(Int((size.height * pixels).rounded(.up)), 1), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)?
                .retagging(with: .sRGB)
        else { return NSCursor(image: image, hotSpot: spot) }
        bitmap.size = size
        // Less than a pixel's worth is nothing at all.
        if size.height * s >= 0.5, let context = NSGraphicsContext(bitmapImageRep: bitmap) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            // The bitmap counts up from its bottom.
            let rect = CGRect(
                x: fixed.x * (1 - s), y: size.height - fixed.y * (1 - s) - size.height * s, width: size.width * s, height: size.height * s)
            pointer.image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            if !under.isEmpty {
                context.cgContext.setBlendMode(.clear)
                for shape in under { context.cgContext.addPath(shape.path) }
                context.cgContext.fillPath()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        image.addRepresentation(bitmap)
        return NSCursor(image: image, hotSpot: spot)
    }

    /// Whether a pointer is the arrow, in any colors and at any size: shaped as the system's, its
    /// point where the system arrow's is. The text cursor, a hand and the rest don't shrink.
    nonisolated static func isArrow(_ pointer: NSCursor) -> Bool {
        let arrow = NSCursor.arrow, size = pointer.image.size, own = arrow.image.size
        guard size.width > 0, size.height > 0, own.width > 0, own.height > 0 else { return false }
        let close = { (a: CGFloat, b: CGFloat) in abs(a - b) < 0.02 }
        return close(size.width / size.height, own.width / own.height)
            && close(pointer.hotSpot.x / size.width, arrow.hotSpot.x / own.width)
            && close(pointer.hotSpot.y / size.height, arrow.hotSpot.y / own.height)
    }

    private func setInBackground(_ on: Bool) {
        guard on != inBackground, Self.live, let calls = Self.calls else { return }
        let connection = calls.connection()
        _ = calls.setProperty(connection, connection, "SetsCursorInBackground" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
        inBackground = on
    }

    /// macOS's pointer size, from Accessibility: 1 unless made bigger. Read every few seconds, not
    /// on every move.
    private func pointerScale(at time: Double) -> CGFloat {
        if let pointerSize, time - pointerSize.read < 3 { return pointerSize.scale }
        var scale: Float = 1
        if let calls = Self.calls { _ = calls.scale(calls.connection(), &scale) }
        let size = CGFloat(scale > 0 ? scale : 1)
        pointerSize = (size, time)
        return size
    }

    private struct Calls {
        typealias Connection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        typealias Scale = @convention(c) (Int32, UnsafeMutablePointer<Float>) -> Int32
        let connection: Connection
        let setProperty: SetProperty
        let scale: Scale
    }

    private static let calls: Calls? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func call<T>(_ name: String, _: T.Type) -> T? { dlsym(skyLight, name).map { unsafeBitCast($0, to: T.self) } }
        guard let connection = call("SLSMainConnectionID", Calls.Connection.self),
            let setProperty = call("SLSSetConnectionProperty", Calls.SetProperty.self),
            let scale = call("SLSGetCursorScale", Calls.Scale.self)
        else { return nil }
        return Calls(connection: connection, setProperty: setProperty, scale: scale)
    }()

    // MARK: Shrinking and growing

    /// Core Animation's spring set by how long it seems to take and no bounce, as WindowServer
    /// makes it (`CASpringAnimation(perceptualDuration:bounce:)`), from where the pointer was.
    struct Spring: Equatable {
        var from: Double
        var to: Double
        var start: Double
        var duration: Double

        /// Critically damped: stiffness (2π / duration)² and damping 4π / duration, mass 1.
        func value(at time: Double) -> Double {
            let elapsed = max(time - start, 0), omega = 2 * Double.pi / max(duration, 0.001)
            return to + (from - to) * (1 + omega * elapsed) * exp(-omega * elapsed)
        }

        /// How long Core Animation runs it for: 0.5 seconds for 0.3.
        var settling: Double { CASpringAnimation(perceptualDuration: duration, bounce: 0).settlingDuration }

        func running(at time: Double) -> Bool { time - start < settling }
    }

    struct State: Equatable {
        private(set) var touching = false
        private(set) var spring: Spring?
        /// Gone at once, flung into the notch.
        private(set) var instant = false

        /// Touching the notch or not, at a moment: starting to shrink or grow from where it is.
        /// Flung into it, it's gone at once, there with no spring, even partway through shrinking.
        mutating func touch(_ now: Bool, at time: Double, flung: Bool = false) {
            if now, flung, !instant {
                touching = true
                instant = true
                spring = Spring(from: PointerShrink.smallest, to: PointerShrink.smallest, start: time - 1, duration: PointerShrink.duration)
                return
            }
            guard now != touching else { return }
            touching = now
            if !now { instant = false }
            let from = spring?.value(at: time) ?? 1
            if now {
                spring = Spring(from: from, to: PointerShrink.smallest, start: time, duration: PointerShrink.duration)
            } else if let shrinking = spring {
                spring = Spring(from: from, to: 1, start: time, duration: PointerShrink.growth(after: shrinking, at: time))
            }
        }

        /// How big it is, by its size, at a moment, some distance from the notch.
        func scale(at time: Double, distance: CGFloat?) -> Double {
            guard let spring else { return 1 }
            let value = spring.value(at: time)
            guard !touching else { return value }
            guard spring.running(at: time) else { return 1 }
            guard let distance else { return value }
            return max(value, PointerShrink.clamp(distance: distance))
        }

        /// Whether it's shrinking or growing, and needs drawing each frame.
        func changing(at time: Double) -> Bool {
            guard let spring else { return false }
            return spring.running(at: time) || !touching && scale(at: time, distance: nil) < 1
        }
    }

    /// How long growing back takes: the spring's time, or less if it left while still shrinking,
    /// as long as it had been shrinking, never under 0.05 seconds.
    nonisolated static func growth(after shrinking: Spring, at time: Double) -> Double {
        guard shrinking.running(at: time) else { return duration }
        return max(min(duration, time - shrinking.start), shortestGrowth)
    }

    /// The smallest it can be some way from the notch as it grows back: nothing at the notch, its
    /// size 64 points away, on a smooth step between.
    nonisolated static func clamp(distance: CGFloat) -> Double {
        let t = Double(min(max(distance / reach, 0), 1))
        return t * t * (3 - 2 * t)
    }

    // MARK: Where it touches

    /// The notch or a bubble, in the screen's points: a rectangle with its bottom corners rounded,
    /// its top at the screen's edge, or past it.
    struct Shape: Equatable {
        var rect: CGRect
        var radius: CGFloat
        /// The screen's top edge, if the rectangle reaches past it.
        var top: CGFloat?

        var edge: CGFloat { top ?? rect.maxY }

        func contains(_ point: CGPoint) -> Bool {
            guard rect.contains(point) else { return false }
            let r = min(radius, rect.width / 2, rect.height / 2)
            guard r > 0, point.y < rect.minY + r else { return true }
            let corner = CGPoint(x: min(max(point.x, rect.minX + r), rect.maxX - r), y: rect.minY + r)
            return hypot(point.x - corner.x, point.y - corner.y) <= r
        }

        /// Its outline, as `contains` has it.
        var path: CGPath {
            let r = max(min(radius, rect.width / 2, rect.height / 2), 0)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
            path.addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r, startAngle: .pi, endAngle: .pi * 1.5, clockwise: false)
            path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
            path.addArc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r), radius: r, startAngle: .pi * 1.5, endAngle: 0, clockwise: false)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
            return path
        }
    }

    /// The arrow: how big it is, where its point is, down from its top left, and where its pixels
    /// at least 90% opaque are from its point, in points, down from it.
    struct Arrow: Equatable {
        var size: CGSize
        var spot: CGPoint
        var mask: [CGPoint]
    }

    /// Whether the pointer was flung up into a shape, to be gone at once, as WindowServer tells: its
    /// last move at least three quarters upward, its box poking past the screen's top edge over the
    /// shape's bottom, between its rounded corners, and each of the box's corners headed, along that
    /// move, through that stretch a box's height above the edge.
    nonisolated static func flung(pointer: CGPoint, motion: CGVector, arrow: Arrow, scale: CGFloat, shapes: [Shape]) -> Bool {
        let length = hypot(motion.dx, motion.dy)
        guard length >= 1e-5, motion.dy / length >= upward else { return false }
        let direction = CGVector(dx: motion.dx / length, dy: motion.dy / length)
        let box = frame(of: pointer, arrow: arrow, scale: scale)
        let corners = [
            CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY),
        ]
        return shapes.contains { shape in
            let inset = min(shape.radius, shape.rect.width) / 2
            let left = shape.rect.minX + inset, right = shape.rect.maxX - inset
            let strip = CGRect(x: left, y: shape.edge, width: right - left, height: box.height)
            guard right > left, strip.intersects(box) else { return false }
            return corners.allSatisfy { corner in
                let along = (strip.maxY - corner.y) / direction.dy
                let x = corner.x + along * direction.dx
                return along >= 0 && x >= left && x <= right
            }
        }
    }

    /// Where the arrow, its point at `pointer`, touches the shapes: the middle of its opaque pixels in
    /// one, from its point in points down, at the arrow's own size, or nothing if none is.
    nonisolated static func contact(pointer: CGPoint, arrow: Arrow, scale: CGFloat, shapes: [Shape]) -> CGPoint? {
        let frame = Self.frame(of: pointer, arrow: arrow, scale: scale)
        let near = shapes.filter { $0.rect.intersects(frame) }
        guard !near.isEmpty else { return nil }
        var sum = CGPoint.zero, count = 0
        for offset in arrow.mask {
            let point = CGPoint(x: pointer.x + offset.x * scale, y: pointer.y - offset.y * scale)
            guard near.contains(where: { $0.contains(point) }) else { continue }
            sum.x += offset.x
            sum.y += offset.y
            count += 1
        }
        return count > 0 ? CGPoint(x: sum.x / CGFloat(count), y: sum.y / CGFloat(count)) : nil
    }

    /// Whether the arrow, its point at `pointer`, touches any shape: any of its opaque pixels in
    /// one.
    nonisolated static func touches(pointer: CGPoint, arrow: Arrow, scale: CGFloat, shapes: [Shape]) -> Bool {
        let frame = Self.frame(of: pointer, arrow: arrow, scale: scale)
        let near = shapes.filter { $0.rect.intersects(frame) }
        guard !near.isEmpty else { return false }
        return arrow.mask.contains { offset in
            let point = CGPoint(x: pointer.x + offset.x * scale, y: pointer.y - offset.y * scale)
            return near.contains { $0.contains(point) }
        }
    }

    /// How far the arrow at its size is from a shape: the nearest of its corners to it, as
    /// WindowServer measures, by the distance to a rectangle with rounded corners.
    nonisolated static func distance(from frame: CGRect, to shape: Shape) -> CGFloat {
        let r = min(shape.radius, shape.rect.width / 2, shape.rect.height / 2)
        let corners = [
            CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
            CGPoint(x: frame.minX, y: frame.maxY), CGPoint(x: frame.maxX, y: frame.maxY),
        ]
        return corners.map { point in
            let dx = abs(point.x - shape.rect.midX) - shape.rect.width / 2 + r
            let dy = abs(point.y - shape.rect.midY) - shape.rect.height / 2 + r
            return hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0) - r
        }
        .min() ?? .infinity
    }

    /// Where the arrow at its size is, its point at `pointer`, in the screen's points.
    nonisolated static func frame(of pointer: CGPoint, arrow: Arrow, scale: CGFloat) -> CGRect {
        CGRect(
            x: pointer.x - arrow.spot.x * scale, y: pointer.y - (arrow.size.height - arrow.spot.y) * scale,
            width: arrow.size.width * scale, height: arrow.size.height * scale)
    }

    /// The system's arrow, its opaque pixels read at twice its size.
    static let arrowShape: Arrow = {
        let arrow = NSCursor.arrow, size = arrow.image.size
        let width = Int(size.width * 2), height = Int(size.height * 2)
        guard width > 0, height > 0,
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return Arrow(size: size, spot: arrow.hotSpot, mask: []) }
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        arrow.image.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        var mask: [CGPoint] = []
        for y in 0..<height {
            for x in 0..<width where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) >= opaque {
                mask.append(CGPoint(x: (CGFloat(x) + 0.5) / 2 - arrow.hotSpot.x, y: (CGFloat(y) + 0.5) / 2 - arrow.hotSpot.y))
            }
        }
        return Arrow(size: size, spot: arrow.hotSpot, mask: mask)
    }()
}
