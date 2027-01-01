//
//  NotchView.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI
import os

enum NotchState {
    case closed  // resting: exactly the size of the hardware notch
    case peek  // pointer is on it; keep the compact footprint while waiting to open
    case open  // fully expanded
}

/// macOS's Reduce Transparency and Increase Contrast settings, watched so the notch follows them as
/// they change.
@MainActor
final class SystemAccessibility: ObservableObject {
    static let shared = SystemAccessibility()
    @Published private(set) var reducesTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    @Published private(set) var increasesContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast

    /// Either one makes the notch opaque, as macOS makes its own glass then.
    var opaque: Bool { reducesTransparency || increasesContrast }

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                withAnimation(.easeInOut(duration: 0.4)) {
                    self?.reducesTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
                    self?.increasesContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
                }
            }
        }
    }
}

/// How the open notch's glass looks: from completely clear Liquid Glass to solid black, and from
/// no blur of what's behind it to a full one. Shared by the notch and the pictures of it in Settings.
enum GlassLook {
    /// How much the glass blurs what's behind it: none at all, so it shows through sharp, to a
    /// smear at 24 points (Liquid Glass's own is 10). Eased in, so the slider's first half covers
    /// the subtle blurs.
    static func blur(_ amount: Double) -> CGFloat { 24 * pow(min(max(amount, 0), 1), 1.5) }
    /// Even clear, the glass is dimmed by a third, as Apple dims clear glass over bright content, so
    /// the player's times and buttons read over a light window; eased in, so most of the way is
    /// glass and it turns opaque near the end. The top is black whatever this is.
    static let floor = 0.35
    static func black(_ darkness: Double) -> Double { floor + (1 - floor) * darkness * darkness }

    /// The other way round: the setting that gives a blur of `points`, and the darkness that gives
    /// black at `opacity`.
    static func amount(blur points: CGFloat) -> Double { pow(min(max(Double(points) / 24, 0), 1), 2.0 / 3) }
    static func darkness(black opacity: Double) -> Double { ((min(max(opacity, floor), 1) - floor) / (1 - floor)).squareRoot() }
}

/// Spotlight's search field glass on macOS 27: SwiftUI's private `_Glass.siri` with the subvariant
/// "spotlightField", one of the subvariants DesignLibrary resolves, beside "searchResults" for the
/// results under the field. For it, DesignLibrary puts one more layer between the glass and its
/// foreground: the shape filled with black, opaque at the top and at half at the bottom, evenly over
/// its whole height (a gradient contour at an angle of pi). The glass under it blurs lightly (5
/// points), adds no fill and refracts strongly at its edge (-80 over 16.7 points), so what's behind
/// shows faintly low down and bends round the bottom edge. All read from macOS 27.3. Drawn active,
/// as Spotlight's own is while it has focus. Not public, so linked weakly and used only where it's
/// there; nil elsewhere, where the notch keeps its glass.
enum FadingGlass {
    static let glass: Glass? = {
        let all = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        let parts = ["$s7SwiftUI6_GlassV4siriACvgZ", "$s7SwiftUI6_GlassV10subvariantyACSSSgF", "$s7SwiftUI6_GlassV21forceActiveAppearanceyACSbF"]
        guard parts.allSatisfy({ dlsym(all, $0) != nil }), laidOutAsGlass else { return nil }
        return Glass.privateSiri().privateSubvariant("spotlightField").privateForceActive(true)
    }()

    /// `_Glass` is laid out as `Glass` is; checked, since one of another size would corrupt memory.
    static let laidOutAsGlass: Bool = {
        guard let type = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "$s7SwiftUI6_GlassVMa") else { return false }
        let metadata = unsafeBitCast(type, to: (@convention(c) (Int) -> UnsafeRawPointer).self)(0)
        let witnesses = metadata.load(fromByteOffset: -8, as: UnsafeRawPointer.self)
        return witnesses.load(fromByteOffset: 8 * 8, as: Int.self) == MemoryLayout<Glass>.size
    }()

    /// The black layer's opacity at the top and at the bottom, as DesignLibrary sets it.
    static let topBlack = 1.0
    static let bottomBlack = 0.5

    /// What Appearance's sliders show while it's on: the clear glass set to them looks as it does,
    /// measured side by side over light text and dark on 2026-12-09. Under black at 0.62 it's as
    /// light as this glass on average down the notch; under the 0.75 this black layer averages, it
    /// was darker, as this glass passes more than its black layer alone would. And with 2.25 points
    /// of blur as much of what's behind shows through the notch as a whole: this glass refracts at
    /// its bottom edge, which shows what's behind there sharper than higher up, where its blur
    /// looks as 3.75 points of the clear glass's own (see `GlassBlur`) do.
    static let sliderBlack = 0.62
    static let sliderBlurPoints: CGFloat = 2.25
    static let darkness = GlassLook.darkness(black: sliderBlack)
    static let blur = GlassLook.amount(blur: sliderBlurPoints)

    /// For Settings' small pictures, which can't draw Liquid Glass: its glass maps what's behind it
    /// from black and white to 0.1 and 1, no brighter than 0.75 (the face of its `glassBackground`
    /// filter), which is close to a white veil at a tenth under a black one at a quarter.
    static let veilWhite = 0.1
    static let veilBlack = 0.25
}

/// SwiftUI's own, for `FadingGlass`. Public only because a weak link needs it, so that a macOS
/// without them still opens Glance; `FadingGlass` checks they're there before calling them.
extension Glass {
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV4siriACvgZ")
    public static func privateSiri() -> Glass
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV10subvariantyACSSSgF")
    public func privateSubvariant(_ name: String?) -> Glass
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV21forceActiveAppearanceyACSbF")
    public func privateForceActive(_ on: Bool) -> Glass
}

/// The notch's corners follow its height. Closed, it matches the hardware notch: small flares out
/// into the screen's edge at the top and small rounded corners at the bottom.
/// Opening, both grow to the player's radius, easing in and out, so all four
/// corners match by the height of the shortest thing that opens.
struct NotchCorners: Equatable {
    var restingHeight: CGFloat
    var radius: CGFloat

    static let restingFlare: CGFloat = 6
    private static let restingBottomRadius: CGFloat = 12
    /// Preserve the camera corner profile through the first few points of growth.
    private static let cornerGrowthInset: CGFloat = 7
    /// The height, by the notch's at rest, of the tray and the player, with their top corners the
    /// radius: what's shorter has them in proportion.
    private static let fullHeight: CGFloat = 4.625

    struct Radii {
        var flare: CGFloat
        var bottom: CGFloat
    }

    /// With wings out, their ends are round, half the height across, as the Dynamic Island's are.
    func radii(forHeight height: CGFloat, wingEnds: CGFloat = 0) -> Radii {
        let swollen = restingHeight + Self.cornerGrowthInset
        let grown = min(max((height - swollen) / max(restingHeight * TimerLayout.tall - swollen, 1), 0), 1)
        let progress = grown * grown * (3 - 2 * grown)
        let bottom = Self.restingBottomRadius + (radius - Self.restingBottomRadius) * progress
        let flare = min(radius * height / (restingHeight * Self.fullHeight), radius)
        return Radii(
            flare: Self.restingFlare + (flare - Self.restingFlare) * progress,
            bottom: bottom + (min(height / 2, radius) - bottom) * wingEnds)
    }
}

/// The size the view draws for a given moment.
/// Tells where the notch is drawn on each frame of its animations: its size, and how far it's slid
/// up through the display's edge. The pointer then shrinks into the notch where it is, rather than
/// where it's going (the user, 2026-12-17: it shrank as Glance opened, while the notch was still
/// sliding in and couldn't be seen).
struct DrawnPlace: GeometryEffect {
    /// What was last drawn; nil until it's drawn.
    final class Report: @unchecked Sendable {
        var width: CGFloat?
        var height: CGFloat?
        var fold: CGFloat?
        var vanish: CGFloat?
    }

    var width: CGFloat
    var height: CGFloat
    var fold: CGFloat
    var vanish: CGFloat
    let report: Report

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(width, height), AnimatablePair(fold, vanish)) }
        set {
            (width, height) = (newValue.first.first, newValue.first.second)
            (fold, vanish) = (newValue.second.first, newValue.second.second)
        }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        report.width = width
        report.height = height
        report.fold = fold
        report.vanish = vanish
        return ProjectionTransform()
    }
}

/// The notch slid up through the display's top edge by `vanish` of `height`, as it's turned on and
/// off. Carried past where it rests by a spring's overshoot, it stretches down from the edge
/// instead, as a drop does on landing, and never comes away from it.
struct Arriving: GeometryEffect {
    var vanish: CGFloat
    let height: CGFloat
    /// How much taller for each of `height` past its rest: on `NotchMotion.arrive`, about a tenth
    /// past, so about a seventh taller.
    static let give: CGFloat = 1.4

    var animatableData: CGFloat {
        get { vanish }
        set { vanish = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard vanish < 0 else { return ProjectionTransform(CGAffineTransform(translationX: 0, y: -vanish * height)) }
        return ProjectionTransform(CGAffineTransform(scaleX: 1, y: 1 - vanish * Self.give))
    }
}

struct NotchMetrics {
    var bodyWidth: CGFloat
    var height: CGFloat
    /// How far the top corners flare out on each side.
    var flare: CGFloat
    /// How much of the trailing wing is folded away, back to the camera (see `NotchModel.detached`).
    var fold: CGFloat = 0

    var totalWidth: CGFloat { bodyWidth + flare * 2 }
}

/// Where the pointer is on the closed notch, and what else moves only its outline. Kept apart from
/// the rest of the notch, so following the pointer has only the outline drawn again.
@MainActor
final class NotchPointer: ObservableObject {
    @NotchValue var hoverPlace: CGPoint?
    @NotchValue var bubbleHoverPlace: CGPoint?
    @NotchValue var pressed = false
    @NotchValue var bubblePressed = false
    /// See `NotchModel.arrival`.
    @NotchValue var arrival: CGFloat = 0

    /// See `NotchModel.outline`.
    func outline(swells: Bool, height: CGFloat) -> IslandSwell {
        var swell = IslandSwell.zero
        if swells, let hoverPlace {
            swell = IslandSwell.island(toward: hoverPlace, height: height)
            if pressed { swell = swell.pressed }
        }
        swell.bottom += arrival
        return swell
    }
}

@MainActor
final class NotchModel: ObservableObject {
    @NotchValue private(set) var closedSize: CGSize
    /// The display has a camera housing at the top, which nothing should be drawn under.
    @NotchValue private(set) var hasCamera: Bool
    /// The player's layout and its open size. They change together, animated, when the layout
    /// changes in Settings, and as the lyrics open and close: while they're open, the cover is on
    /// top, whatever Settings says.
    @NotchValue var layout: PlayerLayout
    @NotchValue var openSize: CGSize
    /// The layout chosen, which the player takes while the lyrics aren't open.
    @NotchValue private(set) var chosenLayout: PlayerLayout
    var corners: NotchCorners { NotchCorners(restingHeight: closedSize.height, radius: TimerLayout.tallHeight(closedSize.height) / 2) }
    /// Added to the open notch's width while the lyrics show beside the player.
    let lyricsWidth: CGFloat = 250
    /// The widest a wing gets while a new song is announced; longer titles scroll.
    static let maxPopWing: CGFloat = 150

    /// Closed with the pointer on it, it looks as it does closed, so only opening and closing have it
    /// drawn again.
    var state: NotchState {
        get { opened ? .open : peeking ? .peek : .closed }
        set {
            peeking = newValue == .peek
            opened = newValue == .open
        }
    }
    @NotchValue var opened = false
    private var peeking = false
    /// Opened to the detached activity rather than the notch's own, so it closes through the housing,
    /// for the notch's own to come back.
    @NotchValue var openedFromBubble = false
    /// The bubble ran back into the notch's end as the notch opened, and buds off again once it has
    /// closed.
    @NotchValue var bubbleMerged = false
    /// A presentation change passes through the hardware housing before its new content opens.
    @NotchValue var activityFolded = false
    /// Geometry has begun opening, but its controls are still fading into view.
    @NotchValue var activityOpening = false
    /// Only an expanded activity returning to compact uses the quieter settling spring.
    @NotchValue var activityReturnsInline = false
    var activityControlsHidden: Bool { activityFolded || activityOpening }
    /// The last destination was a tool; its detached-bubble return keeps the original curves.
    @NotchValue var toolPresentation = false
    /// Closed hover and gestures follow the destination that the pointer would open.
    var interactingWithTools: Bool {
        state == .open ? expanded == nil : alert == nil && expansion(fromBubble: bubbleHovered) == nil
    }
    private(set) var activityTransitionID: UInt = 0
    var activityTransitionTask: Task<Void, Never>?
    /// A scene-local accessibility override for isolated previews and motion checks.
    var activityReducesMotion: Bool?

    func advanceActivityTransition() { activityTransitionID &+= 1 }
    /// Where the pointer rests on the closed notch, by its middle (see `IslandSwell.place`), or nil
    /// off it; and on the bubble.
    var hoverPlace: CGPoint? {
        get { pointer.hoverPlace }
        set { pointer.hoverPlace = newValue }
    }
    var bubbleHoverPlace: CGPoint? {
        get { pointer.bubbleHoverPlace }
        set { pointer.bubbleHoverPlace = newValue }
    }
    /// All that only moves the outline (see `NotchPointer`).
    let pointer = NotchPointer()
    /// Just closed, the compact arrives a little taller and relaxes back, as the Mac's island does:
    /// how much taller, at the bottom.
    var arrival: CGFloat {
        get { pointer.arrival }
        set { pointer.arrival = newValue }
    }
    var arrivalTask: Task<Void, Never>?
    /// Rubber-band offset from scroll gestures, in points. Negative squashes the open notch.
    @NotchValue var stretch: CGFloat = 0
    /// How far a drag across has stretched the notch sideways, either way, as it stretches down: a
    /// drag at a slant stretches it both ways at once.
    @NotchValue var lean: CGFloat = 0
    /// What's in the notch stretches this much of what the notch does.
    static let contentGive: CGFloat = 0.5
    var pressed: Bool {
        get { pointer.pressed }
        set { pointer.pressed = newValue }
    }
    /// Music is playing: the closed notch grows wings for the artwork and the waveform.
    @NotchValue var activity = false {
        didSet { arrived(.music, activity) }
    }
    /// A new song started: the wings widen for a moment to show its title and artist.
    @NotchValue var pop = false
    /// Each wing's width while a new song is announced: just enough for its title and artist.
    @NotchValue var popWing: CGFloat = NotchModel.maxPopWing
    /// What the Mac announces (see Activities), and each wing's width for it: for a few seconds the
    /// wings show it, over whatever else they show.
    @NotchValue var alert: NotchAlert? {
        didSet {
            guard alert?.id != oldValue?.id else { return }
            pressedAlertButton = nil
            if focusedAlertButton != nil { focusedAlertButton = nil }
        }
    }
    @NotchValue var alertWing: CGFloat = 0
    /// With the pointer on a device being announced, it extends, as the iPhone's AirPods do.
    @NotchValue var alertExtended = false
    @NotchValue var alertExtendedWing: CGFloat = 0
    /// Between what the wings show and what's announced, the notch folds to rest first and opens
    /// again from there, as the Dynamic Island switches between activities.
    @NotchValue var switching = false
    /// A full-screen app covers this display: the notch keeps to the camera housing, with nothing
    /// beside it, and opens from there as usual. Also while the screen is locked.
    @NotchValue var collapsed = false
    /// The screen is locked: kept to the housing, the notch still swells under the pointer (see
    /// `NotchController.locked`).
    @NotchValue var locked = false
    /// The pointer is up at the menu bar's titles, one of them under the notch (see `MenuTitles`): the closed notch
    /// draws in to the camera, off them, unless something's announced.
    @NotchValue var titlesInUse = false
    var drawnIn: Bool { titlesInUse && state != .open && alert == nil && !(musicShown && pop) }
    /// Nothing shows beside the camera for now.
    var folded: Bool { activityFolded || switching || collapsed || entering || drawnIn }
    /// Holds every activity while an external display's housing slides into place.
    @NotchValue var entering = false
    @Published var soundMenuShown = false
    /// Clock's timer counting down beside the camera, and its stopwatch counting up (see
    /// `ClockActivity`); and each wing's width for the one in the notch.
    @NotchValue var timer: NotchTimer.State? {
        didSet { arrived(.timer, timer != nil) }
    }
    @NotchValue var stopwatch: Stopwatch? {
        didSet { arrived(.stopwatch, stopwatch != nil) }
    }
    @NotchValue var timerWing: CGFloat = 0
    /// The timer's label, as named in Clock.
    @NotchValue var timerName: String?
    /// A call, ringing or going on.
    @NotchValue var call: CallShown? {
        didSet { arrived(.call, call != nil) }
    }
    /// The screen being recorded, and a voice memo being recorded (see `ScreenRecordingWatch` and
    /// `VoiceMemoWatch`).
    @NotchValue var screenRecording: ScreenRecording? {
        didSet { arrived(.screenRecording, screenRecording != nil) }
    }
    @NotchValue var voiceMemo: VoiceMemo? {
        didSet { arrived(.voiceMemo, voiceMemo != nil) }
    }
    /// The screen shared by another app (see `ScreenSharingWatch`).
    @NotchValue var screenSharing: ScreenSharing? {
        didSet { arrived(.screenSharing, screenSharing != nil) }
    }
    /// The apps in control of the Mac (see `AppControlWatch`).
    @NotchValue var control: AppControl? {
        didSet { arrived(.control, control != nil) }
    }
    /// A file coming in over AirDrop (see `AirDropWatch`).
    @NotchValue var airdrop: AirDropShown? {
        didSet { arrived(.airdrop, airdrop != nil) }
    }
    /// Clock’s exact firing alert, including temporarily unavailable controls.
    @NotchValue var alarm: AlarmShown? {
        didSet { arrived(.alarm, alarm != nil) }
    }
    /// The shared user-started recognition request, including its result until Done.
    @NotchValue var recognition: MusicRecognitionActivity.State? {
        didSet { arrived(.recognition, recognition != nil) }
    }
    var recognitionIdentity: UUID?
    /// The selected run, started outside Glance, identified separately from its shortcut.
    @NotchValue var shortcut: ShortcutShown? {
        didSet { arrived(.shortcut, shortcut != nil) }
    }
    /// The lyrics are wanted: the open notch widens to show them beside the player, while a song plays.
    @NotchValue var lyrics = false {
        didSet { if lyrics != oldValue { use(chosenLayout) } }
    }
    /// What's playing is a song, which can have lyrics.
    @NotchValue var songPlaying = false {
        didSet { if songPlaying != oldValue { use(chosenLayout) } }
    }
    /// The welcome tour's pointer, showing how, in the notch's own points (see `demoPointer`).
    @NotchValue var demoPointer: CGPoint?
    /// The welcome tour's Live Activities are on: made up, their buttons do nothing.
    @NotchValue var rehearses = false
    /// Puts away what the tour made up, its own button pressed (see `clockActions`).
    var endRehearsed: (() -> Void)?
    /// Which of the apps in the sharing row it's turned to, and in App Control's.
    @NotchValue var sharingApp: String?
    @NotchValue var controlApp: String?
    @NotchValue var demoPressing = false
    /// Which page the open notch shows: the player, or the tray.
    @NotchValue var page: NotchPage = .player
    /// Where the keyboard is in the open player.
    let keys = PlayerKeys()
    /// The lyrics scrolled through by hand.
    let lyricsScroll = LyricsScroll()
    /// Something is being dragged over the notch, to be dropped in the tray.
    @NotchValue var dropping = false
    /// How far the tray's row is scrolled.
    @NotchValue var trayScroll: CGFloat = 0
    /// How far a swipe to the other page has stretched the notch's width, and what's in it with it,
    /// before it goes.
    @NotchValue var pageStretch: CGFloat = 0
    /// How many items the tray holds, which its width follows.
    @NotchValue var trayItems = 0
    /// Some item's name in the tray takes two lines, which its height follows.
    @NotchValue var trayNamesWrap = true
    /// The widest the tray grows: room for six items and half the next, or less on a narrow display.
    @NotchValue var trayMaxWidth = Shelf.peekWidth
    /// The tray on the player's grid: the padding either side of its first and last icons, as of the
    /// cover and the buttons, and under its row. As wide as its items, from three items' width,
    /// fewer sitting in the middle of it, up to `trayMaxWidth`, past which its row scrolls; and
    /// always wider than the camera with the padding either side. Empty, as wide as the player, for
    /// its words; with something dragged in, as wide as the compact player, Cover on top, whatever
    /// the player's layout, for its two places to drop.
    var trayWidth: CGFloat {
        if dropping { return PlayerLayout.top.size(closed: closedSize).width }
        let least = trayItems == 0 ? openSize.width : max(Shelf.narrowest, closedSize.width + PlayerLayout.padding * 2)
        return min(max(Shelf.width(count: trayItems), least), max(trayMaxWidth, least))
    }

