//
//  NowPlayingView.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI

/// The player inside the open notch, styled after the iPhone's Dynamic Island. Everything sits on
/// one grid: the same inset on the sides and bottom, the same gap between rows, and the buttons'
/// contact areas starting and ending on the edges the artwork and the timeline do.
struct NowPlayingView: View {
    /// Every button's contact area. The glyphs inside it differ in size; the contact areas don't.
    static let hitbox: CGFloat = 40
    static let sideColumnHeight =
        PlayerLayout.headerHeight + PlayerLayout.underArtist + PlayerLayout.timelineHeight + PlayerLayout.overSideControls + hitbox

    @EnvironmentObject private var nowPlaying: NowPlaying
    @ObservedObject private var output = AudioOutput.shared
    /// In Settings' small pictures it plays along, but asks the player app nothing: the player
    /// itself does that.
    @Environment(\.notchThumbnail) private var thumbnail
    @Environment(\.soundMenuChanged) private var soundMenuChanged
    @Environment(\.playerLayout) private var layout
    private let accentSource = AccentSource.artwork
    @AppStorage(Preferences.musicAccentTimeline) private var tintsProgress = false
    @Environment(\.picturedSettings) private var picturedSettings
    private var accentTimeline: Bool { picturedSettings.tintsProgress ?? tintsProgress }
    @Environment(\.closedNotch) private var closedNotch
    @AppStorage(Preferences.musicLeftButton) private var chosenLeft = ControlPlace.left.standard
    @AppStorage(Preferences.musicRightButton) private var chosenRight = ControlPlace.right.standard
    @Environment(\.picturedButtons) private var pictured
    @Environment(\.picturedOutput) private var picturedOutput
    @Environment(\.lyricsControl) private var lyricsControl
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.playerOnLight) private var onLight
    @Environment(\.playerKeys) private var keys
    @Environment(\.notchControls) private var pageShown
    @Environment(\.isEnabled) private var enabled
    @Environment(\.activityPreview) private var preview
    @Environment(\.notchOnScreen) private var onScreen
    @AppStorage(Preferences.musicDJButton) private var djButton = true
    /// The way the Mac's language reads, outside the rows that always run left to right.
    @Environment(\.layoutDirection) private var reading
    /// The clock and the scrolling titles only move, and options are only read, while it shows.
    let isVisible: Bool
    /// The artwork and the waveform are drawn by the notch, flying in from the closed notch; the
    /// player only marks where they land.
    let hero: Namespace.ID
    @State private var scrub: Double?
    @State private var soundPlace: PlayerControl?
    @State private var favoriteBursts = 0
    @State private var skipsBack = 0
    @State private var skipsForward = 0
    /// Moving the arrows on, a step at a time, while a skip button is held.
    @State private var heldArrows: Task<Void, Never>?
    /// Repeat's slash, which waits, after repeating one song, for the 1 to go first.
    @State private var repeatSlashed = true

    private var accent: Color { nowPlaying.accent(from: accentSource) }

    /// Unknown-length streams have no position to seek to, just like the DJ's spoken segments.
    /// The labels, pointer control and keyboard all use the same availability.
    private var hasTimeline: Bool {
        Self.timelineAvailable(hasMedia: nowPlaying.hasMedia, duration: nowPlaying.duration, djTalking: nowPlaying.djTalking)
    }

    static func timelineAvailable(hasMedia: Bool, duration: Double, djTalking: Bool) -> Bool {
        hasMedia && duration.isFinite && duration > 0 && !djTalking
    }

    /// Where the title and artist, the timeline and the controls start, below the padding.
    static func rows(_ layout: PlayerLayout, closed: CGSize) -> (header: CGFloat, timeline: CGFloat, controls: CGFloat) {
        // How far below the artwork's top the camera housing ends; what's under it starts there.
        let clearance = closed.height + PlayerLayout.cameraGap - PlayerLayout.padding
        switch layout {
        case .top:
            // The title and artist centered on the artwork, unless that puts them under the camera;
            // the timeline under whichever ends lower.
            let header = max((layout.artwork - PlayerLayout.headerHeight) / 2, clearance)
            let timeline = max(layout.artwork, header + PlayerLayout.headerHeight) + PlayerLayout.underTopRow
            return (header, timeline, timeline + PlayerLayout.timelineHeight + PlayerLayout.overTopControls)
        case .side:
            // The column starts right below the camera and its controls end on the artwork's bottom
            // edge, or on the column's own, should that be lower.
            let timeline = clearance + PlayerLayout.headerHeight + PlayerLayout.underArtist
            let height = max(layout.artwork - clearance, sideColumnHeight)
            return (clearance, timeline, clearance + height - hitbox)
        }
    }

    var body: some View {
        let rows = Self.rows(layout, closed: closedNotch)
        let headerTop = rows.header
        let content = layout.size(closed: closedNotch)
        let width = content.width - PlayerLayout.padding * 2
        let beside = layout.artwork + PlayerLayout.besideArtwork
        let column = width - beside
        let timelineTop = rows.timeline
        let controlsTop = rows.controls
        let rowLeading = layout == .top ? 0 : beside
        let rowWidth = layout == .top ? width : column
        ZStack(alignment: .topLeading) {
            artwork
            waveformPlace(headerTop: headerTop)
            // These remain the same views in both layouts. Their frames and positions follow the
            // notch's spring, preserving the scrubber, scrolling titles and control focus mid-move.
            header
                .frame(width: column, height: PlayerLayout.headerHeight, alignment: .topLeading)
                .padding(.leading, beside)
                .padding(.top, headerTop)
            timeline
                .frame(width: rowWidth, height: PlayerLayout.timelineHeight)
                .padding(.leading, rowLeading)
                .padding(.top, timelineTop)
            controls
                .frame(width: rowWidth, height: Self.hitbox)
                .padding(.leading, rowLeading)
                .padding(.top, controlsTop)
        }
        .frame(width: width, height: content.height - PlayerLayout.padding * 2, alignment: .topLeading)
        .padding([.horizontal, .top], PlayerLayout.padding)
        .animation(.easeInOut(duration: 0.4), value: accentSource)
        .animation(.easeInOut(duration: 0.4), value: accentTimeline)
        .animation(.easeInOut(duration: 0.4), value: leftSlot)
        .animation(.easeInOut(duration: 0.4), value: showsDJ)
        .animation(.easeInOut(duration: 0.4), value: rightSlot)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .onChange(of: isVisible) {
            if isVisible {
                if !thumbnail { nowPlaying.refreshOptions() }
            } else {
                soundPlace = nil
                soundMenuChanged(false)
            }
        }
        .onDisappear { soundMenuChanged(false) }
        .onChange(of: nowPlaying.title) { if isVisible, !thumbnail { nowPlaying.refreshOptions(songChanged: true) } }
        // Switched to a favorite, the star plays its save effect again, as it did when it was saved.
        .onChange(of: nowPlaying.favoritesSwitchedTo) { if isVisible, !thumbnail { favoriteBursts += 1 } }
        .onChange(of: usableControls, initial: true) { keys?.usable = usableControls }
        .onChange(of: soundControl, initial: true) { keys?.soundControl = soundControl }
        .onChange(of: keys?.presses) {
            guard let control = keys?.focus, usableControls.contains(control) else { return }
            press(control, fromKeys: true)
        }
        .onChange(of: keys?.focus) {
            guard onScreen, let control = keys?.focus, usableControls.contains(control) else { return }
            announce(control)
        }
        .task(id: ClockFollowed(visible: isVisible && !thumbnail, playing: nowPlaying.isPlaying, title: nowPlaying.title)) {
            // Keeps the clock, and the lyrics with it, exact while the player shows: from the moment
            // it opens or the song starts, and again as the player gets going, then every second.
            guard isVisible, !thumbnail, nowPlaying.isPlaying else { return }
            var waits = [0.1, 0.2, 0.3].makeIterator()
            while !Task.isCancelled {
                await nowPlaying.syncPosition()
                try? await Task.sleep(for: .seconds(waits.next() ?? 1))
            }
        }
        .task(id: isVisible) {
            // Keeps the star true to Music, and the DJ's button to Spotify, while the player shows.
            while isVisible, !thumbnail, !Task.isCancelled {
                await nowPlaying.syncFavorite()
                nowPlaying.syncDJ()
                // Soon while the DJ may have just stopped, so its button gives way to Shuffle quickly.
                try? await Task.sleep(for: .seconds(nowPlaying.djCheck))
            }
        }
    }

    /// The title and the artist, with room for the waveform at the end of the title's line, as on
    /// the iPhone. Both scroll when they don't fit.
    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                // The explicit badge follows the title and scrolls with it, as on the iPhone.
                MarqueeText(
                    text: nowPlaying.hasMedia ? nowPlaying.title : String(localized: "Not Playing"),
                    font: NotchType.title, active: isVisible, fills: false, explicit: nowPlaying.hasMedia && nowPlaying.explicit
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                MarqueeText(text: nowPlaying.artist, font: NotchType.detail, active: isVisible)
                    .foregroundStyle(NotchType.detailColor)
            }
            Color.clear
                .frame(width: PlayerLayout.waveform.width + waveformInset, height: PlayerLayout.waveform.height)
        }
    }

    /// Where the waveform lands. On top, as in macOS's own Now Playing activity, whose top row is the
    /// cover, the title and artist, a spacer and the waveform: at the row's end, centered on the cover.
    /// Beside the cover, at the end of the title's line, centered over the time left.
    private func waveformPlace(headerTop: CGFloat) -> some View {
        Color.clear
            .frame(width: PlayerLayout.waveform.width, height: PlayerLayout.waveform.height)
            .matchedGeometryEffect(id: Hero.openWaveform, in: hero)
            .padding(.top, layout == .top ? (layout.artwork - PlayerLayout.waveform.height) / 2 : headerTop)
            .padding(.trailing, waveformInset)
            .frame(maxWidth: .infinity, alignment: .topTrailing)
    }

    /// How far in from the edge the waveform's place ends.
    private var waveformInset: CGFloat { layout == .top ? 0 : PlayerLayout.waveformInset }

    /// Where the artwork lands. The notch draws it, and its spotlight, there.
    private var artwork: some View {
        Color.clear
            .frame(width: layout.artwork, height: layout.artwork)
            .matchedGeometryEffect(id: Hero.openArtwork, in: hero)
    }

    /// Elapsed time, the bar, and time left, on one line as on the iPhone, the times flush with
    /// the edges. It runs left to right in every language; only the times' digits change.
    /// How often the bar moves: as often as it takes to go a sixth of a pixel, or about that, its
    /// few hundred pixels across a song's length, a dozen times a second for a song of a few
    /// minutes, rather than redraw the notch every frame for no change to see.
    static func barTick(duration: TimeInterval) -> TimeInterval {
        min(max(duration / (barPixels * 6), 1.0 / 30), 0.5)
    }

    /// About how many pixels the bar is across.
    static let barPixels: Double = 400

    private var timeline: some View {
        Beating(every: 0.5, paused: !(isVisible && nowPlaying.isPlaying)) { now in
            // With nothing playing, no times and an empty bar, as on the iPhone.
            let playing = nowPlaying.hasMedia
            // A stream or a DJ segment without a known length has neither times nor seeking.
            let timed = hasTimeline
            // Nor does an app that won't be moved, such as a page in Safari that doesn't allow it:
            // as macOS's own bar, it shows where the song is and can't be dragged.
            let movable = timed && nowPlaying.canSeek
            let duration = timed ? nowPlaying.duration : 0
            let position = scrub.map { $0 * duration } ?? (playing ? nowPlaying.position(at: now) : 0)
            // Said on the times' half second, not on each of the bar's moves: writing a time out is
            // slow enough to show (profiled 2026-11-30).
            let spoken = timed ? String(localized: "\(Self.time(position)) of \(Self.time(duration))") : ""
            let lit = scrub != nil
            // Each time as wide as its own digits, as macOS's own Now Playing activity sets them.
            HStack(spacing: TimelineLook.besideBar) {
                Text(timed ? Self.time(position) : "--:--")
                // The bar on a clock of its own, every frame: on the times' half second, it moved a
                // pixel or more at a time, in jerks (the user, 2026-11-30).
                Beating(every: Self.barTick(duration: duration), paused: !(isVisible && nowPlaying.isPlaying) || scrub != nil) { now in
                    let shown = scrub.map { $0 * duration } ?? (playing ? nowPlaying.position(at: now) : 0)
                    Scrubber(
                        fraction: duration > 0 ? shown / duration : 0,
                        color: accentTimeline ? accent : barGray(lit: lit),
                        rest: .white.opacity(onLightBackground ? 0.2 : TimelineLook.rest),
                        spoken: spoken,
                        // Ten seconds at a time.
                        step: duration > 0 ? min(10 / duration, 1) : 0
                    ) { fraction in
                        nowPlaying.seek(to: fraction * duration)
                    }
                }
                .disabled(!movable)
                .keyRing(.position, in: Capsule(), outset: CGSize(width: 6, height: 0))
                Text(timed ? ClockText.left(Int(max(duration - position, 0).rounded())) : "--:--")
            }
            .font(NotchType.timeline)
            .foregroundStyle(lit ? timeLit : buttonGray)
            .modifier(
                TimelineDrag(
                    now: { duration > 0 ? nowPlaying.position(at: .now) / duration : 0 },
                    enabled: movable
                ) {
                    scrub = $0
                } onSeek: { fraction in
                    nowPlaying.seek(to: fraction * duration)
                }
            )
            .notchControl()
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(height: PlayerLayout.timelineHeight)
    }

    /// Five equal contact areas, their centers evenly spaced, the outer two starting and ending on the
    /// edges the artwork and the timeline do. Previous is on the left and next on the right in every
    /// language; the side buttons' own symbols still follow the language.
    private var controls: some View {
        EvenRow(leading: PlayerLayout.controlsInset, trailing: PlayerLayout.controlsInset) {
            // (Its places, in order: one side, the three transport controls, the other side.)
            if showsDJ {
                // As Spotify puts its DJ where shuffle was, while the DJ chooses the music.
                DJButton(talking: nowPlaying.djTalking && nowPlaying.isPlaying) {
                    nowPlaying.differentDJPicks()
                }
                .keyRing(.left)
                .transition(.opacity)
            } else {
                slot(leftSlot, at: .left)
                    .environment(\.layoutDirection, reading)
                    .keyRing(.left)
            }
            Group {
                GlyphButton(label: skipLabel(nowPlaying.remote.back, forward: false), hold: holding(forward: false)) {
                    press(.previous)
                } glyph: {
                    skipGlyph(nowPlaying.remote.back, forward: false)
                }
                .disabled(nowPlaying.remote.back == .none)
                .keyRing(.previous)
                GlyphButton(label: nowPlaying.isPlaying ? String(localized: "Pause") : String(localized: "Play")) {
                    press(.playPause)
                } glyph: {
                    PlayPauseSymbol(playing: nowPlaying.isPlaying)
                }
                .help(nowPlaying.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
                .keyRing(.playPause)
                GlyphButton(label: skipLabel(nowPlaying.remote.ahead, forward: true), hold: holding(forward: true)) {
                    press(.next)
                } glyph: {
                    skipGlyph(nowPlaying.remote.ahead, forward: true)
                }
                .disabled(nowPlaying.remote.ahead == .none)
                .keyRing(.next)
            }
            .foregroundStyle(TransportGlyph.color)
            // At half strength, as macOS's own are, with nothing to play.
            .disabled(!nowPlaying.hasMedia)
            slot(rightSlot, at: .right)
                .environment(\.layoutDirection, reading)
                .keyRing(.right)
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: Self.hitbox)
        .onChange(of: nowPlaying.options.repeatMode, initial: true) { old, new in
            let off = new.map { $0 == .off } ?? true
            guard off, old == .one else { return repeatSlashed = off }
            // From one song to none, the 1 goes first, then the slash comes.
            Task {
                try? await Task.sleep(for: .seconds(0.35))
                if nowPlaying.options.repeatMode == .off { repeatSlashed = true }
            }
        }
    }

    /// The two buttons as chosen, or as a picture has them.
    private var sides: ControlSides { pictured?.sides ?? ControlSides(left: chosenLeft, right: chosenRight) }
    private var leftSlot: PlayerSlot { sides.left }
    private var rightSlot: PlayerSlot { sides.right }

    /// As the options are, but for Repeat's slash, which comes a moment after the 1 goes.
    private func look(of slot: PlayerSlot) -> ControlLook {
        if slot == .output, let picturedOutput { return picturedOutput }
        var look = slot.look(options: nowPlaying.options, lyricsShown: lyricsControl.shown, output: output)
        if slot == .repeatMode { look.slashed = repeatSlashed }
        return look
    }

    @ViewBuilder private func slot(_ slot: PlayerSlot, at place: PlayerControl) -> some View {
        let options = nowPlaying.options
        // What the app doesn't offer is at half strength (see `TransportPress.disabled`).
        let state: (disabled: Bool, value: String?) =
            switch slot {
            case .favorite: (options.favorite == nil, Self.spoken(options.favorite))
            case .shuffle: (options.shuffle == nil, Self.spoken(options.shuffle))
            case .repeatMode: (options.repeatMode == nil, options.repeatMode?.rawValue.capitalized)
            case .lyrics: (!lyricsControl.available, Self.spoken(lyricsControl.available ? lyricsControl.shown : nil))
            case .output, .empty: (false, nil)
            }
        if slot == .empty {
            Color.clear.frame(width: Self.hitbox, height: Self.hitbox)
        } else {
            // One button keeps its symbol identity when the assigned control changes, so the
            // system can transition between its old and new symbols.
            IslandButton(
                look: look(of: slot), size: PlayerLayout.optionGlyph,
                burst: favoriteBursts, burstEnabled: slot == .favorite, burstColor: accent,
                label: slot.title, value: state.value
            ) {
                use(slot, at: place)
            }
            .disabled(state.disabled)
            .background {
                if !thumbnail {
                    SoundMenuPresenter(
                        isPresented: Binding(
                            get: { soundPlace == place },
                            set: { shown in
                                if !shown {
                                    soundPlace = nil
                                    soundMenuChanged(false)
                                }
                            }),
                        makeMenu: output.soundMenu
                    )
                }
            }
        }
    }

    /// An option's state as VoiceOver says a switch's.
    private static func spoken(_ on: Bool?) -> String? {
        on.map { $0 ? String(localized: "On") : String(localized: "Off") }
    }

    // MARK: The keyboard

    /// Spotify's DJ has the left button while it plays, unless it's turned off in Settings.
    private var showsDJ: Bool { pictured?.showsDJ ?? (djButton && nowPlaying.djPlaying) }

    /// The player stays mounted behind other activities and in previews. Only the visible,
    /// enabled page owns its keyboard actions and announcements.
    private var acceptsControls: Bool { isVisible && pageShown && enabled && !preview }

    /// Which of the sides is Sound Output, for the arrows to turn the sound up and down there.
    private var soundControl: PlayerControl? {
        guard acceptsControls else { return nil }
        if leftSlot == .output, !showsDJ { return .left }
        return rightSlot == .output ? .right : nil
    }

    /// The controls that can be used now, in the order Tab goes through them.
    private var usableControls: [PlayerControl] {
        guard acceptsControls else { return [] }
        let media = nowPlaying.hasMedia
        func usable(_ slot: PlayerSlot) -> Bool {
            switch slot {
            case .favorite: nowPlaying.options.favorite != nil
            case .shuffle: nowPlaying.options.shuffle != nil
            case .repeatMode: nowPlaying.options.repeatMode != nil
            case .output: true
            case .lyrics: lyricsControl.available
            case .empty: false
            }
        }
        var controls: [PlayerControl] = []
        if media { controls.append(.cover) }
        if lyricsControl.available { controls.append(.lyrics) }
        if keys?.hasLines == true { controls.append(.line) }
        if hasTimeline, nowPlaying.canSeek { controls.append(.position) }
        if showsDJ || usable(leftSlot) { controls.append(.left) }
        if media { controls += [.previous, .playPause, .next] }
        if usable(rightSlot) { controls.append(.right) }
        return controls
    }

    /// What a control does, by a click or from the keyboard. The progress bar is only moved.
    private func press(_ control: PlayerControl, fromKeys: Bool = false) {
        switch control {
        case .cover: nowPlaying.openSource()
        case .lyrics: lyricsControl.toggle()
        // The lines and an activity's buttons see to their own.
        case .line, .position, .activityFirst, .activitySecond, .activityThird, .activityFourth: break
        case .left:
            if showsDJ { nowPlaying.differentDJPicks() } else { use(leftSlot, fromKeys: fromKeys) }
        case .previous:
            if case .skip(let seconds) = nowPlaying.remote.back { return nowPlaying.skip(by: seconds) }
            skipsBack += 1
            nowPlaying.previous()
        case .playPause: nowPlaying.togglePlayPause()
        case .next:
            if case .skip(let seconds) = nowPlaying.remote.ahead { return nowPlaying.skip(by: seconds) }
            skipsForward += 1
            nowPlaying.next()
        case .right: use(rightSlot, fromKeys: fromKeys)
        }
    }

    /// The arrows for a song before or after, or the circled arrow for seconds back or ahead.
    @ViewBuilder
    private func skipGlyph(_ action: RemoteControls.Action, forward: Bool) -> some View {
        if case .skip(let seconds) = action {
            SecondsSkipSymbol(seconds: seconds)
        } else {
            SkipSymbol(forward: forward, skips: forward ? skipsForward : skipsBack)
        }
    }

    private func skipLabel(_ action: RemoteControls.Action, forward: Bool) -> String {
        guard case .skip(let seconds) = action else { return forward ? String(localized: "Next") : String(localized: "Previous") }
        let whole = Int(abs(seconds).rounded())
        return seconds < 0 ? String(localized: "Skip Back \(whole) Seconds") : String(localized: "Skip Forward \(whole) Seconds")
    }

    /// Held, the arrows keep moving on as if fast forwarding or rewinding, in every app, while the
    /// song fast forwards or rewinds (see `NowPlaying.hold`). The circled seconds hold only where the
    /// app itself fast forwards.
    private func holding(forward: Bool) -> ((Bool) -> Void)? {
        let action = forward ? nowPlaying.remote.ahead : nowPlaying.remote.back
        // The DJ's words have no length to wind on through: a long press skips them like any other.
        guard !nowPlaying.djTalking, action == .track || nowPlaying.remote.holds(forward: forward) else { return nil }
        return { down in
            nowPlaying.hold(forward: forward, down: down)
            guard action == .track else { return }
            heldArrows?.cancel()
            heldArrows = nil
            guard down else { return }
            heldArrows = Task { @MainActor in
                while !Task.isCancelled {
                    if forward { skipsForward += 1 } else { skipsBack += 1 }
                    try? await Task.sleep(for: .seconds(TransportHold.step))
                }
            }
        }
    }

    private func use(_ slot: PlayerSlot, fromKeys: Bool = false, at place: PlayerControl? = nil) {
        switch slot {
        case .favorite:
            if nowPlaying.options.favorite == false { favoriteBursts += 1 }
            nowPlaying.toggleFavorite()
        case .shuffle: nowPlaying.toggleShuffle()
        case .repeatMode: nowPlaying.cycleRepeat()
        case .output:
            let target = place ?? (keys?.focus == .left ? .left : (soundControl ?? .right))
            // Pressed again, it closes the menu it opened, as a menu's title does.
            if soundPlace == target {
                soundPlace = nil
                soundMenuChanged(false)
            } else {
                soundPlace = target
                soundMenuChanged(true)
            }
        case .lyrics: lyricsControl.toggle()
        case .empty: break
        }
    }

    /// Where the keys went, said to VoiceOver, as the same control is called anywhere else.
    private func announce(_ control: PlayerControl) {
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: words(for: control), .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func words(for control: PlayerControl) -> String {
        func named(_ slot: PlayerSlot) -> String {
            let options = nowPlaying.options
            let state: String? =
                switch slot {
                case .favorite: Self.spoken(options.favorite)
                case .shuffle: Self.spoken(options.shuffle)
                case .repeatMode: options.repeatMode?.rawValue.capitalized
                case .lyrics: Self.spoken(lyricsControl.shown)
                case .output, .empty: nil
                }
            return [slot.title, state].compactMap { $0 }.joined(separator: ", ")
        }
        return switch control {
        case .cover: String(localized: "Show Where It's Playing")
        case .lyrics: lyricsControl.shown ? String(localized: "Hide Lyrics") : String(localized: "Show Lyrics")
        case .line: String(localized: "Lyrics")
        case .position: String(localized: "Track Position")
        case .left: showsDJ ? "DJ" : named(leftSlot)
        case .previous: String(localized: "Previous")
        case .playPause: nowPlaying.isPlaying ? String(localized: "Pause") : String(localized: "Play")
        case .next: String(localized: "Next")
        case .right: named(rightSlot)
        case .activityFirst, .activitySecond, .activityThird, .activityFourth: ""
        }
    }

    /// In light mode the glass at the bottom of the notch shows light windows through it, and a light
    /// cover's colors are light too.
    private var onLightBackground: Bool { colorScheme == .light || onLight }

    /// The times' gray: macOS's own Now Playing activity sets them in secondary text, which on its dark
    /// glass is white at 55%. A light background would swallow it, so they're lighter there.
    private var buttonGray: Color {
        onLightBackground ? Color(white: 0.88) : PlayerLayout.timeGray
    }

    /// The times while the timeline is held: primary text, white at 85% on its dark glass.
    private var timeLit: Color {
        onLightBackground ? .white : Color(white: TimelineLook.held)
    }

    /// The bar's played part: secondary text's gray, primary's while held; on a light background, the
    /// lighter gray it had before, so it doesn't fade into it.
    private func barGray(lit: Bool) -> Color {
        if onLightBackground { return lit ? .white : .white.opacity(0.7) }
        return .white.opacity(lit ? TimelineLook.held : TimelineLook.played)
    }

    private static func time(_ seconds: Double) -> String {
        ClockText.of(Int(max(seconds, 0).rounded()))
    }
}

/// What the song's clock is followed for: read afresh whenever one of these changes.
private struct ClockFollowed: Hashable {
    let visible: Bool
    let playing: Bool
    let title: String
}

/// A transport button: a drawn glyph, with the same contact area as every other button, pressed as
/// macOS's own are.
private struct GlyphButton<Glyph: View>: View {
    /// A drawn glyph has no name of its own: what VoiceOver and Voice Control call it.
    let label: String
    /// Held past `TransportHold.delay`: called with true, then with false as it's let go, in place of
    /// the press.
    var hold: ((Bool) -> Void)? = nil
    let action: () -> Void
    @ViewBuilder let glyph: Glyph
    @State private var waiting: Task<Void, Never>?
    /// Holding, until let go.
    @State private var holding = false
    /// The press that held, which then does nothing as it's let go.
    @State private var swallowsRelease = false

    var body: some View {
        Button {
            if swallowsRelease { swallowsRelease = false } else { action() }
        } label: {
            glyph
        }
        .buttonStyle(IslandPress(transport: true, onPressChange: hold == nil ? nil : pressChanged))
        .notchControl()
        .accessibilityLabel(label)
        .onDisappear { pressChanged(false) }
    }

    /// As macOS's own button does: a press held long enough begins the hold, and letting go ends it.
    private func pressChanged(_ down: Bool) {
        waiting?.cancel()
        waiting = nil
        if down {
            swallowsRelease = false
            waiting = Task { @MainActor in
                try? await Task.sleep(for: .seconds(TransportHold.delay))
                guard !Task.isCancelled else { return }
                holding = true
                swallowsRelease = true
                hold?(true)
            }
        } else if holding {
            holding = false
            hold?(false)
        }
    }
}

/// Holding a skip button, as in macOS's own Now Playing activity: its button (LongPressingButton in
/// NowPlayingUI) waits a minimum time from the press, then rewinds or fast forwards until let go.
enum TransportHold {
    /// The minimum the play controls give their LongPressingButton in NowPlayingUI.
    static let delay: TimeInterval = 1
    /// How often the arrows move on while held: about as long as one press's move takes to settle.
    static let step: TimeInterval = 0.4
}

/// Skipping back or ahead by a number of seconds, as macOS's own button for it shows: the system's
/// circled arrow with the number, where it has one, at the size of the row's arrows.
struct SecondsSkipSymbol: View {
    let seconds: Double

    var body: some View {
        Image(systemName: Self.symbol(seconds))
            .font(.system(size: 24))
    }

    static func symbol(_ seconds: Double) -> String {
        let turn = seconds < 0 ? "counterclockwise" : "clockwise"
        let whole = Int(abs(seconds).rounded())
        let numbered = "\(whole).arrow.trianglehead.\(turn)"
        return NSImage(systemSymbolName: numbered, accessibilityDescription: nil) != nil ? numbered : "arrow.trianglehead.\(turn)"
    }
}

/// Buttons of equal size with their centers evenly spaced, from `leading` in from the left edge to
/// `trailing` in from the right.
private struct EvenRow: Layout {
    var leading: CGFloat
    var trailing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 280, height: NowPlayingView.hitbox)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let first = bounds.minX + leading, last = bounds.maxX - trailing
        let step = subviews.count > 1 ? (last - first) / CGFloat(subviews.count - 1) : 0
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: first + step * CGFloat(index), y: bounds.midY), anchor: .center, proposal: .unspecified)
        }
    }
}
