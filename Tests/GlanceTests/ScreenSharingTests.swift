//
//  ScreenSharingTests.swift
//  GlanceTests
//
//  Created by Gaty on 09/12/2026.
//

import AppKit
import SwiftUI
import Testing

@testable import Glance

@MainActor
@Suite("Screen sharing")
struct ScreenSharingTests {
    static let discord = ScreenSharing.App(name: "Discord", bundle: "com.hnc.Discord")
    static let zoom = ScreenSharing.App(name: "zoom.us", bundle: "us.zoom.xos")
    static let glance = "dev.vibe.Glance"

    /// The apps in a list of Control Center's, as Glance reads it.
    static func apps(_ list: String) -> [ScreenSharing.App]? { ScreenSharingWatch.apps(in: SensorAttributions.prefix + list) }

    /// A line as Control Center wrote it on 2026-12-09, Discord sharing the screen in a call while
    /// Glance covered a banner.
    static let line =
        "Sorted active attributions from SystemStatus update: [[scr] Glance (dev.vibe.Glance), [mic] Discord (com.hnc.Discord), "
        + "[aud] Glance (dev.vibe.Glance), [scr] Discord (com.hnc.Discord), [aud] Discord (com.hnc.Discord)]"

    // MARK: Control Center's list

    @Test("Control Center's list is read entry by entry, kind, name and app")
    func parses() throws {
        let attributions = try #require(SensorAttributions.parse(Self.line))
        #expect(attributions.count == 5)
        #expect(attributions[0] == .init(kind: "scr", name: "Glance", bundle: "dev.vibe.Glance"))
        #expect(attributions[3] == .init(kind: "scr", name: "Discord", bundle: "com.hnc.Discord"))
        #expect(SensorAttributions.parse("Sorted active attributions from SystemStatus update: []") == [])
        #expect(SensorAttributions.parse("SystemStatus attributed attribution to com.hnc.Discord, displayName: <private>") == nil)
    }

    @Test("A name with brackets of its own keeps them; the app is the last pair")
    func bracketsInNames() throws {
        let line = "Sorted active attributions from SystemStatus update: [[scr] Meet (Beta) (com.example.meet), [mic] A, B (com.example.ab)]"
        let attributions = try #require(SensorAttributions.parse(line))
        #expect(attributions == [.init(kind: "scr", name: "Meet (Beta)", bundle: "com.example.meet"), .init(kind: "mic", name: "A, B", bundle: "com.example.ab")])
    }

    @Test("A program that isn't an app has no bundle, and the entry after it is read on its own; it shares nothing")
    func noBundle() throws {
        // Read 2026-12-13: a probe picturing the screen as another recorded.
        let line = "Sorted active attributions from SystemStatus update: [[scr] drawn (), [mic] Claude (com.anthropic.claudefordesktop)]"
        let attributions = try #require(SensorAttributions.parse(line))
        #expect(attributions == [.init(kind: "scr", name: "drawn", bundle: ""), .init(kind: "mic", name: "Claude", bundle: "com.anthropic.claudefordesktop")])
        #expect(Self.apps("[[scr] hold (), [scr] Discord (com.hnc.Discord)]") == [Self.discord])
        #expect(Self.apps("[[scr] hold ()]") == [])
    }

