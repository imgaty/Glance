//
//  PlayerOptions.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import CoreImage
import SwiftUI

/// The player's layouts, after the iPhone's Dynamic Island: the same padding on every side, the
/// artwork up in the corner beside the camera, and the shorter title and artist centered on it,
/// below the camera.
enum PlayerLayout: String, CaseIterable, Identifiable {
    case top, side

    var id: Self { self }
    var title: String {
        switch self {
        case .top: String(localized: "Cover on top")
        case .side: String(localized: "Cover on the side")
        }
    }

    static var current: PlayerLayout {
        PlayerLayout(rawValue: UserDefaults.standard.string(forKey: Preferences.musicLayout) ?? "") ?? .top
    }

    /// Around everything, on every side, whatever the notch opens to.
    static let padding: CGFloat = 14
    /// Kept between the camera housing and anything below it, and anything beside it.
    static let cameraGap: CGFloat = 4
    static let besideCamera: CGFloat = 8
    static let titleSize: CGFloat = 14
    static let timeSize: CGFloat = 10
    /// Apple's gray for the artist: solid, so the background never tints it.
    static let secondary = Color(red: 158 / 255, green: 158 / 255, blue: 162 / 255)
    /// The times' gray in macOS's own Now Playing activity: secondary text, white at 55% on its dark
    /// glass, here solid for the same reason.
    static let timeGray = Color(white: 0.549)
    /// The title and the artist, one line each with no space between.
    static let headerHeight: CGFloat = 34
    static let waveform = CGSize(width: 21, height: 22)
    /// Between the artwork and what sits beside it.
    static let besideArtwork: CGFloat = 17
    static let timelineHeight: CGFloat = 16
    /// With the cover on top, between the cover (or the artist's line, if that ends lower) and the
    /// timeline: the bar sits as far below the cover, 16 points, as play and pause are below it.
    static let underTopRow: CGFloat = 13.5
    /// With the cover on the side, between the artist's line and the timeline: the bar sits as far
    /// below the artist's letters, 18 points from their baseline, as play and pause are below it.
    static let underArtist: CGFloat = 12
    /// Between the timeline and the controls, on top and beside the cover.
    static let overTopControls: CGFloat = 6.5
    static let overSideControls: CGFloat = 8
    /// The two option buttons' glyphs, smaller than the transport buttons' (see `TransportGlyph`).
    static let optionGlyph: CGFloat = 17.5
    /// The open notch's bottom corners, for the usual notch: half the height of what opens
    /// shortest, so anything round at its ends is concentric with them (see `NotchModel.corners`).
    static let cornerRadius: CGFloat = 38.5

    /// On the side, as tall as the column beside it around the usual notch (22 + 34 + 12 + 16 + 8 +
    /// 40), so it still sets the player's height and the controls end on its bottom edge.
    var artwork: CGFloat { self == .top ? 60 : 132 }

    /// How far in from the controls' row its outer contact areas' centers are: the circles' edges sit
    /// on the padding, lined up with the artwork and the times.
    static let controlsInset: CGFloat = NowPlayingView.hitbox / 2
    /// The waveform sits centered over the time left, as on the iPhone; "−0:00" is the width taken.
    static let waveformInset: CGFloat = {
        let font = NSFont.monospacedDigitSystemFont(ofSize: timeSize, weight: .medium)
        let width = ((ClockText.minusSign + "0:00") as NSString).size(withAttributes: [.font: font]).width
        return max((width - waveform.width) / 2, 0)
    }()
    /// A thumbnail's corners, by its side, as the iPhone rounds them.
    static let thumbnailCorner: CGFloat = 0.2237
    /// The artwork's corners: concentric with the notch's with the cover on the side, in its corner,
    /// and a thumbnail's on top.
    var artworkRadius: CGFloat { self == .top ? artwork * Self.thumbnailCorner : Self.cornerRadius - Self.padding }

