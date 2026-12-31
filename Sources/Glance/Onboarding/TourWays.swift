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
        case .pointer, .outside: 3.7
        case .buttons: 2.9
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

/// The button for the next song clicked, once: its arrows go by as they do in the notch, and the line starts over.
private struct TourSkipping: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How many songs have gone by, and whether the button is down.
    @State private var skips = 0
    @State private var pressed = false
    @State private var there = false
    @State private var seen = false

    var body: some View {
        let scale = TourPicture.scale, middle = TourPicture.size.width / 2
        // Under the arrows and to their right, so the pointer hides none of them.
        let button = CGPoint(x: middle + TourPlayer.apart * scale, y: TourPlayer.down * scale), tip = CGPoint(x: button.x + 5 * scale, y: button.y + 4 * scale)
        ZStack(alignment: .topLeading) {
            TourPlayer.notch(open: 1, skips: skips, pressed: pressed)
            TourPointer(pressed: pressed ? 1 : 0)
                .offset(x: there || reduceMotion ? tip.x : 80 * scale, y: there || reduceMotion ? tip.y : 57 * scale)
                .opacity(seen || reduceMotion ? 1 : 0)
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height, alignment: .top)
        .clipShape(TourPicture.shape)
        .overlay { TourPicture.outline }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            await plays()
        }
    }

    /// Once through, as long as its turn is (see `TourWay.lasts`).
    private func plays() async {
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        withAnimation(.easeOut(duration: 0.2)) { seen = true }
        await wait(0.25)
        withAnimation(.easeInOut(duration: 0.7)) { there = true }
        await wait(0.9)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.08)) { pressed = true }
        await wait(0.1)
        withAnimation(.easeOut(duration: 0.18)) { pressed = false }
        withAnimation(.easeInOut(duration: 0.35)) { skips = 1 }
        await wait(1.3)
        withAnimation(.easeOut(duration: 0.25)) { seen = false }
    }
}

/// The open notch closed by a click off it. The pointer comes off the notch and clicks the empty screen, where it
/// fades; the notch goes back up with what's in it and stays shut. The round starts over out of sight, so it never
/// springs open again (the user, 2026-12-25).
private struct TourClosing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Scene {
        var seen = 1.0
        var pointer = 0.0
        /// From the notch to where it clicks.
        var gone = 0.0
        var pressed = 0.0
        /// The click, spreading.
        var ring = 0.0
        var open = 1.0
    }

    // In Trackpad settings' own points.
    private static let from = CGPoint(x: 55, y: 27), to = CGPoint(x: 31, y: 52)
    private static let clicks = 1.35
    private static let round = 3.7

    var body: some View {
        ZStack {
            if reduceMotion {
                draw(Scene(pointer: 1, gone: 1, open: 1))
            } else {
                TourLoop(Scene(seen: 0)) {
                    draw($0)
                } keyframes: {
                    KeyframeTrack(\.seen) {
                        LinearKeyframe(1, duration: 0.25)
                        LinearKeyframe(1, duration: Self.round - 0.5)
                        LinearKeyframe(0, duration: 0.25)
                    }
                    KeyframeTrack(\.pointer) {
                        LinearKeyframe(1, duration: 0.25)
                        LinearKeyframe(1, duration: Self.clicks + 0.1)
                        LinearKeyframe(0, duration: 0.35, timingCurve: .easeOut)
                        LinearKeyframe(0, duration: Self.round - Self.clicks - 0.7)
                    }
                    KeyframeTrack(\.gone) {
                        LinearKeyframe(0, duration: 0.4)
                        LinearKeyframe(1, duration: 0.75, timingCurve: .easeInOut)
                        LinearKeyframe(1, duration: Self.round - 1.15)
                    }
                    KeyframeTrack(\.pressed) {
                        LinearKeyframe(0, duration: Self.clicks - 0.09)
                        LinearKeyframe(1, duration: 0.09)
                        LinearKeyframe(0, duration: 0.16)
                        LinearKeyframe(0, duration: Self.round - Self.clicks - 0.16)
                    }
                    KeyframeTrack(\.ring) {
                        LinearKeyframe(0, duration: Self.clicks)
                        LinearKeyframe(1, duration: 0.5, timingCurve: .easeOut)
                        LinearKeyframe(1, duration: Self.round - Self.clicks - 0.5)
                    }
                    KeyframeTrack(\.open) {
                        LinearKeyframe(1, duration: Self.clicks + 0.06)
                        SpringKeyframe(0, duration: Self.round - Self.clicks - 0.06, spring: Spring(response: 0.45, dampingRatio: 0.86))
                    }
                }
            }
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height, alignment: .top)
        .clipShape(TourPicture.shape)
        .overlay { TourPicture.outline }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func draw(_ scene: Scene) -> some View {
        let scale = TourPicture.scale, size = 22 * scale * scene.ring
        let point = CGPoint(x: (Self.from.x + (Self.to.x - Self.from.x) * scene.gone) * scale, y: (Self.from.y + (Self.to.y - Self.from.y) * scene.gone) * scale)
        return ZStack(alignment: .topLeading) {
            TourPlaying.notch(open: scene.open)
            Circle().strokeBorder(.blue, lineWidth: TourPicture.line)
                .frame(width: size, height: size)
                .opacity(scene.ring > 0 ? 1 - scene.ring : 0)
                .offset(x: point.x - size / 2, y: point.y - size / 2)
            TourPointer(pressed: scene.pressed)
                .offset(x: point.x, y: point.y)
                .opacity(scene.pointer)
        }
        .opacity(scene.seen)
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
