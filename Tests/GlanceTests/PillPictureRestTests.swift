//
//  PillPictureRestTests.swift
//  GlanceTests
//
//  Created by Gaty on 20/12/2026.
//

import Foundation
import Testing

@testable import Glance

/// A covered pill is pictured five times a second only while what's behind it moves: over a still
/// wallpaper, every ten seconds. Through a call, the share's and the microphone's covers on two
/// displays took ten pictures a second, and macOS's privacy indicators kept a whole core busy with
/// them (2026-12-20).
@Suite("Pictures of what's behind a pill")
struct PillPictureRestTests {
    @Test("Rest once two in a row are alike, and come soon again once they differ")
    func rests() {
        let wallpaper = Data([1, 2, 3, 4]), moved = Data([1, 2, 3, 5])
        #expect(PillPicture.pause(after: wallpaper, last: nil) == PillPicture.every)
        #expect(PillPicture.pause(after: wallpaper, last: wallpaper) == PillPicture.rest)
        #expect(PillPicture.pause(after: moved, last: wallpaper) == PillPicture.every)
        // A picture that couldn't be read is never taken for the one before.
        #expect(PillPicture.pause(after: nil, last: nil) == PillPicture.every)
        #expect(PillPicture.rest >= .seconds(10))
    }
}
