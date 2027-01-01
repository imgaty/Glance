//
//  LevelSliderTests.swift
//  Glance
//
//  Created by Gaty on 31/12/2026.
//

import AppKit
import SwiftUI
import Testing

@testable import Glance

/// The slider of a level in the closed notch, which macOS draws, dragged by events handed to the notch's own window.
/// The Mac's own sound and brightness stay as they are: a test's drag changes neither (see `LevelChange.drag`).
@Suite("A level's slider in the notch", .serialized)
@MainActor
struct LevelSliderTests {
    private typealias Notch = HiddenNotch
    private func closed() async throws -> Notch { try await .closed() }

    private func end(_ notch: Notch) {
        LevelActivity.shared.press(false)
        notch.end(.level, .focus)
    }

    private func show(_ kind: LevelKind, at value: Double, in notch: Notch) async throws {
        LevelActivity.shared.changed(kind, to: value)
        try await settle("The level shows, with its slider") { notch.model.alert?.kind == .level && notch.slider != nil && !notch.model.activityControlsHidden }
        // As long as a hand takes at least, for the view to have it too.
        try await Task.sleep(for: .milliseconds(100))
    }

    @Test("It's dragged in the closed notch, held for as long, and gone a second after it's let go of", arguments: LevelKind.allCases)
    func dragged(kind: LevelKind) async throws {
        guard #available(macOS 27.3, *), MacBanners.has(.level) else { return }
        let notch = try await closed(), level = LevelActivity.shared
        defer { end(notch) }
        try await show(kind, at: 0.5, in: notch)
        notch.point(at: try notch.place(0.25))
        // On a busy Mac the first can come before there's a slider to take it.
        for _ in 0..<5 where !level.isPressed {
            notch.send(.leftMouseDown, at: try notch.place(0.25))
            _ = await eventually(timeout: .seconds(1)) { level.isPressed }
        }
        try await settle("Pressed, it goes there") { level.isPressed && abs(level.shown.value - 0.25) < 0.02 }
        for part in stride(from: 0.3, through: 0.75, by: 0.05) { notch.send(.leftMouseDragged, at: try notch.place(part)) }
        try await settle("It follows the pointer") { abs(level.shown.value - 0.75) < 0.02 && level.shown.kind == kind }
        // Off the notch altogether, it's still held, and past its end, full.
        let far = CGPoint(x: try notch.place(1.5).x, y: try notch.place(1).y - 200)
        notch.point(at: far)
        notch.send(.leftMouseDragged, at: far)
        try await settle { level.shown.value == 1 }
        try await Task.sleep(for: .seconds(LevelActivity.seconds + 0.4))
        #expect(notch.model.alert?.kind == .level && notch.model.state != .open && !notch.panel.ignoresMouseEvents)
        notch.send(.leftMouseUp, at: far)
        try await settle { !level.isPressed }
        notch.point(at: far)
        #expect(notch.model.alert?.kind == .level)
        try await settle("Then it goes") { notch.model.alert == nil }
        #expect(notch.panel.ignoresMouseEvents)
    }

    @Test("Under the pointer macOS makes it a line with a knob, and nothing of the notch's own is over that", arguments: LevelKind.allCases)
    func knob(kind: LevelKind) async throws {
        guard #available(macOS 27.3, *), MacBanners.has(.level) else { return }
        let notch = try await closed()
        defer { end(notch) }
        try await show(kind, at: 0.5, in: notch)
        // Only told apart by how wide macOS has it: with the knob it's a little wider.
        func width() -> CGFloat { notch.focusRings.map(\.bounds.width).max() ?? 0 }
        let pieces = width(), slider = try notch.place(0.4)
        // Moving on it, as a hand does: it's all the way there when it stops getting wider.
        var last: CGFloat = 0
        try await settle("The knob's there") {
            notch.hover(at: CGPoint(x: notch.pointed.x == slider.x ? slider.x + 1 : slider.x, y: slider.y))
            defer { last = width() }
            return width() > pieces + 1 && width() == last
        }
        // And it stands higher than the pieces, with nothing of the notch's own over it.
        #expect(notch.model.liftsHousing(isOpen: false))
    }

