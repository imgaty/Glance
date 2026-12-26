//
//  TrackpadTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing
@testable import Glance

/// Three fingers on the notch, read from the trackpad itself.
struct TrackpadTests {
    typealias Finger = Trackpads.Finger

    /// Fingertips side by side as they lie on a trackpad, the middle one furthest up.
    private static func hand(_ count: Int, at point: CGPoint = CGPoint(x: 60, y: 45)) -> [Finger] {
        let places = [CGPoint(x: 0, y: 0), CGPoint(x: 18, y: 8), CGPoint(x: 36, y: 4), CGPoint(x: 52, y: -12)]
        return places.prefix(count).enumerated().map { Finger(id: Int32($0 + 1), x: point.x - 26 + $1.x, y: point.y + $1.y) }
    }

    /// What's told of fingers going that many millimeters, evenly, in that time, then lifting.
    private static func told(_ fingers: [Finger], by way: CGVector, in seconds: Double = 0.2, still: Set<Int32> = [], least: Int = 3) -> [NotchSwipes.Motion] {
        var swipe = FingerSwipe(least: least), motions: [NotchSwipes.Motion] = []
        let looks = Int(seconds / 0.008)
        for look in 0...looks {
            let share = Double(look) / Double(looks)
            let now = fingers.map { still.contains($0.id) ? $0 : Finger(id: $0.id, x: $0.x + way.dx * share, y: $0.y + way.dy * share) }
            motions += swipe.read(now, at: 10 + Double(look) * 0.008)
        }
        return motions + swipe.read([], at: 10 + Double(looks + 1) * 0.008)
    }

    private static func sideways(_ motions: [NotchSwipes.Motion]) -> Double {
        motions.reduce(0) { sum, motion in if case .moved(let share) = motion { sum + share } else { sum } }
    }

    private static func down(_ motions: [NotchSwipes.Motion]) -> Double {
        motions.reduce(0) { sum, motion in if case .movedDown(let share) = motion { sum + share } else { sum } }
    }

