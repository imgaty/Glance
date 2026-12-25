//
//  TourWays.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import SwiftUI

/// One of the ways to do what a step of the tour teaches: its picture shows each in turn, and its words name them
/// all in one sentence (the user, 2026-12-24: "someplaces it should allow multiple ways to reach a place and the
/// onboarding should say that", "make the description of all sections of onboarding say: click the notch or press
/// opt shift 1").
enum TourWay: Hashable {
    case pointer, buttons, outside
    case swipe(NotchGesture, held: Bool)
    case keys([String])

    /// Once through its picture.
    var lasts: Double {
        switch self {
        case .pointer, .buttons, .outside: 3.7
        case .swipe: 3.2
        case .keys: 2.6
        }
    }

    /// Only those that work on this Mac, with the shortcuts it has. `page`: the one the notch is open to.
    @MainActor static func all(for step: TourStep, page: NotchPage) -> [TourWay] {
        let ways: [TourWay?] =
            switch step {
            case .open: [.pointer, combo(for: .player).map { .keys($0.keys) }]
            case .songs: [.swipe(.songs, held: false), .buttons]
            case .close: [.swipe(.close, held: false), .outside, combo(for: page).map { .keys($0.keys) }]
            case .pages: [.swipe(.tools, held: false), .swipe(.tools, held: true), thereAndBack.map { .keys($0.tray.keys) }]
            case .sound, .lyrics, .players, .drop, .screenshots, .activities, .ready: []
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

/// The way that shows now, in the picture's place.
struct TourWayPicture: View {
    let way: TourWay

    var body: some View {
        switch way {
        case .pointer: TourOpening(clicks: Opening.current.onClick)
        case .buttons: TourSkipping()
        case .outside: TourClosing()
        case .swipe(let gesture, let held): TourTrackpad(gesture: gesture, held: held)
        case .keys(let keys): TourKeys(keys: keys)
        }
    }
}

/// The player's own button for the next song, clicked.
private struct TourSkipping: View {
    var body: some View {
        TourClick(tip: CGPoint(x: 66, y: 21), stays: 1.3, staysOver: true) { scene in
            let scale = TourPicture.scale
            TourPicture.notch(open: 1, height: 36) {
                HStack(spacing: 5 * scale) {
                    Image(systemName: "backward.fill")
                    Image(systemName: "pause.fill")
                    Image(systemName: "forward.fill")
                        .scaleEffect(1 - 0.2 * scene.pressed)
                        .foregroundStyle(.blue)
                }
                .font(.system(size: 9 * scale))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// The open notch closed by a click off it, where the pointer fades (the user, 2026-12-25: "dont move the cursor
/// back, after it clicks just fade it out").
private struct TourClosing: View {
    var body: some View {
        TourClick(tip: CGPoint(x: 34, y: 50), stays: 1.3) { scene in
            TourPicture.notch(open: 1 - scene.open, height: 36) { TourPlayer().opacity(min(max(1 - scene.open * 2, 0), 1)) }
        }
    }
}

/// A shortcut's keys, pressed one after the other and let go together.
private struct TourKeys: View {
    let keys: [String]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let side: CGFloat = 40, between: CGFloat = 6

    var body: some View {
        let width = CGFloat(keys.count) * (Self.side + Self.between) - Self.between
        Group {
            if reduceMotion {
                row(down: keys.count)
            } else {
                PhaseAnimator(0...keys.count) {
                    row(down: $0)
                } animation: { down in
                    down == 0 ? .easeOut(duration: 0.2).delay(1) : .easeOut(duration: 0.12).delay(down == 1 ? 0.6 : 0.06)
                }
            }
        }
        .scaleEffect(min(TourPicture.size.width / width, 1))
        .frame(width: TourPicture.size.width, height: TourPicture.size.height)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func row(down: Int) -> some View {
        HStack(spacing: Self.between) {
            ForEach(keys.indices, id: \.self) { key in
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous), isDown = key < down
                Text(verbatim: keys[key])
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .fixedSize()
                    .frame(width: Self.side, height: Self.side)
                    .background { shape.fill(.blue.opacity(isDown ? 1 : 0)) }
                    .overlay { shape.strokeBorder(isDown ? .blue : .white, lineWidth: TourPicture.line) }
            }
        }
        .fixedSize()
    }
}
