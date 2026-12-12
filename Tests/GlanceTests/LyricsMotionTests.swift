//
//  LyricsMotionTests.swift
//  GlanceTests
//
//  Created by Gaty on 30/11/2026.
//

import Foundation
import Testing

@testable import Glance

/// The lines moving on as Apple Music's do, and the dots through a pause in the singing.
@Suite("Lyrics motion")
struct LyricsMotionTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    @Test("A new line glides on the spring: the line leaving at once, each below it 0.05 s after the one above")
    func glides() throws {
        let motion = LyricsMotion()
        motion.follow(current: 0, focus: 0, targets: [0: 100, 1: 150, 2: 200], still: false, at: at(-5))
        motion.follow(current: 1, focus: 1, targets: [0: 50, 1: 100, 2: 150, 3: 200], still: false, at: at(0))
        // Where they were, at the moment it changes.
        #expect(try #require(motion.place(0, at: at(0))) == 100)
        #expect(try #require(motion.place(1, at: at(0))) == 150)
        // The line that was sung sets off first; the new one waits a moment, the next two more.
        #expect(try #require(motion.place(0, at: at(0.04))) < 100)
        #expect(try #require(motion.place(1, at: at(0.04))) == 150)
        #expect(try #require(motion.place(2, at: at(0.09))) == 200)
        #expect(try #require(motion.place(2, at: at(0.13))) < 200)
        // Coming into view, the next line moves with its neighbors rather than appearing in place.
        #expect(try #require(motion.place(3, at: at(0))) > 200)
        // About halfway a fifth of a second in, and settled, without swinging past, by 0.8 s.
        let half = try #require(motion.place(0, at: at(0.2)))
        #expect(half < 80 && half > 60)
        for index in 0...3 {
            let settled = try #require(motion.place(index, at: at(1)))
            #expect(abs(settled - CGFloat(50 * (index + 1))) < 0.5)
        }
        let lowest = (0...100).compactMap { motion.place(0, at: at(Double($0) / 100)) }.min() ?? 0
        #expect(lowest > 49)
    }

    @Test("The line being sung lights, and the one before dims, in under a fifth of a second")
    func lights() {
        let motion = LyricsMotion()
        motion.follow(current: 0, focus: 0, targets: [0: 100, 1: 150], still: false, at: at(-5))
        #expect(motion.light(0, at: at(-1)) == 1)
        motion.follow(current: 1, focus: 1, targets: [0: 50, 1: 100], still: false, at: at(0))
        #expect(motion.light(1, at: at(0)) == 0)
        #expect(motion.light(1, at: at(0.1)) > 0.5)
        #expect(motion.light(1, at: at(0.2)) == 1)
        #expect(motion.light(0, at: at(0.2)) == 0)
        #expect(motion.distance(0, at: at(0.2)) == -1)
    }

    @Test("Lines glide on the spring the line taken up brings: timed by the word, slower after a longer gap")
    func glidesOnItsSpring() throws {
        func place(_ spring: TimedLyrics.Spring, at seconds: Double) throws -> CGFloat {
            let motion = LyricsMotion()
            motion.follow(current: 0, focus: 0, targets: [0: 100], still: false, at: at(-5))
            motion.follow(current: 1, focus: 1, targets: [0: 50], spring: spring, still: false, at: at(0))
            return try #require(motion.place(0, at: at(seconds)))
        }
        // Quickest after no gap, slowest after three quarters of a second or more.
        let quick = try place(.lineChange(gap: 0), at: 0.15), slow = try place(.lineChange(gap: 1), at: 0.15)
        #expect(quick < slow)
        #expect(try abs(place(.lineChange(gap: 0), at: 0.7) - 50) < 0.5)
        #expect(try abs(place(.lineChange(gap: 1), at: 1.2) - 50) < 0.5)
    }

    @Test("A spring damped just enough not to swing back settles without passing its end")
    func criticalSpring() {
        let glide = LyricsMotion.Glide(to: 0, from: 100, start: at(0), spring: .backingOut)
        let places = (0...60).map { glide.value(at: at(Double($0) / 100)).place }
        #expect(places.allSatisfy { $0 >= 0 })
        #expect(zip(places, places.dropFirst()).allSatisfy { $0 >= $1 })
        #expect(places.last! < 1)
    }

    @Test("A line's background vocals come as it's taken up, on Music's spring of stiffness 30, damping 9, and go in a third of a second")
    func backingComesAndGoes() {
        let motion = LyricsMotion()
        motion.follow(current: 0, focus: 0, targets: [0: 100, 1: 150], still: false, at: at(-5))
        // There already for the line being sung as the lyrics show; none for the next.
        #expect(motion.backing(0, at: at(-5)) == 1)
        #expect(motion.backing(1, at: at(-5)) == 0)
        motion.follow(current: 1, focus: 1, targets: [0: 50, 1: 100], still: false, at: at(0))
        #expect(motion.backing(1, at: at(0)) == 0)
        #expect(motion.backing(1, at: at(0.3)) > 0.3)
        // A touch past whole as they arrive, settled by 1.75 s.
        #expect((0...200).map { motion.backing(1, at: at(Double($0) / 100)) }.max()! > 1)
        #expect(abs(motion.backing(1, at: at(1.75)) - 1) < 0.01)
        #expect(motion.backing(0, at: at(0.35)) < 0.01)
    }

    @Test("With Reduce Motion on, nothing glides")
    func still() {
        let motion = LyricsMotion()
        motion.follow(current: 0, focus: 0, targets: [0: 100, 1: 150], still: true, at: at(-5))
        motion.follow(current: 1, focus: 1, targets: [0: 50, 1: 100], still: true, at: at(0))
        #expect(motion.place(0, at: at(0)) == 50)
        #expect(motion.place(1, at: at(0)) == 100)
        #expect(motion.light(1, at: at(0)) == 1)
    }

    @Test("Each dot lights in turn from a second in, all lit 1.8 s before the end")
    func dotsLight() {
        let length = 10.0
        #expect(InterludeDots.lit(0, elapsed: 0.9, length: length) == 0)
        #expect(InterludeDots.lit(0, elapsed: 2.2, length: length) == 1)
        #expect(InterludeDots.lit(1, elapsed: 3.3, length: length) == 0)
        #expect(InterludeDots.lit(2, elapsed: length - 1.8, length: length) == 1)
        // A short pause still lights all three before its end.
        #expect(InterludeDots.lit(2, elapsed: 3.9, length: 4.4) > 0.99)
    }

    @Test("The note while lyrics load lights through the same stretch as the dots, all at once")
    func noteLights() {
        let length = 10.0
        #expect(InterludeDots.lit(elapsed: 1, length: length) == 0)
        #expect(abs(InterludeDots.lit(elapsed: 4.6, length: length) - 0.5) < 0.001)
        #expect(InterludeDots.lit(elapsed: length - 1.8, length: length) == 1)
    }

    @Test("Before the song reaches a line, the first is as sharp as one being sung, though not lit")
    func waitingLine() {
        let motion = LyricsMotion()
        motion.follow(current: -1, focus: 0, targets: [0: 60, 1: 110, 2: 160], still: false, at: at(0))
        #expect(motion.distance(0, at: at(0)) == 0)
        #expect(motion.distance(1, at: at(0)) == 1)
        #expect(motion.light(0, at: at(0)) == 0)
        // When it's sung, it lights and stays sharp.
        motion.follow(current: 0, focus: 0, targets: [0: 60, 1: 110, 2: 160], still: false, at: at(1.5))
        #expect(motion.distance(0, at: at(1.7)) == 0)
        #expect(motion.light(0, at: at(1.7)) == 1)
    }

    @Test("The wait before the first line is there from 0:00; a pause later on fades in")
    func dotsAtStart() {
        #expect(InterludeDots.look(elapsed: 0, length: 10, appears: false).opacity == 1)
        #expect(InterludeDots.look(elapsed: 0, length: 10).opacity == 0)
        #expect(InterludeDots.look(elapsed: 0.3, length: 10).opacity == 1)
        // Both still go as the first line comes.
        #expect(InterludeDots.look(elapsed: 10, length: 10, appears: false).opacity == 0)
    }

    @Test("The dots breathe in whole breaths, swell to full before the end, and go as it ends")
    func dotsBreathe() {
        let length = 10.0
        let first = InterludeDots.look(elapsed: 0, length: length)
        #expect(abs(first.scale - InterludeDots.smallest) < 0.001)
        #expect(first.opacity == 0)
        // Two breaths of 4.1 s fit the 8.2 s before the tail: full halfway through each.
        #expect(abs(InterludeDots.look(elapsed: 2.05, length: length).scale - 1) < 0.001)
        #expect(abs(InterludeDots.look(elapsed: 8.19, length: length).scale - InterludeDots.smallest) < 0.01)
        // Swollen back to full, then shrinking and fading as the line comes.
        #expect(abs(InterludeDots.look(elapsed: 9.5, length: length).scale - 1) < 0.001)
        #expect(InterludeDots.look(elapsed: 9.9, length: length).opacity < 0.7)
        #expect(InterludeDots.look(elapsed: length, length: length).opacity == 0)
    }
}
