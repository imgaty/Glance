//
//  TourLiveViews.swift
//  GlanceLive
//
//  Created by Gaty on 24/12/2026.
//

import AppIntents
import SwiftUI
import WidgetKit

@available(macOS 27.3, *)
private enum Look {
    /// Clock's, AirDrop's, Shazam's, a recording's and Voice Memos' own colors, from their code and their drawings.
    static let orange = Color(.sRGB, red: 1, green: 0x95 / 255, blue: 0)
    static let blue = Color(.sRGB, red: 0.043, green: 0.608, blue: 1)
    static let blueTrack = Color(.sRGB, red: -0.0788, green: 0.1984, blue: 0.433)
    static let shazam = Color(.sRGB, red: 0.1132, green: 0.5417, blue: 1.032)
    static let shazamDisc = Color(.sRGB, red: 0, green: 117 / 255, blue: 237 / 255)
    /// A new shortcut's.
    static let shortcut = Color(.sRGB, red: 0.359223, green: 0.754126, blue: 0.918736)
    static let red = Color(.sRGB, red: 1, green: 66 / 255, blue: 69 / 255)
    static let voice = Color(.sRGB, red: 1, green: 0.34902, blue: 0.345098)
    /// Contacts', for someone with no picture.
    static let caller = [
        Color(.sRGB, red: 0.661866, green: 0.760329, blue: 0.88346), Color(.sRGB, red: 0.454902, green: 0.498039, blue: 0.72549),
    ]

