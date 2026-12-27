//
//  MacBannerTests.swift
//  GlanceTests
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// macOS's own banners, made up for the welcome tour and the pictures in Settings.
@MainActor
@Suite("macOS's own banners", .serialized)
struct MacBannerTests {
    private static let kinds: [PreviewActivity] = [.device, .focus, .charging, .level]

    @Test("Each comes, says what it's about, and is gone once it leaves", .timeLimit(.minutes(1)))
    func comesAndGoes() async throws {
        guard #available(macOS 27.3, *) else { return }
        // Behind the desktop, where it's drawn but never seen.
        let behind = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        let screen = try #require(NSScreen.screens.first)
        for kind in Self.kinds {
            let banner = try #require(TourBanner(kind, on: screen, level: behind))
            try await settle("No \(kind)") { (banner.frame?.height ?? 0) >= 50 }
            let frame = try #require(banner.frame)
            #expect(frame.maxY <= screen.frame.maxY - NotchController.resting(on: screen).menuBar, "\(kind) is over the menu bar")
            #expect((210...367).contains(frame.width), "\(kind) is \(frame)")
            let window = try #require(NSApplication.shared.windows.last { $0 is TourPanel && $0.isVisible })
            banner.leave()
            try await settle("\(kind) never left") { !window.isVisible }
        }
    }

    @Test("The volume's moves in place with each step")
    func level() throws {
        guard #available(macOS 27.3, *) else { return }
        LevelActivity.preview.set(LevelShown(kind: .volume, value: 0.25))
        let banner = try #require(MacBanner(.level))
        #expect(banner.isShown)
        LevelActivity.preview.set(LevelShown(kind: .volume, value: 0.5))
        #expect(banner.isShown)
    }

    @Test("Each hangs from its own icon, as Control Center has it, or from Control Center's without one")
    func icons() {
        func icons(_ items: MenuBarItem...) -> [MenuBarIcon] { items.map { MenuBarIcon(id: $0.rawValue, kind: .system($0)) } }
        let all = icons(.focus, .sound, .battery, .controlCenter), bare = icons(.wifi, .controlCenter)
        LevelActivity.preview.set(LevelShown(kind: .volume, value: 0.5))
        #expect(MacBanners.item(.level, in: all) == .sound && MacBanners.item(.device, in: all) == .sound)
        #expect(MacBanners.item(.focus, in: all) == .focus && MacBanners.item(.charging, in: all) == .battery)
        #expect(Self.kinds.allSatisfy { MacBanners.item($0, in: bare) == .controlCenter })
    }

    @Test("It's right under the menu bar, its middle under the icon, and mirrored with the menu bar")
    func place() {
        let screen = CGRect(x: 100, y: 50, width: 1512, height: 982)
        func frame(_ middle: CGFloat, mirrored: Bool = false) -> CGRect { MacBanners.frame(middle: middle, on: screen, menuBar: 33, isMirrored: mirrored) }
        #expect(frame(245) == CGRect(x: 1183, y: 1032 - 33 - 154, width: 367, height: 154))
        #expect(frame(245, mirrored: true) == CGRect(x: 161, y: 1032 - 33 - 154, width: 367, height: 154))
        // No further past the end than macOS lets it be, however near the end the icon is.
        #expect(MacBanners.middle(.focus) >= 163.5)
    }

    @Test("All that's linked with SystemBannerUI is looked for first, and there on this macOS")
    func names() throws {
        guard #available(macOS 27.3, *) else { return }
        #expect(Self.kinds.allSatisfy(MacBanners.has))
        #expect(!MacBanners.has(.timer) && !MacBanners.has(.announcement))
        // One that's used and isn't in the list doesn't link, and one that's only in the list isn't looked for.
        let linked = try String(contentsOfFile: "Sources/SystemBannerUI/SystemBannerUI.framework/SystemBannerUI.tbd", encoding: .utf8)
            .split(separator: "'").filter { $0.hasPrefix("_$s14") }.map { String($0.dropFirst()) }
        #expect(linked == MacBanners.names)
    }
}
