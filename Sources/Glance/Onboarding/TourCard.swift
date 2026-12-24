//
//  TourCard.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import SwiftUI

/// A black card at one end of its way, the notch at rest at the other: there its bottom corners are the
/// notch's own, and its top ones are past the top of the screen.
struct TourShape: Shape {
    var rect: CGRect
    var corner: CGFloat

    static let restingCorner: CGFloat = 12

    /// The notch at rest, `size` large and centered at `x`.
    static func resting(_ size: CGSize, x: CGFloat) -> TourShape {
        TourShape(rect: CGRect(x: x - size.width / 2, y: -restingCorner * 2, width: size.width, height: size.height + restingCorner * 2), corner: restingCorner)
    }

    var animatableData: AnimatablePair<CGRect.AnimatableData, CGFloat> {
        get { AnimatablePair(rect.animatableData, corner) }
        set { (rect.animatableData, corner) = (newValue.first, newValue.second) }
    }

    func path(in _: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: max(min(corner, rect.width / 2, rect.height / 2), 0), style: .continuous)
        // Against the top edge, its sides flare out into it, as the notch's do. Drawn even with none: a plain
        // rounded rectangle is put together from its corners and sides, which come apart as it moves.
        let flare = NotchCorners.restingFlare * min(max(-rect.minY / Self.restingCorner - 1, 0), 1)
        for (x, out) in [(rect.minX, -flare), (rect.maxX, flare)] {
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x + out, y: 0))
            path.addQuadCurve(to: CGPoint(x: x, y: flare), control: CGPoint(x: x, y: 0))
            path.closeSubpath()
        }
        return path
    }
}

/// Whether the card is out of the notch, and where it is, for its window to take only the clicks on it.
@MainActor
final class TourCardPlace: ObservableObject {
    @Published var out = false
    /// About to go back into it, from right under it.
    @Published var leaves = false
    /// In the window's points, from its top.
    var frame = CGRect.zero { didSet { if frame != oldValue { moved() } } }
    var moved: () -> Void = {}

    /// Its way back into the notch from where it is, as long as it takes.
    func back(into closed: CGSize) -> TourFlight {
        TourFlight(
            card: CGRect(x: frame.minX, y: closed.height + TourCard.gap, width: frame.width, height: frame.height), corner: TourCard.corner, notch: closed,
            center: frame.midX, isThere: true)
    }
}

