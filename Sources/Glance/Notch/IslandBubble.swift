//
//  IslandBubble.swift
//  Glance
//
//  Created by Gaty on 23/10/2026.
//

import AppKit
import SwiftUI

/// The second activity, detached, as the Dynamic Island's minimal presentation shows one beside
/// another: only ever off the notch's trailing end, the first staying attached at its leading end.
/// By the Mac's island's measures, for its height: a circle as wide as the island is tall, level
/// with it, 0.217 of that off its end, a timer's ring, the stopwatch's symbol or AirDrop's ring in
/// it as beside the camera, or a call's time. It leaves the notch's end as a drop of water does: the
/// end draws back from it on a neck that thins until it parts, and it runs back into the end as it
/// goes. Opened from the notch, the notch's end takes it in at once and grows from there; opened
/// from the bubble, it runs into the notch, which folds to the housing first. The pointer resting on
/// it swells its outline and leans it toward the pointer, and what's in it holds still, as on the notch.
/// With Reduce Motion on, it fades in and out where it rests. VoiceOver names it, and opens it as a
/// click does.
struct IslandBubble: View {
    /// Out of the notch; in it, it's hidden in its end.
    let shown: Bool
    /// The timer or stopwatch it shows, and the timer's name, as VoiceOver says it.
    let clock: ClockShown?
    /// Or AirDrop, by its ring.
    var airdrop: AirDropShown? = nil
    var alarm: AlarmShown? = nil
    var recognition: MusicRecognitionActivity.State? = nil
    var shortcut: ShortcutShown? = nil
    /// Or a recording: the screen's dot, or Voice Memos' waveform.
    var recording: Recording? = nil
    /// Or a call, by its time.
    var call: CallShown? = nil
    /// Or music, by its cover in a circle, or a note without one.
    var music = false
    var artwork: NSImage? = nil
    /// The music's paused: its cover dims, as beside the camera.
    var paused = false
    let name: String
    /// Opens it, as a click on it does.
    let open: () -> Void
    let restingHeight: CGFloat
    /// As wide as the notch is tall, a circle, or wider, a pill, as what it shows needs (see
    /// `NotchModel.bubbleWidth(for:)`).
    var width: CGFloat? = nil
    /// How far from the notch's middle its trailing end is, which the bubble sits off.
    let notchEnd: CGFloat
    /// How much further out than its gap it rests: beside an open view, clear of the flare its top
    /// corner reaches out to the screen's edge with, coming out of the view's body under it (see
    /// `clearance`).
    var travel: CGFloat = 0
    /// The notch is open over it: nothing of the bubble shows over its glass.
    let hidden: Bool
    /// How far its outline reaches past its circle under the pointer (see `IslandSwell`).
    var swell = IslandSwell.zero
    /// How far the notch's own swell pushes it along.
    var push: CGFloat = 0
    var toolMotion = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandExpansionMotion) private var expansionMotion
    @Environment(\.displayScale) private var displayScale
    /// What it showed, kept on as it runs back into the notch, so it fades as it goes rather than
    /// vanishing.
    @State private var kept: ClockShown?
    @State private var keptAirDrop: AirDropShown?
    @State private var keptAlarm: AlarmShown?
    @State private var keptRecognition: MusicRecognitionActivity.State?
    @State private var keptShortcut: ShortcutShown?
    @State private var keptRecording: Recording?
    @State private var keptCall: CallShown?
    @State private var keptMusic = false
    @State private var keptArtwork: NSImage?
    /// Counted, so what's kept goes only if nothing has come since.
    @State private var changes = (clock: 0, airdrop: 0, music: 0, recording: 0, call: 0, recognition: 0, alarm: 0, shortcut: 0)

    /// Off the notch's end, by its height: 7.5 points off a 34.5 point island.
    static let gap: CGFloat = 0.217

    /// How far past the notch's straight side the bubble's near end rests, for a top corner that
    /// flares out this far at the screen's edge: `gap` from the notch's outline level with the
    /// bubble's middle, as off the closed notch's end, and never nearer than half that to the flare
    /// above, whose tip reaches furthest out along the screen's edge. Measured from that tip, it sat
    /// about 12 points further off an open view (the user, 2026-11-29: "the trailing looks too far").
    static func clearance(flare: CGFloat, height h: CGFloat) -> CGFloat {
        let r = h / 2, wanted = h * gap, f = max(flare, 0)
        // The flare as a quarter circle from its tip at the screen's edge down to the straight side.
        let arc = (0...48).map { step -> CGPoint in
            let angle = CGFloat(step) / 48 * .pi / 2
            return CGPoint(x: f - f * sin(angle), y: f - f * cos(angle))
        }
        // Where the outline is, level with the bubble's middle.
        let middle = r < f ? f - (f * f - (f - r) * (f - r)).squareRoot() : 0
        func nearest(_ end: CGFloat) -> CGFloat {
            let center = CGPoint(x: end + r, y: r)
            let side = hypot(center.x, max(f - center.y, 0))
            let curve = arc.map { hypot(center.x - $0.x, center.y - $0.y) }.min() ?? side
            return min(side, curve) - r
        }
        var (low, high) = (CGFloat(0), f + wanted + h)
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if nearest(mid) < wanted / 2 { low = mid } else { high = mid }
        }
        return max(middle + wanted, high)
    }
    /// How long it keeps what it showed as it runs back into the notch, at the notch's pace.
    private static var keeping: Duration { SystemActivityView.folding * (1 / max(NotchMotion.pace, 0.01)) }

    /// On the same expansion or collapse motion as the notch's end, so the two part evenly.
    private var motion: Animation { toolMotion ? (shown ? ToolMotion.bubble : ToolMotion.close) : (shown ? expansionMotion : IslandMotion.fold) }

    var body: some View {
        let h = restingHeight
        let w = max(width ?? h, h)
        // With Reduce Motion on, it stays where it rests, and only fades.
        let out: CGFloat = shown || reduceMotion ? 1 : 0
        let (shows, says) = (contents(h), spoken)
        // From inside the notch's end, all of it, to its gap off the end.
        SteppedBubble(out: out, span: w + h * Self.gap + travel, width: w) { out, span, w in
            ZStack(alignment: .leading) {
                if !reduceMotion {
                    BubbleBlend(out: out, span: span / h, width: w / h)
                        .offset(x: push)
                        .animation(NotchMotion.hover, value: push)
                }
                Capsule().fill(.black)
                    // Its outline swollen and leaning toward the pointer; its top, the screen's edge,
                    // stays put.
                    .background(alignment: .top) {
                        BubbleShape(pill: w > h).fill(.black)
                            .frame(width: w + swell.across, height: h + swell.bottom)
                            .offset(x: (swell.trailing - swell.leading) / 2)
                            .animation(NotchMotion.hover, value: swell)
                    }
                    // And pushed along by the notch's. What it shows holds still, as on the notch.
                    .offset(x: push)
                    .animation(NotchMotion.hover, value: push)
                    // Over it rather than beside it, so what it shows, kept as it runs back, never makes it wider.
                    .overlay { shows }
                    .frame(width: w, height: h)
                    .overlay { says }
                    .animation(.easeInOut(duration: 0.25)) { $0.opacity(reduceMotion && !shown ? 0 : 1) }
                    .offset(x: span * out)
            }
            // From inside the notch's end, where it comes out of, to where it rests.
            .frame(width: w + span, height: h, alignment: .leading)
            .offset(x: (span - w) / 2)
        }
        .animation(motion, value: out)
        // Stepped as the notch's own frame is, so the two keep one clock even when a frame comes late.
        .modifier(SteppedOffset(x: notchEnd))
        // Solid until the opening notch has covered it, or it's run all the way into the notch's end,
        // and back before the closing notch uncovers it, as anything fading here would show as a pale
        // circle beside the notch.
        .animation((hidden ? Animation.linear(duration: 0.01).delay(0.2) : .linear(duration: 0.01)).paced) {
            $0.opacity(hidden ? 0 : 1)
        }
        // With nothing to show or running back, it isn't there at all, to show past the notch's end.
        .animation(.linear(duration: 0.01)) {
            $0.opacity(
                shown || kept != nil || keptAirDrop != nil || keptRecording != nil || keptCall != nil || keptAlarm != nil || keptRecognition != nil
                    || keptShortcut != nil || keptMusic
                    ? 1 : 0)
        }
        .allowsHitTesting(false)
        .onChange(of: clock, initial: true) { _, new in
            changes.clock += 1
            if let new { return kept = new }
            let change = changes.clock
            Task { @MainActor in
                try? await Task.sleep(for: Self.keeping)
                if changes.clock == change { kept = nil }
            }
        }
        .onChange(of: music, initial: true) { _, new in
            changes.music += 1
            if new {
                keptMusic = true
                keptArtwork = artwork
                return
            }
            let change = changes.music
            Task { @MainActor in
                try? await Task.sleep(for: Self.keeping)
                if changes.music == change {
                    keptMusic = false
                    keptArtwork = nil
                }
            }
        }
        .onChange(of: artwork.map(ObjectIdentifier.init), initial: true) { _, _ in
            // A track without a cover uses the note. Keep an old cover only while music is
            // leaving the bubble, so the outgoing image survives its fold back into the notch.
            if music { keptArtwork = artwork }
        }
        .onChange(of: airdrop, initial: true) { _, new in
            changes.airdrop += 1
            if let new { return keptAirDrop = new }
            let change = changes.airdrop
            Task { @MainActor in
                try? await Task.sleep(for: Self.keeping)
                if changes.airdrop == change { keptAirDrop = nil }
            }
        }
        .onChange(of: recording, initial: true) { _, new in
            changes.recording += 1
            if let new { return keptRecording = new }
            let change = changes.recording
            Task { @MainActor in
                try? await Task.sleep(for: Self.keeping)
                if changes.recording == change { keptRecording = nil }
            }
        }
        .onChange(of: call, initial: true) { _, new in
            changes.call += 1
            if let new { return keptCall = new }
            let change = changes.call
            Task { @MainActor in
                try? await Task.sleep(for: Self.keeping)
                if changes.call == change { keptCall = nil }
            }
        }
        .onChange(of: alarm, initial: true) { _, new in
            changes.alarm += 1
            if let new { return keptAlarm = new }
            let change = changes.alarm
            Task { @MainActor in
                try? await Task.sleep(for: Self.keeping)
                if changes.alarm == change { keptAlarm = nil }
            }
        }
        .onChange(of: shortcut, initial: true) { _, new in
            changes.shortcut += 1
            if let new { return keptShortcut = new }
            let change = changes.shortcut
            Task { @MainActor in
                try? await Task.sleep(for: Self.keeping)
                if changes.shortcut == change { keptShortcut = nil }
            }
        }
        .onChange(of: recognition, initial: true) { _, new in
            changes.recognition += 1
            if let new { return keptRecognition = new }
            let change = changes.recognition
            Task { @MainActor in
                try? await Task.sleep(for: Self.keeping)
                if changes.recognition == change { keptRecognition = nil }
            }
        }
    }

    /// What it shows, only once it's all but out.
    private func contents(_ h: CGFloat) -> some View {
        ZStack {
            switch kept {
            case .timer(let timer): TimerRing(state: timer, height: h)
            case .stopwatch(let watch): StopwatchMark(watch: watch, height: h)
            case nil:
                if keptMusic {
                    // As the cover beside the camera: its size, its corners, dimmed while paused.
                    let side = LiveActivityView.coverSide(h)
                    // A new song's cover comes in as the last one goes, as beside the camera,
                    // rather than taking its place in one frame.
                    ZStack {
                        if let keptArtwork {
                            Image(nsImage: SmallCover.image(keptArtwork, side: side, scale: displayScale))
                                .resizable().interpolation(.high).antialiased(true).aspectRatio(contentMode: .fill)
                                .id(ObjectIdentifier(keptArtwork))
                                .transition(IslandMotion.fade)
                        } else {
                            Image(systemName: "music.note")
                                .font(.system(size: side * 0.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(.white.opacity(0.12))
                                .transition(IslandMotion.fade)
                        }
                    }
                    .animation(IslandMotion.open, value: keptArtwork.map(ObjectIdentifier.init))
                    .frame(width: side, height: side)
                    .overlay(Color.black.opacity(paused ? 1 - PausedLook.kept : 0))
                    .animation(.easeInOut(duration: 0.3), value: paused)
                    .clipShape(RoundedRectangle(cornerRadius: side * ArtworkShape.restingRadius, style: .continuous))
                } else if let keptCall {
                    CallBubbleMark(call: keptCall, restingHeight: h)
                } else if let keptRecording {
                    RecordingBubbleGlyph(recording: keptRecording, restingHeight: h)
                } else if let keptAirDrop {
                    AirDropRing(fraction: keptAirDrop.fraction, diameter: h * AirDropLayout.ring, line: h * AirDropLayout.ringLine)
                } else if let keptAlarm {
                    AlarmCompactView(shown: keptAlarm, minimal: true, restingHeight: h)
                } else if let keptShortcut {
                    ShortcutRunGlyph(run: keptShortcut.run, look: keptShortcut.shownLook, restingHeight: h)
                } else if let keptRecognition {
                    MusicRecognitionCompactView(state: keptRecognition, minimal: true, restingHeight: h)
                }
            }
        }
        .modifier(BubbleGlyph(out: shown || reduceMotion ? 1 : 0))
        .animation(Animation.easeOut(duration: 0.1).paced) { $0.opacity(hidden ? 0 : 1) }
    }

    /// The same in words, and a click's opening.
    @ViewBuilder private var spoken: some View {
        if shown, !hidden, let clock {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(SystemActivityView.spoken(clock, name: name, at: context.date))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, open)
            }
        } else if shown, !hidden, let recording {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(recording.spoken(at: context.date))
                    .modifier(RecordingOpenAction(recording: recording, open: open))
            }
        } else if shown, !hidden, let call {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(call.rings ? String(localized: "\(call.name), incoming call") : String(localized: "\(call.name), on a call"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
        } else if shown, !hidden, let airdrop {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(ExpandedAirDropView.spoken(airdrop))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
        } else if shown, !hidden, let alarm {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(alarm.spoken)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
        } else if shown, !hidden, let shortcut {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(shortcut.spoken)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
        } else if shown, !hidden, let recognition {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(String(localized: "Music recognition, \(recognition.title)"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
        } else if shown, !hidden, music {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(name)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
        }
    }
}

/// What the bubble shows, once it's all but out: no sooner, as anything in it would show as a tint on
/// the black while it's still one with the notch.
private struct BubbleGlyph: ViewModifier, Animatable {
    var out: CGFloat

    var animatableData: CGFloat {
        get { out }
        set { out = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(min(max((out - 0.8) / 0.2, 0), 1))
    }
}

/// The bubble's outline: a pill, or an ellipse, a circle swollen. One shape for both, as two crossed
/// over as the notch closed, and the one going faded out 60 points further along (the user, 2026-12-23:
/// "the trailing fades outward").
private struct BubbleShape: Shape {
    let pill: Bool

    func path(in rect: CGRect) -> Path {
        pill ? Capsule().path(in: rect) : Ellipse().path(in: rect)
    }
}

/// How far out the bubble is, how far out it rests and how wide it is, all of it laid out afresh at
/// every step of the way: its neck, its outline and what it shows are then always in one place. Each
/// moving there by itself, the pill was still 13 points past the notch's end as it closed beside the
/// player, and gone in the next frame; as it opened, the neck showed 5 points past the notch's side and
/// the phone left of its pill (2026-12-23).
private struct SteppedBubble<Content: View>: View, Animatable {
    var out: CGFloat
    var span: CGFloat
    var width: CGFloat
    @ViewBuilder let content: (_ out: CGFloat, _ span: CGFloat, _ width: CGFloat) -> Content

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(out, AnimatablePair(span, width)) }
        set { (out, span, width) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    var body: some View { content(out, span, width) }
}

/// Moved by an offset laid out afresh at every step as it animates, as the notch's frame is, rather
/// than one only its picture follows: a late frame delays both alike, and the bubble stays on the
/// notch's end.
private struct SteppedOffset: ViewModifier, Animatable {
    var x: CGFloat

    var animatableData: CGFloat {
        get { x }
        set { x = newValue }
    }

    func body(content: Content) -> some View {
        content.offset(x: x)
    }
}

/// The notch's end and the bubble running together as two drops do: two circles, one in the notch's
/// end, blurred and cut back to a hard edge, so that where they're near, their blurs add up past the
/// cut into a neck that thins and parts, as nothing drawn by hand does.
struct BubbleBlend: View {
    /// 0 with the bubble in the notch's end, 1 where it rests.
    var out: CGFloat
    /// How far it rests from the circle in the notch's end, by the height.
    var span: CGFloat = 1 + IslandBubble.gap
    /// How wide each is, by the height: 1, circles; wider, pills.
    var width: CGFloat = 1

    /// How much it's blurred, by the height: enough for them to part just before the bubble rests.
    static let blur: CGFloat = 0.11
    /// Room around them for the blur.
    private static let margin: CGFloat = 12
    /// Far enough out that the neck has parted, and the bubble is a circle.
    static let apart: CGFloat = 0.9

    var body: some View {
        Canvas { context, size in
            let h = size.height - Self.margin * 2
            context.addFilter(.alphaThreshold(min: 0.5, color: .black))
            context.addFilter(.blur(radius: h * Self.blur))
            context.drawLayer { layer in
                let bubble = h * span * out
                // One shape, so that where they overlap, in the notch's end, they don't add up past its edge.
                var circles = Path()
                for x in [0, bubble] {
                    let rect = CGRect(x: Self.margin + x, y: Self.margin, width: h * width, height: h)
                    if width > 1 {
                        circles.addRoundedRect(in: rect, cornerSize: CGSize(width: h / 2, height: h / 2))
                    } else {
                        circles.addEllipse(in: rect)
                    }
                }
                layer.fill(circles, with: .color(.black))
                // In the notch's end, the bubble's top is the notch's: square up to the screen's edge, as
                // the notch's other end is, rounding into a circle only as it leaves.
                let near = 1 - min(out / Self.apart, 1)
                if near > 0 {
                    layer.drawLayer { top in
                        top.clip(to: circles, options: .inverse)
                        top.fill(Path(CGRect(x: Self.margin + bubble, y: 0, width: h * width, height: Self.margin + h / 2)), with: .color(.black.opacity(near)))
                    }
                }
            }
        }
        .padding(-Self.margin)
    }
}