    /// The tray's row follows the fingers, giving way past either end.
    func slideTray(by delta: CGFloat, reach: CGFloat) {
        var next = trayScroll - delta
        if next < 0 || next > reach { next = trayScroll - delta * 0.3 }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { trayScroll = min(max(next, -48), reach + 48) }
    }

    /// Back within the row's ends, springing.
    func settleTray(reach: CGFloat) {
        let target = min(max(trayScroll, 0), reach)
        guard target != trayScroll else { return }
        withAnimation(.smooth(duration: 0.35)) { trayScroll = target }
    }

    /// Its row just below the camera, as the player's column below it starts, and the padding under it.
    var trayHeight: CGFloat {
        closedSize.height + PlayerLayout.cameraGap + Shelf.rowHeight(wrapping: trayNamesWrap || dropping) + PlayerLayout.padding
    }
    /// Where AirDrop's place to drop is, in the notch's points, while it shows; and whether something
    /// dragged is over it.
    var airDropFrame: CGRect?
    /// Where Keep in Tray is, for lighting it under a drag.
    var keepFrame: CGRect?
    /// The place to drop a drag is over, lit while it's there and only then.
    @NotchValue var dropTarget: DropTarget?

    /// The lyrics show only for a song, on the player; for a video, a podcast or nothing at all
    /// they fold away, and come back with the next song.
    var showsLyrics: Bool { lyrics && songPlaying && page == .player }
    /// How far a sideways swipe has pushed the artwork, before it skips.
    @NotchValue var nudge: CGFloat = 0
    /// Where the player's buttons sit, so the window can hand clicks there to them.
    var controlFrames: [CGRect] = []
    /// Where a timer that's done has its buttons, which work in the closed notch, and which one the
    /// pointer is on.
    var alertButtons: [AlertButton: CGRect] = [:]
    @NotchValue var hoveredButton: AlertButton?
    @NotchValue var pressedAlertButton: AlertButton?
    /// The one with the ring, while the keyboard is on an announcement.
    @NotchValue var focusedAlertButton: AlertButton?

    /// Opened to an activity's own view, as the Dynamic Island expands one, rather than to the
    /// player: AirDrop, the timer, the stopwatch, or an alarm.
    @NotchValue var expanded: Activity?

    /// What can show at once: a call, the screen being recorded, the screen shared, a voice memo being
    /// recorded, music, a file coming in over AirDrop, Clock's timer, its stopwatch, an alarm, Music
    /// Recognition, a shortcut, the apps in control of the Mac.
    enum Activity: String, Hashable, CaseIterable {
        case call, screenRecording, screenSharing, voiceMemo, music, airdrop, timer, stopwatch, recognition, alarm, shortcut, control
    }

    /// When each one going on started, in turn: as on the iPhone, they take the notch first come,
    /// first served, whatever they are. One that ends and starts again goes to the back.
    private var arrivals: [Activity: Int] = [:] {
        didSet { keptOrder = nil }
    }
    private var arrivalCount = 0

    /// Distinguishes an activity that ended and returned while a menu was tracking.
    func arrival(of activity: Activity) -> Int? { arrivals[activity] }

    /// The order they started in is kept for when Glance opens again, or the notch is made again: one
    /// still going takes its place back as it's found, if that's soon after (see `keepsOrder`). Only
    /// the notch on the screen keeps it, not Settings' pictures of it or a test's.
    var keepsOrder = false {
        didSet { if keepsOrder, !oldValue { restoreOrder() } }
    }
    /// Each activity going on before, by its place then, all before anything new.
    private var restoredOrder: [Activity: Int] = [:]
    private var restoredUntil = Date.distantPast
    /// How long after the notch is made what was going on before is waited for: a call in another
    /// app takes a few seconds to be found again.
    static let restoreWindow: TimeInterval = 30
    static let orderKey = "activityOrder"

    private func restoreOrder() {
        let saved = (UserDefaults.standard.stringArray(forKey: Self.orderKey) ?? []).compactMap(Activity.init(rawValue:))
        restoredOrder = Dictionary(saved.enumerated().map { ($1, $0 - saved.count) }, uniquingKeysWith: { first, _ in first })
        restoredUntil = .now + Self.restoreWindow
        // Any found already take their places back too.
        for (activity, place) in restoredOrder where arrivals[activity] != nil {
            arrivals[activity] = place
            restoredOrder[activity] = nil
        }
        saveOrder()
    }

    /// What starts and ends in the notch on the screen, to tell an activity never found from one
    /// found but not seen: `log stream --predicate 'subsystem == "dev.vibe.Glance"'`.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "activities")

    private func arrived(_ activity: Activity, _ present: Bool) {
        guard present else {
            if keepsOrder, arrivals[activity] != nil {
                Self.log.notice("\(activity.rawValue, privacy: .public) ended")
                // Hidden, music is gone from here too, and ends with its app.
                if activity != .music { HiddenActivities.shared.show(activity) }
            }
            arrivals[activity] = nil
            return saveOrder()
        }
        guard arrivals[activity] == nil else { return }
        if keepsOrder { Self.log.notice("\(activity.rawValue, privacy: .public) started") }
        if Date.now < restoredUntil, let place = restoredOrder.removeValue(forKey: activity) {
            arrivals[activity] = place
        } else {
            arrivalCount += 1
            arrivals[activity] = arrivalCount
        }
        saveOrder()
    }

    /// Those going on, in the order they started, with any still waited for from before in their
    /// places among them.
    private func saveOrder() {
        guard keepsOrder else { return }
        let waiting = Date.now < restoredUntil ? restoredOrder : [:]
        let order = arrivals.merging(waiting) { now, _ in now }.sorted { $0.value < $1.value }.map(\.key.rawValue)
        UserDefaults.standard.set(order, forKey: Self.orderKey)
    }

    /// Swiped away, each until it changes: Clock's timer or stopwatch, AirDrop. Music's
    /// goes with `activity`.
    @NotchValue var dismissed: Set<Activity> = [] {
        didSet { keptOrder = nil }
    }

    /// Hidden from the notch's menu (see `HiddenActivities`).
    @NotchValue var hidden: Set<Activity> = [] {
        didSet { keptOrder = nil }
    }

    /// Those showing now, in the order they started: every one going on, whatever else is. The first
    /// has the notch, the second is detached beside it, and the rest wait their turn.
    var activities: [Activity] { Self.announcedFirst(startedOrder, announcing: pop) }

    /// A new song announced ahead of its place: the player it opens to belongs with the bubble the
    /// song goes back to, the notch's own activity beside it, as opened from the bubble.
    var songAnnouncedAhead: Bool { pop && activities.first == .music && startedOrder.first != .music }

    /// In the order they started, as they come back once a new song's moment is over. Kept, as it's
    /// asked for dozens of times at every step of the notch's animation and every move of the
    /// pointer, and worked out again only as one starts or ends (each of them says so to
    /// `arrived`, which changes `arrivals`) or is swiped away: sorted afresh each time, it was most
    /// of what opening the notch cost Glance itself (2026-12-21).
    private var startedOrder: [Activity] {
        if let keptOrder { return keptOrder }
        let order = workedOutOrder
        keptOrder = order
        return order
    }
    private var keptOrder: [Activity]?

    private var workedOutOrder: [Activity] {
        var shown: [Activity] = []
        if call != nil { shown.append(.call) }
        if screenRecording != nil { shown.append(.screenRecording) }
        if screenSharing != nil { shown.append(.screenSharing) }
        if voiceMemo != nil { shown.append(.voiceMemo) }
        if activity { shown.append(.music) }
        if airdrop != nil { shown.append(.airdrop) }
        if timer != nil { shown.append(.timer) }
        if stopwatch != nil { shown.append(.stopwatch) }
        if alarm != nil { shown.append(.alarm) }
        if recognition != nil { shown.append(.recognition) }
        if shortcut != nil { shown.append(.shortcut) }
        if control != nil { shown.append(.control) }
        let ordered = shown.filter { !dismissed.contains($0) && !hidden.contains($0) }.enumerated()
            .sorted { (arrivals[$0.element] ?? .max, $0.offset) < (arrivals[$1.element] ?? .max, $1.offset) }.map(\.element)
        return Self.controlLast(Self.searchBeforeMusic(ordered))
    }

    /// A new song's name, for its moment, takes the notch wherever the music is: everything folds
    /// to the housing together, the song comes out with its cover and name, and once it's over
    /// everything folds again and comes back in its order (the user, 2026-12-09: "when switching
    /// songs with more live activities playing, all should collapse, show the song change and
    /// expand again").
    nonisolated static func announcedFirst(_ order: [Activity], announcing: Bool) -> [Activity] {
        guard announcing, let music = order.firstIndex(of: .music), music > 0 else { return order }
        var order = order
        order.remove(at: music)
        order.insert(.music, at: 0)
        return order
    }

    /// The one exception to first come, first served: a song search listens to the music, so it
    /// takes the notch and the music shows beside it, wherever it came (the user, 2026-11-29: "it
    /// should have appeared in the notch with the player as the detached trailing").
    nonisolated static func searchBeforeMusic(_ order: [Activity]) -> [Activity] {
        guard let search = order.firstIndex(of: .recognition), let music = order.firstIndex(of: .music), music < search else { return order }
        var order = order
        order.remove(at: search)
        order.insert(.recognition, at: music)
        return order
    }

    /// The other exception: App Control is always last, as macOS ranks its own. With a clipboard or a window
    /// manager it's there all day, and it would keep the notch from what plays. Beside one other, it's the
    /// one detached (the user, 2026-12-27, with music playing: "app control should appear on the notch").
    nonisolated static func controlLast(_ order: [Activity]) -> [Activity] {
        guard let control = order.firstIndex(of: .control), control < order.count - 1 else { return order }
        var order = order
        order.append(order.remove(at: control))
        return order
    }

    /// Every ongoing activity with an expanded view, including those waiting behind the two
    /// visible places. A visible announcement keeps its own controls; one waiting behind an
    /// already-open page must not block navigation to the other activities.
    var openableActivities: [Activity] {
        guard alert == nil || state == .open else { return [] }
        return activities.filter { activity in
            if activity == .screenRecording, case .countdown = screenRecording { return false }
            return true
        }
    }

    @discardableResult
    func selectActivity(_ activity: Activity, onCollapse: (() -> Void)? = nil) -> Bool {
        guard openableActivities.contains(activity) else { return false }
        let pendingTool = toolPresentation && activityTransitionTask != nil
        changeActivityPresentation(animation: NotchMotion.expand, onCollapse: onCollapse) {
            if pendingTool { state = .open }
            keys.clear()
            page = .player
            expanded = activity == .music ? nil : activity
            openedFromBubble = activity == second
        }
        return true
    }

    /// Music has the notch's wings: it comes first. Second, it's detached beside the notch.
    var musicShown: Bool { activities.first == .music }

    /// An activity's timer or stopwatch, if it's one.
    func clock(of activity: Activity) -> ClockShown? {
        switch activity {
        case .call, .screenRecording, .screenSharing, .voiceMemo, .music, .airdrop, .recognition, .alarm, .shortcut, .control: nil
        case .timer: timer.map(ClockShown.timer)
        case .stopwatch: stopwatch.map(ClockShown.stopwatch)
        }
    }

    /// Opened to a recording: Voice Memos as wide as the iPhone's island, the screen recording as its
    /// time needs.
    func openWidth(of recording: Recording) -> CGFloat {
        switch recording {
        case .voiceMemo: RecordingLook.memoWidth(restingHeight: closedSize.height, camera: camera)
        case .screen(let screen): RecordingLook.screenWidth(restingHeight: closedSize.height, camera: camera, length: screen.length())
        case .sharing(let sharing): RecordingLook.sharingWidth(restingHeight: closedSize.height, camera: camera, apps: sharing.apps, shown: sharing.app(sharingApp), hasCamera: hasCamera)
        }
    }

    /// Opened to App Control: as wide as the app it's turned to needs.
    func openWidth(of control: AppControl) -> CGFloat {
        AppControlRow.width(of: control, turnedTo: controlApp, restingHeight: closedSize.height, camera: camera, hasCamera: hasCamera)
    }

    /// A recording countdown has no expanded view: neither resting on it nor a click opens it.
    func opensToNothing(fromBubble onBubble: Bool) -> Bool {
        guard alert == nil, (onBubble ? detached : nil) ?? activities.first == .screenRecording, case .countdown? = screenRecording else {
            return false
        }
        return true
    }
    var opensToNothing: Bool { opensToNothing(fromBubble: false) }

    /// An activity's recording, if it's one.
    func recording(of activity: Activity) -> Recording? {
        switch activity {
        case .screenRecording: screenRecording.map(Recording.screen)
        case .screenSharing: screenSharing.map(Recording.sharing)
        case .voiceMemo: voiceMemo.map(Recording.voiceMemo)
        default: nil
        }
    }

    /// The timer or stopwatch in the notch, when one comes first; the first of them, which has the
    /// notch once nothing plays.
    var notchClock: ClockShown? { activities.first.flatMap(clock(of:)) }
    var firstClock: ClockShown? { timer.map(ClockShown.timer) ?? stopwatch.map(ClockShown.stopwatch) }

    /// The Dynamic Island's minimal presentation. One activity has both sides of the camera; with
    /// more, two show: the first attached to the notch, by its leading side alone, and this one
    /// detached off its trailing side (see `IslandBubble`). Any others wait their turn. None while
    /// the notch is open, something else is announced, or a new song's name shows: it runs back into
    /// the notch while it does.
    var detached: Activity? {
        guard state != .open, alert == nil, !folded, !(musicShown && pop) else { return nil }
        return second
    }

    /// The second of those showing, which is detached while the notch is closed.
    var second: Activity? { activities.dropFirst().first }

    /// What's announced goes on, and is opened to from its announcement: an app that takes control as
    /// something else has the notch.
    var announced: Activity? { alert?.kind == .control && control != nil ? .control : nil }

    /// What opening shows, as the Dynamic Island expands what was clicked: what's announced, the detached
    /// activity, or the notch's. Nil for music, which opens to the player.
    func expansion(fromBubble onBubble: Bool) -> Activity? {
        if let announced { return announced }
        let activity = (onBubble ? detached : nil) ?? activities.first
        return activity == .music ? nil : activity
    }

    /// The timer or stopwatch opened to, and the room the camera takes in the middle of its row.
    var expandedClock: ClockShown? { expanded.flatMap(clock(of:)) }
    /// What the notch was opened to has gone: the timer ended, the stopwatch was reset, or the call
    /// ended.
    var expandedGone: Bool {
        switch expanded {
        case .timer, .stopwatch: expandedClock == nil
        case .alarm: alarm == nil
        case .recognition: recognition == nil
        case .shortcut: shortcut == nil
        case .call: call == nil
        case .screenRecording: screenRecording == nil
        case .screenSharing: screenSharing == nil
        case .voiceMemo: voiceMemo == nil
        case .airdrop: airdrop == nil
        case .control: control == nil
        case .music, nil: false
        }
    }
    /// Its name as it shows and as VoiceOver says it: Timer, unless it was given a label in Clock,
    /// or Stopwatch.
    func name(of activity: Activity) -> String {
        switch activity {
        case .call: call?.name ?? String(localized: "Call")
        case .screenRecording: String(localized: "Screen Recording")
        case .screenSharing: String(localized: "Screen Sharing")
        case .voiceMemo: String(localized: "Voice Memo")
        case .music: String(localized: "Music")
        case .timer: timerName ?? String(localized: "Timer")
        case .stopwatch: String(localized: "Stopwatch")
        case .airdrop: "AirDrop"
        case .alarm: alarm?.alarm.title ?? String(localized: "Alarm")
        case .recognition: String(localized: "Music Recognition")
        case .shortcut: shortcut?.run.shortcut.name ?? String(localized: "Shortcuts")
        case .control: String(localized: "App Control")
        }
    }
    var camera: CGFloat { closedSize.width }

    /// The pointer highlights the detached activity; pressing it squeezes it.
    @NotchValue var bubbleHovered = false
    var bubblePressed: Bool {
        get { pointer.bubblePressed }
        set { pointer.bubblePressed = newValue }
    }
    /// Opens the detached activity, or the notch's own, as a click on it does, for VoiceOver (set by
    /// the notch's controller).
    var openBubble: () -> Void = {}
    var openNotch: () -> Void = {}
    /// Music recognition, opened, handing what it showed on to what it found.
    @NotchValue var recognitionSwapping = false

    /// Turning the notch off and on, 0 to 1: translation above the display edge.
    @NotchValue var vanish: CGFloat = 0
    /// Where the notch is drawn as it animates, frame by frame (see `DrawnPlace`).
    let drawn = DrawnPlace.Report()

    init(closedSize: CGSize, layout: PlayerLayout, hasCamera: Bool) {
        self.closedSize = closedSize
        self.hasCamera = hasCamera
        self.layout = layout
        chosenLayout = layout
        let openSize = layout.size(closed: closedSize)
        self.openSize = openSize
    }

    /// A different display reshapes this same preview, preserving its pages and activities.
    func useDisplay(size: CGSize, camera: Bool) {
        closedSize = size
        hasCamera = camera
        openSize = layout.size(closed: size)
    }

    /// Switches to another layout in place; while the lyrics are open, once they close.
    func use(_ layout: PlayerLayout) {
        chosenLayout = layout
        let shown = lyrics && songPlaying ? PlayerLayout.top : layout
        guard shown != self.layout else { return }
        self.layout = shown
        openSize = shown.size(closed: closedSize)
    }

