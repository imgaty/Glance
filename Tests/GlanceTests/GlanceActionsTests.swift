//
//  GlanceActionsTests.swift
//  GlanceTests
//
//  Created by Gaty on 19/12/2026.
//

import AppIntents
import Foundation
import Testing

@testable import Glance

/// Glance's actions in Shortcuts. One after another: what they reach is the app's own.
@Suite("Shortcuts' actions", .serialized)
@MainActor
struct GlanceActionsTests {
    private final class Asked {
        var opened: [String] = []
        var kept: [String] = []
        var refusals = 0
    }

    private func actions(_ asked: Asked, refusing: Int = 0) -> GlanceActions {
        GlanceActions(
            openPlayer: {
                if asked.refusals < refusing {
                    asked.refusals += 1
                    throw GlanceActionError.playerEmpty
                }
                asked.opened.append("player")
            },
            openTray: { asked.opened.append("tray") },
            // As the tray would find them: read before the action's own copies go.
            keep: { asked.kept = try $0.map { try $0.lastPathComponent + ":" + String(contentsOf: $0, encoding: .utf8) } })
    }

    @Test("Each action opens its own page")
    func opens() async throws {
        let asked = Asked()
        GlanceActions.shared = actions(asked)
        defer { GlanceActions.shared = nil }
        _ = try await OpenPlayerIntent().perform()
        _ = try await OpenTrayIntent().perform()
        #expect(asked.opened == ["player", "tray"])
    }

    @Test("Opened by the action itself, Glance is waited for, and so is a song already playing")
    func waits() async throws {
        let asked = Asked()
        GlanceActions.shared = nil
        defer { GlanceActions.shared = nil }
        Task {
            try await Task.sleep(for: .milliseconds(120))
            GlanceActions.shared = actions(asked, refusing: 2)
        }
        _ = try await OpenPlayerIntent().perform()
        #expect(asked.opened == ["player"] && asked.refusals == 2)
        GlanceActions.shared = nil
        await #expect(throws: GlanceActionError.notchAway) { try await GlanceActions.ready(within: 0.1) }
    }

    @Test("Files are kept in order, and what has no file yet is written out for the tray")
    func keeps() async throws {
        let asked = Asked()
        GlanceActions.shared = actions(asked)
        defer { GlanceActions.shared = nil }
        let here = FileManager.default.temporaryDirectory.appending(path: "glance-actions-\(UUID().uuidString).txt")
        try Data("one".utf8).write(to: here)
        defer { try? FileManager.default.removeItem(at: here) }
        let action = KeepInTrayIntent()
        // A name can't lead out of the action's own folder.
        action.files = [IntentFile(fileURL: here), IntentFile(data: Data("two".utf8), filename: "../note.txt")]
        _ = try await action.perform()
        #expect(asked.kept == ["\(here.lastPathComponent):one", "note.txt:two"])
    }

    @Test("The tray keeps what it's given, the first at the front, and says when it can't")
    func tray() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "glance-actions-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = ["a.txt", "b.txt"].map { folder.appending(path: $0) }
        for file in files { try Data(file.lastPathComponent.utf8).write(to: file) }
        let tray = Tray(folder: folder.appending(path: "tray"))
        let on = UserDefaults.standard.object(forKey: Preferences.tray)
        defer { UserDefaults.standard.set(on, forKey: Preferences.tray) }
        UserDefaults.standard.set(true, forKey: Preferences.tray)
        try tray.keepForShortcuts(files)
        #expect(tray.items.map(\.names) == [["a.txt"], ["b.txt"]])
        #expect(!tray.items.contains { !$0.kept })
        #expect(throws: GlanceActionError.cannotKeep) { try tray.keepForShortcuts([folder.appending(path: "gone.txt")]) }
        UserDefaults.standard.set(false, forKey: Preferences.tray)
        #expect(throws: GlanceActionError.trayOff) { try tray.keepForShortcuts(files) }
        #expect(tray.items.count == 2)
    }

    /// macOS reads the actions from a list made from their file alone (see build.sh), so what that
    /// file says has to be in the catalog, and the file has to stand by itself.
    @Test("Everything the actions say is in every language")
    func words() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/Glance/App/GlanceIntents.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        let catalog = try LocalizationTests.catalog("Localizable")
        let said = source.matches(of: #/(?:LocalizedStringResource = |IntentDescription\(|title: |case \.\w+: )"([^"]+)"/#).map { String($0.output.1) }
        #expect(said.count == 11)
        for words in said { #expect(catalog[words] != nil, "\(words) isn't in Localizable.xcstrings") }
    }
}
