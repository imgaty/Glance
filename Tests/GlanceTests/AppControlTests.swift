//
//  AppControlTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing
@testable import Glance

@MainActor
struct AppControlTests {
    private static func line(_ result: String, _ client: String = "4711.52", activity: String = "interacting") -> String {
        "event=diu v=1 side=agent result=\(result) client=\(client) reporter=- approval=global activity=\(activity) attr=- | team=<private>"
    }

    private static func app(_ pid: pid_t, _ reach: AppControl.Reach = .controls) -> AppControl.App {
        AppControl.App(pid: pid, name: "App \(pid)", path: "/Applications/App \(pid).app", reach: reach)
    }

    /// Hears of apps by their processes, with none known from before.
    private static func watch(holding: [(pid: pid_t, reach: AppControl.Reach)] = []) -> AppControlWatch {
        let watch = AppControlWatch()
        watch.app = { ("App \($0)", $0 == 9 ? "/System/Library/App 9.app" : "/Applications/App \($0).app") }
        watch.holding = { holding }
        return watch
    }

    @Test("An app joining macOS's list is read with its process and what it does, and so is one leaving it")
    func reads() {
        #expect(AppControlLine.read(Self.line("added")) == AppControlLine(client: "4711.52", pid: 4711, event: .began(.controls)))
        #expect(AppControlLine.read(Self.line("added", activity: "listening"))?.event == .began(.listens))
        #expect(AppControlLine.read(Self.line("added", activity: "-"))?.event == .began(.controls))
        for result in ["removed", "expired"] { #expect(AppControlLine.read(Self.line(result))?.event == .ended) }
        for result in ["accepted", "approval", "shown", "hidden"] { #expect(AppControlLine.read(Self.line(result)) == nil) }
        #expect(AppControlLine.read(Self.line("added", "-")) == nil && AppControlLine.read("Agent list now has 2 agents") == nil)
    }

    @Test("Each app is told of once for as long as it runs, and one that's gone never")
    func once() {
        let watch = Self.watch()
        watch.app = { $0 == 3 ? nil : ("App \($0)", "/Applications/App \($0).app") }
        var told: [String] = []
        // The third 1 is another app, given the number of the first, which has gone.
        for client in ["1.5", "1.5", "3.6", "2.7", "1.5", "1.8"] {
            guard let line = AppControlLine.read(Self.line("added", client)) else { continue }
            watch.hear(line) { told.append($0.apps[0].name) }
        }
        #expect(told == ["App 1", "App 2", "App 1"])
    }

    @Test("With an app that begins come the others that control the Mac now: not macOS's own, nor any that stopped")
    func several() {
        let watch = Self.watch(holding: [(7, .listens), (9, .controls), (2, .listens)])
        var told: [AppControl] = []
        func hear(_ result: String, _ client: String) {
            if let line = AppControlLine.read(Self.line(result, client)) { watch.hear(line) { told.append($0) } }
        }
        hear("added", "1.5")
        #expect(told.last?.apps == [Self.app(1), Self.app(7, .listens), Self.app(2, .listens)])
        hear("added", "2.6")
        #expect(told.last?.apps == [Self.app(2), Self.app(1), Self.app(7, .listens)])
        hear("expired", "1.5")
        hear("added", "4.8")
        #expect(told.last?.apps == [Self.app(4), Self.app(2), Self.app(7, .listens)])
        #expect(told.count == 3)
        #expect(AppControlWatch.isApples("/usr/sbin/universalaccessd") && !AppControlWatch.isApples("/usr/local/bin/keys"))
    }

    @Test("It shows for a moment, and extends to a row as tall as the screen shared's, wide enough for every app's words")
    func shows() throws {
        let alert = AppControl.example.alert
        #expect(!alert.stays && !alert.tall && !alert.kind.showsInTour && alert.name == AppControl.example.apps[0].name)
        #expect(!AppControl.isTold || !AppControl.example.apps[0].words.contains("liveActivity"))
        let closed = CGSize(width: 185, height: 32), edge = TimerLayout.buttonEdge(32)
        for count in 1...5 {
            let control = AppControl(apps: (1...count).map { Self.app(pid_t($0), $0 == 2 ? .listens : .controls) })
            let wing = try #require(NotchController.extendedWing(for: control.alert, closed: closed))
            let icons = AppRow.icons(count, restingHeight: 32)
            #expect(icons == TimerLayout.content(32) * CGFloat(min(count, 3)))
            #expect(wing >= LiveActivityView.cameraGap + icons + edge)
            let words = control.apps.map { ($0.words as NSString).size(withAttributes: [.font: AppRow.font]).width }.max() ?? 0
            #expect(closed.width + wing * 2 - edge * 2 - icons - LiveActivityView.cameraGap >= words)
        }
        let model = NotchModel(closedSize: closed, layout: .top, hasCamera: true)
        (model.alert, model.alertExtended) = (alert, true)
        #expect(model.restingHeight == RecordingLook.openHeight(.sharing(ScreenSharing(apps: [])), restingHeight: 32))
    }

    @Test("Pressing an icon turns the row to its app, until something else is announced")
    func turns() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true), control = AppControl(apps: [Self.app(1), Self.app(2)])
        model.alert = control.alert
        #expect(control.app(model.alertApp) == Self.app(1))
        model.press(Self.app(2))
        #expect(control.app(model.alertApp) == Self.app(2))
        // One that isn't in the row does nothing.
        model.press(Self.app(3))
        #expect(model.alertApp == 2)
        model.alert = AppControl(apps: [Self.app(4), Self.app(2)]).alert
        #expect(model.alertApp == nil)
    }

    @Test("With more apps than there's room for, the lit one's neighbors show, so every one can be reached")
    func reaches() {
        #expect(AppControlExtendedView.shown(of: 2, lit: 1) == 0..<2 && AppControlExtendedView.shown(of: 3, lit: 2) == 0..<3)
        #expect((0..<5).map { AppControlExtendedView.shown(of: 5, lit: $0) } == [0..<3, 0..<3, 1..<4, 2..<5, 2..<5])
    }

    @Test("The notch shows its name in Settings only on a Mac that tells of it")
    func listed() {
        #expect(ActivitiesPage.kinds.contains { $0.keys == [Preferences.activityControl] } == AppControl.isTold)
        #expect(PreviewActivity.turnedOn(in: UserDefaults(suiteName: "AppControlTests")!, hasBattery: true).contains(.control) == AppControl.isTold)
    }
}
