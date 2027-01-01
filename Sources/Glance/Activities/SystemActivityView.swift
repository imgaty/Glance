//
//  SystemActivityView.swift
//  Glance
//
//  Created by Gaty on 16/10/2026.
//

import AppKit
import SwiftUI
import os

/// What the Mac announces, and Clock's timer or stopwatch, in the closed notch's wings, as the
/// iPhone's Dynamic Island draws its own, the two sides read as one: a device beside its battery's
/// ring; the Mac's battery as a word beside its level; a state's symbol in its
/// color beside a word. A timer counts down on the right, its ring on the left; the stopwatch counts
/// up beside its symbol; AirDrop shows its symbol and a ring filling as a file comes in; music
/// playing beside them goes in a bubble of its own (see `IslandBubble`).
/// Each side sits at its wing's end, as far in from it as from the top and bottom, concentric with
/// the round end; any room to spare is beside the camera. With Reduce Motion on, nothing turns or
/// shakes.
struct SystemActivityView: View {
    let restingHeight: CGFloat
    /// The notch's width at rest, between the wings.
    var closedWidth: CGFloat = 0
    let wing: CGFloat
    let alert: NotchAlert?
    /// Clock's timer or stopwatch, when it has the notch.
    let clock: ClockShown?
    /// A file coming in over AirDrop, when that has the notch.
    var airdrop: AirDropShown? = nil
    var alarm: AlarmShown? = nil
    /// The alarm ringing, whichever activity shows: its alert takes the notch, as the iPhone's does.
    var ringingAlarm: AlarmShown? = nil
    var recognition: MusicRecognitionActivity.State? = nil
    var shortcut: ShortcutShown? = nil
    /// A call, when that has the notch.
    var call: CallShown? = nil
    /// A recording, of the screen or a voice memo, when that has the notch.
    var recording: Recording? = nil
    /// The apps in control of the Mac, when they have the notch.
    var control: AppControl? = nil
    /// The timer's name, as VoiceOver says it.
    var timerName = String(localized: "Timer")
    /// A Clock preview can exercise reduced motion without changing the Mac's setting.
    var clockReduceMotionOverride: Bool? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Another activity is detached: the trailing wing is folded away, and what's on it hidden, or it
    /// would show past the fold as the pointer swells the notch.
    var leadingOnly = false
    /// Open, what's beside the camera has grown into the notch (see `GrowsOut`), and hides here.
    var grown = false
    /// Which of a timer's buttons the pointer is on, in the closed notch, which leaves it closed.
    var hoveredButton: AlertButton? = nil
    /// Opens the notch to the timer or stopwatch, as VoiceOver's press does.
    var open: () -> Void = {}
    /// A device being announced is extended, with the pointer on it.
    var extended = false
    /// The size the notch is going to, less its flares.
    var notch = CGSize.zero
    /// What shows, kept on once it's gone as it fades while the wings fold, so it rides in with their
    /// ends, as the Dynamic Island's activities do, rather than standing where it was. Kept from the
    /// start, so it never leaves as well as fading.
    @State private var leaving: NotchAlert?
    @State private var leavingClock: ClockShown?
    @State private var leavingAirDrop: AirDropShown?
    /// Counted, so what's kept goes only if nothing has come since.
    @State private var changes = (alert: 0, clock: 0, airdrop: 0, recognition: 0, alarm: 0, shortcut: 0)
    @State private var leavingAlarm: AlarmShown?
    @State private var leavingRecognition: MusicRecognitionActivity.State?
    @State private var leavingShortcut: ShortcutShown?

