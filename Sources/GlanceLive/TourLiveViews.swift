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
    static let shazamLight = Color(.sRGB, red: 0.02877, green: 0.8483, blue: 0.9337, opacity: 0.632)
    static let shazamLit = Color(.sRGB, red: 0.125, green: 1, blue: 1)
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
        Group {
            // A recording's dot is alone: the room to its right is its other end's.
            if let reel = Reel(state.film, .start, trims: activity.kind != .screenRecording) { reel.spaced(0, activity.kind == .screenRecording ? 12 : 0) } else { content }
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch activity.kind {
        case .playing:
            Picture(data: state.picture, side: Self.full(16), corner: Self.full(3))
                .shadow(color: .black.opacity(0.6), radius: Self.full(3), y: Self.full(1)).spaced(2, 5)
        // As round as the pill's end, 3 points in from it.
        case .call: Caller(name: state.title, side: Self.full(18)).spaced(-3, 0)
        case .timer, .stopwatch: Dial(gone: state.moves.first ?? 0, isTimer: activity.kind == .timer, isStopped: state.stopped != nil).spaced(2, 4)
        case .airDrop: AirDropSign(side: Self.full(18)).spaced(-1, 2)
        case .voiceMemo: Voice(gone: state.moves.first ?? 0, pill: Self.full(24)).spaced(1, 4)
        case .screenRecording:
            // Left of the middle, as macOS's own is: its other end is empty, but has its margins.
            Circle().fill(Look.red).opacity(state.moves.first ?? 1).animation(.linear(duration: 0.75), value: state.moves)
                .frame(width: Self.full(11), height: Self.full(11)).frame(width: Self.full(17)).spaced(0, 12)
        case .recognition: ShazamSign(side: Self.full(14), gone: state.moves.first ?? 0).spaced(0, 6)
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
        Group { if let reel = Reel(state.film, .end) { reel } else { content } }.environment(\.colorScheme, .dark)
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

/// One end of macOS's own pill as Apple's code draws it, played picture by picture. What's in an app's Live Activity goes
/// one way each update, so its pictures are all there from the start, each seen only for as long as it's due, and as they
/// are, a second set waits for the next ones, as the bars' do (`Waveform`).
@available(macOS 27.3, *)
private struct Reel: View {
    enum Side: Int { case start = 1, end }

    private struct Shot {
        var picture: CGImage?
        /// In seconds since the update came. Without either it's never seen, or for good.
        var begins, ends: Double?
    }

    private let film: TourActivity.Film
    private let shots: [Shot]
    private let size: CGSize
    /// What's short of those 3 points, on that side.
    private let short: (edge: Edge.Set, by: CGFloat)

    /// Nil if there's nothing to play. Outside each end of an app's pill macOS leaves 3 points of its own, which its own
    /// pills' don't get, so they're off the pictures' if it `trims` them: what's clear of them, and the rest from beside them.
    init?(_ film: TourActivity.Film?, _ side: Side, trims: Bool = true) {
        guard let film else { return nil }
        var off = 6
        var shots: [Shot] = [], last: Data?
        for n in 0..<film.count {
            let file = try? Data(contentsOf: film.file(n, side: side.rawValue)), at = Double(n * film.step) / TourActivity.Film.rate
            guard let file, file != last, let source = CGImageSourceCreateWithData(file as CFData, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                shots.append(Shot())
                continue
            }
            if let shown = shots.lastIndex(where: { $0.picture != nil }) { shots[shown].ends = at }
            if n == 0 { off = trims ? min(off, Self.margin(picture, side)) : 0 }
            shots.append(
                Shot(picture: picture.cropping(to: CGRect(x: side == .start ? off : 0, y: 0, width: picture.width - off, height: picture.height)), begins: at))
            last = file
        }
        guard let first = shots.lazy.compactMap(\.picture).first else { return nil }
        // Two of its dots a point.
        short = (side == .start ? .leading : .trailing, trims ? TourLiveStart.full(CGFloat(6 - off) / 2) : 0)
        (self.film, self.shots, size) = (film, shots, CGSize(width: TourLiveStart.full(CGFloat(first.width) / 2), height: TourLiveStart.full(CGFloat(first.height) / 2)))
    }

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { set in
                let isOn = film.turn % 2 == set
                ForEach(shots.indices, id: \.self) { n in
                    let shot = shots[n], begins = shot.begins ?? 0
                    Self.image(shot.picture).resizable()
                        .mask { Self.shutter(opens: isOn && shot.begins != nil, at: isOn ? begins > 0 ? begins : nil : Self.stays) }
                        .mask { Self.shutter(opens: !isOn || shot.ends == nil, at: isOn ? shot.ends.map { $0 + Self.stays } : Self.stays * 2) }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .padding(short.edge, -short.by)
        // Or each update would fade from one picture to the next, though it's the same.
        .animation(nil, value: film)
    }

    /// How many of its dots are clear from top to bottom on the outside.
    private static func margin(_ picture: CGImage, _ side: Side) -> Int {
        let dots = NSBitmapImageRep(cgImage: picture), across = side == .start ? Array(0..<dots.pixelsWide) : (0..<dots.pixelsWide).reversed()
        return across.prefix { x in (0..<dots.pixelsHigh).allSatisfy { (dots.colorAt(x: x, y: $0)?.alphaComponent ?? 0) < 0.02 } }.count
    }

    /// Each is still there as the next comes, or there would be a moment with neither. Those of a set that's done are ready
    /// for the next time only once they've gone.
    private static let stays = 0.002

    private static func image(_ picture: CGImage?) -> Image { picture.map { Image(decorative: $0, scale: 2) } ?? Image(size: CGSize(width: 1, height: 1)) { _ in } }

    /// Opens or shuts `at` so many seconds into the update, or at once.
    static func shutter(opens: Bool, at time: Double?) -> some View {
        Rectangle().opacity(opens ? 1 : 0).animation(time.map { .linear(duration: 0.001).delay($0) }, value: opens)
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
                Waveform(state: state, side: 22)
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
            // Or each update would have it fade out and back in, though it's the same.
            .animation(nil, value: state)
    }
}

/// Clock's as macOS's menu bar has it: a timer's ring, emptying as it runs out, with its hand at the end of what's left,
/// or a stopwatch, whose hand goes round once a minute. Stopped, it's dimmed round a pause.
@available(macOS 27.3, *)
private struct Dial: View {
    /// How much of the timer, or how many times round.
    let gone: Double
    let isTimer: Bool
    let isStopped: Bool

    var body: some View {
        let point = TourLiveStart.full(1), line = point * (isTimer ? 2 : 1.5), side = point * (isTimer ? 14 : 13)
        ZStack {
            if isTimer {
                Circle().strokeBorder(Look.orange.opacity(isStopped ? 0.15 : 0.3), lineWidth: line)
                Circle().inset(by: line / 2).trim(from: 0, to: 1 - gone)
                    .stroke(Look.orange.opacity(isStopped ? 0.3 : 1), style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
            } else {
                StopwatchOutline().stroke(Look.orange.opacity(isStopped ? 0.3 : 1), style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
            if isStopped {
                Image(systemName: "pause.fill").font(.system(size: 9 * point, weight: .semibold)).foregroundStyle(Look.orange)
            } else {
                // From a point short of the middle.
                Capsule(style: .continuous).fill(Look.orange).frame(width: line, height: 4 * point).offset(y: -3 * point)
                    .rotationEffect(.degrees((isTimer ? 1 - gone : gone) * 360))
            }
        }
        .frame(width: side, height: side)
        .animation(.easeInOut(duration: 0.25), value: isStopped)
        .animation(.linear(duration: 1), value: gone)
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

/// Six bars of sound as macOS draws its own in a square: each a little wider the taller it is. It takes a reading of the
/// sound twelve times a second and has the bars there in 0.08 seconds. An app's Live Activity changes only every now and
/// then, and what's in it goes one way each time, so five readings come at once, each with bars of its own that show for
/// just as long as it lasts. As those do, a second set waits where the next five are to begin.
@available(macOS 27.3, *)
private struct Waveform: View {
    let state: TourActivity.ContentState
    let side: CGFloat

    private typealias Sound = TourActivity.Sound

    var body: some View {
        let isPlaying = state.stopped == nil
        let inks = isPlaying ? state.colors.map(Look.color) : [.white.opacity(0.37)]
        LinearGradient(
            stops: (0..<Sound.bars).map { .init(color: inks.isEmpty ? .white : inks[$0 % inks.count], location: middle($0) / side) },
            startPoint: .leading, endPoint: .trailing
        )
        .animation(Self.sinks, value: isPlaying)
        .mask {
            ZStack {
                ForEach(0..<2, id: \.self) { set in
                    let isOn = state.sound.turn % 2 == set
                    ForEach(0..<Sound.readings, id: \.self) { reading in
                        let begins = Sound.every * Double(reading)
                        bars(state.sound.heights(isOn ? reading : Sound.readings + reading - 1))
                            .animation(isOn ? isPlaying ? .easeOut(duration: 0.08).delay(begins) : Self.sinks : nil, value: state.sound)
                            .mask { Reel.shutter(opens: isOn && (isPlaying || reading == 0), at: isOn && reading > 0 ? begins : nil) }
                            .mask { Reel.shutter(opens: !isOn || !isPlaying || reading == Sound.readings - 1, at: isOn ? begins + Sound.every : nil) }
                    }
                }
            }
        }
        .frame(width: side, height: side)
    }

    /// What a paused song's do.
    private static let sinks = Animation.timingCurve(0.33, 1, 0.67, 1, duration: 0.9)

    private var widest: CGFloat { side * 7 / 60 }
    private func middle(_ bar: Int) -> CGFloat { widest / 2 + CGFloat(bar) * (side - widest) / CGFloat(Sound.bars - 1) }

    private func bars(_ heights: [Double]) -> some View {
        let dot = side * 5 / 48
        return ZStack {
            ForEach(heights.indices, id: \.self) { i in
                Capsule().frame(width: dot + (widest - dot) * heights[i], height: max(dot, side * heights[i])).offset(x: middle(i) - side / 2)
            }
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

/// A voice as Voice Memos has it in the menu bar: sixteen bars going by from the right, eight a second, each growing as it
/// comes in and shrinking again before it's out.
@available(macOS 27.3, *)
private struct Voice: View {
    /// How many seconds will have been recorded as the next update comes.
    let gone: Double
    /// How tall the pill is.
    let pill: CGFloat

    /// Someone speaking.
    static let heard: [Double] = [0.2, 0.35, 0.7, 0.5, 0.9, 0.6, 0.3, 0.15, 0.4, 0.8, 1, 0.65, 0.45, 0.25, 0.55, 0.85, 0.5, 0.3, 0.2, 0.12]

    private let step = TourLiveStart.full(2.2), thick = TourLiveStart.full(1.2)
    private var width: CGFloat { 16 * step }
    private var tallest: CGFloat { 0.53 * pill }

    var body: some View {
        let last = Int((gone * 8).rounded(.up))
        ZStack {
            // With those that go in this update, and those that come in the next.
            ForEach((last - 21)..<(last + 4), id: \.self, content: bar)
        }
        .foregroundStyle(Look.voice)
        .frame(width: width, height: tallest)
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
    }

    /// It goes by steadily, but grows over the first 0.15 of the way and shrinks over the last, each along part of a
    /// parabola, and it can't go both ways at once: so it's as tall as it gets, and what it's seen through opens and shuts.
    private func bar(_ i: Int) -> some View {
        let every = TourActivity.voiceUpdates, speed = 8 * step, room = 0.15 * width, height = i < 0 ? 0 : Self.heard[i % Self.heard.count] * (tallest - thick)
        // Below this much of the parabola, it's a dot.
        let dotted = room * (1 - (1 - thick / tallest).squareRoot()), takes = (room - dotted) / speed
        let comes = Double(i) / 8 - (gone - every), shrinks = comes + (width - room) / speed, isLeaving = shrinks < every
        let part =
            isLeaving
            ? Stretch(from: (1 / 3, 0), to: (2 / 3, 1 / 3), starts: shrinks, takes: takes)
            : Stretch(from: (1 / 3, 2 / 3), to: (2 / 3, 1), starts: comes + (thick + dotted) / speed, takes: takes)
        return Capsule().frame(width: thick, height: thick + height)
            .offset(x: width - (gone * 8 - CGFloat(i)) * step)
            .animation(.linear(duration: every), value: gone)
            .frame(width: width, height: tallest, alignment: .leading)
            .mask {
                Rectangle().frame(height: thick + height * (isLeaving ? 1 - part.value(at: every) : part.value(at: every)))
                    .animation(part.animation(until: every), value: gone)
            }
    }
}

/// What there is of a timing curve of Apple's in one update: what the next one finds under way would jump.
private struct Stretch {
    let curve: UnitCurve
    /// In seconds since the update came.
    let starts, takes: Double

    init(from: (Double, Double), to: (Double, Double), starts: Double, takes: Double) {
        curve = .bezier(startControlPoint: UnitPoint(x: from.0, y: from.1), endControlPoint: UnitPoint(x: to.0, y: to.1))
        (self.starts, self.takes) = (starts, takes)
    }

    private func part(_ time: Double) -> Double { min(max((time - starts) / takes, 0), 1) }

    /// From nothing to 1.
    func value(at time: Double) -> Double { curve.value(at: part(time)) }

    /// From one value to the next, as steep at either end as the curve is there.
    func animation(until every: Double) -> Animation? {
        let from = max(starts, 0), long = min(starts + takes, every) - from, far = value(at: from + long) - value(at: from)
        guard long > 0, far > 0 else { return nil }
        let steep = long / takes / far / 3
        return .timingCurve(
            1 / 3, curve.velocity(at: part(from)) * steep, 2 / 3, 1 - curve.velocity(at: part(from + long)) * steep, duration: long
        ).delay(from)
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

/// Shazam's sign without its disc, in a square. It swells a little and shrinks again as it listens, each in 1.05 seconds,
/// with a light going along either half of it.
@available(macOS 27.3, *)
private struct ShazamSign: View {
    let side: CGFloat
    /// How many seconds it will have listened for as the next update comes, if it does.
    var gone: Double?
    var color = Look.shazam

    private let every = TourActivity.Sound.lasts

    var body: some View {
        ZStack {
            if let sign = AppleDrawing.sign?.applying(CGAffineTransform(scaleX: side / 50, y: side / 50)) {
                // The light adds to the sign, which nothing in a Live Activity can do as it moves. So it's there as it is
                // around the sign, and again on it, in the color the two come to together.
                if let gone {
                    // Room for it to fade out in: what moves is cut off where the last sharp edge is.
                    Rectangle().fill(.black.opacity(0.01)).padding(-side / 4)
                    lights(gone, isOnSign: false).foregroundStyle(Look.shazamLight)
                }
                sign.fill(color)
                if let gone { lights(gone, isOnSign: true).foregroundStyle(Look.shazamLit).mask { sign } }
            } else {
                Image(systemName: "shazam.logo").resizable().scaledToFit().symbolRenderingMode(.palette).foregroundStyle(color, .clear)
                    .frame(width: side * 1.43, height: side * 1.43)
            }
        }
        .frame(width: side, height: side)
        .scaleEffect(1.04 - 0.02 * cos((gone ?? 0) / 1.05333 * .pi), anchor: UnitPoint(x: 0.4993, y: 0.4706))
        .animation(.linear(duration: every), value: gone)
    }

    private func lights(_ gone: Double, isOnSign: Bool) -> some View {
        let point = side / 150
        return ZStack {
            // On the sign the sharp ones are there twice, or it wouldn't get as bright.
            ForEach(0..<(isOnSign ? 2 : 1), id: \.self) { _ in
                ZStack { ForEach(0..<2, id: \.self) { light($0, gone) } }.blur(radius: 5.99057 * point)
            }
            ZStack { light(0, gone) }.blur(radius: 16.7835 * point)
            ZStack { light(1, gone) }.blur(radius: 22.2166 * point)
        }
    }

    /// What goes along one half: the light under way, and the one after it if that's to begin in the next update.
    private func light(_ half: Int, _ gone: Double) -> some View {
        let takes = 1.00333 / 0.7, now = gone - every + Double(half) * 0.5 / 0.7, first = Int((now / takes).rounded(.down))
        let turn = half == 0 ? CGAffineTransform.identity : CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 49.263, ty: 50.7262)
        let path = (AppleDrawing.light ?? Path()).applying(turn.concatenating(CGAffineTransform(scaleX: side / 50, y: side / 50)))
        let rounds = (first..<first + 2).filter { Double($0) * takes - now < 2 * every }
        return ForEach(rounds, id: \.self) { light(path, starts: Double($0) * takes - now, takes: takes) }
    }

    /// One light: it draws itself along the path, then goes after its own end.
    private func light(_ path: Path, starts: Double, takes: Double) -> some View {
        let head = Stretch(from: (0.25, 0.25), to: (0.36111, 0.99784), starts: starts, takes: takes * 0.627907)
        let tail = Stretch(from: (0.51147, 0.0021552), to: (0.6055, 0.99784), starts: starts, takes: takes)
        let isFading = starts + takes * 0.887043 < every
        let fade = Stretch(
            from: (1 / 3, 1 / 3), to: (2 / 3, 2 / 3), starts: isFading ? starts + takes * 0.887043 : starts, takes: takes * (isFading ? 0.112957 : 0.209302))
        let line = StrokeStyle(lineWidth: 11.0387 / 3 * side / 50, lineCap: .round, lineJoin: .round)
        return path.trim(from: 0, to: head.value(at: every)).stroke(style: line)
            .animation(head.animation(until: every), value: gone)
            .mask { path.trim(from: tail.value(at: every), to: 1).stroke(style: line).animation(tail.animation(until: every), value: gone) }
            .mask {
                Rectangle().scale(2).opacity(isFading ? 1 - fade.value(at: every) : fade.value(at: every))
                    .animation(fade.animation(until: every), value: gone)
            }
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
    /// The light's way along its lower half. The upper one's is the same, turned half round.
    static let light = outline(
        "/System/Library/PrivateFrameworks/ShazamKitUI.framework/Resources/MicaAssets_macOS/compact-listening.ca", of: "<CAShapeLayer lineCap",
        placed: CGAffineTransform(a: 1 / 3.0, b: 0, c: 0, d: -1 / 3.0, tx: -0.8685, ty: 49.3631))

    /// Nil if macOS no longer has it there.
    private static func outline(_ file: String, of layer: String, placed: CGAffineTransform) -> Path? {
        guard let drawing = try? String(contentsOfFile: file + "/main.caml", encoding: .utf8), let shape = drawing.range(of: layer),
            let start = drawing.range(of: " path=\"", range: shape.upperBound..<drawing.endIndex),
            let end = drawing.range(of: "\"", range: start.upperBound..<drawing.endIndex)
        else { return nil }
        return Path(String(drawing[start.upperBound..<end.lowerBound]))?.applying(placed)
    }
}
