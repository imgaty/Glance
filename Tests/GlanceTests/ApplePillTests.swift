//
//  ApplePillTests.swift
//  GlanceTests
//
//  Created by Gaty on 26/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// Scripts stand in for the programs that run Apple's code, which `MacActivitiesTests` asks for each.
@MainActor
struct ApplePillTests {
    init() { _ = NSApplication.shared }

    private let folder = FileManager.default.temporaryDirectory.appending(path: "Glance-apple-pill-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// Which moment the app's is asked to show.
    private struct Order: Decodable { var title: String, start: Double, stopped: Double?, laps: [Double], isMuted: Bool, isVideo: Bool, picture: String?, levels: String?, shows: Bool }

    /// What the menu bar's code is told.
    private struct Bar: Decodable {
        struct Layer: Decodable { var number: UInt32, size: CGSize }
        var kind: String, name: String, layers: [String: Layer], tint: [Double]?, place: CGRect, click: String?
    }

    private func told<Line: Decodable>(_ name: String, _: Line.Type = Order.self) -> [Line] {
        let lines = (try? String(contentsOf: folder.appending(path: name), encoding: .utf8))?.split(separator: "\n") ?? []
        return lines.compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) }
    }

    /// The menu bar's code says how much room there is. An app's does `script` once it's told to be ready, and then keeps what
    /// it's told, a line each, as the menu bar's does, which has every pill and its card come and go as Apple's would.
    @available(macOS 27.3, *)
    private func pills(_ script: String) throws -> ApplePills {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bar = """
            echo started >> bars; read -r line; echo 'rooms {"a room": 1}'
            while read -r line; do echo "$line" >> bar; kind=${line#*'"kind":"'}; kind=${kind%%'"'*}; case "$line" in
            *'"click":"pill"'*) echo "$kind card 10 20 260.0 60.0 101" ;;
            *'"click":"elsewhere"'*) echo "$kind card " ;;
            *) echo "$kind pill 7 64.5 32.0"; echo "$kind copy 9 64.5 30.0" ;;
            esac; done; touch barOver
            """
        for program in [PillsHelper.program, PillsHelper.catalyst] {
            let file = folder.appending(path: program.lastPathComponent)
            let app = "echo \"$3\" > room; read -r line; echo \"$line\" >> app\n\(script)\nwhile read -r line; do echo \"$line\" >> app; done; touch over"
            try Data("#!/bin/sh\ncd '\(folder.path)'\nif [ \"$1\" = menuBar ]; then\n\(bar)\nelse\n\(app)\nfi".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        return ApplePills(helpers: folder)
    }

    private static let layers = "compactLeading 1 23.0 24.0\\ncompactTrailing 2 32.5 24.0\\nbanner 3 260.0 60.0\\n"

    @Test("A pill waits, goes on from the time it's at once it's seen, opens and closes as the menu bar's code says, and is as new the next time")
    func timer() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        // It's heard whole however it's said, and what Apple's own code has to say with it is let be.
        let pills = try pills("printf 'compactLeading 1 23.0 2'; sleep 0.1; printf '4.0\\nApple says 1 2 3\\n\(Self.layers)buttons [[16.0, 11.0, 38.0, 38.0], [62.0, 11.0, 38.0, 38.0]]\\n'")
        let pill = try #require(await pills.pill(.timer, nil))
        #expect(pills.ready(.timer) == nil)
        #expect(await pill.isThere() && pills.ready(.timer) === pill)
        #expect(pill.pill == .init(number: 7, size: CGSize(width: 64.5, height: 32)) && !pill.isOpen)
        try await settle("Not all of it") { pill.buttons.count == 2 && pill.copy?.number == 9 }
        // The app's is told how much room there is as it starts, and the menu bar's what it draws.
        #expect(try String(contentsOf: folder.appending(path: "room"), encoding: .utf8) == "{\"a room\": 1}\n")
        let bar = try #require(told("bar", Bar.self).last)
        #expect(bar.layers.mapValues(\.number) == ["compactLeading": 1, "compactTrailing": 2, "banner": 3] && bar.kind == "timer" && bar.name == String(localized: "Timer") && bar.tint == nil)

        let start = Date.now - 40
        var left = 0
        pill.show(since: start)
        pill.leaves = { left += 1 }
        try await settle("Never shown") { told("app").count == 2 }
        #expect(told("app").map(\.shows) == [false, true] && told("app").allSatisfy { $0.title.isEmpty && $0.picture == nil })
        #expect(abs(told("app")[1].start - start.timeIntervalSinceReferenceDate) < 0.001 && told("app")[1].stopped == nil)
        let first = NotchController.readsRightToLeft ? 62.0 : 16
        #expect(pill.buttons[0].place == CGRect(x: first, y: 11, width: 38, height: 38) && pill.buttons[0].name == String(localized: "Pause"))

        // Pressed, it opens to its card, and anywhere else closes that.
        let place = CGRect(x: 100, y: 0, width: 64.5, height: 32)
        pill.click(.pill, at: .init(own: place, copy: nil))
        try await settle("Never opens") { pill.card == .init(frame: CGRect(x: 10, y: 20, width: 260, height: 60), level: 101) }
        #expect(told("bar", Bar.self).last?.click == "pill" && told("bar", Bar.self).last?.place == place)
        pill.click(.elsewhere)
        try await settle("Never closes") { !pill.isOpen }

        pill.buttons[0].press()
        try await settle("Never stopped") { told("app").count == 3 }
        let stopped = try #require(told("app")[2].stopped)
        #expect(told("app")[2].start == told("app")[1].start && pill.buttons[0].name == String(localized: "Resume"))
        try await Task.sleep(for: .seconds(0.2))
        pill.buttons[0].press()
        try await settle("Never went on") { told("app").count == 4 }
        // From where it was.
        #expect(told("app")[3].stopped == nil && abs(told("app")[3].start - told("app")[1].start - (Date.now.timeIntervalSinceReferenceDate - stopped)) < 0.15)
        #expect(left == 0 && pill.buttons[1].name == String(localized: "Stop"))
        pill.buttons[1].press()
        #expect(left == 1 && told("app").count == 4)

        // Stopped and open as it goes: its card closes, and once macOS has it out of the menu bar it waits again.
        pill.buttons[0].press()
        pill.click(.pill)
        try await settle("Never opens again") { pill.isOpen }
        pill.hide()
        try await settle("Never closes as it goes") { !pill.isOpen }
        #expect(told("app").last?.shows == true)
        try await settle("Never rests") { told("app").last?.shows == false }
        #expect(told("app").last?.stopped == nil && pill.buttons[0].name == String(localized: "Pause") && pills.ready(.timer) === pill)
        pills.forget()
        #expect(pills.ready(.timer) == nil)
        try await settle("Never quits") { ["over", "barOver"].allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) } }
        #expect(left == 1)
    }

    @Test("One of each kind waits, all of them in one menu bar")
    func everyKind() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        let pills = try pills("printf '\(Self.layers)'"), all = ApplePill.Kind.allCases
        pills.prepare(nil)
        try await settle("Not all of them") { all.allSatisfy { pills.ready($0) != nil } }
        #expect(Set(told("bar", Bar.self).map(\.kind)) == Set(all.map(\.rawValue)) && told("app").count == all.count && !told("app").contains(where: \.shows))
        #expect(try String(contentsOf: folder.appending(path: "bars"), encoding: .utf8) == "started\n")
        // Each hears only what's its own.
        pills.ready(.call)?.click(.pill)
        try await settle("Never opens") { pills.ready(.call)?.isOpen == true }
        #expect(all.filter { pills.ready($0)?.isOpen == true } == [.call])
        pills.forget()
    }

    @Test("Every button of a card does to what's made up what Apple's does, and a card with one button ends with it")
    func buttons() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        for (kind, count, names) in [
            (ApplePill.Kind.call, 5, ["Video", "Mute", "End"]), (.stopwatch, 2, ["Pause", "Lap"]), (.recognition, 1, ["Stop"]),
            // Should a macOS have another number of them, which is which isn't known any longer, but for the last.
            (.call, 4, ["End"]), (.timer, 1, ["Stop"]),
        ] {
            let places = (0..<count).map { [16.0 + 54 * Double($0), 68, 38, 38] }
            let pills = try pills("printf '\(Self.layers)buttons \(places)\\ntint 1.0 0.5 0.0 1.0\\n'"), pill = try #require(await pills.pill(kind, nil))
            pill.show(since: .now - ActivityTurns.stopwatch.gone)
            var left = 0
            pill.leaves = { left += 1 }
            // What an app has its card's glass tinted with is passed on.
            try await settle("No buttons for \(kind)") { !pill.buttons.isEmpty && told("bar", Bar.self).last?.tint == [1, 0.5, 0, 1] && told("app").last?.shows == true }
            #expect(pill.buttons.map(\.name) == names.map { String(localized: String.LocalizationValue($0)) })
            let last = NotchController.readsRightToLeft ? places[0][0] : places[count - 1][0]
            #expect(Double(pill.buttons.last?.place.minX ?? 0) == last)
            // Only what's to be recognized has a sound.
            let levels = try #require(told("app").last).levels
            #expect((levels != nil) == (kind == .recognition))
            if let levels { #expect(try Data(contentsOf: URL(filePath: levels)).count % 6 == 0) }
            func press(_ button: Int) async throws -> Order {
                let count = told("app").count
                pill.buttons[button].press()
                try await settle("Nothing done by \(names[button])") { told("app").count > count }
                return try #require(told("app").last)
            }
            if names.count == 3 {
                #expect(try await press(0).isVideo)
                let muted = try await press(1)
                #expect(muted.isMuted && muted.isVideo && pill.buttons[1].name == String(localized: "Unmute"))
                #expect(try await !press(1).isMuted)
            } else if kind == .stopwatch {
                // It comes with one done, for the line there is for it on Clock's card.
                #expect(told("app").last?.laps == [ActivityTurns.stopwatch.lap])
                let laps = try await press(1).laps
                #expect(laps.count == 2 && abs(laps[1] - ActivityTurns.stopwatch.gone) < 1)
                #expect(try await press(0).stopped != nil && pill.buttons.map(\.name) == ["Resume", "Stop"].map { String(localized: String.LocalizationValue($0)) })
            }
            #expect(left == 0)
            pill.buttons.last?.press()
            #expect(left == 1)
            pills.forget()
            try FileManager.default.removeItem(at: folder)
        }
    }

    @Test("Glance's own buttons lie right over Apple's on an open card, take every press there, and go with it")
    func card() throws {
        guard #available(macOS 27.3, *) else { return }
        // Off every display.
        let card = PillCard(), place = ApplePill.Card(frame: CGRect(x: -30000, y: 500, width: 260, height: 60), level: Int(CGWindowLevelForKey(.popUpMenuWindow)))
        var pressed: [String] = []
        func buttons(_ names: [String]) -> [ApplePill.CardButton] {
            names.enumerated().map { index, name in .init(name: name, place: CGRect(x: 16 + 46 * Double(index), y: 11, width: 38, height: 38)) { pressed.append(name) } }
        }
        card.show(buttons(["Pause", "Stop"]), on: nil)
        #expect(card.panel == nil)
        card.show(buttons(["Pause", "Stop"]), on: place)
        let panel = try #require(card.panel), view = try #require(panel.contentView), presses = view.subviews.compactMap { $0 as? NSButton }
        #expect(panel.frame == place.frame && !panel.ignoresMouseEvents && view.isFlipped)
        // Under it, every press would go to Apple's, as it did (the user, 2026-12-27).
        #expect(panel.level.rawValue > place.level && NSWindow.windowNumbers(options: .allSpaces)?.contains(panel.windowNumber as NSNumber) == true)
        #expect(presses.map { $0.accessibilityLabel() } == ["Pause", "Stop"] && presses.map(\.frame.minX) == [16, 62] && presses.allSatisfy { $0.acceptsFirstMouse(for: nil) })
        // Nothing beside them is anything else's.
        #expect(view.hitTest(CGPoint(x: 200, y: 30)) === view)
        // After `performClick` the tests' program ends a second later, with no word of it.
        func press() { presses[0].sendAction(presses[0].action, to: presses[0].target) }
        press()
        // The same ones do what's new: the pointer may still be down on one.
        card.show(buttons(["Resume", "Stop"]), on: place)
        #expect(view.subviews.first === presses[0] && presses[0].accessibilityLabel() == "Resume")
        press()
        #expect(pressed == ["Pause", "Resume"])
        card.show([], on: nil)
        #expect(card.panel == nil && panel.ignoresMouseEvents)
    }

    @Test("A press on the pill is taken by what shows it, before macOS lights up the item")
    func press() throws {
        guard #available(macOS 27.3, *) else { return }
        let view = LiveView(), button = NSButton(frame: CGRect(x: 0, y: 0, width: 64, height: 24))
        var count = 0
        view.pressed = { count += 1 }
        view.frame = button.bounds
        button.addSubview(view)
        let window = NSWindow(contentRect: CGRect(x: -30000, y: 500, width: 64, height: 24), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = button
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        #expect(button.hitTest(CGPoint(x: 30, y: 12)) === view)
        let down = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: CGPoint(x: 30, y: 12), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        window.sendEvent(down)
        #expect(count == 1)
        #expect(!button.isHighlighted)
    }

    @Test("AirDrop's is told who sends, as the rest is in its own words, and has a photo to show")
    func sends() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        let pills = try pills("printf '\(Self.layers)'"), pill = try #require(await pills.pill(.airDrop, nil))
        #expect(await pill.isThere())
        let told = try #require(told("app").first), photo = try #require(told.picture)
        #expect(told.title == ActivityTurns.airDrop.sender && NSImage(contentsOfFile: photo) != nil)
        pills.forget()
    }

    @Test("One that macOS no longer has isn't waited for, and one that quits later is let go")
    func quits() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(await ApplePills(helpers: folder).pill(.timer, nil) == nil)
        let none = try pills("echo \"can't: Missing\"; exit 1"), start = ContinuousClock.now, gone = await none.pill(.airDrop, nil)
        #expect(await gone?.isThere() != true && none.ready(.airDrop) == nil)
        #expect(ContinuousClock.now - start < .seconds(2))
        none.forget()
        let some = try pills("printf '\(Self.layers)'; read -r line; sleep 0.3; exit 1"), quits = try #require(await some.pill(.shortcut, nil))
        var left = 0
        #expect(await quits.isThere())
        quits.show(since: .now)
        quits.leaves = { left += 1 }
        try await settle("Never let go") { left == 1 }
        #expect(await !quits.isThere() && some.ready(.shortcut) == nil)
        // The next time it's a new one.
        #expect(await some.pill(.shortcut, nil) !== quits)
        some.forget()
    }
}
