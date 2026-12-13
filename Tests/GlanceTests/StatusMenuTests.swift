//
//  StatusMenuTests.swift
//  GlanceTests
//
//  Created by Gaty on 04/11/2026.
//

import AppKit
import Testing

@testable import Glance

/// The menu bar menu with the keys alone: the arrows go through its rows as a menu's do, past
/// dimmed ones and round from end to end, and a letter goes to the next row it starts.
@MainActor
@Suite("Menu bar menu keys")
struct StatusMenuTests {
    private func rows(canCheck: Bool = true, rebuild: Bool = false) -> [StatusMenu.Row] {
        let state = StatusMenuState()
        state.canRebuild = rebuild
        return StatusMenu.rows(state, canCheck: canCheck)
    }

    @Test("Down from nothing goes to the switch, up from nothing to Quit")
    func fromNothing() {
        #expect(StatusMenu.step(rows(), from: nil, by: 1) == .toggle)
        #expect(StatusMenu.step(rows(), from: nil, by: -1) == .quit)
    }

    @Test("The arrows go row by row and round from end to end")
    func round() {
        let rows = rows()
        #expect(StatusMenu.step(rows, from: .toggle, by: 1) == .checkForUpdates)
        #expect(StatusMenu.step(rows, from: .checkForUpdates, by: 1) == .settings)
        #expect(StatusMenu.step(rows, from: .quit, by: 1) == .toggle)
        #expect(StatusMenu.step(rows, from: .toggle, by: -1) == .quit)
    }

    @Test("A dimmed row is passed over")
    func dimmed() {
        let rows = rows(canCheck: false)
        #expect(StatusMenu.step(rows, from: .toggle, by: 1) == .settings)
        #expect(StatusMenu.step(rows, from: .settings, by: -1) == .toggle)
    }

    @Test("Rebuild and Try a Live Activity are among the rows only in builds from source")
    func rebuild() {
        #expect(!rows().map(\.action).contains(.rebuild))
        #expect(!rows().map(\.action).contains(.tryActivity))
        #expect(StatusMenu.step(rows(rebuild: true), from: .checkForUpdates, by: 1) == .rebuild)
        #expect(StatusMenu.step(rows(rebuild: true), from: .rebuild, by: 1) == .tryActivity)
        #expect(StatusMenu.step(rows(rebuild: true), from: .tryActivity, by: 1) == .settings)
        // It opens its scenes beside it, as a submenu; no other row does.
        #expect(rows(rebuild: true).filter(\.submenu).map(\.action) == [.tryActivity])
        #expect(StatusMenu.typed("t", in: rows(rebuild: true), from: nil) == .tryActivity)
    }

    @Test("A letter goes to the next row it starts, round from the end")
    func typing() {
        let rows = rows()
        #expect(StatusMenu.typed("q", in: rows, from: nil) == .quit)
        #expect(StatusMenu.typed("G", in: rows, from: nil) == .toggle)
        #expect(StatusMenu.typed("g", in: rows, from: .toggle) == .settings)
        #expect(StatusMenu.typed("g", in: rows, from: .settings) == .toggle)
        #expect(StatusMenu.typed("x", in: rows, from: nil) == nil)
        #expect(StatusMenu.typed("c", in: self.rows(canCheck: false), from: nil) == nil)
    }
}

/// Where the menu bar menu opens, from the numbers measured on 27.3 beside the Battery menu: its
/// edge on the highlight round the icon, its top 2 points under the menu bar whatever its height.
@MainActor
@Suite("Menu bar menu place")
struct StatusPanelPlaceTests {
    /// The MacBook's screen, with its 32-point menu bar, and Glance's 24-point icon on it.
    private let laptop = CGRect(x: -1512, y: -144, width: 1512, height: 982)
    private let laptopVisible = CGRect(x: -1512, y: -144, width: 1512, height: 950)
    private let laptopIcon = CGRect(x: -375, y: 809.5, width: 24, height: 24)

    @Test func edgeOnTheHighlight() {
        let anchor = StatusPanel.anchor(icon: laptopIcon, length: 22, screen: laptop, visible: laptopVisible)
        // The highlight measured round Glance's icon: from -384.5 to -342.5.
        #expect(anchor.minX == -384)
        #expect(anchor.width == 42)
        let origin = StatusPanel.origin(for: CGSize(width: 280, height: 182), anchor: anchor, visible: laptopVisible)
        #expect(origin.x == -384)
    }

    @Test func underTheMenuBarOfEachScreen() {
        let laptopAnchor = StatusPanel.anchor(icon: laptopIcon, length: 22, screen: laptop, visible: laptopVisible)
        #expect(laptopAnchor.minY == 804)
        // An external display's menu bar is 30 points: the menu goes as far under it.
        let external = CGRect(x: 0, y: 0, width: 2304, height: 1296)
        let externalVisible = CGRect(x: 0, y: 90, width: 2304, height: 1176)
        let icon = CGRect(x: 1800, y: 1269, width: 24, height: 24)
        let anchor = StatusPanel.anchor(icon: icon, length: 22, screen: external, visible: externalVisible)
        #expect(anchor.minY == 1264)
        let origin = StatusPanel.origin(for: CGSize(width: 280, height: 182), anchor: anchor, visible: externalVisible)
        #expect(origin.y == 1082)
    }

    @Test func underTheIconWithTheMenuBarHidden() {
        let anchor = StatusPanel.anchor(icon: laptopIcon, length: 22, screen: laptop, visible: laptop)
        #expect(anchor.minY == 803.5)
    }

    @Test func rightEdgeOnTheHighlightNearTheScreensEdge() {
        let icon = CGRect(x: -60, y: 809.5, width: 24, height: 24)
        let anchor = StatusPanel.anchor(icon: icon, length: 22, screen: laptop, visible: laptopVisible)
        let origin = StatusPanel.origin(for: CGSize(width: 280, height: 182), anchor: anchor, visible: laptopVisible)
        #expect(origin.x + 280 == anchor.maxX)
    }
}
