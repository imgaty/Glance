//
//  MacActivitiesTests.swift
//  GlanceTests
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// Apple's own code draws the welcome tour's 12 Live Activities, and any update of macOS can change it. This asks the macOS
/// it runs on for each of them, as the tour does, and names those that no longer come. Nothing shows on the screen.
@MainActor
struct MacActivitiesTests {
    /// The built Glance's, or those in the folder `GLANCE_PILLS` names.
    private nonisolated static let helpers =
        ProcessInfo.processInfo.environment["GLANCE_PILLS"].map { URL(filePath: $0) }
        ?? URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../build/Glance.app/Contents/Helpers").standardizedFileURL
    private nonisolated static let isBuilt = FileManager.default.isExecutableFile(atPath: helpers.appending(path: "GlancePillsCatalyst").path)

    @Test("This macOS still has every Live Activity of the tour's", .enabled(if: isBuilt, "Glance isn't built"), .timeLimit(.minutes(1)))
    func all() async throws {
        guard #available(macOS 27.3, *) else { return }
        // Their helpers get ready side by side.
        let all = Set(TourRound.activities + [.charging, .screenRecording])
        let drawn = all.compactMap { activity in
            TourActivity.Kind(activity).flatMap { kind in ApplePills(kind, helpers: Self.helpers).map { (kind, $0, TourActivity.ContentState(kind, song: nil, since: .now)) } }
        }
        defer { drawn.forEach { $0.1.stop() } }
        for (_, pills, state) in drawn { pills.show(state, song: nil, waits: true) }
        try await Task.sleep(for: .seconds(2))
        var there: Set<TourActivity.Kind> = []
        for (kind, pills, state) in drawn {
            pills.show(state, song: nil)
            // A recording's pill has nothing at its other end.
            if let film = await pills.still(), (1...(kind == .screenRecording ? 1 : 2)).allSatisfy({ Self.shows(film.file(0, side: $0)) }) { there.insert(kind) }
        }
        let gone = all.filter { activity in
            switch TourActivity.Kind(activity) {
            // macOS's own pill: told of a song here, it would show it.
            case .playing: NSWorkspace.shared.urlForApplication(withBundleIdentifier: MenuBarLiveActivities.nowPlayingPill) == nil
            case let kind?: !there.contains(kind)
            case nil: MacBanner(activity) == nil
            }
        }
        #expect(gone.isEmpty, "\(ProcessInfo.processInfo.operatingSystemVersionString) no longer has: \(gone.map { "\($0)" }.sorted().joined(separator: ", "))")
    }

    /// Whether there's anything in a picture.
    private static func shows(_ file: URL) -> Bool {
        guard let picture = (try? Data(contentsOf: file)).flatMap(NSBitmapImageRep.init(data:)) else { return false }
        return (0..<picture.pixelsWide * picture.pixelsHigh).contains { (picture.colorAt(x: $0 % picture.pixelsWide, y: $0 / picture.pixelsWide)?.alphaComponent ?? 0) > 0.5 }
    }
}
