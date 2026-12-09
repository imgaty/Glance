//
//  PointerShrinkTests.swift
//  GlanceTests
//
//  Created by Gaty on 09/12/2026.
//

import AppKit
import Testing

@testable import Glance

@Suite("Pointer shrinking into the notch")
@MainActor
struct PointerShrinkTests {
    @Test("It shrinks on WindowServer's spring: 0.3 seconds, no bounce, to a thousandth, run for 0.5 seconds")
    func shrinkSpring() {
        let spring = PointerShrink.Spring(from: 1, to: PointerShrink.smallest, start: 2, duration: PointerShrink.duration)
        #expect(spring.value(at: 2) == 1)
        #expect(spring.value(at: 1) == 1)
        // A critically damped spring of stiffness (2π / 0.3)²: as filmed on the Mac's island, 0.95
        // of its size 17 ms in, 0.72 at 50 ms, 0.48 at 83 ms.
        #expect(abs(spring.value(at: 2 + 1.0 / 60) - 0.951) < 0.002)
        #expect(abs(spring.value(at: 2.05) - 0.719) < 0.002)
        #expect(abs(spring.value(at: 2 + 0.25 / 3) - 0.479) < 0.002)
        #expect(spring.value(at: 3) < 0.002)
        #expect(spring.settling == 0.5)
        #expect(spring.running(at: 2.49))
        #expect(!spring.running(at: 2.5))
    }

    @Test("Leaving while still shrinking, it grows back in the time it had shrunk for, at least 0.05 seconds")
    func growthTime() {
        let shrinking = PointerShrink.Spring(from: 1, to: PointerShrink.smallest, start: 0, duration: PointerShrink.duration)
        #expect(PointerShrink.growth(after: shrinking, at: 0.12) == 0.12)
        #expect(PointerShrink.growth(after: shrinking, at: 0.02) == 0.05)
        #expect(PointerShrink.growth(after: shrinking, at: 0.4) == 0.3)
        // Done shrinking, the whole spring.
        #expect(PointerShrink.growth(after: shrinking, at: 1) == 0.3)
    }

    @Test("Growing back, it's never smaller than a smooth step of its distance from the notch over 64 points")
    func distanceClamp() {
        #expect(PointerShrink.clamp(distance: -3) == 0)
        #expect(PointerShrink.clamp(distance: 0) == 0)
        #expect(PointerShrink.clamp(distance: 32) == 0.5)
        #expect(PointerShrink.clamp(distance: 16) == 0.15625)
        #expect(PointerShrink.clamp(distance: 64) == 1)
        #expect(PointerShrink.clamp(distance: 200) == 1)
    }

    @Test("Touching starts it shrinking, leaving starts it growing from where it got to")
    func touchAndLeave() {
        var state = PointerShrink.State()
        #expect(state.scale(at: 0, distance: nil) == 1)
        #expect(!state.changing(at: 0))
        state.touch(true, at: 0)
        #expect(state.changing(at: 0.1))
        let shrunk = state.scale(at: 0.125, distance: 0)
        #expect(abs(shrunk - 0.2645) < 0.001)
        // Left an eighth of a second in: back on a spring of an eighth of a second, from where it was.
        state.touch(false, at: 0.125)
        #expect(state.spring == PointerShrink.Spring(from: shrunk, to: 1, start: 0.125, duration: 0.125))
        #expect(abs(state.scale(at: 0.125, distance: 0) - shrunk) < 1e-9)
        // Far from the notch at once, it's its size whatever the spring says.
        #expect(state.scale(at: 0.135, distance: 64) == 1)
        // The spring done, back to its size, and nothing more to draw.
        #expect(state.scale(at: 0.6, distance: 0) == 1)
        #expect(!state.changing(at: 0.6))
        // Resting on the notch, shrunk, nothing changes either.
        state.touch(true, at: 2)
        #expect(state.scale(at: 3, distance: 0) < 0.002)
        #expect(!state.changing(at: 3))
    }