    /// Each side of the camera while music plays: as wide as the artwork's square needs, right up to
    /// the camera, or wider while a new song is announced; as wide as an announcement or a timer
    /// needs, against the camera too.
    var wing: CGFloat {
        let resting = LiveActivityView.restingWing(restingHeight: closedSize.height)
        if folded { return 0 }
        if alert != nil { return max(alertExtended ? alertExtendedWing : alertWing, resting) }
        // Only while the song shows in the notch, which it takes as it's announced.
        if activity, pop, musicShown { return max(popWing, resting) }
        return restingWing(besideAnother: detached != nil)
    }

    /// The same for what's going on alone, with nothing announced, another detached beside it or not.
    private func restingWing(besideAnother: Bool) -> CGFloat {
        let resting = LiveActivityView.restingWing(restingHeight: closedSize.height)
        let h = closedSize.height
        // With another detached, the first keeps its own side as it is; its trailing side folds away
        // (see `NotchMetrics.fold`), the other taking its place in a bubble. A time is made room for
        // a moment before it gains a digit (see `ahead`).
        if activities.first == .call, let call { return ahead { CallLayout.wing(for: call, restingHeight: h, at: $0) } }
        if let recording = activities.first.flatMap(recording(of:)) { return ahead { RecordingLook.wing(for: recording, restingHeight: h, at: $0) } }
        // A timer or the stopwatch with the notch. A timer with another activity detached keeps its
        // time beside its ring, squeezed.
        if case .timer(let timer)? = notchClock, besideAnother {
            return max(ahead { SystemActivityView.squeezedWing(for: timer, restingHeight: h, at: $0) }, resting)
        }
        if notchClock != nil { return max(timerWing, resting) }
        if activities.first == .alarm, let alarm { return max(AlarmCompactView.wing(for: alarm, restingHeight: closedSize.height), resting) }
        if activities.first == .recognition, let recognition {
            return max(MusicRecognitionCompactView.wing(for: recognition, restingHeight: closedSize.height), resting)
        }
        if activities.first == .shortcut, let shortcut { return max(ShortcutRunMark.wing(for: shortcut, restingHeight: closedSize.height), resting) }
        if activities.first == .control { return max(AppControlCompactView.wing(restingHeight: h), resting) }
        return activities.isEmpty ? 0 : resting
    }

    /// How far the closed notch goes to either side of its middle with what's going on, whatever's announced or open
    /// over it, and how far the activity detached beside it does: what the menu bar's titles keep clear of (see
    /// `MenuTitles`).
    var reach: (leading: CGFloat, trailing: CGFloat, detached: CGFloat) {
        let half = closedSize.width / 2
        guard !collapsed, !entering else { return (half, half, half) }
        let wing = restingWing(besideAnother: second != nil)
        guard second != nil else { return (half + wing, half + wing, half + wing) }
        let end = half + min(wing, pastHousing)
        return (half + wing, end, end + closedSize.height * (IslandBubble.gap + 1))
    }

    /// How long before a time it shows gains a digit the notch slides wider for it: about as long
    /// as the slide takes, so the longer time steps into room already there.
    static let widthLead: TimeInterval = 0.45

    /// As wide as what's shown needs, now or a moment from now, whichever's wider: a time about to
    /// gain a digit has room made for it as it slides (see `NotchController.refitAsTimesChange`).
    func ahead(_ width: (Date) -> CGFloat) -> CGFloat {
        let now = Date.now
        return max(width(now), width(now + Self.widthLead))
    }

    /// The closed notch's width, with the activity's wings while music plays, a timer runs, or
    /// something's announced.
    var restingWidth: CGFloat { closedSize.width + wing * 2 }

    /// What's announced is as tall as the Dynamic Island's Alarm (see `NotchAlert.tall`).
    var restingTall: Bool { alert.map { $0.tall || alertExtended } == true && !folded }

    /// Whether the black of the notch at rest is off what's there, which is taller. Under a camera only for a level: macOS
    /// gives its slider a knob under the pointer, and glass while it's held, which stand higher (2026-12-31).
    func liftsHousing(isOpen: Bool) -> Bool { isOpen || restingTall && (!hasCamera || alert?.kind == .level) }

    /// The closed notch's height: more than twice as tall while what's announced is.
    var restingHeight: CGFloat {
        guard restingTall else { return closedSize.height }
        // A call coming in and a Focus extended stand as tall as the iPhone's island for them; the
        // rest as tall as its Clock.
        let h = closedSize.height
        if let alert, let height = MacAlerts.openHeight(for: alert, restingHeight: h, closedWidth: closedSize.width, hasCamera: hasCamera) { return height }
        switch alert?.content {
        case .incomingCall(let call): return CallLayout.comingHeight(for: call, restingHeight: h)
        // Each as tall as its padding, the same all around, needs (the user, 2026-11-28).
        case .timerDone: return TimerDoneView.height(restingHeight: h)
        case .alarm(let title): return AlarmRingingView.height(title: title, restingHeight: h)
        case .lowBattery(let percent): return LowBatteryLayout.height(percent: percent, restingHeight: h)
        case .level: return LevelLayout.height(restingHeight: h, hasCamera: hasCamera)
        case .device: return ExpandedDeviceLayout.height(name: alert?.name ?? "", low: alert?.kind.runsLow == true, restingHeight: h)
        default: break
        }
        if alertExtended, alert?.kind == .focus { return TimerLayout.rowHeight(h) }
        return TimerLayout.tallHeight(h)
    }

    /// Open on an activity's own view, rather than the player or the tray.
    var expandedShown: Bool { state == .open && expanded != nil && !activityFolded }

    var metrics: NotchMetrics { metrics(for: state) }

    /// The notch's size in this state; `short`, as if what's announced weren't taller than it.
    func metrics(for state: NotchState, short: Bool = false, housingPhase: Bool = true) -> NotchMetrics {
        if entering || (housingPhase && activityFolded) {
            return NotchMetrics(bodyWidth: closedSize.width, height: closedSize.height, flare: corners.radii(forHeight: closedSize.height).flare)
        }
        let pull = max(stretch, 0)
        let across = abs(lean)
        let resting = short ? closedSize.height : restingHeight
        let (bodyWidth, height): (CGFloat, CGFloat) =
            switch state {
            case .closed, .peek:
                (restingWidth + pull * 0.4 + across, resting + pull)
            case .open where expanded == .airdrop:
                (
                    AirDropLayout.width(restingHeight: closedSize.height, camera: camera) + pull * 0.35 + across,
                    AirDropLayout.openHeight(closedSize.height, from: airdrop.map(ExpandedAirDropView.from) ?? "", asking: airdrop?.asking == true) + pull
                )
            case .open where expanded == .call:
                (
                    ExpandedCallView.width(
                        for: call ?? CallShown(name: "", over: "", phase: .ringing), restingHeight: closedSize.height, closedWidth: closedSize.width)
                        + pull * 0.35 + across,
                    ExpandedCallView.height(for: call ?? CallShown(name: "", over: "", phase: .ringing), restingHeight: closedSize.height) + pull
                )
            case .open where expanded == .alarm && alarm != nil:
                (
                    AlarmActivityView.width(for: alarm!, restingHeight: closedSize.height, camera: camera) + pull * 0.35 + across,
                    AlarmActivityView.height(for: alarm!, restingHeight: closedSize.height) + pull
                )
            case .open where expanded == .shortcut && shortcut != nil:
                (
                    ShortcutRunView.width(for: shortcut!, restingHeight: closedSize.height, camera: camera) + pull * 0.35 + across,
                    ShortcutRunView.height(restingHeight: closedSize.height) + pull
                )
            case .open where expanded == .recognition && recognition != nil:
                (
                    MusicRecognitionActivityView.width(for: recognition!, restingHeight: closedSize.height, camera: camera) + pull * 0.35 + across,
                    MusicRecognitionActivityView.height(for: recognition!, restingHeight: closedSize.height) + pull
                )
            case .open where expanded.flatMap(recording(of:)) != nil:
                (
                    expanded.flatMap(recording(of:)).map(openWidth(of:)).map { $0 + pull * 0.35 + across } ?? 0,
                    (expanded.flatMap(recording(of:)).map { RecordingLook.openHeight($0, restingHeight: closedSize.height) } ?? TimerLayout.rowHeight(closedSize.height))
                        + pull
                )
            case .open where expanded == .control && control != nil:
                (openWidth(of: control!) + pull * 0.35 + across, TimerLayout.rowHeight(closedSize.height) + pull)
            case .open where expanded != nil:
                (
                    ahead { date in
                        ExpandedTimerView.width(
                            for: expandedClock ?? .timer(.paused(left: 0, total: 0)), name: expanded.map(name(of:)) ?? String(localized: "Timer"),
                            restingHeight: closedSize.height, camera: camera, at: date)
                    }
                        + pull * 0.35 + across,
                    ExpandedTimerView.height(for: expandedClock ?? .timer(.paused(left: 0, total: 0)), restingHeight: closedSize.height) + pull
                )
            case .open where page == .tray: (trayWidth + pull * 0.35 + pageStretch + across, trayHeight + pull)
            case .open: (openSize.width + (showsLyrics ? lyricsWidth : 0) + pull * 0.35 + pageStretch + across, openSize.height + pull)
            }
        let flare = corners.radii(forHeight: height).flare
        return NotchMetrics(bodyWidth: bodyWidth, height: height, flare: flare, fold: state == .open || detached == nil ? 0 : max(wing - pastHousing, 0))
    }

    /// The pointer swells the closed notch's outline, and not while it changes, as tall as the
    /// Alarm, folded into a full-screen app's housing, or with Reduce Motion on. Folded into the
    /// housing on the lock screen, it does swell, as nothing else there answers the pointer.
    var swells: Bool {
        state != .open && !activityControlsHidden && (!collapsed || locked) && !entering && !restingTall
            && !(activityReducesMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// How far the notch's outline reaches past its shape: leaning toward the pointer resting on it,
    /// its width given back while pressed, and a little taller just after it closed.
    var outline: IslandSwell { pointer.outline(swells: swells, height: closedSize.height) }

    /// The bubble's, as the notch's but about half as much, back to its resting size while pressed.
    var bubbleOutline: IslandSwell {
        let reduced = activityReducesMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard let bubbleHoverPlace, !bubblePressed, !activityControlsHidden, !reduced else { return .zero }
        return IslandSwell.bubble(toward: bubbleHoverPlace, height: closedSize.height)
    }

    /// How far the notch's swell pushes the bubble beside it along: about half as far as its end
    /// reaches out, so the gap between them narrows a little.
    var bubblePush: CGFloat { state == .open ? 0 : outline.trailing / 2 }

    /// The pointer resting on the closed notch, at a place on it, or gone: the outline swells and
    /// leans toward it, slowly enough that one passing over barely moves it.
    func hover(at place: CGPoint?) {
        guard Self.moved(hoverPlace, to: place) else { return }
        withAnimation(NotchMotion.hover) { hoverPlace = place }
    }

    func hoverBubble(at place: CGPoint?) {
        guard Self.moved(bubbleHoverPlace, to: place) else { return }
        withAnimation(NotchMotion.hover) { bubbleHoverPlace = place }
    }

    /// Far enough to swell it by a tenth of a point or more.
    private static func moved(_ from: CGPoint?, to: CGPoint?) -> Bool {
        guard let from, let to else { return (from == nil) != (to == nil) }
        return abs(from.x - to.x) > 0.02 || abs(from.y - to.y) > 0.02
    }

    /// The compact arrives a little taller after closing from an open view, more after a taller
    /// one (1.3 points after a 61 point view, 4.5 after a 153 point one on the Mac's island), rising
    /// as it comes and relaxing with no bounce.
    static func arrivalSwell(from openHeight: CGFloat, to closedHeight: CGFloat) -> CGFloat {
        min(max(openHeight - closedHeight, 0) * 0.04, closedHeight * 4.5 / 34.5)
    }

    /// From `start`, the compact's taller arrival: up over 0.2 seconds, then back as the swell goes.
    func settleArrival(from openHeight: CGFloat, at start: ContinuousClock.Instant) {
        arrivalTask?.cancel()
        let reduced = activityReducesMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let amount = Self.arrivalSwell(from: openHeight, to: closedSize.height)
        guard !reduced, amount > 0.1 else { return }
        let clock = ContinuousClock()
        let pace = max(NotchMotion.pace, 0.01)
        arrivalTask = Task { @MainActor [weak self] in
            do { try await clock.sleep(until: start, tolerance: .zero) } catch { return }
            withAnimation(Animation.easeOut(duration: 0.2).paced) { self?.arrival = amount }
            do { try await clock.sleep(until: start + .seconds(0.2 / pace), tolerance: .zero) } catch { return }
            withAnimation(NotchMotion.hover) { self?.arrival = 0 }
            self?.arrivalTask = nil
        }
    }

    func cancelArrival() {
        arrivalTask?.cancel()
        arrivalTask = nil
        if arrival != 0 { arrival = 0 }
    }

    /// With another detached, how far the notch's folded end reaches past the camera housing: far
    /// enough that its own corner, as round as the other end's, covers the housing's rounder-cut one,
    /// which would otherwise show at that end. Measured: a quarter more than the two corners differ, as
    /// their curves ease into the sides.
    var pastHousing: CGFloat {
        let h = closedSize.height
        return max(corners.radii(forHeight: h, wingEnds: 1).bottom - corners.radii(forHeight: h, wingEnds: 0).bottom, 0) * 1.25
    }
}

/// Shared timing for the shell, its contents and the detached activity.
enum NotchMotion {
    /// How fast the notch's motions run: 1 always, but slower in a test that films them a frame
    /// at a time.
    nonisolated(unsafe) static var pace: Double = 1

    /// The Mac's own island moves every change of shape on one spring, measured frame by frame
    /// opening, closing and switching: half way in 0.09 seconds, nine tenths by 0.17, a little
    /// under 3% past its end at 0.28, settled by 0.45.
    static let response = 0.38
    static let damping = 0.76

    /// Coming on: down through the display's top edge on a spring that carries it a little past
    /// where it rests, so it stretches down from the edge as it lands and springs back (see
    /// `Arriving`), then out to what it shows on a livelier spring than the island's own (the user,
    /// 2026-12-17: the slide-in was "very flaccid", wanting "more bounce and life").
    static var arrive: Animation { .spring(response: 0.46, dampingFraction: 0.58).paced }
    static var arriveWide: Animation { .spring(response: 0.42, dampingFraction: 0.62).paced }
    /// How long the fold to the housing takes before what comes next grows out of it: the next
    /// phase starts while the fold is still at its furthest past the housing, with no hold.
    static let foldDuration = 0.25
    /// How long until what opened is sharp, and its controls take clicks.
    static let revealDuration = 0.24
    /// With Reduce Motion on, how long the eased opening takes.
    static let expandDuration = 0.28
    /// How long after the growth that carries it a bubble pinches off.
    static let budDelay = 0.17
}

extension Animation {
    /// At the notch's pace: as it is, unless a test films it slower.
    var paced: Animation { NotchMotion.pace == 1 ? self : speed(NotchMotion.pace) }
}

extension NotchMotion {
    /// The island's one spring, or with Reduce Motion on, an ease with no travel past its end.
    static var island: Animation {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return eased(duration: expandDuration)
        }
        return .spring(response: response, dampingFraction: damping).paced
    }

    static var expand: Animation { island }

    /// Back to the compact it opened from, on the same spring.
    static var inlineReturn: Animation { island }

    /// Into the housing, on the same spring; with Reduce Motion on, a short ease.
    static var fold: Animation {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return eased(duration: 0.16)
        }
        return island
    }

    /// The outline swelling under the pointer, and back: slower than the island's spring, with no
    /// bounce, so a pointer that only passes over it barely moves it.
    static var hover: Animation { .spring(response: hoverResponse, dampingFraction: 1).paced }
    static let hoverResponse = 0.42
    static var feedback: Animation { eased(duration: 0.18) }

    /// Starts and stops at rest, with one speed peak and no travel beyond either endpoint.
    private static func eased(duration: Double) -> Animation {
        .easeInOut(duration: duration).paced
    }

    /// A spring that bounces, or with Reduce Motion on, that settles straight where it's going.
    static func spring(
        response: Double, dampingFraction: Double, reduced: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    ) -> Animation {
        .spring(response: response, dampingFraction: reduced ? 1 : dampingFraction).paced
    }
}

/// How the notch moves between its states, the same on screen and in Settings' preview.
extension NotchModel {
    /// The page turn used by gestures, shortcuts and Settings, including Tray's switch.
    func turn(to page: NotchPage, animated: Bool = true) {
        go(to: page == .tray ? .tray : .player, animated: animated)
    }

    /// What the open notch shows, as its place in the row of pages.
    var spot: NotchSpot {
        if page == .tray { return .tray }
        return expanded.map { $0 == .music ? .player : .activity($0) } ?? .player
    }

    /// The open notch's pages, in the order they read: the live activity it was opened to, if any, then
    /// the player, then the tray. The others aren't in the way: they open from the notch or its bubble
    /// (the user, 2026-12-21, of a row with every one: "its like 6 swipes just to change my song"). The
    /// player is only there with something to play, and the tray only while it's on; what shows now is
    /// always there.
    nonisolated static func pageRow(opened: Activity?, player: Bool, tray: Bool, current: NotchSpot) -> [NotchSpot] {
        var row = [opened].compactMap { $0 }.filter { $0 != .music }.map(NotchSpot.activity)
        // Come to by the arrow keys, another one takes its place.
        if case .activity = current { row = [current] }
        if player || current == .player { row.append(.player) }
        if tray || current == .tray { row.append(.tray) }
        if !row.contains(current) { row.insert(current, at: 0) }
        return row
    }

    /// The page a step along the row goes to: onward, toward the tray, or back; nil past either end.
    nonisolated static func spot(after current: NotchSpot, by step: Int, in row: [NotchSpot]) -> NotchSpot? {
        guard let place = row.firstIndex(of: current), row.indices.contains(place + step) else { return nil }
        return row[place + step]
    }

    /// Goes to a page of the open notch: a live activity's own view, the player or the tray. They're
    /// pages of the same open surface, not separate arrivals, so all of them turn on the one motion.
    /// Interrupt a pending activity reveal without taking navigation through the housing.
    func go(to spot: NotchSpot, animated: Bool = true) {
        let page: NotchPage = spot == .tray ? .tray : .player
        let shown: Activity? = if case .activity(let activity) = spot, activity != .music { activity } else { nil }
        guard self.page != page || expanded != shown else { return }
        let reduced = activityReducesMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var transaction = Transaction(animation: animated && !reduced ? ToolMotion.open : nil)
        transaction.disablesAnimations = !animated || reduced
        withTransaction(transaction) {
            // Gone on to the notch's own view, or the player when that's music, it closes straight back.
            if openedFromBubble, (shown ?? (page == .player ? .music : nil)) == activities.first { openedFromBubble = false }
            if state == .open { cancelActivityTransition() }
            expanded = shown
            self.page = page
            toolPresentation = true
            pageStretch = 0
        }
    }

    func peek() {
        state = .peek
    }

    /// Closed → a device or a Focus extended, growing straight out of what the notch shows, as any
    /// live activity opens its own view (the user, 2026-12-14: some "collapse the leading and
    /// trailing parts before expanding", most don't).
    func extend() {
        changeActivityPresentation(animation: NotchMotion.expand, opensDirectly: true) {
            state = .peek
            alertExtended = true
        }
    }

