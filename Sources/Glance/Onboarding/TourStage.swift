//
//  TourStage.swift
//  Glance
//
//  Created by Gaty on 31/12/2026.
//

import SwiftUI

/// What a step's picture shows at one moment: a screen with the notch at its top, and under that whatever hand has it do
/// something. Each measure goes from 0 to 1, but where it says otherwise.
struct TourScene: Equatable {
    /// The notch, from closed to open, and once it's closed for good, an open one coming in its place.
    var open = 0.0, anew = 0.0
    /// From the player to the tray beside it.
    var page = 0.0
    /// Songs gone by, and how far this one has got.
    var skips = 0, played = 0.0
    /// The notch wider for a song's words, and how many lines of them have gone up.
    var words = 0.0, sung = 0.0
    /// The Mac's battery, and Low Power Mode.
    var charge = 0.0, on = 0.0
    /// The screenshot, in from the screen's side, and then up into the tray.
    var taken = 0.0, kept = 0.0

    /// The pointer: whether it's there, where its tip is, in Trackpad settings' own points, and its click, spreading.
    var pointer = 0.0, tip = CGPoint.zero, pressed = 0.0, ring = 0.0
    /// Fingers on the trackpad, and which way they go.
    var hand = TrackpadHand(), way = CGSize.zero
    /// The keys, left to right, and whether they're there.
    var keys: [Key] = [], keyboard = 0.0

    struct Key: Equatable {
        var label: String, down: Double
        /// What it turns into for the way back.
        var next: String?, turned = 0.0
    }
}

/// A moment of an act, in seconds from its start, and how far what began before then has got.
struct TourMoment {
    let now: Double

    /// Between two moments, gently at both ends.
    func glide(_ from: Double, _ to: Double) -> Double { TourFlight.ease(from, to, now) }
    /// Coming at one moment, and gone by another.
    func shown(from: Double = 0, to: Double) -> Double { glide(from, from + 0.25) - glide(to - 0.25, to) }
    /// Down at a moment, and up again.
    func pressed(_ at: Double) -> Double { glide(at - 0.09, at) - glide(at + 0.04, at + 0.2) }
    /// As the notch opens, from a moment on, and as it closes, with no bounce.
    func opens(_ at: Double) -> Double { spring(at, NotchMotion.damping) }
    func closes(_ at: Double) -> Double { spring(at, 1) }

    private func spring(_ at: Double, _ damping: Double) -> Double {
        now <= at ? 0 : Spring(response: NotchMotion.response, dampingRatio: damping).value(target: 1.0, time: now - at)
    }

    /// Fingers that are over the trackpad come down on it, go across it and lift again, but for whether they're there.
    func swipe(_ from: Double) -> TrackpadHand {
        TrackpadHand(
            down: glide(from, from + 0.13) - glide(from + 1.1, from + 1.23), gone: glide(from + 0.25, from + 0.95),
            trail: glide(from + 0.25, from + 0.5) - glide(from + 0.8, from + 1.1))
    }
}

/// One thing a step's picture shows, with the hand that does it. That's out of sight as it begins and ends, and the notch
/// is as every other act of the step leaves it.
@MainActor
struct TourAct {
    /// In seconds.
    let lasts: Double
    /// When one look at it says it all, for Reduce Motion.
    let still: Double
    /// When a song goes by.
    var skips: Double?
    let scene: (TourMoment) -> TourScene

    static func all(for step: TourStep, ways: [TourWay]) -> [TourAct] {
        switch step {
        case .lyrics: [lyrics]
        case .screenshots: [screenshot]
        case .battery: [battery]
        case .open, .songs, .close, .pages, .sound, .players, .drop, .activities, .ready:
            ways.map { way in
                switch way {
                case .pointer: opening(clicks: Opening.current.onClick, alone: ways.count == 1)
                case .buttons: skipping
                case .outside: leaving
                case .swipe(let gesture, let held): swiping(gesture, held: held)
                case .keys(let keys, let back): typing(keys, back: back, closes: step == .close)
                }
            }
        }
    }

    /// Where the pointer rests, in Trackpad settings' own points as every place here is.
    private static let rest = CGPoint(x: 77, y: 50)

