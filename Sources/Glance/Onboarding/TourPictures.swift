//
//  TourPictures.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import SwiftUI

/// The pictures beside the welcome tour's words, all in one place of this size, drawn as Trackpad settings
/// draws its gestures: an outline with nothing in it, white and blue, and one gray for what's in neither (the user,
/// 2026-12-24: "make every animation on a section at least 2 colors, white and blue, if that looks too saturated,
/// add one shade of gray and only one").
enum TourPicture {
    /// Dark, so the white and the blue stand out from it (the user, 2026-12-25).
    static let gray = Color(white: 0.34)
    /// As tall as three lines of a card's words under their title, with the button under them, so a picture
    /// goes from the top of the card to its bottom (the user, 2026-12-23), and as wide for that as the
    /// trackpad in Trackpad settings.
    static let size = CGSize(width: 138, height: 105)
    /// How much larger than that one, 96 points by 73 at the head of its page (macOS 27.3).
    static let scale = size.height / 73
    static let line: CGFloat = 2.5

    /// The screen, or the trackpad, it's drawn on.
    static let shape = RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)

    static var outline: some View {
        shape
            .strokeBorder(.white, lineWidth: line)
            .frame(width: size.width, height: size.height)
    }

    /// The notch at the top of a display, on its way from closed to open, to this size.
    static func notch(open: Double, height: CGFloat, width: CGFloat = 60, @ViewBuilder content: () -> some View) -> some View {
        let corner = (4 + 5 * open) * scale
        return UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous)
            .strokeBorder(.white, lineWidth: line)
            .overlay(alignment: .topLeading, content: content)
            .frame(width: max((32 + (width - 32) * open) * scale, 0), height: max((10 + (height - 10) * open) * scale, 0))
            .frame(width: size.width)
    }
}

/// Glance's icon, as large as it's seen: its picture has room around it, for its shadow.
struct TourIcon: View {
    let size: CGFloat
    /// Of the picture's 1024 points, on each side.
    fileprivate static let around: CGFloat = 100
    /// How large its whole picture is.
    static func whole(for size: CGFloat) -> CGFloat { size * 1024 / (1024 - around * 2) }

    var body: some View {
        let whole = Self.whole(for: size)
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .frame(width: whole, height: whole)
            .padding((size - whole) / 2)
            .accessibilityHidden(true)
    }
}

/// Fingers on a trackpad making a gesture, round after round. How large they are, how far apart, how far they
/// go and how long that takes are Trackpad settings' own, at the picture's scale; only the wait between
/// rounds, which there is with none on it, is mostly spent about to touch it.
struct TourTrackpad: View {
    let gesture: NotchGesture
    /// With two fingers and Shift instead of three.
    var held = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Hand {
        var seen = 0.0
        /// On the trackpad, rather than over it.
        var down = 0.0
        var gone = 0.0
        var trail = 0.0
    }

    private static let finger = 11 * TourPicture.scale
    private static let hovering = 12.25 * TourPicture.scale
    private static let trail = 10 * TourPicture.scale

    private var fingers: Int { held ? 2 : gesture.fingers }
    private var gap: CGFloat { (fingers == 3 ? 16 : 15) * TourPicture.scale }
    private var travel: CGFloat { (gesture == .close ? 31.5 : fingers == 3 ? 22 : 27.5) * TourPicture.scale }
    /// Which way they go: right and down are 1.
    private var way: CGSize {
        switch gesture {
        case .songs: CGSize(width: NotchGesture.towardNextSong, height: 0)
        case .tools: CGSize(width: NotchGesture.towardTray, height: 0)
        case .close, .putAway: CGSize(width: 0, height: NotchGesture.towardClosed)
        }
    }

    var body: some View {
        TourPicture.outline
            .overlay {
                if reduceMotion {
                    draw(Hand(seen: 1, down: 1, gone: 1, trail: 1))
                } else {
                    TourLoop(Hand()) {
                        draw($0)
                    } keyframes: {
                        KeyframeTrack(\.seen) {
                            LinearKeyframe(1, duration: 0.2)
                            LinearKeyframe(1, duration: 2.5)
                            LinearKeyframe(0, duration: 0.2)
                            LinearKeyframe(0, duration: 0.3)
                        }
                        KeyframeTrack(\.down) {
                            LinearKeyframe(0, duration: 0.95)
                            LinearKeyframe(1, duration: 0.13)
                            LinearKeyframe(1, duration: 1.47)
                            LinearKeyframe(0, duration: 0.13)
                            LinearKeyframe(0, duration: 0.52)
                        }
                        KeyframeTrack(\.gone) {
                            LinearKeyframe(0, duration: 1.48)
                            LinearKeyframe(1, duration: 1, timingCurve: .easeInOut)
                            LinearKeyframe(1, duration: 0.72)
                        }
                        KeyframeTrack(\.trail) {
                            LinearKeyframe(0, duration: 1.48)
                            LinearKeyframe(1, duration: 0.3)
                            LinearKeyframe(1, duration: 0.45)
                            LinearKeyframe(0, duration: 0.3)
                            LinearKeyframe(0, duration: 0.67)
                        }
                    }
                }
            }
            .overlay(alignment: .bottomLeading) { if held { ShiftKey() } }
            // Fingers go the same way whichever way the words read.
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
    }