    /// The open notch's size around a camera housing of the given size. It's wide enough that the
    /// artwork, up in its corner, stays clear of the housing.
    func size(closed: CGSize) -> CGSize {
        let p = Self.padding
        let besideCamera = closed.width + 2 * (p + artwork + Self.besideCamera)
        let (width, height): (CGFloat, CGFloat) =
            switch self {
            case .top:
                // The controls' contact areas end the padding's width from the bottom edge, as the outer
                // ones do from the sides.
                (
                    max(p * 2 + 280, besideCamera),
                    p + max(artwork, closed.height + Self.cameraGap - p + Self.headerHeight) + Self.underTopRow + Self.timelineHeight
                        + Self.overTopControls + NowPlayingView.hitbox + p
                )
            case .side:
                // The column beside the artwork starts below the camera.
                (
                    max(p * 2 + artwork + Self.besideArtwork + 280, besideCamera),
                    p + max(artwork, closed.height + Self.cameraGap - p + NowPlayingView.sideColumnHeight) + p
                )
            }
        return CGSize(width: (width / 2).rounded(.up) * 2, height: height)
    }
}

extension EnvironmentValues {
    /// The closed notch's size: the camera housing, on displays that have one.
    @Entry var closedNotch = CGSize(width: 185, height: 32)
    /// The notch's current layout, which changes in step with its size.
    @Entry var playerLayout = PlayerLayout.top
    /// The notch itself on the screen, rather than a picture of it.
    @Entry var notchOnScreen = false
    /// The waveform is macOS's to move (see `LiveBars`), as it is in the notch on the screen: in
    /// Settings' large picture too, but not in those drawn whole as one picture, which can't hold it.
    @Entry var livesBars = false
    /// What an opened activity shows at its trailing end grows out of where it showed beside the
    /// camera: not while another activity is detached in that side's place, when it fades in.
    @Entry var trailingGrows = true
    /// Settings' pictures of the notch on pages not shown: nothing in them moves.
    @Entry var notchPaused = false
    /// Settings' small pictures of the notch, drawn whole at their own size: the glass as it looks,
    /// and the cover still.
    @Entry var notchThumbnail = false
    /// The Settings header can be retargeted before a page has finished appearing.
    @Entry var previewPageMotion = false
    /// A light cover's colors are behind the player, so its grays have to be lighter.
    @Entry var playerOnLight = false
    @Entry var lyricsControl = LyricsControl()
    /// Where the welcome tour's pointer is, in the notch's own points from its top left
    /// (`NotchView.bodySpace`), so what's in the notch answers it as it answers the real one.
    @Entry var demoPointer: CGPoint? = nil
    /// It's pressing what it's on.
    @Entry var demoPressing = false
    /// The player's outer buttons as a picture has them, rather than as they're chosen, and what its Sound
    /// Output plays to meanwhile.
    @Entry var picturedButtons: PicturedButtons? = nil
    @Entry var picturedOutput: ControlLook? = nil
    /// Whether a picture's song has its moving cover.
    @Entry var picturedMovingCover = PicturedMovingCover.never
}

/// A control in use in a picture of the player.
enum PicturedControl: Hashable {
    case slot(PlayerSlot)
    /// Spotify's.
    case dj

    /// Where it's pictured: where it is, or, not in the player, where a click would put it (see
    /// `ControlSides`). Spotify's DJ always has the left button's place.
    func place(in sides: ControlSides, after last: ControlPlace? = nil) -> ControlPlace {
        guard case .slot(let control) = self else { return .left }
        return sides.place(for: control, after: last)
    }
}

/// The player's outer buttons in a picture: with one shown in use, or while they're being arranged.
struct PicturedButtons: Equatable {
    var sides: ControlSides
    var showsDJ = false

    /// As they're chosen, with this one among them.
    static func with(_ control: PicturedControl, in chosen: ControlSides, after last: ControlPlace?) -> PicturedButtons {
        guard case .slot(let slot) = control else { return PicturedButtons(sides: chosen, showsDJ: true) }
        var sides = chosen
        sides[control.place(in: chosen, after: last)] = slot
        return PicturedButtons(sides: sides)
    }
}

enum PicturedMovingCover {
    case never
    /// Looked up and made ready, behind the still one.
    case ready
    case moves
}

extension CGRect {
    /// Whether the tour's pointer is over this, in the notch's own points.
    func holds(_ pointer: CGPoint?) -> Bool { pointer.map(contains) ?? false }
}

