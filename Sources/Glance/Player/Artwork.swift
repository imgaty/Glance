//
//  Artwork.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI

/// The one artwork that flies between the closed notch and the open player, its corners rounding
/// from the closed notch's to the player's as it grows. The playing app's icon sits on its corner
/// in the player. Clicked, the cover or the icon goes where it plays from: its tab in the browser,
/// the playlist it plays from.
/// The cover drawn small, beside the camera or in the bubble: shrunk once, smoothly, to about the
/// pixels it fills there, rather than drawn from the full picture, hundreds of pixels across, at
/// every step. Drawn down from the full picture, it shimmered as the notch swelled and leaned under
/// the pointer, and looked soft (the user, 2026-11-29).
enum SmallCover {
    /// A little more than it fills, for the notch stretching under a press.
    static let room: CGFloat = 1.25

    /// A small cover, and the one it was made from, checked as well as its address: a new cover is
    /// often given the address of one that has gone, and showed as that one (2026-12-21).
    private struct Made {
        weak var artwork: NSImage?
        let pixels: Int
        let image: NSImage
    }

    @MainActor private static var made: [ObjectIdentifier: Made] = [:]

    @MainActor static func image(_ artwork: NSImage, side: CGFloat, scale: CGFloat) -> NSImage {
        let pixels = pixels(side: side, scale: scale)
        let key = ObjectIdentifier(artwork)
        if let made = made[key], made.artwork === artwork, made.pixels == pixels { return made.image }
        let image = shrink(artwork, to: pixels) ?? artwork
        if made.count > 8 { made.removeAll() }
        made[key] = Made(artwork: artwork, pixels: pixels, image: image)
        return image
    }

    static func pixels(side: CGFloat, scale: CGFloat) -> Int {
        Int((max(side, 1) * max(scale, 1) * room).rounded(.up))
    }

