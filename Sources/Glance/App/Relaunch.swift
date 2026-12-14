//
//  Relaunch.swift
//  Glance
//
//  Created by Gaty on 14/12/2026.
//

import Foundation

/// Glance quit only to be opened again straight away, as `build.sh --run`, and so Rebuild, does it,
/// and as an update does once it's installed. What it hides in the menu bar is left hidden for the
/// new copy to take on, and what only a running copy can cover, it covers again as soon as it starts
/// (see `SharingPillCover`). Before, macOS's own came back until the new copy had heard for itself:
/// 2.4 s for Now Playing's, 8 s for the microphone's (seen 2026-12-13).
@MainActor
enum Relaunch {
    /// Left by `build.sh` just before it quits Glance to open the new build, or by Glance itself as an
    /// update is to relaunch it, in the user's own temporary folder, which the script reads with
    /// `getconf DARWIN_USER_TEMP_DIR`.
    nonisolated static var marker: URL { URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "dev.vibe.Glance.relaunch") }
    /// How old a marker, or what the old copy handed over, can be and still count: the script leaves
    /// the marker a moment before Glance is quit, and opens the new copy once the old one has gone.
    nonisolated static let fresh: TimeInterval = 30

    private static var asked: Bool?

    /// Whether Glance is quitting to be opened again. The marker's read once, as quitting begins, and
    /// taken away, so it counts for this quit alone.
    static var quitting: Bool {
        if let asked { return asked }
        let relaunching = take(marker)
        asked = relaunching
        return relaunching
    }

    /// A marker left for a copy that wasn't running, taken away as Glance starts, so it can't count
    /// for a quit long after.
    static func launched() {
        try? FileManager.default.removeItem(at: marker)
    }

    /// Whether there's a marker made within `fresh` of `now`, taken away as it's read.
    nonisolated static func take(_ marker: URL, now: Date = .now) -> Bool {
        // From the file itself each time: a URL keeps what it read of a file, a deleted one's too.
        let made = (try? FileManager.default.attributesOfItem(atPath: marker.path))?[.modificationDate] as? Date
        try? FileManager.default.removeItem(at: marker)
        return made.map { isFresh($0, now: now) } ?? false
    }

    nonisolated static func isFresh(_ date: Date, now: Date = .now) -> Bool {
        let age = now.timeIntervalSince(date)
        return age >= -fresh && age <= fresh
    }
}
