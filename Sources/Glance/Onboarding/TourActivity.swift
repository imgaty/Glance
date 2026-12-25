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
        /// How far round its hand is, how far up each of its bars and, after them, how swollen its sign, how bright its dot,
        /// or how many seconds of a voice there are, which move from one to the next.
        var moves: [Double] = []
        /// A song's cover or a shortcut's icon, and a color for each bar. macOS takes no more than 4 KB in all.
        var picture: Data?
        var colors: [UInt32] = []

        func elapsed(_ now: Date = .now) -> Double { max((stopped ?? now).timeIntervalSince(start), 0) }
    }

    enum Button: String { case pause, stop, previous, next }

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