    var body: some View {
        let side = Self.side(restingHeight)
        let size = LiveActivityView.textSize(for: restingHeight)
        let shownAlert = alert ?? leaving
        let shownClock = shownAlert == nil ? clock ?? leavingClock : nil
        let shownAirDrop = shownAlert == nil && shownClock == nil ? airdrop ?? leavingAirDrop : nil
        let (inset, outset) = Self.insets(for: shownAlert?.content, restingHeight: restingHeight)
        ZStack {
            if let alert = shownAlert, case .incomingCall(let call) = alert.content {
                IncomingCallView(call: call, restingHeight: restingHeight, hovered: hoveredButton)
                    .modifier(IslandReveal(hidden: self.alert == nil))
                    .id(alert.id)
                    .transition(IslandMotion.fade)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(alert.spoken)
            } else if shownAlert == nil, let call {
                CallMark(call: call, restingHeight: restingHeight, leadingOnly: leadingOnly)
                    .islandFade(!grown)
                    .transition(IslandMotion.fade)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, open)
            } else if shownAlert == nil, let recording {
                RecordingMark(recording: recording, restingHeight: restingHeight, leadingOnly: leadingOnly)
                    .islandFade(!grown)
                    .transition(IslandMotion.fade)
                    .modifier(RecordingOpenAction(recording: recording, open: open))
            } else if shownAlert == nil, let control {
                AppControlCompactView(control: control, restingHeight: restingHeight)
                    .islandFade(!grown)
                    .transition(IslandMotion.fade)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, open)
            } else if let alert = shownAlert, case .alarm = alert.content, let ringing = ringingAlarm ?? alarm ?? leavingAlarm {
                AlarmRingingView(
                    shown: ringing, restingHeight: restingHeight, width: closedWidth + wing * 2, mode: .alert(hovered: hoveredButton),
                    rangAt: ringing.rangAt ?? alert.shownAt)
                    .modifier(IslandReveal(hidden: self.alert == nil))
                    .id(alert.id)
                    .transition(IslandMotion.fade)
            } else if let alert = shownAlert, case .timerDone(let length, let name) = alert.content {
                TimerDoneView(length: length, name: name, restingHeight: restingHeight, hovered: hoveredButton)
                    .modifier(IslandReveal(hidden: self.alert == nil))
                    .id(alert.id)
                    .transition(IslandMotion.fade)
                    // Its buttons inside, which VoiceOver can press.
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(alert.spoken)
            } else if let alert = shownAlert, case .level = alert.content {
                LiveLevelView(restingHeight: restingHeight)
                    .modifier(IslandReveal(hidden: self.alert == nil))
                    .id(alert.id)
                    .transition(IslandMotion.fade)
            } else if let alert = shownAlert, #available(macOS 27.3, *), MacAlerts.draws(alert) {
                // Beside the camera and opened, each gives way to the other as two of macOS's own do.
                let isOpen = alert.tall || extended
                MacAlertView(alert: alert, restingHeight: restingHeight, closedWidth: closedWidth, isOpen: isOpen, hovered: hoveredButton == .lowPower)
                    .modifier(IslandReveal(hidden: self.alert == nil))
                    .id("\(alert.id) \(isOpen)")
                    .transition(IslandMotion.fade)
                    .accessibilityElement(children: alert.tall ? .contain : .ignore)
                    .accessibilityLabel(alert.spoken)
            } else if let alert = shownAlert, case .lowBattery(let percent) = alert.content {
                LowBatteryView(percent: percent, restingHeight: restingHeight, hovered: hoveredButton == .lowPower)
                    .modifier(IslandReveal(hidden: self.alert == nil))
                    .id(alert.id)
                    .transition(IslandMotion.fade)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(alert.spoken)
            } else if let alert = shownAlert, case .device(let model, let battery) = alert.content {
                DeviceActivityView(
                    model: model, battery: battery, name: alert.name ?? "",
                    low: alert.kind.runsLow, closedWidth: closedWidth, restingHeight: restingHeight, leaving: self.alert == nil,
                    extended: extended, notch: notch
                )
                .islandFade(self.alert != nil)
                .id(alert.id)
                .transition(IslandMotion.fade)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(alert.spoken)
            } else if let alert = shownAlert, extended, alert.kind == .focus, case .status(let symbol, let tint, let text, let on) = alert.content {
                FocusExtendedView(symbol: symbol, tint: tint, name: alert.name ?? "", state: text, on: on, restingHeight: restingHeight)
                    .modifier(IslandReveal(hidden: self.alert == nil))
                    .id("\(alert.id)-extended")
                    .transition(IslandMotion.fade)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(alert.spoken)
            } else if let alert = shownAlert, case .control(let control) = alert.content {
                AppControlCompactView(control: control, restingHeight: restingHeight)
                    .islandFade(self.alert != nil)
                    .id(alert.id)
                    .transition(IslandMotion.fade)
            } else if let alert = shownAlert {
                // Each side kept to its own end, so it rides in and out with it, and from the end
                // within it.
                ZStack {
                    leading(alert.content, side: side, size: size)
                        .frame(width: max(wing - inset - LiveActivityView.cameraGap, side), alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    trailing(alert.content, side: side, size: size)
                        .frame(width: max(wing - outset - LiveActivityView.cameraGap, side), alignment: .trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.leading, inset)
                .padding(.trailing, outset)
                .islandFade(self.alert != nil)
                .id(alert.id)
                .transition(IslandMotion.fade)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(alert.spoken)
            } else if let shown = shownClock {
                // As the iPhone's Timer beside the camera: a ring emptying as the time runs out on the
                // left, the minutes left on the right; the stopwatch's symbol, and its time.
                ZStack {
                    Group {
                        switch shown {
                        case .timer(let timer): TimerRing(state: timer, height: restingHeight, reduceMotionOverride: clockReduceMotionOverride)
                        case .stopwatch(let watch): StopwatchMark(watch: watch, height: restingHeight, reduceMotionOverride: clockReduceMotionOverride)
                        }
                    }
                    // From its end, as far as from the top and bottom.
                    .padding(.leading, Self.clockEdge(shown, restingHeight))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Nothing opened takes its place: it fades as the notch opens, and back as it closes.
                    .islandFade(!grown)
                    // With another activity detached, the time moves beside the ring, squeezed, as
                    // iOS 27's Clock shows it with two activities: 3m, then 27s.
                    if case .timer(let timer) = shown {
                        TimelineView(.periodic(from: .now, by: 0.5)) { context in
                            Text(NotchTimer.squeezed(timer.left(at: context.date)))
                                .font(IslandType.font(size, weight: .medium, restingHeight: restingHeight, digits: true))
                                .foregroundStyle(TimerLayout.ink)
                                .fixedSize()
                        }
                        .padding(.leading, Self.squeezedStart(restingHeight))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .islandFade(leadingOnly && !grown)
                        .accessibilityHidden(true)
                    }
                    TimelineView(.periodic(from: .now, by: shown.countsDown ? 0.5 : 1)) { context in
                        let reading = Self.reading(shown, at: context.date)
                        HStack(spacing: Self.pauseGap) {
                            // Paused or stopped, it says so with a symbol before the time, which waits.
                            if !shown.isRunning {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: size - 1, weight: .semibold))
                                    .frame(width: Self.pauseWidth(size))
                            }
                            switch shown {
                            case .timer:
                                // Medium, as iOS 27's Clock sets it beside the camera.
                                Text(reading)
                                    .font(IslandType.font(size, weight: .medium, restingHeight: restingHeight, digits: true))
                                    // The digits roll down as they change, as the Timer's own do.
                                    .contentTransition((clockReduceMotionOverride ?? reduceMotion) ? .identity : .numericText(countsDown: true))
                                    .animation((clockReduceMotionOverride ?? reduceMotion) ? nil : .snappy, value: reading)
                            case .stopwatch(let watch):
                                // Its small hundredths end short of the time's own end.
                                StopwatchReading(watch: watch, size: size).padding(.trailing, size * 0.09)
                            }
                        }
                        .foregroundStyle(TimerLayout.ink)
                        .fixedSize()
                        // In words, rather than the pause symbol's name and the digits.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Self.spoken(shown, name: timerName, at: context.date))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(.default, open)
                    }
                    // Its ink as far from its end as the ring's or the symbol's is from theirs, and
                    // from the top and bottom.
                    .padding(.trailing, Self.clockEdge(shown, restingHeight) - Self.readingTrail(shown, restingHeight))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .islandFade(!leadingOnly)
                    .islandFade(!grown)
                }
                .islandFade(self.clock != nil)
                .transition(IslandMotion.fade)
                .accessibilityElement(children: .combine)
            } else if let shownAirDrop {
                AirDropMark(shown: shownAirDrop, restingHeight: restingHeight, leadingOnly: leadingOnly)
                    .islandFade(!grown)
                    .islandFade(airdrop != nil)
                    .transition(IslandMotion.fade)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, open)
            } else if let shownAlarm = alarm ?? leavingAlarm {
                AlarmCompactView(shown: shownAlarm, leadingOnly: leadingOnly, restingHeight: restingHeight)
                    .islandFade(!grown)
                    .islandFade(alarm != nil)
                    .transition(IslandMotion.fade)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, open)
            } else if let shownShortcut = shortcut ?? leavingShortcut {
                ShortcutRunMark(shown: shownShortcut, restingHeight: restingHeight, leadingOnly: leadingOnly)
                    .islandFade(!grown)
                    .islandFade(shortcut != nil)
                    .transition(IslandMotion.fade)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, open)
            } else if let state = recognition ?? leavingRecognition {
                MusicRecognitionCompactView(state: state, leadingOnly: leadingOnly, restingHeight: restingHeight)
                    .islandFade(!grown)
                    .islandFade(recognition != nil)
                    .transition(IslandMotion.fade)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, open)
            }
        }
        .frame(maxHeight: .infinity)
        .onChange(of: alert, initial: true) { _, new in
            changes.alert += 1
            if let new {
                leaving = new
                return
            }
            let change = changes.alert
            Task { @MainActor in
                try? await Task.sleep(for: Self.folding)
                if changes.alert == change { leaving = nil }
            }
        }
        .onChange(of: clock, initial: true) { _, new in
            changes.clock += 1
            if let new {
                leavingClock = new
                return
            }
            let change = changes.clock
            Task { @MainActor in
                try? await Task.sleep(for: Self.folding)
                if changes.clock == change { leavingClock = nil }
            }
        }
        .onChange(of: airdrop, initial: true) { _, new in
            changes.airdrop += 1
            if let new {
                leavingAirDrop = new
                return
            }
            let change = changes.airdrop
            Task { @MainActor in
                try? await Task.sleep(for: Self.folding)
                if changes.airdrop == change { leavingAirDrop = nil }
            }
        }
        .onChange(of: alarm, initial: true) { _, new in
            changes.alarm += 1
            if let new { return leavingAlarm = new }
            let change = changes.alarm
            Task { @MainActor in
                try? await Task.sleep(for: Self.folding)
                if changes.alarm == change { leavingAlarm = nil }
            }
        }
        .onChange(of: shortcut, initial: true) { _, new in
            changes.shortcut += 1
            if let new { return leavingShortcut = new }
            let change = changes.shortcut
            Task { @MainActor in
                try? await Task.sleep(for: Self.folding)
                if changes.shortcut == change { leavingShortcut = nil }
            }
        }
        .onChange(of: recognition, initial: true) { _, new in
            changes.recognition += 1
            if let new { return leavingRecognition = new }
            let change = changes.recognition
            Task { @MainActor in
                try? await Task.sleep(for: Self.folding)
                if changes.recognition == change { leavingRecognition = nil }
            }
        }
    }

    /// The time beside the camera: the timer's left, condensed as the iPhone's; the stopwatch's, to
    /// the second.
    static func reading(_ shown: ClockShown, at date: Date = .now) -> String {
        switch shown {
        case .timer(let timer): NotchTimer.condensed(timer.left(at: date))
        case .stopwatch(let watch): Stopwatch.format(watch.elapsed(at: date))
        }
    }

    static func spoken(_ shown: ClockShown, name: String, at date: Date = .now) -> String {
        switch shown {
        case .timer(let timer): NotchTimer.spoken(timer, name: name, at: date)
        case .stopwatch(let watch): Stopwatch.spoken(watch, at: date)
        }
    }

    /// Long enough for what's leaving to have faded as the wings fold.
    static let folding = Duration.milliseconds(300)

    /// The pause symbol before a paused timer's time, and the space between them.
    static func pauseWidth(_ size: CGFloat) -> CGFloat { (size * 0.8).rounded() }
    static let pauseGap: CGFloat = 4

    @ViewBuilder private func leading(_ content: NotchAlert.Content, side: CGFloat, size: CGFloat) -> some View {
        switch content {
        // Laid out on their own (see `DeviceActivityView` and `AppControlCompactView`).
        case .device, .control:
            EmptyView()
        case .battery(let title, _):
            Text(title)
                .font(IslandType.font(size, weight: .semibold, restingHeight: restingHeight))
                .foregroundStyle(.white)
                .lineLimit(1)
        case .status(let symbol, let tint, _, _):
            ArrivingSymbol(symbol: symbol, color: tint, size: size + 2, side: side)
        // Laid out on their own (see `TimerDoneView`, `LowBatteryView` and `IncomingCallView`).
        case .timerDone, .lowBattery, .incomingCall, .alarm, .level:
            EmptyView()
        }
    }

    @ViewBuilder private func trailing(_ content: NotchAlert.Content, side: CGFloat, size: CGFloat) -> some View {
        switch content {
        case .device, .control:
            EmptyView()
        case .battery(_, let level):
            HStack(spacing: restingHeight * BatteryGlyph.gap) {
                Text(level.percent.formatted(.percent))
                    .font(IslandType.font(size, weight: .semibold, restingHeight: restingHeight, digits: true))
                    .foregroundStyle(level.color)
                    .fixedSize()
                BatteryGlyph(level: level, color: level.color, height: restingHeight * BatteryGlyph.height)
            }
        case .status(_, let tint, let text, _):
            MarqueeText(text: text, font: IslandType.font(size, weight: .semibold, restingHeight: restingHeight), active: true, alignment: .trailing)
                .foregroundStyle(tint)
        case .timerDone, .lowBattery, .incomingCall, .alarm, .level:
            EmptyView()
        }
    }

    /// In from each end, as far as from the top and bottom: words by their line, a battery's level
    /// too, which its battery is no taller than; a symbol by its square, as the cover is.
    static func insets(for content: NotchAlert.Content?, restingHeight h: CGFloat) -> (CGFloat, CGFloat) {
        let edge = LiveActivityView.inset
        let words = LiveActivityView.textEdge(restingHeight: h)
        switch content {
        case .battery: return (words, words)
        case .status(let symbol, _, let text, _):
            // The symbol's ink as far in from its end as from the top and bottom, and the word's as
            // far from the other (the user, 2026-11-28: the padding "consistent all around").
            let size = LiveActivityView.textSize(for: h)
            let ink = symbolInk(symbol, size: size + 2)
            let around = LiveActivityView.concentric(ink.height, in: h)
            return (around - (side(h) - ink.width) / 2, around - Ink.trail(text, font: .systemFont(ofSize: size, weight: .semibold)))
        default: return (edge, edge)
        }
    }

    /// How large a symbol's ink is at this size, as the notch draws it: read from where it's drawn,
    /// as its picture has room around it.
    static func symbolInk(_ symbol: String, size: CGFloat) -> CGSize {
        let key = "\(symbol)@\(size)"
        if let known = symbolInks.withLock({ $0[key] }) { return known }
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
            ?? SystemSymbol.image(symbol)?.withSymbolConfiguration(config)
        else { return CGSize(width: size, height: size) }
        let ink = ink(of: image).size
        symbolInks.withLock { $0[key] = ink }
        return ink
    }
    private static let symbolInks = OSAllocatedUnfairLock(initialState: [String: CGSize]())

    /// What brings a symbol's ink to the middle of its place, drawn at this size: SwiftUI places a symbol
    /// without what hangs off a side of it, as the person before the shared screen does.
    static func symbolToMiddle(_ symbol: String, size: CGFloat) -> CGSize {
        let measured: CGSize = symbolOffsets.withLock {
            if let known = $0[symbol] { return known }
            let config = NSImage.SymbolConfiguration(pointSize: 100, weight: .semibold)
            guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return .zero }
            let ink = ink(of: image)
            let offset = CGSize(width: image.alignmentRect.midX - ink.midX, height: image.size.height / 2 - ink.midY)
            $0[symbol] = offset
            return offset
        }
        return CGSize(width: measured.width * size / 100, height: measured.height * size / 100)
    }
    private static let symbolOffsets = OSAllocatedUnfairLock(initialState: [String: CGSize]())

    /// Where a picture's ink is in it, from its top left.
    static func ink(of image: NSImage) -> CGRect {
        let whole = CGRect(origin: .zero, size: image.size)
        let scale: CGFloat = 4
        let width = Int(ceil(image.size.width * scale)), height = Int(ceil(image.size.height * scale))
        guard width > 0, height > 0,
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
            let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return whole }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return whole }
        var top = height, bottom = -1, left = width, right = -1
        for y in 0..<height {
            for x in 0..<width where data[y * width + x] > 40 {
                top = min(top, y); bottom = max(bottom, y); left = min(left, x); right = max(right, x)
            }
        }
        guard bottom >= 0 else { return whole }
        return CGRect(x: CGFloat(left) / scale, y: CGFloat(top) / scale, width: CGFloat(right - left + 1) / scale, height: CGFloat(bottom - top + 1) / scale)
    }

    /// How far in from its end the timer's ring or the stopwatch's symbol sits: as far as from the
    /// top and bottom, concentric with the end.
    static func ringEdge(_ h: CGFloat) -> CGFloat { LiveActivityView.concentric(h * TimerLayout.ring, in: h) }

    /// Beside the camera, how far in from the ends the clock's ink stands, either side: as far as the
    /// ring's, or the stopwatch's symbol's with its crown, from the top and bottom (the user,
    /// 2026-11-28: the padding "consistent all around").
    static func clockEdge(_ shown: ClockShown, _ h: CGFloat) -> CGFloat {
        guard case .stopwatch = shown else { return ringEdge(h) }
        return LiveActivityView.concentric(h * (TimerLayout.ring / 2 + TimerLayout.crownTo), in: h)
    }

    /// How far short of its frame's end the time's ink stops: past its last digit, and the
    /// stopwatch's small hundredths, short of the time's own end.
    static func readingTrail(_ shown: ClockShown, _ h: CGFloat) -> CGFloat {
        let size = LiveActivityView.textSize(for: h)
        guard case .stopwatch = shown else { return Ink.trail("0", font: .monospacedDigitSystemFont(ofSize: size, weight: .medium)) }
        return size * 0.09 + Ink.trail("0", font: .monospacedDigitSystemFont(ofSize: size * StopwatchReading.share(size), weight: .semibold))
    }

    /// Where a timer's squeezed time starts beside its ring, with another activity detached: after
    /// the ring by 0.27 of the height, as iOS 27's Clock spaces them.
    static func squeezedStart(_ h: CGFloat) -> CGFloat { ringEdge(h) + h * TimerLayout.ring + h * 0.27 }

    /// The notch's leading side for a timer with another activity detached: its ring and squeezed
    /// time, up to the camera, as wide as the time is, sliding as it gains or loses a digit.
    @MainActor
    static func squeezedWing(for timer: NotchTimer.State, restingHeight h: CGFloat, at date: Date = .now) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: LiveActivityView.textSize(for: h), weight: .medium)
        let time = ceil((NotchTimer.squeezed(timer.left(at: date)) as NSString).size(withAttributes: [.font: font]).width)
        return squeezedStart(h) + time + LiveActivityView.cameraGap
    }

    /// A symbol's square, as the cover's beside the camera.
    static func side(_ restingHeight: CGFloat) -> CGFloat {
        restingHeight - LiveActivityView.inset * 2
    }

    /// How wide each wing must be for an announcement, up to a limit, so it covers little of the menu
    /// bar beside the notch, beyond which a long name scrolls. A device's, with only symbols, is a little
    /// wider than at rest, so it's seen to arrive. The notch stays centered, so both wings take the
    /// wider one. Low Battery's row has a width of its own, which the notch at rest takes part of.
    @MainActor
    static func wing(for alert: NotchAlert, restingHeight: CGFloat, closedWidth: CGFloat) -> CGFloat {
        if let wing = MacAlerts.wing(for: alert, restingHeight: restingHeight, closedWidth: closedWidth) { return wing }
        let size = LiveActivityView.textSize(for: restingHeight)
        let side = side(restingHeight)
        let gap = LiveActivityView.cameraGap
        // A device's wings as wide as it turns, against the camera, with none of it going under the
        // camera; or as its ring or its word needs.
        if case .device(let model, let battery) = alert.content {
            let fit = ExpandedDeviceLayout.fit(model: model, restingHeight: restingHeight)
            let layout = DeviceLayout(height: restingHeight, low: alert.kind.runsLow, fit: fit)
            let axis = deviceAxis(model: model, layout: layout)
            let reach = deviceReach(model: model, layout: layout)
            let device = layout.edge + max(axis, reach) + reach + gap
            let end = battery == nil ? 0 : layout.ring + layout.trailing
            return min(max(device, gap + end), maxWing)
        }
        if case .incomingCall(let call) = alert.content {
            return IncomingCallView.wing(for: call, restingHeight: restingHeight, closedWidth: closedWidth)
        }
        if case .level = alert.content { return LevelLayout.wing(closedWidth: closedWidth) }
        if case .lowBattery(let percent) = alert.content {
            return LowBatteryLayout.wing(percent: percent, restingHeight: restingHeight, closedWidth: closedWidth)
        }
        // As tall as the Alarm, as wide as its words or its buttons.
        if case .timerDone(let length, let name) = alert.content {
            return TimerDoneView.wing(length: length, name: name, restingHeight: restingHeight, closedWidth: closedWidth)
        }
        if case .alarm(let title) = alert.content {
            return AlarmRingingView.wing(for: AlarmShown(alarm: .init(id: "", title: title, actions: [.snooze, .stop])), restingHeight: restingHeight, closedWidth: closedWidth)
        }
        let (inset, outset) = insets(for: alert.content, restingHeight: restingHeight)
        let (left, right): (CGFloat, CGFloat) =
            switch alert.content {
            case .device, .timerDone, .lowBattery, .incomingCall, .alarm, .level:
                (0, 0)
            case .control:
                (AppControlCompactView.wing(restingHeight: restingHeight), 0)
            case .battery(let title, let level):
                (
                    inset + width(title, size, .semibold) + gap,
                    gap + digitsWidth(level.percent.formatted(.percent), size, .semibold) + restingHeight * BatteryGlyph.gap
                        + BatteryGlyph.width(height: restingHeight * BatteryGlyph.height) + outset
                )
            case .status(_, _, let text, _):
                (inset + side + gap, gap + width(text, size, .semibold) + outset)
            }
        return min(max(left, right), maxWing)
    }

    static let maxWing: CGFloat = 120

    /// A device's width face on.
    @MainActor
    static func deviceWidth(model: Headphones, layout: DeviceLayout) -> CGFloat {
        DeviceTurn.cached(model).map { TurningDevice.width($0, height: layout.picture) } ?? layout.picture
    }

    /// How large a device looks at that height, on average over a turn, if it's known.
    @MainActor
    static func deviceSize(model: Headphones, layout: DeviceLayout) -> CGFloat? {
        DeviceTurn.cached(model).map { TurningDevice.size($0, height: layout.picture) }
    }

    /// The furthest a device reaches from the middle it turns about, either side, all the way round.
    @MainActor
    static func deviceReach(model: Headphones, layout: DeviceLayout) -> CGFloat {
        DeviceTurn.cached(model).map { TurningDevice.reach($0, height: layout.picture) }
            ?? deviceWidth(model: model, layout: layout) / 2
    }

    /// From a device's left face on to the middle it turns about.
    @MainActor
    static func deviceAxis(model: Headphones, layout: DeviceLayout) -> CGFloat {
        DeviceTurn.cached(model).map { TurningDevice.axis($0, height: layout.picture) }
            ?? deviceWidth(model: model, layout: layout) / 2
    }

    /// As wide as the ring and the time need, each from its end, the time as it reads now, its
    /// digits all as wide as each other; paused, with the pause symbol too. The notch refits as the
    /// time gains or loses a digit (see `widthChange(after:)`).
    static func wing(for clock: ClockShown, restingHeight h: CGFloat, at date: Date = .now) -> CGFloat {
        let size = LiveActivityView.textSize(for: h)
        let gap = LiveActivityView.cameraGap
        let time: CGFloat
        switch clock {
        case .timer:
            // As wide as the time is, with nothing to spare: it never scrolls.
            let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
            time = ceil((shape(reading(clock, at: date)) as NSString).size(withAttributes: [.font: font]).width)
        case .stopwatch(let watch):
            // Its hundredths small after it.
            time = StopwatchReading.width(watch.elapsed(at: date), size: size)
        }
        let paused = clock.isRunning ? 0 : pauseWidth(size) + pauseGap
        let right = gap + paused + time + LiveActivityView.textEdge(restingHeight: h)
        let left = ringEdge(h) + h * TimerLayout.ring + gap
        return max(right, left)
    }

    /// A reading with every digit as 0: what its width depends on.
    static func shape(_ reading: String) -> String {
        reading.replacingOccurrences(of: "[0-9]", with: "0", options: .regularExpression)
    }

    /// When what shows beside the camera next gains or loses a digit, opened or closed, so the notch
    /// refits to it: a timer from hours to minutes, and from minutes to seconds; the stopwatch from
    /// minutes to hours. Within a day; none while paused or stopped.
    static func widthChange(after date: Date, of clock: ClockShown) -> Date? {
        guard clock.isRunning else { return nil }
        func shapes(_ at: Date) -> [String] {
            var all = [shape(reading(clock, at: at)), shape(clock.reading(at: at))]
            // Squeezed beside its ring, with another activity detached.
            if case .timer(let timer) = clock { all.append(shape(NotchTimer.squeezed(timer.left(at: at)))) }
            return all
        }
        let now = shapes(date)
        // Second by second, to the next change, for up to an hour; then minute by minute.
        var step = 1.0, at = date
        for _ in 0..<(3600 + 23 * 60) {
            at += step
            if shapes(at) != now { return at }
            if at.timeIntervalSince(date) >= 3600 { step = 60 }
        }
        return nil
    }

    private static func width(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight) -> CGFloat {
        // A point to spare, so rounding never sets text that fits scrolling.
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width) + 2
    }

    /// As numbers are drawn, their digits all as wide as each other: a 1 measured narrower would
    /// leave them too little room.
    static func digitsWidth(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight) -> CGFloat {
        // Measured once and kept, as `ClockText` keeps what it writes: the notch asks again and again
        // as it lays out.
        let key = "\(size) \(weight.rawValue) \(text)"
        if let kept = measured.withLock({ $0[key] }) { return kept }
        let width = ceil((text as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)]).width) + 2
        measured.withLock {
            if $0.count > 2000 { $0.removeAll(keepingCapacity: true) }
            $0[key] = width
        }
        return width
    }

    private static let measured = OSAllocatedUnfairLock<[String: CGFloat]>(initialState: [:])
}

