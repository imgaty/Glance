//
//  TourWays.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import SwiftUI

/// One of the ways to do what a step of the tour teaches, for its card to say, and to show in its turn (the user,
/// 2026-12-24: "someplaces it should allow multiple ways to reach a place and the onboarding should say that").
struct TourWay: Hashable {
    enum Shown: Hashable {
        case pointer, buttons, outside
        case swipe(NotchGesture, held: Bool)
        case keys([String])
    }

    let says: String
    let shows: Shown

    /// Once through its picture.
    var lasts: Double {
        switch shows {
        case .pointer, .buttons, .outside: 3.7
        case .swipe: 3.2
        case .keys: 2.6
        }
    }

    /// Only those that work on this Mac, with the shortcuts it has. `allowed`: three fingers are the notch's.
    @MainActor static func all(for step: TourStep, allowed: Bool) -> [TourWay] {
        let player = combo(.music), tray = combo(.tray)
        switch step {
        case .open:
            return [
                TourWay(says: Opening.current.onClick ? String(localized: "Click the notch") : String(localized: "Point at the notch"), shows: .pointer),
                player.map { TourWay(says: String(localized: "Press \($0.symbols)"), shows: .keys($0.keys)) },
            ].compactMap(\.self)
        case .songs:
            return [
                TourWay(says: String(localized: "Swipe left or right with two fingers"), shows: .swipe(.songs, held: false)),
                TourWay(says: String(localized: "Click the player's buttons"), shows: .buttons),
            ]
        case .close:
            let swipe = NotchGesture.towardClosed > 0 ? String(localized: "Swipe down with two fingers") : String(localized: "Swipe up with two fingers")
            return [
                TourWay(says: swipe, shows: .swipe(.close, held: false)), TourWay(says: String(localized: "Click outside it"), shows: .outside),
                player.map { TourWay(says: String(localized: "Press \($0.symbols)"), shows: .keys($0.keys)) },
            ].compactMap(\.self)
        case .pages:
            let swipe = NotchGesture.towardTray > 0 ? String(localized: "Swipe right with three fingers") : String(localized: "Swipe left with three fingers")
            return [
                allowed ? TourWay(says: swipe, shows: .swipe(.tools, held: false)) : nil,
                TourWay(says: String(localized: "Hold Shift and swipe with two fingers"), shows: .swipe(.tools, held: true)),
                tray.map { tray in
                    let says = player.map { String(localized: "Press \(tray.symbols), and \($0.symbols) to go back") } ?? String(localized: "Press \(tray.symbols)")
                    return TourWay(says: says, shows: .keys(tray.keys))
                },
            ].compactMap(\.self)
        case .sound, .lyrics, .players, .drop, .screenshots, .activities, .ready: return []
        }
    }

    /// The shortcut there is for something, unless another app has it.
    @MainActor private static func combo(_ action: Shortcuts.Action) -> KeyCombo? {
        let shortcuts = Shortcuts.shared
        return action.isAvailable && !shortcuts.taken.contains(action) ? shortcuts.combos[action] ?? action.standard : nil
    }
}

/// The way that's said, in the picture's place.
struct TourWayPicture: View {
    let way: TourWay

    var body: some View {
        switch way.shows {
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
                        .foregroundStyle(scene.pressed > 0 ? .blue : .white)
                }
                .font(.system(size: 9 * scale))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// The open notch closed by a click off it.
private struct TourClosing: View {
    var body: some View {
        TourClick(tip: CGPoint(x: 34, y: 50), stays: 1.3, staysOver: true) { scene in
            TourPicture.notch(open: 1 - scene.open, height: 36) { EmptyView() }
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
