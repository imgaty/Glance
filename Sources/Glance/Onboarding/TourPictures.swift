//
//  TourPictures.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import SwiftUI

/// The pictures beside the welcome tour's words, all in one place of this size, drawn as Trackpad settings
/// draws its gestures: an outline with nothing in it, white and blue, and one gray for what's in neither (the user,
/// 2026-12-24: "make every animation on a section at least 2 colors, white and blue, if that looks too saturated,
/// add one shade of gray and only one").
enum TourPicture {
    /// Dark, so the white and the blue stand out from it (the user, 2026-12-25).
    static let gray = Color(white: 0.34)
    /// As tall as three lines of a card's words under their title, with the button under them, so a picture
    /// goes from the top of the card to its bottom (the user, 2026-12-23), and as wide for that as the
    /// trackpad in Trackpad settings.
    static let size = CGSize(width: 138, height: 105)
    /// How much larger than that one, 96 points by 73 at the head of its page (macOS 27.3).
    static let scale = size.height / 73
    static let line: CGFloat = 2.5

    /// The screen, or the trackpad, it's drawn on.
    static let shape = RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)

    static var outline: some View {
        shape
            .strokeBorder(.white, lineWidth: line)
            .frame(width: size.width, height: size.height)
    }

    /// The notch at the top of a display, on its way from closed to open, to this size.
    static func notch(open: Double, height: CGFloat, width: CGFloat = 60, @ViewBuilder content: () -> some View) -> some View {
        let corner = (4 + 5 * open) * scale
        return UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous)
            .strokeBorder(.white, lineWidth: line)
            .overlay(alignment: .topLeading, content: content)
            .frame(width: max((32 + (width - 32) * open) * scale, 0), height: max((10 + (height - 10) * open) * scale, 0))
            .frame(width: size.width)
    }
}

/// Glance's icon, as large as it's seen: its picture has room around it, for its shadow.
struct TourIcon: View {
    let size: CGFloat
    /// Of the picture's 1024 points, on each side.
    fileprivate static let around: CGFloat = 100
    /// How large its whole picture is.
    static func whole(for size: CGFloat) -> CGFloat { size * 1024 / (1024 - around * 2) }

    var body: some View {
        let whole = Self.whole(for: size)
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .frame(width: whole, height: whole)
            .padding((size - whole) / 2)
            .accessibilityHidden(true)
    }
}

/// How far a hand is in a gesture on a drawn trackpad, each from 0 to 1.
struct TrackpadHand: Equatable {
    var seen = 0.0
    /// On the trackpad, rather than over it.
    var down = 0.0
    var gone = 0.0
    var trail = 0.0
}

/// The fingers of a hand on a drawn trackpad, going one way across it, or up or down it.
struct TrackpadFingers: View {
    let count: Int
    /// Right and down are 1.
    let way: CGSize
    let hand: TrackpadHand
    /// How much larger the trackpad is than the one in Trackpad settings.
    var scale = TourPicture.scale
    /// How far they go, in its own points, if that's not as far as there.
    var goes: CGFloat?

    private var goesAcross: Bool { way.width != 0 }
    private var finger: CGFloat { 11 * scale }
    private var gap: CGFloat { (count == 3 ? 16 : 15) * scale }
    private var travel: CGFloat { (goes ?? (!goesAcross ? 31.5 : count == 3 ? 22 : 27.5)) * scale }

    var body: some View {
        ZStack {
            ForEach(0..<count, id: \.self) { index in
                let size = (12.25 - 1.25 * hand.down) * scale
                ZStack {
                    trail.opacity(0.6 * hand.trail)
                    Circle().fill(.blue.opacity(0.25 + 0.75 * hand.down))
                        .strokeBorder(.blue, lineWidth: 1)
                        .frame(width: size, height: size)
                }
                .offset(place(of: index))
            }
        }
        .opacity(hand.seen)
    }