    private static func between(_ from: CGPoint, _ to: CGPoint, _ gone: Double) -> CGPoint {
        CGPoint(x: from.x + (to.x - from.x) * gone, y: from.y + (to.y - from.y) * gone)
    }

    /// The pointer goes up to the notch and clicks it, comes off it again and clicks the empty screen; or only comes onto
    /// it, and that closes as it leaves. It's there all along (the user, 2026-12-24: "the cursor in the animation fades
    /// when hovering the notch").
    private static func opening(clicks: Bool, alone: Bool) -> TourAct {
        let lasts = clicks ? 4.4 : 4.1
        return TourAct(lasts: lasts, still: 2.4) { at in
            TourScene(
                open: at.opens(clicks ? 1.46 : 1.32) - at.closes(clicks ? 3.76 : 3.25), pointer: alone ? 1 : at.shown(to: lasts),
                // Where it stays, it's clear of the title.
                tip: between(rest, CGPoint(x: 60.5, y: 6), at.glide(0.45, 1.2) - at.glide(2.75, 3.45)),
                pressed: clicks ? at.pressed(1.42) + at.pressed(3.7) : 0)
        }
    }

    /// Fingers across the trackpad: for the next song, for the notch to close, or to the tray and back.
    private static func swiping(_ gesture: NotchGesture, held: Bool) -> TourAct {
        let way = gesture.way
        switch gesture {
        case .songs:
            return TourAct(lasts: 2.2, still: 1.4, skips: 1.2) { at in
                var scene = TourScene(open: 1, hand: at.swipe(0.5), way: way)
                scene.hand.seen = at.shown(to: 2.1)
                return scene
            }
        case .close, .putAway:
            return TourAct(lasts: 2.7, still: 1) { at in
                var scene = TourScene(open: 1 - at.closes(1.1), anew: at.glide(2.4, 2.7), hand: at.swipe(0.5), way: way)
                scene.hand.seen = at.shown(to: 2.1)
                return scene
            }
        case .tools:
            return TourAct(lasts: 3.7, still: 1.45) { at in
                let isBack = at.now > 1.95
                var scene = TourScene(
                    open: 1, page: at.glide(0.8, 1.5) - at.glide(2.4, 3.1), hand: at.swipe(isBack ? 2.1 : 0.5),
                    way: isBack ? CGSize(width: -way.width, height: 0) : way)
                scene.hand.seen = at.shown(to: 3.6)
                if held { (scene.keys, scene.keyboard) = ([TourScene.Key(label: "⇧", down: at.glide(0.25, 0.37) - at.glide(3.3, 3.42))], at.shown(to: 3.7)) }
                return scene
            }
        }
    }

    /// The button for the next song clicked.
    private static var skipping: TourAct {
        TourAct(lasts: 2.7, still: 1.15, skips: 1.22) { at in
            // Under the arrows and to their right, so the pointer hides none of them.
            let button = CGPoint(x: 48 + TourPlayer.apart + 5, y: TourPlayer.down + 4)
            return TourScene(
                open: 1, pointer: at.shown(to: 2.7), tip: between(CGPoint(x: 80, y: 55), button, at.glide(0.3, 1) - at.glide(1.75, 2.4)),
                pressed: at.pressed(1.18))
        }
    }

    /// The pointer comes off the open notch and clicks the empty screen.
    private static var leaving: TourAct {
        TourAct(lasts: 2.7, still: 1.1) { at in
            TourScene(
                open: 1 - at.closes(1.36), anew: at.glide(2.4, 2.7), pointer: at.shown(to: 2.4),
                tip: between(CGPoint(x: 55, y: 27), CGPoint(x: 31, y: 52), at.glide(0.35, 1.1)), pressed: at.pressed(1.3),
                ring: min(max((at.now - 1.3) / 0.5, 0), 1))
        }
    }

