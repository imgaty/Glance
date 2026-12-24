//
//  PillPictureRestTests.swift
//  GlanceTests
//
//  Created by Gaty on 20/12/2026.
//

import CoreGraphics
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
        // The wallpaper alone shows in no pill, so a window's shadow on it is followed sooner.
        #expect(PillPicture.pause(after: wallpaper, last: wallpaper, rest: PillPicture.wallpaperRest) == .seconds(1))
        #expect(PillPicture.pause(after: moved, last: wallpaper, rest: PillPicture.wallpaperRest) == PillPicture.every)
    }

    /// The user, 2026-12-21: recording part of the screen, "it was showing a black square".
    @Test("What's drawn over a cover is left out of its picture, and nothing under it")
    func over() {
        let area = CGRect(x: 1862, y: 0, width: 50, height: 30), screen = CGRect(x: 0, y: 0, width: 2304, height: 1296)
        let above = CoverLevel.value + 1
        func window(_ id: CGWindowID, _ app: pid_t, _ level: Int, _ frame: CGRect) -> BannerCover.Shown {
            BannerCover.Shown(id: id, app: app, level: level, frame: frame)
        }
        // The dimming, an app and the menu bar.
        var windows: [BannerCover.Shown] = [window(1, 10, above, screen), window(2, 11, 0, screen), window(3, 12, 24, screen)]
        // Another app's, with windows on both sides of the cover, and one over another display.
        windows += [window(4, 13, above, screen), window(5, 13, 0, screen), window(6, 14, above, screen.offsetBy(dx: -2304, dy: 0))]
        // Glance's own, and one at the covers' own level.
        windows += [window(7, 99, above, screen), window(8, 15, CoverLevel.value, area)]
        #expect(BannerCover.over(area, among: windows, own: 99).map(\.id) == [1, 4])
        #expect(BannerCover.appsOver(area, among: windows, own: 99) == [10])
        #expect(!BannerCover.shownWindows().isEmpty)
    }
}