    /// Behind the finger, from its middle, gone within a finger's width of its edge.
    private var trail: some View {
        let long = finger / 2 + 10 * scale
        return Rectangle()
            .fill(
                LinearGradient(
                    colors: [.blue, .blue.opacity(0)], startPoint: UnitPoint(x: way.width > 0 ? 1 : 0, y: way.height > 0 ? 1 : 0),
                    endPoint: goesAcross ? UnitPoint(x: way.width > 0 ? 0 : 1, y: 0) : UnitPoint(x: 0, y: way.height > 0 ? 0 : 1))
            )
            .frame(width: goesAcross ? long : finger, height: goesAcross ? finger : long)
            .offset(x: -way.width * long / 2, y: -way.height * long / 2)
    }

    private func place(of index: Int) -> CGSize {
        let along = (hand.gone - 0.5) * travel
        // Three rest on a trackpad with the middle one furthest up, and sideways ones above its middle.
        let up = (count == 3 ? (index == 1 ? 11.8 : 7.3) : goesAcross ? 12.1 : 0) * scale
        return CGSize(width: (CGFloat(index) - CGFloat(count - 1) / 2) * gap + way.width * along, height: way.height * along - up)
    }
}

/// The Mac's own pointer, its tip where it's put, a little smaller while it's pressed.
struct TourPointer: View {
    let pressed: Double

    var body: some View {
        let arrow = NSCursor.arrow.image, hot = NSCursor.arrow.hotSpot, scale = TourPicture.scale
        Image(nsImage: arrow)
            .resizable()
            .frame(width: arrow.size.width * scale, height: arrow.size.height * scale)
            .scaleEffect(1 - 0.14 * pressed, anchor: UnitPoint(x: hot.x / arrow.size.width, y: hot.y / arrow.size.height))
            .offset(x: -hot.x * scale, y: -hot.y * scale)
    }
}

/// What's in the notch comes in as it opens, in its middle and never past its edge.
struct TourUnfold: ViewModifier {
    let open: Double

    func body(content: Content) -> some View {
        content
            .fixedSize()
            .scaleEffect(0.5 + 0.5 * open, anchor: .top)
            .opacity(TourFlight.ease(0.45, 0.95, open))
            .frame(maxWidth: .infinity)
    }
}

/// What's playing, for the notch being opened to it and closed: the cover, the title over the artist, and how far it has
/// got (the user, 2026-12-26: "remove the buttons readd the cover and song title and artist"; 2026-12-27: closed, it
/// "should show the player like in the first step").
struct TourPlaying: View {
    /// In the notch, on its way from closed to open.
    static func notch(open: Double) -> some View {
        TourPicture.notch(open: open, height: 36) { TourPlaying().modifier(TourUnfold(open: open)) }
    }

    var body: some View {
        let scale = TourPicture.scale, thin = 2.5 * scale
        VStack(alignment: .leading, spacing: 5 * scale) {
            HStack(spacing: 4 * scale) {
                RoundedRectangle(cornerRadius: 3 * scale, style: .continuous).fill(.white).frame(width: 13 * scale, height: 13 * scale)
                VStack(alignment: .leading, spacing: 3 * scale) {
                    Capsule().fill(.white).frame(width: 15 * scale, height: thin)
                    Capsule().fill(TourPicture.gray).frame(width: 10 * scale, height: thin)
                }
            }
            Capsule().fill(TourPicture.gray).frame(width: 44 * scale, height: thin)
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 17 * scale) }
        }
        .padding(.top, 8 * scale)
    }
}

/// The player in the open notch, where it's used: how far the song has got over the notch's own
/// buttons, white and gray alone (the user, 2026-12-25: "remove the cover and title keep just the play line and the
/// buttons", "only feature 2 colors, white and gray").
struct TourPlayer: View {
    /// Songs gone by, how far this one has got, and how far down the button for the next is, both from 0 to 1.
    let skips: Int
    let played: Double, pressed: Double

    // In Trackpad settings' own points.
    private static let notch = CGSize(width: 74, height: 36)
    /// From one button's middle to the next, and where they are down the notch.
    static let apart: CGFloat = 20, down: CGFloat = 22
    private static let around: CGFloat = 9, thin: CGFloat = 2.5, high: CGFloat = 10
    /// How large the buttons are beside the notch's own.
    private static let glyph: CGFloat = 0.5

    static func notch(skips: Int, played: Double, pressed: Double) -> some View {
        TourPicture.notch(open: 1, height: notch.height, width: notch.width) {
            TourPlayer(skips: skips, played: played, pressed: pressed).modifier(TourUnfold(open: 1))
        }
    }

