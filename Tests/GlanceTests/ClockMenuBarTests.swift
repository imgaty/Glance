//
//  ClockMenuBarTests.swift
//  GlanceTests
//
//  Created by Gaty on 19/12/2026.
//

import Foundation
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
}