    @Test("Three fingers and four go toward the tray the way its pictures show", arguments: [3, 4], [true, false])
    func towardTheTray(count: Int, natural: Bool) {
        for rightToLeft in [true, false] {
            let way = NotchGesture.towardTray(natural: natural, rightToLeft: rightToLeft)
            let motions = Self.told(Self.hand(count), by: CGVector(dx: way * 30, dy: 0))
            #expect(motions.first == .began)
            // As the notch reads it (see `NotchController.swipe`).
            let points = NotchController.scrolled(Self.sideways(motions), natural: natural) * NotchController.swipeTravel
            let right = rightToLeft ? points : -points
            #expect(right > NotchController.pageTurn)
            #expect(NotchController.pageStep(right) == 1)
            guard case .ended(let flick) = motions.last else { return #expect(Bool(false), "\(motions)") }
            #expect(flick.map { NotchController.flickStep($0, natural: natural, rightToLeft: rightToLeft) } == 1)
        }
    }

    @Test("Three fingers close the notch the way two do", arguments: [true, false])
    func towardClosed(natural: Bool) {
        // Up is up on a trackpad, and closing is said down.
        let motions = Self.told(Self.hand(3), by: CGVector(dx: 0, dy: -NotchGesture.towardClosed(natural: natural) * 20))
        #expect(motions.first == .began)
        #expect(motions.last == .ended(flick: nil))
        // Pushed up, it closes.
        #expect(NotchController.scrolled(Self.down(motions), natural: natural) * NotchController.swipeTravel < -48)
    }

    @Test("A slow swipe goes as far as the fingers, and a fast one further, as macOS has it")
    func distance() {
        let slow = Self.told(Self.hand(3), by: CGVector(dx: -20, dy: 0), in: 2)
        #expect(abs(Self.sideways(slow) - 18 / FingerSwipe.whole) < 0.01)
        let fast = Self.told(Self.hand(3), by: CGVector(dx: -20, dy: 0), in: 0.1)
        #expect(Self.sideways(fast) > Self.sideways(slow) * 1.3)
    }

    @Test("Let go where it stopped, it's no flick")
    func stopped() {
        var swipe = FingerSwipe(), fingers = Self.hand(3), motions: [NotchSwipes.Motion] = []
        for look in 0..<60 {
            if look < 12 { fingers = fingers.map { Finger(id: $0.id, x: $0.x - 0.6, y: $0.y) } }
            motions += swipe.read(fingers, at: Double(look) * 0.008)
        }
        motions += swipe.read([], at: 0.5)
        #expect(motions.first == .began)
        #expect(motions.last == .ended(flick: nil))
    }

    @Test("Resting fingers, a pinch, two that scroll beside one and two over a thumb aren't swipes")
    func others() {
        #expect(Self.told(Self.hand(3), by: CGVector(dx: 1, dy: 0)).isEmpty)
        #expect(Self.told(Self.hand(3), by: CGVector(dx: 25, dy: 0), still: [3]).isEmpty)
        #expect(Self.told(Self.hand(2) + [Finger(id: 9, x: 50, y: 5)], by: CGVector(dx: 25, dy: 0)).isEmpty)
        #expect(Self.told(Self.hand(2), by: CGVector(dx: 25, dy: 0)).isEmpty)
        // The outer two going together.
        var swipe = FingerSwipe(), motions: [NotchSwipes.Motion] = []
        for look in 0..<25 {
            let in_ = Double(look) * 0.5
            let fingers = Self.hand(3).map { Finger(id: $0.id, x: $0.x + ($0.id == 1 ? in_ : $0.id == 3 ? -in_ : 0), y: $0.y) }
            motions += swipe.read(fingers, at: Double(look) * 0.008)
        }
        #expect(motions.isEmpty)
    }

    /// A scroll made up in the test process, never posted to the system.
    private static func scroll(_ phase: Int64, glide: Int64 = 0) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -4, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: glide)
        return try #require(NSEvent(cgEvent: event))
    }

    @Test("A scroll and its glide are the notch's own, whatever touches beside them, until three fingers swipe")
    @MainActor
    func whose() throws {
        guard let macs = MacSwipes.all().values.first(where: { $0.least == 3 }) else { return }
        let pad = Trackpads.Pad(size: CGSize(width: 125, height: 77), swipes: macs), owner = NSObject()
        /// Whose each scroll is as so many fingers go, some of them staying still, then lift, and as it glides.
        func theirs(_ fingers: [Int], still: Set<Int32> = [], onceSure: Bool) throws -> [Bool] {
            let swipes = NotchSwipes()
            swipes.set(CGRect(x: -1e5, y: -1e5, width: 2e5, height: 2e5), for: owner)
            var all: [Bool] = []
            for (look, count) in (fingers + [0]).enumerated() {
                let now = Self.hand(count).map { Finger(id: $0.id, x: $0.x - (still.contains($0.id) ? 0 : Double(look) * 0.8), y: $0.y) }
                swipes.touched(now, at: 10 + Double(look) * 0.008, on: pad)
                all.append(swipes.isTheirs(try Self.scroll(look == 0 ? 1 : count == 0 ? 4 : 2), onceSure: onceSure))
            }
            return all + [swipes.isTheirs(try Self.scroll(0, glide: 1), onceSure: onceSure)]
        }
        let two = Array(repeating: 2, count: 20), three = Array(repeating: 3, count: 20)
        for onceSure in [true, false] {
            // A third touches midway, and stays or lifts again.
            #expect(try !theirs(two + three, onceSure: onceSure).contains(true))
            #expect(try !theirs(two + [3, 3, 3] + two, onceSure: onceSure).contains(true))
            // They swipe: theirs from then on, glide and all.
            let swipe = try theirs(three, onceSure: onceSure)
            #expect(swipe.first == !onceSure && swipe.dropFirst(8).allSatisfy { $0 })
            // One of them only rests there.
            let rests = try theirs(three, still: [3], onceSure: onceSure)
            #expect(rests.first == !onceSure && !rests.dropFirst(14).contains(true))
        }
    }

    @Test("Where three fingers drag, it takes a fourth")
    func dragging() {
        #expect(Self.told(Self.hand(3), by: CGVector(dx: 25, dy: 0), least: 4).isEmpty)
        #expect(Self.told(Self.hand(4), by: CGVector(dx: 25, dy: 0), least: 4).first == .began)
    }

    /// Fingers that come and go, those down going a millimeter to the left a look.
    private struct Looks {
        var swipe = FingerSwipe(), fingers = TrackpadTests.hand(3), motions: [NotchSwipes.Motion] = [], time = 0.0
        var begun: Int { motions.filter { $0 == .began }.count }
        var ended: Int { motions.filter { if case .ended = $0 { true } else { false } }.count }

        mutating func go(_ looks: Int, on ids: Set<Int32>, still: Set<Int32> = []) {
            for _ in 0..<looks {
                time += 0.008
                fingers = fingers.map { still.contains($0.id) ? $0 : Finger(id: $0.id, x: $0.x - 1, y: $0.y) }
                motions += swipe.read(fingers.filter { ids.contains($0.id) }, at: time)
            }
        }
    }

    @Test("Fingers left on as one lifts end it, and make no other until all have lifted")
    func leftOn() {
        var looks = Looks()
        looks.go(10, on: [1, 2, 3])
        looks.go(10, on: [1, 2])
        looks.go(10, on: [1, 2, 3])
        #expect(looks.begun == 1 && looks.ended == 1)
        looks.go(1, on: [])
        looks.go(10, on: [1, 2, 3])
        #expect(looks.begun == 2)
    }

    @Test("A finger the trackpad loses for a moment ends nothing, and one that rests on between swipes stops none")
    func lostAndLeft() {
        var looks = Looks()
        looks.go(10, on: [1, 2, 3])
        looks.go(4, on: [1, 2])
        looks.go(10, on: [1, 2, 3])
        #expect(looks.begun == 1 && looks.ended == 0)
        looks.go(10, on: [3], still: [3])
        #expect(looks.ended == 1)
        looks.go(10, on: [1, 2, 3])
        #expect(looks.begun == 2)
    }

    @Test("Three fingers flicked in a hurry swipe, though the last of them sets off late")
    func hurried() {
        // 400 millimeters a second, the third at a third of that for its first three looks.
        var swipe = FingerSwipe(), motions: [NotchSwipes.Motion] = []
        for look in 0..<10 {
            let gone = Double(look) * 3.2, late = Double(min(look, 3)) * 1.1 + Double(max(look - 3, 0)) * 3.2
            motions += swipe.read(Self.hand(3).map { Finger(id: $0.id, x: $0.x - ($0.id == 3 ? late : gone), y: $0.y) }, at: Double(look) * 0.008)
        }
        motions += swipe.read([], at: 0.08)
        #expect(motions.first == .began && motions.last == .ended(flick: true))
    }

    @Test("A finger that drifts under two that scroll makes no swipe of it, however far they go")
    func drifts() {
        var swipe = FingerSwipe(), motions: [NotchSwipes.Motion] = []
        for look in 0..<60 {
            let fingers = Self.hand(3).map { Finger(id: $0.id, x: $0.x - Double(look) * ($0.id == 3 ? 0.15 : 0.8), y: $0.y) }
            motions += swipe.read(fingers, at: Double(look) * 0.008)
        }
        #expect(motions.isEmpty && swipe.kind == .scroll)
    }

    @Test("Two that scroll go on to as a third touches, as anywhere on the Mac, but not where it landed with them or they've rested")
    func touches() {
        /// Whether they do, all through a third's touch, after so many looks of going, then resting.
        func goOn(after going: Int, resting: Int = 0, one: Bool = false) -> Bool {
            var pair = FingerSwipe(least: 2), look = 0, x = 0.0, on = true
            func see(_ count: Int, by step: Double) -> Bool {
                (look, x) = (look + 1, x - step)
                return pair.goesOn(with: Self.hand(count).map { Finger(id: $0.id, x: $0.x + (one && $0.id == 2 ? 0 : x), y: $0.y) }, at: Double(look) * 0.008)
            }
            for _ in 0..<going { _ = see(2, by: 1) }
            for _ in 0..<resting { _ = see(2, by: 0) }
            for touch in 0..<8 { on = see(3, by: resting > 0 && touch == 0 ? 0 : 1) && on }
            return on
        }
        #expect(goOn(after: 25))
        #expect(!goOn(after: 5))
        #expect(!goOn(after: 25, resting: 40))
        // One that moves the pointer beside a thumb.
        #expect(!goOn(after: 25, one: true))
    }

    @Test("A finger is read as the trackpad lays it out, those hovering left out")
    func layout() {
        let size = CGSize(width: 124.8, height: 76.8)
        func looked(_ touches: [(id: Int32, state: Int32, x: Float, y: Float)]) -> [Finger]? {
            var bytes = [UInt8](repeating: 0xAA, count: touches.count * Trackpads.Layout.stride)
            return bytes.withUnsafeMutableBytes { raw in
                for (index, touch) in touches.enumerated() {
                    let at = index * Trackpads.Layout.stride
                    raw.storeBytes(of: touch.id, toByteOffset: at + Trackpads.Layout.id, as: Int32.self)
                    raw.storeBytes(of: touch.state, toByteOffset: at + Trackpads.Layout.state, as: Int32.self)
                    raw.storeBytes(of: touch.x, toByteOffset: at + Trackpads.Layout.x, as: Float.self)
                    raw.storeBytes(of: touch.y, toByteOffset: at + Trackpads.Layout.y, as: Float.self)
                }
                return Trackpads.fingers(in: raw.baseAddress, count: touches.count, on: size)
            }
        }
        // As they were on a MacBook, from landing to gone (2026-12-24).
        let read = looked([(1, 1, 0.1, 0.1), (2, 3, 0.5, 0.5), (3, 4, 0.25, 1), (4, 5, 0.1, 0.1), (5, 7, 0.1, 0.1)])
        #expect(read?.map(\.id) == [2, 3])
        #expect(read.map { abs($0[0].x - 62.4) < 0.01 && abs($0[0].y - 38.4) < 0.01 && abs($0[1].y - 76.8) < 0.01 } == true)
        // Laid out some other way, nothing's made of it.
        #expect(looked([(1, 4, 0.5, 40)]) == nil)
        #expect(Trackpads.fingers(in: nil, count: 0, on: size) == [])
    }

    @Test("Stopped halfway, macOS's swipes come back as they're chosen in settings, and only those")
    func putBack() {
        let (sideways, up) = (MacSwipes.three[0], MacSwipes.three[1])
        #expect(MacSwipes.lost(now: { _ in 0 }, kept: { $0 == sideways ? 2 : $0 == up ? 0 : nil }) == [sideways: 2])
        #expect(MacSwipes.lost(now: { _ in 2 }, kept: { _ in 2 }).isEmpty)
        #expect(MacSwipes.lost(now: { _ in nil }, kept: { _ in 2 }).isEmpty)
    }
}