    /// The picture with its shorter side this many pixels, or nil when it's no bigger already.
    static func shrink(_ artwork: NSImage, to pixels: Int) -> NSImage? {
        guard pixels > 0, let picture = artwork.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let (width, height) = (CGFloat(picture.width), CGFloat(picture.height))
        let scale = CGFloat(pixels) / max(min(width, height), 1)
        guard scale < 1 else { return nil }
        let size = (width: max(Int((width * scale).rounded()), 1), height: max(Int((height * scale).rounded()), 1))
        let space = picture.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let context = CGContext(
                data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        guard let small = context.makeImage() else { return nil }
        return NSImage(cgImage: small, size: NSSize(width: size.width, height: size.height))
    }
}

/// The playing app's icon on the open cover, as one picture at the size it has there. macOS draws an
/// app's icon again for each size it's asked for, looking the Mac's languages up each time, so the
/// icon, growing with the cover, was drawn again on every frame of the player opening (2026-12-21).
enum AppBadge {
    static func image(_ icon: NSImage, side: CGFloat, scale: CGFloat) -> NSImage? {
        guard side > 0 else { return nil }
        var rect = CGRect(x: 0, y: 0, width: side, height: side)
        let hints: [NSImageRep.HintKey: Any] = [.ctm: AffineTransform(scale: max(scale, 1))]
        return icon.cgImage(forProposedRect: &rect, context: nil, hints: hints).map { NSImage(cgImage: $0, size: rect.size) }
    }
}

struct HeroArtwork: View {
    @EnvironmentObject private var nowPlaying: NowPlaying
    @ObservedObject private var motion = MotionArtworkStore.shared
    @Environment(\.playerLayout) private var layout
    @AppStorage(Preferences.musicAnimatedArtwork) private var movesChosen = true
    private var animated: Bool { movesChosen || picturedSettings.movesCover != nil }
    @AppStorage(Preferences.musicAppBadge) private var badgeChosen = false
    @Environment(\.picturedSettings) private var picturedSettings
    private var showsBadge: Bool { picturedSettings.showsAppIcon ?? badgeChosen }
    let isOpen: Bool
    /// The artwork's side in the closed notch.
    let restingSide: CGFloat
    /// The moving covers that can show a frame.
    @State private var readyVideos: Set<URL> = []
    @Environment(\.notchThumbnail) private var thumbnail
    /// A picture's song has its still cover, except where it shows the moving one.
    @Environment(\.picturedMovingCover) private var picturedMovingCover
    private var pictured: PicturedMovingCover { picturedSettings.movesCover.map { $0 ? .moves : .ready } ?? picturedMovingCover }
    @Environment(\.notchPaused) private var paused
    @Environment(\.displayScale) private var displayScale
    /// With Reduce Motion on, the cover is its picture, never the moving one.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The pointer on the open cover, which lifts it a little and lights it, and a click held on it,
    /// which squashes it down, as a soft button (see `CoverMotion`).
    @State private var coverHovered = false
    @State private var coverPressed = false
    /// The last cover shown, which the closed notch keeps as it folds once the music has gone,
    /// rather than a disc.
    @State private var lastArtwork: NSImage?
    /// The playing app's icon, drawn once at its size on the open cover (see `AppBadge`).
    @State private var badge: NSImage?
    /// A new song's cover turns in as the last one turns over (see `CoverTurn`): how far it has
    /// turned, and the face showing, counted in half turns.
    @State private var turn = 0.0
    @State private var face = 0
    /// The cover on that face, and its song, kept while the turn brings the next.
    @State private var faceArtwork: NSImage?
    @State private var faceSong = ""
    /// Its album, whose moving cover goes on playing on that face as it turns over.
    @State private var faceAlbum = MotionAlbum()
    /// The new cover and its song, waiting for the turn to bring its face round. Another that comes
    /// on the way takes its place, on the same turn.
    @State private var nextArtwork: NSImage?
    @State private var nextSong = ""
    @State private var nextAlbum = MotionAlbum()
    /// The wait for a new song's cover, which the last cover keeps showing for (see
    /// `CoverTurn.coverWait`).
    @State private var coverDue: Task<Void, Never>?
    /// The new cover's blur, as a share of its first, and its light, clearing.
    @State private var revealBlur = 0.0
    @State private var revealLight = 0.0
    /// Drawn from the full picture: while the player is open, opening or closing. Only at rest
    /// beside the camera is it the small one (see `SmallCover`). Swapped in the middle of the notch's
    /// motion, the two pictures faded into each other as each grew, a doubled cover (the user,
    /// 2026-11-30), so the swap is never animated, and back to the small one only once it's closed.
    @State private var full = false
    @State private var resting: Task<Void, Never>?
    /// Long enough for the notch's spring to settle closed.
    static let closingSettles: Duration = .milliseconds(700)
    /// When the cover lands in the open player, and long enough for it to. The pointer does nothing
    /// to it before then: opened by a click on the closed notch's cover, it flew out from under the
    /// pointer, and its lift, starting and stopping on the way, threw it off its path (the user,
    /// 2026-12-18: "the album cover jitters").
    @State private var lands = ContinuousClock.now
    static let openingSettles = 0.45
    /// The lift goes with the notch's own motion as it closes, never on a spring of its own.
    private var lifted: Bool { coverHovered && isOpen }

    /// The app icon's tile on the cover, as a share of the cover's side, so it grows and shrinks
    /// with the cover: 32 points on the cover on the side, 14 on top (the user, 2026-12-13); and how
    /// far past the cover's corner its corner is, as a share of the tile.
    static let badgeShare: CGFloat = 0.24
    static let badgePast: CGFloat = 0.12
    /// The whole icon's side on a cover this large: its tile is four fifths of it.
    static func badgeMark(on side: CGFloat) -> CGFloat { side * badgeShare / 0.8 }

    private func drawBadge(_ icon: NSImage) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { badge = AppBadge.image(icon, side: Self.badgeMark(on: layout.artwork), scale: displayScale) }
    }

