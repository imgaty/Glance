//
//  GlanceIntents.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import AppIntents
import Foundation

// Glance's actions in Shortcuts and Spotlight. macOS learns of them from a list inside the app, which
// build.sh makes from this file by itself: so it uses nothing else of Glance's, and the app says what
// each does as it opens (see `GlanceActions`).

struct OpenPlayerIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Player"
    static let description = IntentDescription("Opens the notch with the player.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let actions = try await GlanceActions.ready()
        // With Glance only just open, a song already playing shows up a moment later.
        let end = ContinuousClock.now + .seconds(1.5)
        while true {
            do {
                try actions.openPlayer()
                return .result()
            } catch GlanceActionError.playerEmpty where ContinuousClock.now < end {
                try await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}

struct OpenTrayIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Tray"
    static let description = IntentDescription("Opens the notch with the tray.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await GlanceActions.ready().openTray()
        return .result()
    }
}

struct KeepInTrayIntent: AppIntent {
    static let title: LocalizedStringResource = "Keep in Tray"
    static let description = IntentDescription("Keeps files in the tray until you remove them.")

    @Parameter(title: "Files")
    var files: [IntentFile]

    @MainActor
    func perform() async throws -> some IntentResult {
        let actions = try await GlanceActions.ready()
        // What another action made has no file of its own yet: it's written out, for the tray to copy.
        let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: place) }
        var kept: [URL] = []
        for (index, file) in files.enumerated() {
            if let url = file.fileURL {
                kept.append(url)
                continue
            }
            let folder = place.appending(path: String(index))
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: URL(filePath: file.filename).lastPathComponent)
            try file.data.write(to: url)
            kept.append(url)
        }
        try actions.keep(kept)
        return .result()
    }
}

/// Why an action couldn't do what it says.
enum GlanceActionError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case playerEmpty, trayOff, notchAway, cannotKeep

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .playerEmpty: "There's nothing for the player to show."
        case .trayOff: "The tray is turned off in Glance's settings."
        case .notchAway: "The notch can't open right now."
        case .cannotKeep: "The tray can't keep what's chosen."
        }
    }
}

/// What the actions do, as the app says once it has opened.
@MainActor
struct GlanceActions {
    var openPlayer: () throws -> Void
    var openTray: () throws -> Void
    var keep: ([URL]) throws -> Void

    static var shared: GlanceActions?

    /// An action can be what opens Glance, and then waits for it.
    static func ready(within seconds: Double = 5) async throws -> GlanceActions {
        let end = ContinuousClock.now + .seconds(seconds)
        while shared == nil, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(50)) }
        guard let shared else { throw GlanceActionError.notchAway }
        return shared
    }
}
