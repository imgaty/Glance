//
//  PointerRedrawTests.swift
//  GlanceTests
//
//  Created by Gaty on 20/12/2026.
//

import AppKit
import Combine
import Foundation
import Testing

@testable import Glance

/// Moving the pointer about the screen away from the notch changes nothing it draws, so the notch
/// isn't drawn again on every move: it was, through a call, and lagged (2026-12-20). The notch's
/// window is never put on screen.
@MainActor
@Suite("The pointer moving away from the notch", .serialized)
struct PointerRedrawTests {
    @Test("Leaves the notch as it is, and draws nothing again")
    func noRedraw() async throws {
        _ = NSApplication.shared
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        defer { controller.tearDown() }
        let resting = NotchController.resting(on: screen)
        // The music has arrived and settled beside the camera.
        try await Task.sleep(for: .seconds(1))
        controller.pointerMoved(to: CGPoint(x: resting.centerX, y: screen.frame.maxY - 300))
        var changes = 0
        let watching = controller.model.objectWillChange.sink { _ in changes += 1 }
        defer { watching.cancel() }
        for step in 0..<50 {
            controller.pointerMoved(to: CGPoint(x: screen.frame.minX + 40 + CGFloat(step) * 9, y: screen.frame.midY + CGFloat(step % 7)))
        }
        #expect(changes == 0)
    }

    @Test("A move that comes again by another route is followed once, and the next one is followed")
    func followedOnce() async throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: .demo(.tour, looksUpSong: false)))
        defer { controller.tearDown() }
        try await Task.sleep(for: .seconds(1))
        let model = controller.model, resting = NotchController.resting(on: screen)
        let on = CGPoint(x: resting.centerX, y: screen.frame.maxY - 6), off = CGPoint(x: resting.centerX, y: screen.frame.maxY - 300)
        controller.pointerMoved(to: on, move: 1)
        #expect(model.hoverPlace != nil && model.state == .peek)
        controller.pointerMoved(to: off, move: 1)
        #expect(model.hoverPlace != nil && model.state == .peek)
        controller.pointerMoved(to: off, move: 2)
        #expect(model.hoverPlace == nil && model.state == .closed)
        // With no move behind it, as while it's open or as the pointer leaves, it always looks again.
        controller.pointerMoved(to: on)
        #expect(model.hoverPlace != nil)
        controller.pointerMoved(to: off)
        #expect(model.hoverPlace == nil)
    }

    @Test("The notch's view says when a move was made, and nothing of when the pointer leaves")
    func moveTimes() throws {
        let view = NotchEventView(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        var times: [TimeInterval?] = []
        view.onMouseMoved = { times.append($0) }
        let move = try #require(
            NSEvent.mouseEvent(
                with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 12.5, windowNumber: 0, context: nil, eventNumber: 0,
                clickCount: 0, pressure: 0))
        view.mouseMoved(with: move)
        view.mouseExited(with: move)
        #expect(times == [12.5, nil])
    }

    @Test("A call's time and its width are written and measured once, then kept")
    func keptText() {
        let text = ClockText.of(3725)
        #expect(ClockText.of(3725) == text)
        #expect(ClockText.of(3725, locale: Locale(identifier: "ar-SA")) != text)
        #expect(ClockText.left(59).hasSuffix(ClockText.of(59)))
        let width = SystemActivityView.digitsWidth(text, 13, .semibold)
        #expect(SystemActivityView.digitsWidth(text, 13, .semibold) == width)
        #expect(SystemActivityView.digitsWidth(text, 15, .semibold) > width)
    }

    @Test("Opening and closing the player set only what changes, and each has the pointer looked at again")
    func openingSetsOnlyChanges() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        model.activityReducesMotion = false
        model.activity = true
        var sets = 0, looks = 0
        let watches = [model.objectWillChange.sink { sets += 1 }, model.placeChanges.sink { looks += 1 }]
        defer { watches.forEach { $0.cancel() } }
        for _ in 0..<2 {
            (sets, looks) = (0, 0)
            model.open()
            #expect(model.state == .open)
            #expect(sets <= 3, "\(sets) values set to open")
            #expect(looks > 0)
            (sets, looks) = (0, 0)
            model.close()
            #expect(model.state == .closed)
            #expect(sets <= 3, "\(sets) values set to close")
            #expect(looks > 0)
        }
    }

    @Test("The activities' order, kept between changes, follows each one starting, ending and swiped away")
    func keptOrder() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        #expect(model.activities.isEmpty)
        model.activity = true
        model.call = CallShown(name: "Alex", over: "Discord", phase: .connected(since: .now))
        #expect(model.activities == [.music, .call])
        // Changed but still going, it keeps its place.
        model.call = CallShown(name: "Sam", over: "Discord", phase: .connected(since: .now))
        model.screenSharing = ScreenSharing(apps: [.init(name: "Discord", bundle: "com.hnc.Discord")])
        #expect(model.activities == [.music, .call, .screenSharing])
        model.activity = false
        #expect(model.activities == [.call, .screenSharing])
        // Back, it goes to the end of the line.
        model.activity = true
        #expect(model.activities == [.call, .screenSharing, .music])
        model.dismissed = [.call]
        #expect(model.activities == [.screenSharing, .music])
        model.dismissed = []
        model.call = nil
        #expect(model.activities == [.screenSharing, .music])
        // A new song announced comes first for its moment, and goes back after.
        model.pop = true
        #expect(model.activities == [.music, .screenSharing])
        model.pop = false
        #expect(model.activities == [.screenSharing, .music])
    }

    @Test("Words under the camera are measured once, font by font, as they'd be measured afresh")
    func keptMeasures() {
        let small = NSFont.systemFont(ofSize: 13, weight: .semibold), large = NSFont.systemFont(ofSize: 20, weight: .bold)
        let first = UnderCamera.reach(["Alex", "Ölaf"], font: small)
        #expect(UnderCamera.reach(["Alex", "Ölaf"], font: small) == first)
        // The accent on the Ö stands higher than a capital.
        #expect(first > UnderCamera.reach([], font: small))
        #expect(UnderCamera.reach(["Alex", "Ölaf"], font: large) > first)
        #expect(UnderCamera.depth("gp", font: small) > 0)
        #expect(UnderCamera.depth("gp", font: small) == UnderCamera.depth("gp", font: small))
        #expect(UnderCamera.depth("HELL", font: small) == 0)
        #expect(UnderCamera.depth("gp", font: large) > UnderCamera.depth("gp", font: small))
    }
}
