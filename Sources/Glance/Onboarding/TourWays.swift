//
//  TourWays.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import SwiftUI

/// One of the ways to do what a step of the tour teaches: its picture shows each in turn (see `TourAct`), and its words
/// name them all in one sentence (the user, 2026-12-24: "someplaces it should allow multiple ways to reach a place and the
/// onboarding should say that", "make the description of all sections of onboarding say: click the notch or press
/// opt shift 1").
enum TourWay: Hashable {
    case pointer, buttons, outside
    case swipe(NotchGesture, held: Bool)
    /// A shortcut's, and those of the one that goes back.
    case keys([String], back: [String]? = nil)

    /// Only those that work on this Mac, with the shortcuts it has. `page`: the one the notch is open to.
    @MainActor static func all(for step: TourStep, page: NotchPage) -> [TourWay] {
        let ways: [TourWay?] =
            switch step {
            case .open: [.pointer, combo(for: .player).map { .keys($0.keys) }]
            case .songs: [.swipe(.songs, held: false), .buttons]
            case .close: [.swipe(.close, held: false), .outside, combo(for: page).map { .keys($0.keys) }]
            case .pages: [.swipe(.tools, held: false), .swipe(.tools, held: true), thereAndBack.map { .keys($0.tray.keys, back: $0.player.keys) }]
            case .sound, .lyrics, .players, .drop, .screenshots, .activities, .battery, .ready: []
            }
        return ways.compactMap(\.self)
    }

    /// The shortcut that opens a page, and closes the notch only from that same one, unless another app has it.
    @MainActor static func combo(for page: NotchPage) -> KeyCombo? {
        let shortcuts = Shortcuts.shared, action = page == .tray ? Shortcuts.Action.tray : .music
        return action.isAvailable && !shortcuts.taken.contains(action) ? shortcuts.combos[action] ?? action.standard : nil
    }

    /// To the tray, and back to the player.
    @MainActor static var thereAndBack: (tray: KeyCombo, player: KeyCombo)? {
        guard let tray = combo(for: .tray), let player = combo(for: .player) else { return nil }
        return (tray, player)
    }
}