    var body: some View {
        let scale = TourPicture.scale, wide = Self.notch.width - Self.around * 2
        VStack(spacing: (Self.down - Self.high / 2 - Self.around - Self.thin) * scale) {
            Capsule().fill(TourPicture.gray)
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: max(wide * played, Self.thin) * scale) }
                .frame(width: wide * scale, height: Self.thin * scale)
            HStack(spacing: 0) {
                button { SkipSymbol(forward: false, skips: 0) }
                button { PlayPauseSymbol(playing: true) }
                button { SkipSymbol(forward: true, skips: skips) }
                    .scaleEffect(1 - 0.18 * pressed)
            }
            .foregroundStyle(.white)
        }
        .padding(.top, Self.around * scale)
    }

    private func button(@ViewBuilder _ glyph: () -> some View) -> some View {
        let scale = TourPicture.scale
        return glyph().scaleEffect(Self.glyph * scale / 1.1).frame(width: Self.apart * scale, height: Self.high * scale)
    }
}

/// The bars that move with what's playing, large: as the notch's own do with the tour's song, which goes round without
/// an end, so they never rest nor start over (the user, 2026-12-27: "it was better if it looped better and moved for
/// the way the actual waveform moves").
struct TourBars: View {
    @ObservedObject var song: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var began = Date.now

    /// How often they hear the song, a second: half as often as the notch's, which this large never seem to rest (the
    /// user, 2026-12-25: "too agitated, make them slower and more smooth").
    static let pace = WaveformGlyph.demoRate / 2
    /// From wherever the last reading has got them, and as fast as they were going, so they turn without stopping.
    static let takingUp = Animation.spring(response: 0.35, dampingFraction: 1)

    var body: some View {
        // With nothing round them (the user, 2026-12-25: "remove the white border around"), as tall as the picture.
        Beating(every: 1 / Self.pace, paused: reduceMotion) { now in
            TourWaveform(
                levels: reduceMotion ? WaveformGlyph.motionless : Self.levels(of: song, after: now.timeIntervalSince(began)), side: TourPicture.size.height,
                color: .blue
            )
            .animation(Self.takingUp, value: now)
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height)
        .accessibilityHidden(true)
    }

    /// The song's readings one after another, none left out however late a beat of theirs comes.
    static func levels(of song: NowPlaying, after seconds: TimeInterval) -> [Float] {
        let reading = (seconds * pace).rounded()
        return TourSound.levels(of: song, at: Date(timeIntervalSinceReferenceDate: (reading + 0.5) / WaveformGlyph.demoRate))
    }
}

/// The bars of what plays, this large: macOS's own, in every measure of the notch's (see `WaveformGlyph`). They're as
/// tall at most as all six are wide, or they'd look too thick for it (the user, 2026-12-31: "the waveform looks off, its
/// size and corner radius and all").
struct TourWaveform: View {
    let levels: [Float]
    let side: CGFloat
    var color = Color.white