    private func draw(_ hand: Hand) -> some View {
        ZStack {
            ForEach(0..<fingers, id: \.self) { finger in
                let place = place(of: finger, gone: hand.gone)
                let size = Self.hovering + (Self.finger - Self.hovering) * hand.down
                ZStack {
                    trail.opacity(0.6 * hand.trail)
                    Circle().fill(.blue.opacity(0.25 + 0.75 * hand.down))
                        .strokeBorder(.blue, lineWidth: 1)
                        .frame(width: size, height: size)
                }
                .offset(place)
            }
        }
        .opacity(hand.seen)
    }

    /// Behind the finger, from its middle, gone within a finger's width of its edge.
    private var trail: some View {
        let across = way.width != 0
        let long = Self.finger / 2 + Self.trail
        return Rectangle()
            .fill(
                LinearGradient(
                    colors: [.blue, .blue.opacity(0)], startPoint: UnitPoint(x: way.width > 0 ? 1 : 0, y: way.height > 0 ? 1 : 0),
                    endPoint: across ? UnitPoint(x: way.width > 0 ? 0 : 1, y: 0) : UnitPoint(x: 0, y: way.height > 0 ? 0 : 1))
            )
            .frame(width: across ? long : Self.finger, height: across ? Self.finger : long)
            .offset(x: -way.width * long / 2, y: -way.height * long / 2)
    }

    private func place(of finger: Int, gone: CGFloat) -> CGSize {
        let along = (gone - 0.5) * travel
        // Three rest on a trackpad with the middle one furthest up, and sideways ones above its middle.
        let up = (fingers == 3 ? (finger == 1 ? 11.8 : 7.3) : gesture == .close ? 0 : 12.1) * TourPicture.scale
        return CGSize(width: (CGFloat(finger) - CGFloat(fingers - 1) / 2) * gap + way.width * along, height: way.height * along - up)
    }
}

/// The Shift key, held: in a corner of the trackpad, its outline cut clear of it.
private struct ShiftKey: View {
    var body: some View {
        let scale = TourPicture.scale
        Image(systemName: "shift")
            .font(.system(size: 12 * scale, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 40 * scale, height: 24 * scale)
            .background(.blue, in: .rect(cornerRadius: 6 * scale, style: .continuous))
            .background { RoundedRectangle(cornerRadius: 9 * scale, style: .continuous).fill(.black).padding(-3 * scale) }
    }
}

/// A moment of the pointer going up to the notch and clicking it.
struct TourClickScene {
    var seen = 0.0
    /// How far from where it's going the pointer is, of all the way there.
    var away = 1.0
    var pressed = 0.0
    var open = 0.0
    /// How far what it opened has gone since.
    var gone = 0.0
}

/// The pointer going up to the notch at the top of a display and clicking it, or only coming onto it: how it
/// comes, and how what it opens does, are the same whatever that is.
struct TourClick<Notch: View>: View {
    var clicks = true
    /// Where its tip ends up, in Trackpad settings' own points.
    var tip = CGPoint(x: 57, y: 6)
    /// How long it stays open for.
    let stays: Double
    /// With Reduce Motion, it's open rather than about to be clicked.
    var restsOpen = false
    /// The pointer stays on what it opens, and that closes as it goes back (the user, 2026-12-24: "the cursor in
    /// the animation fades when hovering the notch"); otherwise it's gone once it has opened it.
    var staysOver = false
    @ViewBuilder let notch: (TourClickScene) -> Notch
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var start: CGPoint { CGPoint(x: 77, y: 46) }
    /// When it opens, and how long it takes to close.
    private static var opens: Double { 1.42 }
    private static var closes: Double { 0.98 }

