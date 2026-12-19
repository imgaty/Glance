//
//  ClockMenuBarTests.swift
//  GlanceTests
//
//  Created by Gaty on 19/12/2026.
//

import AppKit
import Testing

@testable import Glance

@MainActor
@Suite("Clock in the menu bar")
struct ClockMenuBarTests {
    /// As MenuBarAgent told Accessibility on 2026-12-19, and for the alarm on 2026-11-17.
    @Test("What a pill shows is told by its symbols and its time's name; a snoozed alarm's time has a timer's name")
    func kinds() {
        #expect(ClockMenuBar.kind(symbols: [], texts: ["remaining-time"]) == .timer)
        #expect(ClockMenuBar.kind(symbols: [], texts: []) == .other)
        #expect(ClockMenuBar.kind(symbols: ["alarm.fill"], texts: []) == .alarm)
        #expect(ClockMenuBar.kind(symbols: ["zzz"], texts: ["remaining-time"]) == .alarm)
    }

    @Test("A pill is covered while the notch shows what it does, and an alarm's never")
    func covered() {
        typealias Shown = ClockPillCover.Shown
        #expect(ClockPillCover.covers(.timer, shown: Shown(timer: true)))
        #expect(!ClockPillCover.covers(.timer, shown: Shown(stopwatch: true)))
        #expect(ClockPillCover.covers(.other, shown: Shown(stopwatch: true)))
        // A timer that's over, its time no longer named.
        #expect(ClockPillCover.covers(.other, shown: Shown(timer: true)))
        #expect(!ClockPillCover.covers(.other, shown: Shown()))
        #expect(!ClockPillCover.covers(.alarm, shown: Shown(timer: true, stopwatch: true)))
    }

    @Test("A timer that rang keeps its identifier in Clock, which its card in the menu bar is found by")
    func identifier() {
        let timer: [String: Any] = ["MTTimerFiredDate": Date.now, "MTTimerDuration": 180.0, "MTTimerID": "380F683F-DDE6-477A-BEDF-B774E203A42A"]
        #expect(ClockActivity.lastRung(in: [["$MTTimer": timer]])?.id == "380F683F-DDE6-477A-BEDF-B774E203A42A")
        #expect(!ClockActivity.isTimer("not a timer"))
    }

    @Test("The card of a timer that ends is covered under its pill, as wide as its window, on its display")
    func cardCovered() {
        let display = CGRect(x: -1512, y: 458, width: 1512, height: 982)
        // As the card opened there: its window at (-623, 492), 408 wide, the card in its middle.
        let area = ClockPillCover.cardArea(under: CGRect(x: -450, y: 462, width: 63, height: 24), on: display, menuBarHeight: 33)
        #expect(area.contains(CGRect(x: -623, y: 492, width: 408, height: 120)))
        #expect(area.minY == 491)
        // Near the display's edge, where it'd be kept on it.
        let edge = ClockPillCover.cardArea(under: CGRect(x: -80, y: 462, width: 63, height: 24), on: display, menuBarHeight: 33)
        #expect(edge.maxX == 0 && edge.minX == -408)
    }

    @Test("While a cover's up, the notch is above it, then back where it was")
    func notchAboveCovers() {
        _ = NSApplication.shared
        let panel = NotchPanel(frame: CGRect(x: 0, y: -4000, width: 10, height: 10))
        let target = NotchPanel(frame: .zero)
        target.isTouchTarget = true
        defer { for window in [panel, target] { window.close() } }
        let resting = panel.level.rawValue
        #expect(target.level.rawValue == resting - 1)
        NotchPanel.overCovers(true)
        defer { NotchPanel.overCovers(false) }
        #expect(panel.level.rawValue > Cover.level && target.level.rawValue > Cover.level && target.level < panel.level)
        // Made while one's up, as a display connects.
        let late = NotchPanel(frame: .zero)
        #expect(late.level == panel.level)
        late.close()
        NotchPanel.overCovers(false)
        #expect(panel.level.rawValue == resting && target.level.rawValue == resting - 1)
    }
}