    /// A shortcut's keys go down one after the other and come up together, and once more for the way back: the notch opens
    /// and closes, or its page turns. `closes`: once is enough.
    private static func typing(_ keys: [String], back: [String]?, closes: Bool) -> TourAct {
        let count = max(keys.count, back?.count ?? 0), first = 0.5, last = first + 0.1 * Double(count - 1)
        let again = last + 1.45, undone = again + 0.06 * Double(count - 1), lasts = closes ? last + 1.5 : undone + 0.8
        return TourAct(lasts: lasts, still: last + 0.3) { at in
            var scene = TourScene(keyboard: at.shown(to: closes ? lasts - 0.3 : lasts))
            scene.keys = (0..<count).map { key in
                let one = first + 0.1 * Double(key), two = again + 0.06 * Double(key)
                return TourScene.Key(
                    label: key < keys.count ? keys[key] : "",
                    down: at.glide(one - 0.08, one) - at.glide(last + 0.3, last + 0.45) + (closes ? 0 : at.glide(two - 0.08, two) - at.glide(undone + 0.25, undone + 0.4)),
                    next: back.map { key < $0.count ? $0[key] : "" }, turned: back == nil ? 0 : at.glide(last + 0.8, last + 1.05))
            }
            if closes {
                (scene.open, scene.anew) = (1 - at.closes(last + 0.03), at.glide(lasts - 0.3, lasts))
            } else if back == nil {
                scene.open = at.opens(last + 0.03) - at.closes(undone + 0.03)
            } else {
                (scene.open, scene.page) = (1, at.closes(last + 0.03) - at.closes(undone + 0.03))
            }
            return scene
        }
    }

    /// The bars are clicked and the notch widens for the song's words, which go up as they're sung; clicked again, it's as
    /// it was.
    private static var lyrics: TourAct {
        TourAct(lasts: 6.8, still: 3) { at in
            let there = at.glide(0.5, 1.2) - at.glide(1.7, 2.35), back = at.glide(4.35, 5) - at.glide(5.5, 6.15)
            return TourScene(
                open: 1, words: at.opens(1.46) - at.closes(5.2), sung: at.glide(2.35, 2.85) + at.glide(3.5, 4), pointer: 1,
                tip: back > 0 ? between(rest, TourLyrics.bars(wide: 1), back) : between(rest, TourLyrics.bars(wide: 0), there),
                pressed: at.pressed(1.42) + at.pressed(5.16))
        }
    }

    /// A screenshot comes into the corner macOS shows it in, and goes up into the tray by itself.
    private static var screenshot: TourAct {
        TourAct(lasts: 3.7, still: 2.5) { at in
            TourScene(open: at.opens(1.4) - at.closes(3), taken: at.glide(0.1, 0.55), kept: at.glide(1.4, 2.1))
        }
    }

    /// The Mac's battery runs down until the notch says it's low, and the one in the notch is clicked. Low Power Mode stays
    /// on till there's enough again, as macOS has it.
    private static var battery: TourAct {
        TourAct(lasts: 7, still: 3.4) { at in
            TourScene(
                open: at.opens(1.5) - at.closes(4.9), charge: 0.8 - 0.66 * (at.glide(0.2, 1.5) - at.glide(5.5, 6.6)), on: at.glide(3, 3.2) - at.glide(6.2, 6.6),
                pointer: 1, tip: between(CGPoint(x: 78, y: 52), TourBattery.tip, at.glide(2.1, 2.8) - at.glide(3.7, 4.35)), pressed: at.pressed(2.98))
        }
    }
}

/// A step's acts one after the other, round after round.
@MainActor
struct TourScript {
    let acts: [TourAct]
    let lasts: Double
    /// When a song goes by in every round.
    private let skips: [Double]

    init(_ acts: [TourAct]) {
        self.acts = acts
        var skips: [Double] = [], begins = 0.0
        for act in acts {
            if let one = act.skips { skips.append(begins + one) }
            begins += act.lasts
        }
        (self.skips, lasts) = (skips, begins)
    }

