//
//  TourActivity.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import ActivityKit
import AppIntents
import Foundation

/// One of the welcome tour's Live Activities in the menu bar, made up: macOS itself draws its pill, places it, and
/// opens and folds its card, as it does any app's (the user, 2026-12-24: "you call the code that renders them").
/// Glance asks for it with this, and its extension GlanceLive, which has this file too, says what's in it.
@available(macOS 27.3, *)
struct TourActivity: ActivityAttributes {
    enum Kind: String, Codable, CaseIterable { case playing, call, timer, stopwatch, airDrop, voiceMemo, screenRecording, recognition, shortcut }

    struct ContentState: Codable, Hashable {
        /// In the Mac's language, which only Glance has the words for.
        var title: String
        var detail = ""
        /// How long a timer or a song is.
        var length = 0.0
        /// When its clock began, later by as long as it was stopped.
        var start: Date
        /// Since when it's stopped, if it is.
        var stopped: Date?
        /// How far round its hand is, how swollen its sign, how bright its dot, or how many seconds of a voice there are,
        /// which move from one to the next.
        var moves: [Double] = []
        var sound = Sound()
        /// macOS's own pill, for as long as there is one. Else GlanceLive draws it.
        var film: Film?
        /// A song's cover or a shortcut's icon, and a color for each bar. macOS takes no more than 4 KB in all.
        var picture: Data?
        var colors: [UInt32] = []

        func elapsed(_ now: Date = .now) -> Double { max((stopped ?? now).timeIntervalSince(start), 0) }
    }

    /// Bars of sound, from one update of it to the next.
    struct Sound: Codable, Hashable {
        static let bars = 6, readings = 5
        /// How many seconds each reading is there, 4,096 samples of the 48,000 a second, and how many all of them are.
        static let every = 4096.0 / 48000, lasts = every * Double(readings)
        /// How many updates there have been.
        var turn = 0
        /// Which reading the next one begins with, of all there are.
        var next = 0
        /// How far up each bar is, from nothing to 255: in this one's readings, one after another, and in the next one's but its last.
        var bars = Data()

        func heights(_ reading: Int) -> [Double] {
            let first = reading * Self.bars
            return (first..<first + Self.bars).map { bars.indices.contains($0) ? Double(bars[$0]) / 255 : 0 }
        }
    }

    /// Pictures of what Apple's own code draws in macOS's pill, a file for each end (see `ApplePills`), to be played from
    /// one update to the next.
    struct Film: Codable, Hashable {
        /// A second.
        static let rate = 30.0
        /// In Glance's caches, which GlanceLive may read: its own home is its sandbox.
        static let folder = URL(filePath: String(cString: getpwuid(getuid()).pointee.pw_dir), directoryHint: .isDirectory)
            .appending(path: "Library/Caches/dev.vibe.Glance/Pills/Film", directoryHint: .isDirectory)

        var name: String
        /// The first picture's number, counted since `Date` began, or nothing for one that stands still; how many there are,
        /// and how many numbers apart.
        var first: Int
        var count = 1
        var step = 1
        /// How many updates there have been.
        var turn = 0

        func file(_ picture: Int, side: Int) -> URL { Self.folder.appending(path: "\(name)/\(first + picture * step)-\(side).png") }
        var isThere: Bool { FileManager.default.fileExists(atPath: file(0, side: 1).path) }
    }

    enum Button: String { case pause, stop, previous, next }

    /// How many seconds a voice goes on for in each update.
    static let voiceUpdates = 0.5

    let kind: Kind
}

/// A button on its card, pressed: macOS has Glance do this, without bringing it forward.
@available(macOS 27.3, *)
struct TourPress: LiveActivityIntent {
    static let title: LocalizedStringResource = "Live Activities"
    static let isDiscoverable = false

    @Parameter(title: "Live Activities") var button: String

    init() {}
    init(_ button: TourActivity.Button) { self.button = button.rawValue }

    /// In Glance, what it does.
    @MainActor static var pressed: ((TourActivity.Button) -> Void)?

    @MainActor func perform() async throws -> some IntentResult {
        TourActivity.Button(rawValue: button).map { Self.pressed?($0) }
        return .result()
    }
}
