//
//  TimerViews.swift
//  Glance
//
//  Created by Gaty on 18/10/2026.
//

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The Timer as the iPhone draws it in the Dynamic Island, measured from it, by the island's
/// height: beside the camera, a ring emptying as the time runs out, and the minutes left; opened,
/// round buttons to pause and to cancel it beside its name and the time left, large; done, its name
/// beside buttons to start it again and to stop it. The opened and the done ones are as tall as the
/// iPhone's, more than twice the notch.
enum TimerLayout {
    // Beside the camera, to the numbers in Clock's own files (ClockAngel's timer-compact-left.ca and
    // stopwatch-compact-asset.ca, macOS 27.3), 22 points across in the island's 36.67.
    static let ring: CGFloat = 0.573
    static let ringLine: CGFloat = 0.064
    /// The hand, a little wider than the ring's line, from and to how far out from its middle; the
    /// stopwatch's starts nearer the middle.
    static let handFrom: CGFloat = 0.0457
    static let stopwatchHandFrom: CGFloat = 0.0194
    static let handTo: CGFloat = 0.1888
    static let hand: CGFloat = 0.0684
    /// How far out the stopwatch's crown and button end, from under the ring's line.
    static let crownTo: CGFloat = 0.3515
    /// How round their ends are, by their width.
    static let handCorner: CGFloat = 0.484
    // Opened, and done.
    static let tall: CGFloat = 2.4
    static let buttonGap: CGFloat = 0.23
    static let time: CGFloat = 0.9375
    /// Digits sit short of their line's end: how far out brings them as far from the end as the
    /// buttons are from theirs.
    static let timeBearing: CGFloat = 0.057
    /// Clock's orange, measured, for the timer and the stopwatch alike.
    static let ink = Color(.sRGB, red: 0xFD / 255, green: 0x95 / 255, blue: 0)
    // The stopwatch opened.
    static let stopwatchPauseBar = CGSize(width: 0.171, height: 0.571)
    static let stopwatchPauseGap: CGFloat = 0.076
    static let stopwatchTracking: CGFloat = -0.018
    static let stopwatchPauseFill = Color(.sRGB, red: 0x40 / 255, green: 0x25 / 255, blue: 0x0C / 255)
    static let stopwatchResetFill = Color(.sRGB, red: 0x3B / 255, green: 0x3B / 255, blue: 0x3D / 255)
    /// How long a timer's name runs, once it's done, before it's cut short.
    static let titleLimit: CGFloat = 4
    // Done, as the iPhone's Timer: its name, large.
    /// Opened and done, as tall as the iPhone's, for a notch this tall.
    static func tallHeight(_ h: CGFloat) -> CGFloat { (h * tall).rounded() }
    /// The iPhone's island opened to most activities, 84 points to its 36.67 at rest: AirDrop,
    /// Focus, a recording, a call.
    static func rowHeight(_ h: CGFloat) -> CGFloat { (h * 84 / 36.67).rounded() }
    /// Opened and done, how far in from its end each side sits: the iPhone's 17 points.
    static func buttonEdge(_ h: CGFloat) -> CGFloat { circleEdge(h) }
    /// What stands at the ends, round buttons and pictures alike: the iPhone's 50 points.
    static func content(_ h: CGFloat) -> CGFloat { circle(h) }

    // As iOS 27's Clock lays its opened and done rows, by the island's 36.67-point height,
    // measured from the simulator and fitted glyph by glyph: round buttons 50 across, 17 from the
    // end and 8 apart; the time 41-point light with even digits, its ink 31.3 from its end, its name
    // 17-point medium 10 before it; done, the name 30-point medium 34 in.
    static func circle(_ h: CGFloat) -> CGFloat { h * 50 / 36.67 }
    static func circleEdge(_ h: CGFloat) -> CGFloat { h * 17 / 36.67 }
    static func circleGap(_ h: CGFloat) -> CGFloat { h * 8 / 36.67 }
    static func timeSize(_ h: CGFloat) -> CGFloat { h * 41 / 36.67 }
    static func timeFont(_ h: CGFloat) -> Font { .system(size: timeSize(h), weight: .light).monospacedDigit() }
    static func timeNSFont(_ h: CGFloat) -> NSFont { .monospacedDigitSystemFont(ofSize: timeSize(h), weight: .light) }
    static func labelSize(_ h: CGFloat) -> CGFloat { h * 17 / 36.67 }
    static func labelGap(_ h: CGFloat) -> CGFloat { h * 10 / 36.67 }
    static func doneSize(_ h: CGFloat) -> CGFloat { h * 30 / 36.67 }
    /// The Stopwatch's, measured from the iPhone's (the simulator doesn't show it): its buttons 1.43 of
    /// the notch's height and 0.29 apart; its time 0.94 tall, semibold, a little tightened.
    static func stopwatchCircle(_ h: CGFloat) -> CGFloat { h * 1.429 }
    static func stopwatchCircleGap(_ h: CGFloat) -> CGFloat { h * 0.286 }
    static func stopwatchFont(_ h: CGFloat) -> Font { .system(size: h * TimerLayout.time, weight: .semibold).monospacedDigit() }
    static func stopwatchNSFont(_ h: CGFloat) -> NSFont { .monospacedDigitSystemFont(ofSize: h * TimerLayout.time, weight: .semibold) }

