import Foundation
import Testing

@testable import Glance

/// Glance runs from macOS 26.0, which has less than the macOS it's built on: what the compiler can't tell, as it checks
/// only what's called.
@Suite("The oldest macOS Glance runs on")
struct OldestMacTests {
    @Test("Every symbol the code names is on it too, or is asked for before it's shown")
    func symbols() throws {
        let glyphs = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist")
        let list = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: glyphs), format: nil) as? [String: Any])
        let names = try #require(list["symbols"] as? [String: String]), releases = try #require(list["year_to_release"] as? [String: [String: String]])
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let oldest = try #require(try String(contentsOf: root.appending(path: "Package.swift"), encoding: .utf8).firstMatch(of: #/\.macOS\("([0-9.]+)"\)/#)?.1)
        let files = try #require(FileManager.default.enumerator(at: root.appending(path: "Sources/Glance"), includingPropertiesForKeys: nil))
        var named = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let code = try String(contentsOf: file, encoding: .utf8)
            for name in Set(code.matches(of: #/"([a-z0-9]+(?:\.[a-z0-9]+)*)"/#).map { String($0.1) }) {
                guard let year = names[name], let first = releases[year]?["macOS"] else { continue }
                named += 1
                guard first.compare(oldest, options: .numeric) == .orderedDescending else { continue }
                #expect(code.contains("SystemSymbol.exists(\"\(name)\")"), "\(name) is new in macOS \(first), in \(file.lastPathComponent)")
            }
        }
        #expect(named > 100)
    }

    @Test("Before macOS 27.3 there's no menu bar to show Live Activities in: they're off, and in no picture of it")
    func noMenuBar() throws {
        #expect(LiveActivityPlace.menuBar.title(hasMenuBar: true) == String(localized: "Menu Bar"))
        #expect(LiveActivityPlace.menuBar.title(hasMenuBar: false) == String(localized: "Off"))
        #expect(LiveActivityPlace.notch.title(hasMenuBar: false) == LiveActivityPlace.notch.title(hasMenuBar: true))
        let name = "GlanceTests.oldest-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        LiveActivityPlace.choose(.menuBar, in: defaults)
        #expect(PreviewTurn.round(in: defaults, hasBattery: true, hasMenuBar: false).isEmpty)
        LiveActivityPlace.choose(.custom, in: defaults)
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.activityCalls], in: defaults)
        let round = PreviewTurn.round(in: defaults, hasBattery: true, hasMenuBar: false)
        #expect(round.contains { $0.activity == .timer } && round.allSatisfy { !$0.inMenuBar && $0.activity != .call })
    }

    @Test("A Focus is said on or off in macOS's own words, or in Glance's where it has none")
    @MainActor func focusWords() throws {
        let none = try #require(FocusStateWords.system(of: URL(fileURLWithPath: "/nowhere.framework")))
        #expect(none.on == String(localized: "On") && none.off == String(localized: "Off"))
        #expect(FocusStateWords.system() != nil)
    }
}
