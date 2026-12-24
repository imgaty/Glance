//
//  DJGlyph.swift
//  Glance
//
//  Created by Gaty on 22/10/2026.
//

import AppKit
import SwiftUI

/// Spotify's DJ's colors, measured on the screen where Spotify draws them.
enum DJLook {
    static let blue = Color(.displayP3, red: 0x27 / 255, green: 0x58 / 255, blue: 0xB2 / 255)
    static let green = Color(.displayP3, red: 0x6C / 255, green: 0xE3 / 255, blue: 0x94 / 255)
    /// Behind the ring's pressed-in corner, nearest first.
    static let teal = Color(.displayP3, red: 0x5C / 255, green: 0xC1 / 255, blue: 0xBD / 255)
    static let paleBlue = Color(.displayP3, red: 0x37 / 255, green: 0x75 / 255, blue: 0xC1 / 255)
}

/// Spotify's DJ, in the left button's place while it chooses the music. Clicked, it gets different
/// picks.
struct DJButton: View {
    /// The DJ is talking, as VoiceOver says.
    let talking: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // In two tones, as the other buttons at the ends.
            DJGlyph()
                .overlay { DJGlyph(crescentOnly: true).opacity(ControlTones.second) }
                .foregroundStyle(.white)
                .compositingGroup()
                .opacity(TransportGlyph.sideStrength)
                .frame(width: PlayerLayout.optionGlyph * 1.1, height: PlayerLayout.optionGlyph * 1.1)
        }
        .buttonStyle(IslandPress(transport: true))
        .notchControl()
        .help(String(localized: "Get different DJ picks"))
        .accessibilityLabel("DJ")
        .accessibilityValue(talking ? String(localized: "Talking") : "")
        .accessibilityHint("Get different DJ picks")
    }
}

/// The DJ as Spotify's own button for different picks draws it, from the outline it's drawn with, on
/// a 16 point square: a ring with its top right pressed in, and a crescent behind that corner.
struct DJGlyph: Shape {
    /// What's inside the crescent's outline, for its own tone.
    var crescentOnly = false
    /// The same way round in every language, as Spotify's is.
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        return (crescentOnly ? Self.crescent : Self.outline).applying(
            CGAffineTransform(translationX: rect.midX - side / 2, y: rect.midY - side / 2).scaledBy(x: side / 16, y: side / 16))
    }

    private static let outline = Path { path in
        func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
        }
        path.move(to: CGPoint(x: 7.813, y: 14.497))
        curve(4.304, 14.396, 1.509, 11.527, 1.500, 8.016)
        curve(1.508, 4.463, 4.210, 2.272, 6.543, 1.938)
        curve(7.393, 1.817, 7.831, 1.975, 8.107, 2.184)
        curve(8.419, 2.422, 8.660, 2.823, 8.929, 3.460)
        curve(9.006, 3.645, 9.085, 3.845, 9.168, 4.062)
        curve(9.619, 5.229, 10.218, 6.779, 11.673, 7.872)
        curve(12.683, 8.632, 13.133, 9.401, 13.265, 10.081)
        curve(13.395, 10.760, 13.228, 11.456, 12.797, 12.111)
        curve(11.917, 13.451, 10.004, 14.499, 7.953, 14.499)
        path.closeSubpath()
        path.move(to: CGPoint(x: 7.776, y: 15.997))
        curve(11.034, 16.088, 14.021, 14.194, 15.328, 11.209)
        curve(16.635, 8.223, 16.001, 4.744, 13.724, 2.412)
        curve(11.448, 0.080, 7.984, -0.638, 4.968, 0.597)
        curve(1.952, 1.832, -0.013, 4.773, 0.000, 8.032)
        curve(0.000, 12.372, 3.464, 15.902, 7.776, 15.997)
        path.addPath(crescent)
    }

    private static let crescent = Path { path in
        func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
        }
        path.move(to: CGPoint(x: 14.442, y: 8.873))
        curve(14.084, 8.085, 13.463, 7.341, 12.574, 6.673)
        curve(11.492, 5.860, 11.064, 4.773, 10.607, 3.613)
        curve(10.511, 3.366, 10.413, 3.121, 10.311, 2.877)
        curve(10.150, 2.473, 9.947, 2.088, 9.706, 1.726)
        curve(11.728, 2.280, 13.361, 3.772, 14.096, 5.736)
        curve(14.467, 6.737, 14.586, 7.815, 14.442, 8.873)
        path.closeSubpath()
    }
}

/// A made-up voice, for where the sound itself can't be heard.
enum MadeUpVoice {
    /// A speaking voice's rise and fall, about four syllables a second, from 0 (at rest) to 1.
    static func level(at t: Double) -> Double {
        let wave = 0.55 * sin(t * 2 * .pi * 4.1) + 0.3 * sin(t * 2 * .pi * 6.7 + 1.3) + 0.25 * sin(t * 2 * .pi * 2.3 + 0.4)
        return min(max(0.35 + 0.6 * wave, 0), 1)
    }
}

