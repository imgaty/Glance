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
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        panel.ignoresMouseEvents = true
        let view = try #require(panel.contentView as? NotchEventView)
        return Notch(controller: controller, panel: panel, view: view, start: CGPoint(x: NotchController.resting(on: screen).centerX, y: screen.frame.maxY - 8))
    }

    private static let down = [CGPoint](repeating: CGPoint(x: 0, y: 8), count: 8)
    private static let up = [CGPoint](repeating: CGPoint(x: 0, y: -8), count: 8)
    private static let across = [CGPoint](repeating: CGPoint(x: 6, y: 0), count: 6)

    private func scroll(phase: Int64, glide: Int64 = 0, dx: Int32 = 0, dy: Int32) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: glide)
        return try #require(NSEvent(cgEvent: event))
    }

    /// The open tray, with that many items in its row.
    private func tray(of count: Int = 14) async throws -> Notch {
        let notch = try notch()
        notch.drag(by: Self.down)
        try await Task.sleep(for: .seconds(1))
        notch.model.go(to: .tray, animated: false)
        notch.model.trayItems = count
        return notch
    }

    /// Two fingers over it, by so many points at a time across and down, and what it glides on for once they lift.
    private func slide(_ notch: Notch, by steps: [(dx: Int32, dy: Int32)], glide: [Int32] = []) throws {
        notch.panel.onScroll?(try scroll(phase: 1, dy: 0))
        for step in steps { notch.panel.onScroll?(try scroll(phase: 2, dx: step.dx, dy: step.dy)) }
        notch.panel.onScroll?(try scroll(phase: 4, dy: 0))
        for (index, dx) in glide.enumerated() { notch.panel.onScroll?(try scroll(phase: 0, glide: index == 0 ? 1 : 2, dx: dx, dy: 0)) }
        if !glide.isEmpty { notch.panel.onScroll?(try scroll(phase: 0, glide: 3, dy: 0)) }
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

    @Test("The tray's row and the notch follow two fingers from their first point, however slowly they go")
    func slowly() async throws {
        let notch = try await tray()
        defer { notch.controller.tearDown() }
        try slide(notch, by: Array(repeating: (-1, 0), count: 60))
        #expect(notch.model.trayScroll == 60)
        // And the notch, closing.
        try slide(notch, by: Array(repeating: (0, 1), count: 60))
        #expect(notch.model.state != .open)
    }

    @Test("Started a little up or down, a slide goes along the row all the same", arguments: [3, -3])
    func crooked(start: Int32) async throws {
        let notch = try await tray()
        defer { notch.controller.tearDown() }
        try slide(notch, by: [(-1, start), (-2, start)] + Array(repeating: (-10, 0), count: 12))
        #expect(notch.model.trayScroll >= 120)
        #expect(notch.model.state == .open)
    }

    @Test("A light flick glides, one with nothing to scroll to doesn't")
    func flicks() async throws {
        let notch = try await tray()
        defer { notch.controller.tearDown() }
        try slide(notch, by: [(-2, 0)], glide: [-20, -15, -10, -5])
        #expect(notch.model.trayScroll == 52)
        notch.model.trayItems = 2
        notch.model.trayScroll = 0
        try slide(notch, by: [(-8, 0), (-8, 0)], glide: [-20, -15, -10, -5])
        #expect(notch.model.trayScroll == 0)
    }

    @Test("Three fingers take the row along toward its end, where there's no page, and turn back to the player")
    func threeFingers() async throws {
        let notch = try await tray()
        defer { notch.controller.tearDown() }
        let on: CGFloat = NotchController.scrollsNaturally != NotchController.readsRightToLeft ? 0.05 : -0.05
        func swipe(_ way: CGFloat) { for _ in 0..<5 { notch.controller.swipe(.moved(way)) } }
        notch.controller.swipe(.began)
        swipe(on)
        #expect(abs(notch.model.trayScroll - 0.25 * NotchController.swipeTravel) < 0.01 && notch.model.pageStretch == 0)
        notch.controller.swipe(.ended(flick: true))
        // Let go as it goes, it glides on.
        #expect(notch.model.trayScroll > 0.25 * NotchController.swipeTravel && notch.model.page == .tray)
        notch.controller.swipe(.began)
        swipe(-on)
        #expect(notch.model.page == .player)
    }
}
