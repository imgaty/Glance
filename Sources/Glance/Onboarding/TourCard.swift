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
    @Published var out = false { didSet { if out, !oldValue { times += 1 } } }
    /// How often it has come out.
    private(set) var times = 0
    /// About to go back into it, from right under it.
    @Published var leaves = false
    /// The way it's on, or was.
    @Published private(set) var run: TourRun?
    /// What it first comes out of the splash of, seen from its own window, and how long that's been in the notch then.
    var splash: (flight: TourFlight, since: Double)? { didSet { prepare() } }
    /// Where it stays, under the notch at rest: its ways out of that and back in are worked out before they're needed.
    fileprivate var stays: (card: CGRect, notch: CGSize)? {
        didSet { if stays?.card != oldValue?.card || stays?.notch != oldValue?.notch { prepare() } }
    }
    private var ways: (out: Task<TourFrames, Never>, back: Task<TourFrames, Never>)?
    private var made: (out: TourFrames?, back: TourFrames?)
    private var asked = 0

    private func prepare() {
        made = (nil, nil)
        ways?.out.cancel()
        ways?.back.cancel()
        asked += 1
        guard let (out, back) = works, let current = Optional(asked) else { return ways = nil }
        let ways = (out: Task.detached(priority: .userInitiated) { out() }, back: Task.detached(priority: .userInitiated) { back() })
        self.ways = ways
        Task {
            let frames = await ways.out.value
            if asked == current { made.out = frames }
        }
        Task {
            let frames = await ways.back.value
            if asked == current { made.back = frames }
        }
    }

    private var works: (out: @Sendable () -> TourFrames, back: @Sendable () -> TourFrames)? {
        guard let (card, notch) = stays, card.height > 0 else { return nil }
        let splash = splash, pace = TourFlight.pace, corner = TourCard.corner
        return (
            {
                let pour = TourPour(card: card, corner: corner, notch: notch, center: card.midX, splash: splash?.flight, since: splash?.since ?? 0)
                let shape = TourPourShape(
                    card: card, corner: corner, notch: notch, center: card.midX, turn: 0, splash: splash?.flight, since: splash?.since ?? 0)
                return TourFrames(
                    lasts: pour.ends * pace, appears: splash != nil, fade: .init(shows: true, after: pour.spreads * pace + 0.17, takes: 0.25),
                    words: { shape.turned(to: $0 / (pour.ends * pace)).words(card.size) }
                ) { shape.turned(to: $0 / (pour.ends * pace)).path(in: .zero) }
            },
            {
                let flight = TourFlight(card: card, corner: corner, notch: notch, center: card.midX, isThere: true)
                let shape = TourPourShape(card: card, corner: corner, notch: notch, center: card.midX, turn: 1)
                return TourFrames(
                    lasts: flight.ends * pace, fade: .init(shows: false, after: 0, takes: 0.1), words: { shape.turned(to: 1 + $0 / (flight.ends * pace)).words(card.size) }
                ) { shape.turned(to: 1 + $0 / (flight.ends * pace)).path(in: .zero) }
            }
        )
    }

    /// Once its way out is worked out.
    func prepared() async { _ = await ways?.out.value }

    /// Off, from then on, or at once.
    func go(out: Bool, at begins: Double? = nil) {
        guard let works else { return }
        let frames = (out ? made.out : made.back) ?? (out ? works.out() : works.back())
        run = TourRun(frames: frames, begins: begins ?? TourRun.soon)
        startsAhead = begins != nil
    }
    /// Its way was begun before it's told it's out.
    fileprivate var startsAhead = false

    func stops() { (run, startsAhead) = (nil, false) }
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
    /// WindowServer moves its words too, which can't be placed by what's around the card then.
    var served = false
    @ViewBuilder let content: Content
    @ObservedObject private var accessibility = SystemAccessibility.shared
    @ObservedObject private var calm = TourCalm.shared
    /// Its shadow, which comes in last, once no desktops slide.
    @State private var isLit = false
    @State private var height: CGFloat = 0
    /// How often it has come out and gone back in, and how far along it is (see `TourPourShape`).
    @State private var turn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let middle = window.width / 2, top = closed.height + TourCard.gap
        let card = CGRect(x: middle - width / 2, y: top, width: width, height: height)
        // With Reduce Motion on, it only fades, where it stays.
        let still = place.out || reduceMotion ? TourShape(rect: card, corner: TourCard.corner) : .resting(closed, x: middle)
        let alone = TourPourShape(card: card, corner: TourCard.corner, notch: closed, center: middle, turn: reduceMotion ? 1 : turn, alone: true)
        let spreads = reduceMotion ? 0 : TourPour(card: card, corner: TourCard.corner, notch: closed, center: middle).spreads * TourFlight.pace
        // Not measured yet, it has nothing to fold into.
        let folds = !place.out && !reduceMotion && height > 0
        ZStack(alignment: .top) {
            // The open notch's own (the user, 2026-12-23: "a backdrop blur and shadow like on the notch itself"), round
            // the card where it stays: following it all the way, its blur was worked out anew for every frame. As the
            // card folds, it folds too, under it, as the welcome's does: only fading, it left the card's outline there
            // for a tenth of a second more (the user, 2026-12-26: "remove it").
            CastShadow(shape: TourShape(rect: card, corner: TourCard.corner), dark: isLit ? OpenShadow.opacity : 0, blurs: !accessibility.opaque, stands: true)
                .animation(isLit ? .easeInOut(duration: 0.35).delay(spreads == 0 ? 0 : spreads + 0.2) : .easeOut(duration: 0.12), value: isLit)
                .scaleEffect(folds ? TourFlight.radius(of: card) * 2 / width : 1, anchor: UnitPoint(x: 0.5, y: card.midY / window.height))
                .animation(folds ? .easeOut(duration: 0.12) : nil, value: folds)
            TourBlack(still: still, run: reduceMotion ? nil : place.run)
                .opacity(place.out || !reduceMotion ? 1 : 0)
                // Only as it fades: on its way it would go from one shape to the other out of sight, under the liquid.
                .animation(reduceMotion ? .easeInOut(duration: 0.25) : nil, value: place.out)
            words
                .frame(width: width)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: { new in
                    height == 0 ? height = new : withAnimation(NotchMotion.island) { height = new }
                }
                // It spreads and folds with the card, bounce and all, never past its sides.
                .modifier(TourFold(shape: alone))
                .opacity(place.out || isServed ? 1 : 0)
                .animation(place.out ? .easeOut(duration: 0.25).delay(spreads == 0 ? 0 : spreads + 0.17) : .easeIn(duration: 0.1), value: place.out)
                .offset(y: top)
                .frame(width: window.width, height: window.height, alignment: .top)
                .clipShape(alone)
        }
        .onChange(of: place.out && (isLit || !calm.isSliding), initial: true) { isLit = $1 }
        .onChange(of: place.out, initial: true) { was, out in
            if !reduceMotion, was != out, !(out && place.startsAhead) { place.go(out: out) }
            place.startsAhead = false
            let next = (turn / 2).rounded(.down) * 2 + (out ? 1 : 2)
            guard was != out else { return turn = out ? 1 : 0 }
            // Nothing here follows it then.
            if isServed { return turn = next }
            let pour = TourPour(card: card, corner: TourCard.corner, notch: closed, center: middle)
            let back = TourFlight(card: card, corner: TourCard.corner, notch: closed, center: middle, isThere: true)
            withAnimation(.linear(duration: (out ? pour.ends : back.ends) * TourFlight.pace)) { turn = next }
        }
        .onChange(of: card, initial: true) { place.stays = (card, closed) }
        // Moved whole as the notch opens and closes, rather than outlined again all the way.
        .offset(y: pushed)
        .frame(width: window.width, height: window.height, alignment: .top)
        .onChange(of: place.out ? card.offsetBy(dx: 0, dy: pushed) : .zero, initial: true) { place.frame = place.out ? card.offsetBy(dx: 0, dy: pushed) : .zero }
        .environment(\.colorScheme, .dark)
        // It takes clicks whether or not it has the keyboard, and looks it.
        .environment(\.controlActiveState, .key)
        .buttonBorderShape(.capsule)
    }

    private var isServed: Bool { served && !reduceMotion }

    @ViewBuilder private var words: some View {
        if isServed { TourServed(run: place.run, shows: place.out) { content.frame(width: width) } } else { content }
    }
}