/// A black card that hangs from the notch: it's poured out of it and flows back into it, and goes up and down
/// with it.
struct HangingCard<Content: View>: View {
    @ObservedObject var place: TourCardPlace
    /// The notch at rest.
    let closed: CGSize
    /// How far the notch pushes it down, open or taller for something else.
    let pushed: CGFloat
    let width: CGFloat
    /// The window it's in, with room for its shadow.
    let window: CGSize
    @ViewBuilder let content: Content
    @ObservedObject private var accessibility = SystemAccessibility.shared
    @State private var height: CGFloat = 0
    /// How often it has come out and gone back in, and how far along it is (see `TourPourShape`).
    @State private var turn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let middle = window.width / 2, top = closed.height + TourCard.gap
        let card = CGRect(x: middle - width / 2, y: top, width: width, height: height)
        // With Reduce Motion on, it only fades, where it stays.
        let shape = TourPourShape(card: card, corner: TourCard.corner, notch: closed, center: middle, turn: reduceMotion ? 1 : turn)
        let alone = TourPourShape(card: card, corner: TourCard.corner, notch: closed, center: middle, turn: reduceMotion ? 1 : turn, alone: true)
        ZStack(alignment: .top) {
            // The open notch's own (the user, 2026-12-23: "a backdrop blur and shadow like on the notch itself").
            CastShadow(shape: alone, dark: place.out ? OpenShadow.opacity : 0, blurs: !accessibility.opaque, stands: true)
                .animation(place.out ? .easeOut(duration: 0.25).delay(reduceMotion ? 0 : 0.14 * TourFlight.pace) : .easeIn(duration: 0.1), value: place.out)
            shape
                .fill(.black)
                .opacity(place.out || !reduceMotion ? 1 : 0)
                .animation(.easeInOut(duration: 0.25), value: place.out)
            content
                .frame(width: width)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: { new in
                    height == 0 ? height = new : withAnimation(NotchMotion.island) { height = new }
                }
                // It spreads and folds with the card, bounce and all, never past its sides.
                .modifier(TourFold(shape: alone))
                .opacity(place.out ? 1 : 0)
                .animation(place.out ? .easeOut(duration: 0.2).delay(reduceMotion ? 0 : 0.17 * TourFlight.pace) : .easeIn(duration: 0.1), value: place.out)
                .offset(y: top)
                .frame(width: window.width, height: window.height, alignment: .top)
                .clipShape(alone)
        }
        .onChange(of: place.out, initial: true) { was, out in
            let next = (turn / 2).rounded(.down) * 2 + (out ? 1 : 2)
            guard was != out else { return turn = out ? 1 : 0 }
            let pour = TourPour(card: card, corner: TourCard.corner, notch: closed, center: middle)
            let back = TourFlight(card: card, corner: TourCard.corner, notch: closed, center: middle, isThere: true)
            withAnimation(.linear(duration: (out ? pour.ends : back.ends) * TourFlight.pace)) { turn = next }
        }
        // Moved whole as the notch opens and closes, rather than outlined again all the way.
        .offset(y: pushed)
        .frame(width: window.width, height: window.height, alignment: .top)
        .onChange(of: place.out ? card.offsetBy(dx: 0, dy: pushed) : .zero, initial: true) { place.frame = place.out ? card.offsetBy(dx: 0, dy: pushed) : .zero }
        .environment(\.colorScheme, .dark)
        // It takes clicks whether or not it has the keyboard, and looks it.
        .environment(\.controlActiveState, .key)
        .buttonBorderShape(.capsule)
    }
}

/// The welcome tour's words, on a card that hangs from the notch and goes up and down with it: what to do,
/// with a picture of it, or what macOS is about to ask, and why.
struct TourCard: View {
    @ObservedObject var progress: TourProgress
    @ObservedObject var model: NotchModel
    @ObservedObject var place: TourCardPlace
    let lessons: TourLessons
    @AppStorage(Preferences.liveActivityPlace) private var activities = LiveActivityPlace.notch
    /// Which of a step's ways the picture shows, one after the other.
    @State private var turn = 0

    /// The room around what's on it, the same on all four sides, to what's drawn rather than to its frames,
    /// and as much between a picture and its words (the user, 2026-12-23).
    static let room: CGFloat = 22
    static let width = room * 3 + TourPicture.size.width + column
    /// The window it's in, with room for its shadow.
    static let window = CGSize(width: width + OpenShadow.room * 2, height: 640)
    fileprivate static let gap: CGFloat = 10
    fileprivate static let corner: CGFloat = 36
    /// Between a step's words and its button, at the least, and how tall that is.
    private static let overButton: CGFloat = 13
    fileprivate static let button: CGFloat = 24

    /// How wide the words are: as English has them, or for a language that says it at more length, as wide
    /// as it takes to leave them, with the button under them, no taller than the picture, and to have the
    /// switch, and the way to the menu bar and back, beside their button.
    static let column = column(
        for: Set(TourWords.steps),
        least: VStack {
            TourPlaces(inMenuBar: false, choose: { _ in }, goOn: {})
            TourPlaces(inMenuBar: true, choose: { _ in }, goOn: {})
            TourSwitch(goOn: {})
        })