    var body: some View {
        let round = Self.opens + stays + Self.closes
        ZStack(alignment: .top) {
            if reduceMotion {
                draw(TourClickScene(seen: restsOpen ? 0 : 1, away: 0, open: restsOpen ? 1 : 0))
            } else {
                TourLoop(TourClickScene(seen: staysOver ? 1 : 0)) {
                    draw($0)
                } keyframes: {
                    KeyframeTrack(\.seen) {
                        LinearKeyframe(1, duration: 0.2)
                        LinearKeyframe(1, duration: 1.4)
                        LinearKeyframe(staysOver ? 1 : 0, duration: 0.25)
                        LinearKeyframe(staysOver ? 1 : 0, duration: round - 1.85)
                    }
                    KeyframeTrack(\.away) {
                        LinearKeyframe(1, duration: 0.35)
                        LinearKeyframe(0, duration: 0.8, timingCurve: .easeInOut)
                        LinearKeyframe(0, duration: Self.opens + stays - 1.15)
                        LinearKeyframe(staysOver ? 1 : 0, duration: 0.8, timingCurve: .easeInOut)
                        LinearKeyframe(staysOver ? 1 : 0, duration: Self.closes - 0.8)
                    }
                    KeyframeTrack(\.pressed) {
                        LinearKeyframe(0, duration: 1.3)
                        LinearKeyframe(1, duration: 0.08)
                        LinearKeyframe(0, duration: 0.12)
                        LinearKeyframe(0, duration: round - 1.5)
                    }
                    KeyframeTrack(\.open) {
                        LinearKeyframe(0, duration: Self.opens)
                        SpringKeyframe(1, duration: stays, spring: Spring(response: NotchMotion.response, dampingRatio: NotchMotion.damping))
                        SpringKeyframe(0, duration: Self.closes, spring: Spring(response: NotchMotion.response, dampingRatio: 1))
                    }
                    KeyframeTrack(\.gone) {
                        LinearKeyframe(0, duration: Self.opens + stays * 0.42)
                        SpringKeyframe(1, duration: stays * 0.58 + Self.closes, spring: Spring(response: 0.6, dampingRatio: 0.9))
                    }
                }
            }
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height, alignment: .top)
        // The screen's edge goes over all of it, and nothing past it.
        .clipShape(TourPicture.shape)
        .overlay { TourPicture.outline }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func draw(_ scene: TourClickScene) -> some View {
        let scale = TourPicture.scale
        let point = CGPoint(x: (tip.x + (Self.start.x - tip.x) * scene.away) * scale, y: (tip.y + (Self.start.y - tip.y) * scene.away) * scale)
        return ZStack(alignment: .topLeading) {
            notch(scene)
            TourPointer(pressed: clicks ? scene.pressed : 0)
                .offset(x: point.x, y: point.y)
                .opacity(scene.seen)
        }
    }
}

/// The Mac's own pointer, its tip where it's put, a little smaller while it's pressed.
struct TourPointer: View {
    let pressed: Double

    var body: some View {
        let arrow = NSCursor.arrow.image, hot = NSCursor.arrow.hotSpot, scale = TourPicture.scale
        Image(nsImage: arrow)
            .resizable()
            .frame(width: arrow.size.width * scale, height: arrow.size.height * scale)
            .scaleEffect(1 - 0.14 * pressed, anchor: UnitPoint(x: hot.x / arrow.size.width, y: hot.y / arrow.size.height))
            .offset(x: -hot.x * scale, y: -hot.y * scale)
    }
}

/// The notch opened to what's playing.
struct TourOpening: View {
    let clicks: Bool

    var body: some View {
        // Where it stays, it's clear of the title.
        TourClick(clicks: clicks, tip: CGPoint(x: 60.5, y: 6), stays: 1.3, staysOver: true) { TourPlaying.notch(open: $0.open) }
    }
}

/// What's in the notch comes in as it opens, in its middle and never past its edge.
private struct TourUnfold: ViewModifier {
    let open: Double

    func body(content: Content) -> some View {
        content
            .fixedSize()
            .scaleEffect(0.5 + 0.5 * open, anchor: .top)
            .opacity(TourFlight.ease(0.45, 0.95, open))
            .frame(maxWidth: .infinity)
    }
}

/// What's playing, for the notch being opened to it and closed: the cover, the title over the artist, and how far it has
/// got (the user, 2026-12-26: "remove the buttons readd the cover and song title and artist"; 2026-12-27: closed, it
/// "should show the player like in the first step").
struct TourPlaying: View {
    /// In the notch, on its way from closed to open.
    static func notch(open: Double) -> some View {
        TourPicture.notch(open: open, height: 36) { TourPlaying().modifier(TourUnfold(open: open)) }
    }

    var body: some View {
        let scale = TourPicture.scale, thin = 2.5 * scale
        VStack(alignment: .leading, spacing: 5 * scale) {
            HStack(spacing: 4 * scale) {
                RoundedRectangle(cornerRadius: 3 * scale, style: .continuous).fill(.white).frame(width: 13 * scale, height: 13 * scale)
                VStack(alignment: .leading, spacing: 3 * scale) {
                    Capsule().fill(.white).frame(width: 15 * scale, height: thin)
                    Capsule().fill(TourPicture.gray).frame(width: 10 * scale, height: thin)
                }
            }
            Capsule().fill(TourPicture.gray).frame(width: 44 * scale, height: thin)
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 17 * scale) }
        }
        .padding(.top, 8 * scale)
    }
}