    var body: some View {
        // Under the pointer, it lights and rises, with a soft shadow that spreads as it lifts and
        // draws in close as it's pressed down.
        let light: Double = lifted ? (coverPressed ? 0.04 : 0.08) : 0
        let shadow: Double = lifted ? (coverPressed ? 0.3 : 0.45) : 0
        let shadowRadius: CGFloat = lifted ? (coverPressed ? 4 : 14) : 6
        let shadowY: CGFloat = lifted ? (coverPressed ? 1.5 : 7) : 2
        let rise: CGFloat = lifted && !coverPressed && !reduceMotion ? -1.5 : 0
        // Exactly the square it's given: artwork that isn't square, like a video's thumbnail, is
        // cropped to fill it.
        card(light: light)
            // Only a picture: the button over it says what it does, and the title and artist what it is.
            .accessibilityHidden(true)
            .shadow(color: .black.opacity(shadow), radius: shadowRadius, y: shadowY)
            // The light and the shadow ease in and out, without the cover's bounce.
            .animation(CoverMotion.light, value: coverHovered)
            .animation(CoverMotion.light, value: coverPressed)
            .onChange(of: isOpen, initial: true) { _, open in
                resting?.cancel()
                var still = Transaction()
                still.disablesAnimations = true
                guard !open else {
                    return withTransaction(still) {
                        full = true
                        coverHovered = false
                        lands = .now + .seconds(Self.openingSettles / max(NotchMotion.pace, 0.01))
                    }
                }
                resting = Task { @MainActor in
                    try? await Task.sleep(for: Self.closingSettles)
                    guard !Task.isCancelled else { return }
                    withTransaction(still) {
                        full = false
                        coverHovered = false
                    }
                }
            }
            // Looked up when the player opens on a new album.
            .onChange(
                of: isOpen && animated && canMove ? [nowPlaying.catalogSong.artist, nowPlaying.catalogSong.album, nowPlaying.artwork == nil ? "" : "cover"] : [],
                initial: true
            ) {
                if isOpen, animated, canMove {
                    let song = nowPlaying.catalogSong
                    motion.load(
                        title: song.title, artist: song.artist, album: song.album,
                        albumID: nowPlaying.motionAlbumID, artwork: nowPlaying.artwork)
                }
            }
            .overlay { sourceButton }
            .overlay {
                // The playing app, on the artwork's corner. Click it to go there, as the cover. In
                // proportion to the cover in every layout, and as the cover flies; its corner just past the
                // cover's, which it moves with. An icon's tile fills four fifths of its image.
                if let icon = nowPlaying.appIcon {
                    GeometryReader { proxy in
                        let tile = min(proxy.size.width, proxy.size.height) * Self.badgeShare, past = tile * Self.badgePast
                        let mark = Self.badgeMark(on: min(proxy.size.width, proxy.size.height))
                        Button {
                            nowPlaying.openSource()
                        } label: {
                            Image(nsImage: badge ?? icon)
                                .resizable()
                                .frame(width: mark, height: mark)
                                .shadow(color: .black.opacity(0.4), radius: 2.5, y: 1)
                        }
                        .buttonStyle(IslandPress(highlight: false, contactSize: nil))
                        .notchControl(enabled: showsBadge && isOpen)
                        .position(x: proxy.size.width + past - tile / 2, y: proxy.size.height + past - tile / 2)
                    }
                    // It goes where the cover goes, which VoiceOver already names with the app.
                    .accessibilityHidden(true)
                    // Only its fading has timing of its own, as everything in the notch comes and goes;
                    // where it is and how large come with the cover's own motion.
                    .islandFade(isOpen && showsBadge)
                    .allowsHitTesting(showsBadge && isOpen)
                    // Drawn again each time the player opens, as the Mac's icons can change their look.
                    .onChange(of: [isOpen ? layout.artwork : 0, displayScale], initial: true) {
                        if isOpen { drawBadge(icon) }
                    }
                    .onChange(of: ObjectIdentifier(icon)) { drawBadge(icon) }
                }
            }
            .scaleEffect(isOpen && nowPlaying.hasMedia && !nowPlaying.isPlaying ? 0.85 : 1)
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: nowPlaying.isPlaying)
            // Lifted under the pointer, squashed while held, sprung back past its lift when let go.
            .scaleEffect(x: coverScale.width, y: coverScale.height)
            .offset(y: rise)
            .animation(CoverMotion.hover, value: coverHovered)
            .animation(coverPressed ? CoverMotion.press : CoverMotion.release, value: coverPressed)
            .onChange(of: isOpen) { _, open in
                if !open { coverPressed = false }
            }
    }

    /// The cover cut to its corners, with the moving cover over it, dimmed while paused, lit under
    /// the pointer, and turning over for a new song.
    private func card(light: Double) -> some View {
        Color.clear
            .overlay { picture }
            .overlay { movingCovers }
            // As Apple's: blurred before it's cut to its corners.
            .blur(radius: CoverTurn.blur * revealBlur)
            // Paused, the artwork dims and settles to 85 percent of its open size.
            .overlay(Color.black.opacity(nowPlaying.hasMedia && !nowPlaying.isPlaying ? 1 - PausedLook.kept : 0))
            .overlay(Color.white.opacity(light))
            .overlay(Rectangle().fill(Color.white.opacity(revealLight)).blendMode(.plusLighter))
            .clipShape(
                ArtworkShape(
                    small: restingSide, smallRadius: restingSide * ArtworkShape.restingRadius,
                    large: layout.artwork, largeRadius: layout.artworkRadius)
            )
            .modifier(CoverTurn(angle: turn, target: turn, face: face, reachedEdge: turnedToEdge))
    }

    /// The moving cover over its picture, in the open player, once it can show its first frame. A
    /// new song's cover turns in with both moving: the last one's plays on until it's edge on, and
    /// the new one's, made ready meanwhile, starts as its face comes round. The next song on the same
    /// album has the same one, which plays right through the turn.
    @ViewBuilder private var movingCovers: some View {
        if animated, canMove, !nowPlaying.djTalking {
            let next = motion.video(of: album)
            let shown = holdsMovingCover ? motion.video(of: faceAlbum) : next
            ForEach([shown, next == shown ? nil : next].compactMap { $0 }, id: \.self) { video in
                let ready = readyVideos.contains(video)
                MotionArtworkView(url: video, playing: isOpen && nowPlaying.isPlaying && video == shown && pictured != .ready) { ready in
                    if ready { readyVideos.insert(video) } else { readyVideos.remove(video) }
                }
                .opacity(isOpen && video == shown && ready && pictured != .ready ? 1 : 0)
                .animation(.easeInOut(duration: 0.5), value: ready)
                .animation(.easeInOut(duration: 0.5), value: pictured)
                .onDisappear { readyVideos.remove(video) }
            }
        }
    }

    /// The face is still the last song's, whose moving cover stays on it: its cover holds, or the
    /// new song has the same one still.
    private var holdsMovingCover: Bool { holdsFace || (faceArtwork != nil && song != faceSong && nowPlaying.hasMedia) }

    /// The cover's picture: the song's cover, Spotify's DJ, or a disc while nothing plays.
    private var picture: some View {
        // A cover coming or going fades, as the Dynamic Island's activities come and go; a new
        // song's turns in as the last one turns over, which keeps showing until it's edge on.
        ZStack {
            if nowPlaying.djTalking {
                // Spotify gives no picture while its DJ talks: its ring, moving with its voice.
                DJCover(talking: nowPlaying.isPlaying && !paused)
                    .transition(IslandMotion.fade)
            } else if let artwork = (holdsFace ? faceArtwork : nil) ?? nowPlaying.artwork
                ?? (isOpen || nowPlaying.hasMedia ? nil : lastArtwork)
            {
                // Beside the camera, shrunk once to about the pixels it fills there (see `SmallCover`).
                // The swap follows `full`, set apart from the notch's motion, never `isOpen`, which changes
                // within it.
                let drawn = full ? artwork : SmallCover.image(artwork, side: restingSide, scale: displayScale)
                Image(nsImage: drawn).resizable().interpolation(.high).antialiased(true).aspectRatio(contentMode: .fill)
                    .id(ObjectIdentifier(artwork))
                    .transition(IslandMotion.fade)
            } else {
                // A disc while nothing plays; a note for a song without artwork.
                GeometryReader { proxy in
                    Image(systemName: nowPlaying.hasMedia ? "music.note" : "opticaldisc.fill")
                        .font(.system(size: proxy.size.width * 0.34))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(.white.opacity(0.08))
                .transition(IslandMotion.fade)
            }
        }
        .animation(isOpen ? ToolMotion.bubble : IslandMotion.open, value: nowPlaying.artwork.map(ObjectIdentifier.init))
        .onChange(of: nowPlaying.artwork.map(ObjectIdentifier.init), initial: true) {
            if let artwork = nowPlaying.artwork { lastArtwork = artwork }
            coverChanged()
        }
        .onChange(of: song) {
            // Its cover comes a moment after its title, and may be the same, for the next song on
            // the same album.
            if faceArtwork != nil, song != faceSong, nowPlaying.hasMedia { awaitCover() }
        }
    }

    /// The song, as the cover turns for a new one.
    private var song: String { nowPlaying.title + "\u{1F}" + nowPlaying.artist }
    private var album: MotionAlbum { nowPlaying.motionAlbum }

    /// Never in the choices' small pictures, nor with Reduce Motion on.
    private var canMove: Bool { !thumbnail && !reduceMotion && (!nowPlaying.isDemo || pictured != .never) }
    /// A new song's cover, which comes in as the last one turns over, rather than fading in: while
    /// a cover shows and another song's comes, or while a turn is still bringing one. A cover coming
    /// or going, Spotify's DJ, the same song's cover again, and Reduce Motion fade, as they did.
    private func turnsOver(to artwork: NSImage?) -> Bool {
        guard let artwork, let faceArtwork, artwork !== faceArtwork, !reduceMotion, !nowPlaying.djTalking else { return false }
        return song != faceSong || nextArtwork != nil
    }

    /// The cover on the face stays: while the turn brings the next, and while a new song's is on
    /// its way.
    private var holdsFace: Bool { turnsOver(to: nowPlaying.artwork) || awaitsCover }

    /// A new song with no cover yet, while the last one still shows: it waits for the new one, until
    /// the wait gives the song the note.
    private var awaitsCover: Bool {
        nowPlaying.artwork == nil && faceArtwork != nil && song != faceSong && nowPlaying.hasMedia && !nowPlaying.djTalking
    }

    private func coverChanged() {
        let artwork = nowPlaying.artwork
        if awaitsCover { return awaitCover() }
        if artwork != nil { coverDue?.cancel() }
        guard turnsOver(to: artwork) else {
            faceArtwork = artwork
            (faceSong, faceAlbum) = (song, album)
            nextArtwork = nil
            return
        }
        let turning = nextArtwork != nil
        nextArtwork = artwork
        (nextSong, nextAlbum) = (song, album)
        guard !turning else { return }
        let step = CoverTurn.step(back: nowPlaying.cameBack)
        withAnimation(CoverTurn.spring) { turn += step }
    }

    /// The last cover waits for a new song's. If none comes, the song has none, and the note fades
    /// in; if the same is still there, it's the next song on the same album, and that song's now.
    private func awaitCover() {
        coverDue?.cancel()
        coverDue = Task { @MainActor in
            try? await Task.sleep(for: .seconds(CoverTurn.coverWait / NotchMotion.pace))
            guard !Task.isCancelled else { return }
            let none = nowPlaying.artwork == nil
            withAnimation(none ? (isOpen ? ToolMotion.bubble : IslandMotion.open) : nil) {
                guard nextArtwork == nil else { return }
                if none {
                    faceArtwork = nil
                    (faceSong, faceAlbum) = (song, album)
                } else if nowPlaying.artwork === faceArtwork {
                    (faceSong, faceAlbum) = (song, album)
                }
            }
        }
    }

    /// Far enough round for the new cover: it goes on blurred and lit, which clear.
    private func turnedToEdge(_ edge: Int) {
        guard edge != face else { return }
        face = edge
        guard let next = nextArtwork else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            faceArtwork = next
            (faceSong, faceAlbum) = (nextSong, nextAlbum)
            nextArtwork = nil
            revealBlur = 1
            revealLight = CoverTurn.light
        }
        withAnimation(CoverTurn.unblur) { revealBlur = 0 }
        withAnimation(CoverTurn.unlight) { revealLight = 0 }
    }

    /// Lifted under the pointer, squashed while held; with Reduce Motion on, it only lights.
    private var coverScale: CGSize {
        guard !reduceMotion else { return CGSize(width: 1, height: 1) }
        if coverPressed { return CoverMotion.squashed }
        return lifted ? CoverMotion.lifted : CGSize(width: 1, height: 1)
    }
}

