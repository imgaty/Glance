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
        var kind: String, name: String, layers: [String: Layer], tint: [Double]?, uses: String?, place: CGRect, click: String?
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
        // macOS says at the end of its pill what of the Mac's an app uses.
        try await settle("Not told what they use") { Set(told("bar", Bar.self).filter { $0.uses != nil }.map(\.kind)) == ["call", "voiceMemo"] }
        #expect(told("bar", Bar.self).filter { !$0.layers.isEmpty }.allSatisfy { $0.uses == ["call": "camera", "voiceMemo": "mic"][$0.kind] })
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
            (ApplePill.Kind.call, 5, ["Video", "Mute", "More", "End"]), (.stopwatch, 2, ["Pause", "Lap"]), (.recognition, 1, ["Stop"]),
            // Should a macOS have another number of them, which is which isn't known any longer, but for the last.
            (.call, 3, ["End"]), (.timer, 1, ["Stop"]),
        ] {
            let places = (0..<count).map { [16.0 + 54 * Double($0), 68, 38, 38] }
            let pills = try pills("printf '\(Self.layers)buttons \(places)\\ntint 1.0 0.5 0.0 1.0\\n'"), pill = try #require(await pills.pill(kind, nil))
            pill.show(since: .now - 48)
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
            if names.count == 4 {
                // It comes with its camera on.
                #expect(told("app").last?.isVideo == true)
                #expect(try await !press(0).isVideo)
                let muted = try await press(1)
                #expect(muted.isMuted && !muted.isVideo && pill.buttons[1].name == String(localized: "Unmute"))
                #expect(try await !press(1).isMuted)
            } else if kind == .stopwatch {
                // It comes with none done.
                #expect(told("app").last?.laps == [])
                let laps = try await press(1).laps
                #expect(laps.count == 1 && abs(laps[0] - 48) < 1)
                #expect(try await press(0).stopped != nil && pill.buttons.map(\.name) == ["Resume", "Stop"].map { String(localized: String.LocalizationValue($0)) })
            }
            #expect(left == 0)
            pill.buttons.last?.press()
            #expect(left == 1)
            pills.forget()
            try FileManager.default.removeItem(at: folder)
        }
    }

    @Test(
        "With a call's camera on, as it comes, there's no keypad, FaceTime's own window may be over the last button, the menu is Apple's, and macOS's sign goes by it",
        arguments: [false, true])
    func video(isLocked: Bool) async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        let off = (0..<5).map { [16.0 + 54 * Double($0), 68, 38, 38] }, isMirrored = NotchController.readsRightToLeft
        // Three in a row and two in the last column, the upper one last as it's told of, and mirrored where the card is.
        let column = isMirrored ? 16.0 : 231, row = isMirrored ? [231.0, 159.5, 87.5] : [16.0, 87.5, 159.5]
        let on = row.map { [$0, 68, 38, 38] } + [[column, 68, 38, 38]] + (isLocked ? [] : [[column, 16, 38, 38]])
        let hears = "read -r line; echo \"$line\" >> app; ", first = "menu 5 168.0 235.0\\n\(Self.layers)buttons \(on)\\n", then = "menu 5 159.0 127.0\\nbuttons \(off)\\n"
        let pills = try pills("printf '\(first)'; \(hears)\(hears)printf '\(then)'")
        let pill = try #require(await pills.pill(.call, nil))
        func names() -> [String] { pill.buttons.map(\.name) }
        func own(_ names: String...) -> [String] { names.map { String(localized: String.LocalizationValue($0)) } }
        pill.show(since: .now - 30)
        let all = isLocked ? own("Video", "Mute", "More", "End") : own("Video", "Mute", "More", "Info", "End")
        try await settle("No buttons") { names() == all && told("app").count == 2 }
        #expect(pill.buttons.map { $0.menu?.number } == [nil, nil, 5] + (isLocked ? [nil] : [nil, nil]) && pill.buttons[2].menu?.size == CGSize(width: 168, height: 235))
        #expect(told("app").last?.isVideo == true && pill.buttons[2].place.minX == 159.5 && pill.buttons.last?.place.origin == CGPoint(x: column, y: 68))
        // What it opens from Glance has macOS show, and Apple's code isn't told.
        pill.buttons[2].press()
        try await settle("No sign") { told("bar", Bar.self).last?.uses == "camera" }
        #expect(told("app").count == 2)
        if !isLocked {
            // FaceTime would come to the front, and there's none behind this: its card closes as it would then.
            pill.click(.pill)
            try await settle("Never opens") { pill.isOpen }
            #expect(pill.buttons[3].place.origin == CGPoint(x: column, y: 16))
            pill.buttons[3].press()
            try await settle("Never closes") { !pill.isOpen }
        }

        pill.buttons[0].press()
        try await settle("The camera never goes off") { names() == own("Video", "Mute", "More", "End") && pill.buttons[2].menu?.size.height == 127 }
        #expect(pill.buttons[2].place.minX == (isMirrored ? 70 : 178) && pill.buttons.map { $0.menu?.number } == [nil, nil, 5, nil])
        #expect(told("app").last?.isVideo == false && told("bar", Bar.self).last?.uses == "mic")
        pills.forget()
    }

    @Test("What opens from a button of the card is macOS's own popover under it, which any press closes, and which goes with the card")
    func menu() throws {
        guard #available(macOS 27.3, *) else { return }
        // Under the wallpaper: macOS brings a popover onto a display wherever it's from.
        let screen = try #require(NSScreen.screens.first).frame, level = Int(CGWindowLevelForKey(.desktopWindow)) - 4
        let card = PillCard(), place = ApplePill.Card(frame: CGRect(x: screen.midX, y: screen.midY, width: 285, height: 122), level: level)
        var pressed: [String] = []
        func buttons(_ height: CGFloat = 127) -> [ApplePill.CardButton] {
            [
                .init(name: "Mute", place: CGRect(x: 70, y: 68, width: 38, height: 38)) { pressed.append("Mute") },
                .init(name: "More", place: CGRect(x: 178, y: 68, width: 38, height: 38), menu: .init(number: 5, size: CGSize(width: 159, height: height))) { pressed.append("More") },
            ]
        }
        card.show(buttons(), on: place)
        defer { card.show([], on: nil) }
        let view = try #require(card.panel?.contentView), presses = view.subviews.compactMap { $0 as? NSButton }
        // After `performClick` the tests' program ends a second later, with no word of it.
        func press(_ button: NSButton) { button.sendAction(button.action, to: button.target) }
        press(presses[1])
        let popover = try #require(card.popover), inside = try #require(popover.contentViewController?.view), window = try #require(inside.window)
        #expect(popover.isShown && popover.contentSize == CGSize(width: 159, height: 127) && popover.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        // Nobody's keyboard is taken, and it's over the card.
        #expect(!window.isKeyWindow && !NSApp.isActive && window.level.rawValue > level && window.level.rawValue < Int(CGWindowLevelForKey(.desktopWindow)), "\(window.level.rawValue)")
        let there = window.convertToScreen(inside.convert(inside.bounds, to: nil))
        #expect(there.maxY <= place.frame.maxY - 106 && abs(there.midX - (place.frame.minX + 197)) < 1, "\(there)")
        #expect(card.isOpen(at: CGPoint(x: there.midX, y: there.midY)) && !card.isOpen(at: CGPoint(x: there.midX, y: there.minY - 30)))
        // Another size of it, as one of its lines comes late.
        card.show(buttons(174), on: place)
        #expect(card.popover === popover && popover.contentSize.height == 174)

        // Again on the same button, on one of its own lines, on another button and on the card.
        press(presses[1])
        #expect(card.popover == nil && pressed == ["More", "More"])
        press(presses[1])
        let row = try #require(card.popover?.contentViewController?.view.subviews.first as? NSButton)
        #expect(row.frame.size == CGSize(width: 159, height: 174) && row.accessibilityLabel() == String(localized: "Close"), "\(row.frame)")
        press(row)
        #expect(card.popover == nil)
        press(presses[1])
        press(presses[0])
        #expect(card.popover == nil && pressed.last == "Mute")
        press(presses[1])
        view.mouseDown(with: NSEvent())
        #expect(card.popover == nil && card.panel != nil)
        press(presses[1])
        card.show([], on: nil)
        #expect(card.popover == nil && card.panel == nil && !card.isOpen(at: CGPoint(x: there.midX, y: there.midY)))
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

    @Test("One that comes to the item all the same is taken by what shows the pill")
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

    /// macOS lit up its whole item under it, wider than the pill (the user, 2026-12-31).
    @Test("With the pointer on the pill a clear window lies right over it and takes the press, for the pill's own code to show")
    func presses() throws {
        guard #available(macOS 27.3, *) else { return }
        // Off every display, and none of it by the pointer that's really there.
        let pill = CGRect(x: -30000, y: 500, width: 64.5, height: 33), other = pill.offsetBy(dx: 3000, dy: 0)
        var told: [ApplePill.Click] = []
        let presses = PillPresses(level: .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)) { point in
            [pill, other].first { $0.contains(point) }
        } told: {
            told.append($0)
        }
        let panel = presses.panel, view = try #require(panel.contentView), off = CGPoint(x: pill.maxX + 2, y: pill.midY)
        defer { presses.remove() }
        func send(_ type: NSEvent.EventType, _ point: CGPoint) throws {
            panel.sendEvent(
                try #require(
                    NSEvent.mouseEvent(
                        with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                        pressure: type == .leftMouseDown ? 1 : 0)))
        }
        let on = CGPoint(x: pill.midX, y: pill.midY)
        #expect(panel.ignoresMouseEvents && view.acceptsFirstMouse(for: nil) && !panel.isAccessibilityElement())
        presses.follow(on)
        #expect(!panel.ignoresMouseEvents && panel.frame == pill.integral)
        // Down on it, it stays its own wherever the pointer goes.
        try send(.leftMouseDown, on)
        presses.follow(off)
        #expect(told == [.down] && !panel.ignoresMouseEvents)
        try send(.leftMouseUp, on)
        #expect(told == [.down, .up])
        presses.follow(CGPoint(x: other.midX, y: other.midY))
        #expect(!panel.ignoresMouseEvents && panel.frame == other.integral)
        presses.follow(off)
        #expect(panel.ignoresMouseEvents)
        // Let go of beside it, and taken away in the middle of one.
        told = []
        presses.follow(on)
        try send(.leftMouseDown, on)
        try send(.leftMouseUp, off)
        #expect(told == [.down, .up])
        presses.follow(on)
        try send(.leftMouseDown, on)
        presses.remove()
        #expect(told == [.down, .up, .down, .up] && panel.ignoresMouseEvents)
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