/// The player in the open notch, where it's used: how far the song has got over the notch's own
/// buttons, white and gray alone (the user, 2026-12-25: "remove the cover and title keep just the play line and the
/// buttons", "only feature 2 colors, white and gray").
struct TourPlayer: View {
    /// Songs gone by, and whether the button for the next is down.
    var skips = 0
    var pressed = false

    // In Trackpad settings' own points.
    private static let notch = CGSize(width: 74, height: 36)
    /// From one button's middle to the next, and where they are down the notch.
    static let apart: CGFloat = 20, down: CGFloat = 22
    private static let around: CGFloat = 9, thin: CGFloat = 2.5, high: CGFloat = 10
    /// How large the buttons are beside the notch's own.
    private static let glyph: CGFloat = 0.5

    /// In the notch, on its way from closed to open.
    static func notch(open: Double, skips: Int = 0, pressed: Bool = false) -> some View {
        TourPicture.notch(open: open, height: notch.height, width: notch.width) {
            TourPlayer(skips: skips, pressed: pressed).modifier(TourUnfold(open: open))
        }
    }

    var body: some View {
        let scale = TourPicture.scale, wide = Self.notch.width - Self.around * 2
        VStack(spacing: (Self.down - Self.high / 2 - Self.around - Self.thin) * scale) {
            // From the start again with each song.
            Capsule().fill(TourPicture.gray)
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: (skips == 0 ? 26 : 5) * scale) }
                .frame(width: wide * scale, height: Self.thin * scale)
            HStack(spacing: 0) {
                button { SkipSymbol(forward: false, skips: 0) }
                button { PlayPauseSymbol(playing: true) }
                button { SkipSymbol(forward: true, skips: skips) }
                    .scaleEffect(pressed ? 0.82 : 1)
            }
            .foregroundStyle(.white)
        }
        .padding(.top, Self.around * scale)
    }

    private func button(@ViewBuilder _ glyph: () -> some View) -> some View {
        let scale = TourPicture.scale
        return glyph().scaleEffect(Self.glyph * scale / 1.1).frame(width: Self.apart * scale, height: Self.high * scale)
    }
}

/// The player's bars, as few as still read as sound.
struct TourLittleBars: View {
    let levels: (Date) -> [Float]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 8.5, height: 8.7)
    private static let bar: CGFloat = 1.9

    var body: some View {
        let scale = TourPicture.scale, thick = Self.bar * scale
        Beating(every: 1.0 / WaveformGlyph.demoRate, paused: reduceMotion) { now in
            let levels = reduceMotion ? WaveformGlyph.motionless : levels(now)
            HStack(spacing: 0) {
                ForEach([1, 2, 4], id: \.self) { band in
                    if band > 1 { Spacer(minLength: 0) }
                    Capsule().fill(.white)
                        .frame(width: thick, height: thick + (Self.size.height * scale - thick) * CGFloat(min(max(levels[band], 0), 1)))
                }
            }
            .animation(WaveformGlyph.readingCurve, value: now)
        }
        .frame(width: Self.size.width * scale, height: Self.size.height * scale)
        .geometryGroup()
    }
}

/// The open notch with only a cover, a small waveform and how far the song's got. The waveform is clicked, and the
/// notch widens for the song's words, which come in beside them and go up a line as they're sung (the user,
/// 2026-12-24: "keep just the cover and the lyrics and waveform", "and the playback bar").
struct TourLyrics: View {
    @ObservedObject var song: NowPlaying

    // In Trackpad settings' own points. The player makes room for the words.
    private static let around: CGFloat = 8
    private static let player = CGSize(width: 44, height: 20.5)
    private static let narrowed: CGFloat = 31
    private static let cover: CGFloat = 13
    private static let thin: CGFloat = 2.5
    /// From the player to the words, as much black as there is around them, inside the outline (the user, 2026-12-24);
    /// how wide each line of them is, and from one to the next.
    private static let between = around - TourPicture.line / TourPicture.scale
    private static let words: [CGFloat] = [20, 14, 18, 12]
    private static let step: CGFloat = 7.4