/// How the open cover answers the pointer, as a soft button does: it lifts gently, with a little
/// bounce; pressed, it squashes down quickly, a little more in height than in width; let go, it
/// springs back on a looser spring, past its lift, and settles. With Reduce Motion on, none of it
/// bounces.
enum CoverMotion {
    static var hover: Animation { NotchMotion.spring(response: 0.45, dampingFraction: 0.55) }
    static var press: Animation { NotchMotion.spring(response: 0.16, dampingFraction: 0.82) }
    static var release: Animation { NotchMotion.spring(response: 0.48, dampingFraction: 0.45) }
    /// The light on it and its shadow.
    static let light = Animation.easeOut(duration: 0.3)

    static let lifted = CGSize(width: 1.04, height: 1.04)
    static let squashed = CGSize(width: 0.96, height: 0.935)
}

extension HeroArtwork {
    /// The open cover goes where it plays from (see `PlayingSource`).
    private var sourceButton: some View {
        let clickable = isOpen && nowPlaying.hasMedia
        return Button {
            nowPlaying.openSource()
        } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(PressReporting(pressed: $coverPressed))
        .keyRing(
            .cover, in: RoundedRectangle(cornerRadius: layout.artworkRadius + 3, style: .continuous), outset: CGSize(width: 3, height: 3)
        )
        .onContinuousHover { phase in
            guard isOpen, ContinuousClock.now >= lands else { return }
            var over = false
            if case .active = phase { over = clickable }
            if over != coverHovered { coverHovered = over }
        }
        .notchControl(enabled: clickable)
        .allowsHitTesting(clickable)
        .help(sourceName)
        .accessibilityLabel(sourceName)
        .accessibilityHidden(!clickable)
    }

