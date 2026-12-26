//
//  ApplePillTests.swift
//  GlanceTests
//
//  Created by Gaty on 26/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// A script stands in for the program that runs Apple's code, which `MacActivitiesTests` asks for each.
@MainActor
struct ApplePillTests {
    init() { _ = NSApplication.shared }

    private let folder = FileManager.default.temporaryDirectory.appending(path: "Glance-apple-pill-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// Which moment it's asked to show.
    private struct Order: Decodable { var title: String, start: Double, stopped: Double?, picture: String?, levels: String?, shows: Bool }

    private func told() -> [Order] {
        let lines = (try? String(contentsOf: folder.appending(path: "told"), encoding: .utf8))?.split(separator: "\n") ?? []
        return lines.compactMap { try? JSONDecoder().decode(Order.self, from: Data($0.utf8)) }
    }

    /// It does this once it's told to be ready, and then keeps what it's told, a line each.
    @available(macOS 27.3, *)
    private func pill(_ kind: ApplePill.Kind, _ script: String) throws -> ApplePill {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appending(path: kind.program.lastPathComponent)
        try Data("#!/bin/sh\ncd '\(folder.path)'\nread -r line; echo \"$line\" >> told\n\(script)\nwhile read -r line; do echo \"$line\" >> told; done; touch over".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        return try #require(ApplePill(kind, helpers: folder))
    }

    @Test("A pill goes on from the time it's at, its card's first button stops that and has it go on, and the last one ends it")
    func timer() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        // It's heard whole however it's said, and what Apple's own code has to say with it is let be.
        let pill = try pill(
            .timer,
            "printf 'pill 7 64.5 2'; sleep 0.1; printf '4.0\\nApple says 1 2 3\\ncard 8 260.0 60.0\\nbuttons [[16.0, 11.0, 38.0, 38.0], [62.0, 11.0, 38.0, 38.0]]\\n'")
        let start = Date.now - 40
        var left = 0
        pill.leaves = { left += 1 }
        pill.show(since: start)
        #expect(await pill.isThere())
        #expect(pill.pill == .init(number: 7, size: CGSize(width: 64.5, height: 24)))
        try await settle("No card") { pill.buttons.count == 2 && told().count == 2 }
        #expect(pill.card == .init(number: 8, size: CGSize(width: 260, height: 60)))
        #expect(told().map(\.shows) == [false, true] && told().allSatisfy { $0.title.isEmpty && $0.picture == nil })
        #expect(abs(told()[1].start - start.timeIntervalSinceReferenceDate) < 0.001 && told()[1].stopped == nil)
        let first = NotchController.readsRightToLeft ? 62.0 : 16
        #expect(pill.buttons[0].place == CGRect(x: first, y: 11, width: 38, height: 38) && pill.buttons[0].name == String(localized: "Pause"))

        pill.buttons[0].press()
        try await settle("Never stopped") { told().count == 3 }
        let stopped = try #require(told()[2].stopped)
        #expect(told()[2].start == told()[1].start && pill.buttons[0].name == String(localized: "Resume"))
        try await Task.sleep(for: .seconds(0.2))
        pill.buttons[0].press()
        try await settle("Never went on") { told().count == 4 }
        // From where it was.
        #expect(told()[3].stopped == nil && abs(told()[3].start - told()[1].start - (Date.now.timeIntervalSinceReferenceDate - stopped)) < 0.15)
        #expect(left == 0)
        pill.buttons[1].press()
        #expect(left == 1 && told().count == 4)
        pill.stop()
        try await settle("Never quits") { FileManager.default.fileExists(atPath: folder.appending(path: "over").path) }
        #expect(left == 1)
    }

    @Test("Of a call's buttons only the last does anything here, and a card with one button ends with it")
    func ends() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        for (kind, count, name) in [(ApplePill.Kind.call, 5, "End"), (.recognition, 1, "Stop"), (.stopwatch, 1, "Stop")] {
            let places = (0..<count).map { [16.0 + 54 * Double($0), 68, 38, 38] }
            let pill = try pill(kind, "echo 'buttons \(places)'")
            try await settle("No buttons for \(kind)") { !pill.buttons.isEmpty }
            #expect(pill.buttons.map(\.name) == [String(localized: String.LocalizationValue(name))])
            let last = NotchController.readsRightToLeft ? places[0][0] : places[count - 1][0]
            #expect(Double(pill.buttons[0].place.minX) == last)
            // Only what's to be recognized has a sound.
            let levels = try #require(told().last).levels
            #expect((levels != nil) == (kind == .recognition))
            if let levels { #expect(try Data(contentsOf: URL(filePath: levels)).count % 6 == 0) }
            pill.stop()
            try FileManager.default.removeItem(at: folder)
        }
    }

    @Test("AirDrop's is told who sends, as the rest is in its own words, and has a photo to show")
    func sends() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        let pill = try pill(.airDrop, "echo 'pill 7 51.0 24.0'")
        #expect(await pill.isThere())
        let told = try #require(told().first), photo = try #require(told.picture)
        #expect(told.title == ActivityTurns.airDrop.sender && NSImage(contentsOfFile: photo) != nil)
        pill.stop()
    }

    @Test("One that macOS no longer has isn't waited for, and one that quits later is let go")
    func quits() async throws {
        guard #available(macOS 27.3, *) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(ApplePill(.timer, helpers: folder) == nil)
        let gone = try pill(.airDrop, "echo \"can't: Missing\"; exit 1"), start = ContinuousClock.now
        #expect(await !gone.isThere())
        #expect(ContinuousClock.now - start < .seconds(2))
        let quits = try pill(.shortcut, "echo 'pill 7 46.0 24.0'; read -r line; exit 1")
        var left = 0
        quits.leaves = { left += 1 }
        #expect(await quits.isThere() && left == 0)
        quits.show(since: .now)
        try await settle("Never let go") { left == 1 }
        #expect(await !quits.isThere())
    }
}