    var body: some View {
        // On the bars, clear of their middle.
        TourClick(tip: CGPoint(x: 67.5, y: 16.5), stays: 3, restsOpen: true) { scene in
            let scale = TourPicture.scale, corner = 9 * scale, player = Self.player.width + (Self.narrowed - Self.player.width) * scene.open
            TourPicture.notch(open: 1, height: 36, width: Self.around * 2 + player + (Self.between + Self.words[0]) * scene.open) {
                ZStack(alignment: .topLeading) {
                    self.player(width: player, pressed: scene.pressed)
                    words(scene)
                }
                .padding([.leading, .top], Self.around * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                // The words are there as the notch gets to them.
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous).inset(by: TourPicture.line))
            }
        }
    }

    /// The bars end where how far it's got does.
    private func player(width: CGFloat, pressed: Double) -> some View {
        let scale = TourPicture.scale
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 3 * scale, style: .continuous).fill(.white).frame(width: Self.cover * scale, height: Self.cover * scale)
                Spacer(minLength: 0)
                TourLittleBars { TourSound.levels(of: song, at: $0) }.scaleEffect(1 - 0.14 * pressed)
            }
            Spacer(minLength: 0)
            Capsule().fill(TourPicture.gray).frame(height: Self.thin * scale)
        }
        .frame(width: width * scale, height: Self.player.height * scale)
    }

    /// Three lines, level with the player's middle, the second being sung: as they go up, the first goes, the third
    /// is sung and a fourth comes in under it.
    private func words(_ scene: TourClickScene) -> some View {
        let scale = TourPicture.scale
        return ForEach(Self.words.indices, id: \.self) { line in
            let place = Double(line) - scene.gone, lit = max(1 - abs(place - 1), 0)
            let there = place < 0 ? max(1 + place * 2, 0) : min(max(1 - (place - 2) * 1.5, 0), 1)
            // One after another, from the side the notch widens to.
            let wait = 0.08 * min(max(place, 0), 2), shown = TourFlight.ease(0.42 + wait, 0.84 + wait, scene.open)
            ZStack {
                Capsule().fill(TourPicture.gray.opacity(1 - lit))
                Capsule().fill(.white.opacity(lit))
            }
            .frame(width: Self.words[line] * scale, height: Self.thin * scale)
            .offset(
                x: (Self.narrowed + Self.between + 6 * (1 - shown)) * scale,
                y: ((Self.player.height - Self.thin) / 2 + Self.step * (place - 1)) * scale
            )
            .opacity(there * shown)
        }
    }
}

/// A screenshot, in the corner macOS shows it in as it's taken, going up into the tray by itself.
struct TourScreenshot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Scene {
        var seen = 0.0
        /// How far it's come, from the corner to the tray.
        var gone = 0.0
        var open = 0.0
    }

    var body: some View {
        ZStack(alignment: .top) {
            if reduceMotion {
                draw(Scene(seen: 1, gone: 1, open: 1))
            } else {
                TourLoop(Scene()) {
                    draw($0)
                } keyframes: {
                    KeyframeTrack(\.seen) {
                        LinearKeyframe(0, duration: 0.35)
                        LinearKeyframe(1, duration: 0.2)
                        LinearKeyframe(1, duration: 2.75)
                        LinearKeyframe(0, duration: 0.15)
                        LinearKeyframe(0, duration: 0.75)
                    }
                    KeyframeTrack(\.gone) {
                        LinearKeyframe(0, duration: 1.35)
                        LinearKeyframe(1, duration: 0.7, timingCurve: .easeInOut)
                        LinearKeyframe(1, duration: 2.15)
                    }
                    KeyframeTrack(\.open) {
                        LinearKeyframe(0, duration: 1.35)
                        SpringKeyframe(1, duration: 1.95, spring: Spring(response: NotchMotion.response, dampingRatio: NotchMotion.damping))
                        SpringKeyframe(0, duration: 0.9, spring: Spring(response: NotchMotion.response, dampingRatio: 1))
                    }
                }
            }
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height, alignment: .top)
        .overlay { TourPicture.outline }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func draw(_ scene: Scene) -> some View {
        let scale = TourPicture.scale, middle = TourPicture.size.width / 2
        let corner = CGPoint(x: TourPicture.size.width - 18 * scale, y: TourPicture.size.height - 14.5 * scale), tray = CGPoint(x: middle, y: 13 * scale)
        return ZStack(alignment: .topLeading) {
            TourPicture.notch(open: scene.open, height: 26) { EmptyView() }
            RoundedRectangle(cornerRadius: 3 * scale, style: .continuous)
                .fill(.blue)
                .frame(width: 22 * scale, height: 15 * scale)
                .position(x: corner.x + (tray.x - corner.x) * scene.gone, y: corner.y + (tray.y - corner.y) * scene.gone)
                .opacity(scene.seen)
        }
    }
}

/// The bars that move with what's playing, large: as the notch's own do with the tour's song, which goes round without
/// an end, so they never rest nor start over (the user, 2026-12-27: "it was better if it looped better and moved for
/// the way the actual waveform moves").
struct TourBars: View {
    @ObservedObject var song: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var began = Date.now

    /// How often they hear the song, a second: half as often as the notch's, which this large never seem to rest (the
    /// user, 2026-12-25: "too agitated, make them slower and more smooth").
    static let pace = WaveformGlyph.demoRate / 2
    /// From wherever the last reading has got them, and as fast as they were going, so they turn without stopping.
    static let takingUp = Animation.spring(response: 0.35, dampingFraction: 1)