/// The welcome tour's words, on a card that hangs from the notch and goes up and down with it: what to do,
/// with a picture of it, or what macOS is about to ask, and why.
struct TourCard: View {
    @ObservedObject var progress: TourProgress
    @ObservedObject var model: NotchModel
    @ObservedObject var place: TourCardPlace
    let lessons: TourLessons

    /// The room around what's on it, the same on all four sides, to what's drawn rather than to its frames,
    /// and as much between a picture and its words (the user, 2026-12-23).
    static let room: CGFloat = 22
    static let width = room * 3 + TourPicture.size.width + column
    /// The window it's in, with room for its shadow.
    static let window = CGSize(width: width + OpenShadow.room * 2, height: 640)
    fileprivate static let gap: CGFloat = 10
    nonisolated fileprivate static let corner: CGFloat = 36
    /// Between a step's words and its button, at the least, and how tall that is.
    private static let overButton: CGFloat = 13
    fileprivate static let button: CGFloat = 24

    /// How wide the words are: as English has them, or for a language that says it at more length, as wide
    /// as it takes to leave them, with the button under them, no taller than the picture, and to have the
    /// switch, and the way to the menu bar and back, beside their button.
    static let column = column(
        for: Set(TourWords.steps),
        least: VStack {
            TourPlaces(inMenuBar: false, choose: { _ in }, goBack: {}, goOn: {})
            TourPlaces(inMenuBar: true, choose: { _ in }, goBack: {}, goOn: {})
            TourSwitch(goBack: {}, goOn: {})
        })