extension View {
    /// Says when the tour's pointer comes onto this and when it leaves. Where it is, is read only while
    /// there is such a pointer: every button kept its own place, and so was made again, with the
    /// notch laid out a second time, on every frame of the player opening (2026-12-21).
    func onDemoHover(_ pointer: CGPoint?, action: @escaping (Bool) -> Void) -> some View {
        onGeometryChange(for: Bool.self) { proxy in
            pointer != nil && proxy.frame(in: .named(NotchView.bodySpace)).holds(pointer)
        } action: {
            action($0)
        }
    }
}

/// The artwork's colors behind the open player: tinting the glass as it's set, as a spotlight
/// around the cover, or not at all. The raw values keep earlier choices; "spotlight" was
/// Fullscreen, which is gone, and goes back to the first of these. `Tint` was first called Replace
/// glass, until it tinted the glass rather than taking its place (the user, 2026-12-07).
enum MusicBackground: String, CaseIterable, Identifiable {
    case tint = "artwork"
    case spotlight = "cover"
    case none

    var id: Self { self }
    var title: String {
        switch self {
        case .tint: String(localized: "Tint")
        case .spotlight: String(localized: "Spotlight")
        case .none: String(localized: "None")
        }
    }
}

/// Where the player's color comes from: the playing artwork, the Mac's accent color, or one of the
/// colors System Settings offers for it. Always the artwork's now: the choice was taken out of
/// Settings (the user, 2026-12-05), and settings change 3 deletes it.
enum AccentSource: String, CaseIterable, Identifiable {
    case artwork, system, blue, purple, pink, red, orange, yellow, green, graphite

    var id: Self { self }
    var title: String {
        switch self {
        case .artwork: String(localized: "Cover")
        case .system: String(localized: "System")
        default: rawValue.capitalized
        }
    }

    /// nil for the artwork's, which changes with the song.
    var color: Color? { nsColor.map(Color.init(nsColor:)) }

    var nsColor: NSColor? {
        switch self {
        case .artwork: nil
        case .system: .controlAccentColor
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .pink: .systemPink
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .graphite: .systemGray
        }
    }
}

/// A palette's own wash, as the artwork's colors are: patches of its colors, lighter, deeper, and a
/// touch warmer and cooler, softly blurred together, so the swirl has shades to move through. Without
/// a color, as for a cover in black and white, a soft white's.
@MainActor
enum AccentWash {
    private static var made: [String: NSImage] = [:]
    private static let context = CIContext()

    static func image(for palette: [NSColor]) -> NSImage? {
        let colors = (palette.isEmpty ? [NSColor(white: 0.92, alpha: 1)] : palette).compactMap { $0.usingColorSpace(.sRGB) }
        guard let first = colors.first else { return nil }
        let key = colors.map { "\($0.redComponent) \($0.greenComponent) \($0.blueComponent)" }.joined(separator: " ")
        if let image = made[key] { return image }
        // The first color most, the others taking their turns.
        let second = colors.count > 1 ? colors[1] : first, third = colors.count > 2 ? colors[2] : second
        func shade(_ color: NSColor, hue shift: CGFloat, saturation s: CGFloat, brightness b: CGFloat) -> CGColor {
            NSColor(
                hue: (color.hueComponent + shift + 1).truncatingRemainder(dividingBy: 1), saturation: min(max(color.saturationComponent * s, 0), 1),
                brightness: min(max(color.brightnessComponent * b, 0), 1), alpha: 1
            ).cgColor
        }
        // Where each patch is, how big, and which shade.
        let patches: [(x: CGFloat, y: CGFloat, radius: CGFloat, color: CGColor)] = [
            (0.22, 0.28, 0.5, shade(first, hue: 0, saturation: 1, brightness: 1)),
            (0.78, 0.22, 0.45, shade(second, hue: 0.06, saturation: 1.1, brightness: 0.72)),
            (0.62, 0.74, 0.55, shade(third, hue: -0.06, saturation: 0.9, brightness: 1.05)),
            (0.16, 0.82, 0.42, shade(first, hue: 0, saturation: 0.45, brightness: 1.25)),
            (0.88, 0.86, 0.42, shade(second, hue: 0, saturation: 1.15, brightness: 0.4)),
            (0.48, 0.46, 0.3, shade(first, hue: 0.03, saturation: 0.65, brightness: 1.2)),
        ]
        let side = 64
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let bitmap = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        bitmap.setFillColor(shade(first, hue: 0, saturation: 1, brightness: 0.7))
        bitmap.fill(CGRect(x: 0, y: 0, width: side, height: side))
        for patch in patches {
            let center = CGPoint(x: patch.x * CGFloat(side), y: patch.y * CGFloat(side))
            let clear = patch.color.copy(alpha: 0) ?? patch.color
            guard let gradient = CGGradient(colorsSpace: space, colors: [patch.color, clear] as CFArray, locations: [0, 1]) else { continue }
            bitmap.drawRadialGradient(
                gradient, startCenter: center, startRadius: 0, endCenter: center,
                endRadius: patch.radius * CGFloat(side), options: [])
        }
        guard let drawn = bitmap.makeImage() else { return nil }
        let input = CIImage(cgImage: drawn)
        let soft = input.clampedToExtent().applyingGaussianBlur(sigma: 5)
        guard let output = context.createCGImage(soft, from: input.extent) else { return nil }
        let image = NSImage(cgImage: output, size: NSSize(width: side, height: side))
        made[key] = image
        return image
    }
}

