//
//  IslandControls.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI

/// A borderless symbol button. Every one has the same contact area.
struct IslandButton: View {
    /// Its symbol, how far a variable one is drawn, and whether it's struck through: the slash draws
    /// across, and back, as it changes.
    let look: ControlLook
    let size: CGFloat
    /// Counts saves: each new value plays the save effect once.
    var burst = 0
    /// Only the side currently assigned Favorite plays the shared save count.
    var burstEnabled = true
    var burstColor: Color = .white
    /// What VoiceOver and Voice Control call it, and its state, when the symbol's own name isn't
    /// what it does.
    var label: String? = nil
    var value: String? = nil
    /// As every other button in the player, Sound's included, it acts as the click comes up.
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let glyph = size, glowColor = burstColor
        let drawBurst = burstEnabled, scaleBurst = burstEnabled && !reduceMotion
        Button {
            action()
        } label: {
            ControlGlyph(look: look, size: size)
                .foregroundStyle(.white)
                // Saving: the star swells once, slowly and smoothly, with a soft glow in the accent
                // color behind it, then settles back with no overshoot. With Reduce Motion on, only
                // the glow.
                .keyframeAnimator(initialValue: SaveEffect(), trigger: burst) { icon, effect in
                    icon
                        .scaleEffect(scaleBurst ? effect.scale : 1)
                        .background {
                            Circle()
                                .fill(glowColor)
                                .frame(width: glyph * 2, height: glyph * 2)
                                .blur(radius: glyph * 0.5)
                                .opacity(drawBurst ? effect.glow : 0)
                        }
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(1.22, duration: 0.35)
                        CubicKeyframe(1.22, duration: 0.1)
                        CubicKeyframe(1, duration: 0.45)
                    }
                    KeyframeTrack(\.glow) {
                        CubicKeyframe(0.6, duration: 0.35)
                        CubicKeyframe(0.6, duration: 0.1)
                        CubicKeyframe(0, duration: 0.55)
                    }
                }
        }
        .buttonStyle(IslandPress(transport: true))
        .notchControl()
        .modifier(SpokenAs(label: label, value: value))
    }
}

/// Lights as much of a symbol as its value says and uses the native transition when its name changes.
struct VariableControlSymbol: View, Animatable {
    let symbol: String
    var value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    /// Apple's own two tones, or one, filled in, whose part gets its tone from `SecondTone`. The speaker
    /// is in one, as the menu bar's: all three waves always there, those past the volume fainter (the
    /// user, 2026-12-27).
    private var mode: SymbolRenderingMode {
        if symbol.hasPrefix("speaker.") { return .monochrome }
        return ControlPart(symbol) == nil ? .hierarchical : .palette
    }

    var body: some View {
        Image(systemName: symbol, variableValue: value)
            .symbolRenderingMode(mode)
            .foregroundStyle(.primary, .primary, .primary)
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.magic(fallback: .replace)))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: symbol)
    }
}

/// A control's name, and its state, for VoiceOver and Voice Control, where it has one of its own.
struct SpokenAs: ViewModifier {
    let label: String?
    var value: String? = nil

    func body(content: Content) -> some View {
        if let label {
            content.accessibilityLabel(label).accessibilityValue(value ?? "").help(label)
        } else {
            content
        }
    }
}

/// A slash across a symbol, from its top left toward its bottom right, as far as `progress` says,
/// with a gap cut along it, as SF Symbols' slashed symbols have, in the symbol's own color.
struct Slashed: ViewModifier, Animatable {
    var progress: CGFloat
    let weight: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .mask {
                ZStack {
                    // Past the symbol's own frame: the one it replaces can be wider.
                    Rectangle().padding(-20 * weight)
                    SlashLine(progress: progress)
                        .stroke(style: StrokeStyle(lineWidth: weight * 2.8, lineCap: .round))
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .overlay {
                SlashLine(progress: progress)
                    .stroke(.foreground, style: StrokeStyle(lineWidth: weight, lineCap: .round))
            }
    }
}

private struct SlashLine: Shape {
    var progress: CGFloat

