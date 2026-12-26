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
    private struct Order: Decodable { var title: String, start: Double, stopped: Double?, picture: String?, levels: String?, shows: Bool }

    /// What the menu bar's code is told.
    private struct Bar: Decodable {
        struct Layer: Decodable { var number: UInt32, size: CGSize }
        struct Button: Decodable { var name: String, place: CGRect }
        var name: String, layers: [String: Layer], buttons: [Button], tint: [Double]?, place: CGRect, click: String?, isOver: Bool
    }

    private func told<Line: Decodable>(_ name: String, _: Line.Type = Order.self) -> [Line] {
        let lines = (try? String(contentsOf: folder.appending(path: name), encoding: .utf8))?.split(separator: "\n") ?? []
        return lines.compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) }
    }

    /// The menu bar's code says how much room there is. The app's does `script` once it's told to be ready, and then keeps what
    /// it's told, a line each, as the menu bar's does, which has the pill and its card come and go as Apple's would.
    @available(macOS 27.3, *)
    private func pills(_ script: String) throws -> ApplePills {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bar = """
            read -r line; echo 'rooms {"a room": 1}'
            while read -r line; do echo "$line" >> bar; case "$line" in
            *'"isOver":true'*) echo 'card ' ;;
            *'"click":"pill"'*) echo 'card 10 20 260.0 60.0' ;;
            *'"click":"elsewhere"'*) echo 'card ' ;;
            *) echo 'pill 7 64.5 32.0'; echo 'copy 9 64.5 30.0' ;;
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

    @Test("A pill goes on from the time it's at, opens and closes as the menu bar's code says, and its card's buttons do what's theirs")
    func timer() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        // It's heard whole however it's said, and what Apple's own code has to say with it is let be.
        let pills = try pills("printf 'compactLeading 1 23.0 2'; sleep 0.1; printf '4.0\\nApple says 1 2 3\\n\(Self.layers)buttons [[16.0, 11.0, 38.0, 38.0], [62.0, 11.0, 38.0, 38.0]]\\n'")
        let start = Date.now - 40, pill = try #require(await pills.next(.timer, nil, since: start))
        var left = 0
        pill.leaves = { left += 1 }
        #expect(await pill.isThere())
        #expect(pill.pill == .init(number: 7, size: CGSize(width: 64.5, height: 32)) && !pill.isOpen)
        try await settle("Not all of it") { pill.buttons.count == 2 && pill.copy?.number == 9 && told("app").count == 2 && told("bar", Bar.self).last?.buttons.count == 2 }
        // The app's is told how much room there is as it starts, and the menu bar's what it draws.
        #expect(try String(contentsOf: folder.appending(path: "room"), encoding: .utf8) == "{\"a room\": 1}\n")
        let bar = try #require(told("bar", Bar.self).last)
        #expect(bar.layers.mapValues(\.number) == ["compactLeading": 1, "compactTrailing": 2, "banner": 3] && bar.name == String(localized: "Timer") && bar.tint == nil)
        #expect(told("app").map(\.shows) == [false, true] && told("app").allSatisfy { $0.title.isEmpty && $0.picture == nil })
        #expect(abs(told("app")[1].start - start.timeIntervalSinceReferenceDate) < 0.001 && told("app")[1].stopped == nil)
        let first = NotchController.readsRightToLeft ? 62.0 : 16
        #expect(pill.buttons[0].place == CGRect(x: first, y: 11, width: 38, height: 38) && pill.buttons[0].name == String(localized: "Pause"))

        // Pressed, it opens to its card, and anywhere else closes that.
        let place = CGRect(x: 100, y: 0, width: 64.5, height: 32)
        pill.click(.pill, at: .init(own: place, copy: nil))
        try await settle("Never opens") { pill.card == CGRect(x: 10, y: 20, width: 260, height: 60) }
        #expect(told("bar", Bar.self).last?.click == "pill" && told("bar", Bar.self).last?.place == place)
        pill.click(.elsewhere)
        try await settle("Never closes") { !pill.isOpen }

        pill.buttons[0].press()
        try await settle("Never stopped") { told("app").count == 3 && told("bar", Bar.self).last?.buttons.first?.name == String(localized: "Resume") }
        let stopped = try #require(told("app")[2].stopped)
        #expect(told("app")[2].start == told("app")[1].start && pill.buttons[0].name == String(localized: "Resume"))
        try await Task.sleep(for: .seconds(0.2))
        pill.buttons[0].press()
        try await settle("Never went on") { told("app").count == 4 }
        // From where it was.
        #expect(told("app")[3].stopped == nil && abs(told("app")[3].start - told("app")[1].start - (Date.now.timeIntervalSinceReferenceDate - stopped)) < 0.15)
        #expect(left == 0)
        pill.buttons[1].press()
        #expect(left == 1 && told("app").count == 4)
        pill.stop()
        pills.forget()
        try await settle("Never quits") { ["over", "barOver"].allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) } }
        #expect(left == 1 && told("bar", Bar.self).last?.isOver == true)
    }

    @Test("Of a call's buttons only the last does anything here, and a card with one button ends with it")
    func ends() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        for (kind, count, name) in [(ApplePill.Kind.call, 5, "End"), (.recognition, 1, "Stop"), (.stopwatch, 1, "Stop")] {
            let places = (0..<count).map { [16.0 + 54 * Double($0), 68, 38, 38] }
            let pills = try pills("printf '\(Self.layers)buttons \(places)\\ntint 1.0 0.5 0.0 1.0\\n'"), pill = try #require(await pills.next(kind, nil, since: .now))
            // What an app has its card's glass tinted with is passed on.
            try await settle("No buttons for \(kind)") { !pill.buttons.isEmpty && told("bar", Bar.self).last?.tint == [1, 0.5, 0, 1] }
            #expect(pill.buttons.map(\.name) == [String(localized: String.LocalizationValue(name))])
            let last = NotchController.readsRightToLeft ? places[0][0] : places[count - 1][0]
            #expect(Double(pill.buttons[0].place.minX) == last)
            // Only what's to be recognized has a sound.
            let levels = try #require(told("app").last).levels
            #expect((levels != nil) == (kind == .recognition))
            if let levels { #expect(try Data(contentsOf: URL(filePath: levels)).count % 6 == 0) }
            pill.stop()
            pills.forget()
            try FileManager.default.removeItem(at: folder)
        }
    }

    @Test("AirDrop's is told who sends, as the rest is in its own words, and has a photo to show")
    func sends() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        let pills = try pills("printf '\(Self.layers)'"), pill = try #require(await pills.next(.airDrop, nil, since: .now))
        #expect(await pill.isThere())
        let told = try #require(told("app").first), photo = try #require(told.picture)
        #expect(told.title == ActivityTurns.airDrop.sender && NSImage(contentsOfFile: photo) != nil)
        pill.stop()
        pills.forget()
    }

    @Test("One that macOS no longer has isn't waited for, and one that quits later is let go")
    func quits() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(await ApplePills(helpers: folder).next(.timer, nil, since: .now) == nil)
        let none = try pills("echo \"can't: Missing\"; exit 1"), start = ContinuousClock.now, gone = await none.next(.airDrop, nil, since: .now)
        #expect(await gone?.isThere() != true)
        #expect(ContinuousClock.now - start < .seconds(2))
        none.forget()
        let some = try pills("printf '\(Self.layers)'; read -r line; sleep 0.3; exit 1"), quits = try #require(await some.next(.shortcut, nil, since: .now))
        var left = 0
        quits.leaves = { left += 1 }
        #expect(await quits.isThere() && left == 0)
        try await settle("Never let go") { left == 1 }
        #expect(await !quits.isThere())
        some.forget()
    }
}