    /// Wide enough for these words, and for the buttons under them.
    static func column(for said: Set<TourWords>, least buttons: some View) -> CGFloat {
        let most = TourPicture.size.height - button - overButton, least = NSHostingView(rootView: buttons.fixedSize()).fittingSize.width
        return stride(from: 236, to: 340, by: 4).first { width in width >= least && said.allSatisfy { TourText.height(of: $0, width: width) <= most } } ?? max(least.rounded(.up), 340)
    }

    private var allowed: Bool { progress.access.read(lessons.permissions, .accessibility) == .granted }
    private var words: TourWords {
        TourWords(progress.step, asking: progress.asking, asked: progress.asked, allowed: allowed, inMenuBar: activities == .menuBar)
    }

    var body: some View {
        // Under Live Activities one after another it's clear of the tallest all along: pointed at, none slips
        // from under the pointer.
        let clear = progress.step == .activities && !place.leaves ? LevelLayout.height(restingHeight: model.closedSize.height) : 0
        HangingCard(
            place: place, closed: model.closedSize, pushed: max(model.metrics.height, clear) - model.closedSize.height, width: Self.width,
            window: Self.window
        ) {
            content.frame(width: Self.width).overlay(alignment: .topTrailing) { close }
        }
        .animation(NotchMotion.island, value: clear)
    }

    private var content: some View {
        let words = words
        return ZStack(alignment: .top) {
            lesson(words)
                // As Live Activities go to the other place, only its words change.
                .id(progress.step == .activities ? TourWords(.activities) : words)
                .transition(Self.turn)
        }
        .animation(.easeInOut(duration: 0.25), value: words)
    }

