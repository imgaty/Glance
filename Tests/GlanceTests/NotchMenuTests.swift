//
//  NotchMenuTests.swift
//  Glance
//
//  Created by Gaty on 01/01/2027.
//

import AppKit
import Testing

@testable import Glance

@MainActor @Suite(.serialized)
struct NotchMenuTests {
    private static func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.title } }

    @Test("The notch's menu has what macOS's own has, in its order and its words")
    func entries() {
        _ = NSApplication.shared
        var chosen: [NotchMenu.Choice] = []
        let menu = NotchMenu.make(for: .timer, hidden: [(.music, "Spotify"), (.stopwatch, "Stopwatch")]) { chosen.append($0) }
        #expect(Self.titles(menu) == ["Hide Live Activity", "Show Spotify", "Show Stopwatch", "-", "Menu Bar Settings…"])
        for index in [0, 1, 4] { menu.performActionForItem(at: index) }
        #expect(chosen == [.hide(.timer), .show(.music), .settings])
        #expect(Self.titles(NotchMenu.make(for: nil, hidden: []) { _ in }) == ["Menu Bar Settings…"])
    }

    @Test("A right click hides what the notch shows, until it's shown again from there or over")
    func rightClick() async throws {
        // The order kept from before would put the stopwatch first, as this leaves them.
        let defaults = UserDefaults.standard, shared = HiddenActivities.shared
        defaults.removeObject(forKey: NotchModel.orderKey)
        let notch = try await HiddenNotch.closed(), model = notch.model
        defer {
            for activity in shared.list { shared.show(activity) }
            notch.end()
            defaults.removeObject(forKey: NotchModel.orderKey)
        }
        let click = try #require(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: notch.panel.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
        /// None while the notch folds and opens again.
        func menu() async throws -> NSMenu {
            try await settle("At rest") { notch.view.menu(for: click) != nil }
            return try #require(notch.view.menu(for: click))
        }
        model.timer = .running(until: .now + 300, total: 300)
        model.stopwatch = .running(since: .now)
        #expect(model.activities == [.timer, .stopwatch])
        #expect(Self.titles(try await menu()) == ["Hide Live Activity", "-", "Menu Bar Settings…"])
        try await menu().performActionForItem(at: 0)
        #expect(shared.list == [.timer] && model.activities == [.stopwatch])
        // Shown again, it's back where it was.
        let after = try await menu()
        #expect(Self.titles(after) == ["Hide Live Activity", "Show Timer", "-", "Menu Bar Settings…"])
        after.performActionForItem(at: 1)
        #expect(shared.list.isEmpty && model.activities == [.timer, .stopwatch])
        // Over, the next one of its kind shows.
        try await menu().performActionForItem(at: 0)
        model.keepsOrder = true
        model.timer = nil
        #expect(shared.list.isEmpty)
        model.timer = .running(until: .now + 60, total: 60)
        #expect(Set(model.activities) == [.timer, .stopwatch])
    }

    @Test("What waits for an answer can't be hidden")
    func waiting() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        #expect(!NotchMenu.canHide(.alarm, in: model))
        #expect(NotchMenu.canHide(.timer, in: model) && NotchMenu.canHide(.music, in: model))
    }
}
