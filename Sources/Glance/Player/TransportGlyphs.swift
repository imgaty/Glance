import SwiftUI

/// The play, pause and skip buttons' glyphs, moving as those in macOS's own Now Playing activity in
/// the menu bar do. Their outlines, places and springs are read from its files, ForwardBackward.caar
/// and PlayPauseStop.caar in NowPlayingUI, in those files' own units: each outline's `scale` turns
/// them into points.
enum TransportGlyph {
    /// Points to a file unit, measured on macOS's own buttons as it draws them: each file is fitted
    /// into the box of a reference symbol at the row's text size, 30.arrow.trianglehead.clockwise at
    /// 24 points for the arrows and stop.fill at 30 for play and pause, so the two differ a little.
    static let arrowScale: CGFloat = 0.2895
    static let playScale: CGFloat = 0.3005
    /// Play, pause and the skips: white (the user, 2026-12-19), where macOS's own are white at 85%,
    /// which read as light gray.
    static let color = Color.white
    /// How much of that white the buttons at either end show, whichever they are, the DJ's and AirPods'
    /// too: all the one gray, as the iPhone's island draws them beside its white play and skips (the
    /// user, 2026-12-22; 128 of 255 on its black, in their picture of it). Each is in two tones of it
    /// (see `ControlTones`).
    static let sideStrength = 128.0 / 255

    /// Slides and swells, a little past its end and back.
    static let lively = spring(2, 300, 30)
    /// Takes what leaves away.
    static let quick = spring(1, 845.74, 58.1632)
    static let soft = spring(2, 300, 50)
    static let quicker = spring(1, 1311.13, 72.4189)

    private static func spring(_ mass: Double, _ stiffness: Double, _ damping: Double) -> Animation {
        .interpolatingSpring(mass: mass, stiffness: stiffness, damping: damping).paced
    }
}

/// One of the glyphs' outlines, in its file's units.
struct TransportOutline: Shape {
    let size: CGSize
    /// Points to a file unit.
    let scale: CGFloat
    private let outline: Path

    private init(_ width: CGFloat, _ height: CGFloat, scale: CGFloat, _ draw: (inout Path) -> Void) {
        size = CGSize(width: width, height: height)
        self.scale = scale
        outline = Path(draw)
    }

    /// An arrow points ahead and a pause is a pause in every language.
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        outline.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / size.width, y: rect.height / size.height))
    }

    /// At the size it's shown, in the row's color.
    var glyph: some View {
        fill(.foreground).frame(width: size.width * scale, height: size.height * scale)
    }

    static let arrow = TransportOutline(47.9, 55.04, scale: TransportGlyph.arrowScale) { path in
        path.move(to: CGPoint(x: 0, y: 49.05))
        path.addCurve(to: CGPoint(x: 5, y: 55.04), control1: CGPoint(x: 0, y: 52.94), control2: CGPoint(x: 2.29, y: 55.04))
        path.addCurve(to: CGPoint(x: 8.99, y: 53.74), control1: CGPoint(x: 6.42, y: 55.04), control2: CGPoint(x: 7.57, y: 54.58))
        path.addLine(to: CGPoint(x: 44.39, y: 32.72))
        path.addCurve(to: CGPoint(x: 47.9, y: 27.54), control1: CGPoint(x: 46.86, y: 31.25), control2: CGPoint(x: 47.9, y: 29.53))
        path.addCurve(to: CGPoint(x: 44.39, y: 22.32), control1: CGPoint(x: 47.9, y: 25.55), control2: CGPoint(x: 46.86, y: 23.79))
        path.addLine(to: CGPoint(x: 9, y: 1.3))
        path.addCurve(to: CGPoint(x: 5.01, y: 0), control1: CGPoint(x: 7.61, y: 0.46), control2: CGPoint(x: 6.43, y: 0))
        path.addCurve(to: CGPoint(x: 0.01, y: 5.99), control1: CGPoint(x: 2.3, y: 0), control2: CGPoint(x: 0.01, y: 2.1))
        path.closeSubpath()
    }

    static let play = TransportOutline(79.86, 89.19, scale: TransportGlyph.playScale) { path in
        path.move(to: CGPoint(x: 73.19, y: 53.32))
        path.addLine(to: CGPoint(x: 15.18, y: 86.97))
        path.addCurve(to: CGPoint(x: 8.22, y: 89.19), control1: CGPoint(x: 12.47, y: 88.51), control2: CGPoint(x: 10.44, y: 89.19))
        path.addCurve(to: CGPoint(x: 0, y: 79.96), control1: CGPoint(x: 3.67, y: 89.19), control2: CGPoint(x: 0, y: 85.76))
        path.addLine(to: CGPoint(x: 0, y: 9.28))
        path.addCurve(to: CGPoint(x: 8.22, y: 0), control1: CGPoint(x: 0, y: 3.48), control2: CGPoint(x: 3.67, y: 0))
        path.addCurve(to: CGPoint(x: 15.18, y: 2.27), control1: CGPoint(x: 10.44, y: 0), control2: CGPoint(x: 12.47, y: 0.73))
        path.addLine(to: CGPoint(x: 73.19, y: 35.91))
        path.addCurve(to: CGPoint(x: 79.86, y: 44.61), control1: CGPoint(x: 77.64, y: 38.47), control2: CGPoint(x: 79.86, y: 40.84))
        path.addCurve(to: CGPoint(x: 73.19, y: 53.32), control1: CGPoint(x: 79.86, y: 48.38), control2: CGPoint(x: 77.64, y: 50.7))
        path.closeSubpath()
    }

    static let pause = TransportOutline(67.92, 90.68, scale: TransportGlyph.playScale) { path in
        for x in [0, 40.42] as [CGFloat] {
            path.move(to: CGPoint(x: x, y: 7.46))
            path.addLine(to: CGPoint(x: x, y: 83.28))
            path.addCurve(to: CGPoint(x: x + 7.4, y: 90.68), control1: CGPoint(x: x, y: 88.12), control2: CGPoint(x: x + 2.56, y: 90.68))
            path.addLine(to: CGPoint(x: x + 20.09, y: 90.68))
            path.addCurve(to: CGPoint(x: x + 27.49, y: 83.28), control1: CGPoint(x: x + 24.93, y: 90.68), control2: CGPoint(x: x + 27.49, y: 88.34))
            path.addLine(to: CGPoint(x: x + 27.49, y: 7.46))
            path.addCurve(to: CGPoint(x: x + 20.09, y: 0), control1: CGPoint(x: x + 27.49, y: 2.56), control2: CGPoint(x: x + 24.93, y: 0))
            path.addLine(to: CGPoint(x: x + 7.4, y: 0))
            path.addCurve(to: CGPoint(x: x, y: 7.46), control1: CGPoint(x: x + 2.56, y: 0), control2: CGPoint(x: x, y: 2.56))
            path.closeSubpath()
        }
    }
}

