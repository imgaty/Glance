//
//  AppInFrontTests.swift
//  GlanceTests
//
//  Created by Gaty on 03/12/2026.
//

import CoreGraphics
import Foundation
import Testing

@testable import Glance

/// A live activity steps aside while its own app is in front, or covers the display, and only that
/// one; the rest stay. Music never does.
@Suite("Activities stepping aside for their app")
struct AppInFrontTests {
    private func call(_ app: String?, _ phase: CallShown.Phase) -> CallShown {
        CallShown(name: "Sam Taylor", over: "Phone", app: app, phase: phase)
    }

    @Test("Each activity's app, and those that never step aside")
    func sources() {
        let all = AppInFront.sources(
            call: call("com.apple.mobilephone", .connected(since: .now)), timer: true, stopwatch: true, voiceMemo: true, shortcut: true)
        // Music stays whatever app is in front, as on Apple's own Mac island.
        #expect(all[.music] == nil)
        #expect(all[.call] == [AppInFront.phone, AppInFront.faceTime])
        #expect(all[.timer] == [AppInFront.clock])
        #expect(all[.stopwatch] == [AppInFront.clock])
        #expect(all[.voiceMemo] == [AppInFront.voiceMemos])
        #expect(all[.shortcut] == [AppInFront.shortcuts])
        // A call that rings wants an answer; one without an app has nowhere to be.
        let ringing = AppInFront.sources(call: call("com.apple.FaceTime", .ringing), timer: false, stopwatch: false, voiceMemo: false, shortcut: false)
        #expect(ringing.isEmpty)
        let nowhere = AppInFront.sources(call: call(nil, .calling), timer: false, stopwatch: false, voiceMemo: false, shortcut: false)
        #expect(nowhere.isEmpty)
        // A helper's call shows in its app.
        #expect(AppInFront.callApps("com.hnc.Discord.helper.Renderer") == ["com.hnc.Discord"])
        // A FaceTime call shows in FaceTime alone.
        #expect(AppInFront.callApps("com.apple.FaceTime") == [AppInFront.faceTime])
    }

    @Test("A phone call steps aside with the Phone app in front, where macOS 27.3 places it, or FaceTime")
    func phoneCall() {
        let sources = AppInFront.sources(
            call: call("com.apple.mobilephone", .calling), timer: false, stopwatch: false, voiceMemo: false, shortcut: false)
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.mobilephone", covering: nil) == [.call])
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.FaceTime", covering: nil) == [.call])
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.finder", covering: "com.apple.mobilephone") == [.call])
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.finder", covering: nil).isEmpty)
        // A FaceTime call doesn't step aside for the Phone app.
        let faceTime = AppInFront.sources(
            call: call("com.apple.FaceTime", .connected(since: .now)), timer: false, stopwatch: false, voiceMemo: false, shortcut: false)
        #expect(AppInFront.hidden(sources: faceTime, frontmost: "com.apple.mobilephone", covering: nil).isEmpty)
    }

    @Test("Only the activity whose app is in front, or covers the display, steps aside")
    func hidden() {
        let sources: [NotchModel.Activity: Set<String>] = [.voiceMemo: [AppInFront.voiceMemos], .timer: [AppInFront.clock], .stopwatch: [AppInFront.clock]]
        #expect(AppInFront.hidden(sources: sources, frontmost: AppInFront.voiceMemos, covering: nil) == [.voiceMemo])
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.finder", covering: AppInFront.clock) == [.timer, .stopwatch])
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.finder", covering: "com.apple.Safari").isEmpty)
        #expect(AppInFront.hidden(sources: [:], frontmost: AppInFront.voiceMemos, covering: nil).isEmpty)
    }