    /// The pointer gone, it settles directly; an extended device or Focus stays so a while longer (see
    /// `NotchController.lingers`).
    func settle() {
        hover(at: nil)
        state = .closed
    }

    /// Extended → closed: a device or a Focus goes straight back to what it showed beside the camera,
    /// as an activity closes to its own.
    func unextend() {
        guard alertExtended else { return }
        changeActivityPresentation(animation: IslandMotion.fold, opensDirectly: true) {
            state = .closed
            alertExtended = false
        }
    }

    /// What the notch shows alone grows straight open out of its compact, as the Mac's island does.
    /// With another activity detached, or over an announcement, everything first folds into the
    /// housing, and only what was chosen grows out of it (see `opensStraight`).
    /// `ending` what's announced ends it in the same fold, rather than closing on it first.
    func open(ending: Bool = false, onCollapse: (() -> Void)? = nil) {
        guard !entering else { return }
        if expanded == nil {
            openTools(ending: ending, onOpen: onCollapse)
            return
        }
        changeActivityPresentation(animation: Self.activityExpansionMotion, opensDirectly: opensStraight, onCollapse: onCollapse) {
            if ending { alert = nil }
            change(\.state, to: .open)
            change(\.pressed, to: false)
            change(\.bubblePressed, to: false)
            change(\.stretch, to: 0)
            change(\.lean, to: 0)
            change(\.pageStretch, to: 0)
            change(\.pop, to: false)
            change(\.hoverPlace, to: nil)
            change(\.bubbleHoverPlace, to: nil)
        }
    }

    /// Opening grows straight out of the compact only when it opens what the notch already shows, and
    /// nothing is detached beside it: its own activity, or the player for music beside the camera.
    /// Beside a detached one, over an announcement or in the middle of a change, it passes through the
    /// housing, but to what's announced itself. Growing over a detached one at once, as the Mac's island
    /// does, the notch jumped out to one side first (the user, 2026-12-23: it "should collapse everything
    /// and expand the selected").
    var opensStraight: Bool {
        guard state != .open, !activityFolded, !collapsed, !drawnIn else { return false }
        if let announced { return expanded == announced }
        guard alert == nil, second == nil else { return false }
        if let expanded { return expanded == activities.first }
        return activities.first == nil || activities.first == .music
    }

    /// Closing goes straight back to the compact only when that shows what was open: its own
    /// activity or the player, opened from the notch, with nothing announced meanwhile.
    var closesStraight: Bool {
        guard state == .open, alert == nil, !activityFolded, !collapsed, !openedFromBubble, !expandedGone else { return false }
        if let expanded { return expanded == activities.first }
        return activities.first == nil || activities.first == .music
    }

    /// Ends a display or test scene with the same fold, regardless of the activity showing.
    func collapseAway() {
        cancelActivityTransition()
        cancelArrival()
        withAnimation(IslandMotion.fold) {
            collapsed = true
            state = .closed
            activity = false
            pop = false
            pressed = false
            stretch = 0
            lean = 0
            pageStretch = 0
            alertExtended = false
            openedFromBubble = false
            bubbleHovered = false
            bubblePressed = false
            bubbleMerged = false
            hoverPlace = nil
            bubbleHoverPlace = nil
            arrival = 0
        }
    }

    func close(intoHousing: Bool = false) {
        if intoHousing {
            // Full screen has one destination: the bare housing, without a pending reopening.
            // Normalize the closed destination inside the same transaction as its geometry.
            let reduced = activityReducesMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            withAnimation(reduced ? nil : IslandMotion.fold) {
                change(\.state, to: .closed)
                collapsed = true
                change(\.hoverPlace, to: nil)
                change(\.bubbleHoverPlace, to: nil)
                change(\.pressed, to: false)
                change(\.stretch, to: 0)
                change(\.lean, to: 0)
                change(\.pageStretch, to: 0)
                change(\.alertExtended, to: false)
                change(\.bubbleHovered, to: false)
                change(\.bubblePressed, to: false)
                cancelActivityTransition()
            }
            return
        }
        if (state == .open && expanded == nil) || (toolPresentation && activityTransitionTask != nil) {
            closeTools()
            return
        }
        changeActivityPresentation(animation: IslandMotion.fold, opensDirectly: closesStraight) {
            change(\.state, to: .closed)
            change(\.stretch, to: 0)
            change(\.lean, to: 0)
            change(\.pageStretch, to: 0)
        }
    }

    /// Pressed, the outline gives back its width and keeps its height; let go, it swells again.
    func press(_ down: Bool) {
        guard pressed != down else { return }
        withAnimation(NotchMotion.hover) { pressed = down }
    }

    func pressBubble(_ down: Bool) {
        guard bubblePressed != down else { return }
        withAnimation(NotchMotion.hover) { bubblePressed = down }
    }
}

extension CGRect {
    /// How far a point is outside the rectangle; 0 inside it.
    func distance(to p: CGPoint) -> CGFloat {
        hypot(max(minX - p.x, 0, p.x - maxX), max(minY - p.y, 0, p.y - maxY))
    }
}

/// The artwork and the waveform exist once each and fly between their places in the closed notch
/// and the open player, as on the iPhone. Those places are marked with these ids.
enum Hero: Hashable {
    case liveArtwork, openArtwork, liveWaveform, openWaveform
}

/// Both preference scopes stay subscribed while the view keeps its animation state.
private struct DisplayLook: DynamicProperty {
    @AppStorage(Preferences.sameLook) private var shared = false
    @AppStorage(Preferences.glassDarkness) private var sharedDarkness = Preferences.firstDarkness
    @AppStorage(Preferences.glassBlur) private var sharedBlur = 0.0
    @AppStorage(Preferences.glassFades) private var sharedFades = false
    @AppStorage(Preferences.musicBackground) private var sharedBackground = MusicBackground.none
    @AppStorage private var ownDarkness: Double
    @AppStorage private var ownBlur: Double
    @AppStorage private var ownFades: Bool
    @AppStorage private var ownBackground: MusicBackground

    init(display: String) {
        _ownDarkness = AppStorage(wrappedValue: Preferences.firstDarkness, Preferences.key(Preferences.glassDarkness, for: display))
        _ownBlur = AppStorage(wrappedValue: 0, Preferences.key(Preferences.glassBlur, for: display))
        _ownFades = AppStorage(wrappedValue: false, Preferences.key(Preferences.glassFades, for: display))
        _ownBackground = AppStorage(wrappedValue: .none, Preferences.key(Preferences.musicBackground, for: display))
    }

    var fades: Bool { shared ? sharedFades : ownFades }
    var darkness: Double { shared ? sharedDarkness : ownDarkness }
    var blur: Double { shared ? sharedBlur : ownBlur }
    var background: MusicBackground { shared ? sharedBackground : ownBackground }
}

struct NotchView: View {
    @ObservedObject var model: NotchModel
    @EnvironmentObject private var nowPlaying: NowPlaying
    @ObservedObject private var accessibility = SystemAccessibility.shared
    // Each display's own look.
    private var look: DisplayLook
    private var chosenDarkness: Double { pictured.look?.darkness ?? look.darkness }
    private var blur: Double { pictured.look?.blur ?? look.blur }
    /// What a picture shows in place of what's set.
    @Environment(\.picturedSettings) private var pictured
    /// Shown instead of the display's own background, for Settings' pictures of each one.
    private let backgroundShown: MusicBackground?
    @State private var lastLitBackground = MusicBackground.tint
    /// How far Gradient glass has come in, from none to all, as the glass turns from the clear glass
    /// into Spotlight's (see `switchGradient`).
    @State private var gradientShown: Double = 0
    /// Spotlight's glass is the notch's glass, or is turning into it.
    @State private var spotlightGlass = false
    /// How far Spotlight's black down to the camera's cutout and over the flares has come in.
    @State private var gradientTop: Double = 0
    /// How far the notch's shade has gone, as Spotlight's glass brings its own black.
    @State private var shadeGone: Double = 0
    /// Settings' pictures on pages not shown hold still.
    @Environment(\.notchPaused) private var paused
    /// Whether there are lyrics at all.
    @AppStorage(Preferences.lyrics) private var lyricsOn = true
    @Environment(\.notchThumbnail) private var thumbnail
    @Environment(\.activityPreview) private var inPicture
    /// The activities are made up: in a picture in Settings, or on the notch itself for the welcome tour.
    private var activityPreview: Bool { inPicture || model.rehearses }
    /// With Reduce Motion on, the player and the tray swap with a fade, without sliding.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Preferences.tray) private var trayOn = true
    /// The tray shown: Glance's own, or the welcome tour's made-up one.
    @Environment(\.tray) private var trayStore
    @Environment(\.drawsHousing) private var drawsHousing
    @Namespace private var hero

    init(model: NotchModel, display: String, background: MusicBackground? = nil) {
        self.model = model
        look = DisplayLook(display: display)
        self.backgroundShown = background
    }

    private var background: MusicBackground { backgroundShown ?? pictured.background ?? look.background }
    private var playerClosingMotion: Animation {
        model.expanded == nil ? ToolMotion.close : IslandMotion.fold
    }

    /// With Reduce Transparency or Increase Contrast on, the notch is opaque whatever its setting.
    private var darkness: Double {
        accessibility.opaque ? 1 : min(max(chosenDarkness, 0), 1)
    }
    /// Spotlight's black-to-glass in place of the darkness and blur, where this macOS has it. An
    /// opaque notch comes first.
    private var fades: Bool {
        (pictured.look?.fades ?? look.fades) && !accessibility.opaque && FadingGlass.glass != nil
    }

    /// Gradient glass turned on or off, the glass itself turns from the clear glass into Spotlight's,
    /// or back, as Appearance's sliders move with it: its edge, its bend, its blur and its black all
    /// at once, as SwiftUI eases one glass into another, while the clear glass's black and blur ease
    /// away, or back. Spotlight's glass brings its black in late, so the black at the top comes
    /// early and goes late: its black down to the camera's cutout comes in over the first part, the
    /// notch's shade goes over the last, and the other way round as it's turned off. Eased with the
    /// rest, the top turned see-through halfway; easing a stand-in into Spotlight's look and swapping
    /// the glasses at the end left a jump there, the clear glass's light rim and the bend at its
    /// bottom edge changing at once (the user, 2026-12-09). As it opens, it's simply there.
    private func switchGradient(from old: Bool, to on: Bool) {
        let value: Double = on ? 1 : 0
        guard old != on else {
            var atOnce = Transaction()
            atOnce.disablesAnimations = true
            withTransaction(atOnce) {
                gradientShown = value
                spotlightGlass = on
                gradientTop = value
                shadeGone = value
            }
            return
        }
        let early = Animation.easeOut(duration: 0.25), late = Animation.easeIn(duration: 0.45)
        withAnimation(on ? early : late) { gradientTop = value }
        withAnimation(on ? late : early) { shadeGone = value }
        withAnimation(.easeInOut(duration: 0.45)) {
            gradientShown = value
            spotlightGlass = on
        }
    }