    // Inside the round buttons.
    static let pauseBar = CGSize(width: 0.19, height: 0.6)
    static let pauseGap: CGFloat = 0.09
    static let cross: CGFloat = 0.509
    static let crossLine: CGFloat = 0.09
}

/// The time left as a ring, as the iPhone's Timer shows it beside the camera: full when it starts,
/// emptying back toward the top as the time goes, what's gone dimmed, a hand where what's left ends.
struct TimerRing: View {
    let state: NotchTimer.State
    /// The notch's height, which it's measured by.
    let height: CGFloat
    /// A preview can exercise this appearance without changing the Mac's setting.
    var reduceMotionOverride: Bool? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionReduced: Bool { reduceMotionOverride ?? reduceMotion }

    var body: some View {
        let line = height * TimerLayout.ringLine
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let left = state.total > 0 ? min(max(state.left(at: context.date) / state.total, 0), 1) : 0
            ZStack {
                Circle().stroke(TimerLayout.ink.opacity(0.3), lineWidth: line)
                Circle()
                    .trim(from: 0, to: left)
                    .stroke(TimerLayout.ink, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                ClockHand(height: height)
                    .rotationEffect(.degrees(left * 360))
            }
            .padding(line / 2)
            .animation(motionReduced ? nil : .linear(duration: 0.5), value: left)
        }
        .frame(width: height * TimerLayout.ring, height: height * TimerLayout.ring)
        // A clock goes the same way round whichever way the words read.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// The timer's hand or the stopwatch's, straight up from the middle of its ring.
private struct ClockHand: View {
    let height: CGFloat
    var from = TimerLayout.handFrom

    var body: some View {
        let width = height * TimerLayout.hand
        RoundedRectangle(cornerRadius: width * TimerLayout.handCorner, style: .continuous)
            .fill(TimerLayout.ink)
            .frame(width: width, height: height * (TimerLayout.handTo - from))
            .offset(y: -height * (from + TimerLayout.handTo) / 2)
    }
}

/// What the notch opens to beside the camera: Clock's timer, or its stopwatch.
enum ClockShown: Equatable {
    case timer(NotchTimer.State)
    case stopwatch(Stopwatch)

    var isRunning: Bool {
        switch self {
        case .timer(let state): state.isRunning
        case .stopwatch(let watch): watch.isRunning
        }
    }

    /// A timer's digits roll down as they change; the stopwatch's, up.
    var countsDown: Bool {
        if case .timer = self { return true }
        return false
    }

    /// The time as it reads at a moment: what's left of the timer; what's on the stopwatch, to the
    /// hundredth.
    func reading(at date: Date = .now) -> String {
        switch self {
        case .timer(let state): NotchTimer.format(state.left(at: date))
        case .stopwatch(let watch): Stopwatch.format(watch.elapsed(at: date), hundredths: true)
        }
    }
}

/// The stopwatch beside the camera, where a timer's ring sits, as the iPhone draws it: a ring the
/// timer's size, its crown on top and its button beside it, and a hand going round once a minute.
struct StopwatchMark: View {
    let watch: Stopwatch
    let height: CGFloat
    /// The time reading keeps updating; only the decorative hand stops moving.
    var reduceMotionOverride: Bool? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionReduced: Bool { reduceMotionOverride ?? reduceMotion }

    var body: some View {
        let line = height * TimerLayout.ringLine
        let side = height * TimerLayout.ring
        // The crown and its button, from under the ring's line to past it, round only at that end.
        let stem = height * TimerLayout.crownTo - side / 2 + line * 0.8, width = height * TimerLayout.hand
        let round = width * TimerLayout.handCorner
        Beating(every: 1.0 / 30, paused: motionReduced || !watch.isRunning) { now in
            let second = watch.elapsed(at: now).truncatingRemainder(dividingBy: 60)
            ZStack {
                ZStack {
                    Circle().stroke(TimerLayout.ink, lineWidth: line).padding(line / 2)
                    ForEach([0.0, 45], id: \.self) { degrees in
                        UnevenRoundedRectangle(topLeadingRadius: round, topTrailingRadius: round, style: .continuous)
                            .fill(TimerLayout.ink)
                            .frame(width: width, height: stem)
                            .offset(y: -height * TimerLayout.crownTo + stem / 2)
                            .rotationEffect(.degrees(degrees))
                    }
                }
                .opacity(watch.isRunning ? 1 : 0.460716)
                ClockHand(height: height, from: TimerLayout.stopwatchHandFrom)
                    .rotationEffect(.degrees(second / 60 * 360))
                    .opacity(watch.isRunning ? 1 : 0)
                pausedMark(side: side)
                    .opacity(watch.isRunning ? 0 : 1)
            }
            .frame(width: side, height: side)
        }
        // Its crown stands out at the top alone: lowered by half of that, all of it is centered.
        .offset(y: (height * TimerLayout.crownTo - side / 2) / 2)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    /// ClockAngel's stopwatch-compact-asset.ca paused state: the hand disappears and two bright
    /// bars remain inside the dimmed ring. Its 150-unit drawing is scaled to our existing ring.
    private func pausedMark(side: CGFloat) -> some View {
        let scale = side / (135 * 0.423 * 2.596)
        return HStack(spacing: 14.2782 * scale) {
            ForEach(0..<2, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 7.3 * scale, style: .continuous)
                    .fill(Color(.sRGB, red: 0.9993, green: 0.6943, blue: 0.2115))
                    .frame(width: 21.7218 * scale, height: 58.7535 * scale)
            }
        }
    }
}

/// The stopwatch's time as the iPhone shows it beside the camera: to the second, its hundredths
/// small and raised after it, 0:09⁷¹.
struct StopwatchReading: View {
    let watch: Stopwatch
    let size: CGFloat

    var body: some View {
        Beating(every: 1.0 / 30, paused: !watch.isRunning) { now in
            let elapsed = watch.elapsed(at: now)
            HStack(alignment: .firstTextBaseline, spacing: size * StopwatchReading.gap) {
                Text(Stopwatch.format(elapsed))
                    .font(.system(size: size, weight: .semibold).monospacedDigit())
                Text(Stopwatch.hundredths(elapsed))
                    .font(.system(size: size * StopwatchReading.share(size), weight: .semibold).monospacedDigit())
                    .baselineOffset(StopwatchReading.raised(size))
            }
        }
    }

    /// The hundredths a little under two thirds the seconds' size, level with their tops, just apart
    /// from them.
    static let small: CGFloat = 0.64
    static let gap: CGFloat = 0.06

    /// How far above the seconds' baseline, for the tops of the two to be level.
    static func raised(_ size: CGFloat) -> CGFloat {
        NSFont.systemFont(ofSize: size, weight: .semibold).capHeight * (1 - share(size))
    }

    /// The hundredths' share of the seconds' size, but never under the Mac's smallest text.
    static func share(_ size: CGFloat) -> CGFloat { max(small, smallest / max(size, 1)) }
    static let smallest: CGFloat = 10

    /// As wide as it reads with its widest digits.
    @MainActor
    static func width(_ elapsed: TimeInterval, size: CGFloat) -> CGFloat {
        let shown = Stopwatch.format(elapsed).replacingOccurrences(of: "[0-9]", with: "0", options: .regularExpression)
        func measure(_ text: String, _ size: CGFloat) -> CGFloat {
            ceil((text as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)]).width)
        }
        return measure(shown, size) + size * gap + measure("00", size * share(size)) + 1
    }
}