    /// What clicking the cover does, by the app it goes to: one name for the tooltip and VoiceOver.
    private var sourceName: String {
        nowPlaying.appBundleID.flatMap(InstalledApps.name).map { String(localized: "Show in \($0)") } ?? String(localized: "Show Where It's Playing")
    }
}

/// A button that tells whether it's held down, so what it sits on can press in as a whole.
private struct PressReporting: ButtonStyle {
    @Binding var pressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, down in pressed = down }
    }
}

/// A rounded square whose corners follow its size: the closed notch's radius when small, the
/// player's when large, and in between while it flies.
struct ArtworkShape: Shape {
    /// The artwork's corner radius in the closed notch, for its side: iOS 27's island cover, style 7,
    /// rounds a 23-point square by 5.5 (`MRUArtworkCornerRadius`).
    static let restingRadius: CGFloat = 5.5 / 23

    var small: CGFloat
    var smallRadius: CGFloat
    var large: CGFloat
    var largeRadius: CGFloat

    /// The open size and its corner go from one layout's to the next's with the cover's frame, the
    /// cover beside the player to the cover over it: set at once, the corner jumped as it began.
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(large, largeRadius) }
        set { (large, largeRadius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let progress = min(max((rect.width - small) / max(large - small, 1), 0), 1)
        let radius = smallRadius + (largeRadius - smallRadius) * progress
        return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
    }
}