/// How large a device arriving shows, by the notch's height, measured frame by frame from the
/// iPhone's AirPods in the Dynamic Island, which stands no taller for them: the device 46.4% of the
/// height tall; the ring 54% of it across. Each as far in from its end as from the top and bottom.
struct DeviceLayout {
    let height: CGFloat
    /// Running low, its ring a little larger, for its level in numbers inside.
    var low = false
    /// Extended, as the iPhone's are (see `ExpandedDeviceLayout`).
    var extended = false
    /// What a device's usual height is multiplied by, for it to look as large as any other.
    var fit: CGFloat = 1
    var picture: CGFloat { height * (extended ? ExpandedDeviceLayout.picture : 0.464) * fit }
    /// As large as every other activity's mark beside the camera; larger only when it has a number in it, to read.
    var ring: CGFloat { extended ? TimerLayout.content(height) : height * (low ? 0.68 : TimerLayout.ring) }
    /// As thick as the iPhone's: an eighth of the ring across; thinner around numbers.
    var ringLine: CGFloat { extended ? height * ExpandedDeviceLayout.ringLine : max(ring * (low ? 0.1 : 0.12), 2) }
    /// The level in numbers, inside the ring.
    var number: CGFloat { extended ? height * ExpandedDeviceLayout.number : max(ring * 0.42, 10) }
    /// From the left end to the device, as it reaches furthest turning.
    var edge: CGFloat { LiveActivityView.concentric(picture, in: height) }
    var trailing: CGFloat { extended ? TimerLayout.buttonEdge(height) : LiveActivityView.concentric(ring, in: height) }
}

