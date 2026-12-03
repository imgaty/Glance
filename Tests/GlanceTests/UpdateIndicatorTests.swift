//
//  UpdateIndicatorTests.swift
//  GlanceTests
//
//  Created by Gaty on 03/12/2026.
//

import Testing

@testable import Glance

/// A new version found and not yet installed: the menu reads Update… with a dot, and the version is
/// kept only while it's newer than the one running.
@MainActor
@Suite("Update indicator")
struct UpdateIndicatorTests {
    @Test("A found version waits only while it's newer than the one running")
    func waiting() {
        #expect(Updater.waiting("3", installed: "2") == "3")
        #expect(Updater.waiting("12", installed: "9") == "12")
        #expect(Updater.waiting("2", installed: "2") == nil)
        #expect(Updater.waiting("1", installed: "2") == nil)
        #expect(Updater.waiting(nil, installed: "2") == nil)
        #expect(Updater.waiting("3", installed: nil) == nil)
    }

    @Test("Check for Updates… reads Update…, with a dot, while a version waits")
    func row() {
        let state = StatusMenuState()
        let plain = StatusMenu.rows(state, canCheck: true).first { $0.action == .checkForUpdates }
        let waiting = StatusMenu.rows(state, canCheck: true, updateWaiting: true).first { $0.action == .checkForUpdates }
        #expect(plain?.title == "Check for Updates…")
        #expect(plain?.dot == false)
        #expect(waiting?.title == "Update…")
        #expect(waiting?.dot == true)
        #expect(StatusMenu.typed("u", in: StatusMenu.rows(state, canCheck: true, updateWaiting: true), from: nil) == .checkForUpdates)
    }
}
