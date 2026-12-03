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
/// one; the rest stay.
@Suite("Activities stepping aside for their app")
struct AppInFrontTests {
    private func call(_ app: String?, _ phase: CallShown.Phase) -> CallShown {
        CallShown(name: "Sam Taylor", over: "Phone", app: app, phase: phase)
    }

    @Test("Each activity's app, and those that never step aside")
    func sources() {
        let all = AppInFront.sources(
            music: "com.spotify.client", call: call("com.apple.mobilephone", .connected(since: .now)), timer: true, stopwatch: true,
            voiceMemo: true, shortcut: true)
        #expect(all[.music] == "com.spotify.client")
        #expect(all[.call] == AppInFront.faceTime)
        #expect(all[.timer] == AppInFront.clock)
        #expect(all[.stopwatch] == AppInFront.clock)
        #expect(all[.voiceMemo] == AppInFront.voiceMemos)
        #expect(all[.shortcut] == AppInFront.shortcuts)
        // A call that rings wants an answer; one without an app has nowhere to be.
        let ringing = AppInFront.sources(music: nil, call: call("com.apple.FaceTime", .ringing), timer: false, stopwatch: false, voiceMemo: false, shortcut: false)
        #expect(ringing.isEmpty)
        let nowhere = AppInFront.sources(music: nil, call: call(nil, .calling), timer: false, stopwatch: false, voiceMemo: false, shortcut: false)
        #expect(nowhere.isEmpty)
        // A helper's call shows in its app.
        #expect(AppInFront.callApp("com.hnc.Discord.helper.Renderer") == "com.hnc.Discord")
    }

    @Test("Only the activity whose app is in front, or covers the display, steps aside")
    func hidden() {
        let sources: [NotchModel.Activity: String] = [.music: "com.apple.Music", .timer: AppInFront.clock, .stopwatch: AppInFront.clock]
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.Music", covering: nil) == [.music])
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.finder", covering: AppInFront.clock) == [.timer, .stopwatch])
        #expect(AppInFront.hidden(sources: sources, frontmost: "com.apple.finder", covering: "com.apple.Safari").isEmpty)
        #expect(AppInFront.hidden(sources: [:], frontmost: "com.apple.Music", covering: nil).isEmpty)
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
        var front: String? = "com.spotify.client"
        model.appsInFront = {
            AppInFront.hidden(sources: model.activity ? [.music: "com.spotify.client"] : [:], frontmost: front, covering: nil)
        }
        model.changeActivityPresentation { model.activity = true }
        #expect(model.activities.isEmpty)
        #expect(model.appHidden == [.music])
        // Nothing moved: no fold, no growth, no transition under way.
        #expect(!model.activityFolded && !model.activityOpening)
        #expect(model.activityTransitionTask == nil)
        // Its app gone from the front, the next change brings it in.
        front = "com.apple.finder"
        model.changeActivityPresentation {}
        #expect(model.activities == [.music])
        #expect(model.appHidden.isEmpty)
    }

    @Test("Opened, nothing steps aside or comes back until the notch closes")
    @MainActor func openStays() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        model.activity = true
        model.state = .open
        model.appsInFront = { [.music] }
        model.changeActivityPresentation {}
        #expect(model.appHidden.isEmpty)
    }
}
