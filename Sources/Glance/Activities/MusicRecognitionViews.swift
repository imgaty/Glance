//
//  MusicRecognitionViews.swift
//  Glance
//
//  Created by Gaty on 14/11/2026.
//

import SwiftUI

/// Music Recognition, as iOS 27 draws it in the Dynamic Island (`MusicRecognition.app`'s own
/// animation files and its views' names): Shazam's mark alone in Shazam's blue beside the camera,
/// light tracing it while it listens, and a waveform of what it hears at the right; opened, the mark
/// white on a blue disc, light turning round it, and "Listening…", then "Working on it…" and "Still
/// trying…" as it goes on. The mark and the disc are Apple's own files, played (`ShazamAnimation`).
enum ShazamLook {
    /// Shazam's blue, as Apple names it (`ShazamColor`), and its buttons' circle: the blue at about a
    /// quarter, measured on iOS 27.
    static let blue = Color(.sRGB, red: 0, green: 0x88 / 255, blue: 1)
    static let dim = Color(.sRGB, red: 8 / 255, green: 34 / 255, blue: 67 / 255)
    /// The opened disc's blue, where Apple's file can't be played (its `Layer 2`, the blue at 88%).
    static let disc = Color(.sRGB, red: 0, green: 117 / 255, blue: 237 / 255)
    /// Beside the camera, by the island's height, as iOS 27's: the mark's height and how far in it
    /// starts; the waveform's six bars, their width, pitch, shortest and tallest, and how far in.
    static let mark: CGFloat = 0.553
    static let markEdge: CGFloat = 0.237
    static let bars = 6
    static let bar: CGFloat = 2 / 36.7
    static let pitch: CGFloat = 3.9 / 36.7
    static let tallest: CGFloat = 11.3 / 36.7
    static let waveEdge: CGFloat = 0.21
    /// Opened, by the same height: its bars wider and taller, and how far before the ✕ they stop.
    static let openBar: CGFloat = 3.5 / 36.7
    static let openPitch: CGFloat = 5.3 / 36.7
    static let openTallest: CGFloat = 18.7 / 36.7
    static let waveGap: CGFloat = 20.7 / 36.7
    /// Its buttons' glyphs, by the island's height: the ✕ and its line, and the retry arrow.
    static let cross: CGFloat = 18.7 / 36.7
    static let crossLine: CGFloat = 2.36 / 36.7
    static let retry: CGFloat = 23.5 / 36.7
    /// The mark on its disc, by the disc's side.
    static let discMark: CGFloat = 0.667
    /// How much of its symbol's square the mark fills, tall and wide: the symbol leaves room for a
    /// circle round it, which isn't drawn.
    static let symbolInk: CGFloat = 0.59
    static let symbolWidth: CGFloat = 0.545
    /// After how long listening says it's still at it, and then that it's still trying.
    static let workingAfter: TimeInterval = 4
    static let tryingAfter: TimeInterval = 9
    /// How long "No song found." stays before it goes.
    static let showsNoMatch: TimeInterval = 4.7

    /// The waveform's width at that height, beside the camera or opened.
    static func waveWidth(_ h: CGFloat, opened: Bool = false) -> CGFloat {
        h * ((opened ? openPitch : pitch) * CGFloat(bars - 1) + (opened ? openBar : bar))
    }
    /// The mark's width at that height.
    static func markWidth(_ h: CGFloat) -> CGFloat { h * mark * symbolWidth / symbolInk }
}

/// Music recognition beside the camera, as iOS 27's: Shazam's mark at the left end, and at the right
/// a waveform of what it hears while it listens, or the cover of the song it found; in the bubble,
/// the mark.
struct MusicRecognitionCompactView: View {
    let state: MusicRecognitionActivity.State
    var minimal = false
    var leadingOnly = false
    var restingHeight: CGFloat = 32
    @ObservedObject private var activity = MusicRecognitionActivity.shared

    init(state: MusicRecognitionActivity.State, minimal: Bool = false, leadingOnly: Bool = false, restingHeight: CGFloat = 32) {
        self.state = state
        self.minimal = minimal
        self.leadingOnly = leadingOnly
        self.restingHeight = restingHeight
        // Made again as the notch closes over a song found: it starts on the song, not on a
        // waveform for a frame.
        _foundShown = State(initialValue: !state.isWorking)
    }