    @Test("Flung up against the top of the screen under the notch's flat bottom, it's gone at once")
    func fling() {
        // A screen whose top is at 980, the notch 38 points tall, reaching 4 past the top.
        let notch = PointerShrink.Shape(rect: CGRect(x: 600, y: 942, width: 200, height: 42), radius: 10, top: 980)
        let arrow = PointerShrink.Arrow(size: CGSize(width: 20, height: 30), spot: CGPoint(x: 4, y: 4), mask: [.zero])
        func flung(_ pointer: CGPoint, _ dx: CGFloat, _ dy: CGFloat) -> Bool {
            PointerShrink.flung(pointer: pointer, motion: CGVector(dx: dx, dy: dy), arrow: arrow, scale: 1, shapes: [notch])
        }
        #expect(flung(CGPoint(x: 700, y: 980), 0, 50))
        #expect(flung(CGPoint(x: 700, y: 980), 20, 60))
        // Not upward enough: three quarters of its move at least.
        #expect(!flung(CGPoint(x: 700, y: 980), 50, 50))
        #expect(!flung(CGPoint(x: 700, y: 980), 0, -50))
        #expect(!flung(CGPoint(x: 700, y: 980), 0, 0))
        // Not at the top yet, its box short of the edge.
        #expect(!flung(CGPoint(x: 700, y: 960), 0, 50))
        // Headed past the notch's end, or off its flat bottom, under its rounded corner.
        #expect(!flung(CGPoint(x: 770, y: 980), 20, 60))
        #expect(!flung(CGPoint(x: 601, y: 980), 0, 50))
        #expect(flung(CGPoint(x: 610, y: 980), 0, 50))
    }

    @Test("Flung, there's no spring: it's gone at once, even partway through shrinking, and grows back on the whole spring")
    func instantShrink() {
        var state = PointerShrink.State()
        state.touch(true, at: 1, flung: true)
        #expect(state.scale(at: 1, distance: 0) == PointerShrink.smallest)
        #expect(!state.changing(at: 1))
        state.touch(false, at: 2)
        #expect(state.spring == PointerShrink.Spring(from: PointerShrink.smallest, to: 1, start: 2, duration: 0.3))
        // Shrinking, then flung.
        var shrinking = PointerShrink.State()
        shrinking.touch(true, at: 0)
        #expect(shrinking.scale(at: 0.05, distance: 0) > 0.5)
        shrinking.touch(true, at: 0.05, flung: true)
        #expect(shrinking.scale(at: 0.05, distance: 0) == PointerShrink.smallest)
    }