    static func color(_ rgb: UInt32) -> Color {
        Color(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

/// What's at the left of the pill, drawn as macOS draws its own in its menu bar, every size, space and color from the code
/// and the drawings of Clock, Now Playing, FaceTime, AirDrop, Voice Memos, Screenshot, Shazam and Shortcuts. macOS draws
/// what's in an app's at four fifths of its size, so it's all as large as it's to be `full`. It also leaves 3 points of its
/// own outside each end, which its own don't get, so what's given there is that much less, and leaves out an end under 12
/// points wide.
@available(macOS 27.3, *)
struct TourLiveStart: View {
    let activity: TourActivity
    let state: TourActivity.ContentState

    static func full(_ side: CGFloat) -> CGFloat { side / 0.8 }

    var body: some View {
        content.environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch activity.kind {
        case .playing:
            Picture(data: state.picture, side: Self.full(16), corner: Self.full(3))
                .shadow(color: .black.opacity(0.6), radius: Self.full(3), y: Self.full(1)).spaced(2, 5)
        // As round as the pill's end, 3 points in from it.
        case .call: Caller(name: state.title, side: Self.full(18)).spaced(-3, 0)
        case .timer: Dial(left: 1 - state.elapsed() / max(state.length, 1), isStopped: state.stopped != nil).spaced(2, 4)
        case .stopwatch: Dial(left: nil, turned: state.moves.first ?? 0, isStopped: state.stopped != nil).spaced(2, 4)
        case .airDrop: AirDropSign(side: Self.full(18)).spaced(-1, 2)
        case .voiceMemo: Voice(gone: state.moves.first ?? 0, pill: Self.full(24)).spaced(1, 4)
        case .screenRecording:
            // Left of the middle, as macOS's own is: its other end is empty, but has its margins.
            Circle().fill(Look.red).opacity(state.moves.first ?? 1).animation(.linear(duration: 0.75), value: state.moves)
                .frame(width: Self.full(11), height: Self.full(11)).frame(width: Self.full(17)).spaced(0, 12)
        case .recognition: ShazamSign(side: Self.full(14), swollen: state.moves.last ?? 0).spaced(0, 6)
        // Shortcuts' are a widget's too, so its own 14 points are four fifths of that on the screen.
        case .shortcut: Picture(data: state.picture, side: 14, corner: 14 * 0.26).frame(minWidth: Self.full(12.5), alignment: .leading)
        }
    }
}

/// What's at the right of it.
@available(macOS 27.3, *)
struct TourLiveEnd: View {
    let activity: TourActivity
    let state: TourActivity.ContentState

    private func full(_ side: CGFloat) -> CGFloat { TourLiveStart.full(side) }

    var body: some View {
        content.environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch activity.kind {
        case .playing: Waveform(state: state, side: full(16)).spaced(4, 1)
        case .recognition: Waveform(state: state, side: full(16)).spaced(2, 3)
        case .call: Image(systemName: "phone.down.fill").font(.system(size: full(13))).foregroundStyle(.gray).spaced(0, -3)
        case .timer, .stopwatch:
            Clock(activity: activity, state: state).font(.system(size: full(12), weight: .medium).monospacedDigit()).foregroundStyle(Look.orange).spaced(0, 2)
        case .airDrop: AirDropRing(fraction: 0.35, side: full(16)).spaced(2, -1)
        case .shortcut: ProgressView(value: 0.4).progressViewStyle(.circular).tint(Look.shortcut).frame(width: 14, height: 14).frame(minWidth: full(12.5), alignment: .trailing)
        case .voiceMemo:
            Clock(activity: activity, state: state).font(.system(size: full(11), weight: .medium).monospacedDigit()).foregroundStyle(Look.voice).spaced(4, 1)
        case .screenRecording: EmptyView()
        }
    }
}

@available(macOS 27.3, *)
extension View {
    /// With `before` and `after` points beside it, as they're seen in the pill.
    fileprivate func spaced(_ before: CGFloat, _ after: CGFloat) -> some View {
        padding(.leading, TourLiveStart.full(before)).padding(.trailing, TourLiveStart.full(after))
    }
}

// MARK: - The card

/// What the pill opens to.
@available(macOS 27.3, *)
struct TourLiveCard: View {
    let activity: TourActivity
    let state: TourActivity.ContentState

    var body: some View {
        content
            .foregroundStyle(.white)
            .lineLimit(1)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch activity.kind {
        case .playing: Player(activity: activity, state: state)
        case .timer, .stopwatch:
            row {
                Press(.pause, state.stopped == nil ? "pause.fill" : "play.fill", ink: Look.orange, fill: Look.orange.opacity(0.28))
                Press(.stop, "xmark", ink: .white, fill: .white.opacity(0.2))
            } end: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(state.title).font(.system(size: 13, weight: .medium))
                    Clock(activity: activity, state: state).font(.system(size: 28, weight: .light).monospacedDigit())
                }
                .foregroundStyle(Look.orange)
            }
        case .call:
            row {
                Caller(name: state.title, side: 36)
                words
            } end: {
                Press(.stop, "phone.down.fill", ink: .white, fill: Look.red)
            }
        case .airDrop:
            row {
                AirDropSign(side: 26).frame(width: 36)
                words
            } end: {
                StopRing(fraction: 0.35, color: Look.blue, track: Look.blueTrack)
            }
        case .shortcut:
            row {
                Picture(data: state.picture, side: 36, corner: 36 * 0.27)
                words
            } end: {
                StopRing(fraction: 0.4, color: Look.shortcut)
            }
        case .voiceMemo, .screenRecording:
            row {
                VStack(alignment: .leading, spacing: 0) {
                    Text(state.title).font(.system(size: 13, weight: .semibold))
                    Clock(activity: activity, state: state).font(.system(size: 13).monospacedDigit()).foregroundStyle(Look.red)
                }
            } end: {
                if activity.kind == .voiceMemo { Bars(heights: Voice.heard, colors: [0xFF4245], size: CGSize(width: 84, height: 26)) }
                Press(.stop, "stop.fill", ink: Look.red, fill: Look.red.opacity(0.28))
            }
        case .recognition:
            row {
                ZStack {
                    Circle().fill(Look.shazamDisc)
                    ShazamSign(side: 28, color: .white)
                }
                .frame(width: 36, height: 36)
                words
            } end: {
                Bars(heights: Array(state.moves.prefix(6)), colors: [0x0088FF], size: CGSize(width: 24, height: 22))
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(state.title).font(.system(size: 13, weight: .semibold))
            Group {
                if activity.kind == .call { Clock(activity: activity, state: state).monospacedDigit() } else { Text(state.detail) }
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        }
    }

    private func row(@ViewBuilder start: () -> some View, @ViewBuilder end: () -> some View) -> some View {
        HStack(spacing: 8) {
            start()
            Spacer(minLength: 16)
            end()
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 260, minHeight: 60, maxHeight: 60)
    }
}

/// What's playing, its buttons, bar and type the sizes macOS's own card has them (read from NowPlayingUI on 27.3).
@available(macOS 27.3, *)
private struct Player: View {
    let activity: TourActivity
    let state: TourActivity.ContentState

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Picture(data: state.picture, side: 44, corner: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.title).font(.headline)
                    Text(state.detail).font(.body).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Waveform(state: state, side: 22)
            }
            HStack(spacing: 8) {
                Clock(activity: activity, state: state, counts: .up)
                Group {
                    if state.stopped == nil {
                        ProgressView(timerInterval: state.start...state.start + state.length, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                    } else {
                        ProgressView(value: min(state.elapsed() / max(state.length, 1), 1))
                    }
                }
                .progressViewStyle(.linear)
                .tint(.white.opacity(0.55))
                HStack(spacing: 0) {
                    Text(verbatim: "-")
                    Clock(activity: activity, state: state, counts: .down)
                }
            }
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(.secondary)
            HStack(spacing: 45) {
                button(.previous, "backward.fill", 24)
                button(.pause, state.stopped == nil ? "pause.fill" : "play.fill", 30)
                button(.next, "forward.fill", 24)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(16)
        .frame(width: 320)
    }

    private func button(_ press: TourActivity.Button, _ symbol: String, _ size: CGFloat) -> some View {
        Button(intent: TourPress(press)) { Image(systemName: symbol).font(.system(size: size)).frame(width: 32, height: 30).contentShape(.rect) }
            .buttonStyle(.plain)
    }
}

// MARK: - What they're made of

/// The time on it, going by itself.
@available(macOS 27.3, *)
private struct Clock: View {
    enum Counts { case up, down }
    let activity: TourActivity
    let state: TourActivity.ContentState
    var counts: Counts?

    var body: some View {
        let down = (counts ?? (activity.kind == .timer ? .down : .up)) == .down
        let end = state.start + (state.length > 0 ? state.length : 3600)
        // As wide as its digits: what counts by itself takes all there is.
        Text(verbatim: state.length >= 600 ? "00:00" : "0:00")
            .hidden()
            .overlay(alignment: .trailing) {
                if let stopped = state.stopped {
                    let shown = down ? end.timeIntervalSince(stopped).rounded(.up) : state.elapsed()
                    Text(Duration.seconds(shown).formatted(.time(pattern: .minuteSecond)))
                } else {
                    Text(timerInterval: state.start...end, countsDown: down).multilineTextAlignment(.trailing)
                }
            }
    }
}

/// Clock's as macOS's menu bar has it: a timer's ring, emptying as it runs out, with its hand at the end of what's left,
/// or a stopwatch, whose hand goes round once a minute. Stopped, it's dimmed round a pause.
@available(macOS 27.3, *)
private struct Dial: View {
    let left: Double?
    var turned = 0.0
    let isStopped: Bool

    var body: some View {
        let point = TourLiveStart.full(1), line = point * (left == nil ? 1.5 : 2), side = point * (left == nil ? 13 : 14)
        ZStack {
            if let left {
                Circle().strokeBorder(Look.orange.opacity(isStopped ? 0.15 : 0.3), lineWidth: line)
                Circle().inset(by: line / 2).trim(from: 0, to: left)
                    .stroke(Look.orange.opacity(isStopped ? 0.3 : 1), style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
            } else {
                StopwatchOutline().stroke(Look.orange.opacity(isStopped ? 0.3 : 1), style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
            if isStopped {
                Image(systemName: "pause.fill").font(.system(size: 9 * point, weight: .semibold)).foregroundStyle(Look.orange)
            } else {
                // From a point short of the middle.
                Capsule(style: .continuous).fill(Look.orange).frame(width: line, height: 4 * point).offset(y: -3 * point)
                    .rotationEffect(.degrees((left ?? turned) * 360))
                    .animation(.linear(duration: 1), value: turned)
            }
        }
        .frame(width: side, height: side)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Round, with a stem at the top and a shorter one to its right.
private struct StopwatchOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2 * 0.82
        var path = Path(ellipseIn: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: radius * 2, height: radius * 2))
        for (angle, stem) in [(0, 0.2), (CGFloat.pi / 4, 0.15)] {
            for (out, begins) in [(radius, true), (radius * (1 + stem), false)] {
                let point = CGPoint(x: rect.midX + out * sin(angle), y: rect.midY - out * cos(angle))
                if begins { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }
}

@available(macOS 27.3, *)
private struct Ring: View {
    let fraction: Double
    let side: CGFloat
    let line: CGFloat
    let color: Color
    var track: Color?

    var body: some View {
        ZStack {
            Circle().stroke(track ?? color.opacity(0.37), lineWidth: line)
            Circle().trim(from: 0, to: fraction).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .padding(line / 2)
        .frame(width: side, height: side)
    }
}

/// The ring that stops what's under way.
@available(macOS 27.3, *)
private struct StopRing: View {
    let fraction: Double
    let color: Color
    var track: Color?

    var body: some View {
        Button(intent: TourPress(.stop)) {
            ZStack {
                Ring(fraction: fraction, side: 34, line: 3, color: color, track: track)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(color).frame(width: 10, height: 10)
            }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
    }
}

@available(macOS 27.3, *)
private struct Press: View {
    let button: TourActivity.Button
    let symbol: String
    let ink: Color
    let fill: Color

    init(_ button: TourActivity.Button, _ symbol: String, ink: Color, fill: Color) { (self.button, self.symbol, self.ink, self.fill) = (button, symbol, ink, fill) }

    var body: some View {
        Button(intent: TourPress(button)) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
                .frame(width: 36, height: 36).background(Circle().fill(fill)).contentShape(.circle)
        }
        .buttonStyle(.plain)
    }
}

/// Six bars of sound as macOS draws its own in a square: each a little wider the taller it is, and a dot when it's paused.
@available(macOS 27.3, *)
private struct Waveform: View {
    let state: TourActivity.ContentState
    let side: CGFloat

    var body: some View {
        let heights = state.stopped != nil ? Array(repeating: 0, count: 6) : state.moves.count > 5 ? Array(state.moves.prefix(6)) : [0.25, 0.5, 0.75, 0.75, 0.5, 0.25]
        let dot = side * 5 / 48, widest = side * 7 / 60, apart = (side - widest) / 5
        let inks = (state.colors.isEmpty ? [0xFFFFFF] : state.colors).map(Look.color)
        LinearGradient(
            stops: inks.enumerated().map { .init(color: $1, location: (widest / 2 + CGFloat($0) * apart) / side) }, startPoint: .leading, endPoint: .trailing
        )
        .mask {
            ZStack {
                ForEach(heights.indices, id: \.self) { i in
                    Capsule().frame(width: dot + (widest - dot) * heights[i], height: max(dot, side * heights[i])).offset(x: (CGFloat(i) - 2.5) * apart)
                }
            }
            .animation(.linear(duration: 0.4), value: heights)
        }
        .frame(width: side, height: side)
    }
}

/// Bars of sound, each as far up as it is, moving on to the next.
@available(macOS 27.3, *)
private struct Bars: View {
    let heights: [Double]
    let colors: [UInt32]
    let size: CGSize

    var body: some View {
        let heights = heights.isEmpty ? [0.35, 0.6, 1, 0.75, 0.5, 0.3] : heights
        let step = size.width / CGFloat(heights.count), width = step * 0.62
        let inks = (colors.isEmpty ? [0xFFFFFF] : colors).map(Look.color)
        LinearGradient(colors: inks.count == 1 ? inks + inks : inks, startPoint: .leading, endPoint: .trailing)
            .mask {
                HStack(spacing: step - width) {
                    ForEach(heights.indices, id: \.self) { i in Capsule().frame(width: width, height: max(size.height * heights[i], width)) }
                }
                .animation(.linear(duration: 0.4), value: heights)
            }
            .frame(width: size.width, height: size.height)
    }
}

@available(macOS 27.3, *)
private struct Picture: View {
    let data: Data?
    let side: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let image = data.flatMap(NSImage.init(data:)) { Image(nsImage: image).resizable().interpolation(.high).scaledToFill() } else { Color.white.opacity(0.2) }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// A caller with no picture, as Contacts draws one.
@available(macOS 27.3, *)
private struct Caller: View {
    let name: String
    let side: CGFloat

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: Look.caller, startPoint: .top, endPoint: .bottom))
            .overlay {
                Self.letters(name.split(separator: " ").compactMap(\.first).map(String.init).joined())
                    .applying(CGAffineTransform(scaleX: side / 100, y: side / 100)).fill(.white)
            }
            .frame(width: side, height: side)
    }

    /// In a circle of 100, each with its corners rounded a little.
    private static func letters(_ initials: String) -> Path {
        let font = NSFont.systemFont(ofSize: 47, weight: .bold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: initials, attributes: [.font: font, .tracking: -0.94]))
        let box = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        var letters = Path()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            for letter in 0..<CTRunGetGlyphCount(run) {
                var (glyph, place) = (CGGlyph(), CGPoint.zero)
                CTRunGetGlyphs(run, CFRange(location: letter, length: 1), &glyph)
                CTRunGetPositions(run, CFRange(location: letter, length: 1), &place)
                guard let sharp = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                letters.addPath(Path(rounding?(sharp, 1.2925)?.takeRetainedValue() ?? sharp), transform: CGAffineTransform(translationX: place.x, y: 0))
            }
        }
        return letters.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 50 - box.midX, ty: 50 + box.midY))
    }

    private typealias Rounding = @convention(c) (CGPath, CGFloat) -> Unmanaged<CGPath>?
    /// Core Graphics' own, which Contacts asks too.
    private static let rounding = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGPathCreateCopyByRoundingCorners").map { unsafeBitCast($0, to: Rounding.self) }
}

/// AirDrop's sign, one Apple keeps out of the public list, as AirDrop itself asks for it.
@available(macOS 27.3, *)
private struct AirDropSign: View {
    let side: CGFloat

    var body: some View {
        Image(_internalSystemName: "airdrop").resizable().imageScale(.large).symbolRenderingMode(.monochrome).foregroundStyle(Look.blue)
            .aspectRatio(contentMode: .fit).frame(width: side, height: side)
    }
}

/// A voice as Voice Memos has it in the menu bar: sixteen bars going by from the right, eight a second, lower toward both ends.
@available(macOS 27.3, *)
private struct Voice: View {
    /// How many seconds have been recorded.
    let gone: Double
    /// How tall the pill is.
    let pill: CGFloat

    /// Someone speaking.
    static let heard: [Double] = [0.2, 0.35, 0.7, 0.5, 0.9, 0.6, 0.3, 0.15, 0.4, 0.8, 1, 0.65, 0.45, 0.25, 0.55, 0.85, 0.5, 0.3, 0.2, 0.12]

    var body: some View {
        let point = TourLiveStart.full(1), bar = 1.2 * point, step = 2.2 * point, width = 16 * step, tallest = 0.53 * pill
        let last = Int((gone * 8).rounded(.up))
        ZStack(alignment: .leading) {
            ForEach((last - 17)..<last, id: \.self) { i in
                let x = width - (gone * 8 - CGFloat(i)) * step
                let near = min(max(min(x, width - x - bar) / (0.15 * width), 0), 1), room = tallest * (1 - (1 - near) * (1 - near))
                Capsule().frame(width: bar, height: bar + (i < 0 ? 0 : Self.heard[i % Self.heard.count]) * max(room - bar, 0)).offset(x: x)
            }
        }
        .foregroundStyle(Look.voice)
        .animation(.linear(duration: 0.4), value: gone)
        .frame(width: width, height: tallest, alignment: .leading)
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// AirDrop's ring, as far round as what's on its way has come.
@available(macOS 27.3, *)
private struct AirDropRing: View {
    let fraction: Double
    let side: CGFloat

    var body: some View {
        if let ring = AppleDrawing.ring?.applying(CGAffineTransform(scaleX: side / 50, y: side / 50)) {
            let line = StrokeStyle(lineWidth: side * 0.1142, lineCap: .round, lineJoin: .round)
            ZStack {
                ring.stroke(Look.blueTrack, style: line)
                // It's drawn the other way round.
                ring.trimmedPath(from: 1 - fraction, to: 1).stroke(Look.blue, style: line)
            }
            .frame(width: side, height: side)
        } else {
            Ring(fraction: fraction, side: side, line: side * 0.1142, color: Look.blue, track: Look.blueTrack)
        }
    }
}

/// Shazam's sign without its disc, in a square. It swells a little and shrinks again as it listens.
@available(macOS 27.3, *)
private struct ShazamSign: View {
    let side: CGFloat
    /// None of the way to all of it.
    var swollen = 0.0
    var color = Look.shazam

    var body: some View {
        Group {
            if let sign = AppleDrawing.sign {
                sign.applying(CGAffineTransform(scaleX: side / 50, y: side / 50)).fill(color)
            } else {
                Image(systemName: "shazam.logo").resizable().scaledToFit().symbolRenderingMode(.palette).foregroundStyle(color, .clear)
                    .frame(width: side * 1.43, height: side * 1.43)
            }
        }
        .frame(width: side, height: side)
        .scaleEffect(1.02 + 0.04 * swollen, anchor: UnitPoint(x: 0.4993, y: 0.4706))
        .animation(.linear(duration: 0.4), value: swollen)
    }
}

/// What macOS draws in its own pills, from the very files it draws it from, each in 50 points. In them, up is up.
private enum AppleDrawing {
    static let ring = outline(
        "/System/Library/CoreServices/AirDropUI.app/Contents/Resources/airdrop-progress.ca", of: "<CAShapeLayer id=\"progress fill\"",
        placed: CGAffineTransform(a: 0, b: 0.366036, c: 0.366036, d: 0, tx: -10.1108, ty: -10.7163))
    static let sign = outline(
        "/System/Library/PrivateFrameworks/ShazamKitUI.framework/Resources/MicaAssets_macOS/compact-listening.ca", of: "<CAShapeLayer",
        placed: CGAffineTransform(a: 0.34, b: 0, c: 0, d: -0.34, tx: 1.5873, ty: 40.5654))

    /// Nil if macOS no longer has it there.
    private static func outline(_ file: String, of layer: String, placed: CGAffineTransform) -> Path? {
        guard let drawing = try? String(contentsOfFile: file + "/main.caml", encoding: .utf8), let shape = drawing.range(of: layer),
            let start = drawing.range(of: " path=\"", range: shape.upperBound..<drawing.endIndex),
            let end = drawing.range(of: "\"", range: start.upperBound..<drawing.endIndex)
        else { return nil }
        return Path(String(drawing[start.upperBound..<end.lowerBound]))?.applying(placed)
    }
}