/// Clock's controls, replaceable in an isolated preview without changing a real timer or stopwatch.
@MainActor
struct ClockActions {
    /// Nil follows Clock's observed permission; previews can show either state without a prompt.
    var canControl: Bool? = nil
    /// Nil follows Clock; an isolated view can show a pending or failed repeat.
    var repeatState: ClockActivity.RepeatState? = nil
    var toggleTimer: () -> Void = { ClockActivity.shared.toggleTimer() }
    var cancelTimer: () -> Void = { ClockActivity.shared.cancelTimer() }
    var repeatTimer: () -> Void = { ClockActivity.shared.repeatTimer() }
    var dismissRing: () -> Void = { ClockActivity.shared.dismissRing() }
    var startStopStopwatch: () -> Void = { ClockActivity.shared.startStopStopwatch() }
    var resetStopwatch: () -> Void = { ClockActivity.shared.resetStopwatch() }
}

/// Opened to a timer, as the iPhone's Timer expands, as tall: round buttons to pause or go on and to
/// cancel left of the camera, the time left, large, right of it, its name under the camera, as the
/// player's title sits under it. Opened to the stopwatch, as the iPhone's: its buttons to stop it and
/// to start it over, or, stopped, to start it and to reset it, and its time alone, to the hundredth.
/// Each side at its end, as far in from it as from the top and bottom; the notch only as wide as the wider side needs, for the time as it reads now. They're Clock's, pressed through Clock (see `ClockActivity`); without
/// Accessibility, the buttons are dimmed, and a press asks for it.
struct ExpandedTimerView: View {
    let shown: ClockShown
    /// Its name beside the time: Timer, the label Clock's timer was given, or Stopwatch.
    var name = String(localized: "Timer")
    let restingHeight: CGFloat
    /// The camera housing's width, which the row goes either side of.
    let camera: CGFloat
    /// Its own width (see `width(for:name:restingHeight:camera:at:)`), which changes as the time
    /// loses or gains a digit.
    let width: CGFloat
    /// The notch is open to it.
    var revealed = true
    /// How wide the notch is closed, if it shows beside the camera there, and grows out of that.
    var closedWidth: CGFloat? = nil
    /// How far below its middle at rest the closed notch's middle was, swollen under the pointer.
    var closedDrop: CGFloat = 0
    /// A preview can exercise this appearance without changing the Mac's setting.
    var reduceMotionOverride: Bool? = nil
    var actions = ClockActions()
    @ObservedObject private var clock = ClockActivity.shared
    @Environment(\.trailingGrows) private var trailingGrows
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionReduced: Bool { reduceMotionOverride ?? reduceMotion }
    private var canControl: Bool { actions.canControl ?? clock.canControl }

