import SwiftUI

/// The two tones the player's outer controls are drawn in (the user, 2026-12-22), as macOS draws
/// AirPods Pro: what a symbol mainly is in its color, and what's inside that or behind it half as
/// strong. Apple draws most outputs so itself. The rest are in one piece, or have their main shape in the
/// second tone, so a part of each is given that here instead, along its own gaps. Favorite's star is in
/// one: hollow, and filled in once the song's saved (the user, 2026-12-22).
enum ControlTones {
    /// The second tone, of the first: macOS's own, for a symbol's second layer.
    static let second = 0.5
}

/// What takes the second tone in a symbol Apple doesn't draw in these two tones itself.
enum ControlPart: Hashable {
    /// The arrow that passes under the other.
    case arrowUnder
    /// The arrow that goes back.
    case arrowBack
    case quoteMarks
    /// The stems of AirPods with no layers of their own, by generation.
    case stems(Int)
    case cushions
    case homePodTop(mini: Bool)
    /// AirPlay's rings.
    case rings
    /// The speaker's waves, lit or not.
    case waves

    init?(_ symbol: String) {
        switch symbol {
        case "shuffle": self = .arrowUnder
        case "repeat", "repeat.1": self = .arrowBack
        case "quote.bubble", "quote.bubble.fill": self = .quoteMarks
        case "airpods": self = .stems(2)
        case "airpods.gen3": self = .stems(3)
        case "airpods.gen4": self = .stems(4)
        case "headphones": self = .cushions
        case "homepod", "homepod.fill": self = .homePodTop(mini: false)
        case "homepodmini", "homepodmini.fill", "homepod.mini", "homepod.mini.fill": self = .homePodTop(mini: true)
        case "airplayaudio", "airplay.audio": self = .rings
        case "speaker.wave.3.fill": self = .waves
        default: return nil
        }
    }
}

/// Lays the second tone on the part of a symbol that takes it, `size` points large. It stays where it
/// is as the symbol changes between its own states, so only the symbol moves.
struct SecondTone: ViewModifier {
    let symbol: String
    let size: CGFloat
    /// The symbol whose part is toned now.
    @State private var toned: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(symbol: String, size: CGFloat) {
        self.symbol = symbol
        self.size = size
        _toned = State(initialValue: symbol)
    }

    func body(content: Content) -> some View {
        let part = ControlPart(toned)
        content
            .mask {
                ZStack {
                    // Past the symbol's own frame: the one it replaces can be wider.
                    Rectangle().padding(-size)
                    Group {
                        switch part {
                        // The marks of the filled bubble, alone.
                        case .quoteMarks:
                            Image(systemName: "quote.bubble.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.black, .clear)
                        case nil: EmptyView()
                        case let part?: PartShape(part: part, size: size)
                        }
                    }
                    .opacity(1 - ControlTones.second)
                    .blendMode(.destinationOut)
                    if part == .arrowUnder {
                        // A gap either side of the arrow on top, as Apple leaves between its layers.
                        CrossingGap(size: size).blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
            }
            .task(id: symbol) { await follow() }
    }

    /// One symbol shrinks away, then the next grows: the tones change in between, when there's next to
    /// nothing to see.
    private func follow() async {
        guard ControlPart(toned) != ControlPart(symbol), !reduceMotion else { return toned = symbol }
        // A slash first draws back.
        try? await Task.sleep(for: .seconds(toned.contains(".slash") ? 0.42 : 0.24))
        if !Task.isCancelled { toned = symbol }
    }
}

/// The parts, in hundredths of the symbol's size from its middle, along the gaps in its outline.
private struct PartShape: Shape {
    let part: ControlPart
    let size: CGFloat
    /// Apple turns every symbol round for a right-to-left language but Repeat.
    var layoutDirectionBehavior: LayoutDirectionBehavior { part == .arrowBack ? .fixed : .mirrors }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func area(_ points: [(CGFloat, CGFloat)]) {
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
        /// The same for the other bud.
        func pair(_ points: [(CGFloat, CGFloat)]) {
            area(points)
            area(points.map { (-$0.0, $0.1) })
        }
        let far: CGFloat = 80
        switch part {
        case .arrowUnder:
            let middle = ShuffleCrossing.middle
            area([(-far, -far), (middle, -far), (middle, 0), (-far, 0)])
            area([(middle, 0), (far, 0), (far, far), (middle, far)])
            path = path.subtracting(ShuffleCrossing.band(ShuffleCrossing.apart))
        case .arrowBack: area([(-far, 4.2), (-35, 4.2), (40, -4.2), (far, -4.2), (far, far), (-far, far)])
        case .stems(2): pair([(-28, -3.3), (-8, -12.4), (-8, far), (-28, far)])
        case .stems(3): pair([(-32, 11.5), (-11, -2.5), (-11, far), (-32, far)])
        case .stems: pair([(-33.5, 8.6), (-14, -0.5), (-14, far), (-33.5, far)])
        case .cushions:
            for side: CGFloat in [-1, 1] {
                let cushion = Path { line in
                    line.move(to: CGPoint(x: 23.9 * side, y: 41.9))
                    line.addLine(to: CGPoint(x: 30.9 * side, y: 19.2))
                }
                path.addPath(cushion.strokedPath(StrokeStyle(lineWidth: 20.8, lineCap: .round)))
            }
        case .homePodTop(let mini): path.addEllipse(in: CGRect(x: -26, y: mini ? -49 : -55, width: 52, height: 18.8))
        // All but the triangle, and half the gap round it.
        case .rings: area([(-far, -far), (far, -far), (far, far), (68, far), (0, 5), (-68, far), (-far, far)])
        case .waves: area([(-1.3, -far), (far, -far), (far, far), (-1.3, far)])
        case .quoteMarks: break
        }
        return path.centered(in: rect, size: size)
    }
}

/// Where Shuffle's arrows cross: the one from the bottom left to the top right is on top.
private enum ShuffleCrossing {
    static let middle: CGFloat = -10.9
    /// The arrow's own width there, and with a gap either side.
    static let width: CGFloat = 10.8
    static let apart: CGFloat = 20

    static func band(_ width: CGFloat) -> Path {
        Path { line in
            line.move(to: CGPoint(x: -25.9, y: 18.2))
            line.addLine(to: CGPoint(x: 4, y: -17.8))
        }
        .strokedPath(StrokeStyle(lineWidth: width))
    }
}

private struct CrossingGap: Shape {
    let size: CGFloat

    func path(in rect: CGRect) -> Path {
        ShuffleCrossing.band(ShuffleCrossing.apart).subtracting(ShuffleCrossing.band(ShuffleCrossing.width)).centered(in: rect, size: size)
    }
}

extension Path {
    /// From hundredths of a symbol's size, about its middle, to where the symbol is.
    fileprivate func centered(in rect: CGRect, size: CGFloat) -> Path {
        applying(CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: size / 100, y: size / 100))
    }
}