    /// `time`: since the first of them began.
    func scene(at time: Double) -> TourScene {
        guard lasts > 0 else { return TourScene() }
        let round = (time / lasts).rounded(.down), here = time - round * lasts
        var left = here, act = 0
        while act < acts.count - 1, left >= acts[act].lasts {
            left -= acts[act].lasts
            act += 1
        }
        var scene = acts[act].scene(TourMoment(now: left))
        guard !skips.isEmpty else { return scene }
        let gone = skips.count { $0 <= here }
        scene.skips = Int(round) * skips.count + gone
        scene.played = played(for: here, gone)
        return scene
    }

    /// How far the song has got: from its start again as it's skipped to, and on from there, so no round is seen to end.
    private func played(for here: Double, _ gone: Int) -> Double {
        func skip(_ index: Int) -> Double { index >= 0 ? skips[index] : skips[index + skips.count] - lasts }
        let since = here - skip(gone - 1), before = skips.count > 1 ? skip(gone - 1) - skip(gone - 2) : lasts
        return Self.start + Self.pace * since + Self.pace * before * (1 - TourFlight.ease(0, 0.35, since))
    }

    private static let start = 0.07, pace = 0.1
}

/// The picture of a step that's done at the notch, played as one scene with nothing cut or blinked away: from one of its
/// ways to the next only the hand changes, and every round ends as it began (the user, 2026-12-31: "the animation
/// cycling and looping for all animation in all steps of the onboarding are bad").
struct TourStage: View {
    let step: TourStep
    let script: TourScript
    let song: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var began = Date.now

    /// It's still until the card's words have come in.
    private static let waits = 0.6
    /// The middle of what's under the open notch, where the hand is.
    private static let under: CGFloat = 53.5

    init(_ step: TourStep, ways: [TourWay], song: NowPlaying) {
        (self.step, self.song) = (step, song)
        script = TourScript(TourAct.all(for: step, ways: ways))
    }