/// AirPods or Beats arriving, in 3D, facing you as they arrive and turning steadily about their
/// middle, as on a turntable, the whole time they show, as fast as the iPhone turns AirPods. With
/// Reduce Motion on, they stay face on.
struct TurningDevice: View {
    let turn: DeviceTurn
    /// The pair's height, face on.
    let height: CGFloat
    /// How long it stays face on before it starts turning.
    var hold: TimeInterval = 0
    /// Isolated reviews can exercise both motion preferences without changing the Mac.
    var reduceMotionOverride: Bool? = nil
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A turn every five and a half seconds, measured frame by frame from the iPhone.
    static let degreesPerSecond = 66.1
    /// A case stays face on while it arrives and a moment after, so it's seen from the front first.
    static let caseHold: TimeInterval = 1
    /// How long it takes to get up to speed, after a hold.
    static let gathering: TimeInterval = 0.6

    /// The pair's width, face on.
    static func width(_ turn: DeviceTurn, height: CGFloat) -> CGFloat { turn.rest.width * height / turn.rest.height }

    /// From the pair's left, face on, to the middle it turns about.
    static func axis(_ turn: DeviceTurn, height: CGFloat) -> CGFloat { (turn.canvas.width / 2 - turn.rest.minX) * height / turn.rest.height }

