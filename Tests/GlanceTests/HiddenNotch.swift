//
//  HiddenNotch.swift
//  Glance
//
//  Created by Gaty on 31/12/2026.
//

import AppKit
import SwiftUI
import Testing

@testable import Glance

/// The pointer where a test has it, for the notch, which asks macOS for its place too: the Mac's own may be in use meanwhile.
private enum Pointer {
    nonisolated(unsafe) static var place: CGPoint?
    /// Once, for good: with no place given, it's macOS's.
    static let given: Void = {
        if let own = class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.mouseLocation)),
            let made = class_getClassMethod(NSEvent.self, #selector(NSEvent.placeInTest))
        {
            method_exchangeImplementations(own, made)
        }
        // macOS hides the pointer while someone types, and SwiftUI then tells nothing of one that's made up.
        let hidden = NSSelectorFromString("_isHidden"), shown: @convention(block) (AnyObject) -> Bool = { _ in false }
        if let cursor = object_getClass(NSCursor.self), class_getInstanceMethod(cursor, hidden) != nil {
            class_replaceMethod(cursor, hidden, imp_implementationWithBlock(shown), "B@:")
        }
    }()
}

extension NSEvent {
    @objc fileprivate class func placeInTest() -> CGPoint { Pointer.place ?? placeInTest() }
}

/// The real notch behind the wallpaper, closed, clicked and pointed at by events handed to its own window, which never
/// reach the user's pointer or keyboard.
@MainActor
struct HiddenNotch {
    let controller: NotchController
    let panel: NotchPanel
    let view: NotchEventView
    private let hovered = Hovered()
    var model: NotchModel { controller.model }
    private final class Hovered { var areas: Set<ObjectIdentifier> = [] }

    static func closed() async throws -> HiddenNotch {
        _ = NSApplication.shared
        _ = Pointer.given
        Preferences.registerDefaults()
        let current = ActivityDisplay.shared.current()
        let screen = try #require(NSScreen.screens.first { $0.notchID == current } ?? NSScreen.main)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: NowPlaying(followsPlayers: false)))
        let panel = try #require(NSApp.windows.compactMap { $0 as? NotchPanel }.first { !before.contains(ObjectIdentifier($0)) && $0.contentView is NotchEventView })
        // Behind the wallpaper, and taking nothing from the real pointer; shown there, as SwiftUI takes no press out of sight.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        controller.model.activityReducesMotion = false
        let notch = HiddenNotch(controller: controller, panel: panel, view: try #require(panel.contentView as? NotchEventView))
        Activities.shared.holding = { controller.holdsAlert }
        try await settle { notch.model.activityTransitionTask == nil && !notch.model.activityControlsHidden }
        // Where the pointer is, far from the notch.
        notch.move(to: CGPoint(x: screen.frame.midX, y: screen.frame.minY + 100))
        return notch
    }

    func end(_ kinds: NotchAlert.Kind...) {
        Activities.shared.holding = nil
        for kind in kinds { Activities.shared.dismiss(kind) }
        controller.tearDown()
        Pointer.place = nil
    }

    /// A level's slider, in the notch's window as its events have it: the whole of it, without the room round it.
    var slider: CGRect? { control.map { $0.insetBy(dx: LevelLayout.reach, dy: LevelLayout.reach) } }
    /// What takes clicks of its own there.
    var control: CGRect? { model.controlFrames.first.flatMap { view.subviews.first?.convert($0, to: nil) } }

    func place(_ part: Double) throws -> CGPoint {
        let slider = try #require(slider)
        return CGPoint(x: slider.minX + slider.width * part, y: slider.midY)
    }

    func send(_ type: NSEvent.EventType, at place: CGPoint) {
        if let event = event(type, at: place) { panel.sendEvent(event) }
    }

    private func event(_ type: NSEvent.EventType, at place: CGPoint) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseUp || type == .mouseMoved ? 0 : 1)
    }

    /// The pointer, made up, at a place in the notch's window.
    func point(at place: CGPoint) { move(to: panel.convertPoint(toScreen: place)) }

    /// Where it is, in the window.
    var pointed: CGPoint { panel.convertPoint(fromScreen: Pointer.place ?? .zero) }

    func move(to place: CGPoint) {
        Pointer.place = place
        controller.pointerMoved(to: place)
    }

    /// As that, and told to all that asks for it in the window, as AppKit tells it.
    func hover(at place: CGPoint) {
        point(at: place)
        for (view, area) in areas(in: view) {
            let rect = area.options.contains(.inVisibleRect) ? view.visibleRect : area.rect
            let isIn = rect.contains(view.convert(place, from: nil)), owner = area.owner as? NSResponder
            guard
                let event = NSEvent.enterExitEvent(
                    with: isIn ? .mouseEntered : .mouseExited, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 0, trackingNumber: unsafeBitCast(area, to: Int.self), userData: nil)
            else { continue }
            if isIn, hovered.areas.insert(ObjectIdentifier(area)).inserted {
                owner?.mouseEntered(with: event)
            } else if !isIn, hovered.areas.remove(ObjectIdentifier(area)) != nil {
                owner?.mouseExited(with: event)
            }
            if isIn, area.options.contains(.mouseMoved), let moved = self.event(.mouseMoved, at: place) { owner?.mouseMoved(with: moved) }
        }
    }

    private func areas(in view: NSView) -> [(NSView, NSTrackingArea)] { view.trackingAreas.map { (view, $0) } + view.subviews.flatMap(areas) }

    /// What SwiftUI lays over each control that takes the keyboard.
    var focusRings: [NSView] {
        func all(in view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + all(in: $0) } }
        return all(in: view).filter { $0.className.contains("FocusRing") }
    }
}