    var body: some View {
        Beating(every: 1 / Self.pace, paused: reduceMotion) { now in
            bars(reduceMotion ? WaveformGlyph.motionless : Self.levels(of: song, after: now.timeIntervalSince(began)))
                .animation(Self.takingUp, value: now)
        }
        // With nothing round them, as wide as the picture (the user, 2026-12-25: "remove the white border around").
        .frame(width: TourPicture.size.width, height: TourPicture.size.width * 45 / 62)
        .frame(width: TourPicture.size.width, height: TourPicture.size.height)
        .accessibilityHidden(true)
    }

    /// The song's readings one after another, none left out however late a beat of theirs comes.
    static func levels(of song: NowPlaying, after seconds: TimeInterval) -> [Float] {
        let reading = (seconds * pace).rounded()
        return TourSound.levels(of: song, at: Date(timeIntervalSinceReferenceDate: (reading + 0.5) / WaveformGlyph.demoRate))
    }

    private func bars(_ levels: [Float]) -> some View {
        GeometryReader { proxy in
            ForEach(0..<AudioLevels.bands, id: \.self) { band in
                let bar = WaveformGlyph.bar(band, level: levels[band], in: proxy.size)
                Capsule()
                    .fill(.blue)
                    .frame(width: bar.width, height: bar.height)
                    .position(x: bar.midX, y: bar.midY)
            }
        }
    }
}

/// What the tour's song sounds like.
@MainActor private enum TourSound {
    /// Those the notch will have once it's allowed, its own still at rest.
    static func levels(of song: NowPlaying, at now: Date) -> [Float] {
        guard var sound = song.picturedSound else { return WaveformGlyph.resting }
        sound.isSilent = false
        return sound.levels(at: now.timeIntervalSinceReferenceDate)
    }
}

/// The apps that play, over the player's buttons they have to answer to, each lit in turn.
struct TourPlayers: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let buttons: [PlayerSlot] = [.favorite, .shuffle, .repeatMode]
    /// Two of them and the room between make the picture's width.
    private static let icon: CGFloat = 60

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: TourPicture.size.width - Self.icon * 2) {
                ForEach([PlayerScripting.music, PlayerScripting.spotify], id: \.self) { app in
                    if let icon = NSWorkspace.shared.icon(forApp: app) {
                        // An app's picture has room around its square: the square is four fifths of it.
                        Image(nsImage: icon).resizable().frame(width: Self.icon / 0.8, height: Self.icon / 0.8).frame(width: Self.icon, height: Self.icon)
                    }
                }
            }
            Spacer(minLength: 0)
            if reduceMotion {
                row(lit: 0)
            } else {
                PhaseAnimator(Self.buttons.indices) {
                    row(lit: $0)
                } animation: { _ in
                    .easeInOut(duration: 0.25).delay(0.65)
                }
            }
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height)
        .accessibilityHidden(true)
    }

    private func row(lit: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(Self.buttons.indices, id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                Image(systemName: Self.buttons[index].symbol)
                    .symbolVariant(lit == index && Self.buttons[index] == .favorite ? .fill : .none)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(lit == index ? .blue : .white)
            }
        }
    }
}