/// The artwork's light behind the open player: its colors flowing, as in Apple Music, or the accent
/// color's, darkened by `dim`. The notch gives it its shape: across the whole bottom, or a round
/// glow in a corner.
struct ArtworkLight: View {
    @EnvironmentObject private var nowPlaying: NowPlaying
    private let accentSource = AccentSource.artwork
    let dim: Double
    let active: Bool
    /// How much room the colors spread across.
    let spread: CGSize

    var body: some View {
        let flow = nowPlaying.lightFlow
        ZStack {
            // The same colors from one cover to the next: a new cover fades in over the last inside
            // them, as Apple's background fades it. They keep moving while the music's paused.
            if let flow {
                ArtworkSwirl(flow: flow, active: active, spread: spread, sound: nowPlaying.picturedSound)
                    .transition(.opacity)
            } else {
                nowPlaying.accent(from: accentSource)
                    .transition(.opacity)
            }
        }
        .overlay(Color.black.opacity(dim))
        .animation(.easeInOut(duration: 0.8), value: flow == nil)
        .animation(.easeInOut(duration: 0.5), value: dim)
        .animation(.easeInOut(duration: 0.5), value: accentSource)
    }
}

/// The colors' room, eased from one size to the next as the notch reshapes, while the picture in
/// it changes at once: drawn for the room it's going to, stretched a little on the way.
private struct SpreadFrame: ViewModifier, Animatable {
    var size: CGSize
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(size.width, size.height) }
        set { size = CGSize(width: newValue.first, height: newValue.second) }
    }

    func body(content: Content) -> some View {
        content.frame(width: size.width, height: size.height)
    }
}