    var body: some View {
        let h = restingHeight
        // The buttons at the left end, the time at the right, the time's name under the camera; to
        // spare, beside the camera.
        let side = max((width - camera) / 2, 0)
        let out = revealed
        let rise = (h - Self.height(for: shown, restingHeight: h)) / 2 + closedDrop
        let spread = ((closedWidth ?? width) - width) / 2
        let timeFrom = CGSize(width: spread - LiveActivityView.textEdge(restingHeight: h) + Self.timeEdge(shown, h), height: rise)
        let ringFrom = CGSize(width: SystemActivityView.ringEdge(h) - TimerLayout.circleEdge(h) - spread, height: rise)
        let small = LiveActivityView.textSize(for: h) / TimerLayout.timeSize(h)
        HStack(spacing: 0) {
            buttons(h)
                .modifier(GrowsOut(out: out || closedWidth == nil, scale: TimerLayout.ring / Self.circle(shown, h) * h, anchor: .leading, from: ringFrom))
                .modifier(IslandReveal(hidden: !revealed))
                .padding(.leading, TimerLayout.circleEdge(h))
                .frame(width: side, alignment: .leading)
            Color.clear.frame(width: camera)
            time(h)
                .modifier(GrowsOut(out: out || closedWidth == nil || !trailingGrows, scale: small, anchor: .trailing, from: timeFrom))
                .modifier(IslandReveal(hidden: !revealed))
                .padding(.trailing, Self.timeEdge(shown, h))
                .frame(width: side, alignment: .trailing)
        }
        // In the middle of its height, as the iPhone's is.
        .frame(height: TimerLayout.content(h))
        .frame(maxHeight: .infinity)
    }