    var body: some View {
        let m = model.metrics
        let isOpen = model.state == .open && !model.activityFolded
        // Open on an activity's own view, which shows instead of the player or the tray.
        let expandedShown = model.expandedShown
        let tall = isOpen ? model.expanded != nil : model.restingTall
        let shape = NotchShape(corners: model.corners, wingEnds: model.wing > 0 ? 1 : 0, fold: m.fold, housing: model.collapsed ? 0 : model.closedSize.width)
        let onTray = model.page == .tray
        // Open on the player, rather than on the tray.
        let heroOpen = isOpen && !expandedShown
        let playerShown = heroOpen && !onTray
        let trayShown = heroOpen && onTray
        let closed = model.closedSize
        // Hidden closed so no glass rim glints around the hardware notch or its swell; closed, it's
        // black.
        let visible: Double = !model.activityFolded && (model.state == .open || tall) ? 1 : 0
        // The pointer's swell, and the taller arrival after closing: the outline alone, which follows
        // them by itself.
        let outline = FollowsPointer(pointer: model.pointer, swells: model.swells, height: closed.height)
        // With Increase Contrast on, the colors stay, darker (see `contrastDim`).
        let lit = playerShown && nowPlaying.lightArtwork != nil && background != .none
        let tintsGlass = lit && background == .tint
        // The song's colors tint the glass as it's set, black, clear, blurred or Gradient glass, so
        // what's behind the notch shows through them as it would through the glass; with the notch
        // opaque for Accessibility, they're on black.
        let tinted = tintsGlass && !accessibility.opaque
        let gradient = gradientShown
        let lyricsShown = heroOpen && model.showsLyrics
        // Contents follow the shell during a press or drag.
        let swell = isOpen ? 1 : m.height / model.restingHeight

        ZStack(alignment: .top) {
            // One persistent field of color reshapes between the background and the spotlight.
            artworkBackground(m, open: heroOpen && nowPlaying.lightArtwork != nil, onTray: onTray)
            // As wide as the notch is at each step, so what the wings show rides in and out with their
            // ends, as the Dynamic Island's activities do.
            LiveActivityView(restingHeight: closed.height, wing: model.wing, pop: model.pop, swell: swell)
                .atNotchStep(width: m.bodyWidth, height: m.height)
                .islandFade(liveShown)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(nowPlaying.hasMedia ? "\(nowPlaying.title), \(nowPlaying.artist)" : String(localized: "Music"))
                .accessibilityValue(nowPlaying.isPlaying ? String(localized: "Playing") : String(localized: "Paused"))
                .accessibilityHint(String(localized: "Open Player"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default) { model.openNotch() }
                .accessibilityHidden(true, isEnabled: !liveShown)
            // What the Mac announces, and a timer, in the same wings.
            SystemActivityView(
                restingHeight: closed.height, closedWidth: closed.width, wing: model.wing, alert: model.folded ? nil : model.alert,
                clock: model.musicShown || model.folded ? nil : model.notchClock,
                airdrop: model.activities.first == .airdrop && !model.folded ? model.airdrop : nil,
                alarm: model.activities.first == .alarm && !model.folded ? model.alarm : nil,
                ringingAlarm: model.alarm,
                recognition: model.activities.first == .recognition && !model.folded ? model.recognition : nil,
                shortcut: model.activities.first == .shortcut && !model.folded ? model.shortcut : nil,
                call: model.activities.first == .call && !model.folded ? model.call : nil,
                recording: model.folded ? nil : model.activities.first.flatMap(model.recording(of:)),
                control: model.activities.first == .control && !model.folded ? model.control : nil,
                timerName: model.activities.first.map(model.name(of:)) ?? String(localized: "Timer"),
                leadingOnly: model.detached != nil, grown: isOpen && grownFrom != nil, hoveredButton: model.hoveredButton,
                open: { model.openNotch() },
                extended: model.alertExtended,
                notch: CGSize(width: m.bodyWidth, height: m.height)
            )
            .environment(\.pressedAlertButton, model.pressedAlertButton)
            .environment(\.focusedAlertButton, model.focusedAlertButton)
            .environment(\.activityPreview, activityPreview)
            .environment(\.hasCamera, model.hasCamera)
            .atNotchStep(width: m.bodyWidth, height: m.height)
            // Only macOS's own controls take the pointer themselves; the notch presses every other button here.
            .allowsHitTesting(!isOpen && model.alert?.kind.hasMacControl == true)
            // What grew out of it fades on its own, as the Mac's island's does: gone at once as the
            // notch opens, and back out of a blur as it closes. Faded here too, it would fade twice.
            // AirDrop's symbol has nothing opened that grows out of it, so it fades here.
            .islandFade(!isOpen || (grownFrom != nil && model.expanded != .airdrop))
            // The notch at rest, sharp, over what the wings show, as the Dynamic Island keeps its own
            // shape over an activity coming or going: what rides in with the wings' ends as they fold
            // passes under it. Kept at the closed size while open, so closing it never shrinks from the
            // open notch's height over the glass, and back only once the notch has all but closed.
            // Never taller than the camera under what's announced taller than the notch, pulled down too,
            // as its words run just under it. Without a camera, that has the notch to itself, as what's open
            // does: this hid the top of what stands higher there (the user, 2026-12-27, of App Control's
            // name and icons), and stands out from the glass around it.
            let lifts = model.liftsHousing(isOpen: isOpen)
            let rest = isOpen ? model.metrics(for: .closed) : m
            let restHeight = model.restingTall ? closed.height : min(rest.height, model.metrics(for: isOpen ? .closed : model.state, short: true).height)
            NotchShape(corners: model.corners).fill(.black)
                .frame(width: model.closedSize.width + model.corners.radii(forHeight: restHeight).flare * 2, height: restHeight)
                .frame(width: m.totalWidth, height: m.height, alignment: .top)
                .allowsHitTesting(false)
                .animation(lifts ? .easeOut(duration: 0.1) : .easeOut(duration: 0.1).delay(0.2)) { $0.opacity(lifts || !drawsHousing ? 0 : 1) }
            Group {
                expandedTimer(shown: expandedShown)
                expandedCall(shown: expandedShown)
                expandedAirDrop(shown: expandedShown)
                expandedRecording(shown: expandedShown)
                expandedAlarm(shown: expandedShown)
                expandedRecognition(shown: expandedShown)
                expandedShortcut(shown: expandedShown)
                expandedControl(shown: expandedShown)
            }
            // With another detached, the trailing side showed nothing beside the camera.
            .environment(\.trailingGrows, model.second == nil)
            // Their compact poses stay mounted for ordinary growth, but the housing midpoint is
            // empty: none of the next activity may show through the camera's black shape.
            .islandFade(!model.activityFolded)
            // Preview activities are made up; their controls must never act on real sessions.
            .environment(\.activityPreview, activityPreview)
            .environment(\.hasCamera, model.hasCamera)
            .allowsHitTesting(!activityPreview)
            // Laid out at their open sizes so they never reflow; the growing shape reveals them.
            // With the lyrics, the notch widens both ways: the player takes the left, the lyrics the
            // right. They start below the camera, which sits over their left side, and the line
            // being sung sits level with the middle of the notch.
            LyricsView(store: nowPlaying.lyricsStore, isVisible: lyricsShown, middle: model.openSize.height / 2 - lyricsTop)
                .frame(width: model.lyricsWidth, height: model.openSize.height - lyricsTop * 2 + model.closedSize.height)
                .padding(.leading, model.openSize.width)
                .padding(.top, lyricsTop)
                .frame(width: m.totalWidth, height: m.height, alignment: .top)
                // Going to the tray and back, they slide with the player, under the camera, which
                // stays where it is.
                .offset(x: onTray ? -pageShift : 0)
                .mask { awayFromCamera }
                // Shown or hidden with the lyrics button, they fade; with the notch, they come and go
                // as every opened view does.
                .animation(Self.fade(in: model.showsLyrics)) { $0.opacity(model.showsLyrics ? 1 : 0).blur(radius: model.showsLyrics ? 0 : 4) }
                .modifier(IslandReveal(hidden: !heroOpen, closing: playerClosingMotion))
                .allowsHitTesting(lyricsShown)
                .accessibilityElement(children: lyricsShown ? .contain : .ignore)
                .accessibilityHidden(true, isEnabled: !lyricsShown)
            // The player and the tray side by side, as pages are: going to the tray, the player
            // slides off to the left as the tray comes in from the right, and back. The tray stays
            // here turned off, to slide away: not showing, it costs nothing (see `TrayView`).
            NowPlayingView(isVisible: playerShown && !paused, hero: hero)
                .environment(
                    \.playerOnLight,
                    lit && background == .tint && !accessibility.increasesContrast && nowPlaying.lightFlow?.isLight == true
                )
                .frame(width: model.openSize.width, height: model.openSize.height)
                // Room for the lyrics kept on the tray too: with it gone, the player went right with
                // the narrowing notch, toward the tray, as it should slide away from it.
                .padding(.trailing, model.lyrics && model.songPlaying ? model.lyricsWidth : 0)
                .environment(\.notchControls, playerShown)
                .offset(x: onTray ? -pageShift : 0)
                // Sliding to the tray, it fades; opening and closing, it comes and goes as every
                // opened view does, the Dynamic Island's expanded activities' way.
                .modifier(PageFade(hidden: onTray))
                .modifier(IslandReveal(hidden: !heroOpen, closing: playerClosingMotion))
                // The visual fade keeps the page mounted for motion; only its visible controls
                // belong in the hit-test and accessibility trees.
                .allowsHitTesting(playerShown)
                .accessibilityElement(children: playerShown ? .contain : .ignore)
                .accessibilityHidden(true, isEnabled: !playerShown)
            TrayView(
                tray: tray, isVisible: trayShown && !paused, dropping: model.dropping, scroll: model.trayScroll,
                dropTarget: model.dropTarget
            )
            .frame(width: model.trayWidth, height: model.trayHeight)
            .environment(\.notchControls, trayShown)
            .offset(x: onTray ? 0 : pageShift)
            .modifier(PageFade(hidden: !onTray))
            .modifier(IslandReveal(hidden: !heroOpen, closing: playerClosingMotion))
            .allowsHitTesting(trayShown)
            .accessibilityElement(children: trayShown ? .contain : .ignore)
            .accessibilityHidden(true, isEnabled: !trayShown)
            restingPlaces(m, swell: swell)
            // Its corners round as the notch's do, swollen or not.
            HeroArtwork(isOpen: heroOpen, restingSide: LiveActivityView.coverSide(closed.height) * swell)
                .matchedGeometryEffect(id: heroOpen || model.second == .music ? Hero.openArtwork : Hero.liveArtwork, in: hero, isSource: false)
                .offset(x: model.nudge)
                // There open, or in the closed notch while something plays, coming and going as the
                // Dynamic Island's activities do, as everything in the notch does.
                .islandFade(heroOpen || artworkShown && !expandedShown)
                .modifier(PageFade(hidden: heroOpen && onTray))
                .environment(\.notchControls, playerShown)
                .allowsHitTesting(playerShown)
                .accessibilityElement(children: playerShown ? .contain : .ignore)
                .accessibilityHidden(true, isEnabled: !playerShown)
                // Drawn over the pages to fly between them, yet first in the player, as it's seen.
                .accessibilitySortPriority(1)
            HeroWaveform(
                isOpen: heroOpen, lyricsShown: model.showsLyrics, lyricsAvailable: model.songPlaying && lyricsOn,
                toggleLyrics: toggleLyrics
            )
            .matchedGeometryEffect(id: heroOpen ? Hero.openWaveform : Hero.liveWaveform, in: hero, isSource: false)
            // There open, or in the closed notch while something plays, out of the way when a new
            // song's artist takes its place, coming and going as the Dynamic Island's activities do.
            .islandFade(heroOpen || waveformShown && !expandedShown)
            .modifier(PageFade(hidden: heroOpen && onTray))
            .environment(\.notchControls, playerShown)
            .allowsHitTesting(playerShown)
            .accessibilityElement(children: playerShown ? .contain : .ignore)
            .accessibilityHidden(true, isEnabled: !playerShown)
        }
        .environment(\.closedNotch, closed)
        .environment(\.playerLayout, model.layout)
        .environment(\.lyricsControl, LyricsControl(shown: model.showsLyrics, available: model.songPlaying && lyricsOn, toggle: toggleLyrics))
        .environment(\.playerKeys, model.keys)
        .environment(\.lyricsScroll, model.lyricsScroll)
        .environment(\.soundMenuChanged, SoundMenuAction(owner: model))
        // Turned off, any lyrics showing fold away.
        .onChange(of: lyricsOn) {
            if !lyricsOn { withAnimation(ToolMotion.open) { model.lyrics = false } }
        }
        // Turned off while it shows, the tray slides away for the player, as swiping to it does.
        .onChange(of: trayOn) {
            if !trayOn, model.page == .tray { model.turn(to: .player) }
        }
        // Liquid Glass takes a new size at once, while a frame's size otherwise animates only in
        // the picture, so the glass and the notch's black and outline would part as it changes size
        // (opening, a new layout, the lyrics coming or going). Laid out afresh at every step, the
        // whole notch, glass and all, keeps together.
        .modifier(SteppedFrame(width: m.bodyWidth, height: m.height, corners: model.corners, least: model.collapsed ? .zero : model.closedSize))
        .coordinateSpace(.named(Self.bodySpace))
        // Swollen under the pointer, the outline reaches past what's in it, which keeps its frame and
        // its place: only what's drawn behind it and where it's cut off reach out with the outline.
        // Spotlight's glass brings its own black layer, so this one would darken it twice; closed,
        // with no glass, it's what keeps the notch black. Gradient glass switched, it goes late and
        // comes back early, so the top is never lighter on the way (see `switchGradient`); in
        // Settings' pictures, it goes as Spotlight's look comes in.
        .background(alignment: .top) {
            shade.opacity(1 - visible * (thumbnail ? gradient : shadeGone))
                .modifier(outline)
        }
        .environment(\.demoPointer, model.demoPointer)
        .environment(\.demoPressing, model.demoPressing)
        // Stretched sideways, what's in it stretches with it, staying where it is.
        // Pulled down, too, what's in it stretches with it.
        // Less than the notch does, so it gives a little rather than stretching as far.
        .scaleEffect(contentStretch(m), anchor: .top)
        .modifier(ClippedToOutline(shape: shape, outline: outline))
        // The second activity, detached off the notch's trailing end. Behind the notch, so in its
        // end, all of it is hidden there, under what the notch shows.
        .background(alignment: .top) { bubble(m) }
        .background {
            ZStack {
                if thumbnail && fades {
                    // Spotlight's glass from afar: its glass as a veil, under its black layer, which
                    // is opaque down to the bottom of the camera's cutout, as the notch's is, and turns
                    // to glass over the player's height, as `FadeStart` has it.
                    let length = model.openSize.height
                    shape.fill(.white.opacity(FadingGlass.veilWhite * visible))
                    shape.fill(.black.opacity(FadingGlass.veilBlack * visible))
                    shape.fill(LinearGradient(
                        stops: [
                            .init(color: .black.opacity(FadingGlass.topBlack * visible), location: 0),
                            .init(color: .black.opacity(FadingGlass.topBlack * visible), location: model.closedSize.height / length),
                            .init(color: .black.opacity(FadingGlass.bottomBlack * visible), location: 1),
                        ],
                        startPoint: .top, endPoint: UnitPoint(x: 0.5, y: length / max(m.height, 1))))
                } else if thumbnail {
                    // Liquid Glass can't be drawn this small: its rim and refraction stay their full
                    // size and smear. So it's drawn as it looks from afar, a veil with a bright rim.
                    shape.fill(.white.opacity(0.06 * (1 - GlassLook.black(darkness)) * visible))
                    black(in: shape, visible: visible)
                    shape.stroke(.white.opacity(0.3 * (1 - GlassLook.black(darkness)) * visible), lineWidth: 3)
                        .mask { WithoutFlares(flare: m.flare) }
                } else {
                    liveGlass(m, shape: shape, visible: visible, tinted: tinted, gradient: gradient)
                }
                // With the notch opaque, the song's colors are on black, as all of it is.
                shape.fill(.black.opacity(tintsGlass && !tinted ? visible : 0))
                    .animation(Self.fade(in: tintsGlass), value: tintsGlass)
            }
            .modifier(outline)
        }
        // Open, it casts a soft shadow, as the Mac's island's open views do; closed, none.
        .background {
            OpenShadow(shape: shape, height: m.height, restingHeight: closed.height, shown: isOpen, blurs: !thumbnail && !accessibility.opaque)
                .modifier(outline)
        }
        // Pushed up, the open notch shrinks a little as a whole, so nothing in it is cut off.
        .scaleEffect(model.activityFolded ? 1 : 1 + min(model.stretch, 0) * 0.005, anchor: .top)
        // The housing travels through the display edge without changing its shape, and stretches
        // as it lands.
        .modifier(Arriving(vanish: model.vanish, height: model.closedSize.height + 2))
        .modifier(DrawnPlace(width: m.bodyWidth, height: m.height, fold: m.fold, vanish: model.vanish, report: model.drawn))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(ControlFrames.space))
        .onPreferenceChange(ControlFrames.self) { model.controlFrames = $0 }
        .onPreferenceChange(AirDropFrame.self) { model.airDropFrame = $0 }
        .onPreferenceChange(KeepFrame.self) { model.keepFrame = $0 }
        .onPreferenceChange(AlertButtonFrames.self) { model.alertButtons = $0 }
        // A change in Settings eases in rather than snapping.
        .animation(.easeInOut(duration: 0.45), value: darkness)
        .animation(Animation.easeInOut(duration: 0.45).paced, value: fades)
        .onChange(of: fades, initial: true) { old, new in switchGradient(from: old, to: new) }
        .animation(.easeInOut(duration: 0.45), value: blur)
        .environment(\.islandExpansionMotion, model.activityRevealMotion)
        .disabled(model.activityControlsHidden)
        .allowsHitTesting(!model.activityControlsHidden)
        .accessibilityHidden(true, isEnabled: model.activityControlsHidden)
    }

    /// The notch's own Liquid Glass, as set, open or showing an activity.
    @ViewBuilder
    private func liveGlass(_ m: NotchMetrics, shape: NotchShape, visible: Double, tinted: Bool, gradient: Double) -> some View {
        // Clear Liquid Glass under black, as dark as set, blurring what's behind it as
        // much as set; or Spotlight's search field glass, black at the top, turning to
        // glass downward, half black at the bottom. Switched from one to the other, the
        // one glass turns into the other while the clear glass's black and blur ease
        // away, or back (see `switchGradient`). Under the song's colors it's whole as
        // soon as it shows, so the colors come in over glass rather than over nothing.
        let spotlight = spotlightGlass ? FadingGlass.glass : nil
        let top = gradientTop
        GlassShown(shown: visible, whole: spotlight != nil || tinted) {
            Color.clear
                .glassEffect(spotlight ?? .clear, in: shape)
                // Spotlight's glass blurs by itself; the clear glass's blur eases away as it
                // comes in.
                .background(EasedGlassBlur(radius: GlassLook.blur(blur), gradient: gradient))
                .mask { WithoutFlares(flare: m.flare) }
                .mask { shape }
            // Where Spotlight's glass leaves off, the flares and the top edge are black,
            // as the screen's edge is, for as long as the glass shows; with the other
            // looks, their black layer covers them.
            shape.fill(.black.opacity(top))
                .mask { WithoutFlares(flare: m.flare, inverted: true) }
            // Down to the bottom of the camera's cutout it's black, as the cutout is,
            // so the cutout can't be told apart from it: Spotlight's glass turns from
            // black from there down, rather than from the top of the screen.
            FadeStart(top: model.closedSize.height, length: model.openSize.height)
                .opacity(top)
                .mask { shape }
        }
        // The clear glass's black eases away as Spotlight's glass, with its own black, comes in,
        // and back as it goes.
        black(in: shape, visible: visible, gradient: gradient)
    }

    /// The black over the clear glass, as dark as set. A notch set all black shows all of it from the
    /// start: coming in with the glass, it let what's behind the notch through as it grew and shrank.
    private func black(in shape: NotchShape, visible: Double, gradient: Double = 0) -> some View {
        GlassShown(shown: visible, whole: darkness == 1) {
            shape.fill(.black.opacity(GlassLook.black(darkness) * (1 - gradient)))
        }
    }

    /// How much what's in the notch stretches with it, sideways and down: part of the notch's own.
    private func contentStretch(_ m: NotchMetrics) -> CGSize {
        if model.activityFolded { return CGSize(width: 1, height: 1) }
        let give = NotchModel.contentGive
        let down = max(model.stretch, 0)
        let across = model.pageStretch + abs(model.lean) + down * (model.state == .open ? 0.35 : 0.4)
        return CGSize(width: m.bodyWidth / max(m.bodyWidth - give * across, 1), height: m.height / max(m.height - give * down, 1))
    }

    /// The music's wings make way for what's announced, blurring away as the notch folds.
    private var musicAway: Bool { model.alert != nil || model.folded }
    /// In the closed notch: music's wings, its cover, and its waveform unless a new song's artist
    /// takes its place, or another activity is detached, which leaves music the leading side alone.
    private var liveShown: Bool { model.musicShown && !musicAway && model.state != .open }
    private var artworkShown: Bool { model.musicShown && !musicAway }
    private var waveformShown: Bool { model.musicShown && !model.pop && !musicAway && model.detached == nil }

    private func bubble(_ m: NotchMetrics) -> some View {
        // Open, it waits in the notch, to bud off its end again as it closes.
        let activity = model.detached ?? (model.state == .open ? model.second : nil)
        // Swollen and pushed along by the pointer, it alone is drawn again.
        return UnderPointer(pointer: model.pointer) {
            IslandBubble(
                shown: activity != nil && !model.bubbleMerged && !model.activityFolded, clock: activity.flatMap(model.clock(of:)),
                airdrop: activity == .airdrop ? model.airdrop : nil,
                alarm: activity == .alarm ? model.alarm : nil,
                recognition: activity == .recognition ? model.recognition : nil,
                shortcut: activity == .shortcut ? model.shortcut : nil,
                control: activity == .control ? model.control : nil,
                recording: activity.flatMap(model.recording(of:)),
                call: activity == .call ? model.call : nil,
                music: activity == .music, artwork: activity == .music ? nowPlaying.artwork : nil,
                paused: activity == .music && nowPlaying.hasMedia && !nowPlaying.isPlaying,
                name: activity.map(model.name(of:)) ?? String(localized: "Timer"), open: { model.openBubble() },
                restingHeight: model.closedSize.height,
                notchEnd: model.state == .open ? model.closedSize.width / 2 : m.bodyWidth / 2 - m.fold,
                hidden: model.state == .open || model.activityFolded,
                swell: model.bubbleOutline, push: model.bubblePush, toolMotion: model.toolPresentation)
        }
    }

    /// Keep each activity's closed pose mounted, so the notch's own transaction moves it.
    private func grownOrigin(_ activity: NotchModel.Activity) -> CGFloat? {
        !model.openedFromBubble && model.activities.first == activity ? model.restingWidth : nil
    }

    private var grownFrom: CGFloat? { model.expanded.flatMap(grownOrigin) }

    @ViewBuilder private func expandedTimer(shown: Bool) -> some View {
        ForEach([NotchModel.Activity.timer, .stopwatch], id: \.self) { activity in
            if let clock = model.clock(of: activity) {
                let h = model.closedSize.height
                let name = model.name(of: activity)
                let width = model.ahead { ExpandedTimerView.width(for: clock, name: name, restingHeight: h, camera: model.camera, at: $0) }
                let visible = shown && model.expanded == activity
                ExpandedTimerView(
                    shown: clock, name: name, restingHeight: h, camera: model.camera, width: width,
                    revealed: visible, closedWidth: grownOrigin(activity), actions: model.clockActions
                )
                .frame(width: width, height: ExpandedTimerView.height(for: clock, restingHeight: h))
                .environment(\.notchControls, visible && !inPicture)
                .environment(\.hasCamera, model.hasCamera)
                .allowsHitTesting(visible)
                .accessibilityHidden(true, isEnabled: !visible)
                .transition(IslandMotion.fade)
            }
        }
    }

    @ViewBuilder private func expandedCall(shown: Bool) -> some View {
        if let call = model.call {
            let h = model.closedSize.height
            let visible = shown && model.expanded == .call
            ExpandedCallView(
                call: call, restingHeight: h, width: ExpandedCallView.width(for: call, restingHeight: h, closedWidth: model.closedSize.width),
                revealed: visible, closedWidth: grownOrigin(.call), actions: activityPreview ? model.madeUpCallActions : CallActions(),
                microphone: activityPreview ? .madeUp : .shared
            )
            .environment(\.notchControls, visible && !activityPreview)
            .allowsHitTesting(visible)
            .accessibilityHidden(true, isEnabled: !visible)
            .transition(IslandMotion.fade)
        }
    }

    @ViewBuilder private func expandedAirDrop(shown: Bool) -> some View {
        if let transfer = model.airdrop {
            let h = model.closedSize.height
            let visible = shown && model.expanded == .airdrop
            ExpandedAirDropView(
                shown: transfer, restingHeight: h, width: AirDropLayout.width(restingHeight: h, camera: model.camera),
                revealed: visible, closedWidth: grownOrigin(.airdrop)
            )
            .environment(\.notchControls, visible && !activityPreview)
            .allowsHitTesting(visible)
            .accessibilityHidden(true, isEnabled: !visible)
            .transition(IslandMotion.fade)
        }
    }

    @ViewBuilder private func expandedAlarm(shown: Bool) -> some View {
        if let alarm = model.alarm {
            let visible = shown && model.expanded == .alarm
            AlarmActivityView(
                shown: alarm, restingHeight: model.closedSize.height, camera: model.camera, revealed: visible,
                perform: { action, id in
                    guard !activityPreview else { return }
                    AlarmActivity.shared.perform(action, expectedID: id)
                },
                openClock: {
                    guard !activityPreview else { return }
                    AlarmActivity.shared.openClock()
                }
            )
            .environment(\.notchControls, visible && !activityPreview)
            .allowsHitTesting(visible)
            .accessibilityHidden(true, isEnabled: !visible)
            .transition(IslandMotion.fade)
        }
    }

    @ViewBuilder private func expandedShortcut(shown: Bool) -> some View {
        if let shortcut = model.shortcut {
            let visible = shown && model.expanded == .shortcut
            ShortcutRunView(
                shown: shortcut, restingHeight: model.closedSize.height, camera: model.camera, revealed: visible,
                stop: { if !activityPreview { ShortcutActivity.shared.stop(shortcut.run.id) } },
                dismiss: { if !activityPreview { ShortcutActivity.shared.dismiss(shortcut.run.id) } },
                openShortcuts: { if !activityPreview { ShortcutActivity.shared.openShortcuts() } }
            )
            .environment(\.notchControls, visible && !activityPreview)
            .allowsHitTesting(visible)
            .accessibilityHidden(true, isEnabled: !visible)
            .transition(IslandMotion.fade)
        }
    }

    @ViewBuilder private func expandedRecognition(shown: Bool) -> some View {
        if let state = model.recognition {
            let visible = shown && model.expanded == .recognition
            // Handing listening on to the song it found, opened: what it showed fades out as it
            // was, the notch takes the new row's width, and the new row fades in (see
            // `NotchController.show(recognition:identity:)`). Put away, it closes as it was.
            MusicRecognitionActivityView(
                stateOverride: activityPreview || model.recognitionSwapping ? state : nil, held: state, restingHeight: model.closedSize.height,
                camera: model.camera, revealed: visible && !model.recognitionSwapping)
                .environment(\.notchControls, visible && !activityPreview)
                .allowsHitTesting(visible)
                .accessibilityHidden(true, isEnabled: !visible)
                    .transition(IslandMotion.fade)
        }
    }