    /// Wide enough for these words, and for the buttons under them.
    static func column(for said: Set<TourWords>, least buttons: some View) -> CGFloat {
        let most = TourPicture.size.height - button - overButton, least = NSHostingView(rootView: buttons.fixedSize()).fittingSize.width
        return stride(from: 236, to: 340, by: 4).first { width in width >= least && said.allSatisfy { TourText.height(of: $0, width: width) <= most } } ?? max(least.rounded(.up), 340)
    }

    var body: some View {
        // Under Live Activities one after another it's clear of the tallest all along: pointed at, none slips
        // from under the pointer.
        let clear = progress.step == .activities && !place.leaves ? LevelLayout.height(restingHeight: model.closedSize.height) : 0
        HangingCard(
            place: place, closed: model.closedSize, pushed: max(model.metrics.height, clear) - model.closedSize.height, width: Self.width,
            window: Self.window, served: true
        ) {
            TourLesson(progress: progress, model: model, place: place, lessons: lessons).frame(width: Self.width)
        }
        .animation(NotchMotion.island, value: clear)
    }

    /// One gives way to the next: it fades, and the next comes in as it goes, so their words never show
    /// through each other.
    static let turn = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeInOut(duration: 0.25).delay(0.15)), removal: .opacity.animation(.easeInOut(duration: 0.15)))
}

/// What the card says and shows, which sees by itself what step it is: told by the card, from outside what hosts it (see
/// `TourServed`), one step cut to the next (the user, 2026-12-26: "transition between steps of the onboarding was lost").
private struct TourLesson: View {
    @ObservedObject var progress: TourProgress
    @ObservedObject var model: NotchModel
    @ObservedObject var place: TourCardPlace
    let lessons: TourLessons
    @AppStorage(Preferences.liveActivityPlace) private var activities = LiveActivityPlace.notch
    /// Which of a step's ways the picture shows, one after the other.
    @State private var turn = 0

    private var words: TourWords { TourWords(progress.step, page: model.page, inMenuBar: activities == .menuBar) }

    var body: some View {
        let words = words
        return ZStack(alignment: .top) {
            lesson(words)
                // As Live Activities go to the other place, only its words change.
                .id(progress.step == .activities ? TourWords(.activities) : words)
                .transition(TourCard.turn)
        }
        .animation(.easeInOut(duration: 0.25), value: words)
    }

    // MARK: A step