    /// Pause or go on, and cancel; or start or stop, and start over or reset.
    private func buttons(_ h: CGFloat) -> some View {
        let running = shown.isRunning
        let stopwatch = { if case .stopwatch = shown { return true } else { return false } }()
        return HStack(spacing: stopwatch ? TimerLayout.stopwatchCircleGap(h) : TimerLayout.circleGap(h)) {
            IslandCircleButton(
                control: .activityFirst, height: h, tint: TimerLayout.ink,
                label: running ? (stopwatch ? String(localized: "Stop") : String(localized: "Pause")) : (stopwatch ? String(localized: "Start") : String(localized: "Resume")),
                fill: stopwatch ? TimerLayout.stopwatchPauseFill : nil, side: Self.circle(shown, h)
            ) {
                stopwatch ? actions.startStopStopwatch() : actions.toggleTimer()
            } glyph: {
                if running {
                    PauseGlyph(height: h, stopwatch: stopwatch)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: h * 0.62, weight: .bold))
                        .foregroundStyle(TimerLayout.ink)
                }
            }
            IslandCircleButton(
                control: .activitySecond, height: h, tint: .white, label: stopwatch ? (running ? String(localized: "Restart") : String(localized: "Reset")) : String(localized: "Cancel"),
                fill: stopwatch ? TimerLayout.stopwatchResetFill : nil, side: Self.circle(shown, h)
            ) {
                stopwatch ? actions.resetStopwatch() : actions.cancelTimer()
            } glyph: {
                // Running, it starts over: round again.
                if stopwatch, running {
                    ResetArrow(height: h)
                } else {
                    CrossGlyph(height: h)
                }
            }
        }
        .opacity(canControl ? 1 : 0.45)
        .accessibilityHint(canControl ? "" : String(localized: "Needs Accessibility"))
    }

    /// The time, large, its name small before it, on one line: under the camera, beside it, as far
    /// as the camera's far side.
    private func time(_ h: CGFloat) -> some View {
        let room = camera + LiveActivityView.cameraGap - TimerLayout.labelGap(h)
        let ticking: Bool = { if case .stopwatch(let watch) = shown { return watch.isRunning } else { return false } }()
        return Group {
            if case .stopwatch = shown {
                // Alone, to the hundredth, as Clock's own counts, while it runs.
                Beating(every: 1.0 / 30, paused: !ticking) { now in
                    Text(shown.reading(at: now))
                        .font(TimerLayout.stopwatchFont(h))
                        .tracking(h * TimerLayout.stopwatchTracking)
                }
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    Text(shown.reading(at: context.date))
                        .font(TimerLayout.timeFont(h))
                        .contentTransition(motionReduced ? .identity : .numericText(countsDown: true))
                        .animation(motionReduced ? nil : .snappy, value: shown.reading(at: context.date))
                }
            }
        }
        .overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
            if case .timer = shown {
                let label = max(min(Self.titleWidth(name, h), room), 0)
                Text(name)
                    .font(IslandType.font(TimerLayout.labelSize(h), weight: .medium, restingHeight: h))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: label, alignment: .trailing)
                    // Its end just before the time's start.
                    .offset(x: -(label + TimerLayout.labelGap(h)))
                    .modifier(IslandReveal(hidden: !revealed))
            }
        }
        .foregroundStyle(TimerLayout.ink)
        .fixedSize()
    }

    private static func isStopwatch(_ shown: ClockShown) -> Bool {
        if case .stopwatch = shown { return true }
        return false
    }

    /// Either side of the camera, as wide as the wider of the buttons and the time needs, each from
    /// its end. For the time as it reads then: it narrows or widens as it loses or gains a digit.
    @MainActor
    static func width(for shown: ClockShown, name: String = String(localized: "Timer"), restingHeight h: CGFloat, camera: CGFloat, at date: Date = .now) -> CGFloat {
        let gap = isStopwatch(shown) ? TimerLayout.stopwatchCircleGap(h) : TimerLayout.circleGap(h)
        let buttons = TimerLayout.circleEdge(h) + circle(shown, h) * 2 + gap
        let time = timeWidth(shown, h, at: date) + timeEdge(shown, h)
        return camera + 2 * (max(buttons, time) + LiveActivityView.cameraGap)
    }

    /// How tall it opens: the buttons with as much room above and below as from the left end, and
    /// the time as far from the right one (the user, 2026-11-28: the padding "consistent all around").
    static func height(for shown: ClockShown, restingHeight h: CGFloat) -> CGFloat {
        (circle(shown, h) + 2 * TimerLayout.circleEdge(h)).rounded()
    }

    /// The round buttons' side: the Timer's or the Stopwatch's.
    static func circle(_ shown: ClockShown, _ h: CGFloat) -> CGFloat {
        isStopwatch(shown) ? TimerLayout.stopwatchCircle(h) : TimerLayout.circle(h)
    }

    /// From the right end to the time's frame: its ink as far in as the buttons are from the left
    /// end, less the room after a digit; the Stopwatch's less its digits' bearing.
    static func timeEdge(_ shown: ClockShown, _ h: CGFloat) -> CGFloat {
        if isStopwatch(shown) { return TimerLayout.circleEdge(h) - h * TimerLayout.timeBearing }
        let font = TimerLayout.timeNSFont(h)
        var glyph = CGGlyph(0)
        var zero = UniChar(48)
        CTFontGetGlyphsForCharacters(font, &zero, &glyph, 1)
        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        let ink = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1)
        return TimerLayout.circleEdge(h) - (advance.width - ink.maxX)
    }

    /// The time as it reads then, its digits all as wide as each other.
    @MainActor
    private static func timeWidth(_ shown: ClockShown, _ h: CGFloat, at date: Date = .now) -> CGFloat {
        let reading = shown.reading(at: date).replacingOccurrences(of: "[0-9]", with: "0", options: .regularExpression)
        let font = isStopwatch(shown) ? TimerLayout.stopwatchNSFont(h) : TimerLayout.timeNSFont(h)
        let tracking = isStopwatch(shown) ? CGFloat(reading.count) * h * TimerLayout.stopwatchTracking : 0
        return ceil((reading as NSString).size(withAttributes: [.font: font]).width + tracking) + 2
    }

    @MainActor
    private static func titleWidth(_ name: String, _ h: CGFloat) -> CGFloat {
        ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: TimerLayout.labelSize(h), weight: .medium)]).width) + 1
    }
}

/// Something in an activity opened that grows out of where it shows beside the camera, as the cover
/// and the waveform do, on the notch's own spring: from there, at that size, to its place.
struct GrowsOut: ViewModifier {
    /// In its place in the open notch.
    let out: Bool
    /// Its size beside the camera, by its size here.
    let scale: CGFloat
    let anchor: UnitPoint
    /// Where it shows beside the camera, from its place here.
    let from: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(out || reduceMotion ? 1 : scale, anchor: anchor)
            .offset(out || reduceMotion ? .zero : from)
    }
}

/// What shows only in the open notch, as the Dynamic Island's expanded activities show it: out of a
/// blur and faded in on the island's own curves, measured from it, and a little smaller at first,
/// growing on the notch's expansion spring, so it rides out with it rather than fading in
/// where it ends up. Closing, it blurs away as fast as the wings' do, shrinking back. With Reduce
/// Motion on, it only fades.
struct IslandReveal: ViewModifier {
    let hidden: Bool
    var closing: Animation = IslandMotion.fold
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandExpansionMotion) private var expansionMotion

    /// How large it starts, by its size.
    static let start: CGFloat = 0.86

    func body(content: Content) -> some View {
        content
            .islandFade(!hidden)
            .animation(hidden ? closing : expansionMotion) { $0.scaleEffect(hidden && !reduceMotion ? Self.start : 1) }
    }
}

/// A shared glyph's closed position when its activity lives in the detached bubble.
private struct ActivityBubbleCenterKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var activityBubbleCenter: CGFloat? {
        get { self[ActivityBubbleCenterKey.self] }
        set { self[ActivityBubbleCenterKey.self] = newValue }
    }
}

