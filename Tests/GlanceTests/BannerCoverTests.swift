//
//  BannerCoverTests.swift
//  GlanceTests
//
//  Created by Gaty on 04/12/2026.
//

import CoreGraphics
import Testing

@testable import Glance

@Suite("Covering macOS's AirPods banner on macOS 27.3")
struct BannerCoverTests {
    /// The displays on 2026-12-04: a 2304 by 1296 point main display with a 30 point menu bar, and the
    /// built-in one to its left, lower, with a 32 point one.
    private static let main = CGRect(x: 0, y: 0, width: 2304, height: 1296)
    private static let builtIn = CGRect(x: -1512, y: 458, width: 1512, height: 982)
    private static func menuBar(_ display: CGRect) -> CGFloat { display == builtIn ? 32 : 30 }
    /// The Sound item as Accessibility gave it, its frame stopping short of the menu bar's bottom.
    private static let sound = CGRect(x: 2064, y: 0, width: 22, height: 26)

    @Test("audioaccessoryd's line gives the banner's kind and the device")
    func posted() {
        let line = "PostingBanner: Type Connected, Name Airpods Pro, Addr 40:B3:FA:59:91:4A, PID 0x2024, Timeout 4.000"
        let posted = BannerCover.posted(line)
        #expect(posted?.type == "Connected")
        #expect(posted?.name == "Airpods Pro")
        #expect(BannerCover.posted("PostingBanner: Action connect") == nil)
        #expect(BannerCover.posted("Posting first banner upon inEar") == nil)
    }

    @Test("A name with commas in it is read up to the address")
    func nameWithCommas() {
        let posted = BannerCover.posted("PostingBanner: Type Connected, Name Sam's AirPods, Pro, Addr 00:11, PID 0x2024, Timeout 4.000")
        #expect(posted?.name == "Sam's AirPods, Pro")
    }

    @Test("Expected under the Sound item and in the middle, where it was seen at 13:54 and 14:01")
    func expectedPlaces() {
        let places = BannerCover.expected(sound: Self.sound, displays: [Self.main, Self.builtIn], menuBarHeight: Self.menuBar)
        #expect(places == [CGRect(x: 1891, y: 30, width: 367, height: 151), CGRect(x: 968, y: 30, width: 367, height: 151)])
    }

    @Test("Under a Sound item near the display's edge, the banner stays on the display")
    func nearTheEdge() {
        let sound = CGRect(x: 2280, y: 0, width: 22, height: 26)
        let places = BannerCover.expected(sound: sound, displays: [Self.main], menuBarHeight: Self.menuBar)
        #expect(places.first == CGRect(x: 2304 - 367, y: 30, width: 367, height: 151))
    }

    @Test("Sound on the built-in display: expected there, under its taller menu bar")
    func otherDisplay() {
        let sound = CGRect(x: -400, y: 458, width: 22, height: 28)
        let places = BannerCover.expected(sound: sound, displays: [Self.main, Self.builtIn], menuBarHeight: Self.menuBar)
        #expect(places.allSatisfy { $0.minY == 490 && Self.builtIn.contains($0) })
        #expect(places.count == 2)
    }

    @Test("Without the Sound item, only the middle of the menu bar's display")
    func noSound() {
        let places = BannerCover.expected(sound: nil, displays: [Self.main, Self.builtIn], menuBarHeight: Self.menuBar)
        #expect(places == [CGRect(x: 968, y: 30, width: 367, height: 151)])
    }

    @Test("Only a window hanging from the menu bar in the strip is the banner")
    func banner() {
        let strip = CGRect(x: 0, y: 30, width: 2304, height: 153)
        #expect(BannerCover.isBanner(CGRect(x: 1891, y: 30, width: 367, height: 151), in: strip))
        // Moved out of sight for a moment, a menu bar, or a Live Activity's tall window.
        #expect(!BannerCover.isBanner(CGRect(x: -20000, y: -20000, width: 367, height: 151), in: strip))
        #expect(!BannerCover.isBanner(CGRect(x: 0, y: 0, width: 2304, height: 30), in: strip))
        #expect(!BannerCover.isBanner(CGRect(x: 903, y: 34, width: 408, height: 960), in: strip))
    }
}