    private func lesson(_ words: TourWords) -> some View {
        // The title level with the picture's top and the button with its bottom, so nothing moves from one
        // card to the next, however long the words.
        HStack(alignment: .top, spacing: TourCard.room) {
            ZStack {
                if progress.done {
                    TourCheck().transition(TourCard.turn)
                } else if words.ways.isEmpty {
                    picture.transition(TourCard.turn)
                } else {
                    let shown = min(turn, words.ways.count - 1)
                    // From its start as the card comes out, which is made before (see `OnboardingWindowController.ready`).
                    TourWayPicture(way: words.ways[shown]).id([place.times, shown]).transition(TourCard.turn)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: progress.done)
            .animation(.easeInOut(duration: 0.25), value: turn)
            .frame(width: TourPicture.size.width, height: TourPicture.size.height)
            VStack(alignment: .leading, spacing: 0) {
                // In place of its own words, a moment, and no lower than them.
                ZStack(alignment: .topLeading) {
                    TourText(words: words).opacity(progress.missed ? 0 : 1)
                    if progress.missed { TourText(words: TourWords(missed: words), bright: true).transition(.opacity) }
                }
                .animation(.easeInOut(duration: 0.2), value: progress.missed)
                Spacer(minLength: 0)
                buttons
                    .opacity(progress.done ? 0 : 1)
                    .allowsHitTesting(!progress.done)
                    .accessibilityHidden(progress.done)
                    .animation(.easeInOut(duration: 0.2), value: progress.done)
                    .frame(maxWidth: .infinity, minHeight: TourCard.button, alignment: .trailing)
            }
            .frame(width: TourCard.column, height: TourPicture.size.height, alignment: .top)
        }
        .padding(TourCard.room)
        .task(id: place.out ? words.ways : []) {
            guard place.out else { return }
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
        // Theirs are of each way.
        case .open, .songs, .close, .pages: EmptyView()
        case .sound: TourBars(song: lessons.song)
        case .lyrics: TourLyrics(song: lessons.song)
        case .players: TourPlayers()
        case .drop: if let photo = lessons.photo { TourPhoto(file: photo, moved: lessons.dragged) }
        case .screenshots: TourScreenshot()
        case .activities: TourActivities(round: lessons.round) { place.moved() }
        case .battery: TourBattery()
        case .ready: TourIcon(size: TourPicture.size.height)
        }
    }

    /// Where macOS has to be asked, only Allow, which has it ask; while it does, a wheel. With nothing to be done, on
    /// past what it says.
    @ViewBuilder private var buttons: some View {
        if progress.step == .activities {
            TourPlaces(inMenuBar: activities == .menuBar, choose: lessons.choose, goBack: lessons.goBack, goOn: lessons.goOn)
        } else if progress.step == .ready {
            TourSwitch(goBack: lessons.goBack, goOn: lessons.goOn)
        } else if progress.asking {
            HStack(spacing: TourBack.gap) {
                // As on Apple's own setup pages (`OBTemplateContainerViewController`): the wheel alone, in the other
                // button's place, and the main one dimmed (the user, 2026-12-27: "keep just the wheel in the same way
                // apple does it on their own onboarding").
                if lessons.canGoBack || progress.locked {
                    TourBack(action: lessons.goBack)
                        .opacity(progress.locked ? 0 : 1)
                        .disabled(progress.locked)
                        .accessibilityHidden(progress.locked)
                        .overlay {
                            if progress.locked { ProgressView().controlSize(.small).accessibilityLabel(Text("Waiting for your answer…")) }
                        }
                }
                Button("Allow") { lessons.ask() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(progress.locked)
            }
            .animation(.easeInOut(duration: 0.2), value: progress.locked)
        } else {
            HStack(spacing: TourBack.gap) {
                if lessons.canGoBack { TourBack(action: lessons.goBack) }
                Button("Skip", action: lessons.goOn)
                    .buttonStyle(.glass)
            }
        }
    }
}

/// The way back to the step before, beside the button that goes on (the user, 2026-12-25: "add a back button to the
/// onboarding").
struct TourBack: View {
    let action: () -> Void

    static let gap: CGFloat = 8

    var body: some View {
        Button(action: action) {
            // As tall, with the glass round it, as the button beside it.
            Image(systemName: "chevron.backward").frame(width: 18, height: 18)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text("Go Back"))
        .help(Text("Go Back"))
    }
}

/// What a step says.
struct TourText: View {
    let words: TourWords
    var bright = false

    /// How far under the top of its line the title's letters start: left out, so they're level with what's
    /// beside them.
    private static let overTitle: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(words.title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.opacity)
            Text(words.text)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(bright ? 1 : 0.62))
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
/// and forth for as long as it takes to pick. A link rather than a switch of any kind (the user, 2026-12-24), in as few
/// words as say it ("too cluttered", 2026-12-25).
struct TourPlaces: View {
    let inMenuBar: Bool
    let choose: (LiveActivityPlace) -> Void
    let goBack: () -> Void
    let goOn: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            if LiveActivityPlace.hasMenuBar { places }
            Spacer(minLength: 8)
            TourBack(action: goBack).padding(.trailing, TourBack.gap)
            Button("Continue", action: goOn)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .fixedSize()
        }
    }
    private var places: some View {
        Button {
            choose(inMenuBar ? .notch : .menuBar)
        } label: {
            HStack(spacing: 5) {
                // Half a turn, after which it looks as it did.
                Image(systemName: "arrow.left.arrow.right")
                    .imageScale(.small)
                    .rotationEffect(.degrees(inMenuBar ? 180 : 0))
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.75), value: inMenuBar)
                Text(inMenuBar ? "Use notch" : "Use menu bar")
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
    }
}

/// Whether Glance opens with the Mac, under the last step's words, and out of the tour.
private struct TourSwitch: View {
    let goBack: () -> Void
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
            TourBack(action: goBack).padding(.trailing, TourBack.gap)
            Button("Done", action: goOn)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .fixedSize()
        }
    }
}