/// A timer that's done, as the iPhone's Timer says so in the Dynamic Island, taller than the notch:
/// its name, large, and round buttons to start it again and to stop it. The closed notch hands
/// them its clicks by where they are (see `AlertButtonFrames`).
struct TimerDoneView: View {
    let length: TimeInterval
    /// Timer, or the label it was given in Clock.
    var name = String(localized: "Timer")
    let restingHeight: CGFloat
    /// Which button the pointer is on.
    let hovered: AlertButton?
    var actions = ClockActions()
    @ObservedObject private var clock = ClockActivity.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var repeatState: ClockActivity.RepeatState { actions.repeatState ?? clock.repeatState }
    static let statusSize: CGFloat = 11
    static let retryHint = String(localized: "Try Repeat again or open Clock to restart the timer.")

    var body: some View {
        let h = restingHeight
        let nameEdge = Self.nameEdge(name, h)
        // The name as high as it goes under the camera, running on beneath it up to the buttons,
        // which stand beside it.
        ZStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(IslandType.font(TimerLayout.doneSize(h), weight: .medium, restingHeight: h))
                    .foregroundStyle(TimerLayout.ink)
                if let status = repeatState.status {
                    Text(status)
                        .font(.system(size: Self.statusSize, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .firstBaseline(Self.nameBaseline(name, restingHeight: h))
            .padding(.leading, nameEdge)
            .padding(.trailing, TimerLayout.circleGap(h) + Self.buttonsWidth(h) + TimerLayout.circleEdge(h))
            .accessibilityHidden(true)
            HStack(spacing: TimerLayout.circleGap(h)) {
                IslandCircle(height: h, tint: TimerLayout.ink, highlighted: hovered == .again && repeatState != .pending, side: TimerLayout.circle(h)) {
                    if repeatState == .pending, !reduceMotion {
                        ProgressView()
                            .controlSize(.small)
                            .tint(TimerLayout.ink)
                    } else {
                        Image(systemName: repeatState == .pending ? "ellipsis" : "arrow.clockwise")
                            .font(.system(size: h * 0.58, weight: .semibold))
                            .foregroundStyle(TimerLayout.ink)
                    }
                }
                .reportsFrame(.again)
                .spokenButton("Repeat", action: actions.repeatTimer)
                .accessibilityValue(repeatState.status ?? "")
                .accessibilityHint(repeatState == .failed ? Self.retryHint : "")
                .help(repeatState == .failed ? Self.retryHint : String(localized: "Repeat"))
                .disabled(repeatState == .pending)
                IslandCircle(height: h, tint: .white, highlighted: hovered == .stop, side: TimerLayout.circle(h)) {
                    CrossGlyph(height: h)
                }
                .reportsFrame(.stop)
                .spokenButton("Stop", action: actions.dismissRing)
            }
            .padding(.trailing, TimerLayout.circleEdge(h))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
    }

    /// Each wing: the buttons against the camera, the name running on beneath it to them, wider only
    /// for the name, up to its limit, beyond which it's cut short.
    static func wing(length: TimeInterval, name: String = String(localized: "Timer"), restingHeight h: CGFloat, closedWidth: CGFloat) -> CGFloat {
        let gap = LiveActivityView.cameraGap
        let titleWidth = min(
            ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: TimerLayout.doneSize(h), weight: .medium)]).width) + 2,
            h * TimerLayout.titleLimit)
        // Reserve the status line before the command begins so a delayed reply doesn't change
        // the notch's width or push the Stop button away from the pointer.
        let statusWidth =
            [ClockActivity.RepeatState.pending, .failed].compactMap(\.status).map {
                ceil(($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: statusSize, weight: .medium)]).width) + 2
            }.max() ?? 0
        let words = max(titleWidth, statusWidth)
        let right = buttonsWidth(h) + TimerLayout.circleEdge(h)
        let across = nameEdge(name, h) + words + TimerLayout.circleGap(h) + right
        return max(gap + right, (across - closedWidth) / 2)
    }

    /// From the left end to its name: its ink as far in as the buttons are from the right end.
    static func nameEdge(_ name: String, _ h: CGFloat) -> CGFloat {
        TimerLayout.circleEdge(h) - Ink.lead(name, font: IslandType.nsFont(TimerLayout.doneSize(h), weight: .medium, restingHeight: h))
    }

    /// How tall it stands: the buttons with as much room above and below as from the end; the name,
    /// as high as it goes under the camera, ends above them.
    static func height(restingHeight h: CGFloat) -> CGFloat { (TimerLayout.circle(h) + 2 * TimerLayout.circleEdge(h)).rounded() }

    /// Where the name stands: as high as it goes under the camera.
    static func nameBaseline(_ name: String, restingHeight h: CGFloat) -> CGFloat {
        UnderCamera.baseline([name], font: .systemFont(ofSize: TimerLayout.doneSize(h), weight: .medium), restingHeight: h)
    }

    /// Its two buttons, side by side.
    static func buttonsWidth(_ h: CGFloat) -> CGFloat { TimerLayout.circle(h) * 2 + TimerLayout.circleGap(h) }
}