/// The kinds of Live Activities, each an icon: the one that shows now in a color of its own, the rest gray (the
/// user, 2026-12-25: "colored only when selected", "a different color when hovering"). Pointed at, one lights up and
/// grows, and clicked, it shows and stays (the user, 2026-12-27: "add hover animation and clicking to lock it in").
struct TourActivities: View {
    @ObservedObject var round: TourRound
    /// The pointer moved among them.
    var moved: () -> Void = {}
    @State private var pointed: PreviewActivity?
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let columns = 4
    /// About as large as each of them looks (28 was too large: the user, 2026-12-24).
    private static let side: CGFloat = 20
    private static let rows = TourRound.activities.count / columns
    /// All of the room there is for each: where one's ends, the next one's begins (the user, 2026-12-26: "a gapless grid").
    /// The outer ones go past the picture, whose sides the icons in them are at.
    static let cell = CGSize(width: (TourPicture.size.width - side) / CGFloat(columns - 1), height: (TourPicture.size.height - side) / CGFloat(rows - 1))

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<Self.rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<Self.columns, id: \.self) { column in kind(TourRound.activities[row * Self.columns + column]) }
                }
            }
        }
        .background {
            PointerPlace { place in
                moved()
                let kind = place.flatMap { Self.kind(at: $0, isMirrored: direction == .rightToLeft) }
                if pointed != kind { pointed = kind }
            }
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height)
    }

    /// The one that has a point, from the top left corner of all of them.
    static func kind(at point: CGPoint, isMirrored: Bool = false) -> PreviewActivity? {
        let column = Int((point.x / cell.width).rounded(.down)), row = Int((point.y / cell.height).rounded(.down))
        guard (0..<columns).contains(column), (0..<rows).contains(row) else { return nil }
        return TourRound.activities[row * columns + (isMirrored ? columns - 1 - column : column)]
    }

    private func kind(_ activity: PreviewActivity) -> some View {
        let isLit = round.shown == activity, isPointed = pointed == activity, isLocked = round.locked == activity
        return Button {
            round.choose(activity)
        } label: {
            icon(activity, tint: isLit ? Self.color(of: activity, inMenuBar: round.inMenuBar) : isPointed ? .white : TourPicture.gray)
                // Clicked, it's there at once.
                .animation(isLocked ? nil : .easeInOut(duration: 0.25), value: isLit)
                .animation(.easeOut(duration: 0.15), value: isPointed)
                .fixedSize()
                .scaleEffect(isPointed && !reduceMotion ? 1.15 : 1)
                .animation(NotchMotion.spring(response: 0.3, dampingFraction: 0.6), value: isPointed)
        }
        .buttonStyle(Press(isPointed: isPointed, isLocked: isLocked))
        .accessibilityLabel(Self.look(of: activity).name)
        .accessibilityAddTraits(isLocked ? .isSelected : [])
    }

    /// As the notch's own buttons answer the pointer and a press, with their light on all along once it's locked in.
    private struct Press: ButtonStyle {
        let isPointed: Bool
        let isLocked: Bool

        func makeBody(configuration: Configuration) -> some View {
            IslandPressFeedback(label: configuration.label, pressed: configuration.isPressed, hovered: isPointed, contactSize: 36)
                .background {
                    Circle().fill(.white.opacity(isLocked ? 0.14 : 0)).animation(.easeOut(duration: 0.15), value: isLocked)
                }
                .frame(width: cell.width, height: cell.height)
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder private func icon(_ activity: PreviewActivity, tint: Color) -> some View {
        let look = Self.look(of: activity)
        if activity == .recognition {
            ShazamGlyph(side: look.size, tint: tint)
        } else {
            SystemSymbol.glyph(look.symbol, size: look.size, weight: .medium).symbolRenderingMode(.monochrome).foregroundStyle(tint)
        }
    }

    /// The very one it has on the notch, or in the menu bar where that's another (the user, 2026-12-26: some didn't "really
    /// match that live activity's vibe"). The order they're in keeps any two of one color apart.
    static func color(of activity: PreviewActivity, inMenuBar: Bool = false) -> Color {
        switch activity {
        case .call: CallLook.green
        case .timer, .stopwatch: TimerLayout.ink
        case .device, .level: .white
        case .airDrop: AirDropLayout.tint
        case .charging: BatteryColor.green
        case .focus: FocusChange.color(for: look(of: .focus).symbol)
        case .screenRecording: RecordingLook.screenRed
        case .voiceMemo: RecordingLook.memoRed
        case .recognition: ShazamLook.blue
        case .shortcut: inMenuBar ? ShortcutPalette.cyan : ShortcutLook.newShortcut.tint ?? ShortcutPalette.cyan
        default: .pink
        }
    }

    /// AirPods Pro 3, or AirPods Pro on macOS 26, which has no symbol for them.
    private static let airPods = SystemSymbol.exists("airpods.pro.gen3") ? "airpods.pro.gen3" : "airpods.pro"

    /// macOS's own symbol for each, and its name in Settings: solid shapes filled, the
    /// clocks and AirDrop outlined, and the recording's dot and Shazam's mark with no ring round them. Each has the
    /// size it looks as large as the rest at: with one for all, the battery is half as wide again as any other.
    static func look(of activity: PreviewActivity) -> (symbol: String, size: CGFloat, name: LocalizedStringKey) {
        switch activity {
        case .call: ("phone.fill", 20, "Calls")
        case .timer: ("timer", 19, "Timer")
        case .device: (airPods, 17, "Devices")
        case .airDrop: ("airdrop", 18, "AirDrop")
        case .charging: ("battery.100percent", 15, "Battery")
        case .focus: ("moon.fill", 19, "Focus")
        case .level: ("speaker.wave.2.fill", 18, "Volume and Brightness")
        case .screenRecording: ("circle.fill", 14, "Screen Recording")
        case .voiceMemo: ("waveform", 19, "Voice Memo")
        case .stopwatch: ("stopwatch", 18, "Stopwatch")
        case .recognition: ("shazam.logo", 19, "Music Recognition")
        // The glyph on the icon the notch shows for a shortcut.
        case .shortcut: ("app.2.stack.3d.fill", 17, "Shortcuts")
        default: ("play.fill", 19, "Now Playing")
        }
    }
}

/// Says where the pointer is on what it's behind, from the top left corner, and nil once it's off it. It looks for
/// itself: the card's window lets go of the pointer wherever there's no card, and macOS then leaves out some of the ways
/// off it and back on (the user, 2026-12-27: "they should register but they dont").
private struct PointerPlace: NSViewRepresentable {
    let moved: (CGPoint?) -> Void

    func makeNSView(context: Context) -> PointerPlaceView { PointerPlaceView() }
    func updateNSView(_ view: PointerPlaceView, context: Context) { view.moved = moved }
}

final class PointerPlaceView: NSView {
    var moved: (CGPoint?) -> Void = { _ in }
    /// Where it is on the screen. A test has one of its own.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var looks: Task<Void, Never>?
    private var last: CGPoint?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        looks?.cancel()
        guard window != nil else { return }
        looks = Task { [weak self] in
            while !Task.isCancelled {
                self?.look()
                try? await Task.sleep(for: .seconds(1.0 / 60))
            }
        }
    }

    private func look() {
        guard let window else { return }
        let point = convert(window.convertPoint(fromScreen: pointer()), from: nil), now = bounds.contains(point) ? point : nil
        guard now != last else { return }
        last = now
        moved(now)
    }
}

