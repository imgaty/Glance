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
    /// Clock's, AirDrop's, Shazam's and a recording's own colors.
    static let orange = Color(.sRGB, red: 0xFD / 255, green: 0x95 / 255, blue: 0)
    static let blue = Color(.displayP3, red: 0x45 / 255, green: 0x98 / 255, blue: 0xF8 / 255)
    static let blueTrack = Color(.displayP3, red: 0x11 / 255, green: 0x31 / 255, blue: 0x6A / 255)
    static let shazam = Color(.sRGB, red: 0, green: 0x88 / 255, blue: 1)
    static let shazamDisc = Color(.sRGB, red: 0, green: 117 / 255, blue: 237 / 255)
    /// A new shortcut's.
    static let shortcut = Color(.sRGB, red: 0.359223, green: 0.754126, blue: 0.918736)
    static let red = Color(.sRGB, red: 1, green: 66 / 255, blue: 69 / 255)
    static let caller = [(0x94, 0x60, 0xF0), (0x7C, 0x9D, 0xE2), (0x78, 0xDD, 0xD5)].map { Color(.displayP3, red: $0.0 / 255, green: $0.1 / 255, blue: $0.2 / 255) }

    static func color(_ rgb: UInt32) -> Color {
        Color(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

/// What's at the left of the pill. macOS draws what's in one at four fifths of its size, and leaves out an end that's
/// under 12 points wide then: `full` is as large as it's to be seen, in at least as much room.
@available(macOS 27.3, *)
struct TourLiveStart: View {
    let activity: TourActivity
    let state: TourActivity.ContentState

    static func full(_ side: CGFloat) -> CGFloat { side / 0.8 }

    var body: some View {
        Group {
            switch activity.kind {
            case .playing: Picture(data: state.picture, side: Self.full(16), corner: Self.full(2))
            case .call: Caller(name: state.title, side: Self.full(16))
            case .timer: Dial(left: 1 - state.elapsed() / max(state.length, 1), side: Self.full(14))
            case .stopwatch: Dial(left: nil, turned: state.moves.first ?? 0, side: Self.full(14))
            case .airDrop: PrivateSymbol(name: "airdrop", size: Self.full(13)).foregroundStyle(Look.blue)
            case .voiceMemo: Image(systemName: "mic.fill").font(.system(size: Self.full(13))).foregroundStyle(.orange)
            case .screenRecording: Circle().fill(Look.red).frame(width: Self.full(11.2), height: Self.full(11.2))
            case .recognition: ShazamSign(side: Self.full(14))
            case .shortcut: Picture(data: state.picture, side: Self.full(16), corner: Self.full(16 * 0.27))
            }
        }
        .frame(minWidth: Self.full(12.5))
    }
}

/// What's at the right of it.
@available(macOS 27.3, *)
struct TourLiveEnd: View {
    let activity: TourActivity
    let state: TourActivity.ContentState

    private func full(_ side: CGFloat) -> CGFloat { TourLiveStart.full(side) }

    var body: some View {
        switch activity.kind {
        case .playing, .recognition:
            Bars(heights: state.moves, colors: activity.kind == .playing ? state.colors : [0x0088FF], size: CGSize(width: full(16), height: full(14)))
        case .call:
            Image(systemName: "phone.down.fill").font(.system(size: full(9))).foregroundStyle(.white.opacity(0.55)).frame(minWidth: full(12.5))
        case .timer, .stopwatch:
            Clock(activity: activity, state: state).font(.system(size: full(13), weight: .medium).monospacedDigit()).foregroundStyle(Look.orange)
        case .airDrop: Ring(fraction: 0.35, side: full(14), line: full(2.2), color: Look.blue, track: Look.blueTrack)
        case .shortcut: Ring(fraction: 0.4, side: full(16), line: full(2.2), color: Look.shortcut)
        case .voiceMemo, .screenRecording: EmptyView()
        }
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
                PrivateSymbol(name: "airdrop", size: 26).foregroundStyle(Look.blue).frame(width: 36)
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
                if activity.kind == .voiceMemo { Bars(heights: Self.voice, colors: [0xFF4245], size: CGSize(width: 84, height: 26)) }
                Press(.stop, "stop.fill", ink: Look.red, fill: Look.red.opacity(0.28))
            }
        case .recognition:
            row {
                ZStack {
                    Circle().fill(Look.shazamDisc)
                    ShazamSign(side: 24, color: .white)
                }
                .frame(width: 36, height: 36)
                words
            } end: {
                Bars(heights: state.moves, colors: [0x0088FF], size: CGSize(width: 24, height: 22))
            }
        }
    }

    /// Someone speaking.
    private static let voice: [Double] = [0.2, 0.35, 0.7, 0.5, 0.9, 0.6, 0.3, 0.15, 0.4, 0.8, 1, 0.65, 0.45, 0.25, 0.55, 0.85, 0.5, 0.3, 0.2, 0.12]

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
                Bars(heights: state.moves, colors: state.colors, size: CGSize(width: 22, height: 19))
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

/// A timer's ring, emptying as it runs out, or a stopwatch's, whose hand goes round once a minute.
@available(macOS 27.3, *)
private struct Dial: View {
    let left: Double?
    var turned = 0.0
    let side: CGFloat

    var body: some View {
        let h = side / 0.573, line = h * 0.064, hand = h * 0.0684, isTimer = left != nil
        let from = h * (isTimer ? 0.0457 : 0.0194), to = h * 0.1888, stem = h * 0.3515 - side / 2 + line * 0.8
        ZStack {
            Circle().stroke(Look.orange.opacity(isTimer ? 0.3 : 1), lineWidth: line).padding(line / 2)
            if let left {
                Circle().trim(from: 0, to: left).stroke(Look.orange, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
                    .padding(line / 2)
            } else {
                ForEach([0.0, 45], id: \.self) { degrees in
                    UnevenRoundedRectangle(topLeadingRadius: hand * 0.484, topTrailingRadius: hand * 0.484, style: .continuous)
                        .fill(Look.orange).frame(width: hand, height: stem).offset(y: -h * 0.3515 + stem / 2).rotationEffect(.degrees(degrees))
                }
            }
            RoundedRectangle(cornerRadius: hand * 0.484, style: .continuous)
                .fill(Look.orange).frame(width: hand, height: to - from).offset(y: -(from + to) / 2)
                .rotationEffect(.degrees((left ?? turned) * 360))
                .animation(.linear(duration: 1), value: turned)
        }
        .frame(width: side, height: side)
        .offset(y: isTimer ? 0 : (h * 0.3515 - side / 2) / 2)
        .environment(\.layoutDirection, .leftToRight)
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

/// A caller's initials, as Contacts draws them.
@available(macOS 27.3, *)
private struct Caller: View {
    let name: String
    let side: CGFloat

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: Look.caller, startPoint: .top, endPoint: .bottom))
            .overlay { Text(name.split(separator: " ").compactMap(\.first).map(String.init).joined()).font(.system(size: side * 0.5, design: .serif)).foregroundStyle(.white) }
            .frame(width: side, height: side)
    }
}

/// Shazam's sign without its disc, `side` tall.
@available(macOS 27.3, *)
private struct ShazamSign: View {
    let side: CGFloat
    var color = Look.shazam

    var body: some View {
        Image(systemName: "shazam.logo").resizable().scaledToFit().symbolRenderingMode(.palette).foregroundStyle(color, .clear)
            .frame(width: side / 0.59, height: side / 0.59).frame(width: side, height: side)
    }
}

/// One Apple keeps out of the public list, by its private name.
@available(macOS 27.3, *)
private struct PrivateSymbol: View {
    let name: String
    let size: CGFloat

    var body: some View {
        if let image { Image(nsImage: image).renderingMode(.template) } else { Image(systemName: "dot.radiowaves.up.forward").font(.system(size: size)) }
    }

    private var image: NSImage? {
        let selector = NSSelectorFromString("imageWithPrivateSystemSymbolName:accessibilityDescription:"), images = NSImage.self as AnyObject
        guard images.responds(to: selector) else { return nil }
        return (images.perform(selector, with: name, with: nil)?.takeUnretainedValue() as? NSImage)?.withSymbolConfiguration(.init(pointSize: size, weight: .medium))
    }
}
