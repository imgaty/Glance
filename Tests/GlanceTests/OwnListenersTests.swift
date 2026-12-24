//
//  OwnListenersTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import Testing
@testable import Glance

/// Only Glance itself listens to the Mac's keys and swipes: tests that did sat in front of what the
/// user typed.
@MainActor
struct OwnListenersTests {
    @Test("Tests never listen to the Mac's own keys and swipes")
    func neverListens() { #expect(!NotchSwipes.isGlance) }
}