    @ViewBuilder private func expandedRecording(shown: Bool) -> some View {
        ForEach([NotchModel.Activity.screenRecording, .screenSharing, .voiceMemo], id: \.self) { activity in
            if let recording = model.recording(of: activity) {
                let visible = shown && model.expanded == activity
                ExpandedRecordingView(
                    recording: recording, restingHeight: model.closedSize.height, camera: model.camera, width: model.openWidth(of: recording),
                    revealed: visible, closedWidth: grownOrigin(activity), controlPermissionOverride: model.rehearses ? true : nil,
                    stopAction: model.rehearses ? { model.stopRehearsed(activity) } : nil, openAction: model.rehearses ? {} : nil,
                    turnedTo: model.sharingApp, turn: { model.sharingApp = $0 }
                )
                .environment(\.notchControls, visible && !inPicture)
                .environment(\.hasCamera, model.hasCamera)
                .allowsHitTesting(visible)
                .accessibilityHidden(true, isEnabled: !visible)
                .transition(IslandMotion.fade)
            }
        }
    }

    @ViewBuilder private func expandedControl(shown: Bool) -> some View {
        if let control = model.control {
            let visible = shown && model.expanded == .control
            AppControlRow(
                control: control, turnedTo: model.controlApp, restingHeight: model.closedSize.height, camera: model.camera,
                width: model.openWidth(of: control), revealed: visible, closedWidth: grownOrigin(.control),
                turn: { model.controlApp = $0 }, open: { if !activityPreview { AppControlWatch.shared.open($0) } }
            )
            .environment(\.notchControls, visible && !inPicture)
            .environment(\.hasCamera, model.hasCamera)
            .allowsHitTesting(visible)
            .accessibilityHidden(true, isEnabled: !visible)
            .transition(IslandMotion.fade)
        }
    }

    /// Where the cover and the waveform rest in the closed notch: at its ends, where iOS 27 puts them
    /// (see `LiveActivityView`). Laid out at the size the notch is going to,
    /// rather than at each step of its animation, so closing, they fly straight there, shrinking as
    /// the notch does, inside it all the way and never past the camera, rather than chasing its ends.
    private func restingPlaces(_ m: NotchMetrics, swell: CGFloat) -> some View {
        let h = model.closedSize.height
        let side = LiveActivityView.coverSide(h) * swell
        let waveform = LiveActivityView.waveformSide(h) * swell
        let edge = LiveActivityView.musicPadding(h) * swell
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: side, height: side)
                .matchedGeometryEffect(id: Hero.liveArtwork, in: hero)
                .position(
                    x: m.flare + edge + side / 2, y: m.height / 2)
            Color.clear
                .frame(width: waveform, height: waveform)
                .matchedGeometryEffect(id: Hero.liveWaveform, in: hero)
                .position(x: m.flare + m.bodyWidth - edge - waveform / 2, y: m.height / 2)
        }
        .frame(width: m.totalWidth, height: m.height)
        .allowsHitTesting(false)
    }

    /// The notch's own points, from the top left of its whole shape, flares and all.
    static let bodySpace = "notch body"

    private var tray: Tray { trayStore ?? .shared }
    /// How far a page slides as the other takes its place.
    private var pageShift: CGFloat { reduceMotion ? 0 : 28 }

    /// The lyrics open beside the player, widening the notch with the Dynamic Island's spring, from
    /// the waveform or a lyrics button.
    private func toggleLyrics() {
        withAnimation(ToolMotion.open) { model.lyrics.toggle() }
    }

    /// The lyrics keep the same space below the camera as above the notch's bottom edge.
    private var lyricsTop: CGFloat { model.closedSize.height + LyricsView.gap }

    /// Laid out once at the largest the open notch gets, the player with its lyrics or the tray,
    /// centered, reaching past its sides (the top corners flare out beyond the body) and below it, so
    /// no edge of it ever shows.
    private var lightSize: CGSize {
        CGSize(
            width: max(model.openSize.width + model.lyricsWidth, model.trayWidth) + 160,
            height: max(model.openSize.height, model.trayHeight) + 80)
    }

    /// The open notch's page, as large as the notch is for it: the player, with the lyrics or
    /// without, or the tray.
    private func pageRoom(onTray: Bool) -> CGSize {
        onTray
            ? CGSize(width: model.trayWidth, height: model.trayHeight)
            : CGSize(width: model.openSize.width + (model.showsLyrics ? model.lyricsWidth : 0), height: model.openSize.height)
    }

    /// All of the colors, across the open notch and a little past its corners, as large as it is
    /// for the page: tinting the glass, they're on all of it as it widens for the tray, or they'd end
    /// inside it (the user, 2026-12-13).
    private func lightSpread(onTray: Bool) -> CGSize {
        let room = pageRoom(onTray: onTray)
        return CGSize(width: room.width + 60, height: room.height + 40)
    }

    /// The rendered colors aren't dimmed again for the player's controls: Apple's own black and
    /// white already leave a white cover at about 140 gray, as Apple Music shows it.
    static let colorsDim = 0.0
    /// The colors' brightest, a white cover's: half its brightness under Apple's black, washed with a
    /// tenth of white, through Apple's color table.
    static let colorsBrightest = 0.552
    /// With Increase Contrast on, dimmed further, so the artist's gray reads 4.5 to 1 even on a white
    /// cover's colors, the title far more.
    static let contrastDim = 0.7
    /// How much of the song's colors there is over the glass: the glass shows through the rest, as
    /// it's set, so over black they're all but opaque, and over clear glass what's behind the notch
    /// shows through them, blurred as much as set.
    static let glassTint = 0.6

    /// The song's colors behind the player, and only the player: they grow out of the middle as the
    /// notch opens, and turning to the tray and back, they go and come with the player's own page,
    /// fading with it, rather than shrinking into the middle and growing out again. Tinting the glass,
    /// they stay on all of it, edge to edge, as it reshapes for the tray: slid with the page, and as
    /// wide as the player alone, their end showed inside the glass as it widened (the user,
    /// 2026-12-13). The spotlight, round the cover, slides with the page.
    @ViewBuilder
    private func artworkBackground(_ m: NotchMetrics, open: Bool, onTray: Bool) -> some View {
        let lit = open && background != .none
        let shown = lit && !onTray
        let shape = background == .none ? lastLitBackground : background
        let fills = shape != .spotlight
        let travels = background == .spotlight && !reduceMotion
        let kept = nowPlaying.isPlaying ? 1.0 : PausedLook.kept
        // In place of the glass, the colors are a tint over it, darkened while paused, so the glass
        // still shows through them; the spotlight, a glow fading while paused.
        let opacity = fills ? (accessibility.opaque ? 1 : Self.glassTint) : 0.9 * kept
        let dim = accessibility.increasesContrast ? Self.contrastDim : (fills ? Self.colorsDim : 0)
        LightClock(running: travels && shown && !paused && nowPlaying.isPlaying, shown: lit) { travelled in
            let spot = spotlight(m, travelled: reduceMotion ? 0 : travelled)
            // The spotlight keeps the player's room, so the colors under it don't change as it goes.
            ArtworkLight(dim: fills ? 1 - (1 - dim) * kept : dim, active: shown && !paused, spread: lightSpread(onTray: onTray && fills))
            // Keep the painted plane on the notch while its soft mask moves and shrinks.
            // Moving the plane with the spotlight exposed its rectangular edge mid-morph.
            .frame(width: lightSize.width, height: lightSize.height)
            // The spotlight slides with the player's page, inside the notch's edges and away from the
            // camera, which stay where they are.
            .offset(x: onTray && !fills ? -pageShift : 0)
            .mask {
                lightShape(m, grown: lit, fills: fills, spot: spot, room: pageRoom(onTray: onTray && fills))
                    .animation(reduceMotion ? nil : lightGrowth(lit, fills: fills), value: lit)
            }
            .mask { insideTheEdges(m, spotlight: !fills) }
            .mask { belowTheBlack(lifted: !fills) }
            .mask { awayFromCamera }
        }
        .frame(width: lightSize.width, height: lightSize.height)
        .opacity(lit ? opacity : 0)
        // With the player's page, as `PageFade` fades it, without its blur, which would soften the
        // edges round the camera.
        .animation(Self.fade(in: !onTray)) { $0.opacity(onTray ? 0 : 1) }
        .animation(.easeInOut(duration: 0.5), value: nowPlaying.isPlaying)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .easeInOut(duration: 0.6).paced, value: background)
        // In place of the glass, they come in with what's in the notch, as it opens.
        .animation(reduceMotion ? .easeOut(duration: 0.2) : lit && fills ? Self.fade(in: true) : .easeInOut(duration: 0.5).paced, value: lit)
        .onChange(of: background, initial: true) { _, value in
            if value != .none { lastLitBackground = value }
        }
    }

    /// The background in place of the glass is all there at once, fading in as it opens, rather than
    /// spreading out over glass it was to replace; the spotlight pops. Choosing None shrinks the
    /// same soft field while it fades, preserving the previous mode's position until it has gone.
    private func lightGrowth(_ growing: Bool, fills: Bool) -> Animation? {
        guard growing else { return .easeInOut(duration: 0.5).paced }
        return fills ? nil : NotchMotion.spring(response: 0.6, dampingFraction: 0.72)
    }

    /// One circle: for the background, centered on the notch at the top, from the notch's own
    /// width to large enough to fill everything; for the spotlight, a soft glow at `spot`, from
    /// nothing. The same circle changes size and position as the background mode changes.
    private func lightShape(_ m: NotchMetrics, grown: Bool, fills: Bool, spot: Spotlight.Spot, room: CGSize) -> some View {
        let size = lightSize
        // The background grows out of the middle of the open notch, evenly to both sides, to just
        // past its far corners, so the whole growth is seen.
        let middle = CGPoint(x: size.width / 2, y: room.height / 2)
        let reach = hypot(room.width / 2 + 40, room.height / 2 + 40)
        let diameter = fills ? (grown ? reach * 2 + 80 : 0) : (grown ? spot.diameter : 0)
        return Circle()
            .frame(width: diameter, height: diameter)
            .blur(radius: fills ? 30 : Spotlight.blur(artwork: model.layout.artwork))
            .position(fills ? middle : spot.center)
            .frame(width: size.width, height: size.height)
    }

    /// The spotlight, `travelled` seconds into its journey round the cover (see `Spotlight`).
    private func spotlight(_ m: NotchMetrics, travelled: TimeInterval) -> Spotlight.Spot {
        let size = lightSize
        let artwork = model.layout.artwork
        let cover = CGPoint(
            x: size.width / 2 - m.bodyWidth / 2 + PlayerLayout.padding + artwork / 2,
            y: PlayerLayout.padding + artwork / 2)
        let closed = model.closedSize
        let camera = model.hasCamera ? CGRect(x: size.width / 2 - closed.width / 2, y: 0, width: closed.width, height: closed.height) : nil
        return Spotlight.spot(cover: cover, artwork: artwork, camera: camera, travelled: travelled)
    }

    /// The spotlight fades out softly a few points before the notch's edges, so its rounded
    /// corners never cut the glow off. The background fills right to the edges: its mask is past the
    /// whole field, whatever size the notch is. Sized from the notch, it grew on the colors' fade
    /// while the notch grew on its spring, so its edge showed inside the opening notch (the user,
    /// 2026-12-18: "a harsh line at the end while it expands").
    private func insideTheEdges(_ m: NotchMetrics, spotlight: Bool) -> some View {
        let margin: CGFloat = 8
        let size = spotlight
            ? CGSize(width: m.bodyWidth - margin * 2, height: m.height - margin * 2)
            : CGSize(width: lightSize.width + 80, height: lightSize.height + 80)
        return RoundedRectangle(cornerRadius: spotlight ? PlayerLayout.cornerRadius - margin : PlayerLayout.cornerRadius, style: .continuous)
            .frame(width: size.width, height: size.height)
            .blur(radius: spotlight ? 6 : 0)
            .position(x: lightSize.width / 2, y: spotlight ? m.height / 2 : lightSize.height / 2)
            .frame(width: lightSize.width, height: lightSize.height)
    }

    /// Content fades in once the notch has begun to grow, and out quickly as it shrinks, so it is
    /// never squeezed into the closing shape.
    static func fade(in showing: Bool) -> Animation {
        (showing ? Animation.easeOut(duration: 0.3).delay(0.08) : .easeOut(duration: 0.12)).paced
    }

    /// Everything but the camera housing, on displays that have one: nothing is drawn under it.
    /// Cut exactly to its size, with no soft edge, so nothing shows around it either.
    private var awayFromCamera: some View {
        let closed = model.closedSize
        return ZStack(alignment: .top) {
            Color.black
            if model.hasCamera {
                UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8, style: .continuous)
                    .frame(width: closed.width, height: closed.height)
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
    }

    /// In place of the glass: visible where the black at the top lets the glass show, as if it were
    /// under it. The spotlight shines over the black, so this lifts away.
    private func belowTheBlack(lifted lights: Bool) -> some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(
                    stops: Self.shadeStops(start: model.closedSize.height * Self.shadeTop / model.openSize.height, inverted: true),
                    startPoint: .top, endPoint: .bottom)
                Color.black.opacity(lights ? 1 : 0)
            }
            .frame(height: model.openSize.height)
            Color.black
        }
        .frame(width: lightSize.width, height: lightSize.height, alignment: .top)
    }

    /// Black at the top, fading smoothly all the way down to fully transparent glass at the open
    /// player's bottom edge. Pinned to the top, as a mask, so however tall the notch stands it shows as
    /// much glass as it reaches: a resting notch all black, a short activity a little, a tall one more
    /// (the user, 2026-10-31: "make it like a mask, so only if its tall enough will it show a lot of
    /// glass"). Over each activity's own height, a short one showed as much as the player (2026-12-27:
    /// "if its short it'll only show black").
    private var shade: some View {
        let height = model.openSize.height
        return LinearGradient(
            stops: Self.shadeStops(start: model.closedSize.height * Self.shadeTop / height, inverted: false),
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: height)
    }

    /// How far down the closed notch the shade starts to fade, by its height.
    private static let shadeTop: CGFloat = 0.6

    /// Eased in perceived brightness rather than opacity, and flat at both ends, so the fade has no
    /// visible line where it starts or ends. Inverted, it's clear exactly where the black is, so
    /// what shows through it stands just where the glass does.
    private static func shadeStops(start: CGFloat, inverted: Bool) -> [Gradient.Stop] {
        let fade = (0...48).map { i -> Gradient.Stop in
            let t = CGFloat(i) / 48
            let black = shadeBlack(t)
            return .init(color: .black.opacity(inverted ? 1 - black : black), location: start + (1 - start) * t)
        }
        return [.init(color: .black.opacity(inverted ? 0 : 1), location: 0)] + fade
    }

    /// The shade's black `t` of the way through its fade.
    static func shadeBlack(_ t: CGFloat) -> CGFloat {
        let perceived = t * t * (3 - 2 * t)
        return 1 - pow(perceived, 1.2)
    }

}

/// The `Spotlight` background's path: a soft glow of the cover's colors, behind the cover, going
/// round it and nowhere else. It comes out below and left of the cover's middle and circles it
/// clockwise, up its left side, over its top, down its right and back along its bottom. The camera
/// housing is only a few points from the cover's top right, and cuts whatever reaches it off hard,
/// so as the glow passes that side it shrinks behind the cover, just enough that its soft edge
/// never meets the housing, and grows back as it comes round.
enum Spotlight {
    struct Spot: Equatable {
        var center: CGPoint
        var diameter: CGFloat
    }

    /// One loop round the cover, in seconds.
    static let loop: TimeInterval = 12
    /// How far from the cover's middle the glow goes, out to the middle of each of its edges, so half
    /// of it shows round the cover; and how wide it is at most, both by the cover's side.
    static let reach: CGFloat = 0.5
    static let width: CGFloat = 1.2
    /// Where it comes out: below and left of the cover's middle, a quarter of the way round from
    /// its bottom.
    static let start = 0.75 * Double.pi
    /// Kept between the glow's soft edge and the camera housing, in points.
    static let clearance: CGFloat = 2

    /// How soft its edge is, by the cover's side.
    static func blur(artwork: CGFloat) -> CGFloat { artwork * 0.14 }

    /// How far the soft edge shows past the glow's circle: twice its blur, beyond which it's gone.
    static func fringe(artwork: CGFloat) -> CGFloat { blur(artwork: artwork) * 2 }

    /// A smooth taper at both ends, beginning just before the full glow would touch the
    /// clearance. For x in 0...1, smoothstep(x) <= 9/8*x, so the radius never exceeds room.
    static func diameter(artwork: CGFloat, room: CGFloat) -> CGFloat {
        let full = max(artwork * width, 0)
        guard full > 0 else { return 0 }
        let x = min(max(room / (full / 2 * 1.125), 0), 1)
        return full * x * x * (3 - 2 * x)
    }

    /// The glow `travelled` seconds round the cover whose middle is `cover`, with the camera housing
    /// at `camera`, if there is one.
    static func spot(cover: CGPoint, artwork: CGFloat, camera: CGRect?, travelled: TimeInterval) -> Spot {
        let angle = start + travelled / loop * 2 * .pi
        let center = CGPoint(x: cover.x + artwork * reach * cos(angle), y: cover.y + artwork * reach * sin(angle))
        var diameter = artwork * width
        if let camera {
            let nearest = CGPoint(x: min(max(center.x, camera.minX), camera.maxX), y: min(max(center.y, camera.minY), camera.maxY))
            let room = hypot(center.x - nearest.x, center.y - nearest.y) - fringe(artwork: artwork) - clearance
            diameter = Self.diameter(artwork: artwork, room: room)
        }
        return Spot(center: center, diameter: diameter)
    }
}

/// Seconds that run only while `running`, from nothing each time `shown` comes back: how far the
/// spotlight has travelled, which holds where it is while the music pauses, and starts at the
/// cover again each time it comes out. Thirty times a second, as the colors it shows are drawn: half a
/// point at a time, on an edge blurred by nine.
private struct LightClock<Content: View>: View {
    let running: Bool
    let shown: Bool
    @ViewBuilder let content: (TimeInterval) -> Content
    @State private var banked: TimeInterval = 0
    @State private var since: Date?

    var body: some View {
        Beating(every: 1.0 / BackdropMotion.frameRate, paused: !running) { now in
            content(banked + (since.map { max(now.timeIntervalSince($0), 0) } ?? 0))
        }
        .onChange(of: running, initial: true) { _, running in
            if running {
                since = .now
            } else if let start = since {
                banked += Date.now.timeIntervalSince(start)
                since = nil
            }
        }
        .onChange(of: shown) { _, shown in
            guard shown else { return }
            banked = 0
            since = running ? .now : nil
        }
    }
}

/// How everything on a page comes and goes as the notch opens, closes, or turns to the other page:
/// the player's words and buttons, its cover and its waveform, and the tray, all with one fade and
/// one blur, so nothing lingers or leaves ahead of the rest.
struct PageFade: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        // Every page change uses the same timing, whether a swipe, shortcut or setting.
        content.animation(NotchView.fade(in: !hidden)) {
            $0.opacity(hidden ? 0 : 1).blur(radius: hidden ? 4 : 0)
        }
        .allowsHitTesting(!hidden)
        // Hidden only while hidden: `accessibilityHidden(false)` would bring back everything kept
        // from VoiceOver inside the page, as an outer setting wins.
        .accessibilityHidden(true, isEnabled: hidden)
    }
}