    static func wing(for state: MusicRecognitionActivity.State, restingHeight h: CGFloat) -> CGFloat {
        let gap = LiveActivityView.cameraGap
        let left = h * ShazamLook.markEdge + ShazamLook.markWidth(h) + gap
        let right = gap + ShazamLook.waveWidth(h) + h * ShazamLook.waveEdge
        return max(left, right)
    }

    var body: some View {
        let h = restingHeight
        Group {
            if minimal {
                ShazamMark(listening: state.isWorking, side: h * 0.5)
            } else {
                ZStack {
                    ShazamMark(listening: state.isWorking, side: h * ShazamLook.mark)
                        .frame(width: ShazamLook.markWidth(h))
                        .padding(.leading, h * ShazamLook.markEdge)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    trailing(h)
                        .padding(.trailing, h * ShazamLook.waveEdge)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .islandFade(!leadingOnly)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Music recognition, \(state.title)"))
        .onChange(of: state.isWorking) { _, working in
            // Listening gives way to the song it found as the island hands one thing to another
            // beside the camera: the waveform blurs out at once, and the cover, fetched already,
            // grows in out of the blur just after.
            withAnimation(Self.crossing(arriving: !working)) { foundShown = !working }
        }
    }

    /// Whether the found song's cover shows, rather than the waveform; changed with its own
    /// animation, as the notch around it may be updated without one.
    @State private var foundShown: Bool

    static func crossing(arriving: Bool) -> Animation {
        arriving ? .spring(response: 0.42, dampingFraction: 0.86).delay(0.06) : .easeIn(duration: 0.16)
    }

    private func trailing(_ h: CGFloat) -> some View {
        ZStack(alignment: .trailing) {
            ShazamWave(levels: activity.levels, height: h)
                .opacity(foundShown ? 0 : 1)
                .blur(radius: foundShown ? h * 0.08 : 0)
                .scaleEffect(foundShown ? 0.7 : 1, anchor: .trailing)
            if case .match(let song) = state, let url = song.artworkURL {
                SongCover(url: url, fetched: activity.cover)
                    .frame(width: h * ShazamLook.mark, height: h * ShazamLook.mark)
                    .clipShape(RoundedRectangle(cornerRadius: h * ShazamLook.mark * ArtworkShape.restingRadius, style: .continuous))
                    .opacity(foundShown ? 1 : 0)
                    .blur(radius: foundShown ? 0 : h * 0.1)
                    .scaleEffect(foundShown ? 1 : 0.7)
            }
        }
    }
}

/// A found song's cover: the one fetched before the song showed, or, if that failed, fetched now.
struct SongCover: View {
    let url: URL
    let fetched: NSImage?

    var body: some View {
        if let fetched {
            Image(nsImage: fetched).resizable().interpolation(.high).scaledToFill()
        } else {
            AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.2) }
        }
    }
}

/// Shazam's mark alone, in Shazam's blue, as beside the camera: Apple's own `compact-listening`
/// file, playing while it listens. `side` is the mark's height.
struct ShazamMark: View {
    let listening: Bool
    let side: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if ShazamAnimation.compact.available {
                ShazamAnimationView(animation: .compact, playing: listening && !reduceMotion)
                    .frame(width: side * ShazamAnimation.compact.reach, height: side * ShazamAnimation.compact.reach)
            } else {
                ShazamGlyph(side: side, tint: ShazamLook.blue)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// The mark white on Shazam's blue disc, as opened: Apple's own `expanded-listening` file, playing
/// while it listens. `side` is the disc's.
struct ShazamDisc: View {
    let listening: Bool
    let side: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if ShazamAnimation.expanded.available {
                ShazamAnimationView(animation: .expanded, playing: listening && !reduceMotion)
                    .frame(width: side * ShazamAnimation.expanded.reach, height: side * ShazamAnimation.expanded.reach)
            } else {
                ZStack {
                    Circle().fill(ShazamLook.disc)
                    ShazamGlyph(side: side * ShazamLook.discMark, tint: .white)
                }
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// The mark still, on the welcome tour's card and for a Mac without Apple's files: `shazam.logo` without its
/// ring, its ink `side` tall.
struct ShazamGlyph: View {
    let side: CGFloat
    let tint: Color

    var body: some View {
        Image(systemName: "shazam.logo")
            .resizable()
            .scaledToFit()
            .symbolRenderingMode(.palette)
            .foregroundStyle(tint, .clear)
            .frame(width: side / ShazamLook.symbolInk, height: side / ShazamLook.symbolInk)
            .frame(width: side, height: side)
    }
}

/// A waveform of what it hears, in Shazam's blue: six bars from bass to treble, drawn as the music's
/// waveform is (Apple's binned FFT, its bars' widths and rounding, each reading eased in over 80 ms),
/// in iOS 27's place and size for it; dots when it's quiet. `height` is the island's height beside
/// the camera; opened, it's wider and taller, as measured (the user, 2026-11-29: "the waveform
/// should be of the audio its listening to, and follow the same apple waveform system").
struct ShazamWave: View {
    @ObservedObject var levels: RecordingLevels
    let height: CGFloat
    var opened = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = CGSize(
            width: ShazamLook.waveWidth(height, opened: opened), height: height * (opened ? ShazamLook.openTallest : ShazamLook.tallest))
        let shown = reduceMotion ? WaveformGlyph.motionless : levels.bands
        ZStack(alignment: .topLeading) {
            ForEach(0..<AudioLevels.bands, id: \.self) { index in
                let rect = WaveformGlyph.bar(index, level: index < shown.count ? shown[index] : 0, in: size)
                RoundedRectangle(cornerRadius: WaveformGlyph.cornerRadius, style: .continuous)
                    .fill(ShazamLook.blue)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(reduceMotion ? nil : WaveformGlyph.readingCurve, value: shown)
        .accessibilityHidden(true)
    }
}

/// Music recognition opened, in one row, as the iPhone's: Shazam's mark on its blue disc at the left
/// end, light running round it while it listens, or the song's cover once it's found, which opens
/// the song; beside the camera "Listening…", then "Working on it…" and "Still trying…", or the
/// song and who it's by; at the right end the ✕ that cancels listening, and once it's over, what
/// there is to do next and Done.
struct MusicRecognitionActivityView: View {
    @ObservedObject var activity: MusicRecognitionActivity
    private let stateOverride: MusicRecognitionActivity.State?
    /// What the notch holds, drawn in place of the search's own state: put away, a found song stays
    /// as it was while the notch closes over it, rather than turning into Recognize Music under the
    /// fold. Its buttons still act on the search.
    private let held: MusicRecognitionActivity.State?
    let restingHeight: CGFloat
    let camera: CGFloat
    var revealed = true
    @Environment(\.activityPreview) private var preview

    init(
        activity: MusicRecognitionActivity? = nil, stateOverride: MusicRecognitionActivity.State? = nil, held: MusicRecognitionActivity.State? = nil,
        restingHeight: CGFloat = 32, camera: CGFloat = 185, revealed: Bool = true
    ) {
        self.activity = activity ?? .shared
        self.stateOverride = stateOverride
        self.held = held
        self.restingHeight = restingHeight
        self.camera = camera
        self.revealed = revealed
    }

    private var state: MusicRecognitionActivity.State { stateOverride ?? held ?? activity.state }

    enum Action: Hashable { case recognize, cancel, openSong, settings, done }

    /// In the order they stand. Opening a song found is its cover, at the left end.
    static func actions(for state: MusicRecognitionActivity.State) -> [Action] {
        if state.isWorking { return [.cancel] }
        switch state {
        case .idle: return [.recognize]
        case .match(let song): return song.musicURL != nil || song.webURL != nil ? [.openSong, .done] : [.done]
        case .denied: return [.settings, .done]
        case .restricted, .failure(.configuration): return [.done]
        // As the iPhone's: Try Again alone, and it goes by itself.
        case .noMatch: return [.recognize]
        default: return [.recognize, .done]
        }
    }

    static func controls(for state: MusicRecognitionActivity.State) -> [PlayerControl] {
        Array([PlayerControl.activityFirst, .activitySecond, .activityThird].prefix(actions(for: state).count))
    }

    /// Short enough to stop at the camera: what's happening, or the song found. The state's full
    /// name is said under the pointer and to VoiceOver.
    static func title(for state: MusicRecognitionActivity.State) -> String {
        switch state {
        case .idle: state.title
        case .noMatch: String(localized: "No song found.")
        case .requestingPermission, .denied, .restricted: String(localized: "Microphone")
        case .recognizing: listening(after: 0)
        case .match(let song): song.title
        case .failure: String(localized: "Unavailable")
        case .cancelled: String(localized: "Canceled")
        }
    }

    /// While it listens, as the iPhone's says it: "Listening…", then that it's working on it, then
    /// that it's still trying.
    static func listening(after seconds: TimeInterval) -> String {
        if seconds >= ShazamLook.tryingAfter { return String(localized: "Still trying…") }
        if seconds >= ShazamLook.workingAfter { return String(localized: "Working on it…") }
        return String(localized: "Listening…")
    }

    /// One short line under the title, where the iPhone has one: nothing while it listens, or when
    /// no song was found and Try Again is beside it.
    static func detail(for state: MusicRecognitionActivity.State) -> String {
        switch state {
        case .idle: String(localized: "Sends an audio signature to Shazam")
        case .requestingPermission: String(localized: "Allow microphone access")
        case .recognizing: ""
        case .match(let song): song.artist ?? String(localized: "Song Found")
        case .noMatch: ""
        case .denied: String(localized: "Allow it in System Settings")
        case .restricted: String(localized: "Restricted on this Mac")
        case .failure(.connection): String(localized: "Check your internet connection")
        case .failure(.recognition): String(localized: "Try again in a moment")
        case .failure(.configuration): String(localized: "Not available in this build")
        case .cancelled: String(localized: "Stopped listening")
        }
    }

    /// The whole of it, under the pointer and to VoiceOver: the state's full name, and what to do.
    static func explanation(for state: MusicRecognitionActivity.State) -> String {
        let more: String? =
            switch state {
            case .idle: String(localized: "Identifies a song with your microphone. An audio signature is sent to Shazam.")
            case .requestingPermission: String(localized: "Allow microphone access to recognize music.")
            case .denied: String(localized: "Allow Glance to use the microphone in System Settings, then try again.")
            case .restricted: String(localized: "Microphone access is restricted on this Mac.")
            case .failure(let failure): failure.message
            default: detail(for: state)
            }
        return [state.title, more].compactMap { $0 }.joined(separator: "\n")
    }

    private static func trailing(for state: MusicRecognitionActivity.State) -> [Action] { actions(for: state).filter { $0 != .openSong } }

    /// As wide as the iPhone's island: its words run on under the camera, so the notch holds still as
    /// they change.
    @MainActor
    static func width(for state: MusicRecognitionActivity.State, restingHeight h: CGFloat, camera: CGFloat) -> CGFloat {
        ActivityRowLayout.width(
            detail: detail(for: state), buttons: trailing(for: state).count, extra: state.isWorking ? waveRoom(h) : 0,
            metrics: metrics(for: state, restingHeight: h), restingHeight: h, camera: camera)
    }

    /// As the iPhone measures it: "No song found." on its own, taller row.
    static func metrics(for state: MusicRecognitionActivity.State, restingHeight h: CGFloat) -> ActivityRowMetrics {
        state == .noMatch ? .noMatch(h) : .recognition(h)
    }

    /// How tall it opens: its row, a little taller with its name alone (see `ActivityRowLayout.height`).
    static func height(for state: MusicRecognitionActivity.State, restingHeight h: CGFloat) -> CGFloat {
        ActivityRowLayout.height(title: title(for: state), detail: detail(for: state), metrics: metrics(for: state, restingHeight: h), restingHeight: h)
    }

    /// The waveform before the ✕ while it listens, and the room between them, as the iPhone's.
    static func waveRoom(_ h: CGFloat) -> CGFloat { ShazamLook.waveWidth(h, opened: true) + h * ShazamLook.waveGap }

    /// Its own blue for listening and trying again, as the iPhone's; white otherwise.
    static func tinted(_ action: Action, in state: MusicRecognitionActivity.State) -> Bool {
        (action == .cancel && state.isWorking) || (action == .recognize && state == .noMatch)
    }

    var body: some View {
        let h = restingHeight
        let actions = Self.actions(for: state)
        let controls = Self.controls(for: state)
        let failure = stateOverride == nil ? activity.actionFailure : nil
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let title =
                state == .recognizing
                ? Self.listening(after: (stateOverride == nil ? activity.listeningSince : nil).map { context.date.timeIntervalSince($0) } ?? 0)
                : Self.title(for: state)
            let metrics = Self.metrics(for: state, restingHeight: h)
            ActivityRow(
                restingHeight: h, camera: camera, width: Self.width(for: state, restingHeight: h, camera: camera), metrics: metrics,
                title: title, detail: failure ?? Self.detail(for: state), explanation: failure ?? Self.explanation(for: state),
                buttons: Self.trailing(for: state).count, extra: state.isWorking ? Self.waveRoom(h) : 0, revealed: revealed
            ) {
                if state != .noMatch { picture(metrics.pictureSide, opens: actions.first == .openSong) }
            } trailing: {
                if state.isWorking {
                    ShazamWave(levels: activity.levels, height: h, opened: true)
                        .padding(.trailing, h * ShazamLook.waveGap - metrics.buttonGap)
                }
                ForEach(Array(actions.enumerated()), id: \.element) { index, action in
                    if action != .openSong { button(action, control: controls[index], h) }
                }
            }
        }
        .accessibilityLabel(String(localized: "Music Recognition"))
    }

    @ViewBuilder private func picture(_ side: CGFloat, opens: Bool) -> some View {
        if case .match(let song) = state, let url = song.artworkURL {
            let cover = SongCover(url: url, fetched: activity.cover)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.2237, style: .continuous))
            if opens {
                Button { perform(.openSong) } label: { cover.contentShape(Rectangle()) }
                    .buttonStyle(IslandPress(highlight: false, contactSize: nil))
                    .notchControl()
                    .keyControl(.activityFirst, in: RoundedRectangle(cornerRadius: side * 0.2237, style: .continuous), outset: CGSize(width: 3, height: 3), spoken: title(for: .openSong)) {
                        perform(.openSong)
                    }
                    .accessibilityLabel(title(for: .openSong))
                    .help(title(for: .openSong))
                    .accessibilityIdentifier("recognition-openSong")
            } else {
                cover.accessibilityHidden(true)
            }
        } else if opens {
            Button { perform(.openSong) } label: { ShazamDisc(listening: false, side: side).contentShape(Circle()) }
                .buttonStyle(IslandPress(highlight: false, contactSize: nil))
                .notchControl()
                .keyControl(.activityFirst, outset: CGSize(width: 3, height: 3), spoken: title(for: .openSong)) { perform(.openSong) }
                .accessibilityLabel(title(for: .openSong))
                .help(title(for: .openSong))
                .accessibilityIdentifier("recognition-openSong")
        } else {
            ShazamDisc(listening: state.isWorking, side: side)
        }
    }

    private func title(for action: Action) -> String {
        switch action {
        case .recognize: return state == .idle ? String(localized: "Recognize Music") : String(localized: "Try Again")
        case .cancel: return String(localized: "Cancel")
        case .openSong:
            if case .match(let song) = state, song.musicURL != nil { return String(localized: "Open in Music") }
            return String(localized: "Open in Shazam")
        case .settings: return String(localized: "Microphone Settings")
        case .done: return String(localized: "Done")
        }
    }

    private func button(_ action: Action, control: PlayerControl, _ h: CGFloat) -> some View {
        let tinted = Self.tinted(action, in: state)
        let ink = tinted ? ShazamLook.blue : .white
        let side = Self.metrics(for: state, restingHeight: h).buttonSide
        return IslandCircleButton(control: control, height: h, tint: .white, label: title(for: action), fill: tinted ? ShazamLook.dim : nil, side: side) {
            perform(action)
        } glyph: {
            switch action {
            case .cancel, .done:
                CrossGlyph(height: h, color: ink, size: h * ShazamLook.cross, weight: h * ShazamLook.crossLine)
            case .recognize:
                Image(systemName: state == .idle ? "shazam.logo.fill" : "arrow.clockwise")
                    .font(.system(size: state == .idle ? h * 0.62 : h * ShazamLook.retry, weight: .medium))
                    .foregroundStyle(ink)
            case .settings:
                Image(systemName: "gearshape.fill")
                    .font(.system(size: h * 0.55, weight: .semibold))
                    .foregroundStyle(.white)
            case .openSong:
                EmptyView()
            }
        }
        .accessibilityIdentifier("recognition-\(String(describing: action))")
    }

    private func perform(_ action: Action) {
        guard !preview, stateOverride == nil else { return }
        switch action {
        case .recognize: activity.recognize()
        case .cancel: activity.cancel()
        case .openSong: activity.openSong()
        case .settings: activity.openMicrophoneSettings()
        case .done: activity.dismiss()
        }
    }
}