/// Play and pause: the one shown springs up from nothing, a little past its size and back, as the
/// other quickly shrinks away.
struct PlayPauseSymbol: View {
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far play sits right of the middle, so it looks centered.
    private static let playOffset: CGFloat = 4.769

    var body: some View {
        ZStack {
            glyph(.play, offset: Self.playOffset, shown: !playing, light: TransportGlyph.soft)
            glyph(.pause, offset: 0, shown: playing, light: TransportGlyph.lively)
        }
    }

    private func glyph(_ outline: TransportOutline, offset: CGFloat, shown: Bool, light: Animation) -> some View {
        outline.glyph
            .offset(x: offset * outline.scale)
            .animation(reduceMotion ? nil : shown ? TransportGlyph.lively : TransportGlyph.quick) { $0.scaleEffect(shown ? 1 : 0) }
            .animation(reduceMotion ? nil : shown ? light : TransportGlyph.quick) { $0.opacity(shown ? 1 : 0) }
    }
}

/// The skip buttons' two arrows. Each press sends the front one off ahead as it shrinks away, slides
/// the back one into its place, and springs a new one up behind. Back is the mirror image of ahead.
struct SkipSymbol: View {
    let forward: Bool
    /// Presses so far.
    let skips: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(0..<SkipArrow.count, id: \.self) { index in
                let arrow = SkipArrow(index: index, skips: skips)
                TransportOutline.arrow.glyph
                    .offset(x: SkipArrow.inset * TransportOutline.arrow.scale)
                    .animation(reduceMotion ? nil : arrow.growing) { $0.scaleEffect(arrow.shown ? 1 : 0) }
                    .animation(reduceMotion ? nil : arrow.fading) { $0.opacity(arrow.shown ? 1 : 0) }
                    .animation(reduceMotion ? nil : TransportGlyph.lively) { $0.modifier(Slide(x: arrow.x * TransportOutline.arrow.scale)) }
            }
        }
        .scaleEffect(x: forward ? 1 : -1)
    }
}

/// An offset that moves within `animation(_:body:)`, where `offset` jumps straight to its end.
private struct Slide: GeometryEffect {
    var x: CGFloat

    var animatableData: CGFloat {
        get { x }
        set { x = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: x, y: 0)) }
}

/// Where one of the skip button's four arrows is after a number of presses. They take turns: in
/// front, behind it, waiting out of sight further back, or just gone off ahead.
struct SkipArrow: Equatable {
    enum Place: Int {
        case front, back, waiting, gone
    }

    static let count = 4
    /// The outline's middle, right of the arrow's place.
    static let inset: CGFloat = 4

    let place: Place
    private let skips: Int

    init(index: Int, skips: Int) {
        place = Place(rawValue: ((index - skips) % Self.count + Self.count) % Self.count) ?? .front
        self.skips = skips
    }

    var shown: Bool { place == .front || place == .back }

    var x: CGFloat {
        switch place {
        case .front: 22
        case .back: -26
        case .waiting: -60
        case .gone: 70
        }
    }

    var growing: Animation { shown ? TransportGlyph.lively : TransportGlyph.quick }

    /// The new arrow lights at one of three paces, a press each in turn.
    var fading: Animation {
        guard place == .back else { return TransportGlyph.quick }
        return [TransportGlyph.quicker, TransportGlyph.quick, TransportGlyph.soft][skips % 3]
    }
}