/// Frames of the controls inside the notch, in the notch view's own coordinates.
struct ControlFrames: PreferenceKey {
    static let space = "notch"
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

extension View {
    /// Lets clicks inside this view reach it instead of the notch's own press-and-close handling.
    /// Off while the view is hidden, so clicks there aren't taken from what's showing.
    /// Cut off at `clip`'s edges, a coordinate space it's in, it's a control only where it shows.
    func notchControl(enabled: Bool = true, clip: NamedCoordinateSpace? = nil) -> some View {
        modifier(NotchControl(enabled: enabled, clip: clip))
    }
}

private struct NotchControl: ViewModifier {
    let enabled: Bool
    let clip: NamedCoordinateSpace?
    /// Off for the whole page that isn't showing: the player under the tray, or the tray under it.
    @Environment(\.notchControls) private var pageShown

    func body(content: Content) -> some View {
        content.background(
            GeometryReader { proxy in
                Color.clear.preference(key: ControlFrames.self, value: enabled && pageShown ? frames(proxy) : [])
            })
    }

    private func frames(_ proxy: GeometryProxy) -> [CGRect] {
        let whole = proxy.frame(in: .named(ControlFrames.space))
        guard let clip, let shown = proxy.bounds(of: clip) else { return [whole] }
        let part = CGRect(origin: .zero, size: proxy.size).intersection(shown)
        return part.isEmpty ? [] : [part.offsetBy(dx: whole.minX, dy: whole.minY)]
    }
}

/// An environment action compares by its owner, so unrelated updates do not invalidate the player.
struct SoundMenuAction: Equatable {
    weak var owner: NotchModel?

    @MainActor func callAsFunction(_ shown: Bool) {
        // As the player goes, it says so whether the menu was open or not.
        guard let owner, owner.soundMenuShown != shown else { return }
        owner.soundMenuShown = shown
    }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.owner === rhs.owner }
}

extension EnvironmentValues {
    @Entry var notchControls = true
    @Entry var activityPreview = false
    /// The display has a camera in the middle of the notch, which nothing shows behind.
    @Entry var hasCamera = true
    /// Whether the notch at rest is drawn over what the wings show. Off only in its tests, which look for what it hides.
    @Entry var drawsHousing = true
    @Entry var soundMenuChanged = SoundMenuAction()
    @Entry var tray: Tray? = nil
}

/// The notch silhouette: a rectangle whose top corners flare out into the screen's edge and whose
/// bottom corners are rounded, all four with the same continuous (squircle) curve. Radii come from
/// the rect's height, so they change continuously while the frame animates.
struct NotchShape: Shape {
    var corners: NotchCorners
    /// 1 with wings out beside the camera, whose ends then round as the Dynamic Island's do, half
    /// the height across; 0 at rest.
    var wingEnds: CGFloat = 0
    /// How much of the trailing wing is folded away, back to the camera, with another activity
    /// detached (see `NotchModel.detached`). What's left is laid out as it always is, only cut short.
    var fold: CGFloat = 0
    /// As wide as the camera housing, whose end the trailing one never folds past. Closing beside a
    /// bubble, the notch is still held to the housing's width by its own (see `SteppedFrame`) as the
    /// fold starts for the wing about to come out, and the end cut into the housing and came back out
    /// within three frames (the user, 2026-12-21: "when collapsing they jitter").
    var housing: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(wingEnds, fold) }
        set { (wingEnds, fold) = (newValue.first, newValue.second) }
    }

    private func radii(in rect: CGRect) -> NotchCorners.Radii {
        corners.radii(forHeight: rect.height, wingEnds: wingEnds)
    }

    /// How far the top corners flare out on each side, at this size.
    func flare(in rect: CGRect) -> CGFloat {
        max(0, min(radii(in: rect).flare, rect.width / 4, rect.height / 2))
    }

    /// How far past its radius a corner reaches along its sides, as Apple's continuous corners do:
    /// the bottom ones with room for it, and the flares too, within their square, so they ease into
    /// the top edge and down the side with no point where the bend starts or stops (the user,
    /// 2026-12-17: at 0.1 the start and end of each top corner showed).
    private static let cornerReach: CGFloat = 1.52866
    private static let flareSmoothing: CGFloat = cornerReach - 1

    /// One outline, the same curve at all four corners, so nothing shows where they meet the sides or
    /// each other at any height. A bottom corner gives up reach as the flare above it takes the side.
    func path(in full: CGRect) -> Path {
        let trailing = max((full.width - flare(in: full) * 2 - housing) / 2, 0)
        let fold = housing > 0 ? min(fold, trailing) : fold
        let rect = CGRect(x: full.minX, y: full.minY, width: max(full.width - fold, 0), height: full.height)
        let flare = flare(in: rect)
        let body = rect.insetBy(dx: flare, dy: 0)
        let bottom = max(min(radii(in: rect).bottom, body.width / 2, body.height - flare), 0)
        let reach = min(bottom * Self.cornerReach, body.height - flare, body.width / 2)
        let flareRadius = flare / (1 + Self.flareSmoothing)
        let (right, left, up, down) = (CGVector(dx: 1, dy: 0), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1), CGVector(dx: 0, dy: 1))
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addCorner(at: CGPoint(x: body.maxX, y: rect.minY), from: right, to: down, radius: flareRadius, reach: flare)
        path.addCorner(at: CGPoint(x: body.maxX, y: rect.maxY), from: up, to: left, radius: bottom, reach: reach)
        path.addCorner(at: CGPoint(x: body.minX, y: rect.maxY), from: right, to: up, radius: bottom, reach: reach)
        path.addCorner(at: CGPoint(x: body.minX, y: rect.minY), from: down, to: left, radius: flareRadius, reach: flare)
        path.closeSubpath()
        return path
    }
}

extension Path {
    /// A corner between two straight sides: from `reach` along the side it comes in on, in a line from
    /// where the path is, to `reach` along the side it leaves on. With no more reach than its radius
    /// it's a quarter circle. Past that, the middle of it is still a circle of that radius, and it eases
    /// into each side, its bend fading to nothing there, so the eye finds no join.
    fileprivate mutating func addCorner(at corner: CGPoint, from first: CGVector, to second: CGVector, radius r: CGFloat, reach p: CGFloat) {
        func at(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            CGPoint(x: corner.x + first.dx * along + second.dx * across, y: corner.y + first.dy * along + second.dy * across)
        }
        guard r > 0.01 else { return addLine(to: corner) }
        let smoothing = min(max(p / r - 1, 0), 1)
        let arc = CGFloat.pi / 2 * (1 - smoothing)
        let bend = CGFloat.pi / 4 * smoothing
        // Where the circle starts and ends, as far along each side as its tangent there reaches.
        let tangent = r * tan(bend / 2)
        let (along, drop) = (tangent * cos(bend), tangent * sin(bend))
        let near = sin(arc / 2) * r * 2.squareRoot() + drop
        // Long enough for the curve to arrive at the circle bent exactly as much as the circle is.
        let ease = bend > 0.001 ? 1.5 * tangent * tangent / (r * sin(bend)) : 0
        let handle = 4 / 3 * tan(arc / 4)
        addLine(to: at(p, 0))
        addCurve(to: at(near, drop), control1: at(near + along + ease, 0), control2: at(near + along, 0))
        addCurve(
            to: at(drop, near),
            control1: at(near + (drop - r) * handle, drop + (r - near) * handle),
            control2: at(drop - (near - r) * handle, near - (r - drop) * handle))
        addCurve(to: at(0, p), control1: at(0, near + along), control2: at(0, near + along + ease))
    }
}

/// Lays its content out at a size that changes step by step as it animates, rather than at the new
/// size at once with only its picture moving there.
struct SteppedFrame: ViewModifier, Animatable {
    /// Less its flares, which follow from its height at each step, so its ends move on its spring
    /// alone, whatever the corners are doing.
    var width: CGFloat
    var height: CGFloat
    let corners: NotchCorners
    /// Never smaller than the camera housing, however hard a spring carries it: closing just after it
    /// opened, still moving inward from its bounce, it would otherwise shrink past the housing and
    /// show its edge.
    var least = CGSize.zero

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(width, height) }
        set { (width, height) = (newValue.first, newValue.second) }
    }

    func body(content: Content) -> some View {
        let width = max(width, least.width), height = max(height, least.height)
        content.frame(width: width + corners.radii(forHeight: height).flare * 2, height: height, alignment: .top)
    }
}

/// The outline's swell, laid out afresh at every step as it animates, as the notch's frame is, so
/// the glass behind it swells with it: what's drawn behind the notch's contents reaches past them by
/// it. They keep their own frame, so they stay where they are: only the black follows the pointer
/// (the user, 2026-12-08: "only the black background should follow, the leading and trailing should
/// stay fixed"). Inside a frame that grew with the outline and gave it back on the other side, they
/// were rounded to another point with every step of it, and jittered (2026-12-20).
private struct SteppedOutline: ViewModifier, Animatable {
    var swell: IslandSwell

    var animatableData: IslandSwell.Steps {
        get { swell.steps }
        set { swell = IslandSwell(steps: newValue) }
    }

    func body(content: Content) -> some View {
        content
            .padding(.leading, -max(swell.leading, 0))
            .padding(.trailing, -max(swell.trailing, 0))
            .padding(.bottom, -max(swell.bottom, 0))
    }
}

/// Something behind the notch, reaching out as its outline swells under the pointer. It watches the
/// pointer's own values, so as the pointer moves, this is drawn again and the rest of the notch isn't:
/// it all was, on every move, and lagged behind (2026-12-21).
private struct FollowsPointer: ViewModifier {
    @ObservedObject var pointer: NotchPointer
    var swells: Bool
    var height: CGFloat

    var swell: IslandSwell { pointer.outline(swells: swells, height: height) }

    func body(content: Content) -> some View {
        content.modifier(SteppedOutline(swell: swell))
    }
}

/// The notch cut off at its outline, swollen under the pointer (see `FollowsPointer`).
private struct ClippedToOutline: ViewModifier {
    var shape: NotchShape
    @ObservedObject private var pointer: NotchPointer
    private var outline: FollowsPointer

    init(shape: NotchShape, outline: FollowsPointer) {
        self.shape = shape
        self.outline = outline
        pointer = outline.pointer
    }

    func body(content: Content) -> some View {
        content.modifier(SteppedClip(shape: shape, swell: pointer.outline(swells: outline.swells, height: outline.height)))
    }
}

/// The swell on its own motion, as behind the notch (see `SteppedOutline`), and the shape inside it on the
/// notch's. Animated as one value, the swell that starts as the notch closes took the fold of its
/// trailing end along on its quicker curve: the black there was cut off ahead of the glass, which showed
/// past it as it faded (2026-12-23).
private struct SteppedClip: ViewModifier, Animatable {
    var shape: NotchShape
    var swell: IslandSwell

    var animatableData: IslandSwell.Steps {
        get { swell.steps }
        set { swell = IslandSwell(steps: newValue) }
    }

    func body(content: Content) -> some View {
        content.clipShape(SwollenShape(shape: shape, swell: swell))
    }
}

/// Drawn again as the pointer's values change, without the rest of the notch.
private struct UnderPointer<Content: View>: View {
    @ObservedObject var pointer: NotchPointer
    @ViewBuilder var content: () -> Content

    var body: some View { content() }
}

/// The notch's shape reaching past the frame it's given by the outline's swell, to cut off what's in
/// it, which keeps that frame (see `SteppedOutline`).
private struct SwollenShape: Shape {
    var shape: NotchShape
    let swell: IslandSwell

    var animatableData: NotchShape.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let (leading, trailing) = (max(swell.leading, 0), max(swell.trailing, 0))
        return shape.path(
            in: CGRect(x: rect.minX - leading, y: rect.minY, width: rect.width + leading + trailing, height: rect.height + max(swell.bottom, 0)))
    }
}

/// The shadow an open view casts, as the Mac's island's do: a soft black copy of its shape, lower
/// down, never under the notch itself, which may be glass; as dark as measured under a view as tall
/// as the open player, and less under a shorter one. Closed, there's none.
struct OpenShadow: View {
    let shape: NotchShape
    let height: CGFloat
    let restingHeight: CGFloat
    let shown: Bool
    /// Whether what's behind blurs under it: not in Settings' small pictures, nor while macOS reduces
    /// transparency or increases contrast.
    var blurs = true

    /// Measured under the open player on white: a blurred copy with these, fitting 32% darker just
    /// under its edge, 23% 10 points down and 12% 20 points down.
    static let opacity = 0.42
    static let blur: CGFloat = 16.5
    static let drop: CGFloat = 11.5
    /// How far past the notch any of it reaches.
    static let room = blur * 3 + drop
    /// What's behind only goes a little out of focus under it, right at the notch's edge, easing away
    /// with the shadow (the user, 2026-12-16: "at the edge of the notch when open where theres a
    /// shadow, add also blur", then "real subtle"). macOS does the same where a window's content goes
    /// under its toolbar: 2 points there, read on 27.3, eased in on a cosine; half that here, so the
    /// words by the edge still read. Without the wide blur macOS lays over it, which spreads the
    /// colors around into a haze ("the blur has color, it should be transparent").
    static let softens: CGFloat = 1
    /// What's behind also bends on its way under the edge, as things do through a rim of glass: drawn in toward
    /// the notch, this far at the edge itself, from this far out, on the round curve of Liquid Glass's own rim,
    /// measured on 27.4: barely at first, then more and more. Always toward the notch, so everything out there
    /// shows once and in order. Drawn the other way, whatever moved past the sides doubled and ran backwards there
    /// (the user, 2026-12-25: "it looks weird in action"); wider and stronger, 14 over 20, it pressed whole lines
    /// of text flat ("before was better").
    static let lens = (amount: 10.0 as CGFloat, reach: 12.0 as CGFloat)
    /// How much of `lens.amount` it bends this far from the edge.
    static func lens(at distance: CGFloat) -> CGFloat {
        let left = 1 - min(max(distance / lens.reach, 0), 1)
        return 1 - (1 - left * left).squareRoot()
    }
    /// The open player's height on the Mac's island, and its compact's.
    private static let measuredOpen: CGFloat = 153.1
    private static let measuredClosed: CGFloat = 34.5

    /// How dark, for a view this tall: under the 61 point recording view it measured about half.
    static func opacity(height: CGFloat, restingHeight: CGFloat) -> Double {
        let grown = (height - restingHeight) / max(restingHeight * (measuredOpen - measuredClosed) / measuredClosed, 1)
        return opacity * Double(min(max(grown, 0), 1)).squareRoot()
    }

    var body: some View {
        CastShadow(shape: shape, dark: shown ? Self.opacity(height: height, restingHeight: restingHeight) : 0, blurs: blurs)
            .animation((shown ? Animation.easeOut(duration: 0.2).delay(0.08) : .easeOut(duration: 0.12)).paced, value: shown)
    }
}

/// `OpenShadow` as it's drawn, for the notch and for the welcome tour's cards.
struct CastShadow<Outline: Shape>: View {
    let shape: Outline
    /// Up to `OpenShadow.opacity`.
    let dark: Double
    let blurs: Bool
    /// Away from the top of the screen, with as much of it around its top corners as the drop leaves.
    var stands = false

    var body: some View {
        shape.fill(.black)
            .offset(y: OpenShadow.drop)
            .blur(radius: OpenShadow.blur)
            // Drawn past the notch's frame, where the blur and the drop take it, but not inside it, only a
            // point under its edge: both edges are softened, and a thin line without shadow showed between them.
            .mask {
                Rectangle().padding(-OpenShadow.room)
                    .overlay { shape.fill(.black).blendMode(.destinationOut) }
                    .overlay { shape.stroke(.black, lineWidth: 2) }
                    .compositingGroup()
            }
            .opacity(dark)
            .background {
                if blurs { EasedShadowBlur(shape: shape, amount: dark / OpenShadow.opacity, stands: stands).padding(-OpenShadow.room) }
            }
            .allowsHitTesting(false)
    }
}

/// `ShadowBlur`, how much it blurs and the notch's outline eased frame by frame.
private struct EasedShadowBlur<Outline: Shape>: View, Animatable {
    var shape: Outline
    var amount: Double
    let stands: Bool

    var animatableData: AnimatablePair<Outline.AnimatableData, Double> {
        get { AnimatablePair(shape.animatableData, amount) }
        set { (shape.animatableData, amount) = (newValue.first, newValue.second) }
    }

    var body: some View { ShadowBlur(shape: shape, amount: amount, stands: stands) }
}

/// What's behind the open notch's shadow, bent and blurred, as much as the shadow is dark there: a
/// backdrop like the glass's own (see `GlassBlur`), through a blur that varies over it, `amount` of it
/// from 0 to 1. It reaches `OpenShadow.room` past the notch on every side, and shows nothing under the notch
/// itself.
private struct ShadowBlur<Outline: Shape>: NSViewRepresentable {
    let shape: Outline
    let amount: Double
    let stands: Bool

    func makeNSView(context: Context) -> ShadowBlurView { ShadowBlurView() }

    func updateNSView(_ view: ShadowBlurView, context: Context) {
        // In the notch's own frame, as SwiftUI draws it, then where that is in the larger one it blurs.
        view.set(amount: amount, stands: stands) { shape.path(in: CGRect(origin: .zero, size: $0.size)).offsetBy(dx: $0.minX, dy: $0.minY).cgPath }
    }
}

final class ShadowBlurView: NSView {
    private var shape: ((CGRect) -> CGPath)?
    private var stands = false
    private var amount = 0.0
    private var drawn: CGPath?
    private let outline = CAShapeLayer()
    private static let name = "shadowBlur", bendName = "shadowBend"
    /// Which way and how far it bends where: the bend's filter reads it from this layer.
    private let map = CALayer()
    private var colors: CGColorSpace?
    /// What the map holds where nothing moves, of 255.
    static let still: CGFloat = 128
    /// The picture of how much it blurs where is drawn this small, being soft all over.
    private static let detail: CGFloat = 0.25

    /// Private, so looked up by name; without it, there's only the shadow.
    private let backdrop: CALayer? = {
        guard let type = NSClassFromString("CABackdropLayer") as? CALayer.Type,
            let filterType = NSClassFromString("CAFilter") as? NSObject.Type,
            let blur = filterType.perform(NSSelectorFromString("filterWithType:"), with: "variableBlur")?.takeUnretainedValue() as? NSObject
        else { return nil }
        let backdrop = type.init()
        backdrop.setValue(true, forKey: "windowServerAware")
        blur.setValue(ShadowBlurView.name, forKey: "name")
        blur.setValue(0, forKey: "inputRadius")
        blur.setValue(true, forKey: "inputNormalizeEdges")
        // Bent first, then blurred: the other way round, the bend pressed the blur's own soft fade into a hard
        // line (the user, 2026-12-25). Without the bend's filter, there's only the blur.
        let bend = filterType.perform(NSSelectorFromString("filterWithType:"), with: "displacementMap")?.takeUnretainedValue() as? NSObject
        bend?.setValue(ShadowBlurView.bendName, forKey: "name")
        bend?.setValue(ShadowBlurView.bendName, forKey: "inputSourceSublayerName")
        bend?.setValue(0, forKey: "inputAmount")
        bend?.setValue(NSValue(point: CGPoint(x: ShadowBlurView.still / 255, y: ShadowBlurView.still / 255)), forKey: "inputOffset")
        backdrop.filters = [bend, blur].compactMap { $0 }
        backdrop.isHidden = true
        return backdrop
    }()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let backdrop else { return }
        outline.fillRule = .evenOdd
        // A point on under the notch's edge: both edges are softened, and what's behind showed through
        // between them, unbent, as a thin line (the user, 2026-12-25).
        outline.strokeColor = .black
        outline.lineWidth = 2
        backdrop.mask = outline
        map.name = Self.bendName
        if backdrop.filters?.count == 2 { backdrop.addSublayer(map) }
        layer?.addSublayer(backdrop)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(amount: Double, stands: Bool, shape: @escaping (CGRect) -> CGPath) {
        (self.shape, self.stands, self.amount) = (shape, stands, amount)
        update()
    }