/// The buttons a timer that's done, and Low Battery, have in the closed notch.
enum AlertButton: Hashable {
    case again, stop
    /// Low Battery's, which turns on Low Power Mode.
    case lowPower
    /// A call coming in.
    case accept, decline
    /// A ringing alarm's.
    case snooze, alarmStop
    /// An app's icon among those controlling the Mac.
    case app(AppControl.App)

    /// Its name, said to VoiceOver as the keyboard reaches it.
    @MainActor var spoken: String {
        switch self {
        case .again: String(localized: "Repeat")
        case .stop, .alarmStop: String(localized: "Stop")
        case .lowPower: LowPowerMode.shared.isOn ? String(localized: "Turn off Low Power Mode") : String(localized: "Turn on Low Power Mode")
        case .accept: String(localized: "Accept")
        case .decline: String(localized: "Decline")
        case .snooze: String(localized: "Snooze")
        case .app(let app): app.name
        }
    }

    /// What a key does with the ring on an announcement's buttons.
    enum KeyOutcome: Equatable {
        case moved(AlertButton), pressed, left
        /// The key has no use here: the alert sound.
        case none
    }

    /// `buttons` as they stand, from left to right. Tab goes on as the language reads, and round from
    /// one end to the other; the arrows go the way they point, and stop there.
    static func typed(key: Int, shift: Bool, on focus: AlertButton, among buttons: [AlertButton], rightToLeft: Bool) -> KeyOutcome {
        guard let index = buttons.firstIndex(of: focus) else { return key == kVK_Escape ? .left : .none }
        switch key {
        case kVK_Escape: return .left
        case kVK_Space, kVK_Return, kVK_ANSI_KeypadEnter: return .pressed
        case kVK_Tab:
            let step = shift != rightToLeft ? buttons.count - 1 : 1
            return .moved(buttons[(index + step) % buttons.count])
        case kVK_LeftArrow, kVK_RightArrow:
            let next = index + (key == kVK_LeftArrow ? -1 : 1)
            return buttons.indices.contains(next) ? .moved(buttons[next]) : .none
        default: return .none
        }
    }
}

/// A drawn alert button follows the same drag-out cancellation as a native button, and a new
/// alert must never inherit a click that began on the previous one.
struct AlertPress {
    private var button: AlertButton?
    private var alert: UUID?
    var isActive: Bool { button != nil }

    mutating func begin(on button: AlertButton?, alert: UUID?) {
        self.button = alert == nil ? nil : button
        self.alert = alert
    }

    func highlight(over button: AlertButton?, alert: UUID?) -> AlertButton? {
        self.alert == alert && self.button == button ? button : nil
    }

    mutating func end(over button: AlertButton?, alert: UUID?) -> AlertButton? {
        let result = highlight(over: button, alert: alert)
        self.button = nil
        self.alert = nil
        return result
    }
}

private struct PressedAlertButtonKey: EnvironmentKey {
    static let defaultValue: AlertButton? = nil
}

extension EnvironmentValues {
    /// An announcement's button the keyboard is on.
    @Entry var focusedAlertButton: AlertButton? = nil

    var pressedAlertButton: AlertButton? {
        get { self[PressedAlertButtonKey.self] }
        set { self[PressedAlertButtonKey.self] = newValue }
    }
}

private struct AlertButtonFeedback: ViewModifier {
    let button: AlertButton?
    /// Pressed, it lights up as well as shrinking; a picture only shrinks.
    let fills: Bool
    @Environment(\.pressedAlertButton) private var pressed
    @Environment(\.focusedAlertButton) private var focused
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let down = enabled && button != nil && pressed == button
        content
            .overlay(Capsule().fill(.white.opacity(down && fills ? 0.1 : 0)))
            // As around the open notch's controls (see `keyRing`).
            .overlay {
                if enabled, button != nil, focused == button {
                    Capsule()
                        .strokeBorder(.white, lineWidth: 2)
                        .padding(-4)
                        .accessibilityHidden(true)
                }
            }
            .scaleEffect(down && !reduceMotion ? 0.94 : 1)
            .animation(.easeOut(duration: 0.1), value: down)
    }
}

/// Where the closed notch's buttons are, in the notch's points, while they show.
struct AlertButtonFrames: PreferenceKey {
    static let defaultValue: [AlertButton: CGRect] = [:]
    static func reduce(value: inout [AlertButton: CGRect], nextValue: () -> [AlertButton: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// A drawn button, which the closed notch presses by where it is, as a button VoiceOver can name
    /// and press.
    func spokenButton(_ label: String, action: @escaping () -> Void) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }

    /// Nil for one out of sight, which can't be pressed.
    func reportsFrame(_ button: AlertButton?, fills: Bool = true) -> some View {
        modifier(AlertButtonFeedback(button: button, fills: fills))
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: AlertButtonFrames.self, value: button.map { [$0: proxy.frame(in: .named(ControlFrames.space))] } ?? [:])
                }
            }
    }
}