    @Test("Only the arrow shrinks, in any colors and at any size, drawn as the user has it")
    func usersArrow() throws {
        _ = NSApplication.shared
        #expect(PointerShrink.isArrow(NSCursor.arrow))
        #expect(!PointerShrink.isArrow(NSCursor.iBeam))
        #expect(!PointerShrink.isArrow(NSCursor.pointingHand))
        let size = NSCursor.arrow.image.size, spot = NSCursor.arrow.hotSpot
        let red = NSImage(size: size, flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        #expect(PointerShrink.isArrow(NSCursor(image: red, hotSpot: spot)))
        let big = NSImage(size: CGSize(width: size.width * 2, height: size.height * 2), flipped: false) { _ in true }
        #expect(PointerShrink.isArrow(NSCursor(image: big, hotSpot: CGPoint(x: spot.x * 2, y: spot.y * 2))))
        // Drawn at half its size, from the picture it had, toward a place 4 points right of its
        // point and 10 down, which stays where it is, as does its point, on a picture its size.
        let half = PointerShrink.arrow(NSCursor(image: red, hotSpot: spot), at: 0.5, toward: CGPoint(x: 4, y: 10))
        #expect(half.image.size == size)
        #expect(half.hotSpot == spot)
        // Drawn there and then into a bitmap, which WindowServer always takes, at twice its size.
        #expect(half.image.representations.count == 1)
        #expect((half.image.representations.first as? NSBitmapImageRep)?.pixelsWide == Int(size.width * 2))
        let bitmap = try #require(half.image.cgImage(forProposedRect: nil, context: nil, hints: nil).map { NSBitmapImageRep(cgImage: $0) })
        let perPoint = CGFloat(bitmap.pixelsWide) / size.width
        func isRed(_ x: CGFloat, _ y: CGFloat) -> Bool {
            guard let color = bitmap.colorAt(x: Int(x * perPoint), y: Int(y * perPoint))?.usingColorSpace(.deviceRGB) else { return false }
            return color.alphaComponent > 0.5 && color.redComponent - color.greenComponent > 0.5
        }
        #expect(isRed(spot.x + 4, spot.y + 10))
        // Half as big around that place: from (spot + toward) / 2 to that plus half the size.
        let corner = CGPoint(x: (spot.x + 4) / 2, y: (spot.y + 10) / 2)
        #expect(isRed(corner.x + 0.5, corner.y + 0.5))
        #expect(!isRed(corner.x - 0.5, corner.y - 0.5))
        #expect(isRed(corner.x + size.width / 2 - 0.5, corner.y + size.height / 2 - 0.5))
        #expect(!isRed(corner.x + size.width / 2 + 0.5, corner.y + size.height / 2 + 0.5))
    }

    @Test("It touches where its opaque pixels on the notch are, in their middle: from below, at its point")
    func contactPoint() {
        let arrow = PointerShrink.arrowShape
        let notch = PointerShrink.Shape(rect: CGRect(x: 100, y: 900, width: 200, height: 44), radius: 10, top: 940)
        #expect(PointerShrink.contact(pointer: CGPoint(x: 200, y: 890), arrow: arrow, scale: 1, shapes: [notch]) == nil)
        // Its point just under the bottom edge: only its tip's outline is on it.
        let tip = PointerShrink.contact(pointer: CGPoint(x: 200, y: 899.5), arrow: arrow, scale: 1, shapes: [notch])
        #expect(tip.map { abs($0.x) < 1.5 && abs($0.y) < 1.5 } == true)
        // Coming in from the left, its right side touches first.
        let side = PointerShrink.contact(pointer: CGPoint(x: 92, y: 930), arrow: arrow, scale: 1, shapes: [notch])
        #expect(side.map { $0.x > 6 } == true)
        // All of it on it: its middle.
        let all = PointerShrink.contact(pointer: CGPoint(x: 200, y: 935), arrow: arrow, scale: 1, shapes: [notch])
        #expect(all.map { $0.x > 1 && $0.y > 4 } == true)
    }

    @Test("The swell as drawn follows where it's going on the hover spring, from where it was")
    func drawnSwell() {
        var drawn = IslandSwell.Drawn()
        let swollen = IslandSwell(leading: 2, trailing: 4, bottom: 3)
        #expect(drawn.follow(swollen, at: 10) == .zero)
        let partway = drawn.value(at: 10.1)
        #expect(partway.trailing > 0.5 && partway.trailing < 3.5)
        #expect(abs(drawn.value(at: 11).trailing - 4) < 0.01)
        // Sent back partway, it starts back from where it was.
        let back = drawn.follow(.zero, at: 10.1)
        #expect(back == partway)
        #expect(drawn.value(at: 11.1).trailing < 0.01)
        // Going somewhere a little different with every move of the pointer, 120 a second, it carries
        // on as fast as it was going, as SwiftUI's spring does: it swells as far as with the pointer
        // resting, not barely at all.
        var moving = IslandSwell.Drawn(), still = IslandSwell.Drawn()
        _ = still.follow(swollen, at: 20)
        for move in 0..<60 {
            let wobble = CGFloat(move % 2) * 0.01
            _ = moving.follow(IslandSwell(leading: 2 + wobble, trailing: 4 + wobble, bottom: 3 + wobble), at: 20 + Double(move) / 120)
        }
        #expect(abs(moving.value(at: 20.5).trailing - still.value(at: 20.5).trailing) < 0.05)
        // Without a jump: where and how fast it is carry over each time.
        let before = moving.value(at: 20.5), speed = moving.speed(at: 20.5)
        _ = moving.follow(.zero, at: 20.5)
        #expect(abs(moving.value(at: 20.5).trailing - before.trailing) < 1e-9)
        #expect(abs(moving.speed(at: 20.5).trailing - speed.trailing) < 1e-9)
    }

    @Test("It shrinks the pointer showing as it touches, if it's the arrow, and nothing else")
    func shrinksWhatShows() {
        _ = NSApplication.shared
        let notch = PointerShrink.Shape(rect: CGRect(x: 600, y: 940, width: 200, height: 44), radius: 10, top: 980)
        let size = NSCursor.arrow.image.size
        let red = NSCursor(
            image: NSImage(size: size, flipped: false) { rect in
                NSColor.red.setFill()
                rect.fill()
                return true
            }, hotSpot: NSCursor.arrow.hotSpot)
        func run(showing: NSCursor) -> [(NSCursor?, Double)] {
            var set: [(NSCursor?, Double)] = []
            var at = CGPoint(x: 700, y: 900)
            let shrink = PointerShrink(shapes: { [notch] }, pointer: { at }, current: { showing }, setCursor: { set.append(($0, $1)) })
            shrink.moved(to: at)
            at = CGPoint(x: 700, y: 950)
            shrink.moved(to: at)
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            shrink.stop()
            return set
        }
        let shrunk = run(showing: red)
        #expect(shrunk.contains { $0.1 < 0.5 })
        // The user's own arrow, drawn smaller: red here.
        if let early = shrunk.first(where: { $0.1 < 1 && $0.1 > 0.5 })?.0,
            let picture = early.image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        {
            let bitmap = NSBitmapImageRep(cgImage: picture)
            let red = (0..<bitmap.pixelsHigh).contains { y in
                (0..<bitmap.pixelsWide).contains { x in
                    bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB).map { $0.alphaComponent > 0.5 && $0.redComponent - $0.greenComponent > 0.5 } == true
                }
            }
            #expect(red)
        } else {
            Issue.record("The arrow was never drawn between half and its whole size")
        }
        // Back to the system's own as it stops.
        #expect(shrunk.last.map { $0.0 == nil && $0.1 == 1 } == true)
        #expect(run(showing: NSCursor.iBeam).isEmpty)
    }

