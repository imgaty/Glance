//
//  AppControlTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import SwiftUI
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

    /// Hears of apps by their processes, with none known from before, for a notch that shows them.
    private static func watch(holding: [(pid: pid_t, reach: AppControl.Reach)] = []) -> AppControlWatch {
        let watch = AppControlWatch(settles: 0.01)
        watch.app = { ("App \($0)", $0 == 9 ? "/System/Library/App 9.app" : "/Applications/App \($0).app") }
        watch.holding = { holding }
        watch.client = { "\($0).5" }
        watch.saved = { AppControlSaved() }
        watch.isShown = { true }
        watch.isTouring = { false }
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

    @Test("An app that controlled the Mac before Glance opened is told of as it opens, and not again as macOS adds it once more")
    func already() {
        let watch = Self.watch(holding: [(7, .controls), (9, .controls), (2, .listens)])
        var told: [AppControl] = []
        watch.catchUp { told.append($0) }
        #expect(told.map(\.apps) == [[Self.app(7), Self.app(2, .listens)]])
        // Listening anew, as after the log's own service started again.
        watch.catchUp()
        for client in ["7.5", "2.5"] { if let line = AppControlLine.read(Self.line("added", client)) { watch.hear(line) { told.append($0) } } }
        #expect(told.count == 1)
        // Another app, given the number of one that has gone.
        if let line = AppControlLine.read(Self.line("added", "7.6")) { watch.hear(line) { told.append($0) } }
        #expect(told.count == 2)
        // With none there's nothing to tell.
        Self.watch(holding: [(9, .controls)]).catchUp { _ in Issue.record("macOS's own isn't told of") }
    }

    /// macOS's own list, as it keeps it: `uses` are who, whom, and when last; `clients`, those in control, which of those that
    /// had their number, and since when.
    private static func kept(_ uses: [(String, String, Double)], clients: Any = [Any](), boot: String = "A") throws -> Data {
        func party(_ key: String) -> [String: Any] {
            key == "*allApps" ? ["identityKey": key, "displayName": ""] : ["identityKey": "bundle:\(key)", "displayName": key.uppercased(), "bundlePath": "/Applications/\(key).app"]
        }
        let state: [String: Any] = [
            "version": 1, "session": ["bootSessionUUID": boot, "auditSessionID": 1],
            "clients": clients,
            "usage": uses.map { ["source": party($0.0), "target": party($0.1), "usage": ["firstUsageTime": 1.0, "lastUsageTime": $0.2]] },
        ]
        return try PropertyListSerialization.data(fromPropertyList: state, format: .binary, options: 0)
    }

    @Test("macOS's list is read with every app on it, the latest first, and what each used")
    func past() throws {
        let data = try Self.kept([("a", "mail", 3), ("b", "*allApps", 9), ("a", "music", 5), ("b", "dock", 2)])
        let past = AppControlSaved.read(data, boot: "A").past
        #expect(past.map(\.bundle) == ["b", "a"])
        #expect(past.map(\.before) == [AppControl.Before(everywhere: true, used: ["DOCK"]), AppControl.Before(everywhere: false, used: ["MUSIC", "MAIL"])])
        // Left from before the Mac started again, or not a list at all.
        #expect(AppControlSaved.read(data, boot: "B").past.isEmpty && AppControlSaved.read(Data([1, 2]), boot: "A").past.isEmpty)
        guard AppControl.isTold else { return }
        #expect(past.allSatisfy { !$0.before.words.contains("liveActivity") && !$0.before.words.contains("%") })
        #expect(past[1].before.words.contains("MUSIC") && past[1].before.words.contains("1"))
    }

    @Test("Those macOS saved as in control are read, the latest first, and either list in another shape leaves the other")
    func inControl() throws {
        func client(_ pid: Int, _ version: Int, since added: Double) -> [String: Any] {
            ["client": ["auditToken": [501, 501, 20, 501, 20, pid, 100_014, version], "identityKey": "bundle:a"], "addedTime": added, "activities": [Any]()]
        }
        let clients = [client(12, 5, since: 3), client(7, 9, since: 8)]
        #expect(AppControlSaved.read(try Self.kept([], clients: clients), boot: "A").inControl == ["7.9", "12.5"])
        #expect(AppControlSaved.read(try Self.kept([], clients: clients), boot: "B").inControl.isEmpty)
        let changed = AppControlSaved.read(try Self.kept([("a", "mail", 3)], clients: ["a": 1]), boot: "A")
        #expect(changed.inControl.isEmpty && changed.past.map(\.bundle) == ["a"])
        var state = try #require(try PropertyListSerialization.propertyList(from: Self.kept([], clients: clients), format: nil) as? [String: Any])
        state["usage"] = "none"
        let data = try PropertyListSerialization.data(fromPropertyList: state, format: .binary, options: 0)
        #expect(AppControlSaved.read(data, boot: "A").inControl == ["7.9", "12.5"])
    }

    @Test("The notch has App Control for as long as any app is in control, and no longer: one that stops or quits is out of it")
    func stays() {
        let watch = Self.watch()
        var running: Set<pid_t> = [1, 2, 7]
        watch.app = { running.contains($0) ? ("App \($0)", "/Applications/App \($0).app") : nil }
        // 7 began before Glance opened; 8 has gone, and another process has its number.
        watch.saved = { AppControlSaved(inControl: ["7.5", "8.4"]) }
        func hear(_ result: String, _ client: String) { AppControlLine.read(Self.line(result, client)).map { watch.hear($0) { _ in } } }
        #expect(watch.control == nil)
        watch.update()
        #expect(watch.control?.apps == [Self.app(7)])
        hear("added", "1.5")
        #expect(watch.control?.apps == [Self.app(1), Self.app(7)])
        hear("added", "2.5")
        hear("expired", "1.5")
        #expect(watch.control?.apps == [Self.app(2), Self.app(7)])
        // It quits, of which macOS says nothing.
        running.remove(2)
        watch.publish()
        #expect(watch.control?.apps == [Self.app(7)])
        // Said to have stopped, whatever macOS saved a moment before.
        hear("removed", "7.5")
        #expect(watch.control == nil)
        hear("added", "7.5")
        #expect(watch.control?.apps == [Self.app(7)])
    }

    @Test("Put in the notch after an app took control, it shows and is told of; taken out of it, neither")
    func comesToTheNotch() async throws {
        let watch = Self.watch(holding: [(7, .controls)])
        var shown = false, told: [AppControl] = []
        watch.isShown = { shown }
        watch.catchUp { told.append($0) }
        if let line = AppControlLine.read(Self.line("added", "1.5")) { watch.hear(line) { told.append($0) } }
        #expect(watch.control == nil && told.isEmpty)
        shown = true
        watch.update()
        #expect(watch.control?.apps == [Self.app(1), Self.app(7)])
        try await settle("Told of once it's in the notch") { told.map(\.apps) == [[Self.app(1), Self.app(7)]] }
        shown = false
        watch.update()
        #expect(watch.control == nil)
        (shown, told) = (true, [])
        watch.update()
        try await settle("Told of again") { told.count == 1 }
    }

    @Test("Those on macOS's list from before come after those at it now, each once, and alone aren't told of")
    func everyone() throws {
        let past = AppControlSaved.read(try Self.kept([("App 7", "mail", 4), ("claude", "mail", 3), (Bundle.main.bundleIdentifier ?? "none", "mail", 2)]), boot: nil).past
        let watch = Self.watch(holding: [(7, .controls)])
        watch.saved = { AppControlSaved(past: past) }
        var told: [AppControl] = []
        watch.catchUp { told.append($0) }
        #expect(told.first?.apps.prefix(2).map(\.name) == ["App 7", "CLAUDE"])
        #expect(told.first?.apps.first?.before == nil && told.first?.apps[1].before?.used == ["MAIL"])
        #expect(Set(told.first?.apps.map(\.pid) ?? []).count == told.first?.apps.count)
        let idle = Self.watch()
        idle.saved = { AppControlSaved(past: past) }
        idle.catchUp { _ in Issue.record("None is at it now") }
        #expect(idle.control == nil)
    }

    @Test("An app's icon brings it forward; a program that's no app has none to bring")
    func bringsForward() {
        func app(_ path: String) -> AppControl.App { AppControl.App(pid: 1, name: "One", path: path, reach: .listens) }
        #expect(app("/Applications/One.app").opens && app("/Applications/One.app/").opens)
        #expect(!app("/opt/homebrew/bin/one").opens)
    }

    @Test("A process goes by the number macOS's log has it by")
    func numbered() {
        let parts = AppControlWatch().client(getpid()).split(separator: ".")
        #expect(parts.first == "\(getpid())" && parts.count == 2 && parts.last.flatMap { Int32($0) } ?? 0 > 0)
    }

    @Test("What the welcome tour keeps from the notch is told once that's over, unless it has ended by then")
    func afterTheTour() async throws {
        let watch = Self.watch(holding: [(7, .controls)])
        var told: [AppControl] = [], touring = true, there = true
        watch.isTouring = { touring }
        watch.app = { $0 != 1 || there ? ("App \($0)", "/Applications/App \($0).app") : nil }
        watch.catchUp { told.append($0) }
        if let line = AppControlLine.read(Self.line("added", "1.5")) { watch.hear(line) { told.append($0) } }
        #expect(told.isEmpty)
        (touring, there) = (false, false)
        watch.tourEnded()
        try await settle("Told as the tour ends") { told.map(\.apps) == [[Self.app(7)]] }
        // Nothing waits any more.
        watch.tourEnded()
        try await Task.sleep(for: .milliseconds(60))
        #expect(told.count == 1)
    }

    @Test("It opens to a row as tall as the screen shared's, wide enough for every app's words, with a camera in it or not")
    func opens() {
        let alert = AppControl.example.alert
        #expect(!alert.stays && !alert.tall && !alert.kind.showsInTour && alert.name == AppControl.example.apps[0].name)
        #expect(!AppControl.isTold || !AppControl.example.apps[0].words.contains("liveActivity"))
        for camera in [true, false] {
            let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: camera), edge = TimerLayout.buttonEdge(32)
            (model.expanded, model.state) = (.control, .open)
            for count in 1...5 {
                let control = AppControl(apps: (1...count).map { Self.app(pid_t($0), $0 == 2 ? .listens : .controls) })
                model.control = control
                #expect(model.metrics.height == RecordingLook.openHeight(.sharing(ScreenSharing(apps: [])), restingHeight: 32))
                let icons = AppRow.icons(count, restingHeight: 32)
                #expect(icons == TimerLayout.content(32) * CGFloat(min(count, 3)) + TimerLayout.circleGap(32) * CGFloat(min(count, 3) - 1))
                for app in control.apps {
                    model.controlApp = app.id
                    let words = (app.words as NSString).size(withAttributes: [.font: AppRow.font]).width
                    #expect(model.metrics.bodyWidth - edge * 2 - icons - LiveActivityView.cameraGap >= words)
                    #expect(!camera || (model.metrics.bodyWidth - 185) / 2 >= LiveActivityView.cameraGap + icons + edge)
                }
            }
        }
    }

    /// The user, 2026-11-28, of every Live Activity: "the sides and bottom padding is to be consistent at all times";
    /// 2026-12-24, of this one: "keep the elements the same size as in other live activities".
    @Test("Opened, an app's icon is as large as the other activities' pictures, and as far from the end as from the top and bottom", arguments: [true, false])
    func iconsStand(camera: Bool) throws {
        let h: CGFloat = camera ? 32 : 30, side = TimerLayout.content(h), edge = TimerLayout.buttonEdge(h), scale: CGFloat = 4
        for apps in [1, 2] {
            let control = AppControl(apps: Array(AppControl.example.apps.prefix(apps)))
            let width = AppControlRow.width(of: control, turnedTo: nil, restingHeight: h, camera: 185, hasCamera: camera)
            let row = AppControlRow(control: control, turnedTo: nil, restingHeight: h, camera: 185, width: width, turn: { _ in }, open: { _ in }).environment(\.hasCamera, camera)
            let renderer = ImageRenderer(content: row)
            renderer.scale = scale
            let image = try #require(renderer.cgImage), size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
            // The last icon alone: the words stay clear of it.
            let from = size.width - edge - side - TimerLayout.circleGap(h) / 2
            let icon = try #require(image.cropping(to: CGRect(x: from * scale, y: 0, width: (size.width - from) * scale, height: size.height * scale)))
            let ink = SystemActivityView.ink(of: NSImage(cgImage: icon, size: NSSize(width: size.width - from, height: size.height)))
            // Its picture has a faint shadow round the square.
            #expect(size.height == TimerLayout.rowHeight(h) && abs(ink.width - side) < 1.5 && abs(ink.height - side) < 1.5)
            for room in [size.width - from - ink.maxX, ink.minY, size.height - ink.maxY] { #expect(abs(room - edge) < 1) }
        }
    }

    @Test("Turned to another app, the row stays on it while it's there, or else goes back to the first")
    func turns() {
        let control = AppControl(apps: [Self.app(1), Self.app(2)])
        #expect(control.app(nil) == Self.app(1) && control.app("2") == Self.app(2) && control.app("3") == Self.app(1))
    }

    /// The user, 2026-12-27, with music playing: "app control should appear on the notch".
    @Test("Anything else going on has the notch before App Control, which is detached beside it, unless there's another for that")
    func comesLast() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        model.control = AppControl.example
        #expect(model.activities == [.control] && model.wing > 0 && model.expansion(fromBubble: false) == .control && model.opensStraight == false)
        // Music starts after it, and takes the notch, with App Control beside it to open.
        model.activity = true
        #expect(model.activities == [.music, .control] && model.second == .control && model.detached == .control)
        #expect(model.expansion(fromBubble: false) == nil && model.expansion(fromBubble: true) == .control)
        model.stopwatch = .running(since: .now)
        #expect(model.activities == [.music, .stopwatch, .control] && model.second == .stopwatch)
        #expect(NotchModel.controlLast([.control, .timer]) == [.timer, .control] && NotchModel.controlLast([.timer]) == [.timer])
    }

    @Test("An app that takes control while something else has the notch is said over it, and opens from there to App Control")
    func opensFromItsAnnouncement() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        model.activity = true
        model.control = AppControl.example
        #expect(model.announced == nil)
        model.alert = AppControl.example.alert
        #expect(model.announced == .control && model.expansion(fromBubble: false) == .control)
        model.expanded = .control
        #expect(model.opensStraight)
        // Something else announced opens to what has the notch.
        model.alert = ActivityBench.focus()
        #expect(model.announced == nil && model.expansion(fromBubble: false) == nil && !model.opensStraight)
    }

    @Test("There all day, App Control alone doesn't make a player to open, and has a control on the keyboard for each app")
    func noPlayer() {
        #expect(NotchController.playerEmpty(hasMedia: false, activities: [.control]))
        #expect(!NotchController.playerEmpty(hasMedia: false, activities: [.timer, .control]) && !NotchController.playerEmpty(hasMedia: true, activities: [.control]))
        #expect(!NotchController.songOutOfSight(playing: false, activities: [.control]))
        #expect(AppRowIcons.controls(among: 2) == [.activityFirst, .activitySecond] && AppRowIcons.controls(among: 9).count == 4)
    }

    @Test("In the notch, a press opens it to every app, one that begins is in the row at once, and one said over something else opens to it")
    func inTheNotch() async throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main), here = screen.notchID
        let place = ActivityDisplay.shared, before = (place.focused, place.inSight, place.notches.value)
        (place.focused, place.inSight) = ({ here }, { _ in true })
        place.notches.send([here])
        let controller = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: NowPlaying(followsPlayers: false)))
        let model = controller.model, watch = AppControlWatch.shared, activities = Activities.shared
        defer {
            watch.bench(nil)
            activities.dismiss(.control)
            controller.tearDown()
            (place.focused, place.inSight) = (before.0, before.1)
            place.notches.send(before.2)
        }
        watch.bench(AppControl(apps: [Self.app(1)]))
        try await settle("It's beside the camera") { model.activities == [.control] && !model.folded && model.wing > 0 }
        model.openNotch()
        try await settle("Opened to it, not to the tray or an empty player") { model.state == .open && model.expanded == .control && model.page == .player }
        let both = AppControl(apps: [Self.app(2), Self.app(1)])
        watch.bench(both)
        activities.post(both.alert)
        #expect(model.alert == nil && model.state == .open && model.control == both)
        try await settle("Nothing behind it waits for what isn't said") { activities.alert == nil }
        watch.bench(nil)
        try await settle("Closed as the last one stops") { model.state == .closed && model.activities.isEmpty }

        // Something else has the notch.
        model.changeActivityPresentation { model.stopwatch = .running(since: .now) }
        watch.bench(both)
        activities.post(both.alert)
        try await settle("Said over it") { model.alert?.kind == .control && !model.folded }
        model.openNotch()
        try await settle("Opened to it") { model.state == .open && model.expanded == .control && model.alert == nil }
        #expect(activities.alert == nil)
    }

    @Test("The notch shows its name in Settings only on a Mac that tells of it")
    func listed() {
        #expect(ActivitiesPage.kinds.contains { $0.keys == [Preferences.activityControl] } == AppControl.isTold)
        #expect(PreviewActivity.turnedOn(in: UserDefaults(suiteName: "AppControlTests")!, hasBattery: true).contains(.control) == AppControl.isTold)
    }
}