    var body: some View {
        ZStack {
            ForEach(0..<AudioLevels.bands, id: \.self) { band in
                let bar = WaveformGlyph.bar(band, level: levels[band], in: CGSize(width: side, height: side))
                RoundedRectangle(cornerRadius: Self.corner(of: bar.height, in: side), style: .continuous)
                    .fill(color)
                    .frame(width: bar.width, height: bar.height)
                    .position(x: bar.midX, y: bar.midY)
            }
        }
        .frame(width: side, height: side)
        // From low to high whichever way the words read, as on the notch.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Of its Live Activity's 22 points, 1, and 1.5 where a bar is over 16 tall: this large, it would be seen to jump.
    private static func corner(of height: CGFloat, in side: CGFloat) -> CGFloat {
        let point = side / 22
        return point * (1 + 0.5 * TourFlight.ease(14, 18, height / point))
    }
}

/// What the tour's song sounds like.
@MainActor enum TourSound {
    /// Those the notch will have once it's allowed, its own still at rest.
    static func levels(of song: NowPlaying, at now: Date) -> [Float] {
        guard var sound = song.picturedSound else { return WaveformGlyph.resting }
        sound.isSilent = false
        return sound.levels(at: now.timeIntervalSinceReferenceDate)
    }
}

/// The apps that play, over the player's buttons they have to answer to, each lit in turn.
struct TourPlayers: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let buttons: [PlayerSlot] = [.favorite, .shuffle, .repeatMode]
    /// Two of them and the room between make the picture's width.
    private static let icon: CGFloat = 60

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: TourPicture.size.width - Self.icon * 2) {
                ForEach([PlayerScripting.music, PlayerScripting.spotify], id: \.self) { app in
                    if let icon = NSWorkspace.shared.icon(forApp: app) {
                        // An app's picture has room around its square: the square is four fifths of it.
                        Image(nsImage: icon).resizable().frame(width: Self.icon / 0.8, height: Self.icon / 0.8).frame(width: Self.icon, height: Self.icon)
                    }
                }
            }
            Spacer(minLength: 0)
            if reduceMotion { row(at: Self.each / 2) } else { TourLoop { row(at: $0 - 0.6) } }
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height)
        .accessibilityHidden(true)
    }

    /// Each comes on as it's pressed, and the one before it goes off with that, round and round.
    private static let each = 1.2

    private func row(at time: Double) -> some View {
        HStack(spacing: 0) {
            ForEach(Self.buttons.indices, id: \.self) { index in
                let round = Self.each * Double(Self.buttons.count), since = time - Self.each * Double(index)
                // Since it was last pressed, and until it's pressed again.
                let gone = since - round * max((since / round).rounded(.down), 0), next = round - gone
                let on = TourFlight.ease(0, 0.2, gone) - TourFlight.ease(Self.each, Self.each + 0.2, gone)
                let pressed = 1 - TourFlight.ease(0, 0.1, abs(since < 0 ? since : min(gone, next)))
                if index > 0 { Spacer(minLength: 0) }
                ZStack {
                    Image(systemName: Self.buttons[index].symbol).foregroundStyle(Color.white.mix(with: .blue, by: on))
                    if Self.buttons[index] == .favorite { Image(systemName: Self.buttons[index].symbol).symbolVariant(.fill).foregroundStyle(.blue).opacity(on) }
                }
                .font(.system(size: 20, weight: .semibold))
                .scaleEffect(1 - 0.14 * pressed)
            }
        }
    }
}

/// The kinds of Live Activities, each an icon: the one that shows now in a color of its own, the rest gray (the
/// user, 2026-12-25: "colored only when selected"). Clicked, one shows and stays. They answer the pointer as the
/// player's controls do, with a light only while they're pressed (the user, 2026-12-27: "nothing on hover and on click
/// become lighten").
struct TourActivities: View {
    @ObservedObject var round: TourRound
    /// The pointer moved among them.
    var moved: () -> Void = {}