    /// The furthest it reaches from the middle it turns about, either side, all the way round.
    static func reach(_ turn: DeviceTurn, height: CGFloat) -> CGFloat { turn.reach * height / turn.rest.height }

    /// How large it looks, on average over a turn.
    static func size(_ turn: DeviceTurn, height: CGFloat) -> CGFloat { turn.size * height / turn.rest.height }

    /// How far round the pair has turned since it arrived: straight away, or after holding still, when
    /// it gathers speed.
    static func degrees(after seconds: TimeInterval, holding hold: TimeInterval = 0) -> Double {
        let moving = max(seconds - hold, 0)
        guard hold > 0 else { return moving * degreesPerSecond }
        return degreesPerSecond * (moving < gathering ? moving * moving / (2 * gathering) : moving - gathering / 2)
    }

    var body: some View {
        let scale = height / turn.rest.height
        let still = reduceMotionOverride ?? reduceMotion
        TimelineView(.animation(paused: still)) { context in
            Image(decorative: turn.frame(at: still ? 0 : Self.degrees(after: context.date.timeIntervalSince(start), holding: hold)), scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: turn.canvas.width * scale, height: turn.canvas.height * scale)
        }
        // Laid out face on; turning, it reaches past that, where nothing else is.
        .offset(x: (turn.canvas.width / 2 - turn.rest.midX) * scale, y: (turn.canvas.height / 2 - turn.rest.midY) * scale)
        .frame(width: Self.width(turn, height: height), height: height)
        .onAppear { start = .now }
    }
}