/// The flowing colors (see `BackdropEngine`), all of them spread across the room given, rather than
/// the middle of them filling it: on a shape as wide as the notch, that would be a band, and a color
/// off to one side of the cover would never show. The music's pulse is inside them: on the bass the
/// cover's copies swell and gain contrast, on the treble they saturate, as Apple Music's do.
struct ArtworkSwirl: View {
    let flow: ArtworkFlow
    let active: Bool
    let spread: CGSize
    @ObservedObject private var engine: BackdropEngine
    @ObservedObject private var accessibility = SystemAccessibility.shared
    /// With Reduce Motion on, the colors move ten times slower, as Apple's do; the pulse stays.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What a picture's own song sounds like, rather than the music.
    private let sound: PicturedSound?

    init(flow: ArtworkFlow, active: Bool, spread: CGSize, sound: PicturedSound? = nil) {
        self.flow = flow
        self.active = active
        self.spread = spread
        self.sound = sound
        engine = sound == nil ? .live : .demo
    }

    var body: some View {
        // With Increase Contrast on, Apple's background holds still.
        let frozen = !active || accessibility.increasesContrast
        GeometryReader { proxy in
            Beating(every: 1.0 / BackdropMotion.frameRate, paused: frozen) { now in
                let t = now.timeIntervalSinceReferenceDate
                if let frame = engine.frame(for: flow, at: t, aspect: spread.width / max(spread.height, 1), reduceMotion: reduceMotion, frozen: frozen, sound: sound) {
                    Image(decorative: frame, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        // Pixels arrive at the renderer's cadence. A layout spring must not
                        // blend and retain a trail of old frames while the preview reshapes.
                        .transaction { $0.animation = nil }
                        // The picture's room eases with the notch as it reshapes, so its ends are
                        // never bare glass while the notch is still wider than the room it's taking.
                        .modifier(SpreadFrame(size: spread))
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                }
            }
        }
        .clipped()
    }
}