/// What dims while the song is paused, the cover and the colors behind the player, dims by the
/// same amount, whatever is playing. The lyrics keep their colors, as Music's do.
enum PausedLook {
    /// How much of its brightness each keeps.
    static let kept = 0.6
}

/// What the buttons on either side of the transport controls do, or that there's none.
enum PlayerSlot: String, CaseIterable, Identifiable {
    case favorite, shuffle, repeatMode = "repeat", output, lyrics, empty = "none"

    /// Every control there is, in the order Settings offers them.
    static let controls: [PlayerSlot] = [.favorite, .shuffle, .repeatMode, .output, .lyrics]

    var id: Self { self }
    var title: String {
        switch self {
        case .favorite: String(localized: "Favorite")
        case .shuffle: String(localized: "Shuffle")
        case .repeatMode: String(localized: "Repeat")
        case .output: String(localized: "Sound Output")
        case .lyrics: String(localized: "Lyrics")
        case .empty: String(localized: "None")
        }
    }

    var symbol: String {
        switch self {
        case .favorite: "star"
        case .shuffle: "shuffle"
        case .repeatMode: "repeat"
        case .output: "speaker.wave.2"
        case .lyrics: "quote.bubble"
        case .empty: "circle.dashed"
        }
    }

    /// What it does, in a few words.
    var summary: String {
        switch self {
        case .favorite: String(localized: "Add the song to favorites.")
        case .shuffle: String(localized: "Turn shuffle on or off.")
        case .repeatMode: String(localized: "Repeat all songs or one song.")
        case .output: String(localized: "Choose where audio plays.")
        case .lyrics: String(localized: "Show lyrics for the song.")
        case .empty: ""
        }
    }
}

/// How a control looks now: its symbol, how far a variable one is drawn, and whether it's struck
/// through, as an option that's off.
struct ControlLook: Equatable {
    var symbol: String
    var value: Double? = nil
    var slashed = false
}

extension PlayerSlot {
    /// With the playing app's options as they are. Sound Output's is the device playing now, like
    /// AirPods, or the speaker with as many of its waves lit as the volume has.
    @MainActor func look(options: PlaybackOptions, lyricsShown: Bool = false, output: AudioOutput) -> ControlLook {
        switch self {
        case .favorite: ControlLook(symbol: options.favorite == true ? "star.fill" : symbol)
        case .shuffle: ControlLook(symbol: symbol, slashed: options.shuffle != true)
        case .repeatMode: ControlLook(symbol: options.repeatMode == .one ? "repeat.1" : symbol, slashed: (options.repeatMode ?? .off) == .off)
        case .output: ControlLook(symbol: output.symbol, value: output.speakerLevel)
        case .lyrics: ControlLook(symbol: lyricsShown ? "quote.bubble.fill" : symbol)
        case .empty: ControlLook(symbol: symbol)
        }
    }
}

