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
    let symbol: String
    let size: CGFloat
    /// A variable symbol keeps its full canvas while its layers draw to the new value.
    var symbolValue: Double? = nil
    var color: Color = .white
    /// Struck through, for an option that's off; the slash draws across, and back, as it changes.
    var slashed = false
    /// Counts saves: each new value plays the save effect once.
    var burst = 0
    /// Only the side currently assigned Favorite plays the shared save count.
    var burstEnabled = true
    var burstColor: Color = .white
    /// What VoiceOver and Voice Control call it, and its state, when the symbol's own name isn't
    /// what it does.
    var label: String? = nil
    var value: String? = nil
    /// For a button that opens a menu: what a pointer's press does as it goes down, as a pull-down
    /// menu's button opens it; the same click going up then does nothing more. The keys and
    /// VoiceOver still use `action`.
    var onPress: (() -> Void)? = nil
    /// Lit as when pressed while the menu it opened is open, as the Dock dims an icon while its
    /// menu shows.
    var held = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let glyph = size, glowColor = burstColor
        let drawBurst = burstEnabled, scaleBurst = burstEnabled && !reduceMotion
        Button {
            if onPress != nil, PressedClick.releasesHandled() { return }
            action()
        } label: {
            VariableControlSymbol(symbol: symbol, value: symbolValue ?? 1)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(color)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: symbol)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: symbolValue)
                .modifier(Slashed(progress: slashed ? 1 : 0, color: color, weight: size * 0.075))
                .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.9), value: slashed)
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
        .buttonStyle(IslandPress(held: held, onPress: PressedClick.handling(onPress)))
        .notchControl()
        .modifier(SpokenAs(label: label, value: value))
    }
}

/// Interpolates volume inside one symbol and uses the native transition when its name changes.
struct VariableControlSymbol: View, Animatable {
    let symbol: String
    var value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Image(systemName: symbol, variableValue: value)
            .symbolVariableValueMode(.draw)
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.magic(fallback: .replace)))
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
/// with a gap cut along it, as SF Symbols' slashed symbols have.
private struct Slashed: ViewModifier, Animatable {
    var progress: CGFloat
    let color: Color
    let weight: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .mask {
                ZStack {
                    Rectangle()
                    SlashLine(progress: progress)
                        .stroke(style: StrokeStyle(lineWidth: weight * 2.8, lineCap: .round))
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .overlay {
                SlashLine(progress: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: weight, lineCap: .round))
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
    /// Lit as when pressed, without shrinking, while what it opened is open.
    var held = false
    /// Pressed as the buttons in macOS's own Now Playing activity are, for play, pause and skip.
    var transport = false
    /// Called as a press goes down.
    var onPress: (() -> Void)? = nil

    func makeBody(configuration: Configuration) -> some View {
        IslandPressBody(
            label: configuration.label, pressed: configuration.isPressed, highlight: highlight, contactSize: contactSize, held: held, transport: transport
        )
        .onChange(of: configuration.isPressed) { _, down in
            if down { onPress?() }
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
    let held: Bool
    let transport: Bool
    @State private var hovered = false
    @State private var frame = CGRect.zero
    @Environment(\.demoPointer) private var demoPointer

    var body: some View {
        IslandPressFeedback(
            label: label, pressed: pressed, hovered: hovered || frame.holds(demoPointer), highlight: highlight, contactSize: contactSize, held: held,
            transport: transport
        )
        .onHover { hovered = $0 }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(NotchView.bodySpace))
        } action: {
            frame = $0
        }
    }
}

/// How a button in macOS's own Now Playing activity answers a press, read from its code: the glyph
/// shrinks to 0.8 as a faint circle closes in around it from 1.75 times its size to 1.5, evenly in
/// 0.2 seconds; let go, both spring back without bouncing and the circle fades as it spreads.
enum TransportPress {
    static let size: CGFloat = 0.8
    static let light = 0.1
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
    /// Lit as when pressed, without shrinking.
    var held = false
    var transport = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let down = enabled && pressed
        let over = enabled && hovered
        let lit = !transport && (down || (enabled && held))
        label
            .scaleEffect(down && !reduceMotion ? (transport ? TransportPress.size : 0.85) : 1)
            .opacity(down && !highlight ? 0.75 : 1)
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

/// A progress bar you can drag to seek. It thickens a little under the pointer.
struct Scrubber: View {
    let fraction: Double
    let color: Color
    /// Where the song is, in words, and how far one step of VoiceOver's adjusting moves it.
    var spoken = ""
    var step = 0.05
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var hovering = false
    @Environment(\.demoPointer) private var demoPointer

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let clamp = { (x: CGFloat) in Double(min(max(x / max(width, 1), 0), 1)) }
            let pointed = proxy.frame(in: .named(NotchView.bodySpace)).holds(demoPointer)
            // One bar, its played part and the rest side by side within its shape, rather than a second
            // bar laid over the first: the played part ends in a straight edge, however short, and the
            // gray never shows through it.
            // Drawn as shapes, not laid out, so the played part's end moves by fractions of a pixel,
            // where a frame's width is rounded to whole ones.
            let played = min(max(fraction, 0), 1)
            ZStack {
                BarPart(from: 0, to: played).fill(color)
                BarPart(from: played, to: 1).fill(.white.opacity(0.2))
            }
            .frame(height: 6)
            .clipShape(Capsule())
            // Thickened as a whole rather than laid out again, so it grows evenly.
            .scaleEffect(x: 1, y: hovering || pointed ? 1.35 : 1)
            .animation(.easeOut(duration: 0.18), value: pointed)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onScrub(clamp($0.location.x)) }
                    .onEnded { onCommit(clamp($0.location.x)) })
        }
        .animation(.easeOut(duration: 0.18), value: hovering)
        .onHover { hovering = $0 }
        .notchControl()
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
