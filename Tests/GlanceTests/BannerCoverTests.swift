//
//  BannerCoverTests.swift
//  GlanceTests
//
//  Created by Gaty on 04/12/2026.
//

import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import Testing

@testable import Glance

@Suite("Covering macOS's banners on macOS 27.3")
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

    /// Lines as audioaccessoryd and Control Center logged them on 2026-12-09.
    private static let lines = (
        connected: "PostingBanner: Type Connected, Name Airpods Pro, Addr 40:B3:FA:59:91:4A, PID 0x2024, Timeout 4.000",
        budsLow: "Low Battery banner: DA 40:B3:FA:59:91:4A, PID 8228, Col 0, Name 'Airpods Pro', Battery 20% (Right)",
        caseLow: "Low Battery banner: DA 40:B3:FA:59:91:4A, PID 8228, Col 0, Name 'Airpods Pro', Battery 10% (Case)",
        shownConnected:
            "Did activate assertion for SmartRoutingSystemBannerContent(event: connected, title: Airpods Pro, message: Connected, batteryLevel: Optional(SystemBannerBatteryLevel(level: 0.55, low: false)))",
        shownCaseLow:
            "Did activate assertion for SmartRoutingSystemBannerContent(event: lowBattery, title: Airpods Pro, message: Case Low Battery, batteryLevel: Optional(SystemBannerBatteryLevel(level: 0.1, low: true)))",
        focus: "Did activate assertion for FocusModeSystemBannerContent(activity.name: Reduce Interruptions, isOn: false)",
        volume: "Did activate assertion for VolumeSystemBannerContent(value: 0.6875, range: 0.0...1.0, isEnabled: true)",
        brightness: "Did activate assertion for DisplayBrightnessSystemBannerContent(value: 0.5625, range: 0.0...1.0, isEnabled: true)",
        listening:
            "Did activate assertion for ListeningModeSystemBannerContent(mode: transparency, title: Airpods Pro, batteryLevel: Optional(SystemBannerBatteryLevel(level: 0.96, low: false)))"
    )

    @Test("AirPods or their case running low are said to come by audioaccessoryd, with the device's name")
    func lowBatteryName() {
        #expect(BannerCover.lowBatteryName(Self.lines.budsLow) == "Airpods Pro")
        #expect(BannerCover.lowBatteryName(Self.lines.caseLow) == "Airpods Pro")
        #expect(BannerCover.lowBatteryName("Low Battery banner: DA 00:11, PID 8228, Col 0, Name 'Sam's AirPods', Battery 9% (Left)") == "Sam's AirPods")
        #expect(BannerCover.lowBatteryName("Low battery banner queued for device: [40:B3:FA:59:91:4A] Airpods Pro") == nil)
        #expect(BannerCover.lowBatteryName("Low Battery notification icon 'Banner-PID-8212' found for pid: 8228") == nil)
    }

    @Test("Each banner the notch says too is told from its line, whichever says it first")
    func announced() {
        let device = BannerCover.announced(Self.lines.connected)
        #expect(device?.banner == .device && device?.name == "Airpods Pro")
        #expect(BannerCover.announced(Self.lines.budsLow)?.banner == .device)
        #expect(BannerCover.announced(Self.lines.caseLow)?.name == "Airpods Pro")
        let shown = BannerCover.announced(Self.lines.shownCaseLow)
        #expect(shown?.banner == .device && shown?.name == "Airpods Pro")
        #expect(BannerCover.announced(Self.lines.shownConnected)?.banner == .device)
        let focus = BannerCover.announced(Self.lines.focus)
        #expect(focus?.banner == .focus && focus?.name == "Reduce Interruptions")
        #expect(BannerCover.announced("Did activate assertion for LowBatterySystemBannerContent(level: 0.1)")?.banner == .lowBattery)
        #expect(BannerCover.announced(Self.lines.volume)?.banner == .level)
        #expect(BannerCover.announced(Self.lines.brightness)?.banner == .level)
        #expect(BannerCover.announced("Did activate assertion for KeyboardBrightnessSystemBannerContent(value: 1.0, range: 0.0...1.0, isEnabled: true)")?.banner == .level)
    }

    @Test("Each press of the sound's or the brightness's keys keeps its banner covered, and nothing else does")
    func renews() {
        #expect(BannerCover.renews("Did present banner of type VolumeSystemBannerContent: true"))
        #expect(BannerCover.renews("Did present banner of type DisplayBrightnessSystemBannerContent: true"))
        #expect(BannerCover.renews("Did present banner of type KeyboardBrightnessSystemBannerContent: true"))
        #expect(!BannerCover.renews("Did present banner of type VolumeSystemBannerContent: false"))
        #expect(!BannerCover.renews("Did present banner of type FocusModeSystemBannerContent: true"))
        #expect(!BannerCover.renews(Self.lines.volume))
    }

    @Test("Every banner is covered: those asking for something, and kinds the notch has nothing for")
    func everyBanner() {
        let reverse = BannerCover.announced("PostingBanner: Type Reverse, Name Airpods Pro, Addr 00:11, PID 0x2024, Timeout 8.000")
        #expect(reverse?.banner == .device && reverse?.name == "Airpods Pro")
        let move = BannerCover.announced("Did activate assertion for SmartRoutingSystemBannerContent(event: reverseRoute, title: Airpods Pro, message: Move to Mac)")
        #expect(move?.banner == .device && move?.name == "Airpods Pro")
        let listening = BannerCover.announced(Self.lines.listening)
        #expect(listening?.banner == .device && listening?.name == "Airpods Pro")
        let unknown = BannerCover.announced("Did activate assertion for GameControllerSystemBannerContent(title: Controller)")
        #expect(unknown != nil && unknown?.banner == nil && unknown?.name == "GameController")
        // What isn't a banner said to come.
        for line in [
            "Did present banner of type FocusModeSystemBannerContent: true", "Did present banner of type VolumeSystemBannerContent: true",
            "Did activate assertion for MenuBarVisibility(reason: fullScreen)",
        ] {
            #expect(BannerCover.announced(line) == nil)
        }
    }

    @Test("Each kind's banner is covered where the notch shows it, and left to show where the menu bar does, switched either way and back")
    func covers() throws {
        let name = "BannerCoverTests.covers"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: Preferences.notchEnabled)
        let kinds: [(key: String, banner: MenuBarBanners.Banner)] = [
            (Preferences.activityDevices, .device), (Preferences.activityLowBattery, .lowBattery), (Preferences.activityFocus, .focus), (Preferences.activityLevels, .level),
        ]
        func covered() -> [Bool] { kinds.map { BannerCover.covers($0.banner, defaults: defaults, atBench: false) } + [BannerCover.covers(nil, defaults: defaults)] }
        for _ in 0..<2 {
            LiveActivityPlace.choose(.notch, in: defaults)
            #expect(covered() == [true, true, true, true, true])
            LiveActivityPlace.choose(.menuBar, in: defaults)
            #expect(covered() == [false, false, false, false, false])
        }
        // Each on its own, with Custom; one the notch has nothing for stays covered.
        LiveActivityPlace.choose(.custom, in: defaults)
        for (index, kind) in kinds.enumerated() {
            LiveActivityPlace.setCustom(.menuBar, for: [kind.key], in: defaults)
            #expect(covered() == (0..<5).map { $0 != index })
            // Hidden, it shows nowhere.
            LiveActivityPlace.setCustom(.hide, for: [kind.key], in: defaults)
            #expect(covered() == [true, true, true, true, true])
            LiveActivityPlace.setCustom(.notch, for: [kind.key], in: defaults)
            #expect(covered() == [true, true, true, true, true])
        }
        defaults.set(false, forKey: Preferences.notchEnabled)
        #expect(covered() == [false, false, false, false, false])
    }

    @Test("A banner is known by its identifier as by Control Center's line for it, so both follow the same choice")
    func kinds() {
        for (identifier, kind) in [
            ("volume-system-banner", MenuBarBanners.Banner.level), ("display-brightness-system-banner", .level), ("keyboard-brightness-system-banner", .level),
            ("smart-routing-system-banner", .device), ("listening-mode-system-banner", .device), ("low-battery-system-banner", .lowBattery),
            (FocusBannerSnapshot.identifier, .focus),
        ] {
            #expect(BannerCover.kind(of: identifier) == kind, "\(identifier)")
        }
        #expect(BannerCover.kind(of: "game-controller-system-banner") == nil)
    }

    @Test("The log is asked for each line a banner is said to come by, and nothing else")
    func predicate() {
        let predicate = NSPredicate(format: BannerCover.predicate)
        func matches(_ process: String, _ message: String) -> Bool { predicate.evaluate(with: ["process": process, "eventMessage": message]) }
        #expect(matches("audioaccessoryd", Self.lines.connected))
        #expect(matches("audioaccessoryd", Self.lines.caseLow))
        #expect(matches("ControlCenter", Self.lines.focus))
        #expect(matches("ControlCenter", Self.lines.volume))
        #expect(!matches("audioaccessoryd", "Low battery banner queued for device: [40:B3:FA:59:91:4A] Airpods Pro"))
        #expect(matches("ControlCenter", "Did present banner of type VolumeSystemBannerContent: true"))
        #expect(matches("ControlCenter", "Did present banner of type KeyboardBrightnessSystemBannerContent: true"))
        #expect(!matches("ControlCenter", "Did present banner of type FocusModeSystemBannerContent: true"))
        #expect(!matches("MenuBarAgent", Self.lines.focus))
    }

    @Test("A banner is covered only while the notch and its live activity are on")
    func hides() throws {
        let name = "BannerCoverTests.hides"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: Preferences.notchEnabled)
        for (key, banner) in [
            (Preferences.activityDevices, MenuBarBanners.Banner.device), (Preferences.activityLowBattery, .lowBattery), (Preferences.activityFocus, .focus),
            (Preferences.activityLevels, .level),
        ] {
            defaults.set(false, forKey: key)
            #expect(!MenuBarBanners.hides(banner, defaults: defaults, atBench: false))
            defaults.set(true, forKey: key)
            #expect(MenuBarBanners.hides(banner, defaults: defaults, atBench: false))
        }
        // At the bench what's tried is shown, so devices', a low battery's and Focus's banners stay
        // hidden with their switches off.
        defaults.set(false, forKey: Preferences.activityDevices)
        defaults.set(false, forKey: Preferences.activityFocus)
        #expect(MenuBarBanners.hides(.device, defaults: defaults, atBench: true))
        #expect(MenuBarBanners.hides(.focus, defaults: defaults, atBench: true))
        #expect(!MenuBarBanners.hides(.level, defaults: defaults, atBench: true))
        defaults.set(false, forKey: Preferences.notchEnabled)
        for banner in BannerCover.banners {
            #expect(!MenuBarBanners.hides(banner, defaults: defaults, atBench: true))
        }
    }

    @Test("What ScreenCaptureKit knew before the display woke names no display, so it's asked again")
    func staleDisplays() {
        let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(BannerCover.displayIndex(at: display, among: []) == nil)
        #expect(BannerCover.displayIndex(at: display, among: [Self.main]) == nil)
        #expect(BannerCover.displayIndex(at: display, among: [Self.main, CGRect(x: 0.2, y: 0, width: 1511.6, height: 982)]) == 1)
        #expect(BannerCover.askings > 1)
    }

    @Test("The menu bar's app left out is the one running now, or any of its name when that's not known")
    func menuBarApp() {
        let apps: [(bundle: String, pid: pid_t)] = [("com.apple.controlcenter", 676), ("com.apple.MenuBarAgent", 512), ("com.apple.MenuBarAgent", 646)]
        #expect(BannerCover.menuBarAppIndex(among: apps, running: 646) == 2)
        #expect(BannerCover.menuBarAppIndex(among: apps, running: 900) == nil)
        #expect(BannerCover.menuBarAppIndex(among: apps, running: nil) == 1)
        #expect(BannerCover.menuBarAppIndex(among: [("com.apple.controlcenter", 676)], running: 646) == nil)
    }

    /// The menu bar's app running, and Screen Recording to ask ScreenCaptureKit with.
    static var canAsk: Bool {
        CGPreflightScreenCaptureAccess() && !NSRunningApplication.runningApplications(withBundleIdentifier: BannerCover.menuBarAgent).isEmpty
    }

    /// Asked for windows on the screen only, ScreenCaptureKit knew no menu bar app on 2026-12-09
    /// while no banner showed, and every cover showed the banner.
    @Test("ScreenCaptureKit, as asked, knows the menu bar's app, banner or not", .enabled(if: BannerCoverTests.canAsk))
    func menuBarAppKnown() async throws {
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: BannerCover.menuBarAgent).first?.processIdentifier
        let content = try await BannerCover.askContent()
        #expect(BannerCover.menuBarAppIndex(among: content.applications.map { ($0.bundleIdentifier, $0.processID) }, running: pid) != nil)
    }

    @Test("Expected from the first of the menu bar's items to the display's edge, and in the middle")
    func expectedPlaces() {
        // Seen under Sound at 13:54 and in the middle at 14:01, on 2026-12-04.
        let places = BannerCover.expected(items: [Self.sound], displays: [Self.main, Self.builtIn], menuBarHeight: Self.menuBar)
        #expect(places == [CGRect(x: 1891, y: 30, width: 2304 - 1891, height: 151), CGRect(x: 968, y: 30, width: 367, height: 151)])
    }

    /// The menu bar's items as they were on 2026-12-12: the sound's banner hung at x 1086, and the
    /// brightness's and a Focus's hang under Control Center, past the display's edge.
    @Test("Every item's banner is covered from the start, those past the display's edge too")
    func underEachItem() {
        let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let items = [(1221.0, 22.0), (1259, 22), (1297, 26), (1339, 26), (1381, 111)].map { CGRect(x: $0.0, y: 5.5, width: $0.1, height: 22) }
        let places = BannerCover.expected(items: items, displays: [display], menuBarHeight: { _ in 33 })
        let strip = CGRect(x: 0, y: 33, width: 1512, height: 153)
        for item in items {
            let banner = CGRect(x: (item.midX - 183.5).rounded(.down), y: 33, width: 367, height: 154)
            #expect(BannerCover.isBanner(banner, in: strip))
            let onDisplay = banner.intersection(CGRect(x: 0, y: 33, width: 1512, height: 151))
            #expect(places.contains { $0.contains(onDisplay) })
        }
    }

    @Test("Under an item near the display's edge, the places covered stay on the display")
    func nearTheEdge() {
        let item = CGRect(x: 2280, y: 0, width: 22, height: 26)
        let places = BannerCover.expected(items: [item], displays: [Self.main], menuBarHeight: Self.menuBar)
        #expect(places.first == CGRect(x: 2304 - 367, y: 30, width: 367, height: 151))
    }

    @Test("Items on the built-in display: expected there, under its taller menu bar")
    func otherDisplay() {
        let sound = CGRect(x: -400, y: 458, width: 22, height: 28)
        let places = BannerCover.expected(items: [sound], displays: [Self.main, Self.builtIn], menuBarHeight: Self.menuBar)
        #expect(places.allSatisfy { $0.minY == 490 && Self.builtIn.contains($0) })
        #expect(places.count == 2)
    }

    @Test("The brightness's banner is covered on the Mac's own display whichever is in focus; others where the menu bar is")
    func brightnessOnItsOwnDisplay() {
        let displays = [Self.main, Self.builtIn]
        #expect(BannerCover.ownDisplay(for: LevelKind.display.rawValue, among: displays, builtIn: Self.builtIn) == Self.builtIn)
        #expect(BannerCover.ownDisplay(for: LevelKind.volume.rawValue, among: displays, builtIn: Self.builtIn) == nil)
        #expect(BannerCover.ownDisplay(for: LevelKind.keyboard.rawValue, among: displays, builtIn: Self.builtIn) == nil)
        #expect(BannerCover.ownDisplay(for: "AirPods Pro", among: displays, builtIn: Self.builtIn) == nil)
        // Alone, or with its lid closed, it's wherever the menu bar is.
        #expect(BannerCover.ownDisplay(for: LevelKind.display.rawValue, among: [Self.builtIn], builtIn: Self.builtIn) == nil)
        #expect(BannerCover.ownDisplay(for: LevelKind.display.rawValue, among: [Self.main], builtIn: nil) == nil)
    }

    /// The user, 2026-12-18: banners "render without being hidden multiple times on both monitors".
    @Test("A banner the menu bar puts where it chooses is covered on every display, the likely one first")
    func everyDisplay() {
        let displays = [Self.main, Self.builtIn]
        #expect(BannerCover.displaysCovered(own: nil, guess: Self.builtIn, among: displays) == [Self.builtIn, Self.main])
        #expect(BannerCover.displaysCovered(own: nil, guess: Self.main, among: displays) == [Self.main, Self.builtIn])
        #expect(BannerCover.displaysCovered(own: Self.builtIn, guess: Self.main, among: displays) == [Self.builtIn])
        #expect(BannerCover.displaysCovered(own: nil, guess: Self.main, among: [Self.main]) == [Self.main])
        #expect(BannerCover.displaysCovered(own: nil, guess: nil, among: []).isEmpty)
    }

    /// On 2026-12-16, with the other display in focus, the brightness's banner hung at x -351 on the
    /// Mac's own display, under Control Center as far from its right edge as on the other's.
    @Test("The menu bar's items on another display are as far from its right edge")
    func itemsOnAnotherDisplay() {
        let controlCenter = CGRect(x: 2304 - 179, y: 0, width: 22, height: 26)
        let moved = BannerCover.items([controlCenter], from: Self.main, to: Self.builtIn)
        #expect(moved == [CGRect(x: -179, y: 458, width: 22, height: 26)])
        let places = BannerCover.expected(items: moved, displays: [Self.builtIn], menuBarHeight: Self.menuBar)
        #expect(places.first == CGRect(x: -367, y: 490, width: 367, height: 151))
        #expect(BannerCover.items([controlCenter], from: Self.main, to: Self.main) == [controlCenter])
    }

    @Test("Without any item, only the middle of the menu bar's display")
    func noItems() {
        let places = BannerCover.expected(items: [], displays: [Self.main, Self.builtIn], menuBarHeight: Self.menuBar)
        #expect(places == [CGRect(x: 968, y: 30, width: 367, height: 151)])
    }

    @Test("Only a window hanging from the menu bar in the strip is the banner")
    func banner() {
        let strip = CGRect(x: 0, y: 30, width: 2304, height: 153)
        #expect(BannerCover.isBanner(CGRect(x: 1891, y: 30, width: 367, height: 151), in: strip))
        // Moved out of sight for a moment, a menu bar, a Live Activity's tall window, or another display's.
        #expect(!BannerCover.isBanner(CGRect(x: -20000, y: -20000, width: 367, height: 151), in: strip))
        #expect(!BannerCover.isBanner(CGRect(x: 0, y: 0, width: 2304, height: 30), in: strip))
        #expect(!BannerCover.isBanner(CGRect(x: 903, y: 34, width: 408, height: 960), in: strip))
        #expect(!BannerCover.isBanner(CGRect(x: 2200, y: 30, width: 367, height: 151), in: strip))
    }

    @Test("A banner up already as one's said to come is found, and one moved aside once it's back")
    func upAlready() {
        let strip = CGRect(x: 0, y: 33, width: 1512, height: 153)
        let menuBar: (id: CGWindowID, frame: CGRect) = (1, CGRect(x: 0, y: 0, width: 1512, height: 33))
        let activity: (id: CGWindowID, frame: CGRect) = (2, CGRect(x: 500, y: 33, width: 408, height: 140))
        let place = CGRect(x: 1086, y: 33, width: 367, height: 154)
        let up: (id: CGWindowID, frame: CGRect) = (3, place)
        var banners = BannerCover.Banners(before: [menuBar, activity, up], strip: strip)
        #expect(banners.read([menuBar, activity, up]).new == [place])
        let aside: (id: CGWindowID, frame: CGRect) = (3, CGRect(x: -20000, y: -20000, width: 367, height: 154))
        banners = BannerCover.Banners(before: [menuBar, activity, aside], strip: strip)
        #expect(banners.read([menuBar, activity, aside]).new.isEmpty)
        let back = banners.read([menuBar, activity, up])
        #expect(back.new == [place] && back.showing)
    }

    @Test("The menu bar's own count says a banner's up, and nothing else does")
    func up() {
        let line =
            #"Active system banner assertions did update [1]: [MenuBarCore.SystemBannerServerAssertion(id: systemBannerId(904602B5), creationTime: 50470054272583, attachedItemID: Optional(ccItemId(85A18919)), kind: systemBannerKind(1), accessibilityIdentifier: Optional("volume-system-banner"), triggerSource: MenuBarCore.AlertTriggerSource.userInitiated)]"#
        let up = BannerCover.up(line)
        #expect(up?.name == "volume-system-banner" && up?.banner == .level)
        #expect(BannerCover.up("Active system banner assertions did update [2]: [something new]")?.name == "a banner")
        #expect(BannerCover.up("Active system banner assertions did update [0]: []") == nil)
        #expect(BannerCover.up("Releasing kept-alive system banner: C321F5D6") == nil)
        #expect(BannerCover.up("Lifetime monitor says active assertions changed; monitor=0x7711106880")?.banner == .focus)
        let predicate = NSPredicate(format: BannerCover.predicate)
        #expect(predicate.evaluate(with: ["process": "MenuBarAgent", "eventMessage": line]))
        #expect(!predicate.evaluate(with: ["process": "MenuBarAgent", "eventMessage": "Releasing kept-alive system banner: C321F5D6"]))
        #expect(predicate.evaluate(with: ["process": "donotdisturbd", "eventMessage": "Lifetime monitor says active assertions changed; monitor=0x7711106880"]))
    }

    @Test("A press of the sound's or the brightness's keys is told from its release and from other keys")
    func levelKeys() {
        for key in [0, 1, 2, 3, 7, 21, 22, 23] {
            #expect(LevelKeys.presses(subtype: 8, data: key << 16 | 0xA00))
            #expect(!LevelKeys.presses(subtype: 8, data: key << 16 | 0xB00))
        }
        // Play, and another kind of event.
        #expect(!LevelKeys.presses(subtype: 8, data: 16 << 16 | 0xA00))
        #expect(!LevelKeys.presses(subtype: 1, data: 0xA00))
        // Each told by the level it changes.
        #expect([0, 1, 7].allSatisfy { LevelKeys.pressed(subtype: 8, data: $0 << 16 | 0xA00) == .volume })
        #expect([2, 3].allSatisfy { LevelKeys.pressed(subtype: 8, data: $0 << 16 | 0xA00) == .display })
        #expect([21, 22, 23].allSatisfy { LevelKeys.pressed(subtype: 8, data: $0 << 16 | 0xA00) == .keyboard })
    }

    /// The menu bar's "AV" Live Activity, which shows macOS's capture pill, as Control Center logs
    /// it opening for an app since a moment, to the second.
    private static func pillSessions(since start: Date) throws -> [String] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = [
            "show", "--style", "compact", "--start", formatter.string(from: start), "--predicate", #"process == "ControlCenter" AND category == "audioVideoLA""#,
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter {
            $0.contains("Updating menu bar session bundle IDs; [\"")
        }
    }

    /// Streamed, the cover put macOS's capture pill in the menu bar beside every banner it covered
    /// (the user saw it on 2026-12-10 as AirPods connected): Control Center opened its "AV" Live
    /// Activity for Glance 60 ms after the stream started, and the pill showed about 0.3 s in.
    @Test("The cover's pictures put no capture pill in the menu bar", .enabled(if: BannerCoverTests.canAsk))
    @MainActor
    func noCapturePill() async throws {
        let start = Date()
        let pictures = await BannerCover.pictureStrip(for: .seconds(2))
        #expect(pictures >= 5)
        try await Task.sleep(for: .milliseconds(500))
        #expect(try Self.pillSessions(since: start).isEmpty)
    }

    /// As AirPods connected on 2026-12-10, their listening mode's banner came first, and their
    /// Connected banner took its place 200 ms later, at the same spot; the menu bar itself, and an old
    /// window, aren't banners.
    @Test("A banner taking another's place keeps the cover up, and is covered too")
    func bannerTakingAnothersPlace() {
        let strip = CGRect(x: 0, y: 33, width: 1512, height: 153)
        let menuBar: (id: CGWindowID, frame: CGRect) = (10, CGRect(x: 0, y: 0, width: 1512, height: 33))
        let old: (id: CGWindowID, frame: CGRect) = (11, CGRect(x: 1083, y: 33, width: 367, height: 154))
        let listening: (id: CGWindowID, frame: CGRect) = (20, CGRect(x: 1083, y: 33, width: 367, height: 154))
        let connected: (id: CGWindowID, frame: CGRect) = (21, CGRect(x: 1083, y: 33, width: 367, height: 154))
        var banners = BannerCover.Banners(existing: [menuBar.id, old.id], strip: strip, known: [listening.id])
        var read = banners.read([menuBar, old, listening])
        #expect(read.new.isEmpty && read.showing)
        read = banners.read([menuBar, old, listening, connected])
        #expect(read.new == [connected.frame] && read.showing)
        read = banners.read([menuBar, old, connected])
        #expect(read.new.isEmpty && read.showing)
        read = banners.read([menuBar, old])
        #expect(read.new.isEmpty && !read.showing)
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