/// The wings and detached bubble share the shell's expansion spring and smooth collapse.
/// Their contents fade through a blur; Reduce Motion keeps the fade without the blur.
enum IslandMotion {
    static var open: Animation { NotchMotion.expand }
    static var fold: Animation { NotchMotion.fold }
    /// The wings sliding wider or narrower as what they show grows or shrinks: smooth, with no
    /// travel past where they stop, done before the time that needs the room arrives.
    static var resize: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .easeInOut(duration: 0.3).paced : .spring(duration: 0.4, bounce: 0).paced
    }
    /// What comes and goes with the wings, as `islandFade` shows and hides it.
    static let fade = AnyTransition(IslandFade())
}

private struct IslandFade: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.islandFade(phase.isIdentity)
    }
}

extension View {
    /// Shown or hidden in place, coming and going as the Dynamic Island's activities do, whatever
    /// else changes with it: everything in the notch, closed or open. SwiftUI's own blur and opacity,
    /// each on its own curve: the notch draws a fade of one's own only once it's done.
    func islandFade(_ shown: Bool) -> some View {
        modifier(IslandFadeModifier(shown: shown))
    }
}

private struct IslandFadeModifier: ViewModifier {
    let shown: Bool
    @Environment(\.closedNotch) private var closed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Hidden, blurred by the closed notch's height, as the Dynamic Island's activities are by its
        // own; with Reduce Motion on, only faded.
        content
            .animation(Animation(IslandCurve(shown ? .blurIn : .blurOut)).paced) {
                $0.blur(radius: shown || reduceMotion ? 0 : closed.height * IslandCurve.blur)
            }
            .animation(Animation(IslandCurve(shown ? .opacityIn : .opacityOut)).paced) {
                $0.opacity(shown ? 1 : 0)
            }
    }
}

