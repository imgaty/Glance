//
//  LocalizationTests.swift
//  GlanceTests
//
//  Created by Gaty on 04/11/2026.
//

import Foundation
import Testing

/// Glance's words, as the String Catalog keeps them.
@Suite("Localization")
struct LocalizationTests {
    /// The languages macOS comes in, as its own apps are translated; other regions of these, such as
    /// Mexican Spanish or Hong Kong Chinese, use the nearest.
    static let languages = [
        "ar", "ca", "cs", "da", "de", "el", "es", "fi", "fr", "he", "hi", "hr", "hu", "id", "it", "ja", "ko", "ms", "nb", "nl", "pl", "pt-BR", "pt-PT",
        "ro", "ru", "sk", "sl", "sv", "th", "tr", "uk", "vi", "zh-Hans", "zh-Hant",
    ]

    static func catalog(_ name: String) throws -> [String: [String: Any]] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Resources/\(name).xcstrings")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        return try #require(json?["strings"] as? [String: [String: Any]])
    }

    /// A translation's values: its one form, or each of its plurals.
    static func values(_ localization: [String: Any]) -> [String] {
        if let plural = (localization["variations"] as? [String: Any])?["plural"] as? [String: [String: Any]] {
            return plural.values.compactMap { ($0["stringUnit"] as? [String: Any])?["value"] as? String }
        }
        return [(localization["stringUnit"] as? [String: Any])?["value"] as? String].compactMap { $0 }
    }

    @Test("Every word is translated into every language macOS comes in", arguments: ["Localizable", "InfoPlist"])
    func complete(name: String) throws {
        for (key, entry) in try Self.catalog(name) where entry["shouldTranslate"] as? Bool != false {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            let missing = Self.languages.filter { localizations[$0] == nil }
            #expect(missing.isEmpty, "\(key) has no \(missing.joined(separator: ", "))")
        }
    }

    @Test("A translation takes the same values as the English it replaces")
    func placeholders() throws {
        let placeholder = #/%(?:\d+\$)?(@|lld)/#
        func kinds(_ text: String) -> [String] { text.matches(of: placeholder).map { String($0.output.1) }.sorted() }
        for (key, entry) in try Self.catalog("Localizable") {
            for (language, localization) in entry["localizations"] as? [String: [String: Any]] ?? [:] {
                let isPlural = localization["variations"] != nil
                for value in Self.values(localization) {
                    // One item's form can leave the number out.
                    let same = kinds(value) == kinds(key) || (isPlural && kinds(value).isEmpty)
                    #expect(same, "\(language): \(key) is \(value)")
                }
            }
        }
    }

    /// Words written straight into the code that the catalog doesn't have ship in English only, while
    /// the test above, which reads only the catalog, still passes. Words built from values aren't
    /// checked here: their keys take a placeholder for each value.
    @Test("Every word the code shows is in the catalog")
    func inCatalog() throws {
        let catalog = try Self.catalog("Localizable")
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/Glance")
        let shown = #/(?:String\(localized:\s*|\bText\(|\bButton\(|\bToggle\(|\bLabel\(|\bSection\(|\.help\(|\.accessibilityLabel\(|\.accessibilityHint\(|spokenButton\()"((?:[^"\\\n]|\\.)*)"/#
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(!files.isEmpty)
        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
            for (number, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for match in String(line).matches(of: shown) {
                    let key = String(match.output.1)
                    guard !key.contains("\\("), key.contains(where: \.isLetter) else { continue }
                    #expect(catalog[key] != nil, "\(file.lastPathComponent):\(number + 1) shows \"\(key)\", which isn't in Localizable.xcstrings")
                }
            }
        }
    }

    /// macOS 27.4 offers two ways to add an app to the list, and only one of them allows it anything (see
    /// `TourWords`). Checked against macOS's own words for them, where it has them.
    @Test("The tour names the buttons of macOS's sheet as macOS does, in every language")
    func buttonsOfTheSheet() throws {
        let file = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable")
        let mac = NSDictionary(contentsOf: file) as? [String: [String: Any]] ?? [:]
        guard mac["en"]?["ACCESSIBILITY_ADD_BYPASS"] != nil else { return }
        let key = "Click +, then Glance, then Override System Protections, not Choose Apps."
        let said = try #require(Self.catalog("Localizable")[key]?["localizations"] as? [String: [String: Any]])
        let names = ["nb": "no", "pt-BR": "pt_BR", "pt-PT": "pt_PT", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW"]
        for language in Self.languages + ["en"] {
            let words = language == "en" ? key : Self.values(said[language] ?? [:]).first ?? ""
            for button in ["ACCESSIBILITY_ADD_BYPASS", "ACCESSIBILITY_ADD_CHOOSE_APPS"] {
                let name = try #require(mac[names[language] ?? language]?[button] as? String, "\(language) has no \(button)")
                #expect(words.contains(name), "\(language): \(words) doesn't say \(name)")
            }
        }
    }

    @Test("Names stay as they are")
    func names() throws {
        let catalog = try Self.catalog("Localizable")
        for name in ["Glance", "AirDrop", "Safari"] {
            #expect(catalog[name]?["shouldTranslate"] as? Bool == false)
        }
    }
}