    @Test("Full screen, zoomed and filled windows cover the display; smaller ones don't")
    func covers() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 33, width: 1512, height: 880)
        #expect(AppInFront.covers(screen, screen: screen, visible: visible))
        #expect(AppInFront.covers(visible, screen: screen, visible: visible))
        // Filled with the margins tiled windows can have.
        #expect(AppInFront.covers(visible.insetBy(dx: 8, dy: 8), screen: screen, visible: visible))
        // Half the display, or a window in the middle.
        #expect(!AppInFront.covers(CGRect(x: 0, y: 33, width: 756, height: 880), screen: screen, visible: visible))
        #expect(!AppInFront.covers(CGRect(x: 200, y: 150, width: 900, height: 600), screen: screen, visible: visible))
        // On another display.
        #expect(!AppInFront.covers(screen.offsetBy(dx: 1512, dy: 0), screen: screen, visible: visible))
    }

    @Test("The frontmost covering window decides, and one behind another app's doesn't count")
    func covering() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 33, width: 1512, height: 880)
        let small = CGRect(x: 100, y: 100, width: 400, height: 300)
        #expect(AppInFront.covering(windows: [("com.apple.finder", small), ("com.apple.Music", visible)], screen: screen, visible: visible) == "com.apple.Music")
        #expect(AppInFront.covering(windows: [("com.apple.Safari", visible), ("com.apple.Music", visible)], screen: screen, visible: visible) == "com.apple.Safari")
        #expect(AppInFront.covering(windows: [("com.apple.Music", small)], screen: screen, visible: visible) == nil)
    }

    /// The external display on 2026-12-09: Claude's window in front, over Discord zoomed, in a call.
    @Test("A covering window other apps' windows hide much of doesn't count, but its own app's don't hide it")
    func coveringHidden() {
        let screen = CGRect(x: 0, y: 0, width: 2304, height: 1296)
        let visible = CGRect(x: 0, y: 30, width: 2304, height: 1176)
        let claude = CGRect(x: 372, y: 167, width: 1512, height: 898)
        let discord = CGRect(x: 0, y: 30, width: 2304, height: 1176)
        #expect(AppInFront.covering(windows: [("com.anthropic.claudefordesktop", claude), ("com.hnc.Discord", discord)], screen: screen, visible: visible) == nil)
        #expect(AppInFront.covering(windows: [("com.hnc.Discord", claude), ("com.hnc.Discord", discord)], screen: screen, visible: visible) == "com.hnc.Discord")
        // A quarter of the display hidden: still Discord's.
        let quarter = CGRect(x: 0, y: 30, width: 1152, height: 588)
        #expect(AppInFront.covering(windows: [("com.apple.finder", quarter), ("com.hnc.Discord", discord)], screen: screen, visible: visible) == "com.hnc.Discord")
        // A window on another display hides nothing here.
        let elsewhere = CGRect(x: -1512, y: 491, width: 1512, height: 949)
        #expect(AppInFront.covering(windows: [("com.apple.Safari", elsewhere), ("com.hnc.Discord", discord)], screen: screen, visible: visible) == "com.hnc.Discord")
    }

    @Test("What shows of an area past windows in front of it")
    func shown() {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        #expect(AppInFront.shown(area, under: []) == 1)
        #expect(AppInFront.shown(area, under: [area]) == 0)
        #expect(abs(AppInFront.shown(area, under: [CGRect(x: 0, y: 0, width: 500, height: 1000)]) - 0.5) < 0.03)
        // Overlapping windows count once.
        #expect(abs(AppInFront.shown(area, under: [CGRect(x: 0, y: 0, width: 500, height: 1000), CGRect(x: 0, y: 0, width: 500, height: 500)]) - 0.5) < 0.03)
        #expect(AppInFront.shown(area, under: [CGRect(x: 2000, y: 0, width: 500, height: 500)]) == 1)
    }

    @Test("An activity stepped aside leaves the notch; the others keep their order")
    @MainActor func model() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        model.timer = .running(until: .now + 60, total: 60)
        model.stopwatch = .running(since: .now)
        let both = model.activities
        #expect(Set(both) == Set([NotchModel.Activity.timer, .stopwatch]))
        model.appHidden = [.timer]
        #expect(model.activities == [.stopwatch])
        model.appHidden = []
        #expect(model.activities == both)
    }

    @Test("An activity that starts while its app is in front never comes in, and comes in once its app leaves")
    @MainActor func startsInFront() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        var front: String? = AppInFront.clock
        model.appsInFront = {
            AppInFront.hidden(sources: model.timer != nil ? [.timer: [AppInFront.clock]] : [:], frontmost: front, covering: nil)
        }
        model.changeActivityPresentation { model.timer = .running(until: .now + 60, total: 60) }
        #expect(model.activities.isEmpty)
        #expect(model.appHidden == [.timer])
        // Nothing moved: no fold, no growth, no transition under way.
        #expect(!model.activityFolded && !model.activityOpening)
        #expect(model.activityTransitionTask == nil)
        // Its app gone from the front, the next change brings it in.
        front = "com.apple.finder"
        model.changeActivityPresentation {}
        #expect(model.activities == [.timer])
        #expect(model.appHidden.isEmpty)
    }

    @Test("Opened, nothing steps aside or comes back until the notch closes")
    @MainActor func openStays() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        model.timer = .running(until: .now + 60, total: 60)
        model.state = .open
        model.appsInFront = { [.timer] }
        model.changeActivityPresentation {}
        #expect(model.appHidden.isEmpty)
    }

    /// Two displays side by side, as the user has them: the main one and one to its left.
    private static let left = CGRect(x: -1512, y: 0, width: 1512, height: 982)
    private static let main = CGRect(x: 0, y: 0, width: 2304, height: 1296)

    @Test("The app in front is in front on the display its frontmost window is on, and no other")
    func frontOnItsDisplay() {
        let screens = [Self.main, Self.left]
        let onMain: [(app: String?, frame: CGRect)] = [("com.apple.Music", CGRect(x: 300, y: 200, width: 1000, height: 700))]
        #expect(AppInFront.display(of: "com.apple.Music", windows: onMain, screens: screens) == Self.main)
        let onLeft: [(app: String?, frame: CGRect)] = [("com.apple.Music", CGRect(x: -1200, y: 100, width: 900, height: 600))]
        #expect(AppInFront.display(of: "com.apple.Music", windows: onLeft, screens: screens) == Self.left)
        // Across both, the one with most of it.
        let across: [(app: String?, frame: CGRect)] = [("com.apple.Music", CGRect(x: -300, y: 100, width: 1000, height: 600))]
        #expect(AppInFront.display(of: "com.apple.Music", windows: across, screens: screens) == Self.main)
        // Its frontmost window counts, even behind another app's.
        let behind: [(app: String?, frame: CGRect)] = [
            ("com.apple.Safari", CGRect(x: 0, y: 30, width: 2304, height: 1176)),
            ("com.apple.Music", CGRect(x: -1200, y: 100, width: 900, height: 600)),
            ("com.apple.Music", CGRect(x: 300, y: 200, width: 1000, height: 700)),
        ]
        #expect(AppInFront.display(of: "com.apple.Music", windows: behind, screens: screens) == Self.left)
        // With no window on screen it's in front nowhere, and so is nothing.
        #expect(AppInFront.display(of: "com.apple.Music", windows: [], screens: screens) == nil)
        #expect(AppInFront.display(of: nil, windows: onMain, screens: screens) == nil)
    }

    @Test("Clock in front on one display steps its timer aside there, and it keeps showing on the other")
    func perDisplay() {
        let sources = AppInFront.sources(call: nil, timer: true, stopwatch: false, voiceMemo: false, shortcut: false)
        let windows: [(app: String?, frame: CGRect)] = [(AppInFront.clock, CGRect(x: 300, y: 200, width: 1000, height: 700))]
        let front = AppInFront.display(of: AppInFront.clock, windows: windows, screens: [Self.main, Self.left])
        for screen in [Self.main, Self.left] {
            let hidden = AppInFront.hidden(sources: sources, frontmost: front == screen ? AppInFront.clock : nil, covering: nil)
            #expect(hidden == (screen == Self.main ? [.timer] : []))
        }
    }
}
