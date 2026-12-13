//
//  ScreenSharingTests.swift
//  GlanceTests
//
//  Created by Gaty on 09/12/2026.
//

import AppKit
import Testing

@testable import Glance

@MainActor
@Suite("Screen sharing")
struct ScreenSharingTests {
    static let discord = ScreenSharing.App(name: "Discord", bundle: "com.hnc.Discord")
    static let zoom = ScreenSharing.App(name: "zoom.us", bundle: "us.zoom.xos")
    static let ignored: Set<String> = ["dev.vibe.Glance", "com.apple.screencaptureui"]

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

    @Test("Only the screen counts, once an app, never Glance's own pictures or macOS's screen recording")
    func sharingApps() {
        #expect(SensorAttributions.sharing(in: Self.line, ignoring: Self.ignored) == [Self.discord])
        let doubled = "Sorted active attributions from SystemStatus update: [[scr] Discord (com.hnc.Discord), [scr] Discord (com.hnc.Discord), "
            + "[scr] Screenshot (com.apple.screencaptureui)]"
        #expect(SensorAttributions.sharing(in: doubled, ignoring: Self.ignored) == [Self.discord])
        // As macOS 27.3 has its own recorder, with Shift-Command-5 (2026-12-13).
        let recording = "Sorted active attributions from SystemStatus update: [[scr] Screenshot (com.apple.systemuiserver)]"
        #expect(SensorAttributions.sharing(in: recording, ignoring: ScreenSharingWatch.ignored) == [])
        let both = "Sorted active attributions from SystemStatus update: [[scr] Screenshot (com.apple.systemuiserver), [scr] Discord (com.hnc.Discord)]"
        #expect(SensorAttributions.sharing(in: both, ignoring: ScreenSharingWatch.ignored) == [Self.discord])
        let microphone = "Sorted active attributions from SystemStatus update: [[mic] Discord (com.hnc.Discord)]"
        #expect(SensorAttributions.sharing(in: microphone, ignoring: Self.ignored) == [])
        #expect(SensorAttributions.sharing(in: "Removing charging banner.", ignoring: Self.ignored) == nil)
    }

    @Test("Glance leaves out its own pictures and macOS's screen recording, whatever it's built as")
    func ignoresItself() {
        #expect(ScreenSharingWatch.ignored.contains("dev.vibe.Glance"))
        #expect(ScreenSharingWatch.ignored.contains("com.apple.screencaptureui"))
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
            tracker.heard(SensorAttributions.sharing(in: line, ignoring: Self.ignored) ?? [], at: now + offset)
        }
        #expect(tracker.settle(at: now) == ScreenSharing(apps: [Self.discord]))

        var ended = SharingTracker()
        ended.heard([Self.discord], at: now - 600)
        ended.heard([], at: now - 300)
        #expect(ended.settle(at: now) == nil)
    }

    @Test("Several apps' names read as one line")
    func names() {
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
        let shown = SharingPillCover.Pill(frame: CGRect(x: 1838, y: 1, width: 47, height: 27), screen: true)
        let other = SharingPillCover.Pill(frame: CGRect(x: -400, y: 461, width: 46, height: 24), screen: false)
        #expect(SharingPillCover.pill(on: main, among: [other, shown]) == shown)
        #expect(SharingPillCover.pill(on: laptop, among: [other, shown]) == other)
        #expect(SharingPillCover.pill(on: CGRect(x: 2304, y: 0, width: 100, height: 100), among: [other, shown]) == nil)
        #expect(SharingPillCover.covered(shown.frame, on: main) == CGRect(x: 1837, y: 0, width: 49, height: 29))
        #expect(SharingPillCover.covered(CGRect(x: 0, y: 0, width: 40, height: 24), on: main).minX == 0)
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

    @Test("The picture leaves out WindowServer's menu bar, which belongs to no app, and nothing else")
    func menuBarWindow() {
        #expect(SharingPillCover.isMenuBarWindow(title: "Menubar", app: nil))
        #expect(SharingPillCover.isMenuBarWindow(title: "Menubar", app: ""))
        #expect(!SharingPillCover.isMenuBarWindow(title: "Menubar", app: "com.example.app"))
        #expect(!SharingPillCover.isMenuBarWindow(title: "", app: nil))
        #expect(!SharingPillCover.isMenuBarWindow(title: nil, app: "com.apple.MenuBarAgent"))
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

    @Test("Beside the camera, its symbol alone; opened, wide enough for the names, up to a limit")
    func widths() {
        let h: CGFloat = 32
        let wing = RecordingLook.wing(for: .sharing(ScreenSharing(apps: [Self.discord])), restingHeight: h)
        let ink = RecordingLook.shareInk(h).ink
        #expect(ink.width > ink.height)
        #expect(wing > ink.width && wing < h * 1.5)
        let short = RecordingLook.sharingWidth(restingHeight: h, camera: 185, names: "Zoom")
        let long = RecordingLook.sharingWidth(restingHeight: h, camera: 185, names: String(repeating: "Very Long App Name ", count: 10))
        #expect(short >= 185 + 2 * (TimerLayout.content(h) + TimerLayout.buttonEdge(h)))
        #expect(long > short)
        #expect(long <= 185 + 2 * (TimerLayout.buttonEdge(h) + RecordingLook.openShareInk.ink.width + NotchType.size * RecordingLook.openDotGap
            + RecordingLook.shareNamesMost + LiveActivityView.cameraGap) + 1)
    }

    @Test("Said as Apple's Audio and Video Live Activity says it")
    func spoken() {
        #expect(Recording.sharing(ScreenSharing(apps: [Self.discord])).spoken() == "Discord is capturing your screen.")
    }

    @Test("Swiped up it stays, as a recording does; from the menu it's put away by name")
    func putAway() {
        #expect(!NotchController.stepsAway(.screenSharing))
        #expect(NotchController.putAwayTitle(alert: nil, first: .screenSharing) == "Hide Screen Sharing")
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

    @Test("At the bench it's made up, and its two scenes sit with the recordings")
    func bench() {
        let recording = ActivityBench.Scene.groups.first { $0.label == "Recording" }?.scenes ?? []
        #expect(recording.contains(.screenSharing))
        #expect(recording.contains(.screenSharingTwo))
        #expect(ActivityBench.sharingTwoFixture.apps.count == 2)
    }
}