    func path(in rect: CGRect) -> Path {
        guard progress > 0.001 else { return Path() }
        // Within the symbol, short of its corners.
        let inset = rect.insetBy(dx: rect.width * 0.14, dy: rect.height * 0.06)
        let start = CGPoint(x: inset.minX, y: inset.minY)
        let end = CGPoint(x: inset.maxX, y: inset.maxY)
        var path = Path()
        path.move(to: start)
        path.addLine(to: CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress))
        return path
    }
}

private struct SaveEffect {
    var scale: CGFloat = 1
    var glow: Double = 0
}

/// Pressing shrinks the icon and lights a soft circle behind it, as on the iPhone. The contact
/// area never changes size.
struct IslandPress: ButtonStyle {
    var highlight = true
    /// nil keeps the label's own size, for the app badge.
    var contactSize: CGFloat? = NowPlayingView.hitbox
    /// Pressed as the buttons in macOS's own Now Playing activity are: all five of the player's.
    var transport = false
    /// Called as a press goes down.
    var onPress: (() -> Void)? = nil
    /// Called as a press goes down, true, and comes up, false.
    var onPressChange: ((Bool) -> Void)? = nil

    func makeBody(configuration: Configuration) -> some View {
        IslandPressBody(
            label: configuration.label, pressed: configuration.isPressed, highlight: highlight, contactSize: contactSize, transport: transport
        )
        .onChange(of: configuration.isPressed) { _, down in
            if down { onPress?() }
            onPressChange?(down)
        }
    }
}

/// A click that a button acted on as it went down, as a pull-down menu's button does, so the same
/// click going up doesn't act again: a mouse-down and its mouse-up share one event number. A press
/// seen outside its own mouse-down, as when SwiftUI updates late, isn't acted on: the button then
/// acts on the release, as any button does.
@MainActor
enum PressedClick {
    private static var handled: Int?

    /// The press, made to act only on a click going down.
    static func handling(_ press: (() -> Void)?) -> (() -> Void)? {
        press.map { press in
            { if takes(NSApp.currentEvent) { press() } }
        }
    }

    /// Whether a press seen while this event is handled acts now: only on a mouse-down, remembered.
    static func takes(_ event: NSEvent?) -> Bool {
        guard let event, event.type == .leftMouseDown else { return false }
        handled = event.eventNumber
        return true
    }

    /// Whether the event being handled is the release of a click its press already acted on.
    static func releasesHandled() -> Bool { releasesHandled(NSApp.currentEvent) }

    /// Whether this event is the release of a click its press already acted on.
    static func releasesHandled(_ event: NSEvent?) -> Bool {
        guard let event, event.type == .leftMouseUp, event.eventNumber == handled else { return false }
        handled = nil
        return true
    }
}

private struct IslandPressBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let highlight: Bool
    let contactSize: CGFloat?
    let transport: Bool
    @State private var hovered = false
    @State private var pointed = false
    @Environment(\.demoPointer) private var demoPointer
    @Environment(\.demoPressing) private var demoPressing

    var body: some View {
        IslandPressFeedback(
            label: label, pressed: pressed || pointed && demoPressing, hovered: hovered || pointed, highlight: highlight, contactSize: contactSize,
            transport: transport
        )
        .onHover { hovered = $0 }
        .onDemoHover(demoPointer) { pointed = $0 }
    }
}

/// How a button in macOS's own Now Playing activity answers a press, read from its code: the glyph
/// shrinks to 0.8 as a faint circle closes in around it from 1.75 times its size to 1.5, evenly in
/// 0.2 seconds; let go, both spring back without bouncing and the circle fades as it spreads. One
/// that can't be used shows at half strength.
enum TransportPress {
    static let size: CGFloat = 0.8
    static let light = 0.1
    static let disabled = 0.5
    /// The circle let go, as a share of itself pressed, which is the button's contact area.
    static let spread: CGFloat = 1.75 / 1.5