    var body: some View {
        Group {
            if reduceMotion { stills } else { TourLoop { draw(script.scene(at: max($0 - Self.waits, 0))) } }
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height, alignment: .top)
        // The screen's edge goes over all of it, and nothing past it.
        .clipShape(TourPicture.shape)
        .overlay { TourPicture.outline }
        // The same whichever way the words read.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    /// Each act where it's plain, one after the other.
    private var stills: some View {
        Beating(every: 3, paused: script.acts.count < 2) { now in
            let shown = Int(max(now.timeIntervalSince(began), 0) / 3 + 0.5) % max(script.acts.count, 1), act = script.acts[shown]
            ZStack { draw(act.scene(TourMoment(now: act.still))).id(shown).transition(.opacity) }
                .animation(.easeInOut(duration: 0.25), value: shown)
        }
    }

    private func draw(_ scene: TourScene) -> some View {
        let scale = TourPicture.scale
        return ZStack(alignment: .topLeading) {
            notch(scene)
            if step == .screenshots { TourKept.shot(scene) }
            fingers(scene)
            keyboard(scene)
            Circle().strokeBorder(.blue, lineWidth: TourPicture.line)
                .frame(width: 22 * scale * scene.ring, height: 22 * scale * scene.ring)
                .opacity(scene.ring > 0 ? 1 - scene.ring : 0)
                .position(x: scene.tip.x * scale, y: scene.tip.y * scale)
            TourPointer(pressed: scene.pressed)
                .offset(x: scene.tip.x * scale, y: scene.tip.y * scale)
                .opacity(scene.pointer)
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height, alignment: .topLeading)
    }

    @ViewBuilder private func notch(_ scene: TourScene) -> some View {
        switch step {
        case .songs: TourPlayer.notch(skips: scene.skips, played: scene.played, pressed: scene.pressed)
        case .pages: TourPages(page: scene.page)
        case .lyrics: TourLyrics(song: song, scene: scene)
        case .screenshots: TourKept.notch(scene)
        case .battery:
            TourBattery.mac(scene).position(x: 48 * TourPicture.scale, y: Self.under * TourPicture.scale)
            TourBattery.notch(scene)
        case .open, .close, .sound, .players, .drop, .activities, .ready:
            // Closed for good, it never springs open again in sight (the user, 2026-12-25): another comes in its place.
            TourPlaying.notch(open: scene.open).opacity(1 - min(scene.anew * 2, 1))
            if scene.anew > 0 { TourPlaying.notch(open: 1).opacity(scene.anew) }
        }
    }

    private func fingers(_ scene: TourScene) -> some View {
        let scale = TourPicture.scale, isHeld = !scene.keys.isEmpty, count = step == .pages && !isHeld ? 3 : 2, goesAcross = scene.way.width != 0
        // Sideways, they're drawn above the middle of a trackpad.
        let up: CGFloat = !goesAcross ? -1 : count == 3 ? 8.8 : 12.1
        return TrackpadFingers(count: count, way: scene.way, hand: scene.hand, goes: !goesAcross ? 18 : isHeld ? 24 : nil)
            // Beside the key they're held with.
            .position(x: (isHeld ? 62 : 48) * scale, y: (Self.under + up) * scale)
    }

    private func keyboard(_ scene: TourScene) -> some View {
        let scale = TourPicture.scale, side = 21 * scale, between = 4 * scale
        let width = CGFloat(scene.keys.count) * (side + between) - between, fits = min(84 * scale / max(width, 1), 1)
        // By itself, it's the one held down while fingers go across.
        let isHeld = scene.keys.count == 1 && scene.way != .zero
        return HStack(spacing: between) {
            ForEach(scene.keys.indices, id: \.self) { TourKeycap(key: scene.keys[$0], side: side) }
        }
        .scaleEffect(fits)
        .position(x: (isHeld ? 20 : 48) * scale, y: Self.under * scale)
        .opacity(scene.keyboard)
    }
}

/// A key, blue as it's down.
private struct TourKeycap: View {
    let key: TourScene.Key
    let side: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side / 4, style: .continuous), hasNext = key.next != nil && key.next != key.label
        shape.fill(.blue).opacity(key.down)
            .overlay { shape.strokeBorder(.white, lineWidth: TourPicture.line).opacity(1 - key.down) }
            .overlay {
                ZStack {
                    Text(verbatim: key.label).opacity(hasNext ? 1 - key.turned : 1)
                    if hasNext, let next = key.next { Text(verbatim: next).opacity(key.turned) }
                }
                .font(.system(size: side * 0.48, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize()
            }
            .frame(width: side, height: side)
            .scaleEffect(1 - 0.07 * key.down)
            // One the other shortcut hasn't got.
            .opacity(key.label.isEmpty ? key.turned : key.next?.isEmpty == true ? 1 - key.turned : 1)
    }
}

/// The open notch's two pages, the photo on the second: they go by as the fingers have them.
private struct TourPages: View {
    let page: Double

    var body: some View {
        let scale = TourPicture.scale, wide = 60 * scale, corner = 9 * scale, side = NotchController.readsRightToLeft ? -1.0 : 1.0
        TourPicture.notch(open: 1, height: 36) {
            ZStack(alignment: .top) {
                TourPlaying().offset(x: -wide * page * side)
                TourKept.file
                    .frame(height: 36 * scale)
                    .offset(x: wide * (1 - page) * side)
            }
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .center)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous).inset(by: TourPicture.line))
        }
    }
}

/// What's in the tray: a picture.
@MainActor private enum TourKept {
    static var file: some View {
        let scale = TourPicture.scale
        return RoundedRectangle(cornerRadius: 3 * scale, style: .continuous).fill(.blue).frame(width: 22 * scale, height: 15 * scale)
    }

    static func notch(_ scene: TourScene) -> some View { TourPicture.notch(open: scene.open, height: 26) { EmptyView() } }

    /// In the corner, on its way, and there, where it goes with the tray as that closes.
    static func shot(_ scene: TourScene) -> some View {
        let scale = TourPicture.scale, isKept = scene.kept >= 1, open = isKept ? scene.open : 1
        let corner = CGPoint(x: 96 - 18 + 32 * (1 - scene.taken), y: 73 - 14.5), tray = CGPoint(x: 48, y: 13 * open)
        return
            file
            .scaleEffect(0.5 + 0.5 * open)
            .position(x: (corner.x + (tray.x - corner.x) * scene.kept) * scale, y: (corner.y + (tray.y - corner.y) * scene.kept) * scale)
            .opacity(isKept ? TourFlight.ease(0.45, 0.95, open) : 1)
    }
}