    @Test("Listed are the apps using the screen, the camera or the microphone, once each with all they use, as macOS's own panel lists them")
    func listed() {
        // Glance's own picture of the screen, and what it hears, aren't; Discord's three uses are one app.
        #expect(ScreenSharingWatch.apps(in: Self.line) == [.init(name: "Discord", bundle: "com.hnc.Discord", uses: [.screen, .microphone])])
        // As the user's panel had it on 2026-12-23: Glance listening for the call's waveform too.
        #expect(
            Self.apps("[[mic] Discord (com.hnc.Discord), [mic] Glance (dev.vibe.Glance), [aud] Glance (dev.vibe.Glance), [scr] Discord (com.hnc.Discord)]") == [
                .init(name: "Discord", bundle: "com.hnc.Discord", uses: [.screen, .microphone]), .init(name: "Glance", bundle: Self.glance, uses: [.microphone]),
            ])
        #expect(Self.apps("[[cam] FaceTime (com.apple.FaceTime), [mic] FaceTime (com.apple.FaceTime)]") == [.init(name: "FaceTime", bundle: "com.apple.FaceTime", uses: [.camera, .microphone])])
        // Sound heard, or the location, alone.
        #expect(Self.apps("[[aud] Discord (com.hnc.Discord), [loc] Maps (com.apple.Maps)]") == [])
        #expect(Self.apps("[[scr] Discord (com.hnc.Discord), [scr] Discord (com.hnc.Discord)]") == [Self.discord])
        #expect(ScreenSharingWatch.apps(in: "Removing charging banner.") == nil)
    }

    @Test("Left out are Glance's own pictures of the screen and macOS's screen recording, whatever it uses")
    func leftOut() {
        #expect(Self.apps("[[scr] Glance (dev.vibe.Glance)]") == [])
        #expect(Self.apps("[[scr] Screenshot (com.apple.screencaptureui)]") == [])
        // As macOS 27.3 has its own recorder, with Shift-Command-5 (2026-12-13).
        #expect(Self.apps("[[scr] Screenshot (com.apple.systemuiserver), [mic] Screenshot (com.apple.systemuiserver)]") == [])
        #expect(Self.apps("[[scr] Screenshot (com.apple.systemuiserver), [scr] Discord (com.hnc.Discord)]") == [Self.discord])
    }

    @Test("An app is told by the most telling thing it uses, in macOS's words")
    func doing() {
        func app(_ uses: Set<ScreenSharing.App.Use>) -> ScreenSharing.App { .init(name: "App", bundle: "app", uses: uses) }
        #expect(app([.screen, .camera, .microphone]).use == .screen && app([.screen, .microphone]).doing == "Currently Sharing")
        #expect(app([.camera, .microphone]).use == .camera && app([.camera, .microphone]).doing == "Camera & Microphone")
        #expect(app([.camera]).doing == "Camera")
        #expect(app([.microphone]).use == .microphone && app([.microphone]).doing == "Microphone")
        #expect(RecordingLook.symbol(.microphone).name == SharingPillCover.microphoneSymbol)
        #expect(RecordingLook.symbol(.screen).name == SharingPillCover.screenSymbol)
    }

    @Test("log's times are read to the microsecond")
    func timestamps() throws {
        let date = try #require(ScreenSharingWatch.timestamp("2026-12-09 22:47:29.588826+0000"))
        #expect(abs(date.timeIntervalSince1970 - 1_796_856_449.588826) < 0.001)
        let line = #"{"timestamp":"2026-12-09 22:47:29.588826+0000","eventMessage":"Sorted active attributions from SystemStatus update: []"}"#
        let message = try #require(ScreenSharingWatch.message(Data(line.utf8)))
        #expect(message.text.hasSuffix("[]"))
        #expect(message.date == date)
    }

    @Test("What's followed is Control Center's list alone")
    func predicate() {
        #expect(ScreenSharingWatch.predicate.contains(#"process == "ControlCenter""#))
        #expect(ScreenSharingWatch.predicate.contains(SensorAttributions.prefix))
        #expect(SensorAttributions.screen == "scr" && SharingPillCover.microphoneKind == ScreenSharing.App.Use.microphone.rawValue)
    }

    // MARK: When it starts and ends

    @Test("It shows once it's been shared a second, and a capture for a moment never shows")
    func startsAfterASecond() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var tracker = SharingTracker()
        tracker.heard([Self.discord], at: start)
        #expect(tracker.settle(at: start + 0.5) == nil)
        #expect(tracker.nextChange() == start + SharingTracker.startAfter)
        #expect(tracker.settle(at: start + 1) == ScreenSharing(apps: [Self.discord]))

        var moment = SharingTracker()
        moment.heard([Self.zoom], at: start)
        moment.heard([], at: start + 0.2)
        #expect(moment.settle(at: start + 0.2) == nil)
        #expect(moment.settle(at: start + 1.5) == nil)
        #expect(moment.nextChange() == nil)
    }

    @Test("Dropping out of the list for a moment doesn't end it; gone a second and a half, it ends")
    func endsAfterGone() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var tracker = SharingTracker()
        tracker.heard([Self.discord], at: start)
        _ = tracker.settle(at: start + 2)
        // Discord's own dropout, 17 ms, on 2026-12-09.
        tracker.heard([], at: start + 3)
        #expect(tracker.settle(at: start + 3) == ScreenSharing(apps: [Self.discord]))
        tracker.heard([Self.discord], at: start + 3.017)
        #expect(tracker.settle(at: start + 10) == ScreenSharing(apps: [Self.discord]))
        tracker.heard([], at: start + 11)
        #expect(tracker.nextChange() == start + 11 + SharingTracker.endAfter)
        #expect(tracker.settle(at: start + 12) == ScreenSharing(apps: [Self.discord]))
        #expect(tracker.settle(at: start + 12.5) == nil)
        #expect(tracker.nextChange() == nil)
    }

    @Test("Two apps sharing show in the order they started, and one going leaves the other")
    func twoApps() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var tracker = SharingTracker()
        tracker.heard([Self.zoom], at: start)
        tracker.heard([Self.discord, Self.zoom], at: start + 1)
        #expect(tracker.settle(at: start + 1) == ScreenSharing(apps: [Self.zoom]))
        #expect(tracker.settle(at: start + 2) == ScreenSharing(apps: [Self.zoom, Self.discord]))
        tracker.heard([Self.discord], at: start + 3)
        #expect(tracker.settle(at: start + 5) == ScreenSharing(apps: [Self.discord]))
    }

    @Test("The camera or the microphone alone shows nothing; with the screen shared, their apps come after those sharing it")
    func others() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let listening = ScreenSharing.App(name: "Glance", bundle: Self.glance, uses: [.microphone])
        let calling = ScreenSharing.App(name: "Discord", bundle: "com.hnc.Discord", uses: [.microphone])
        let sharing = ScreenSharing.App(name: "Discord", bundle: "com.hnc.Discord", uses: [.microphone, .screen])
        var tracker = SharingTracker()
        tracker.heard([listening, calling], at: start)
        #expect(tracker.settle(at: start + 60) == nil)
        // A picture of the screen by an app in a call, as when it shows what could be shared, is no share.
        tracker.heard([listening, sharing], at: start + 61)
        tracker.heard([listening, calling], at: start + 61.2)
        #expect(tracker.settle(at: start + 64) == nil)
        tracker.heard([listening, sharing], at: start + 70)
        #expect(tracker.settle(at: start + 71) == ScreenSharing(apps: [sharing, listening]))
        // Muting and speaking again, which drops the microphone for a moment, changes nothing.
        tracker.heard([listening, .init(name: "Discord", bundle: "com.hnc.Discord")], at: start + 80)
        #expect(tracker.settle(at: start + 81) == ScreenSharing(apps: [sharing, listening]))
        #expect(tracker.settle(at: start + 82) == ScreenSharing(apps: [.init(name: "Discord", bundle: "com.hnc.Discord"), listening]))
        // The share over, so is all of it.
        tracker.heard([listening, calling], at: start + 90)
        #expect(tracker.settle(at: start + 92) == nil)
    }

    @Test("It shows in one place: the notch while macOS's pill can be covered, or else the pill alone")
    func onePlace() {
        let sharing = ScreenSharing(apps: [Self.discord])
        #expect(ScreenSharingWatch.shown(sharing, covers: true) == sharing)
        #expect(ScreenSharingWatch.shown(sharing, covers: false) == nil)
        #expect(ScreenSharingWatch.shown(nil, covers: true) == nil)
        // Nothing here takes the pill's room on this Mac.
        #expect(!SharingPillCover.shared.keepsOut)
    }

    @Test("The app chosen shows while it's listed, or else the first")
    func chosen() {
        let sharing = ScreenSharing(apps: [Self.discord, .init(name: "Glance", bundle: Self.glance, uses: [.microphone])])
        #expect(sharing.app(nil)?.name == "Discord")
        #expect(sharing.app(Self.glance)?.name == "Glance")
        #expect(sharing.app("gone")?.name == "Discord")
        #expect(ScreenSharing(apps: []).app(nil) == nil)
    }

    @Test("The last hour's lines, read in order as Glance starts, say what's shared now")
    func history() {
        let now = Date.now
        var tracker = SharingTracker()
        // Shared since 40 minutes ago, with Glance's own picture coming and going.
        let lines: [(TimeInterval, String)] = [
            (-2400, "Sorted active attributions from SystemStatus update: [[scr] Discord (com.hnc.Discord)]"),
            (-1200, "Sorted active attributions from SystemStatus update: [[scr] Discord (com.hnc.Discord), [scr] Glance (dev.vibe.Glance)]"),
            (-1199, "Sorted active attributions from SystemStatus update: [[scr] Discord (com.hnc.Discord)]"),
            (-600, "Sorted active attributions from SystemStatus update: [[scr] zoom.us (us.zoom.xos), [scr] Discord (com.hnc.Discord)]"),
            (-599, "Sorted active attributions from SystemStatus update: [[scr] Discord (com.hnc.Discord)]"),
        ]
        for (offset, line) in lines {
            tracker.heard(ScreenSharingWatch.apps(in: line) ?? [], at: now + offset)
        }
        #expect(tracker.settle(at: now) == ScreenSharing(apps: [Self.discord]))

        var ended = SharingTracker()
        ended.heard([Self.discord], at: now - 600)
        ended.heard([], at: now - 300)
        #expect(ended.settle(at: now) == nil)
    }

    @Test("The names of those sharing read as one line, without who's only listening")
    func names() {
        #expect(ScreenSharing(apps: [Self.discord, .init(name: "Glance", bundle: Self.glance, uses: [.microphone])]).names == "Discord")
        #expect(ScreenSharing(apps: [Self.discord]).names == "Discord")
        #expect(ScreenSharing(apps: [Self.discord, Self.zoom]).names.contains("Discord"))
        #expect(ScreenSharing(apps: [Self.discord, Self.zoom]).names.contains("zoom.us"))
    }

    // MARK: The pill

    @Test("Each display's pill is the one in its menu bar, covered a point round, inside the display")
    func pills() {
        let main = CGRect(x: 0, y: 0, width: 2304, height: 1296)
        let laptop = CGRect(x: -1512, y: 458, width: 1512, height: 982)
        // Read 2026-12-09: the pill and the outline drawn round it as it's opened.
        let shown = SharingPillCover.Pill(frame: CGRect(x: 1838, y: 1, width: 47, height: 27), symbols: [SharingPillCover.screenSymbol])
        let other = SharingPillCover.Pill(frame: CGRect(x: -400, y: 461, width: 46, height: 24), symbols: [SharingPillCover.microphoneSymbol])
        #expect(shown.screen && !other.screen)
        #expect(SharingPillCover.pill(on: main, among: [other, shown]) == shown)
        #expect(SharingPillCover.pill(on: laptop, among: [other, shown]) == other)
        #expect(SharingPillCover.pill(on: CGRect(x: 2304, y: 0, width: 100, height: 100), among: [other, shown]) == nil)
        #expect(SharingPillCover.covered(shown.frame, on: main) == CGRect(x: 1837, y: 0, width: 49, height: 29))
        #expect(SharingPillCover.covered(CGRect(x: 0, y: 0, width: 40, height: 24), on: main).minX == 0)
    }

    @Test("The microphone's pill is covered with the notch's Live Activities, and left to macOS with the menu bar's")
    func coversMicrophone() throws {
        let name = "ScreenSharingTests.coversMicrophone"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: Preferences.notchEnabled)
        for _ in 0..<2 {
            LiveActivityPlace.choose(.notch, in: defaults)
            #expect(SharingPillCover.coversMicrophone(defaults: defaults))
            LiveActivityPlace.choose(.menuBar, in: defaults)
            #expect(!SharingPillCover.coversMicrophone(defaults: defaults))
            // The welcome tour shows its own, there or in the notch, and nobody else's beside them.
            #expect(SharingPillCover.coversMicrophone(touring: true, defaults: defaults))
        }
        LiveActivityPlace.choose(.custom, in: defaults)
        #expect(SharingPillCover.coversMicrophone(defaults: defaults))
        LiveActivityPlace.choose(.notch, in: defaults)
        defaults.set(false, forKey: Preferences.notchEnabled)
        #expect(!SharingPillCover.coversMicrophone(defaults: defaults))
    }

    @Test("The microphone is covered, and the screen shown in its place while it records unless another app captures it; the camera's left; the share as before")
    func whatsCovered() {
        let mic = SharingPillCover.microphoneSymbol, screen = SharingPillCover.screenSymbol, camera = "video.fill"
        let recording = SharingPillCover.Capture(microphone: true, othersScreen: false)
        let shared = SharingPillCover.Capture(microphone: true, othersScreen: true)
        func covers(_ symbols: Set<String>, microphone: Bool = true, share: Bool = false, _ capture: SharingPillCover.Capture = .init()) -> Bool {
            SharingPillCover.covers(symbols, microphone: microphone, share: share, capture: capture)
        }
        #expect(covers([mic]))
        #expect(covers([mic], recording))
        #expect(!covers([mic], microphone: false, recording))
        // The pill shows the latest use alone: a picture of the screen, Glance's own, while it records.
        #expect(covers([screen], recording))
        #expect(covers([mic, screen], recording))
        #expect(!covers([screen], shared))
        #expect(!covers([mic, screen], shared))
        #expect(covers([mic], shared))
        #expect(!covers([screen]))
        #expect(!covers([camera], recording))
        #expect(!covers([mic, camera], recording))
        #expect(!covers([], recording))
        // The share's, on a display whose notch shows it, whatever else shows.
        #expect(covers([screen], microphone: false, share: true))
        #expect(covers([screen, mic, camera], microphone: false, share: true))
        #expect(!covers([mic], microphone: false, share: true))
    }

    @Test("The pill has no room in the menu bar while the notch shows what it would, and has it for a camera, or a share left there")
    func hidden() throws {
        let name = "ScreenSharingTests.hidden"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: Preferences.notchEnabled)
        func hides(touring: Bool = false, share: Bool = true, _ capture: SharingPillCover.Capture = .init()) -> Bool {
            SharingPillCover.hides(touring: touring, share: share, capture: capture, defaults: defaults)
        }
        let camera = SharingPillCover.Capture(microphone: true, camera: true), shared = SharingPillCover.Capture(microphone: true, othersScreen: true)
        LiveActivityPlace.choose(.notch, in: defaults)
        // Before anything's captured too, so none shows for a moment as the microphone begins.
        #expect(hides() && hides(.init(microphone: true)) && hides(shared))
        #expect(!hides(camera) && !hides(share: false, shared) && hides(share: false, .init(microphone: true)))
        // A share in the notch names the apps using the camera too.
        let both = SharingPillCover.Capture(microphone: true, othersScreen: true, camera: true)
        #expect(hides(both) && !hides(share: false, both))
        // The welcome tour's own are the only ones there, whatever's captured, wherever Live Activities show.
        #expect(hides(touring: true, camera) && hides(touring: true, share: false, shared))
        LiveActivityPlace.choose(.menuBar, in: defaults)
        #expect(!hides() && !hides(shared) && hides(touring: true))
        LiveActivityPlace.choose(.notch, in: defaults)
        defaults.set(false, forKey: Preferences.notchEnabled)
        #expect(!hides())
    }

    @Test("Glance takes the pill's room away once and gives it back, one left taken by another copy too, and leaves a width someone set as it is")
    func room() {
        var width: Double?, writes = 0
        let store = SharingPillRoom.Store(
            width: { width },
            setWidth: {
                width = $0
                writes += 1
            })
        let room = SharingPillRoom(store: store)
        #expect(!room.isGone)
        #expect(room.apply(hiding: true) && width == 0 && room.isGone)
        #expect(room.apply(hiding: true) && writes == 1)
        #expect(!room.apply(hiding: false) && width == nil && !room.isGone)
        #expect(!room.apply(hiding: false) && writes == 2)
        width = 12
        #expect(!room.apply(hiding: true) && !room.apply(hiding: false) && width == 12 && writes == 2 && !room.isGone)
        // Left by a copy that didn't quit cleanly, or that had all it kept erased as it was opened again.
        width = 0
        #expect(room.isGone && room.apply(hiding: true) && writes == 2)
        #expect(!room.apply(hiding: false) && width == nil && writes == 3)
    }

    @Test("A pill that's up keeps its room till it's gone, as it would only be cut in half without it")
    func upAlready() {
        #expect(SharingPillCover.room(hides: true, gone: false, up: nil) == nil)
        #expect(SharingPillCover.room(hides: true, gone: false, up: true) == .left)
        #expect(SharingPillCover.room(hides: true, gone: false, up: false) == .taken)
        for up in [nil, true, false] {
            // With its room gone already, as from one copy of Glance to the next, there's nothing to look for.
            #expect(SharingPillCover.room(hides: true, gone: true, up: up) == .taken)
            for gone in [true, false] { #expect(SharingPillCover.room(hides: false, gone: gone, up: up) == .given) }
        }
    }

    @Test("A display showing a full-screen app keeps its pill uncovered, the share's too, as its menu bar is hidden")
    func fullScreenUncovered() {
        #expect(SharingPillCover.coversShare(notchShows: true, fullScreen: false))
        #expect(!SharingPillCover.coversShare(notchShows: true, fullScreen: true))
        #expect(!SharingPillCover.coversShare(notchShows: false, fullScreen: false))
        // Nothing's left to cover the share with there, whatever the pill shows.
        let screen = SharingPillCover.screenSymbol
        let share = SharingPillCover.coversShare(notchShows: true, fullScreen: true)
        #expect(!SharingPillCover.covers([screen], microphone: false, share: share, capture: .init()))
    }

    @Test("Control Center's list says the microphone records, and whether Glance alone captures the screen")
    func capture() {
        let own = SharingPillCover.own
        func capture(_ list: String) -> SharingPillCover.Capture? { SharingPillCover.capture(in: SensorAttributions.prefix + list, own: own) }
        // Discord sharing the screen in a call while Glance covered a banner.
        #expect(capture(String(Self.line.dropFirst(SensorAttributions.prefix.count))) == .init(microphone: true, othersScreen: true))
        // Read 2026-12-13: macOS's song search, and the probe the cover was checked with.
        #expect(capture("[[mic] Music Recognition (com.apple.musicrecognition.mac)]") == .init(microphone: true, othersScreen: false))
        #expect(capture("[[loc] Siri (com.apple.AssistantServices), [mic] Claude (com.anthropic.claudefordesktop)]") == .init(microphone: true))
        #expect(capture("[[scr] drawn (), [mic] Claude (com.anthropic.claudefordesktop)]") == .init(microphone: true, othersScreen: true))
        // A call, its popup read by Glance.
        #expect(capture("[[scr] Glance (dev.vibe.Glance), [mic] Discord (com.hnc.Discord)]") == .init(microphone: true, othersScreen: false))
        #expect(capture("[[scr] Glance (dev.vibe.Glance)]") == .init())
        #expect(capture("[[cam] FaceTime (com.apple.FaceTime), [mic] FaceTime (com.apple.FaceTime)]") == .init(microphone: true, camera: true))
        #expect(capture("[[loc] Siri (com.apple.AssistantServices)]") == .init())
        #expect(capture("[]") == .init())
        #expect(SharingPillCover.capture(in: "Recent activity attributions changed to []", own: own) == nil)
        #expect(own.contains("dev.vibe.Glance"))
    }

    /// The menu bars as read 2026-12-13: the main display's twice, with a full-screen app, and the laptop's.
    static let bars = [
        SharingPillCover.Bar(frame: CGRect(x: 0, y: 0, width: 2304, height: 30), itemsStart: 1922, pill: nil),
        SharingPillCover.Bar(frame: CGRect(x: -1512, y: 458, width: 1512, height: 33), itemsStart: -382, pill: nil),
        SharingPillCover.Bar(frame: CGRect(x: 0, y: 0, width: 2304, height: 30), itemsStart: 1922, pill: nil),
    ]
    static let main = CGRect(x: 0, y: 0, width: 2304, height: 1296)
    static let laptop = CGRect(x: -1512, y: 458, width: 1512, height: 982)

    @Test("Where a pill comes, left of the status items, holds the microphone's pill as it came on both displays")
    func expected() throws {
        let main = try #require(SharingPillCover.expected(on: Self.main, among: Self.bars))
        let laptop = try #require(SharingPillCover.expected(on: Self.laptop, among: Self.bars))
        // The pills and their outlines as Accessibility had them.
        #expect(main.contains(SharingPillCover.covered(CGRect(x: 1867, y: 1, width: 47, height: 27), on: Self.main)))
        #expect(laptop.contains(SharingPillCover.covered(CGRect(x: -437, y: 461, width: 47, height: 27), on: Self.laptop)))
        // Nothing of the status items.
        #expect(main.maxX <= 1922 && laptop.maxX <= -382)
        #expect(main.height == 29 && laptop.height == 32)
        #expect(SharingPillCover.expected(on: CGRect(x: 2304, y: 0, width: 1920, height: 1080), among: Self.bars) == nil)
        let empty = SharingPillCover.Bar(frame: CGRect(x: 0, y: 0, width: 2304, height: 30), itemsStart: nil, pill: nil)
        #expect(SharingPillCover.expected(on: Self.main, among: [empty]) == nil)
        // Read as the displays change, its items where they were before: no place, as no window can go there.
        for start in [-382.0, 6, 2400] {
            let stale = SharingPillCover.Bar(frame: CGRect(x: 0, y: 0, width: 2304, height: 30), itemsStart: start, pill: nil)
            #expect(SharingPillCover.expected(on: Self.main, among: [stale]) == nil, "\(start)")
        }
    }

    @Test("A cover goes up where the pill comes as the microphone records, waits for it, fits it, stays as it fades out, and goes with it")
    func steps() throws {
        typealias Look = SharingPillCover.Look
        let expected = try #require(SharingPillCover.expected(on: Self.main, among: Self.bars))
        let frame = CGRect(x: 1867, y: 1, width: 47, height: 27)
        let mic = SharingPillCover.Pill(frame: frame, symbols: [SharingPillCover.microphoneSymbol])
        let empty = SharingPillCover.Pill(frame: frame, symbols: [])
        let fitted = SharingPillCover.covered(frame, on: Self.main)
        func step(_ look: Look, _ quiet: Duration? = nil) -> SharingPillCover.Step { SharingPillCover.step(look, on: Self.main, quiet: quiet) }
        func gone(_ step: SharingPillCover.Step) -> Bool { if case .none = step { true } else { false } }
        // Said to record: up where it comes, before Accessibility has it, and waiting a while for it.
        #expect(step(Look(coming: true, expected: expected)) == .cover(expected))
        #expect(step(Look(coming: true, expected: expected), .milliseconds(100)) == .keep)
        #expect(gone(step(Look(coming: true, expected: expected), .seconds(2))))
        #expect(gone(step(Look(coming: false, expected: expected))))
        #expect(gone(step(Look(coming: true, expected: nil))))
        // Come: over it, covered or not by what it shows.
        #expect(step(Look(pill: mic, covered: true, coming: true, expected: expected), .milliseconds(80)) == .cover(fitted))
        #expect(step(Look(pill: mic, covered: true)) == .cover(fitted))
        #expect(gone(step(Look(pill: mic, covered: false, coming: true, expected: expected))))
        // Showing what isn't covered: kept a moment, as a picture of the screen shows in it that long.
        #expect(step(Look(pill: mic, covered: false), .milliseconds(500)) == .keep)
        #expect(gone(step(Look(pill: mic, covered: false), .seconds(1))))
        // Empty, it's fading out: kept with its last picture a while, then gone with it.
        #expect(step(Look(pill: empty), .milliseconds(500)) == .fade)
        #expect(gone(step(Look(pill: empty), .seconds(3))))
        #expect(gone(step(Look(pill: nil), .milliseconds(500))))
        #expect(gone(step(Look(pill: empty))))
        // Empty as the microphone begins again: covered where it is.
        #expect(step(Look(pill: empty, coming: true, expected: expected)) == .cover(fitted))
    }

    @Test("A display's notch made again keeps its pill covered as the one it replaces goes")
    func notchMadeAgain() {
        let old = NSObject(), new = NSObject(), other = NSObject()
        var notches = SharingNotches()
        func set(_ notch: NSObject, _ display: CGDirectDisplayID, _ shows: Bool) -> [Set<CGDirectDisplayID>] {
            let change = notches.set(ObjectIdentifier(notch), on: display, shows: shows)
            return [change.added, change.removed]
        }
        #expect(set(old, 1, true) == [[1], []])
        #expect(set(new, 1, true) == [[], []])
        #expect(set(old, 1, false) == [[], []])
        #expect(notches.displays == [1])
        #expect(set(other, 2, true) == [[2], []])
        #expect(set(new, 1, false) == [[], [1]])
        #expect(notches.displays == [2])
        #expect(set(new, 1, false) == [[], []])
    }

    // MARK: In the notch

    @Test("Shared, it takes its turn among what's going on, as a recording, and goes when it ends")
    func inTheNotch() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        let sharing = ScreenSharing(apps: [Self.discord])
        model.call = CallShown(name: "Alex", over: "Discord", app: "com.hnc.Discord", phase: .connected(since: .now))
        model.screenSharing = sharing
        #expect(model.activities == [.call, .screenSharing])
        #expect(model.recording(of: .screenSharing) == .sharing(sharing))
        #expect(model.name(of: .screenSharing) == "Screen Sharing")
        #expect(model.clock(of: .screenSharing) == nil)
        #expect(model.openableActivities.contains(.screenSharing))
        model.expanded = .screenSharing
        #expect(!model.expandedGone)
        model.screenSharing = nil
        #expect(model.expandedGone)
        #expect(model.activities == [.call])
    }

    @Test("Beside the camera, its symbol alone; opened, wide enough for the longest name, up to a limit")
    func widths() {
        let h: CGFloat = 32
        let wing = RecordingLook.wing(for: .sharing(ScreenSharing(apps: [Self.discord])), restingHeight: h)
        let ink = RecordingLook.shareInk(h).ink
        #expect(ink.width > ink.height)
        #expect(wing > ink.width && wing < h * 1.5)
        func width(_ names: String...) -> CGFloat {
            RecordingLook.sharingWidth(restingHeight: h, camera: 185, apps: names.map { ScreenSharing.App(name: $0, bundle: $0) })
        }
        let long = String(repeating: "Very Long App Name ", count: 10)
        #expect(width("Zoom") >= 185 + 2 * (TimerLayout.content(h) + TimerLayout.buttonEdge(h)))
        #expect(width(long) > width("Zoom"))
        #expect(width(long) <= 185 + 2 * (TimerLayout.buttonEdge(h) + RecordingLook.openShareInk.ink.width + NotchType.size * RecordingLook.openDotGap
            + AppRow.nameMost + LiveActivityView.cameraGap) + 1)
        // With no camera in the way, only what they say is between the ends.
        let bare = RecordingLook.sharingWidth(restingHeight: h, camera: 185, apps: [ScreenSharing.App(name: "Zoom", bundle: "Zoom")], hasCamera: false)
        #expect(bare < width("Zoom") - 60 && bare >= 185 + 2 * TimerLayout.buttonEdge(h))
        // As wide as the one it's turned to needs, and no wider.
        #expect(width("Zoom", "A Longer Name") < width("A Longer Name", "Zoom"))
    }

    /// The user, 2026-12-23, of their names in a row of their own: "too much wasted space".
    @Test("With more than one app listed it opens no taller, their icons side by side beside the camera, and the keyboard reaches them")
    func apps() {
        let h: CGFloat = 32
        func sharing(_ count: Int) -> ScreenSharing { ScreenSharing(apps: (0..<count).map { .init(name: "App \($0)", bundle: "\($0)", uses: $0 == 0 ? [.screen] : [.microphone]) }) }
        func width(_ count: Int) -> CGFloat { RecordingLook.sharingWidth(restingHeight: h, camera: 185, apps: sharing(count).apps) }
        for count in 1...9 { #expect(RecordingLook.openHeight(.sharing(sharing(count)), restingHeight: h) == TimerLayout.rowHeight(h)) }
        // Room for every icon beside the camera, up to three; any more scroll in the same room.
        #expect(width(2) >= 185 + 2 * (TimerLayout.content(h) * 2 + TimerLayout.buttonEdge(h)))
        #expect(width(1) <= width(2) && width(2) < width(3) && width(3) == width(9))
        #expect(AppRowIcons.controls(among: 0).isEmpty)
        #expect(AppRowIcons.controls(among: 1) == [.activityFirst])
        #expect(AppRowIcons.controls(among: 2) == [.activityFirst, .activitySecond])
        #expect(AppRowIcons.controls(among: 9).count == 4)
    }

    @Test("Its symbol's ink, the person before the screen with it, is in the middle of its place", arguments: ScreenSharing.App.Use.allCases)
    func inTheMiddle(use: ScreenSharing.App.Use) throws {
        let (size, ink) = use == .screen ? RecordingLook.shareInk(32) : RecordingLook.openInk(use)
        let renderer = ImageRenderer(content: ShareSymbol(use: use, size: size, ink: ink).frame(width: 40, height: 40))
        renderer.scale = 8
        let drawn = SystemActivityView.ink(of: NSImage(cgImage: try #require(renderer.cgImage), size: NSSize(width: 40, height: 40)))
        #expect(abs(drawn.midX - 20) < 0.3 && abs(drawn.midY - 20) < 0.3 && abs(drawn.width - ink.width) < 0.6)
    }

    @Test("Said as Apple's Audio and Video Live Activity says it")
    func spoken() {
        #expect(Recording.sharing(ScreenSharing(apps: [Self.discord])).spoken() == "Discord is capturing your screen.")
    }

    @Test("Swiped up it stays, as a recording does")
    func putAway() {
        #expect(!NotchController.stepsAway(.screenSharing))
    }

    @Test("Its switch is one of the Recordings, follows where Live Activities show, and is on at first")
    func setting() {
        #expect(LiveActivityPlace.switches.contains(Preferences.activityScreenSharing))
        #expect(ActivitiesPage.previews.contains { $0.key == Preferences.activityScreenSharing && $0.shows == .screenSharing })
        let defaults = UserDefaults(suiteName: "ScreenSharingTests.\(UUID())")!
        defaults.set(true, forKey: Preferences.activityScreenSharing)
        #expect(PreviewActivity.turnedOn(in: defaults, hasBattery: false).contains(.screenSharing))
        defaults.set(false, forKey: Preferences.activityScreenSharing)
        #expect(!PreviewActivity.turnedOn(in: defaults, hasBattery: false).contains(.screenSharing))
    }

    @Test("What the copy before a relaunch covered is covered again, on its display, for a while")
    func handedOver() {
        let defaults = UserDefaults(suiteName: "ScreenSharingTests.\(UUID())")!
        let now = Date(timeIntervalSince1970: 1000)
        let microphone = SharingPillCover.microphoneSymbol, screen = SharingPillCover.screenSymbol
        SharingPillCover.HandedOver(pills: [1: [microphone, screen], 2: [screen]]).save(in: defaults, now: now)
        let taken = SharingPillCover.HandedOver.take(from: defaults, now: now.addingTimeInterval(3))
        #expect(taken.pills == [1: [microphone, screen], 2: [screen]])
        // Taken once.
        #expect(SharingPillCover.HandedOver.take(from: defaults, now: now.addingTimeInterval(3)).pills.isEmpty)
        let soon = now.addingTimeInterval(5)
        #expect(taken.covers([screen], on: 1, now: soon))
        #expect(taken.covers([microphone], on: 1, now: soon))
        #expect(!taken.covers([microphone], on: 2, now: soon))
        #expect(!taken.covers([screen], on: 3, now: soon))
        #expect(!taken.covers([], on: 1, now: soon))
        #expect(!taken.covers(["video.fill"], on: 1, now: soon))
        #expect(!taken.covers([screen], on: 1, now: now.addingTimeInterval(3 + SharingPillCover.handedOverFor)))
        // Kept long before this launch, it's from another quit.
        SharingPillCover.HandedOver(pills: [1: [screen]]).save(in: defaults, now: now)
        #expect(SharingPillCover.HandedOver.take(from: defaults, now: now.addingTimeInterval(Relaunch.fresh + 1)).pills.isEmpty)
        // Nothing covered, nothing kept.
        SharingPillCover.HandedOver().save(in: defaults, now: now)
        #expect(defaults.object(forKey: SharingPillCover.handedOverKey) == nil)
    }

    @Test("A click over a covered pill stops at the cover, which does nothing with it")
    func clickStops() {
        let view = ClickStop(frame: NSRect(x: 0, y: 0, width: 50, height: 30))
        #expect(view.acceptsFirstMouse(for: nil))
        #expect(view.hitTest(NSPoint(x: 25, y: 15)) === view)
    }

    @Test("Glance is quitting to be opened again only while build.sh's marker is new, and once")
    func relaunchMarker() throws {
        let marker = FileManager.default.temporaryDirectory.appending(path: "RelaunchTests.\(UUID())")
        defer { try? FileManager.default.removeItem(at: marker) }
        #expect(!Relaunch.take(marker))
        FileManager.default.createFile(atPath: marker.path, contents: nil)
        #expect(Relaunch.take(marker))
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        #expect(!Relaunch.take(marker))
        FileManager.default.createFile(atPath: marker.path, contents: nil)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-Relaunch.fresh - 5)], ofItemAtPath: marker.path)
        #expect(!Relaunch.take(marker))
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        // Named as build.sh names them.
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let build = try String(contentsOf: sources.appending(path: "build.sh"), encoding: .utf8)
        #expect(build.contains(#"touch "$(getconf DARWIN_USER_TEMP_DIR)dev.vibe.Glance.$marker""#))
        for (marker, line) in [(Relaunch.marker, "    marker=relaunch\n"), (Relaunch.freshStartMarker, "if $RESET; then marker=freshstart; fi\n")] {
            #expect(build.contains(line) && line.contains("marker=" + marker.pathExtension) && marker.deletingPathExtension().lastPathComponent == "dev.vibe.Glance")
        }
    }

    @Test("At the bench it's made up, and its two scenes sit with the recordings")
    func bench() {
        let recording = ActivityBench.Scene.groups.first { $0.label == "Recording" }?.scenes ?? []
        #expect(recording.contains(.screenSharing))
        #expect(recording.contains(.screenSharingTwo))
        #expect(ActivityBench.sharingTwoFixture.apps.map(\.shares) == [true, false])
    }
}