/// The cover while the DJ talks, as Spotify shows it: its green ring on blue, the corner pressed in,
/// with a teal and a paler blue crescent behind that corner. It follows the same sound the waveform
/// shows: the quieter the voice, the rounder the ring, and the louder, the deeper its corner and the
/// larger the ring, one crescent widening with the low bars and the other with the high ones. Still,
/// it's Spotify's own picture, which is how it looks at its loudest.
struct DJCover: View {
    /// It's talking now, not paused.
    let talking: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the rest of the app takes the cover's colors from, and how it's told apart.
    static let key = "dj"
    @MainActor static let picture: NSImage? = {
        let renderer = ImageRenderer(content: DJCoverDrawing(heard: .loudest).frame(width: 300, height: 300))
        renderer.scale = 1
        return renderer.nsImage
    }()

    var body: some View {
        let moving = talking && !reduceMotion
        Beating(every: 1.0 / 30, paused: !moving) { now in
            DJCoverDrawing(heard: moving ? Self.heard(at: now) : .loudest)
        }
    }

    /// As the waveform hears it. With audio capture off the waveform has nothing to show, so the
    /// ring moves as a voice does.
    private static func heard(at date: Date) -> DJHeard {
        guard Permissions.audioCapture == .granted else {
            let t = date.timeIntervalSinceReferenceDate
            return DJHeard(all: 0.8 * MadeUpVoice.level(at: t), low: 0.8 * MadeUpVoice.level(at: t - 0.06), high: 0.8 * MadeUpVoice.level(at: t - 0.12))
        }
        return DJHeard(levels: AudioLevels.shared.levels)
    }
}

/// The sound the DJ's ring follows, each from 0 to 1.
struct DJHeard: Equatable {
    var all: Double
    var low: Double
    var high: Double

    static let silent = DJHeard(all: 0, low: 0, high: 0)
    /// All the bars full: the ring as Spotify draws it.
    static let loudest = DJHeard(all: 1, low: 1, high: 1)

    /// From the waveform's bars, low to high. Speech fills only part of them, so it's boosted to
    /// move the ring as far as the bars move.
    init(levels: [Float]) {
        func loudness(_ bars: ArraySlice<Float>) -> Double {
            bars.isEmpty ? 0 : min(Double(bars.reduce(0, +)) / Double(bars.count) * 1.8, 1)
        }
        let half = levels.count / 2
        self.init(all: loudness(levels[...]), low: loudness(levels[..<half]), high: loudness(levels[half...]))
    }

    init(all: Double, low: Double, high: Double) {
        self.all = all
        self.low = low
        self.high = high
    }
}

struct DJCoverDrawing: View {
    let heard: DJHeard

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = side * 0.045
            let dents = Self.dents(heard)
            ZStack {
                DJLook.blue
                ZStack {
                    DJRing(dent: dents.paleBlue, inset: line / 2).fill(DJLook.paleBlue)
                    DJRing(dent: dents.teal, inset: line / 2).fill(DJLook.teal)
                    DJRing(dent: dents.front, inset: line / 2).fill(DJLook.blue)
                    DJRing(dent: dents.front, inset: line / 2)
                        .stroke(DJLook.green, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
                }
                .frame(width: side * 0.8, height: side * 0.8)
                .scaleEffect(0.95 + 0.05 * heard.all)
            }
        }
    }

    /// How far in the green ring's corner is pressed, and the crescents' rings behind it: nearly
    /// round when quiet, to Spotify's own corner when loud. Each crescent stays out beyond the ring
    /// in front of it, wide enough to show past the green line.
    static func dents(_ heard: DJHeard) -> (front: Double, teal: Double, paleBlue: Double) {
        let front = 0.04 + 0.26 * heard.all
        let teal = front - 0.15 - 0.03 * heard.low
        return (front, teal, teal - 0.1 - 0.1 * heard.high)
    }
}

/// A ring pressed in at its top right by `dent`, a share of its radius, or bowed out when it's
/// below zero; drawn `inset` in from its frame, with room left for the farthest a corner bows out.
struct DJRing: Shape {
    var dent: Double
    var inset: CGFloat

    /// Where the corner is, counterclockwise from the right, and how far round either way the dent
    /// reaches: from a little past the top to a little above the right side.
    private static let corner = 0.28 * Double.pi
    private static let spread = 0.31 * Double.pi
    private static let room = 1.12

    var animatableData: Double {
        get { dent }
        set { dent = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = (min(rect.width, rect.height) / 2 - inset) / Self.room
        var path = Path()
        let steps = 120
        for step in 0..<steps {
            let angle = Double(step) / Double(steps) * 2 * .pi
            let gap = abs(angle - Self.corner)
            let away = min(gap, 2 * .pi - gap) / Self.spread
            let share = away < 1 ? pow(cos(away * .pi / 2), 2) : 0
            let r = radius * (1 - dent * share)
            let point = CGPoint(x: rect.midX + r * cos(angle), y: rect.midY - r * sin(angle))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
