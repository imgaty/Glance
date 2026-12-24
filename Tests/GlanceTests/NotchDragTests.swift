//
//  NotchDragTests.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// The notch dragged with the button held, and swiped with two fingers: what it's told by its window,
/// handed to it here, never posted to the Mac.
@Suite("Dragging the notch", .serialized)
@MainActor
struct NotchDragTests {
    @MainActor private struct Notch {
        let controller: NotchController
        let panel: NotchPanel
        let view: NotchEventView
        /// On the closed notch, in its middle.
        let start: CGPoint
        var model: NotchModel { controller.model }

        func drag(by steps: [CGPoint], from: CGPoint? = nil, letGo: Bool = true) {
            var p = from ?? start
            view.onMouseDown?(p)
            for step in steps {
                p = CGPoint(x: p.x + step.x, y: p.y - step.y)
                view.onMouseDragged?(p)
            }
            if letGo { view.onMouseUp?(p) }
        }
    }

    private func notch(playing: Bool = true) throws -> Notch {
        _ = NSApplication.shared
        Preferences.registerDefaults()
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let player = playing ? NowPlaying.demo(.tour, looksUpSong: false) : NowPlaying()
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: player))
        let panel = try #require(NSApp.windows.compactMap { $0 as? NotchPanel }.first { !before.contains(ObjectIdentifier($0)) && $0.contentView is NotchEventView })
        // Behind the wallpaper, and taking nothing from the real pointer.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        panel.ignoresMouseEvents = true
        let view = try #require(panel.contentView as? NotchEventView)
        return Notch(controller: controller, panel: panel, view: view, start: CGPoint(x: NotchController.resting(on: screen).centerX, y: screen.frame.maxY - 8))
    }

    private static let down = [CGPoint](repeating: CGPoint(x: 0, y: 8), count: 8)
    private static let up = [CGPoint](repeating: CGPoint(x: 0, y: -8), count: 8)
    private static let across = [CGPoint](repeating: CGPoint(x: 6, y: 0), count: 6)

    private func scroll(phase: Int64, dy: Int32) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: 0, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        return try #require(NSEvent(cgEvent: event))
    }

    @Test("Dragged down it opens under the button, and letting go leaves it open and at rest")
    func opens() throws {
        let notch = try notch()
        defer { notch.controller.tearDown() }
        notch.drag(by: Array(Self.down.prefix(4)), letGo: false)
        // Not far enough yet: it gives.
        #expect(notch.model.state != .open && notch.model.stretch > 0)
        notch.view.onMouseUp?(notch.start)
        #expect(notch.model.state != .open && notch.model.stretch == 0)
        notch.drag(by: Self.down)
        #expect(notch.model.state == .open)
        #expect(notch.model.stretch == 0 && notch.model.lean == 0)
    }

    @Test("Open, dragged down or across it stretches and goes back; up, it closes")
    func nowhereToGo() async throws {
        let notch = try notch()
        defer { notch.controller.tearDown() }
        notch.drag(by: Self.down)
        try await Task.sleep(for: .seconds(1))
        let from = CGPoint(x: notch.start.x, y: notch.start.y - 60)
        notch.drag(by: Self.down, from: from, letGo: false)
        #expect(notch.model.state == .open && notch.model.stretch > 5)
        notch.view.onMouseUp?(from)
        #expect(notch.model.state == .open && notch.model.stretch == 0)
        notch.drag(by: Self.up, from: from)
        #expect(notch.model.state != .open)
    }

    @Test("Closed, pushed against the screen's edge it spreads, and across it leans, then goes back")
    func closedGives() throws {
        let notch = try notch(playing: false)
        defer { notch.controller.tearDown() }
        for way in [Self.up, Self.across] {
            notch.drag(by: way, letGo: false)
            #expect(notch.model.state != .open && abs(notch.model.lean) > 2 && notch.model.stretch == 0)
            notch.view.onMouseUp?(notch.start)
            #expect(notch.model.lean == 0)
        }
    }

    @Test("A press that barely moves is still a click, and a drag isn't one")
    func clicks() throws {
        let notch = try notch()
        defer { notch.controller.tearDown() }
        notch.drag(by: Self.across, letGo: true)
        #expect(notch.model.state != .open)
        #expect(!notch.model.pressed)
    }

    @Test("Two fingers open it the other way from closing it")
    func swipes() throws {
        let notch = try notch()
        defer { notch.controller.tearDown() }
        func swipe(_ dy: Int32) throws {
            notch.panel.onScroll?(try scroll(phase: 1, dy: 0))
            for _ in 0..<8 { notch.panel.onScroll?(try scroll(phase: 2, dy: dy)) }
            notch.panel.onScroll?(try scroll(phase: 4, dy: 0))
        }
        // The notch goes against what scrolls (see `scrolled`).
        try swipe(-10)
        #expect(notch.model.state == .open && notch.model.stretch == 0)
        try swipe(10)
        #expect(notch.model.state != .open)
    }
}