/// The photo to drag up: a file like any other, but only the notch takes it.
struct TourPhoto: View {
    let file: URL
    /// The drag moved: other apps' are heard of by themselves, Glance's own aren't.
    let moved: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let picture = NSImage(contentsOf: file)
        let shape = picture.map { $0.size.height / max($0.size.width, 1) } ?? 0.62
        TourHandle(file: file, picture: picture, moved: moved)
            .frame(width: TourPicture.size.width, height: min(TourPicture.size.width * shape, TourPicture.size.height))
            .phaseAnimator([4.0, -4.0]) { view, lift in
                view.offset(y: reduceMotion ? 0 : lift)
            } animation: { _ in
                .easeInOut(duration: 1.1)
            }
            .frame(width: TourPicture.size.width, height: TourPicture.size.height)
            .pointerStyle(.grabIdle)
            .accessibilityElement()
            .accessibilityLabel(Text("Photo"))
    }
}

/// A picture to drag up into the notch, and the file it stands for.
struct TourHandle: NSViewRepresentable {
    let file: URL
    let picture: NSImage?
    var isIcon = false
    /// Gone from its place without a drag.
    var isLifted = false
    let moved: () -> Void

    func makeNSView(context: Context) -> TourPhotoView { TourPhotoView(file: file, picture: picture, isIcon: isIcon, moved: moved) }
    func updateNSView(_ view: TourPhotoView, context: Context) {
        if isLifted { view.alphaValue = TourPhotoView.lifted }
    }
}

final class TourPhotoView: NSView, NSDraggingSource {
    private let file: URL
    private let picture: NSImage?
    /// The room around an app's icon in its picture, on each side, by the icon's own size.
    private let around: CGFloat
    private let moved: () -> Void
    private var downAt: NSPoint?
    /// From the pointer to its middle while it's dragged, in its window's points.
    private(set) var grip = CGSize.zero

    init(file: URL, picture: NSImage?, isIcon: Bool = false, moved: @escaping () -> Void) {
        self.file = file
        self.picture = picture
        self.moved = moved
        around = isIcon ? TourIcon.around / (1024 - TourIcon.around * 2) : 0
        super.init(frame: .zero)
        wantsLayer = true
        // Of an icon's pictures, the one with enough for a Retina display.
        var whole = CGRect(origin: .zero, size: CGSize(width: 512, height: 512))
        layer?.contents = isIcon ? picture?.cgImage(forProposedRect: &whole, context: nil, hints: nil) : picture
        let seen = 1 / (1 + around * 2)
        layer?.contentsRect = CGRect(x: (1 - seen) / 2, y: (1 - seen) / 2, width: seen, height: seen)
        layer?.contentsGravity = .resizeAspectFill
        layer?.minificationFilter = .trilinear
        layer?.cornerRadius = isIcon ? 0 : 5 * TourPicture.scale
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { downAt = event.locationInWindow }
    override func mouseUp(with event: NSEvent) { downAt = nil }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downAt, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
        downAt = nil
        let middle = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil)
        grip = CGSize(width: middle.x - event.locationInWindow.x, height: middle.y - event.locationInWindow.y)
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(bounds.insetBy(dx: -bounds.width * around, dy: -bounds.height * around), contents: picture)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        alphaValue = Self.lifted
    }

    /// What's left in its place while it's dragged.
    static let lifted: CGFloat = 0.3

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) { moved() }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        moved()
        // Taken, a check comes in its place; let go anywhere else, it has slid back.
        guard operation.isEmpty else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.3))
            alphaValue = 1
        }
    }
}

/// Done: a check that draws itself on where the picture was.
struct TourCheck: View {
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 46 * TourPicture.scale))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, .blue)
            .symbolEffect(.drawOn, isActive: !drawn && !reduceMotion)
            .frame(width: TourPicture.size.width, height: TourPicture.size.height)
            .onAppear { drawn = true }
            .accessibilityLabel(Text("Done"))
    }
}
