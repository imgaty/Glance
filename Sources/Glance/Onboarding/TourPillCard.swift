//
//  TourPillCard.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import SwiftUI

/// What one of the tour's pills opens to in the menu bar, as macOS 27.4 opens its own (the user, 2026-12-24: "just
/// simulate the actual macos code"): a card of glass under it, whose place, size, glass and springs are read from
/// MenuBarAgent, with the opened notch's own view of the activity on it.
@MainActor
final class TourPillCard {
    private let window: TourPanel
    private let presence = TourPill.Presence()
    /// Where the card is, without the room round it.
    let frame: CGRect

    static let widths: ClosedRange<CGFloat> = 260...408
    static let least: CGFloat = 60
    /// Under the menu bar, and from the display's sides at the least.
    static let gap: CGFloat = 1, edge: CGFloat = 8
    static let opens = Animation.spring(response: 0.5, dampingFraction: 0.8)
    static let folds = Animation.spring(response: 0.35, dampingFraction: 0.75)
    /// Room for the glass to come from and go to.
    private static let margin: CGFloat = 24

    init(_ opened: TourPillOpened, under pill: CGRect, on screen: NSScreen, menuBar: CGFloat) {
        let size = NSHostingView(rootView: opened).fittingSize
        frame = Self.frame(size, under: pill, on: screen.frame, menuBar: menuBar)
        let view = NotchHostingView(rootView: TourPillCardView(opened: opened, presence: presence))
        view.sizingOptions = []
        window = TourPanel(frame: frame.insetBy(dx: -Self.margin, dy: -Self.margin), content: view)
        window.level = TourPill.level
        window.becomesKeyOnlyIfNeeded = true
        window.orderFrontRegardless()
        // Laid out once, for it to come from there.
        window.displayIfNeeded()
        presence.isIn = true
    }

    static func frame(_ size: CGSize, under pill: CGRect, on screen: CGRect, menuBar: CGFloat) -> CGRect {
        let x = min(max(pill.midX - size.width / 2, screen.minX + edge), screen.maxX - edge - size.width)
        return CGRect(x: x, y: screen.maxY - menuBar - gap - size.height, width: size.width, height: size.height)
    }

    func fold() {
        presence.isIn = false
        window.ignoresMouseEvents = true
        Task { [window] in
            try? await Task.sleep(for: .seconds(0.6))
            window.orderOut(nil)
        }
    }
}

private struct TourPillCardView: View {
    let opened: TourPillOpened
    @ObservedObject var presence: TourPill.Presence

    var body: some View {
        GlassEffectContainer {
            if presence.isIn {
                opened
                    .modifier(TourPillGlass())
                    .glassEffectTransition(.materialize)
            }
        }
        .animation(presence.isIn ? TourPillCard.opens : TourPillCard.folds, value: presence.isIn)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The card's glass, its corners as round as half its height, up to a point.
struct TourPillGlass: ViewModifier {
    @State private var height = TourPillCard.least

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                height = $0
            }
            .glassEffect(BannerGlass.card, in: RoundedRectangle(cornerRadius: min(height / 2, 24), style: .continuous))
            // Its words are white, as every Live Activity's are.
            .environment(\.colorScheme, .dark)
    }
}

/// A Live Activity opened, made up: its buttons change only that.
struct TourPillOpened: View {
    let activity: PreviewActivity
    @ObservedObject var model: NotchModel
    let song: NowPlaying?

    init(_ activity: PreviewActivity, since start: Date, song: NowPlaying?, ended: @escaping () -> Void = {}) {
        (self.activity, self.song) = (activity, song)
        // There's no camera to go round.
        let model = NotchModel(closedSize: CGSize(width: 0, height: 32), layout: .top, hasCamera: false)
        model.rehearses = true
        model.endRehearsed = ended
        switch activity {
        case .timer: model.timer = .running(until: start + 300, total: 300)
        case .stopwatch: model.stopwatch = .running(since: start)
        case .call: model.call = ActivityTurns.call(since: start)
        case .airDrop: model.airdrop = ActivityTurns.airDrop
        case .voiceMemo: model.voiceMemo = .recording(since: start)
        case .screenRecording: model.screenRecording = .recording(since: start)
        case .recognition: model.recognition = .recognizing
        case .shortcut: model.shortcut = ShortcutShown(run: .fixture())
        default: break
        }
        self.model = model
    }

