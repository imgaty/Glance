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
/// opaque touches the island, the arrow shrinks toward its point to a thousandth of its size on
/// Core Animation's spring of 0.3 seconds with no bounce, and grows back on the same spring once
/// none does. Leaving before it has finished shrinking, it grows back in the time it had been
/// shrinking, but no less than 0.05 seconds; and while it grows, it's never smaller than a smooth
/// step of how far it is from the island, over 64 points.
///
/// macOS does this for its island alone, so Glance sets the arrow itself, a frame at a time, at
/// each size. A background app can set the pointer only with WindowServer's
/// `SetsCursorInBackground` on for its connection, which Glance turns on only while the pointer
/// is shrunk or changing size.
@MainActor
final class PointerShrink: NSObject {
    /// WindowServer's numbers: the spring both ways (`cursor_animation_shrink_duration`,
    /// `cursor_animation_grow_duration`, `cursor_animation_spring_bounce`), how small it gets
    /// (`cursor_animation_shrink_scale`), the shortest growth back, how far from the island it's
    /// back to its size however its spring is doing (`cursor_roi_padding_sw_to_hw`, "scale_clamp"),
    /// and which of its pixels count as touching (`cursor_intersection_alpha_threshold`).
    nonisolated static let duration = 0.3
    nonisolated static let smallest = 0.001
    nonisolated static let shortestGrowth = 0.05
    nonisolated static let reach: CGFloat = 64
    nonisolated static let opaque: CGFloat = 0.9

    /// Where it shrinks into, in the screen's points, or nothing while it shouldn't.
    private let shapes: () -> [Shape]
    /// Only Glance itself sets the pointer: a test drives the notch with made-up pointers, and the
    /// real one stays as it is.
    nonisolated static let live = Bundle.main.bundleURL.pathExtension == "app"

    /// Where the pointer is, and how the arrow is set: the system's, but not in a test.
    private let pointer: () -> CGPoint
    private let setCursor: (NSCursor?, Double) -> Void
    private var state = State()
    private var frames: CADisplayLink?
    /// The arrow at each size it's been drawn at, by thousandths.
    private var cursors: [Int: NSCursor] = [:]
    private var shown: Int?
    private var inBackground = false
    private var pointerSize: (scale: CGFloat, read: Double)?

    init(
        shapes: @escaping () -> [Shape], pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        setCursor: ((NSCursor?, Double) -> Void)? = nil
    ) {
        self.shapes = shapes
        self.pointer = pointer
        self.setCursor = setCursor ?? (Self.live ? { cursor, _ in (cursor ?? NSCursor.arrow).set() } : { _, _ in })
    }

    /// The pointer moved, or what's under it changed: it starts shrinking or growing if it should.
    /// Shrunk, it's set again, as something else may have set the pointer since. While it changes
    /// size, the screen's frames draw it, each for when it shows, and moves leave it to them.
    func moved() {
        guard frames == nil else { return }
        step(again: true)
        if state.changing(at: CACurrentMediaTime()) { follow() }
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
    }

    @objc private func nextFrame(_ link: CADisplayLink) {
        step(at: link.targetTimestamp)
        guard !state.changing(at: link.targetTimestamp) else { return }
        frames?.invalidate()
        frames = nil
    }

    private func step(at time: Double = CACurrentMediaTime(), again: Bool = false) {
        let pointer = pointer(), shapes = shapes()
        let arrow = Self.arrowShape, size = pointerScale(at: time)
        // A press on the notch keeps it as it is; something dragged onto it, the button held from
        // elsewhere, isn't the arrow.
        let touching = Self.touches(pointer: pointer, arrow: arrow, scale: size, shapes: shapes)
        state.touch(touching && (state.touching || NSEvent.pressedMouseButtons == 0), at: time)
        let frame = Self.frame(of: pointer, arrow: arrow, scale: size)
        let distance = shapes.map { Self.distance(from: frame, to: $0) }.min()
        show(state.scale(at: time, distance: distance), again: again)
    }

    // MARK: Drawing the arrow

    /// The arrow at a size, drawn around its point. Back at its size, it's the system's own again,
    /// and Glance stops setting the pointer from the background.
    private func show(_ scale: Double, again: Bool = false) {
        let step = Int((min(max(scale, 0), 1) * 1000).rounded())
        guard step < 1000 else {
            if shown != nil { setCursor(nil, 1) }
            shown = nil
            setInBackground(false)
            return
        }
        setInBackground(true)
        guard step != shown || again else { return }
        shown = step
        let cursor = cursors[step] ?? Self.arrow(at: Double(step) / 1000)
        cursors[step] = cursor
        setCursor(cursor, Double(step) / 1000)
    }

    private static func arrow(at scale: Double) -> NSCursor {
        let arrow = NSCursor.arrow, size = arrow.image.size
        let scaled = NSSize(width: size.width * scale, height: size.height * scale)
        // Less than a pixel's worth is nothing at all.
        guard scaled.height >= 0.5 else {
            return NSCursor(image: NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true }, hotSpot: .zero)
        }
        let image = NSImage(size: scaled, flipped: false) { rect in
            arrow.image.draw(in: rect)
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: arrow.hotSpot.x * scale, y: arrow.hotSpot.y * scale))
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

        /// Touching the notch or not, at a moment: starting to shrink or grow from where it is.
        mutating func touch(_ now: Bool, at time: Double) {
            guard now != touching else { return }
            touching = now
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
    /// its top at the screen's edge.
    struct Shape: Equatable {
        var rect: CGRect
        var radius: CGFloat

        func contains(_ point: CGPoint) -> Bool {
            guard rect.contains(point) else { return false }
            let r = min(radius, rect.width / 2, rect.height / 2)
            guard r > 0, point.y < rect.minY + r else { return true }
            let corner = CGPoint(x: min(max(point.x, rect.minX + r), rect.maxX - r), y: rect.minY + r)
            return hypot(point.x - corner.x, point.y - corner.y) <= r
        }
    }

    /// The arrow: how big it is, where its point is, down from its top left, and where its pixels
    /// at least 90% opaque are from its point, in points, down from it.
    struct Arrow: Equatable {
        var size: CGSize
        var spot: CGPoint
        var mask: [CGPoint]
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