    static func motion(down: Bool) -> Animation {
        down ? .linear(duration: 0.2).paced : TransportGlyph.quick
    }
}

/// The contact area stays fixed as the symbol responds. Shared by native button events and the
/// isolated design previews, which can show each state without moving the real pointer.
struct IslandPressFeedback<Label: View>: View {
    let label: Label
    let pressed: Bool
    let hovered: Bool
    var highlight = true
    var contactSize: CGFloat? = NowPlayingView.hitbox
    var transport = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let down = enabled && pressed
        // No button in macOS's own Now Playing activity answers the pointer passing over it.
        let over = enabled && hovered && !transport
        let lit = down && !transport
        label
            .scaleEffect(down && !reduceMotion ? (transport ? TransportPress.size : 0.85) : 1)
            .opacity(down && !highlight ? 0.75 : 1)
            .opacity(transport && !enabled ? TransportPress.disabled : 1)
            .animation(reduceMotion ? nil : transport ? TransportPress.motion(down: down) : NotchMotion.spring(response: 0.3, dampingFraction: 0.7), value: down)
            .frame(width: contactSize, height: contactSize)
            .background {
                Circle()
                    .fill(.white.opacity(highlight ? (lit ? 0.14 : over ? 0.08 : 0) : 0))
                    .animation(.easeOut(duration: 0.15), value: lit)
                    .animation(.easeOut(duration: 0.15), value: over)
            }
            .background {
                if transport {
                    Circle()
                        .fill(.white.opacity(TransportPress.light))
                        .scaleEffect(down || reduceMotion ? 1 : TransportPress.spread)
                        .opacity(down ? 1 : 0)
                        .animation(TransportPress.motion(down: down), value: down)
                }
            }
            .contentShape(Rectangle())
    }
}

/// A stretch of a bar, from one fraction of its width to another.
struct BarPart: Shape {
    var from: Double
    var to: Double

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX + rect.width * from, y: rect.minY, width: rect.width * max(to - from, 0), height: rect.height))
    }
}

/// The player's progress bar, as macOS's own Now Playing activity draws it: a 10 point capsule, the
/// played part in secondary text's gray over the rest in quaternary's, lit to primary's while held. It
/// never answers the pointer passing over it. It's dragged by its whole row (see `TimelineDrag`).
struct Scrubber: View {
    let fraction: Double
    /// The played part's color, and the rest's.
    let color: Color
    var rest = Color.white.opacity(TimelineLook.rest)
    /// Where the song is, in words, and how far one step of VoiceOver's adjusting moves it.
    var spoken = ""
    var step = 0.05
    let onCommit: (Double) -> Void

    var body: some View {
        // One bar, its played part and the rest side by side within its shape, rather than a second bar
        // laid over the first: the played part ends in a straight edge, however short, and the gray
        // never shows through it.
        // Drawn as shapes, not laid out, so the played part's end moves by fractions of a pixel, where
        // a frame's width is rounded to whole ones.
        let played = min(max(fraction, 0), 1)
        ZStack {
            BarPart(from: 0, to: played).fill(color)
            BarPart(from: played, to: 1).fill(rest)
        }
        .frame(height: TimelineLook.thickness)
        .clipShape(Capsule())
        .frame(maxHeight: .infinity)
        // To VoiceOver, a slider, said as one: where the song is, and a step back or ahead. Drawn its
        // own way, with only an adjustable action, it had no role, and VoiceOver didn't say it moves.
        .accessibilityRepresentation {
            Slider(value: Binding(get: { fraction }, set: { onCommit(min(max($0, 0), 1)) }), in: 0...1, step: step > 0 ? step : 1) {
                Text("Track Position")
            }
            .accessibilityValue(spoken)
            .disabled(step <= 0)
        }
    }
}

