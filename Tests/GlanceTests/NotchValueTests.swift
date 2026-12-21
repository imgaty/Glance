//
//  NotchValueTests.swift
//  GlanceTests
//
//  Created by Gaty on 21/12/2026.
//

import AppKit
import Combine
import Foundation
import Testing

@testable import Glance

/// What has the whole notch drawn again, and what no longer does: each time took about 7 ms, and one
/// click brought five of them, so the notch stood still as it opened (2026-12-21).
@MainActor
@Suite("What has the notch drawn again")
struct NotchValueTests {
    private final class Held: ObservableObject {
        @NotchValue var number = 1
    }

    @Test("A value has what shows it drawn again when it changes, not when it's set to what it was")
    func onlyChanges() {
        let held = Held()
        var sent = 0
        let watching = held.objectWillChange.sink { sent += 1 }
        held.number = 1
        #expect(sent == 0)
        held.number = 2
        held.number = 2
        #expect(sent == 1 && held.number == 2)
        watching.cancel()
    }

    @Test("Watched, it tells what it is, then each change just before it's made")
    func watched() {
        let held = Held()
        held.number = 5
        var told: [Int] = [], then: [Int] = []
        let watching = held.$number.sink {
            told.append($0)
            then.append(held.number)
        }
        held.number = 6
        held.number = 6
        held.number = 7
        #expect(told == [5, 6, 7] && then == [5, 5, 6])
        watching.cancel()
    }

    private func model() -> NotchModel {
        NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
    }

    @Test("The pointer coming, moving, pressing and going has none of the notch drawn again but what follows it")
    func pointer() {
        let model = model()
        var notch = 0, pointer = 0
        let watching = [model.objectWillChange.sink { notch += 1 }, model.pointer.objectWillChange.sink { pointer += 1 }]
        model.peek()
        model.hoverPlace = CGPoint(x: 0.2, y: 0.5)
        model.hoverPlace = CGPoint(x: 0.3, y: 0.5)
        model.pressed = true
        model.pressed = false
        model.bubbleHoverPlace = CGPoint(x: 0.5, y: 0.5)
        model.bubblePressed = true
        model.bubblePressed = false
        model.bubbleHoverPlace = nil
        model.hoverPlace = nil
        model.settle()
        #expect(notch == 0 && pointer == 9)
        #expect(model.state == .closed && model.hoverPlace == nil && !model.pressed)
        watching.forEach { $0.cancel() }
    }

    @Test("Peeking is told from closed all the same, and opening and closing have it drawn again, once each")
    func opening() {
        let model = model()
        var notch = 0
        let watching = model.objectWillChange.sink { notch += 1 }
        model.state = .peek
        #expect(model.state == .peek && !model.opened && notch == 0)
        model.state = .open
        #expect(model.state == .open && model.opened && notch == 1)
        model.state = .open
        #expect(notch == 1)
        model.state = .closed
        #expect(model.state == .closed && notch == 2)
        watching.cancel()
    }

    @Test("Told again that the Sound menu is closed, the notch isn't drawn again")
    func soundMenu() {
        let model = model()
        var notch = 0
        let watching = model.objectWillChange.sink { notch += 1 }
        let tell = SoundMenuAction(owner: model)
        tell(false)
        #expect(notch == 0)
        tell(true)
        tell(true)
        #expect(notch == 1 && model.soundMenuShown)
        watching.cancel()
    }

    @Test("A report that says nothing new has nothing drawn again; moved while paused, the song does")
    func song() {
        let player = NowPlaying(followsPlayers: false)
        func report(_ elapsed: Double, playing: Bool, title: String = "Song") -> [String: Any] {
            [
                "app": "com.example.player", "title": title, "artist": "Artist", "album": "Album", "duration": 200.0, "elapsed": elapsed,
                "playing": playing, "rate": playing ? 1.0 : 0.0, "timestamp": Date.now.timeIntervalSince1970,
            ]
        }
        player.apply(report(10, playing: true))
        var sent = 0
        let watching = player.objectWillChange.sink { sent += 1 }
        player.apply(report(11, playing: true))
        player.apply(report(12, playing: true))
        #expect(sent == 0)
        player.apply(report(12, playing: false))
        #expect(sent > 0 && !player.isPlaying)
        // Paused, nothing moves by itself, so being moved from the app has to say so.
        sent = 0
        player.apply(report(60, playing: false))
        #expect(sent == 1 && player.position(at: .now) == 60)
        player.apply(report(60, playing: false))
        #expect(sent == 1)
        player.apply(report(60, playing: false, title: "Next"))
        #expect(sent > 1)
        watching.cancel()
    }
}