/// The open notch with only a cover, the bars and how far the song's got. The bars are clicked, and the notch widens for
/// the song's words, which come in beside them and go up a line as they're sung (the user, 2026-12-24: "keep just the
/// cover and the lyrics and waveform", "and the playback bar").
private struct TourLyrics: View {
    let song: NowPlaying
    let scene: TourScene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // In Trackpad settings' own points. The player makes room for the words.
    private static let around: CGFloat = 8
    private static let player = CGSize(width: 44, height: 20.5)
    private static let narrowed: CGFloat = 31
    /// The cover's side, and the bars', as on the notch itself.
    private static let side: CGFloat = 13
    private static let thin: CGFloat = 2.5
    /// From the player to the words, as much black as there is around them, inside the outline (the user, 2026-12-24);
    /// how wide each line of them is, and from one to the next.
    private static let between = around - TourPicture.line / TourPicture.scale
    private static let lines: [CGFloat] = [20, 14, 18, 12, 16]
    private static let step: CGFloat = 7.4

    /// Where the pointer clicks the bars, clear of their middle, with the notch this far on its way to its widest.
    static func bars(wide: Double) -> CGPoint {
        let middle = 48 - width(wide) / 2 + around + playerWidth(wide) - side / 2
        return CGPoint(x: middle + 2.5, y: around + side / 2 + 3)
    }

    private static func playerWidth(_ wide: Double) -> CGFloat { player.width + (narrowed - player.width) * wide }
    private static func width(_ wide: Double) -> CGFloat { around * 2 + playerWidth(wide) + (between + lines[0]) * wide }

    var body: some View {
        let scale = TourPicture.scale, corner = 9 * scale
        TourPicture.notch(open: 1, height: 36, width: Self.width(scene.words)) {
            ZStack(alignment: .topLeading) {
                player
                words
            }
            .padding([.leading, .top], Self.around * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // The words are there as the notch gets to them.
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous).inset(by: TourPicture.line))
        }
    }

    /// The bars end where how far it's got does.
    private var player: some View {
        let scale = TourPicture.scale
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 3 * scale, style: .continuous).fill(.white).frame(width: Self.side * scale, height: Self.side * scale)
                Spacer(minLength: 0)
                Beating(every: 1.0 / WaveformGlyph.demoRate, paused: reduceMotion) { now in
                    TourWaveform(levels: reduceMotion ? WaveformGlyph.motionless : TourSound.levels(of: song, at: now), side: Self.side * scale)
                        .animation(WaveformGlyph.readingCurve, value: now)
                }
                .geometryGroup()
                .scaleEffect(1 - 0.14 * scene.pressed)
            }
            Spacer(minLength: 0)
            Capsule().fill(TourPicture.gray).frame(height: Self.thin * scale)
        }
        .frame(width: Self.playerWidth(scene.words) * scale, height: Self.player.height * scale)
    }

    /// Three lines, level with the player's middle, the second being sung: as they go up, the first goes, the third
    /// is sung and another comes in under it.
    private var words: some View {
        let scale = TourPicture.scale
        return ForEach(Self.lines.indices, id: \.self) { line in
            let place = Double(line) - scene.sung, lit = max(1 - abs(place - 1), 0)
            let there = place < 0 ? max(1 + place * 2, 0) : min(max(1 - (place - 2) * 1.5, 0), 1)
            // One after another, from the side the notch widens to.
            let wait = 0.08 * min(max(place, 0), 2), shown = TourFlight.ease(0.42 + wait, 0.84 + wait, scene.words)
            ZStack {
                Capsule().fill(TourPicture.gray.opacity(1 - lit))
                Capsule().fill(.white.opacity(lit))
            }
            .frame(width: Self.lines[line] * scale, height: Self.thin * scale)
            .offset(
                x: (Self.narrowed + Self.between + 6 * (1 - shown)) * scale,
                y: ((Self.player.height - Self.thin) / 2 + Self.step * (place - 1)) * scale
            )
            .opacity(there * shown)
        }
    }
}