    static let columns = 4
    /// About as large as each of them looks (28 was too large: the user, 2026-12-24).
    private static let side: CGFloat = 20
    private static let rows = TourRound.activities.count / columns
    /// All of the room there is for each: where one's ends, the next one's begins (the user, 2026-12-26: "a gapless grid").
    /// The outer ones go past the picture, whose sides the icons in them are at.
    static let cell = CGSize(width: (TourPicture.size.width - side) / CGFloat(columns - 1), height: (TourPicture.size.height - side) / CGFloat(rows - 1))

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<Self.rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<Self.columns, id: \.self) { column in kind(TourRound.activities[row * Self.columns + column]) }
                }
            }
        }
        .background { PointerPlace(moved: moved) }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height)
    }

    private func kind(_ activity: PreviewActivity) -> some View {
        let isLit = round.shown == activity
        return Button {
            round.choose(activity)
        } label: {
            icon(activity, tint: isLit ? Self.color(of: activity, inMenuBar: round.inMenuBar) : TourPicture.gray)
                // Clicked, the color comes as the symbol springs back from the press.
                .animation(round.locked == nil ? .easeInOut(duration: 0.25) : TransportGlyph.quick, value: isLit)
                .fixedSize()
        }
        .buttonStyle(Press())
        .accessibilityLabel(Self.look(of: activity).name)
        .accessibilityAddTraits(round.locked == activity ? .isSelected : [])
    }

    /// The player's own press, over all of its part of the grid.
    private struct Press: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            IslandPress(contactSize: 36, transport: true).makeBody(configuration: configuration)
                .frame(width: cell.width, height: cell.height)
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder private func icon(_ activity: PreviewActivity, tint: Color) -> some View {
        let look = Self.look(of: activity)
        if activity == .recognition {
            ShazamGlyph(side: look.size, tint: tint)
        } else {
            SystemSymbol.glyph(look.symbol, size: look.size, weight: .medium).symbolRenderingMode(.monochrome).foregroundStyle(tint)
        }
    }

    /// The very one it has on the notch, or in the menu bar where that's another (the user, 2026-12-26: some didn't "really
    /// match that live activity's vibe"). The order they're in keeps any two of one color apart.
    static func color(of activity: PreviewActivity, inMenuBar: Bool = false) -> Color {
        switch activity {
        case .call: CallLook.green
        case .timer, .stopwatch: TimerLayout.ink
        case .device, .level: .white
        case .airDrop: AirDropLayout.tint
        case .charging: BatteryColor.green
        case .focus: FocusChange.color(for: look(of: .focus).symbol)
        case .screenRecording: RecordingLook.screenRed
        case .voiceMemo: RecordingLook.memoRed
        case .recognition: ShazamLook.blue
        case .shortcut: inMenuBar ? ShortcutPalette.cyan : ShortcutLook.newShortcut.tint ?? ShortcutPalette.cyan
        default: .pink
        }
    }

    /// AirPods Pro 3, or AirPods Pro on macOS 26, which has no symbol for them.
    private static let airPods = SystemSymbol.exists("airpods.pro.gen3") ? "airpods.pro.gen3" : "airpods.pro"

    /// macOS's own symbol for each, and its name in Settings: solid shapes filled, the
    /// clocks and AirDrop outlined, and the recording's dot and Shazam's mark with no ring round them. Each has the
    /// size it looks as large as the rest at: with one for all, the battery is half as wide again as any other.
    static func look(of activity: PreviewActivity) -> (symbol: String, size: CGFloat, name: LocalizedStringKey) {
        switch activity {
        case .call: ("phone.fill", 20, "Calls")
        case .timer: ("timer", 19, "Timer")
        case .device: (airPods, 17, "Devices")
        case .airDrop: ("airdrop", 18, "AirDrop")
        case .charging: ("battery.100percent", 15, "Battery")
        case .focus: ("moon.fill", 19, "Focus")
        case .level: ("speaker.wave.2.fill", 18, "Volume and Brightness")
        case .screenRecording: ("circle.fill", 14, "Screen Recording")
        case .voiceMemo: ("waveform", 19, "Voice Memo")
        case .stopwatch: ("stopwatch", 18, "Stopwatch")
        case .recognition: ("shazam.logo", 19, "Music Recognition")
        // The glyph on the icon the notch shows for a shortcut.
        case .shortcut: ("app.2.stack.3d.fill", 17, "Shortcuts")
        default: ("play.fill", 19, "Now Playing")
        }
    }
}

/// Says that the pointer moved on what it's behind, came onto it or left it. It looks for itself: the card's window lets
/// go of the pointer wherever there's no card, and macOS then leaves out some of the ways off it and back on (the user,
/// 2026-12-27: "they should register but they dont"). A click right after one could go to what's behind the card.
private struct PointerPlace: NSViewRepresentable {
    let moved: () -> Void

    func makeNSView(context: Context) -> PointerPlaceView { PointerPlaceView() }
    func updateNSView(_ view: PointerPlaceView, context: Context) { view.moved = moved }
}

final class PointerPlaceView: NSView {
    var moved: () -> Void = {}
    /// Where it is on the screen. A test has one of its own.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var looks: Task<Void, Never>?
    private var last: CGPoint?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        looks?.cancel()
        guard window != nil else { return }
        looks = Task { [weak self] in
            while !Task.isCancelled {
                self?.look()
                try? await Task.sleep(for: .seconds(1.0 / 60))
            }
        }
    }

    private func look() {
        guard let window else { return }
        let point = convert(window.convertPoint(fromScreen: pointer()), from: nil), now = bounds.contains(point) ? point : nil
        guard now != last else { return }
        last = now
        moved()
    }
}

