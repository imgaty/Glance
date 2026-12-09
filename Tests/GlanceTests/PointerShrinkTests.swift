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
        // The pointer on it swells it, wider and lower.
        controller.pointerMoved(to: CGPoint(x: resting.centerX, y: top - resting.size.height / 2))
        let swollen = try #require(controller.pointerShapes.first)
        #expect(swollen.rect.width > notch.rect.width)
        #expect(swollen.rect.minY < notch.rect.minY)
        controller.pointerMoved(to: CGPoint(x: resting.centerX, y: top - 300))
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