/// The player's timeline in macOS's own Now Playing activity (NowPlayingUI's TimelineControl in its
/// nowPlayingActivity style), read from its code and drawn for real beside Glance's.
enum TimelineLook {
    static let thickness: CGFloat = 10
    /// Between the times and the bar, each time as wide as its own digits.
    static let besideBar: CGFloat = 8
    /// On its dark glass: secondary text for the played part and the times, primary while held, and
    /// quaternary for the rest of the bar (140, 216 and 25 on black).
    static let played = 0.549
    static let held = 0.847
    static let rest = 0.098
    /// Lighting up when pressed, and going back when let go.
    static let lightUp = Animation.spring(Spring(mass: 1, stiffness: 288, damping: 26.5))
    static let lightDown = Animation.spring(Spring(mass: 2, stiffness: 500, damping: 40))
}

/// How the timeline stretches when dragged past either end: by at most 4% of its width, held back the
/// further it goes (a resistance of 2 for each whole width dragged), and 20% thinner at the most, from
/// the end it's dragged away from. Let go, it springs back.
enum TimelineStretch {
    static let most = 0.04
    static let resistance = 2.0
    static let thinning = 0.2
    static let back = Animation.spring(response: 0.4, dampingFraction: 0.8)

    /// Where a drag has taken the bar, as a fraction of it, with any part past an end held back.
    static func held(_ reached: Double) -> Double {
        if reached < 0 { return -most * (1 - 1 / (-reached * resistance + 1)) }
        if reached > 1 { return 1 + most * (1 - 1 / ((reached - 1) * resistance + 1)) }
        return reached
    }

    /// The row's width and height for a place returned by `held`: as much wider as it's past the end.
    static func scale(_ place: Double) -> CGSize {
        let past = place < 0 ? -place : max(place - 1, 0)
        return CGSize(width: 1 + past, height: 1 - thinning * past / most)
    }
}

/// Dragging the timeline as macOS's own Now Playing activity is dragged: anywhere on its row, the
/// times included. Pressing lights it and moves nothing; then the song moves by as much of its length
/// as the pointer moves of the row's whole width, and seeks only when let go. Past either end the row
/// stretches (see `TimelineStretch`).
struct TimelineDrag: ViewModifier {
    /// Where the song is now, as a fraction of it.
    let now: () -> Double
    let enabled: Bool
    /// Where it's dragged to while held, as a fraction of the song, and nil once it's let go: pressed
    /// and let go, it lights up and goes back on the activity's springs.
    let onScrub: (Double?) -> Void
    /// Let go after a drag: where to seek to. Only pressed, it seeks nowhere.
    let onSeek: (Double) -> Void
    @State private var width: CGFloat = 1
    @State private var start: Double?
    @State private var place = 0.5

    func body(content: Content) -> some View {
        let scale = TimelineStretch.scale(place)
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = max($0, 1) }
            .scaleEffect(x: scale.width, y: scale.height, anchor: place >= 1 ? .leading : .trailing)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard enabled else { return }
                        let pressed = start == nil
                        let from = start ?? now()
                        start = from
                        let reached = from + drag.translation.width / width
                        place = TimelineStretch.held(reached)
                        let fraction = min(max(reached, 0), 1)
                        if pressed {
                            withAnimation(TimelineLook.lightUp) { onScrub(fraction) }
                        } else {
                            onScrub(fraction)
                        }
                    }
                    .onEnded { drag in
                        guard let from = start else { return }
                        start = nil
                        withAnimation(TimelineStretch.back) { place = min(max(place, 0), 1) }
                        if drag.translation.width != 0 {
                            onSeek(min(max(from + drag.translation.width / width, 0), 1))
                        }
                        withAnimation(TimelineLook.lightDown) { onScrub(nil) }
                    })
    }
}