/// The photo to drag up: a file like any other, but only the notch takes it.
struct TourPhoto: View {
    let file: URL
    /// The drag moved: other apps' are heard of by themselves, Glance's own aren't.
    let moved: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let picture = NSImage(contentsOf: file)
        let shape = picture.map { $0.size.height / max($0.size.width, 1) } ?? 0.62
        TourLoop { time in
            TourHandle(file: file, picture: picture, moved: moved)
                .frame(width: TourPicture.size.width, height: min(TourPicture.size.width * shape, TourPicture.size.height))
                .offset(y: reduceMotion ? 0 : -Self.lift(at: time))
        }
        .frame(width: TourPicture.size.width, height: TourPicture.size.height)
        .pointerStyle(.grabIdle)
        .accessibilityElement()
        .accessibilityLabel(Text("Photo"))
    }

    /// Every so often it goes up a little way toward the notch, where it's to be dragged, and settles back.
    private static func lift(at time: Double) -> CGFloat {
        let at = TourMoment(now: time.truncatingRemainder(dividingBy: 2.6))
        return 10 * (at.glide(1, 1.35) - at.opens(1.4))
    }
}

/// A picture to drag up into the notch, and the file it stands for.
struct TourHandle: NSViewRepresentable {
    let file: URL
    let picture: NSImage?
    var isIcon = false
    /// Gone from its place without a drag.
    var isLifted = false
    let moved: () -> Void

    func makeNSView(context: Context) -> TourPhotoView { TourPhotoView(file: file, picture: picture, isIcon: isIcon, moved: moved) }
    func updateNSView(_ view: TourPhotoView, context: Context) {
        if isLifted { view.alphaValue = TourPhotoView.lifted }
    }
}

final class TourPhotoView: NSView, NSDraggingSource {
    private let file: URL
    private let picture: NSImage?
    /// The room around an app's icon in its picture, on each side, by the icon's own size.
    private let around: CGFloat
    private let moved: () -> Void
    private var downAt: NSPoint?
    /// From the pointer to its middle while it's dragged, in its window's points.
    private(set) var grip = CGSize.zero

    init(file: URL, picture: NSImage?, isIcon: Bool = false, moved: @escaping () -> Void) {
        self.file = file
        self.picture = picture
        self.moved = moved
        around = isIcon ? TourIcon.around / (1024 - TourIcon.around * 2) : 0
        super.init(frame: .zero)
        wantsLayer = true
        // Of an icon's pictures, the one with enough for a Retina display.
        var whole = CGRect(origin: .zero, size: CGSize(width: 512, height: 512))
        layer?.contents = isIcon ? picture?.cgImage(forProposedRect: &whole, context: nil, hints: nil) : picture
        let seen = 1 / (1 + around * 2)
        layer?.contentsRect = CGRect(x: (1 - seen) / 2, y: (1 - seen) / 2, width: seen, height: seen)
        layer?.contentsGravity = .resizeAspectFill
        layer?.minificationFilter = .trilinear
        layer?.cornerRadius = isIcon ? 0 : 5 * TourPicture.scale
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { downAt = event.locationInWindow }
    override func mouseUp(with event: NSEvent) { downAt = nil }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downAt, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
        downAt = nil
        let middle = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil)
        grip = CGSize(width: middle.x - event.locationInWindow.x, height: middle.y - event.locationInWindow.y)
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(bounds.insetBy(dx: -bounds.width * around, dy: -bounds.height * around), contents: picture)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        alphaValue = Self.lifted
    }

    /// What's left in its place while it's dragged.
    static let lifted: CGFloat = 0.3

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) { moved() }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        moved()
        // Taken, a check comes in its place; let go anywhere else, it has slid back.
        guard operation.isEmpty else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.3))
            alphaValue = 1
        }
    }
}

/// Done: a check that draws itself on where the picture was.
struct TourCheck: View {
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 46 * TourPicture.scale))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, .blue)
            .symbolEffect(.drawOn, isActive: !drawn && !reduceMotion)
            .frame(width: TourPicture.size.width, height: TourPicture.size.height)
            .onAppear { drawn = true }
            .accessibilityLabel(Text("Done"))
    }
}