    var body: some View {
        content
            .environment(\.hasCamera, false)
            .frame(minWidth: TourPillCard.widths.lowerBound, minHeight: TourPillCard.least)
            .fixedSize()
    }

    private func fitted(_ width: CGFloat) -> CGFloat { min(max(width, TourPillCard.widths.lowerBound), TourPillCard.widths.upperBound) }

    /// What's left of the narrowest card, in the middle of a row that's as wide as what's at its ends.
    private func rest(_ width: CGFloat) -> CGFloat { max(TourPillCard.widths.lowerBound - width, 0) }

    @ViewBuilder private var content: some View {
        let h = model.closedSize.height
        if let clock = model.timer.map(ClockShown.timer) ?? model.stopwatch.map(ClockShown.stopwatch) {
            let name = activity == .timer ? String(localized: "Timer") : String(localized: "Stopwatch")
            let width = fitted(ExpandedTimerView.width(for: clock, name: name, restingHeight: h, camera: 0))
            ExpandedTimerView(shown: clock, name: name, restingHeight: h, camera: 0, width: width, actions: model.clockActions)
                .frame(width: width, height: ExpandedTimerView.height(for: clock, restingHeight: h))
                .environment(\.notchControls, true)
        } else if let call = model.call {
            ExpandedCallView(call: call, restingHeight: h, width: fitted(ExpandedCallView.width(for: call, restingHeight: h, closedWidth: 0)))
        } else if let transfer = model.airdrop {
            ExpandedAirDropView(shown: transfer, restingHeight: h, width: fitted(AirDropLayout.width(restingHeight: h, camera: 0)))
        } else if let recording = model.voiceMemo.map(Recording.voiceMemo) ?? model.screenRecording.map(Recording.screen) {
            // A memo's bars go on up to its time, with as much room for them as in the notch.
            let camera = activity == .voiceMemo ? 185 : rest(model.openWidth(of: recording))
            let width = activity == .voiceMemo ? RecordingLook.memoWidth(restingHeight: h, camera: camera) : model.openWidth(of: recording)
            ExpandedRecordingView(
                recording: recording, restingHeight: h, camera: camera, width: fitted(width), controlPermissionOverride: true,
                stopAction: { model.stopRehearsed(activity == .voiceMemo ? .voiceMemo : .screenRecording) }, openAction: {}
            )
            .environment(\.notchControls, true)
        } else if let state = model.recognition {
            MusicRecognitionActivityView(stateOverride: state, restingHeight: h, camera: rest(MusicRecognitionActivityView.width(for: state, restingHeight: h, camera: 0)))
        } else if let shortcut = model.shortcut {
            ShortcutRunView(shown: shortcut, restingHeight: h, camera: rest(ShortcutRunView.width(for: shortcut, restingHeight: h, camera: 0)))
        } else if let song {
            TourPlayerCard(song: song)
        }
    }
}

/// What's playing, its buttons, bar and type the sizes macOS's own card has them (read from NowPlayingUI on 27.3).
private struct TourPlayerCard: View {
    @ObservedObject var song: NowPlaying

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Group {
                    if let artwork = song.artwork { Image(nsImage: artwork).resizable().interpolation(.high).scaledToFill() } else { Color.white.opacity(0.2) }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.headline)
                    Text(song.artist).font(.body).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                WaveformGlyph(
                    color: song.accent(from: .artwork), flow: song.flow(from: .artwork), isPlaying: song.isPlaying, demo: song.picturedSound
                )
                .frame(width: 22, height: 19)
            }
            Beating(every: 0.25, paused: !song.isPlaying) { now in
                let at = song.position(at: now)
                HStack(spacing: 8) {
                    Text(Duration.seconds(at).formatted(.time(pattern: .minuteSecond)))
                    Scrubber(fraction: song.duration > 0 ? at / song.duration : 0, color: .white.opacity(0.55)) { song.seek(to: $0 * song.duration) }
                    Text(verbatim: "-" + Duration.seconds(max(song.duration - at, 0)).formatted(.time(pattern: .minuteSecond)))
                }
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
            }
            HStack(spacing: 45) {
                button("backward.fill", 24, "Previous") { song.previous() }
                Button(action: song.togglePlayPause) { PlayPauseSymbol(playing: song.isPlaying).frame(width: 32, height: 30) }
                button("forward.fill", 24, "Next") { song.next() }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(16)
        .frame(width: 320)
    }

    private func button(_ symbol: String, _ size: CGFloat, _ name: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: size)).contentShape(.rect) }.accessibilityLabel(name)
    }
}
