//
//  OwnListenersTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import Testing
@testable import Glance

/// Only Glance itself hears the Mac's sound, brightness and playback keys, and its swipes: they'd wait
/// for a test that's busy.
@MainActor
struct OwnListenersTests {
    @Test("Tests never listen to the Mac's own keys and swipes")
    func neverListens() { #expect(!NotchSwipes.isGlance) }
}