/// A round button as the Dynamic Island's Timer and Alarm have: its symbol on a faint fill of its
/// color, orange or white, brighter under the pointer.
struct IslandCircle<Glyph: View>: View {
    let height: CGFloat
    let tint: Color
    var highlighted = false
    /// Its own solid fill, in place of its color showing faintly.
    var fill: Color?
    /// Its own size, in place of as tall as the padding leaves.
    var side: CGFloat?
    /// Wider than tall, a capsule, as AirDrop's Decline and Accept with their names.
    var width: CGFloat?
    @ViewBuilder let glyph: Glyph

    /// Orange shows at a little over a third, white at a fifth, as the iPhone's.
    private var faint: Double { (tint == .white ? 0.2 : 0.35) + (highlighted ? 0.1 : 0) }

    var body: some View {
        let side = side ?? TimerLayout.content(height)
        glyph
            .frame(width: width ?? side, height: side)
            .background(
                Capsule()
                    .fill(fill ?? tint.opacity(faint))
                    .overlay(Capsule().fill(.white.opacity(fill != nil && highlighted ? 0.08 : 0)))
            )
            .animation(.easeOut(duration: 0.15), value: highlighted)
    }
}

/// An `IslandCircle` that's a button, in the open notch.
struct IslandCircleButton<Glyph: View>: View {
    let control: PlayerControl
    let height: CGFloat
    let tint: Color
    let label: String
    var fill: Color?
    var side: CGFloat?
    var width: CGFloat?
    /// For a button that opens a menu, what a pointer's press does as it goes down (see `IslandButton`).
    var onPress: (() -> Void)? = nil
    /// Lit while the menu it opened is open (see `IslandButton`).
    var held = false
    let action: () -> Void
    @ViewBuilder let glyph: Glyph
    @State private var hovering = false

    var body: some View {
        Button {
            if onPress != nil, PressedClick.releasesHandled() { return }
            action()
        } label: {
            IslandCircle(height: height, tint: tint, highlighted: hovering || held, fill: fill, side: side, width: width) { glyph }
                .contentShape(Capsule())
        }
        .buttonStyle(IslandPress(highlight: false, contactSize: nil, onPress: PressedClick.handling(onPress)))
        .onHover { hovering = $0 }
        .notchControl()
        .keyControl(control, outset: CGSize(width: 3, height: 3), spoken: label, action: action)
        .accessibilityLabel(label)
    }
}

/// The Stopwatch's arrow round to the start, as the iPhone draws it, measured from it: a ring from a
/// little past the top, its end round, most of the way back to the top, where it runs into a solid
/// arrowhead.
private struct ResetArrow: View {
    let height: CGFloat

    var body: some View {
        let h = height
        let side = TimerLayout.circle(h)
        let middle = CGPoint(x: side / 2 + h * 0.008, y: side / 2 + h * 0.02)
        let line = h * 0.097
        // Rounded by a stroke round its edge, so drawn that much smaller.
        let corner = h * 0.04
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: middle.x + h * x, y: middle.y + h * y) }
        return ZStack {
            Path { path in
                path.addArc(center: middle, radius: h * 0.324, startAngle: .degrees(-49.6), endAngle: .degrees(-102.5), clockwise: false)
            }
            .stroke(.white, style: StrokeStyle(lineWidth: line, lineCap: .round))
            let head = Path { path in
                path.move(to: point(-0.055, -0.418))
                path.addLine(to: point(0.08, -0.318))
                path.addLine(to: point(-0.055, -0.218))
                path.closeSubpath()
            }
            head.fill(.white)
            head.stroke(.white, style: StrokeStyle(lineWidth: corner, lineJoin: .round))
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// Two rounded bars, as the Timer's pause.
private struct PauseGlyph: View {
    let height: CGFloat
    var stopwatch = false

    var body: some View {
        let bar = stopwatch ? TimerLayout.stopwatchPauseBar : TimerLayout.pauseBar
        HStack(spacing: height * (stopwatch ? TimerLayout.stopwatchPauseGap : TimerLayout.pauseGap)) {
            ForEach(0..<2, id: \.self) { _ in
                RoundedRectangle(cornerRadius: height * 0.05, style: .continuous)
                    .fill(TimerLayout.ink)
                    .frame(width: height * bar.width, height: height * bar.height)
            }
        }
    }
}

/// The Timer's and the Alarm's ✕, white, its strokes rounded.
struct CrossGlyph: View {
    let height: CGFloat
    /// White, or a color of the activity's own, as Music Recognition's blue.
    var color: Color = .white
    /// Its own size and line, as measured on another activity, in place of the Timer's.
    var size: CGFloat? = nil
    var weight: CGFloat? = nil

    var body: some View {
        let side = size ?? height * TimerLayout.cross, line = weight ?? height * TimerLayout.crossLine
        Path { path in
            let a = line / 2, b = side - line / 2
            path.move(to: CGPoint(x: a, y: a))
            path.addLine(to: CGPoint(x: b, y: b))
            path.move(to: CGPoint(x: b, y: a))
            path.addLine(to: CGPoint(x: a, y: b))
        }
        .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
        .frame(width: side, height: side)
    }
}