/// The fade's curves, measured frame by frame from the Mac's own island opening and closing: from
/// when the shape starts to move, how far along it is. What comes waits while the shape grows,
/// hidden for its first tenth of a second, blurred and dim to 0.15, and is sharp and bright by
/// 0.24; what goes is gone within a frame or two, before the shape has visibly moved.
private struct IslandCurve: CustomAnimation {
    enum Part: Hashable { case blurIn, opacityIn, blurOut, opacityOut, ringIn, ringOut }
    /// Hidden, blurred by this much of the height.
    static let blur: CGFloat = 0.16
    let part: Part

    init(_ part: Part) { self.part = part }

    /// Seconds, and how far along.
    private static let curves: [Part: [(Double, Double)]] = [
        .opacityIn: [(0.10, 0), (0.13, 0.15), (0.15, 0.30), (0.17, 0.50), (0.19, 0.72), (0.21, 0.88), (0.24, 1)],
        // The artwork's edges show a little from 0.08, the words' from 0.14; most of it between 0.17
        // and 0.2.
        .blurIn: [(0.08, 0), (0.12, 0.10), (0.155, 0.20), (0.17, 0.30), (0.185, 0.48), (0.20, 0.78), (0.215, 0.90), (0.24, 0.96), (0.27, 1)],
        .opacityOut: [(0, 0), (0.025, 0.85), (0.05, 1)],
        .blurOut: [(0, 0), (0.025, 0.93), (0.05, 1)],
        // Of what's arrived, how much of a battery's ring shows: it comes in a little after, and goes
        // a little ahead.
        .ringIn: [
            (0.124, 0), (0.150, 0.25), (0.167, 0.42), (0.184, 0.55), (0.200, 0.65), (0.217, 0.72), (0.234, 0.78),
            (0.251, 0.83), (0.267, 0.87), (0.284, 0.90), (0.301, 0.93), (0.317, 0.95), (0.334, 0.98), (0.351, 0.99),
            (0.367, 1),
        ],
        .ringOut: [(0, 0), (0.013, 0.07), (0.030, 0.16), (0.046, 0.24), (0.063, 0.31), (0.080, 0.36), (0.096, 0.44), (0.113, 0.5), (0.163, 1)],
    ]

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        let curve = Self.curves[part]!
        guard let last = curve.last, time < last.0 else { return nil }
        var done = 0.0
        if let after = curve.firstIndex(where: { $0.0 > time }) {
            if after > 0 {
                let (t0, v0) = curve[after - 1], (t1, v1) = curve[after]
                done = v0 + (v1 - v0) * (time - t0) / (t1 - t0)
            }
        }
        return value.scaled(by: done)
    }
}

