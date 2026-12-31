//
//  TourStageTests.swift
//  GlanceTests
//
//  Created by Gaty on 31/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// "the animation cycling and looping for all animation in all steps of the onboarding are bad" (the user, 2026-12-31): each
/// of a step's ways was a picture of its own, faded out and in again, that jumped back to its start.
@MainActor
struct TourStageTests {
    private static let keys = ["⌥", "⇧", "1"]
    private static let steps: [(step: TourStep, ways: [TourWay])] = [
        (.open, [.pointer, .keys(keys)]), (.open, [.pointer]), (.songs, [.swipe(.songs, held: false), .buttons]), (.songs, [.buttons]), (.lyrics, []),
        (.close, [.swipe(.close, held: false), .outside, .keys(keys)]), (.close, [.outside]),
        (.pages, [.swipe(.tools, held: false), .swipe(.tools, held: true), .keys(keys, back: ["⌥", "⇧", "2"])]), (.pages, [.swipe(.tools, held: true)]),
        (.screenshots, []), (.battery, []),
    ]

    /// Which way the fingers go is by the app's own language.
    init() { _ = NSApplication.shared }

    /// How much there is of each thing in sight, and where those are that go about.
    private func seen(_ scene: TourScene) -> [String: Double] {
        // Closed for good, another notch comes in the place of the one before.
        let open = scene.open + scene.anew
        // The screenshot's in the tray once it's there, and gone with that.
        let shot = scene.taken * (scene.kept >= 1 ? min(max(open, 0), 1) : 1)
        var seen = [
            "notch": open, "page": scene.page, "words": scene.words, "charge": scene.charge, "Low Power Mode": scene.on, "screenshot": shot, "pointer": scene.pointer,
            "click": scene.pressed * scene.pointer, "ring": scene.ring * (1 - scene.ring), "fingers": scene.hand.seen, "keys": scene.keyboard, "song": scene.played,
        ]
        if scene.words > 0.02 { seen["line"] = scene.sung }
        if shot > 0.02 { seen["screenshot's way"] = scene.kept }
        if scene.pointer > 0.02 { (seen["pointer across"], seen["pointer down"]) = (scene.tip.x / 20, scene.tip.y / 20) }
        if scene.hand.seen > 0.02 { (seen["touch"], seen["fingers' way"], seen["trail"]) = (scene.hand.down, scene.hand.gone * scene.hand.down, scene.hand.trail) }
        if scene.keyboard > 0.02 { for (index, key) in scene.keys.enumerated() { (seen["key \(index)"], seen["other key \(index)"]) = (key.down, key.turned) } }
        return seen
    }

    @Test("Nothing in a step's picture is cut, from one of its ways to the next and from the end of a round to its start", arguments: steps.indices)
    func goesOn(_ index: Int) {
        let (step, ways) = Self.steps[index], script = TourScript(TourAct.all(for: step, ways: ways)), every = 1.0 / 240
        #expect(script.acts.count == max(ways.count, 1))
        var before = seen(script.scene(at: 0)), jumps: [String] = []
        for frame in 1...Int(script.lasts * 2 / every) {
            let time = Double(frame) * every, now = seen(script.scene(at: time))
            for (thing, value) in now {
                // A click takes a tenth of a second, the quickest there is.
                if let last = before[thing], abs(value - last) > 0.1 { jumps.append("\(thing) from \(last) to \(value) at \(time) s") }
            }
            before = now
        }
        #expect(jumps.isEmpty, "\(step), of \(script.lasts) s: \(jumps.prefix(5))")
    }

    @Test("Each way begins and ends with the notch as the next has it, and with no hand in sight but a pointer that's always there", arguments: steps.indices)
    func ends(_ index: Int) {
        let (step, ways) = Self.steps[index], acts = TourAct.all(for: step, ways: ways)
        let rest = seen(acts[0].scene(TourMoment(now: 0)))
        for act in acts {
            for time in [0, act.lasts] {
                let scene = act.scene(TourMoment(now: time)), now = seen(scene)
                #expect(scene.hand.seen < 0.01 && scene.keyboard < 0.01 && (scene.pointer < 0.01 || acts.count == 1), "\(step) at \(time) of \(act.lasts) s")
                for thing in ["notch", "page", "words", "charge", "Low Power Mode", "screenshot"] {
                    #expect(abs((now[thing] ?? 0) - (rest[thing] ?? 0)) < 0.01, "\(thing) of \(step) at \(time) of \(act.lasts) s")
                }
            }
            // With Reduce Motion one look at it says it all: there's a hand, or what comes of it.
            let still = act.scene(TourMoment(now: act.still))
            #expect(act.still < act.lasts && max(still.pointer, still.hand.seen, still.keyboard, still.kept) > 0.9, "\(step)")
        }
    }
}