    @Test("The notch is a rectangle with its bottom corners rounded")
    func shapeCorners() {
        let shape = PointerShrink.Shape(rect: CGRect(x: 100, y: 900, width: 200, height: 40), radius: 10)
        #expect(shape.contains(CGPoint(x: 200, y: 920)))
        #expect(shape.contains(CGPoint(x: 101, y: 939)))
        #expect(shape.contains(CGPoint(x: 110, y: 900.5)))
        // The bottom left corner, cut round.
        #expect(!shape.contains(CGPoint(x: 101, y: 901)))
        #expect(!shape.contains(CGPoint(x: 299, y: 901)))
        #expect(!shape.contains(CGPoint(x: 200, y: 899)))
    }

    @Test("It touches once any of the arrow's opaque pixels is on the notch, its point or not")
    func touching() {
        // A made-up arrow: its point, and a pixel 10 points right of it and 10 down.
        let arrow = PointerShrink.Arrow(size: CGSize(width: 20, height: 20), spot: CGPoint(x: 2, y: 2), mask: [.zero, CGPoint(x: 10, y: 10)])
        let notch = PointerShrink.Shape(rect: CGRect(x: 100, y: 900, width: 200, height: 40), radius: 0)
        #expect(PointerShrink.touches(pointer: CGPoint(x: 200, y: 905), arrow: arrow, scale: 1, shapes: [notch]))
        // Below it, its point off it: only the arrow's far pixel would be on it, and it isn't.
        #expect(!PointerShrink.touches(pointer: CGPoint(x: 200, y: 898), arrow: arrow, scale: 1, shapes: [notch]))
        // Left of it, the arrow's far pixel reaches in.
        #expect(PointerShrink.touches(pointer: CGPoint(x: 92, y: 920), arrow: arrow, scale: 1, shapes: [notch]))
        #expect(!PointerShrink.touches(pointer: CGPoint(x: 92, y: 920), arrow: arrow, scale: 0.5, shapes: [notch]))
        // A bigger pointer, from Accessibility, reaches further.
        #expect(PointerShrink.touches(pointer: CGPoint(x: 85, y: 920), arrow: arrow, scale: 2, shapes: [notch]))
        #expect(!PointerShrink.touches(pointer: CGPoint(x: 200, y: 905), arrow: arrow, scale: 1, shapes: []))
    }