/// A battery's ring arriving a moment after its device, and leaving a little ahead of it, as the
/// iPhone's does beside AirPods.
struct RingArrival: ViewModifier {
    let leaving: Bool
    @State private var arrived = false

    func body(content: Content) -> some View {
        let shown = arrived && !leaving
        content
            .animation(.init(IslandCurve(shown ? .ringIn : .ringOut))) { $0.opacity(shown ? 1 : 0) }
            .onAppear { arrived = true }
    }
}

/// A battery as a ring, as AirPods' is in the Dynamic Island: green, or red at 20% and below,
/// already at its level as it fades in.
struct BatteryRing: View {
    let percent: Int
    let diameter: CGFloat
    let line: CGFloat
    /// Its level in numbers in its middle, how large, drawn at one size and scaled so its letters
    /// never jump, for a device running low or extended.
    var number: CGFloat = 0
    var numberScale: CGFloat = 1
    var numberShown = false

    static func color(for percent: Int) -> Color { percent <= 20 ? BatteryColor.red : BatteryColor.green }

    var body: some View {
        let color = Self.color(for: percent)
        ZStack {
            Circle().inset(by: line / 2).stroke(color.opacity(0.3), lineWidth: line)
            Circle().inset(by: line / 2)
                .trim(from: 0, to: CGFloat(percent) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(percent)")
                .font(.system(size: number, weight: .heavy))
                .foregroundStyle(color)
                .scaleEffect(numberScale)
                .opacity(numberShown ? 1 : 0)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityLabel("\(percent) percent")
    }
}

/// A state's symbol in its color, bouncing in as the iPhone's do; a timer that's done, shaking until
/// it's stopped. With Reduce Motion on, it does neither.
struct ArrivingSymbol: View {
    let symbol: String
    let color: Color
    let size: CGFloat
    let side: CGFloat
    var shakes = false
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SystemSymbol.glyph(symbol, size: size)
            .foregroundStyle(color)
            .frame(width: side, height: side)
            // Another, as a Focus changes while it shows.
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            .symbolEffect(.bounce, value: arrived && !reduceMotion)
            .symbolEffect(.wiggle, options: .repeat(.continuous), isActive: shakes && !reduceMotion)
            .onAppear { arrived = true }
    }
}

extension NotchTimer.State {
    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

/// A battery, as the iPhone draws one beside its level in the Dynamic Island: its body filled faintly
/// in its color, as far as it's charged brightly, its cap apart, measured from it.
struct BatteryGlyph: View {
    let level: BatteryLevel
    let color: Color
    let height: CGFloat

    /// Its height, and the space before it, by the notch's.
    static let height: CGFloat = 0.473
    static let gap: CGFloat = 0.173
    /// The body, the space before the cap and the cap, by its own height.
    private static let main: CGFloat = 1.88
    private static let space: CGFloat = 0.074
    private static let cap: CGFloat = 0.127

    static func width(height: CGFloat) -> CGFloat { height * (main + space + cap) }

    var body: some View {
        let width = height * Self.main, radius = height * 0.3
        HStack(spacing: height * Self.space) {
            ZStack(alignment: .leading) {
                Rectangle().fill(color.opacity(0.45))
                Rectangle()
                    .fill(color)
                    .frame(width: max(width * CGFloat(level.percent) / 100, height * 0.3))
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            RoundedRectangle(cornerRadius: height * Self.cap / 2, style: .continuous)
                .fill(color.opacity(0.45))
                .frame(width: height * Self.cap, height: height * 0.4)
        }
        .frame(width: Self.width(height: height), height: height)
        .accessibilityLabel(level.charging ? String(localized: "\(level.percent) percent, charging") : String(localized: "\(level.percent) percent"))
    }
}