    @Test("The level going from another display's notch doesn't let go of this one's")
    func another() async throws {
        guard #available(macOS 27.3, *), MacBanners.has(.level) else { return }
        let notch = try await closed(), level = LevelActivity.shared
        let window = NSWindow(contentRect: CGRect(origin: notch.panel.frame.origin, size: CGSize(width: 320, height: 90)), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = notch.panel.level
        window.ignoresMouseEvents = true
        let other = NSHostingView(rootView: AnyView(LiveLevelView(restingHeight: 32)))
        window.contentView = other
        window.orderFrontRegardless()
        defer {
            window.close()
            end(notch)
        }
        try await show(.volume, at: 0.5, in: notch)
        notch.point(at: try notch.place(0.25))
        // On a busy Mac the first can come before there's a slider to take it.
        for _ in 0..<5 where !level.isPressed {
            notch.send(.leftMouseDown, at: try notch.place(0.25))
            _ = await eventually(timeout: .seconds(1)) { level.isPressed }
        }
        try await settle("Pressed, it goes there") { level.isPressed && abs(level.shown.value - 0.25) < 0.02 }
        other.rootView = AnyView(EmptyView())
        try await Task.sleep(for: .milliseconds(300))
        #expect(level.isPressed && notch.model.alert?.kind == .level)
        notch.send(.leftMouseUp, at: try notch.place(0.25))
        try await settle { !level.isPressed }
    }

    @Test("The pointer brought to it holds it; one resting there as it came doesn't")
    func pointer() async throws {
        guard #available(macOS 27.3, *), MacBanners.has(.level) else { return }
        let notch = try await closed()
        defer { end(notch) }
        try await show(.volume, at: 0.5, in: notch)
        let slider = try notch.place(0.5)
        notch.point(at: slider)
        #expect(notch.controller.holdsAlert && notch.model.state == .closed, "The notch stays as it is under a button")
        try await Task.sleep(for: .seconds(LevelActivity.seconds + 0.4))
        #expect(notch.model.alert?.kind == .level)
        // What's announced meanwhile waits.
        Activities.shared.post(NotchAlert(kind: .focus, content: .status(symbol: "moon.fill", tint: .indigo, text: "On"), spoken: "Do Not Disturb, On"))
        #expect(notch.model.alert?.kind == .level)
        notch.point(at: CGPoint(x: slider.x, y: slider.y - 300))
        #expect(!notch.controller.holdsAlert)
        try await settle { notch.model.alert?.kind == .focus }
        Activities.shared.dismiss(.focus)
        try await settle { notch.model.alert == nil && notch.model.activityTransitionTask == nil && !notch.model.activityControlsHidden }
        // Resting where the slider comes, and trembling there.
        notch.point(at: slider)
        try await show(.volume, at: 0.6, in: notch)
        notch.point(at: slider)
        notch.point(at: CGPoint(x: slider.x + 1, y: slider.y))
        #expect(!notch.controller.holdsAlert)
        notch.point(at: CGPoint(x: slider.x + 12, y: slider.y))
        #expect(notch.controller.holdsAlert)
    }

    @Test("Only its slider takes a click: on the rest of it, the notch does, and with nothing there")
    func clicks() async throws {
        guard #available(macOS 27.3, *), MacBanners.has(.level) else { return }
        let notch = try await closed()
        defer { end(notch) }
        try await show(.volume, at: 0.5, in: notch)
        let inside = try notch.place(0.5), symbol = CGPoint(x: try notch.place(0).x - 40, y: inside.y), below = CGPoint(x: inside.x, y: inside.y - 24)
        func takes(_ place: CGPoint) -> Bool { notch.view.passesThrough?(notch.view.convert(place, from: nil)) == true }
        #expect(takes(inside) && takes(CGPoint(x: inside.x, y: inside.y - 12)) && !takes(symbol) && !takes(below))
        // macOS draws it as deep in the notch as in its own banner there: none of it is behind the camera.
        #expect(try #require(notch.model.controlFrames.first).midY - 4 > notch.model.closedSize.height)
        // Its symbol's place opens the notch, as anywhere on a closed one does.
        Activities.shared.dismiss(.level)
        try await settle { notch.model.alert == nil && !notch.model.activityControlsHidden }
        #expect(!takes(inside))
    }
}