/// A control's symbol, drawn as the player draws it, in two tones of whatever color it's given (see
/// `ControlTones`).
struct ControlGlyph: View {
    let look: ControlLook
    var size = PlayerLayout.optionGlyph
    /// How much of the color shows. It's laid on the finished symbol, so where one tone lies over the
    /// other they don't add up to a third.
    var strength = TransportGlyph.sideStrength
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VariableControlSymbol(symbol: look.symbol, value: look.value ?? 1)
            // A new symbol comes at its own level: moved there while it grew, it was there whole at once.
            .transaction(value: look.symbol) { $0.animation = nil }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: look.value)
            .modifier(SecondTone(symbol: look.symbol, size: size))
            .modifier(Slashed(progress: look.slashed ? 1 : 0, weight: size * 0.075))
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.9), value: look.slashed)
            .font(.system(size: size, weight: .semibold))
            .compositingGroup()
            .opacity(strength)
    }
}

/// Where a control can go in the player: either side of the transport controls.
enum ControlPlace: String, CaseIterable, Identifiable {
    case left, right

    var id: Self { self }
    /// What the player has there as it comes.
    var standard: PlayerSlot { self == .left ? .favorite : .output }
}

/// The lyrics, for a lyrics button in the player: whether they show, whether the song has any to
/// show, and showing or hiding them. The notch hands it down.
struct LyricsControl {
    var shown = false
    var available = false
    var toggle: () -> Void = {}
}

extension NowPlaying {
    func accent(from source: AccentSource) -> Color {
        source.color ?? accent
    }
}

extension Color {
    /// The color as words in it read on black, at `opacity`: as it is, if that's already as clear
    /// as text needs (4.5 to 1); otherwise lifted toward white just until it is. A deep blue cover's
    /// color, the darkest, gets the most.
    func readableOnBlack(opacity: Double = 1, contrast: Double = 4.5) -> Color {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .white
        // Seen at an opacity over black, it's simply darker.
        let seen = [color.redComponent, color.greenComponent, color.blueComponent].map { $0 * opacity * color.alphaComponent }
        let lifted = { (t: CGFloat) in seen.map { $0 + (1 - $0) * t } }
        var low: CGFloat = 0, high: CGFloat = 1
        if Self.contrastOnBlack(lifted(0)) < contrast {
            for _ in 0..<16 {
                let middle = (low + high) / 2
                if Self.contrastOnBlack(lifted(middle)) < contrast { low = middle } else { high = middle }
            }
        } else {
            high = 0
        }
        let rgb = lifted(high)
        return Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    /// How a color stands out on black, as WCAG measures it: 1 to 21.
    static func contrastOnBlack(_ rgb: [CGFloat]) -> Double {
        func linear(_ c: CGFloat) -> Double {
            let c = Double(c)
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(rgb[0]) + 0.7152 * linear(rgb[1]) + 0.0722 * linear(rgb[2])
        return (luminance + 0.05) / 0.05
    }
}

/// The type of everything open in the notch, the same whatever's showing: a line and a quieter line
/// under it, as the player's title and artist, and one size of time.
enum NotchType {
    static let size = PlayerLayout.titleSize
    static let title = Font.system(size: size, weight: .semibold)
    static let detail = Font.system(size: size)
    static let detailColor = PlayerLayout.secondary
    /// The times either side of the player's progress bar: caption2 at medium weight, as in macOS's
    /// own Now Playing activity.
    static let timeline = Font.system(size: PlayerLayout.timeSize, weight: .medium).monospacedDigit()
    /// The words of a song, a size of their own, large enough to read along with, and their credits.
    static let lyricSize: CGFloat = 21
    static let lyric = Font.system(size: lyricSize, weight: .bold)
    static let credits = Font.system(size: 12)

    /// The time, by the notch's height, with its digits all as wide as each other.
    static func time(_ h: CGFloat) -> Font { .system(size: h * TimerLayout.time, weight: .semibold).monospacedDigit() }
}