    override func layout() {
        super.layout()
        update()
    }

    /// With no blur, the backdrop goes, so a closed notch costs nothing.
    private func update() {
        guard let backdrop, let shape else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let notch = bounds.insetBy(dx: OpenShadow.room, dy: OpenShadow.room)
        backdrop.isHidden = amount <= 0.01 || notch.width <= 0 || notch.height <= 0
        guard !backdrop.isHidden else { return }
        backdrop.setValue(OpenShadow.softens * amount, forKeyPath: "filters.\(Self.name).inputRadius")
        // The map runs both ways from still, so it holds half of this each way.
        if map.superlayer != nil { backdrop.setValue(OpenShadow.lens.amount * 2 * amount, forKeyPath: "filters.\(Self.bendName).inputAmount") }
        let path = shape(notch)
        // No further than it reaches: a card has far more room to move in than it takes up.
        let reach = path.boundingBoxOfPath.insetBy(dx: -OpenShadow.room, dy: -OpenShadow.room).intersection(bounds)
        // In the display's own colors, or it's converted to them and moves things by other amounts.
        let colors = window?.screen?.colorSpace?.cgColorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard path != drawn || backdrop.frame != reach || colors != self.colors, !reach.isEmpty else { return }
        (drawn, self.colors) = (path, colors)
        backdrop.frame = reach
        outline.frame = backdrop.bounds
        outline.contentsScale = window?.backingScaleFactor ?? 2
        map.frame = backdrop.bounds
        var there = CGAffineTransform(translationX: -reach.minX, y: -reach.minY)
        guard let inside = path.copy(using: &there) else { return }
        let around = CGMutablePath(rect: backdrop.bounds, transform: nil)
        around.addPath(inside)
        outline.path = around
        if let picture = Self.picture(around: inside, in: reach.size, stands: stands) {
            backdrop.setValue(picture, forKeyPath: "filters.\(Self.name).inputMaskImage")
        }
        if map.superlayer != nil { map.contents = Self.bend(around: inside, in: reach.size, stands: stands, colors: colors) }
    }

    /// How much it blurs where, as a picture, white for whole: the shadow itself, whole at the darkest
    /// it gets outside the notch, under its bottom edge, and eased, so neither end of it shows.
    static func picture(around path: CGPath, in size: CGSize, stands: Bool = false) -> CGImage? {
        let width = Int((size.width * detail).rounded(.up)), height = Int((size.height * detail).rounded(.up))
        guard width > 0, height > 0,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Down the page, as the path is.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / size.width, y: -CGFloat(height) / size.height)
        // Only the shadow: what casts it is out of the picture. Its offset and blur are in pixels.
        let aside = size.width * 2
        context.setShadow(
            offset: CGSize(width: aside * CGFloat(width) / size.width, height: -OpenShadow.drop * detail), blur: OpenShadow.blur * 2 * detail,
            color: CGColor(gray: 1, alpha: 1))
        context.translateBy(x: -aside, y: 0)
        // Carried on up past the top of the screen, so the blur keeps its strength up the sides and
        // round the corners there, where the shadow, falling down, thins out (the user, 2026-12-16:
        // "make the blur go around the top corners of the notch too when open").
        let notch = path.boundingBoxOfPath, past = OpenShadow.room * 2
        let above = CGPath(rect: CGRect(x: notch.minX, y: notch.minY - past, width: notch.width, height: past + 1), transform: nil)
        context.addPath(stands ? path : path.union(above))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fillPath()
        guard let data = context.data else { return nil }
        // Half of a wide edge's shadow is past it; the drop moves it on, so it's this dark at the edge.
        let most = 0.5 * (1 + erf(OpenShadow.drop / (OpenShadow.blur * 2.0.squareRoot())))
        let pixels = data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * height)
        for row in 0..<height {
            for column in 0..<width {
                let at = row * context.bytesPerRow + column * 4
                let dark = min(CGFloat(pixels[at + 3]) / (most * 255), 1)
                let eased = UInt8(255 * 0.5 * (1 - cos(.pi * dark)))
                for channel in 0..<4 { pixels[at + channel] = eased }
            }
        }
        return context.makeImage()
    }

    /// How far it bends where, as a picture: red for how far to the right what's shown there comes from, green
    /// for how far down, this view being flipped, straight toward the notch, as far as `OpenShadow.lens` has it.
    static func bend(around path: CGPath, in size: CGSize, stands: Bool = false, colors: CGColorSpace = CGColorSpaceCreateDeviceRGB()) -> CGImage? {
        let width = Int(size.width.rounded(.up)), height = Int(size.height.rounded(.up)), line = width
        let rim = path.boundingBoxOfPath.insetBy(dx: -OpenShadow.lens.reach - 1, dy: -OpenShadow.lens.reach - 1).integral
            .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard width > 2, height > 2, !rim.isEmpty else { return nil }
        var near = [UInt8](repeating: 0, count: line * height)
        // The outline softened: how much of it is left at a pixel says how far it is, and its slope which way.
        let drawn = near.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: line, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            // Only round the notch: the rest is left as it is.
            context.clip(to: rim)
            let aside = size.width * 2
            context.setShadow(offset: CGSize(width: aside, height: 0), blur: soft * 2, color: CGColor(gray: 1, alpha: 1))
            context.translateBy(x: -aside, y: 0)
            // Carried on up past the top of the screen, as the blur is.
            let notch = path.boundingBoxOfPath, past = OpenShadow.lens.reach * 4
            let above = CGPath(rect: CGRect(x: notch.minX, y: notch.minY - past, width: notch.width, height: past + 1), transform: nil)
            context.addPath(stands ? path : path.union(above))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath()
            return true
        }
        guard drawn else { return nil }
        // Each pixel's four bytes at once, still to begin with: red, green, blue, and one that isn't used.
        func pixel(_ right: Float, _ down: Float) -> UInt32 { UInt32(Float(still) + right) | UInt32(Float(still) + down) << 8 | 0xFFFF_0000 }
        var bent = [UInt32](repeating: pixel(0, 0).littleEndian, count: width * height)
        let strength = strength
        near.withUnsafeBufferPointer { near in
            bent.withUnsafeMutableBufferPointer { bent in
                for row in Int(rim.minY)..<Int(rim.maxY) {
                    for column in Int(rim.minX)..<Int(rim.maxX) {
                        let at = row * line + column, shade = near[at]
                        // Well inside the notch, where none of it shows, or past the lens.
                        guard shade > 0, shade < 204, strength[Int(shade)] > 0 else { continue }
                        let left = near[column > 0 ? at - 1 : at], right = near[column < width - 1 ? at + 1 : at]
                        let over = near[row > 0 ? at - line : at], under = near[row < height - 1 ? at + line : at]
                        let x = Float(right) - Float(left), y = Float(under) - Float(over), slope = (x * x + y * y).squareRoot()
                        guard slope > 0 else { continue }
                        let far = strength[Int(shade)] / slope
                        bent[at] = pixel(x * far, y * far).littleEndian
                    }
                }
            }
        }
        return CGDataProvider(data: bent.withUnsafeBytes { Data($0) } as CFData).flatMap {
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colors,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true,
                intent: .defaultIntent)
        }
    }

    /// How soft the outline is made to read how far each pixel is from it: still told apart at the lens's end.
    private static let soft = OpenShadow.lens.reach * 0.4

    /// How far it bends, up to 127, for each of the 256 shades of the softened outline, which is half gone at
    /// the edge itself and more the further out.
    private static let strength: [Float] = (0..<256).map { shade in
        // The distance at which a soft edge is that shade, found by halving.
        var from: CGFloat = 0, to = soft * 4
        for _ in 0..<24 {
            let middle = (from + to) / 2
            if 0.5 * (1 - erf(middle / (soft * 2.0.squareRoot()))) > CGFloat(shade) / 255 { from = middle } else { to = middle }
        }
        return Float(OpenShadow.lens(at: from) * (still - 1))
    }
}

extension View {
    /// As wide as the notch is at each step as it animates, less its flares, so what the wings show
    /// rides in and out with their ends, as the Dynamic Island's activities do.
    fileprivate func atNotchStep(width: CGFloat, height: CGFloat) -> some View {
        modifier(AtNotchStep(width: width, height: height))
    }
}

private struct AtNotchStep: ViewModifier, Animatable {
    var width: CGFloat
    let height: CGFloat

    var animatableData: CGFloat {
        get { width }
        set { width = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(width: width, height: height)
    }
}

/// The notch's glass, showing as much as `shown`, which runs from nothing closed to all of it open.
/// `whole`: all of it whenever any shows, even part way through opening or closing, the black over it
/// fading instead. Glass faded part way isn't drawn at all, so Fade from black's, which has no black
/// over it to hide that, went clear as the notch opened and closed, before it went black.
private struct GlassShown<Content: View>: View, Animatable {
    var shown: Double
    let whole: Bool
    let content: Content

    init(shown: Double, whole: Bool, @ViewBuilder content: () -> Content) {
        self.shown = shown
        self.whole = whole
        self.content = content()
    }

    var animatableData: Double {
        get { shown }
        set { shown = newValue }
    }

    var body: some View {
        content.opacity(whole ? (shown > 0 ? 1 : 0) : shown)
    }
}

/// Black over Spotlight's glass that moves the start of its fade down to `top`, the bottom of the
/// camera's cutout, and has the fade as long for whatever is open, as a mask (see `NotchView.shade`).
/// The glass's own black runs evenly from opaque at its top to half at its bottom, whatever its height,
/// so at `y` of `height` it lets through half of `y / height` of the glass; this keeps back enough
/// of that to let through half of `(y - top) / (length - top)` instead: opaque down to `top`, then the
/// glass's own turn from black, over the rest of `length`, the player's height. What ends above that
/// shows only the start of it.
struct FadeStart: View, Animatable {
    let top: CGFloat
    var length: CGFloat
    private static let steps = 16

    var animatableData: CGFloat {
        get { length }
        set { length = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            LinearGradient(
                stops: height > top + 1
                    ? [.init(color: .black, location: 0)]
                        + (0...Self.steps).map { step in
                            let y = top + (height - top) * CGFloat(step) / CGFloat(Self.steps)
                            return .init(color: .black.opacity(Self.kept(at: y, top: top, height: height, length: length)), location: y / height)
                        }
                    : [.init(color: .black, location: 0), .init(color: .black, location: 1)],
                startPoint: .top, endPoint: .bottom)
        }
    }

    /// How black it is at `y`, from the bottom of the cutout down.
    static func kept(at y: CGFloat, top: CGFloat, height: CGFloat, length: CGFloat) -> CGFloat {
        1 - min(max((y - top) * height / (max(length - top, 1) * y), 0), 1)
    }
}

/// All of the notch but its flared top corners, where it meets the top of the screen. Glass there
/// would light the flares' curved edges, under the black of the notch's top, as a thin bright line;
/// they're the notch's black alone.
struct WithoutFlares: View {
    let flare: CGFloat
    /// Only what's left out instead: the flares and the top edge.
    var inverted = false
    /// The glass's own bright rim along the top edge would show as a line across the top of the
    /// screen; the notch comes out of the edge of the display, with no edge of its own there.
    private static let top: CGFloat = 1.5

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let size = proxy.size, corner = flare + 1, top = Self.top
                if inverted { path.addRect(CGRect(origin: .zero, size: size)) }
                path.move(to: CGPoint(x: corner, y: top))
                path.addLine(to: CGPoint(x: size.width - corner, y: top))
                path.addLine(to: CGPoint(x: size.width - corner, y: max(corner, top)))
                path.addLine(to: CGPoint(x: size.width, y: max(corner, top)))
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: max(corner, top)))
                path.addLine(to: CGPoint(x: corner, y: max(corner, top)))
                path.closeSubpath()
            }
            .fill(style: FillStyle(eoFill: inverted))
        }
    }
}

/// `GlassBlur`, its radius eased from one to the next, frame by frame, rather than jumping: as much
/// as set, easing away as Gradient glass comes in, `gradient` from none to all, as Spotlight's
/// glass, which blurs by itself, takes over.
private struct EasedGlassBlur: View, Animatable {
    var radius: CGFloat
    var gradient: Double
    var animatableData: AnimatablePair<CGFloat, Double> {
        get { AnimatablePair(radius, gradient) }
        set {
            radius = newValue.first
            gradient = newValue.second
        }
    }

    var body: some View {
        GlassBlur(radius: radius * (1 - gradient), glassBlurs: gradient > 0)
    }
}

/// Sets how much the Liquid Glass it sits behind blurs what's behind it. Liquid Glass has no setting
/// for that, and in a window that looks active (as the notch's always does, for real refraction) it
/// shows what's behind it sharp whatever its own blur radius says. So this puts a backdrop of its
/// own just under the glass, as big as it is, that blurs what's behind it: the glass, drawn over it,
/// shows that blurred, edges and refraction and all. Being Glance's own, it stays as it is while
/// SwiftUI builds the glass anew, as it does when the notch opens and closes, and every frame the
/// glass eases into another look: a blur put among the glass's own filters was dropped each time.
struct GlassBlur: NSViewRepresentable {
    var radius: CGFloat
    /// Whether the glass over it keeps a blur of its own, as Spotlight's does.
    var glassBlurs = false

    func makeNSView(context: Context) -> GlassBlurView { GlassBlurView() }

    func updateNSView(_ view: GlassBlurView, context: Context) {
        view.set(radius: radius)
        view.glassBlurs = glassBlurs
        view.unblurGlass()
    }
}

final class GlassBlurView: NSView {
    private(set) var radius: CGFloat = 0
    /// Spotlight's glass blurs by itself, more the further in from its edge: not at all at the edge,
    /// and at half strength 60 points in, with a radius of 5 (`inputBlurDistance0` and `1` of its
    /// `glassBackground` filter, read 2026-12-19). So what's behind it is sharp at the bottom and
    /// blurs toward the top, and it's left as it is.
    var glassBlurs = false

    /// A blur far from the last eases there.
    func set(radius: CGFloat) {
        guard radius != self.radius else { return }
        let old = self.radius
        self.radius = radius
        apply(from: old)
    }

    /// What's behind, blurred: Core Animation's backdrop, drawing what's under it in the window and
    /// behind the window, through a Gaussian blur. Private, so looked up by name; without it, no blur.
    private let backdrop: CALayer? = {
        guard let type = NSClassFromString("CABackdropLayer") as? CALayer.Type,
            let filterType = NSClassFromString("CAFilter") as? NSObject.Type,
            let blur = filterType.perform(NSSelectorFromString("filterWithType:"), with: "gaussianBlur")?.takeUnretainedValue() as? NSObject
        else { return nil }
        let backdrop = type.init()
        backdrop.setValue(true, forKey: "windowServerAware")
        blur.setValue(GlassBlurView.name, forKey: "name")
        blur.setValue(0, forKey: "inputRadius")
        // Blurred right to the glass's edges, with nothing faded in from outside them.
        blur.setValue(true, forKey: "inputNormalizeEdges")
        backdrop.filters = [blur]
        backdrop.isHidden = true
        return backdrop
    }()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        if let backdrop { layer?.addSublayer(backdrop) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop?.frame = bounds
        CATransaction.commit()
        unblurGlass()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        unblurGlass()
        // The glass is put in place just after this view.
        DispatchQueue.main.async { [weak self] in self?.unblurGlass() }
    }

    /// The glass's own layers, found last time. Finding them means walking every layer in the
    /// window, too slow to do each time the notch moves or redraws, so they're kept, and looked
    /// for again only once one has gone (SwiftUI made the glass anew).
    private let glass = NSHashTable<CALayer>.weakObjects()

    /// The glass's own blur, which it uses in a window that doesn't look active, as Settings' does
    /// with another app in front: none, so the blur here is all there is either way. Spotlight's
    /// keeps its own.
    func unblurGlass() {
        guard !glassBlurs, var root = layer, bounds.width > 0 else { return }
        // The window's top layer, whichever views it's made of.
        while let parent = root.superlayer { root = parent }
        let kept = glass.allObjects
        if kept.isEmpty || kept.contains(where: { Self.top(of: $0) !== root }) {
            glass.removeAllObjects()
            find(in: root)
        }
        let keyPath = "filters.glassBackground.inputBlurRadius"
        for layer in glass.allObjects where (layer.value(forKeyPath: keyPath) as? CGFloat) != 0 {
            layer.setValue(0, forKeyPath: keyPath)
        }
    }

    private func find(in root: CALayer) {
        guard let mine = layer else { return }
        let area = root.convert(mine.bounds, from: mine).insetBy(dx: -2, dy: -2)
        func visit(_ layer: CALayer) {
            if NSStringFromClass(type(of: layer)) == "CABackdropLayer",
                layer.filters?.contains(where: { ($0 as? NSObject)?.value(forKey: "type") as? String == "glassBackground" }) == true
            {
                let frame = root.convert(layer.bounds, from: layer)
                if area.contains(CGPoint(x: frame.midX, y: frame.midY)) { glass.add(layer) }
                return
            }
            layer.sublayers?.forEach(visit)
        }
        visit(root)
    }

    private static func top(of layer: CALayer) -> CALayer {
        var top = layer
        while let parent = top.superlayer { top = parent }
        return top
    }

    private static let name = "notchBlur"
    private static let easing: CFTimeInterval = 0.15

    /// A big change made at once, as going to the tray and back, eases over quickly, most of it at
    /// the start, so the blur is there as the page arrives; a slider's small steps, and every step of
    /// one SwiftUI eases, follow at once. With no blur, the backdrop goes, once eased away.
    private func apply(from old: CGFloat) {
        guard let backdrop else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if radius > 0.01 { backdrop.isHidden = false }
        backdrop.setValue(radius, forKeyPath: "filters.\(Self.name).inputRadius")
        // A half-size copy is blurry even with no blur; it only saves work once it's blurred anyway.
        backdrop.setValue(radius < 8 ? 1 : 0.5, forKey: "scale")
        CATransaction.commit()
        let eases = abs(radius - old) > 2 && window != nil
        if eases {
            let animation = CABasicAnimation(keyPath: "filters.\(Self.name).inputRadius")
            animation.fromValue = old
            animation.toValue = radius
            animation.duration = Self.easing
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            backdrop.add(animation, forKey: Self.name)
        }
        guard radius <= 0.01 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (eases ? Self.easing + 0.05 : 0)) { [weak self] in
            guard let self, self.radius <= 0.01 else { return }
            backdrop.isHidden = true
        }
    }
}