    @Test("Its distance from the notch is its nearest corner's, to a rectangle with rounded corners")
    func distance() {
        let notch = PointerShrink.Shape(rect: CGRect(x: 100, y: 900, width: 200, height: 40), radius: 10)
        // Straight below: the gap.
        #expect(PointerShrink.distance(from: CGRect(x: 190, y: 850, width: 20, height: 30), to: notch) == 20)
        // Beside it.
        #expect(PointerShrink.distance(from: CGRect(x: 310, y: 910, width: 20, height: 10), to: notch) == 10)
        // Off a rounded corner: from the corner's curve.
        let off = PointerShrink.distance(from: CGRect(x: 310, y: 870, width: 20, height: 20), to: notch)
        #expect(abs(off - (2.0.squareRoot() * 20 - 10)) < 1e-9)
        // Overlapping, none.
        #expect(PointerShrink.distance(from: CGRect(x: 190, y: 890, width: 20, height: 30), to: notch) <= 0)
    }

    @Test("It shrinks into the closed notch as drawn, swell and all, never into the open one")
    func notchShapes() async throws {
        _ = NSApplication.shared
        #expect(!PointerShrink.live)
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        defer { controller.tearDown() }
        let resting = NotchController.resting(on: screen)
        let top = screen.frame.maxY
        try await Task.sleep(for: .seconds(1))
        let notch = try #require(controller.pointerShapes.first)
        #expect(notch.contains(CGPoint(x: resting.centerX, y: top - resting.size.height / 2)))
        #expect(notch.contains(CGPoint(x: resting.centerX, y: top - 1)))
        #expect(!notch.contains(CGPoint(x: resting.centerX, y: top - resting.size.height - 1)))
        #expect(notch.radius > 0)
        // Just under it, the arrow not yet touching it, nothing swells; the arrow's point on its
        // bottom edge, it swells.
        let bottom = top - resting.size.height
        controller.pointerMoved(to: CGPoint(x: resting.centerX, y: bottom - 2))
        #expect(controller.model.outline == .zero)
        controller.pointerMoved(to: CGPoint(x: resting.centerX, y: bottom + 0.5))
        #expect(controller.model.outline.bottom > 0)
        // What it shrinks into is the swell as drawn, which has only just set off. (The notch
        // watches the real pointer while it peeks, so the test can't wait for it here; the swell
        // as drawn has its own test.)
        let setOff = try #require(controller.pointerShapes.first)
        #expect(abs(setOff.rect.height - notch.rect.height) < 0.1)
        controller.pointerMoved(to: CGPoint(x: resting.centerX, y: top - 300))
        #expect(controller.model.outline == .zero)
    }

    @Test("The arrow is read with its point among its opaque pixels")
    func systemArrow() {
        // AppKit draws its cursors only with an app running, as Glance always has.
        _ = NSApplication.shared
        let arrow = PointerShrink.arrowShape
        #expect(arrow.size.width > 10 && arrow.size.height > 10)
        #expect(arrow.mask.count > 100)
        #expect(arrow.mask.contains { abs($0.x) < 1.5 && abs($0.y) < 1.5 })
        // All of it down and right of its point, as the arrow points up and left.
        #expect(arrow.mask.allSatisfy { $0.x > -arrow.spot.x && $0.y > -arrow.spot.y })
        let frame = PointerShrink.frame(of: CGPoint(x: 500, y: 500), arrow: arrow, scale: 1)
        #expect(frame.minX == 500 - arrow.spot.x)
        #expect(frame.maxY == 500 + arrow.spot.y)
        #expect(frame.height == arrow.size.height)
    }
}