    /// One gives way to the next: it fades, and the next comes in as it goes, so their words never show
    /// through each other.
    static let turn = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeInOut(duration: 0.25).delay(0.15)), removal: .opacity.animation(.easeInOut(duration: 0.15)))

    // MARK: A step

    private func lesson(_ words: TourWords) -> some View {
        // The title level with the picture's top and the button with its bottom, so nothing moves from one
        // card to the next, however long the words.
        HStack(alignment: .top, spacing: Self.room) {
            ZStack {
                if progress.done {
                    TourCheck().transition(Self.turn)
                } else if words.ways.isEmpty {
                    picture.transition(Self.turn)
                } else {
                    let shown = min(turn, words.ways.count - 1)
                    TourWayPicture(way: words.ways[shown]).id(shown).transition(Self.turn)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: progress.done)
            .animation(.easeInOut(duration: 0.25), value: turn)
            .frame(width: TourPicture.size.width, height: TourPicture.size.height)
            VStack(alignment: .leading, spacing: 0) {
                // In place of its own words, a moment, and no lower than them.
                ZStack(alignment: .topLeading) {
                    TourText(words: words, way: turn).opacity(progress.missed ? 0 : 1)
                    if progress.missed { TourText(words: TourWords(missed: words), bright: true).transition(.opacity) }
                }
                .animation(.easeInOut(duration: 0.2), value: progress.missed)
                Spacer(minLength: 0)
                buttons
                    .opacity(progress.done ? 0 : 1)
                    .allowsHitTesting(!progress.done)
                    .accessibilityHidden(progress.done)
                    .animation(.easeInOut(duration: 0.2), value: progress.done)
                    .frame(maxWidth: .infinity, minHeight: Self.button, alignment: .trailing)
            }
            .frame(width: Self.column, height: TourPicture.size.height, alignment: .top)
        }
        .padding(Self.room)
        .task(id: words.ways) {
            turn = 0
            while words.ways.count > 1 {
                try? await Task.sleep(for: .seconds(words.ways[turn].lasts))
                guard !Task.isCancelled else { return }
                turn = (turn + 1) % words.ways.count
            }
        }
    }

    @ViewBuilder private var picture: some View {
        switch progress.step {
        // Theirs are of each way, but for while Accessibility is asked for.
        case .open, .songs, .close: EmptyView()
        case .pages: TourTrackpad(gesture: .tools)
        case .sound: TourBars(allowed: !lessons.song.isUnheard, song: lessons.song)
        case .lyrics: TourLyrics(song: lessons.song)
        case .players: TourPlayers()
        case .drop: if let photo = lessons.photo { TourPhoto(file: photo, moved: lessons.dragged) }
        case .screenshots: TourScreenshot()
        case .activities: TourActivities(round: lessons.round)
        case .ready: TourIcon(size: TourPicture.size.height)
        }
    }

    /// Where macOS has to be asked, only Allow, which has it ask; while it does, that it's waited for. With
    /// nothing to be done, on past what it says.
    @ViewBuilder private var buttons: some View {
        if progress.step == .activities {
            TourPlaces(inMenuBar: activities == .menuBar, choose: lessons.choose) { lessons.skip() }
        } else if progress.step == .ready {
            TourSwitch { lessons.skip() }
        } else if progress.asking {
            if progress.locked {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for your answer…").font(.callout).foregroundStyle(.white.opacity(0.62))
                }
                .transition(.opacity)
            } else {
                Button(progress.asksNext ? "Allow" : "Continue") { lessons.ask() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        } else {
            Button("Skip") { lessons.skip() }
                .buttonStyle(.glass)
        }
    }

    @ViewBuilder private var close: some View {
        if words.closes {
            Button {
                lessons.end()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(Text("Close"))
            // The cross itself is in line with the button under it, and level with the title.
            .padding(.trailing, Self.room - 7.5)
            .padding(.top, Self.room - 6)
        }
    }
}

/// What a step says.
struct TourText: View {
    let words: TourWords
    var bright = false
    /// The one of its ways that's shown, lit.
    var way = 0

    /// How far under the top of its line the title's letters start: left out, so they're level with what's
    /// beside them.
    private static let overTitle: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(words.title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.opacity)
                // Clear of the button beside it.
                .padding(.trailing, words.closes ? 22 : 0)
            if words.ways.isEmpty {
                Text(words.text)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(bright ? 1 : 0.62))
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(words.ways.indices, id: \.self) { index in
                        Text(words.ways[index].says)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(index == way ? 1 : 0.62))
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: way)
            }
        }
        .padding(.top, -Self.overTitle)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// How tall they are, set this wide.
    static func height(of words: TourWords, width: CGFloat) -> CGFloat {
        NSHostingView(rootView: TourText(words: words).frame(width: width)).fittingSize.height
    }
}

/// Under the words that say where Live Activities show, the way to the other place: they go across at once, back
/// and forth for as long as it takes to pick. A link rather than a switch of any kind (the user, 2026-12-24).
struct TourPlaces: View {
    let inMenuBar: Bool
    let choose: (LiveActivityPlace) -> Void
    let goOn: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            Button {
                choose(inMenuBar ? .notch : .menuBar)
            } label: {
                HStack(spacing: 5) {
                    // Half a turn, after which it looks as it did.
                    Image(systemName: "arrow.left.arrow.right")
                        .imageScale(.small)
                        .rotationEffect(.degrees(inMenuBar ? 180 : 0))
                        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.75), value: inMenuBar)
                    Text(inMenuBar ? "Switch to notch" : "Switch to menu bar")
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: inMenuBar)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.tint)
                .frame(height: TourCard.button)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .fixedSize()
            Spacer(minLength: 8)
            Button("Continue", action: goOn)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .fixedSize()
        }
    }
}

/// Whether Glance opens with the Mac, under the last step's words, and out of the tour.
private struct TourSwitch: View {
    let goOn: () -> Void
    @ObservedObject private var login = LoginItem.shared

    var body: some View {
        HStack(spacing: 0) {
            Toggle("Open at startup", isOn: Binding(get: { login.status == .enabled }, set: login.set))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .fixedSize()
            Spacer(minLength: 8)
            Button("Done", action: goOn)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .fixedSize()
        }
    }
}
