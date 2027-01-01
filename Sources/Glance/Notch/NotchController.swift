//
//  NotchController.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import Carbon.HIToolbox
import Combine
import Quartz
import SwiftUI
import os

private enum Layout {
    static let virtualNotchWidth: CGFloat = 185
    /// Room around the open notch for its glass edge and rubber-band stretch.
    static let windowPadding = CGSize(width: 90, height: 90)
    /// How far the window reaches past the top of the screen, with nothing drawn there: a window
    /// that ends right at the top edge misses a click with the pointer pushed against it.
    static let pastTop: CGFloat = 2
}

/// How the notch opens, read fresh each time so changes in Settings apply at once.
struct Opening {
    let onHover: Bool
    let onClick: Bool
    /// How long the pointer rests on the notch before it opens.
    let hoverDelay: Double
    /// How long a click must be held to open it; zero opens on a plain click.
    let clickDelay: Double
    let haptics: Bool

    static var current: Opening {
        let defaults = UserDefaults.standard
        let trigger = OpenTrigger(rawValue: defaults.string(forKey: Preferences.openTrigger) ?? "") ?? .click
        return Opening(
            onHover: trigger != .click, onClick: trigger != .hover,
            hoverDelay: defaults.double(forKey: Preferences.hoverDelay),
            clickDelay: defaults.double(forKey: Preferences.clickDelay),
            haptics: defaults.bool(forKey: Preferences.haptics))
    }

    /// A tap on the trackpad, if haptic feedback is on. Alignment, as Apple means it, for something
    /// dragged or swiped into its place; generic for anything else.
    static func tap(_ pattern: NSHapticFeedbackManager.FeedbackPattern = .generic) {
        guard current.haptics else { return }
        perform(pattern)
    }

    /// A discrete opening beat, separate from pressure-level and gesture feedback.
    static func openingTap() {
        guard current.haptics else { return }
        perform(.generic)
    }

    /// Whether the mouse's button is held, or what a test says of it, whoever's at the Mac.
    nonisolated(unsafe) static var buttonHeld: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }

    /// Where a tap goes: the trackpad, or a test's count.
    nonisolated(unsafe) static var perform: (NSHapticFeedbackManager.FeedbackPattern) -> Void = {
        NSHapticFeedbackManager.defaultPerformer.perform($0, performanceTime: .now)
    }
}

/// One notch on one display: owns its window and decides when to peek, open and close.
@MainActor
final class NotchController {
    /// Each click on the closed notch and what came of it, so one that opens nothing can be traced.
    nonisolated static let clicks = Logger(subsystem: "dev.vibe.Glance", category: "clicks")

    private let screen: NSScreen
    let displayConfiguration: String

    static func configuration(on screen: NSScreen) -> String {
        let resting = resting(on: screen)
        return "\(screen.notchID) \(screen.frame) \(resting.size) \(resting.centerX) \(resting.camera)"
    }
    let model: NotchModel
    private let nowPlaying: NowPlaying
    /// The welcome tour's own (see `NotchManager.tour`): it shows only the tour's song, whatever else is going
    /// on, and stays open until it's swiped closed or the tour closes it.
    let touring: Bool
    /// For the tour's lesson on closing it: a click anywhere but on the tour's card closes it then, as it will
    /// after the tour.
    var closesOnClick = false
    /// What a lesson teaches with fingers. The pointer is mostly on the tour's card then, which was just clicked, or
    /// anywhere: over all of the display, those fingers are the notch's (the user, 2026-12-26: "make it work
    /// regardless").
    enum LessonSwipe { case songs, close, pages }
    var lessonSwipe: LessonSwipe? {
        didSet {
            guard lessonSwipe != oldValue else { return }
            awaySwipe = nil
            if !tornDown { NotchSwipes.shared.set(swipeZone, for: self) }
        }
    }
    /// The swipe under way off the notch: how far it has come, and, once that says, whether it's the lesson's.
    private var awaySwipe: (gone: CGPoint, counts: Bool?)?
    private let panel: NotchPanel
    private let eventView = NotchEventView()
    private var tornDown = false
    /// On a display that takes a finger, where the finger finds the closed notch: the notch's own
    /// window lets everything through until the pointer comes onto it, and a finger brings no
    /// pointer. As big as the closed notch, its wings and its bubbles, and just under its window,
    /// which takes over whenever the pointer is on it.
    private let touchTarget: NotchPanel?
    private let touchView = NotchEventView()
    private var touchWatch: AnyCancellable?
    private var activationWatch: AnyCancellable?
    let centerX: CGFloat
    private let topY: CGFloat

    private var openTask: Task<Void, Never>?
    /// The pointer's intended target when a hover or hold began, before any temporary housing fold.
    private var openingZone: CGRect?
    /// A narrower destination must not interpret the page-changing pointer as a departure.
    private var pageTurnZone: CGRect?
    private var closeTask: Task<Void, Never>?
    /// An extended announcement, left by the pointer, on its way back beside the camera.
    private var lingerTask: Task<Void, Never>?
    private var pollTimer: Timer?
    /// After an explicit close, stay shut until the pointer leaves the notch.
    private var holdUntilExit = false
    private var pull: CGFloat = 0
    /// How far the fingers have gone across, which stretches the notch sideways whichever way the
    /// swipe goes.
    private var across: CGFloat = 0
    private var pullFired = false
    /// The button held on the notch itself: where it was when last told, and once it's gone far
    /// enough to be a drag rather than a click, how fast it's going across.
    private var dragFrom: CGPoint?
    private var dragging = false
    private var dragSpeed: CGFloat = 0
    private var dragTold = Date.distantPast
    /// Music's wings were swiped away, until the next song or until it plays again.
    private var musicDismissed = false
    private var hiddenWatch: AnyCancellable?
    private var playingWatch: AnyCancellable?
    private var activityTask: Task<Void, Never>?
    /// The app the music came from, and whether it has quit: the closed player folds at once then,
    /// rather than after a pause's moment (see `showActivity`).
    private var musicSource: String?
    private var musicSourceQuit = false
    private var sourceWatch: AnyCancellable?
    private var quitWatch: NSObjectProtocol?
    private var entryTask: Task<Void, Never>?
    private var titleWatch: AnyCancellable?
    private var settingsWatch: AnyCancellable?
    private var songWatch: AnyCancellable?
    private var popTask: Task<Void, Never>?
    /// Closed to show something else, as the volume: where it was, to open back to once that's over.
    /// Kept until it's open again, so another press on the way there doesn't lose it.
    private var reopening: Place?

    /// The open notch as it was when it gave way: what it showed, and what kept it open.
    private struct Place {
        let page: NotchPage
        let expanded: NotchModel.Activity?
        let fromBubble: Bool
        let byHover: Bool
        var holds: Set<Hold>
    }

    /// What the Mac announces, and the timer, followed into the closed notch.
    private var alertWatch: AnyCancellable?
    private var levelWatch: AnyCancellable?
    private var timerWatch: AnyCancellable?
    private var clockNameWatch: AnyCancellable?
    private var callWatch: AnyCancellable?
    private var callMinutes: AnyCancellable?
    private var recordingWatch: AnyCancellable?
    private var savedRecordingWatch: AnyCancellable?
    private var sharingWatch: AnyCancellable?
    private var sharingShownWatch: AnyCancellable?
    private var controlWatch: AnyCancellable?
    private var recordingRefit: Task<Void, Never>?
    /// The app's titles in the menu bar, which keep clear of the closed notch, and the model followed for it, once a
    /// turn of the run loop.
    private var menuTitles: MenuTitles?
    private var reachWatch: AnyCancellable?
    private var reachChanged = false
    private var airDropWatch: AnyCancellable?
    private var alarmWatch: AnyCancellable?
    private var recognitionWatch: AnyCancellable?
    private var recognitionSwap: Task<Void, Never>?
    private var shortcutWatch: AnyCancellable?
    /// Songs reported in the first moments are what was already playing, not new ones.
    private let createdAt = Date.now
    /// Which way a swipe goes: a drag's or a finger's on the display by its first movement, two fingers' on the trackpad by `slide`.
    private var scrollAxis: Axis?
    private var slide = SwipeAxis()
    /// The scroll going on began over the lyrics, so it goes through them, momentum and all.
    private var scrollingLyrics = false
    private var swipe: CGFloat = 0
    /// Whether the current click began on a closed notch, so letting go opens rather than closes it.
    private var pressBeganClosed = false
    /// Fits the timer's wings to its seconds as its last minute starts.
    private var timerWingTask: Task<Void, Never>?
    /// A new layout chosen while the notch is closed, taken once things have settled.
    private var relayoutTask: Task<Void, Never>?
    /// Pressed on one of a done timer's buttons, which acts rather than opening the notch.
    private var alertPress = AlertPress()
    /// What keeps the open notch open with the pointer off it.
    enum Hold: CaseIterable {
        /// A menu opened from inside it, like the sound output's, is up: the pointer is on the menu,
        /// outside the notch, but the notch stays open under it until it's gone.
        case menu
        /// The native Sound menu belonging to this notch.
        case sound
        /// Opened from the keyboard: it stays open with the pointer elsewhere, until the shortcut
        /// comes again, a click lands outside it, or the pointer visits it and leaves.
        case keyboard
        /// Opened on a display that takes a finger, with the pointer elsewhere: a finger, which
        /// brings no pointer, opened it. It stays open until a tap lands outside it, another app
        /// comes to the front, it's swiped up, or the pointer visits it and leaves.
        case touch
        /// Something for the tray was dragged near it and rested there: it's open on the tray to
        /// take it, until the drag goes away or ends.
        case drag
        /// It opened by itself, for what needs the user, as AirDrop asking to share or no song found:
        /// it stays open until that's done, or the pointer visits it and leaves.
        case presented
        /// Opened with a click, as the Mac's island is: it stays open with the pointer away, until a
        /// click lands outside it, it's swiped up, or the shortcut or Escape closes it. A live
        /// activity's own view closes by itself all the same (see `closesAfter`).
        case clicked
        /// Siri, asked from one of its menus, is looking at it: it stays open while Siri's panel is
        /// up, and a click on that panel isn't outside it (see `SiriPanel`).
        case siri
        /// The welcome tour's lesson is going on in it: neither the pointer leaving nor a click
        /// anywhere else closes it.
        case tour
    }

    private var holds: Set<Hold> = []
    /// Opened, or an announcement extended, by the pointer resting on it: it goes as the pointer does
    /// (see `closesAfter`).
    private var openedByHover = false
    /// When one of the notch's menus last closed, for Siri asked from it (see `SiriPanel`).
    private var menuEnded = Date.distantPast
    /// While Siri looks at the notch: Siri's panel watched, and other apps coming to the front.
    private var siriWatch: Timer?
    private var siriFronts: AnyCancellable?
    /// Siri's panel has been seen since it was asked.
    private var siriSeen = false
    /// Something was chosen in the menu open from the notch, rather than the menu closing with
    /// nothing chosen, as a question typed in its Ask Siri field closes it.
    private var menuChose = false
    /// Escape, heard while the notch stays open from a click without taking the keyboard: only
    /// that key is looked at, and only until it closes. It needs Accessibility.
    private var escapeWatch: Any?
    /// Opened from the keyboard, it takes the keyboard too, as Spotlight's window does, until it
    /// closes or the keyboard goes elsewhere: Escape, the arrows, Space, Return, a few ⌘ keys and
    /// typing a name work it (see `typed`). Keys come through a watch on Glance's own, ahead of its
    /// menus.
    private var hasKeys = false
    private var keyWatch: Any?
    private var keyLoss: AnyCancellable?
    /// What's been typed of a name in the tray, and when last (see `choose(typing:)`).
    private var typedName = ""
    private var typedAt = Date.distantPast
    /// Something dragged for the tray has come near the notch: a moment's wait, then it opens.
    private var dropDwell: Task<Void, Never>?
    private var menuWatches: [AnyCancellable] = []
    private var pasteWatch: AnyCancellable?
    private var trayWatch: AnyCancellable?
    private var trayNamesWatch: AnyCancellable?
    private var trayTouch: AnyCancellable?
    /// A sideways swipe on the tray was let go and the row glides on.
    private var trayGliding = false
    private var glideCheck: Task<Void, Never>?
    /// When a wheel with Shift held brought the tray's row to its end toward the player.
    private var trayEdgeSince: Date?

    /// A full-screen app covers this display and the user chose to hide the notch then. On the
    /// camera, it folds back to the housing, with nothing beside it, and opens from there as usual.
    /// With no camera to fold into, it's like the menu bar there: out of sight until the pointer
    /// reaches the top edge, sliding down with it, and away again once the pointer leaves it and
    /// the menu bar.
    var fullScreen = false {
        didSet {
            guard fullScreen != oldValue else { return }
            if model.hasCamera {
                keepToCamera()
            } else if locked {
                // Kept at rest over the lock screen, whatever goes on under it.
            } else if fullScreen {
                // At once, as the menu bar goes with the app growing to fill the screen: a slide
                // up showed the notch over the app as it came into view (the user, 2026-12-05).
                tuck(atOnce: true)
            } else {
                untuck()
            }
            keepTitlesClear()
        }
    }

    /// The screen is locked (see `ScreenLock`). The notch folds into the camera housing with its
    /// usual close, as for a full-screen app, and waits there above the lock screen (see
    /// `NotchSpace.aboveLockScreen`), so nothing it shows is on the lock screen, and no hit area is
    /// left beside the camera with nothing drawn there (the user, 2026-12-10). The pointer still
    /// shrinks into the housing and swells it as it does unlocked, and a press still gives the swell
    /// back, but nothing opens: not a click, the pointer resting, a shortcut or an activity; nor its
    /// menu, swipes or buttons. Unlocked, it comes back as it was. With no camera, it folds the same
    /// way to the notch it rests as, and stays there in sight (the user, 2026-12-17: it went up out
    /// of sight, fading as it went). Only the volume and the brightness come out of it while locked,
    /// as their keys change them over the lock screen (see `show(_:)`).
    var locked = false {
        didSet {
            guard locked != oldValue else { return }
            model.locked = locked
            if model.hasCamera {
                keepToCamera()
            } else if locked {
                untuck()
                keepToCamera()
            } else if fullScreen {
                // Back to the full-screen app, out of sight at once, as it would be.
                tuck(atOnce: true)
                model.collapsed = false
            } else {
                keepToCamera()
            }
        }
    }

    /// When the last move of the pointer followed was made (see `pointerMoved`).
    private var followedMove: TimeInterval?
    /// Where the pointer last was, and where it was as a level came: it holds the level once it's moved from there.
    private var followed: CGPoint?
    private var levelRest = CGPoint.zero
    private var onLevel = false

    /// Where the pointer came to rest, with two activities showing (see `openOnRest`).
    private var restPoint: CGPoint?
    /// How long it stays there before either opens, on top of the hover delay; and how far it can
    /// drift and still be at rest.
    private static let restTime = 0.25
    private static let restTremble: CGFloat = 3

    /// Slid up out of sight, while full screen.
    private var tucked = false
    /// The pointer shrinking into the closed notch as it touches it (see `PointerShrink`).
    private lazy var pointerShrink = PointerShrink { [weak self] in self?.pointerShapes ?? [] }
    /// With no camera, full screen hides the notch at once, so it can come while macOS is still
    /// sliding to the app, unseen, rather than once the app is in view (see `fullScreen`).
    var hidesAtOnceInFullScreen: Bool { !model.hasCamera }
    private var revealTask: Task<Void, Never>?
    /// Where the panel sits when shown.
    private let restingOrigin: CGPoint

    var screenFrame: CGRect { screen.frame }
    var screenID: String { screen.notchID }
    /// Nothing that comes would be seen in it.
    var hidden: Bool { fullScreen || locked }
    var hidesInFullScreen: Bool { Preferences.hidesInFullScreen(screen.notchID, builtIn: screen.isBuiltIn) }

    /// The notch at rest on a display: the camera housing's own size where there is one; otherwise a
    /// notch as tall as the menu bar.
    struct Resting {
        let size: CGSize
        let centerX: CGFloat
        let camera: Bool
        /// The menu bar's height on that display.
        let menuBar: CGFloat
    }

    static func resting(on screen: NSScreen) -> Resting {
        let frame = screen.frame
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            let size = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
            return Resting(size: size, centerX: left.maxX + size.width / 2, camera: true, menuBar: size.height)
        }
        let menuBar = frame.maxY - screen.visibleFrame.maxY
        let barHeight = (20...44).contains(menuBar) ? menuBar : 24
        return Resting(
            size: CGSize(width: Layout.virtualNotchWidth, height: barHeight), centerX: frame.midX, camera: false, menuBar: barHeight)
    }

    /// Returns nil for an external display unless `onExternal` is set; the Mac's own always has one.
    init?(screen: NSScreen, onExternal: Bool, nowPlaying: NowPlaying, touring: Bool = false) {
        let frame = screen.frame
        let resting = Self.resting(on: screen)
        guard screen.isBuiltIn || onExternal else { return nil }
        let closedSize = resting.size
        centerX = resting.centerX
        self.screen = screen
        displayConfiguration = Self.configuration(on: screen)
        self.nowPlaying = nowPlaying
        self.touring = touring
        topY = frame.maxY
        // Open, the player fills the notch; its artwork sits up beside the camera.
        model = NotchModel(closedSize: closedSize, layout: PlayerLayout.current, hasCamera: resting.camera)
        // What was going on before keeps its order, first come, first served, as Glance opens again.
        model.keepsOrder = ActivityBench.scene == nil

        // Room for the largest layout with the lyrics open, and for the tray at its widest, so
        // switching layouts or the tray growing never resizes it.
        model.trayMaxWidth = Self.widestTray(on: screen)
        let largest = PlayerLayout.allCases.map { $0.size(closed: closedSize) }
        let size = CGSize(
            width: max(largest.map(\.width).max()! + model.lyricsWidth, Self.widestTray(on: screen)) + Layout.windowPadding.width * 2,
            height: largest.map(\.height).max()! + Layout.windowPadding.height)
        panel = NotchPanel(
            frame: CGRect(
                x: centerX - size.width / 2, y: topY - size.height,
                width: size.width, height: size.height + Layout.pastTop))
        restingOrigin = panel.frame.origin
        if screen.takesTouch {
            let target = NotchPanel(frame: .zero)
            target.isTouchTarget = true
            target.ignoresMouseEvents = false
            target.contentView = touchView
            touchTarget = target
        } else {
            touchTarget = nil
        }

        let host = NotchHostingView(
            rootView: NotchView(model: model, display: screen.notchID).environmentObject(nowPlaying).environment(\.notchOnScreen, true))
        host.sizingOptions = []
        eventView.frame = CGRect(origin: .zero, size: panel.frame.size)
        // The notch is drawn from the top of the screen; the window's strip above it is empty.
        host.frame = CGRect(x: 0, y: Layout.pastTop, width: size.width, height: size.height)
        host.autoresizingMask = [.width, .height]
        eventView.addSubview(host)
        panel.contentView = eventView

        // The mouse, the trackpad and a finger, on the notch's window, and on its touch target.
        // Scrolls are taken at the windows, momentum and all (see `NotchPanel.onScroll`).
        for window in [panel, touchTarget].compactMap({ $0 }) {
            window.onScroll = { [weak self] event in self?.scrolled(event) }
        }
        for view in [eventView, touchView] {
            view.onMouseDown = { [weak self] p in self?.press(at: p) }
            view.onMouseDragged = { [weak self] p in self?.dragged(to: p) }
            view.onMouseUp = { [weak self] p in self?.release(at: p) }
            view.onMenu = { [weak self] in self?.menu() }
            view.onScroll = { [weak self] event in self?.scrolled(event) }
            view.onMouseMoved = { [weak self] move in self?.pointerMoved(to: NSEvent.mouseLocation, move: move) }
            view.onTap = { [weak self] p in self?.tapped(at: p) }
            view.onPan = { [weak self] pan in self?.panned(pan) }
        }
        // Opened without the pointer, as VoiceOver opens a bubble: it stays open with the keyboard, as
        // when opened with a shortcut, until Escape, or the pointer has been on it and gone.
        model.openBubble = { [weak self] in
            guard let self, self.model.detached != nil, !self.tucked, !self.locked else { return }
            self.model.bubbleHovered = true
            self.open()
            self.holds.insert(.keyboard)
            self.takeKeys()
        }
        model.openNotch = { [weak self] in
            guard let self, !self.tucked, !self.locked else { return }
            self.model.bubbleHovered = false
            self.open()
            self.holds.insert(.keyboard)
            self.takeKeys()
        }
        eventView.passesThrough = { [weak self] point in
            guard let self, self.model.state == .open || self.showsMacControl, !self.model.activityControlsHidden else { return false }
            return self.onControl(point)
        }
        eventView.registerForDraggedTypes(
            [.fileURL, .URL, .string, .png, .tiff, .rtf, .html] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) })
        eventView.onDragMoved = { [weak self] pasteboard, point, own in self?.dragMoved(pasteboard, at: point, own: own) ?? [] }
        eventView.onDragExited = { [weak self] in self?.dragExited() }
        eventView.onDrop = { [weak self] pasteboard, point, own in self?.dropped(pasteboard, at: point, own: own) ?? false }
        // Pasted from the tray: its work is done, so it closes, as Spotlight does.
        pasteWatch = NotificationCenter.default.publisher(for: Tray.didPaste).sink { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.state == .open else { return }
                self.close(holdUntilExit: true)
            }
        }
        // The tray grows with what's in it, up to its widest, then scrolls.
        trayWatch = Tray.shared.$items.map(\.count).removeDuplicates().sink { [weak self] count in
            MainActor.assumeIsolated {
                guard let self else { return }
                withAnimation(.smooth(duration: 0.3)) { self.model.trayItems = count }
                // Once the tray has its new items: within its row's new ends.
                Task { @MainActor in self.settleTray() }
            }
        }
        // And it's as tall as its names need, or as the words an empty one shows.
        trayNamesWatch = Tray.shared.$items
            .map { items in items.isEmpty || items.contains { Shelf.wraps(TrayItemPicture.title(of: $0)) } }
            .removeDuplicates()
            .sink { [weak self] wrapping in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    withAnimation(.smooth(duration: 0.3)) { self.model.trayNamesWrap = wrapping }
                }
            }
        // A click in the tray gives it the keyboard, as a click in a Finder window does: the arrows,
        // Space, ⌘C and ⌘Z work it from then on, until it closes.
        trayTouch = NotificationCenter.default.publisher(for: Tray.didTouch).sink { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, self.model.state == .open, self.model.page == .tray,
                    (note.object as? NSView)?.window === self.panel
                else { return }
                self.takeKeys()
            }
        }
        keyLoss = NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: panel).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.lostKeys() }
        }

        // What's announced, and what comes and goes beside the camera, show on one display only (see
        // `ActivityDisplay`).
        let display = screen.notchID, place = ActivityDisplay.shared
        alertWatch = Activities.shared.alert(on: display).sink { [weak self] alert in
            MainActor.assumeIsolated { self?.show(alert) }
        }
        // A level's slider let go of, wherever that is, the notch follows the pointer again.
        levelWatch = LevelActivity.shared.$isPressed.dropFirst().sink { [weak self] pressed in
            guard !pressed else { return }
            Task { @MainActor in
                guard let self, self.showsLevel else { return }
                self.pointerMoved(to: NSEvent.mouseLocation)
            }
        }
        // Clock's timer and stopwatch (see `ClockActivity`).
        ClockActivity.shared.start()
        timerWatch = ClockActivity.shared.$timer.combineLatest(ClockActivity.shared.$stopwatch)
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] timer, stopwatch in
                MainActor.assumeIsolated { self?.show(timer: timer, stopwatch: stopwatch) }
            }
        clockNameWatch = ClockActivity.shared.$timerTitle.removeDuplicates().sink { [weak self] title in
            MainActor.assumeIsolated { self?.model.timerName = title }
        }
        // A call (see `CallWatch`), refitting as its time gains a digit.
        callWatch = CallWatch.shared.$call.combineLatest(place.notches)
            .map { call, _ in Self.call(call, on: display) }
            .removeDuplicates()
            .sink { [weak self] call in
                MainActor.assumeIsolated { self?.show(call: call) }
            }
        // The screen or a voice memo being recorded (see `ScreenRecordingWatch` and `VoiceMemoWatch`).
        recordingWatch = ScreenRecordingWatch.shared.$recording.combineLatest(VoiceMemoWatch.shared.$memo, place.notches)
            .map { screen, memo, _ in (Self.recording(screen, on: display), memo) }
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] screen, memo in
                MainActor.assumeIsolated { self?.show(screen: screen, memo: memo) }
            }
        // The screen shared by another app (see `ScreenSharingWatch`); while this notch shows it, macOS's
        // pill on this display's menu bar is covered (see `SharingPillCover`).
        sharingWatch = ScreenSharingWatch.shared.$sharing.removeDuplicates().sink { [weak self] sharing in
            MainActor.assumeIsolated { self?.show(sharing: sharing) }
        }
        // The apps in control of the Mac (see `AppControlWatch`).
        controlWatch = AppControlWatch.shared.$control.removeDuplicates().sink { [weak self] control in
            MainActor.assumeIsolated { self?.show(control: control) }
        }
        hiddenWatch = HiddenActivities.shared.$list.sink { [weak self] list in
            MainActor.assumeIsolated { self?.follow(hidden: list) }
        }
        // The tour's shows no share.
        if ActivityBench.scene == nil, !touring, let display = displayNumber {
            sharingShownWatch = model.$screenSharing.map { $0 != nil }
                .combineLatest(model.$dismissed.map { $0.contains(.screenSharing) })
                .map { shared, dismissed in shared && !dismissed }
                .removeDuplicates()
                .sink { [id = ObjectIdentifier(self)] shows in
                    MainActor.assumeIsolated { SharingPillCover.shared.notch(id, on: display, shows: shows) }
                }
        }
        savedRecordingWatch = ScreenRecordingWatch.shared.$savedFileState
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.model.expanded == .screenRecording,
                        let focus = self.model.keys.focus,
                        self.activityControls?.contains(focus) == false
                    else { return }
                    self.model.keys.clear()
                }
            }
        callMinutes = CallWatch.shared.$minutes.dropFirst().sink { [weak self] _ in
            MainActor.assumeIsolated {
                withAnimation(IslandMotion.open) { self?.model.objectWillChange.send() }
            }
        }
        // A file coming in over AirDrop (see `AirDropWatch`).
        airDropWatch = AirDropWatch.shared.$transfer.combineLatest(place.notches)
            .map { transfer, _ in transfer.flatMap { place.shows(.airdrop, $0.id, on: display) ? $0 : nil } }
            .removeDuplicates()
            .sink { [weak self] transfer in
                MainActor.assumeIsolated { self?.show(airdrop: transfer) }
            }

        alarmWatch = AlarmActivity.shared.$shown.removeDuplicates().sink { [weak self] shown in
            MainActor.assumeIsolated { self?.show(alarm: shown) }
        }

        shortcutWatch = ShortcutActivity.shared.$shown.combineLatest(place.notches)
            .map { shown, _ in shown.flatMap { place.shows(.shortcut, $0.run.id, on: display) ? $0 : nil } }
            .removeDuplicates()
            .sink { [weak self] shown in
                MainActor.assumeIsolated { self?.show(shortcut: shown) }
            }

        recognitionWatch = MusicRecognitionActivity.shared.$state.combineLatest(MusicRecognitionActivity.shared.$identity, place.notches)
            .map { state, identity, _ in Self.recognition(state, identity, on: display) }
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] state, identity in
                MainActor.assumeIsolated { self?.show(recognition: state, identity: identity) }
            }

        // The live activity and the song announcements follow their settings as they change.
        sourceWatch = nowPlaying.$appBundleID.removeDuplicates().sink { [weak self] app in
            MainActor.assumeIsolated { self?.musicSourceChanged(to: app) }
        }
        quitWatch = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.appQuit(app) }
        }
        playingWatch = nowPlaying.$isPlaying.removeDuplicates().sink { [weak self] playing in
            MainActor.assumeIsolated {
                // Playing again, what was swiped away comes back.
                if playing {
                    self?.musicDismissed = false
                    self?.musicSourceQuit = false
                }
                self?.showActivity(playing)
            }
        }
        titleWatch = nowPlaying.$title.removeDuplicates().sink { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // A new song brings back what was swiped away.
                if self.musicDismissed {
                    self.musicDismissed = false
                    self.showActivity(self.nowPlaying.isPlaying, immediately: true)
                }
                self.announceTrack()
            }
        }
        songWatch = nowPlaying.$isSong.removeDuplicates().sink { [weak self] isSong in
            MainActor.assumeIsolated {
                withAnimation(.spring(response: 0.5, dampingFraction: 1)) { self?.model.songPlaying = isSong }
            }
        }
        menuWatches = [
            model.placeChanges.sink { [weak self] _ in
                // Published sends before its value changes; hit regions follow the committed phase.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.pointerMoved(to: NSEvent.mouseLocation) }
                }
            },
            // Only the bench asks: a scene tried opened and closed, with no click.
            NotificationCenter.default.publisher(for: ActivityBench.openNotch).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.model.openNotch() }
            },
            NotificationCenter.default.publisher(for: ActivityBench.closeNotch).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.close(holdUntilExit: false) }
            },
            NotificationCenter.default.publisher(for: ActivityBench.turnPage).sink { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let page = note.object as? NotchPage else { return }
                    ActivityBench.log.notice("Turning to \(String(describing: page), privacy: .public), open: \(self.model.state == .open, privacy: .public)")
                    guard self.model.state == .open else { return }
                    self.model.turn(to: page)
                }
            },
            NotificationCenter.default.publisher(for: SoundOutputMenu.didOpen).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.model.soundMenuShown = true }
            },
            NotificationCenter.default.publisher(for: SoundOutputMenu.didClose).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.model.soundMenuShown = SoundOutputMenu.open > 0 }
            },
            NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.menuOpened() }
            },
            NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.menuClosed() }
            },
            NotificationCenter.default.publisher(for: NSMenu.willSendActionNotification).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.menuItemChosen() }
            },
            model.$soundMenuShown.removeDuplicates().dropFirst().sink { [weak self] shown in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if shown {
                        self.holds.insert(.sound)
                        self.closeTask?.cancel()
                        self.closeTask = nil
                    } else {
                        self.holds.remove(.sound)
                        self.pointerMoved(to: NSEvent.mouseLocation)
                    }
                }
            },
        ]
        if MenuTitles.isAvailable {
            menuTitles = MenuTitles(
                screen: screen, camera: model.hasCamera ? restingPlace : nil, bare: restingPlace, rightToLeft: Self.readsRightToLeft
            ) { [weak self] drawnIn in
                withAnimation(drawnIn ? IslandMotion.fold : IslandMotion.open) { self?.model.change(\.titlesInUse, to: drawnIn) }
            }
            reachWatch = model.objectWillChange.sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.reachChanged else { return }
                    self.reachChanged = true
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.keepTitlesClear() } }
                }
            }
        }
        if takesTouch {
            // The touch target follows the closed notch as its wings and bubbles come and go, once
            // they have.
            touchWatch = model.objectWillChange.sink { [weak self] _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.placeTouchTarget() } }
            }
            // A tap in another app is that app's alone: it comes to the front, and what a finger
            // opened closes, as a click there would close it.
            activationWatch = NSWorkspace.shared.notificationCenter
                .publisher(for: NSWorkspace.didActivateApplicationNotification)
                .sink { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    MainActor.assumeIsolated {
                        guard let self, app?.processIdentifier != getpid() else { return }
                        if self.holds.contains(.touch) { self.close(holdUntilExit: false) }
                        if self.reopening?.holds.contains(.touch) == true { self.forgetPlace() }
                    }
                }
        }
        settingsWatch = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in UserDefaults.standard.bool(forKey: Preferences.liveActivity) && LiveActivityPlace.allows(Preferences.liveActivity) }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.showActivity(self.nowPlaying.isPlaying, immediately: true)
                }
            }
    }

    /// The closed notch with nothing in it, from the display's left edge.
    private var restingPlace: ClosedRange<CGFloat> {
        let middle = centerX - screen.frame.minX, half = model.closedSize.width / 2
        return middle - half...middle + half
    }

    /// The app's titles in the menu bar keep clear of the closed notch as it is with what's going on (see `MenuTitles`).
    /// In a full-screen app or on the lock screen, where there are none, those out of sight stay as they are, for the
    /// notch to come back to.
    private func keepTitlesClear() {
        reachChanged = false
        guard let menuTitles, !tornDown, !hidden, !tucked else { return }
        guard model.vanish == 0 else { return menuTitles.stop() }
        let reach = model.reach, middle = centerX - screen.frame.minX
        menuTitles.keepClear(
            of: Self.readsRightToLeft ? middle - reach.detached...middle + reach.leading : middle - reach.leading...middle + reach.detached)
    }

    /// A recording shows on every display, and what came of it only on the one in focus as it ends.
    private static func recording(_ recording: ScreenRecording?, on display: String) -> ScreenRecording? {
        guard recording?.hasEnded == true else {
            ActivityDisplay.shared.ended(.recordingResult)
            return recording
        }
        return ActivityDisplay.shared.shows(.recordingResult, on: display) ? recording : nil
    }

    /// Searching again stays where the last search showed, until it's put away.
    private static func recognition(
        _ state: MusicRecognitionActivity.State, _ identity: UUID?, on display: String
    ) -> (MusicRecognitionActivity.State, UUID?) {
        guard state != .idle else {
            ActivityDisplay.shared.ended(.recognition)
            return (state, identity)
        }
        return ActivityDisplay.shared.shows(.recognition, on: display) ? (state, identity) : (.idle, nil)
    }

    /// A call shows on every display, and while it rings only on the one in focus as it came.
    private static func call(_ call: CallShown?, on display: String) -> CallShown? {
        guard call?.rings == true else {
            ActivityDisplay.shared.ended(.ringing)
            return call
        }
        return ActivityDisplay.shared.shows(.ringing, on: display) ? call : nil
    }

    /// Brought on screen: softly, or, as the notch is turned on, out of where it went when it was
    /// turned off.
    func show(expanding: Bool) {
        expanding ? expand() : fadeIn()
        placeTouchTarget()
    }

    /// In its place but out of sight, all it shows drawn, so that `land` has only to show it.
    func ready() {
        panel.alphaValue = 0
        panel.contentView?.setAccessibilityHidden(true)
        panel.orderFrontRegardless()
        entryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, !Task.isCancelled else { return }
            self.model.entering = true
        }
    }

    /// In place at once, at rest, where the notch before it was or the tour's card has just gone up to,
    /// then out to what it shows.
    func land() {
        entryTask?.cancel()
        model.entering = true
        model.vanish = 0
        panel.alphaValue = 1
        panel.contentView?.setAccessibilityHidden(false)
        // Made ready ahead, it's there already: ordered in again, it held up macOS's slide between desktops.
        if !panel.isVisible { panel.orderFrontRegardless() }
        // What flows in where there's no camera is still widening as it becomes this one, which goes straight on.
        let waits = touring && !model.hasCamera ? 0 : 90
        entryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(waits))
            // At rest until desktops have slid, rather than open meanwhile.
            while TourCalm.shared.isSliding, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
            guard let self, !Task.isCancelled else { return }
            let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            withAnimation(reduced ? nil : NotchMotion.arriveWide) { self.model.entering = false }
            self.placeTouchTarget()
        }
    }

    // MARK: The welcome tour

    /// Opened, or turned to a page, for a lesson.
    func open(forLesson page: NotchPage) {
        model.state == .open ? turn(to: page) : open(on: page)
    }

    /// Closed again, with the pointer on it or not.
    func closeAfterLesson() {
        if model.state == .open { close(holdUntilExit: true) }
    }

    /// Whether a point is on it, open or closed.
    func covers(_ p: CGPoint) -> Bool { interactiveZone.contains(p) }

    /// For the tour's Live Activities, made up: its song leaves the notch to them, their buttons do nothing,
    /// and it opens and closes as it will after the tour.
    var rehearses: Bool {
        get { model.rehearses }
        set {
            guard newValue != model.rehearses else { return }
            model.rehearses = newValue
            model.endRehearsed = newValue ? { [weak self] in self?.closeAfterLesson() } : nil
            popTask?.cancel()
            showActivity(nowPlaying.isPlaying, immediately: true)
        }
    }

    /// A little hop, to be noticed.
    func hop() {
        if model.state == .closed { model.settleArrival(from: model.openSize.height, at: .now) }
    }

    /// Folds back to rest, for another to take its place.
    func fold() {
        withAnimation(NotchMotion.fold) { model.entering = true }
    }

    /// Taken off screen: softly, or, as the notch is turned off, into the camera housing on a display
    /// that has one, or up into the top edge on one that doesn't.
    func tearDown(collapsing: Bool = false) {
        tornDown = true
        pointerShrink.stop()
        entryTask?.cancel()
        entryTask = nil
        giveBackKeys()
        watchEscape(false)
        Tray.shared.hold(false, for: self)
        dropDwell?.cancel()
        NotchSwipes.shared.set(nil, for: self)
        activityTask?.cancel()
        popTask?.cancel()
        openTask?.cancel()
        closeTask?.cancel()
        lingerTask?.cancel()
        recordingRefit?.cancel()
        timerWingTask?.cancel()
        relayoutTask?.cancel()
        glideCheck?.cancel()
        revealTask?.cancel()
        presentTask?.cancel()
        model.cancelActivityTransition()
        returns.values.forEach { $0.cancel() }
        [
            playingWatch, titleWatch, settingsWatch, songWatch, alertWatch, levelWatch, timerWatch,
            clockNameWatch, callWatch, callMinutes, recordingWatch, savedRecordingWatch, sharingWatch, sharingShownWatch,
            controlWatch, airDropWatch, alarmWatch, recognitionWatch, shortcutWatch, lookWatch, trayWatch, trayNamesWatch, trayTouch,
        ].forEach { $0?.cancel() }
        if sharingShownWatch != nil, let display = displayNumber {
            SharingPillCover.shared.notch(ObjectIdentifier(self), on: display, shows: false)
        }
        stopPolling()
        reachWatch = nil
        menuTitles?.stop(atOnce: !collapsing)
        touchWatch = nil
        touchTarget?.orderOut(nil)
        collapsing ? collapse() : fadeOut()
    }

    /// How long closing away takes, at most: closed, then, on a display without a camera, gone up
    /// into the top edge.
    static let closeAwayTime: TimeInterval = 0.56

    private func collapse() {
        // This controller is let go of as it's replaced; the model and the panel carry the motion.
        let model = model, panel = panel
        model.collapseAway()
        Task { @MainActor in
            if !model.hasCamera && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                try? await Task.sleep(for: .seconds(0.3))
                withAnimation(.easeIn(duration: 0.24)) { model.vanish = 1 }
                try? await Task.sleep(for: .seconds(0.26))
            } else {
                // Closed and without its wings it's the camera housing itself.
                try? await Task.sleep(for: .seconds(0.45))
            }
            panel.orderOut(nil)
        }
    }

    /// The bare housing slides down first; every active presentation then enters normally.
    private func expand() {
        entryTask?.cancel()
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.entering = true
        model.vanish = model.hasCamera || reduced ? 0 : 1
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        entryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if !reduced && !self.model.hasCamera {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                withAnimation(NotchMotion.arrive) { self.model.vanish = 0 }
                // Out to what it shows as it lands, while it still springs back from its stretch.
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard !Task.isCancelled else { return }
            withAnimation(reduced ? nil : NotchMotion.arriveWide) { self.model.entering = false }
            self.placeTouchTarget()
        }
    }

    /// The notch comes and goes softly: when it's made or removed (a change in Settings rebuilds it)
    /// and around full-screen apps.
    private func fadeIn() {
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            panel.animator().alphaValue = 1
        }
    }

    /// For good: once faded, it's taken off screen whatever its fade in was still doing, so a notch
    /// rebuilt just after it was made never stays behind the new one.
    private func fadeOut() {
        let panel = panel
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }

    /// The music's app changed: a new one is remembered; none, once the last has quit, folds the
    /// closed player at once. Its report can come before word of the quit, or after.
    private func musicSourceChanged(to app: String?) {
        if let app {
            musicSource = app
            musicSourceQuit = false
        } else if let source = musicSource, !PlayerScripting.isRunning(source) {
            appQuit(source)
        }
    }

    /// An app quit. The music's own folds the closed player at once, without the pause's moment, in
    /// which its cover would have gone (the user, 2026-11-29).
    private func appQuit(_ app: String?) {
        guard let app, Self.quitFoldsAtOnce(quit: app, source: musicSource) else { return }
        musicSourceQuit = true
        HiddenActivities.shared.show(.music)
        showActivity(false, immediately: true)
    }

    /// Whether an app quitting folds the closed player at once: only the app the music came from.
    nonisolated static func quitFoldsAtOnce(quit: String, source: String?) -> Bool { quit == source }

    /// The closed notch's live activity follows playback. A pause waits a couple of seconds before
    /// it folds away, as on the iPhone, so skipping between tracks doesn't make it blink; the
    /// music's app quitting folds it at once.
    private func showActivity(_ playing: Bool, immediately: Bool = false) {
        let immediately = immediately || (!playing && musicSourceQuit)
        activityTask?.cancel()
        let wanted = touring ? !rehearses : UserDefaults.standard.bool(forKey: Preferences.liveActivity) && LiveActivityPlace.allows(Preferences.liveActivity)
        let shown = playing && wanted && !musicDismissed && !model.hidden.contains(.music)
        activityTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            // A pause folds it away after a moment; turning it off in Settings, at once.
            if !shown, !immediately {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
            }
            guard let self else { return }
            self.model.changeActivityPresentation(animation: shown ? IslandMotion.open : IslandMotion.fold) {
                self.model.activity = shown
                if !shown { self.model.pop = false }
            }
        }
    }

    /// Switches to the layout chosen in Settings, in place: open, the notch reshapes and the
    /// player's pieces move to their new places. Closed, nothing of the new layout shows: it's taken
    /// once the click that chose it has settled, rather than adding to the moment that click takes,
    /// or as the notch opens, if that's sooner.
    func relayout() {
        relayoutTask?.cancel()
        guard PlayerLayout.current != model.chosenLayout else { return }
        guard model.state == .open else {
            relayoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.6))
                guard let self, !Task.isCancelled else { return }
                self.model.use(PlayerLayout.current)
            }
            return
        }
        withAnimation(ToolMotion.open) { model.use(PlayerLayout.current) }
    }

    /// Announcements use the same housing midpoint as activity opens and switches. Their data is
    /// set immediately; the shared transition chooses when the new presentation becomes visible.
    private func show(_ new: NotchAlert?) {
        // An app that takes control is in App Control's own view already, where the notch shows that.
        let seen = new?.kind == .control && showsControl
        if seen, let new { Task { Activities.shared.dismiss(id: new.id) } }
        let alert = seen || touring && new?.kind.showsInTour == false ? nil : new
        if touring, alert == nil, model.alert == nil { return }
        // The one showing, changed: in place, its wings sliding to what it now says.
        if let alert, let shown = model.alert, shown.id == alert.id {
            withAnimation(IslandMotion.resize) {
                model.alert = alert
                model.alertWing = SystemActivityView.wing(for: alert, restingHeight: model.closedSize.height, closedWidth: model.closedSize.width)
                if let wing = Self.extendedWing(for: alert, closed: model.closedSize) { model.alertExtendedWing = wing }
            }
            return
        }
        if alert != nil { endBrief() }
        let shown = model.alert?.kind
        onLevel = false
        if alert?.kind == .level { levelRest = followed ?? NSEvent.mouseLocation }
        // On its way back open, or a level just over: it's left to open, as it would have stayed open.
        if let alert, let place = reopening, model.state != .open, shown == .level || shown == nil && model.toolPresentation,
            alert.stays || !Self.givesWay(to: alert.kind, heldBy: place.holds)
        {
            if shown == nil || comeBack() {
                model.alertWing = SystemActivityView.wing(for: alert, restingHeight: model.closedSize.height, closedWidth: model.closedSize.width)
                return model.alert = alert
            }
        }
        // After a level at once, whatever else waits in line.
        if alert == nil, reopening != nil, shown == .level || !Activities.shared.nextShows(on: screenID), comeBack() { return }
        let canGiveWay = model.state == .open && !model.dropping && !Tray.shared.sharing
        let givesWay = alert.map { canGiveWay && !$0.stays && Self.givesWay(to: $0.kind, heldBy: holds) } == true
        if givesWay { stepAside() }
        if model.state == .peek, alert != nil { openTask?.cancel() }
        model.changeActivityPresentation(opensDirectly: handsOverStraight(from: model.alert, to: alert)) {
            model.switching = false
            if alert != nil { model.pop = false }
            if givesWay {
                model.change(\.state, to: .closed)
                model.change(\.stretch, to: 0)
                model.change(\.lean, to: 0)
                model.change(\.pageStretch, to: 0)
            }
            model.alert = alert
            // Locked, the volume and the brightness come out of the housing as their keys are
            // pressed over the lock screen, and fold back into it as they go; nothing else does.
            if locked { model.collapsed = alert?.kind != .level }
            if let alert {
                model.alertWing = SystemActivityView.wing(
                    for: alert, restingHeight: model.closedSize.height, closedWidth: model.closedSize.width)
                if let wing = Self.extendedWing(for: alert, closed: model.closedSize) {
                    model.alertExtendedWing = wing
                } else {
                    model.alertExtended = false
                }
            } else {
                model.alertExtended = false
            }
        }
        if givesWay { pointerMoved(to: NSEvent.mouseLocation) }
        guard alert == nil else { return }
        let opening = Opening.current
        if model.state == .peek, opening.onHover, NSEvent.pressedMouseButtons & 1 == 0 {
            scheduleOpen(after: max(opening.hoverDelay, NotchModel.activityFoldDuration))
        }
    }

    /// Whether the open notch closes for what's announced. For a level however it was opened, as macOS's
    /// island does (the user, 2026-12-24: "collapse the notch and open the sound or brightness on the notch
    /// and then collapse and show what was showing before fast"), but for one with a menu up, something
    /// dragged to it, Siri looking at it or a lesson in it; for anything else only with nothing but the
    /// pointer keeping it open.
    nonisolated static func givesWay(to kind: NotchAlert.Kind, heldBy holds: Set<Hold>) -> Bool {
        kind == .level ? holds.isSubset(of: [.clicked, .keyboard, .touch, .presented]) : holds.isEmpty
    }

    /// Closes for a moment, by the caller, in one fold with what comes. Unlike `close`, the keyboard, the
    /// tray's chosen items and Escape are still its own.
    private func stepAside() {
        reopening = Place(page: model.page, expanded: model.expanded, fromBubble: model.openedFromBubble, byHover: openedByHover, holds: holds)
        holds = []
        pageTurnZone = nil
        NotchSwipes.shared.set(nil, for: self)
        openTask?.cancel()
        closeTask?.cancel()
        closeTask = nil
        holdUntilExit = true
        stopPolling()
    }

    /// Open again where it was, or, with only the pointer to keep it open, if that's still on it. Whether it
    /// does: not to an activity that has ended meanwhile, or with nothing left to play.
    private func comeBack() -> Bool {
        guard let place = reopening, model.state != .open else { return false }
        let gone = place.page == .tray ? !Tray.isOn : place.expanded == nil && playerEmpty
        guard !gone, !tucked, !locked, !place.holds.isEmpty || openZone.contains(NSEvent.mouseLocation) else {
            forgetPlace()
            return false
        }
        openTask?.cancel()
        restPoint = nil
        popTask?.cancel()
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            model.change(\.expanded, to: place.expanded)
            model.change(\.page, to: place.page)
            model.change(\.openedFromBubble, to: place.fromBubble && model.second != nil)
            model.change(\.bubbleHovered, to: false)
            model.change(\.alertExtended, to: false)
        }
        guard !model.expandedGone else {
            forgetPlace()
            return false
        }
        holdUntilExit = false
        openedByHover = place.byHover
        holds.formUnion(place.holds)
        if holds.contains(.clicked) { watchEscape(true) }
        model.change(\.switching, to: false)
        model.open(ending: true)
        startPolling()
        return true
    }

    /// It stays closed after what's announced: closed as `close` would have.
    private func forgetPlace() {
        guard reopening != nil else { return }
        reopening = nil
        cameFrom = nil
        giveBackKeys()
        watchEscape(false)
        Tray.shared.deselect()
    }

    /// Something new takes the notch: what only showed for a moment ends rather than going on behind it
    /// and showing again, a new song's name and what says how something went, unless it was opened to be
    /// read (the user, 2026-12-21: "the previous one ends it doesnt run in the background").
    private func endBrief() {
        popTask?.cancel()
        guard model.state != .open || holds.contains(.presented) else { return }
        for activity in model.activities where Self.isOver(activity, in: model) { end(activity) }
    }

    /// What an announcement goes on from, in the notch: a timer done from its timer, a ringing alarm
    /// from its alarm, a call coming in from its call.
    nonisolated static func activity(of kind: NotchAlert.Kind) -> NotchModel.Activity? {
        switch kind {
        case .timerDone: .timer
        case .alarm: .alarm
        case .incomingCall: .call
        default: nil
        }
    }

    /// When the timer that had the notch last ended: as it rings, it goes just as its alert comes.
    private var timerLeftNotch = Date.distantPast

    /// An announcement that goes on from the activity the notch shows grows straight out of it, as
    /// opening an activity does, and once answered goes straight back to it, rather than folding to
    /// the housing first (the user, 2026-12-14: "most live activities expand straight away, but
    /// some collapse the leading and trailing parts before expanding"). With another activity detached
    /// beside it, or between anything else, it passes through the housing first, as opening does (see
    /// `NotchModel.opensStraight`).
    private func handsOverStraight(from old: NotchAlert?, to new: NotchAlert?) -> Bool {
        guard model.state != .open, !model.collapsed, !model.entering else { return false }
        if let new {
            guard old == nil, model.second == nil, let own = Self.activity(of: new.kind) else { return false }
            if model.activities.first == own { return true }
            return own == .timer && model.activities.first == nil && Date.now.timeIntervalSince(timerLeftNotch) < 0.5
        }
        guard let old, let own = Self.activity(of: old.kind) else { return false }
        return model.activities.first == own
    }

    /// The timer or the stopwatch started, paused or ended: its wings come, or go. Opened to it,
    /// ended, cancelled or reset, the notch closes, for what it's done to show.
    private func show(timer: NotchTimer.State?, stopwatch: Stopwatch?) {
        guard !touring else { return }
        if timer == nil, model.timer != nil, model.activities.first == .timer { timerLeftNotch = .now }
        let ending = (timer == nil && model.timer != nil) || (stopwatch == nil && model.stopwatch != nil)
        model.changeActivityPresentation(animation: ending ? IslandMotion.fold : IslandMotion.open) {
            // Started, paused or ended, one swiped away comes back.
            if timer != model.timer { model.dismissed.remove(.timer) }
            if stopwatch != model.stopwatch { model.dismissed.remove(.stopwatch) }
            model.timer = timer
            model.stopwatch = stopwatch
            fitTimerWing()
        }
        // Opened to one that has ended, been cancelled or reset, the notch closes, for that to show.
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
        refitAsTimersCount()
    }

    /// A file started coming in over AirDrop, came further, or is in: AirDrop's wings come, fill, or
    /// go. Opened to it as it goes, the notch closes. One asking to be accepted opens the notch by
    /// itself, to Decline and Accept, until it's answered.
    private func show(airdrop transfer: AirDropShown?) {
        guard !touring else { return }
        let wasAsking = model.airdrop?.asking == true, was = model.airdrop?.id
        defer {
            let asking = model.airdrop?.asking == true
            if asking, !wasAsking || transfer?.id != was {
                present(.airdrop, for: nil)
            } else if wasAsking, !asking {
                endPresenting(.airdrop)
            }
        }
        guard (transfer == nil) != (model.airdrop == nil) || transfer?.id != model.airdrop?.id else {
            // Only further along: the ring fills on its own.
            model.airdrop = transfer
            return
        }
        model.changeActivityPresentation(animation: transfer == nil ? IslandMotion.fold : IslandMotion.open) {
            if transfer?.id != model.airdrop?.id { model.dismissed.remove(.airdrop) }
            model.airdrop = transfer
        }
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
    }

    private func show(recognition state: MusicRecognitionActivity.State, identity: UUID?) {
        guard !touring else { return }
        let shown = state == .idle ? nil : state
        let wasPresent = model.recognition != nil
        // No song found, the microphone off or recognition not working opens the notch by itself to
        // say so, until it's done (the user, 2026-12-14).
        let wasAsking = model.recognition.map(Self.asksAttention) == true, was = model.recognitionIdentity
        defer {
            let asking = shown.map(Self.asksAttention) == true
            if asking, !wasAsking || identity != was {
                present(.recognition, for: nil)
            } else if wasAsking, !asking {
                endPresenting(.recognition)
            }
        }
        // Opened, listening handing on to what it found: the old row fades out as it was, then the
        // notch springs to the new one's width as it fades in, rather than both showing at once
        // over a width that jumps (the user, 2026-11-29: "the animation between searching and
        // found is ugly").
        if let shown, let before = model.recognition, before.isWorking, !shown.isWorking, identity == model.recognitionIdentity,
            model.state == .open, model.expanded == .recognition
        {
            recognitionSwap?.cancel()
            model.recognitionSwapping = true
            recognitionSwap = Task { [weak self] in
                // The old row is gone within a couple of frames (see `IslandReveal`).
                try? await Task.sleep(for: .milliseconds(110))
                guard let self, !Task.isCancelled else { return }
                // The new row first, with no animation of its own, so the old one leaves no trace in
                // it; then the notch springs to its width as it fades in.
                self.model.recognitionSwapping = false
                withAnimation(IslandMotion.resize) { self.model.recognition = shown }
            }
            return
        }
        recognitionSwap?.cancel()
        model.recognitionSwapping = false
        if (shown != nil) == wasPresent {
            if identity != model.recognitionIdentity { model.dismissed.remove(.recognition) }
            model.recognitionIdentity = identity
            model.recognition = shown
        } else {
            model.changeActivityPresentation(animation: shown == nil ? IslandMotion.fold : IslandMotion.open) {
                model.dismissed.remove(.recognition)
                model.recognitionIdentity = identity
                model.recognition = shown
            }
        }
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
        if model.expanded == .recognition, let focus = model.keys.focus, activityControls?.contains(focus) == false { model.keys.clear() }
        // Listening, or a song found, it stays beside the camera: it opens only when clicked, as
        // every live activity with a closed view does (the user, 2026-11-28).
    }

    /// What music recognition shows that needs the user: no song found, the microphone off or
    /// restricted, or recognition offline or failing. It opens the notch by itself.
    static func asksAttention(_ state: MusicRecognitionActivity.State) -> Bool {
        switch state {
        case .noMatch, .denied, .restricted, .failure: true
        default: false
        }
    }

    /// A shortcut started, went on or ended: its wings come, change or go. One that couldn't finish
    /// opens the notch by itself to say so, until it's done (the user, 2026-12-14).
    private func show(shortcut shown: ShortcutShown?) {
        guard !touring else { return }
        let wasFailed = model.shortcut?.run.state == .failed, was = model.shortcut?.run.id
        defer {
            let failed = shown?.run.state == .failed
            if failed, !wasFailed || shown?.run.id != was {
                present(.shortcut, for: nil)
            } else if wasFailed, !failed {
                endPresenting(.shortcut)
            }
        }
        if shown?.run.id == model.shortcut?.run.id {
            model.shortcut = shown
        } else {
            model.changeActivityPresentation(animation: shown == nil ? IslandMotion.fold : IslandMotion.open) {
                model.dismissed.remove(.shortcut)
                model.shortcut = shown
            }
        }
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
        if model.expanded == .shortcut, let focus = model.keys.focus, activityControls?.contains(focus) == false { model.keys.clear() }
    }

    private func show(alarm shown: AlarmShown?) {
        guard !touring else { return }
        if shown?.alarm.id == model.alarm?.alarm.id {
            model.alarm = shown
        } else {
            model.changeActivityPresentation(animation: shown == nil ? IslandMotion.fold : IslandMotion.open) {
                model.dismissed.remove(.alarm)
                model.alarm = shown
            }
        }
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
        if model.expanded == .alarm, let focus = model.keys.focus, activityControls?.contains(focus) == false { model.keys.clear() }
    }

    /// A recording started counting down, started, was paused, is being saved, or ended: its wings
    /// come, change, or go. Saving, it stays beside the camera, and opens only when clicked, as every
    /// live activity with a closed view does (the user, 2026-11-28). Saved, or not, it opens by itself
    /// to say so, as an alert does (the user, 2026-12-14: "bring attention to the user").
    private func show(screen started: ScreenRecording?, memo: VoiceMemo?) {
        guard !touring else { return }
        let was = model.screenRecording
        defer {
            if started == nil, was != nil {
                endPresenting(.screenRecording)
            } else if started.map(\.hasEnded) == true, was.map(\.hasEnded) != true {
                present(.screenRecording, for: nil)
            }
        }
        let screen = countdownHeld(before: started)
        let ending = (screen == nil && model.screenRecording != nil) || (memo == nil && model.voiceMemo != nil)
        model.changeActivityPresentation(animation: ending ? IslandMotion.fold : IslandMotion.open) {
            if (screen == nil) != (model.screenRecording == nil) { model.dismissed.remove(.screenRecording) }
            if memo?.isRecording != model.voiceMemo?.isRecording { model.dismissed.remove(.voiceMemo) }
            model.screenRecording = screen
            model.voiceMemo = memo
        }
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
        refitAsRecordingCounts()
    }

    /// The countdown at 0 while its ring empties, the recording that has started waiting behind it.
    private var countdownEnd: (task: Task<Void, Never>, recording: ScreenRecording)?

    /// What the notch shows of the screen recording: a countdown that has reached its start stays,
    /// showing 0, until its ring has slid empty, and only then gives way to the recording, its ring
    /// and number shrinking away as the dot grows in (the user, 2026-12-14: "the screen recording
    /// countdown should go to zero, then collapse at the same moment the dots expand in").
    private func countdownHeld(before next: ScreenRecording?) -> ScreenRecording? {
        if let held = countdownEnd {
            if next == held.recording { return model.screenRecording }
            held.task.cancel()
            countdownEnd = nil
            return next
        }
        guard case .countdown(let from, let until)? = model.screenRecording, let next, next.isRecording else { return next }
        let zero = min(until, .now)
        let wait = zero.addingTimeInterval(RecordingLook.zeroHeld).timeIntervalSinceNow
        let task = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard let self, !Task.isCancelled else { return }
            self.countdownEnd = nil
            withAnimation(IslandMotion.open) { self.model.screenRecording = next }
            self.refitAsRecordingCounts()
        }
        countdownEnd = (task, next)
        return .countdown(from: from, until: zero)
    }

    /// Another app started or stopped sharing the screen: its wings come or go.
    private func show(sharing: ScreenSharing?) {
        guard !touring else { return }
        model.changeActivityPresentation(animation: sharing == nil ? IslandMotion.fold : IslandMotion.open) {
            if (sharing == nil) != (model.screenSharing == nil) { model.dismissed.remove(.screenSharing) }
            model.screenSharing = sharing
        }
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
    }

    /// An app took control of the Mac, or left it: its wings come, change or go.
    private func show(control: AppControl?) {
        guard !touring else { return }
        model.changeActivityPresentation(animation: control == nil ? IslandMotion.fold : IslandMotion.open) {
            if control?.apps.first?.pid != model.control?.apps.first?.pid { model.dismissed.remove(.control) }
            model.control = control
        }
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
    }

    /// App Control has the notch, closed or opened to it.
    private var showsControl: Bool { model.state == .open ? model.expanded == .control : model.activities.first == .control }

    /// This notch's display, by the number macOS gives it.
    private var displayNumber: CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Tool opening retains its original merge; activity opening uses the housing midpoint.
    private func openMerging(ending: Bool = false) {
        model.open(ending: ending, onCollapse: model.expanded == nil ? { Opening.tap() } : Opening.openingTap)
    }

    private var presentTask: Task<Void, Never>?
    /// What opened the notch by itself, which its own end closes, and nothing else's.
    private var presented: NotchModel.Activity?

    /// Opens to an activity by itself, for a while or until it's done, unless the notch is already
    /// open for something else or tucked away.
    private func present(_ activity: NotchModel.Activity, for seconds: Double?) {
        if model.state == .open {
            // Opened by the pointer or the keyboard: left as it is.
            guard holds.contains(.presented) else { return }
            model.changeActivityPresentation(animation: NotchMotion.expand) { model.expanded = activity }
        } else {
            guard !tucked, !locked, model.activities.contains(activity) else { return }
            // It takes the notch from what's announced, unless that's still to be answered.
            forgetPlace()
            if model.alert != nil {
                guard Activities.shared.giveWay(), model.alert == nil, model.state != .open else { return }
            }
            popTask?.cancel()
            openTask?.cancel()
            closeTask?.cancel()
            closeTask = nil
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                model.switching = false
                model.openedFromBubble = model.detached == activity
                model.bubbleHovered = false
                model.expanded = activity == .music ? nil : activity
                model.page = .player
                model.pageStretch = 0
            }
            holds.insert(.presented)
            model.open()
            startPolling()
        }
        presented = activity
        presentTask?.cancel()
        guard let seconds else { return }
        presentTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.endPresenting()
        }
    }

    /// Done showing itself: it closes, unless the pointer came to it. An activity's end closes only
    /// what it opened itself.
    private func endPresenting(_ activity: NotchModel.Activity? = nil) {
        if let activity, activity != presented { return }
        presentTask?.cancel()
        presented = nil
        reopening?.holds.remove(.presented)
        guard holds.remove(.presented) != nil, model.state == .open, holds.isEmpty else { return }
        if !openZone.contains(NSEvent.mouseLocation) { close(holdUntilExit: false) }
    }

    /// Refits the notch as a recording's time gains a digit, at ten minutes and at an hour (see
    /// `refitAsTimesChange`).
    private func refitAsRecordingCounts() { refitAsTimesChange() }

    /// A call came in, connected or ended: its wings come, change, or go.
    private func show(call: CallShown?) {
        guard !touring else { return }
        model.changeActivityPresentation(animation: call == nil ? IslandMotion.fold : IslandMotion.open) {
            if call?.isConnected != model.call?.isConnected || call == nil { model.dismissed.remove(.call) }
            model.call = call
        }
        if model.state == .open, model.expandedGone { close(holdUntilExit: true) }
        refitAsTimesChange()
    }

    /// Refits the notch whenever what it shows of a timer or the stopwatch gains or loses a digit
    /// (see `refitAsTimesChange`).
    private func refitAsTimersCount() { refitAsTimesChange() }

    /// Refits the notch, closed or opened, whenever a time it shows gains or loses a digit: a timer,
    /// the stopwatch, a recording or a call. It slides wider a moment before the time grows, the time
    /// staying at the end it rides out with, so the longer time steps into room already there and
    /// never runs under the camera; it slides narrower once the time is shorter. Never wider than
    /// what it shows needs, and never popping.
    private func refitAsTimesChange() {
        timerWingTask?.cancel()
        recordingRefit?.cancel()
        let now = Date.now
        let clocks = [model.timer.map(ClockShown.timer), model.stopwatch.map(ClockShown.stopwatch)].compactMap { $0 }
        var changes = clocks.compactMap { SystemActivityView.widthChange(after: now, of: $0) }
        // A recording's time, and a call's, gain a digit at ten minutes and at an hour.
        var starts: [Date] = []
        if case .recording(let since)? = model.screenRecording { starts.append(since) }
        if case .recording(let since)? = model.voiceMemo { starts.append(since) }
        if case .connected(let since)? = model.call?.phase { starts.append(since) }
        changes += starts.flatMap { since in [600.0, 3600].map { since + $0 } }.filter { $0 > now }
        guard let next = changes.min() else { return }
        // Ahead of the change, to make room for it; or, inside that moment, just after it.
        let ahead = next - NotchModel.widthLead
        let wait = ahead.timeIntervalSince(now) > 0.01 ? ahead.timeIntervalSince(now) : next.timeIntervalSince(now) + 0.05
        timerWingTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled else { return }
            withAnimation(IslandMotion.resize) {
                self.fitTimerWing()
                self.model.objectWillChange.send()
            }
            self.refitAsTimesChange()
        }
    }

    /// The wings as wide as the time for the notch needs, now or a moment from now: the first one's,
    /// in the notch once nothing plays.
    private func fitTimerWing() {
        guard let clock = model.firstClock else { return }
        model.timerWing = model.ahead { SystemActivityView.wing(for: clock, restingHeight: model.closedSize.height, at: $0) }
    }

    /// A new song: the closed notch's wings widen for a few seconds to show its title and artist,
    /// whatever else shows beside it, which folds away with the notch and comes back after (see
    /// `NotchModel.announcedFirst`).
    private func announceTrack() {
        let defaults = UserDefaults.standard
        guard Date.now.timeIntervalSince(createdAt) > 2, !rehearses, !model.hidden.contains(.music), defaults.bool(forKey: Preferences.liveActivity),
            defaults.bool(forKey: Preferences.musicTrackPop), LiveActivityPlace.allows(Preferences.musicTrackPop, in: defaults)
        else { return }
        popTask?.cancel()
        popTask = Task { [weak self] in
            // The title is announced before it's set; this runs once the rest of its report is in.
            // The notch folds with it, so the last song's cover goes with the fold and the new one
            // comes out with its name, rather than changing in place first. A report that isn't
            // playing yet is given a moment more.
            if self?.announces == false { try? await Task.sleep(for: .milliseconds(250)) }
            guard let self, !Task.isCancelled, self.announces else { return }
            // Newer than what's announced, it ends it; one still to be answered, as a call, keeps the notch.
            if self.model.alert != nil {
                guard Activities.shared.giveWay(), self.model.alert == nil, self.announces else { return }
            }
            for activity in self.model.activities where Self.isOver(activity, in: self.model) { self.end(activity) }
            let model = self.model, nowPlaying = self.nowPlaying
            model.changeActivityPresentation {
                model.popWing = LiveActivityView.popWing(
                    title: nowPlaying.title, artist: nowPlaying.artist,
                    restingHeight: model.closedSize.height)
                model.activity = true
                model.pop = true
            }
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            model.changeActivityPresentation(animation: IslandMotion.fold) { model.pop = false }
        }
    }

    /// A new song can be announced now: playing, with the notch closed, and not just for a moment.
    private var announces: Bool {
        nowPlaying.isPlaying && nowPlaying.hasMedia && model.state == .closed && reopening == nil
    }

    // MARK: Full screen

    /// Back to the camera housing as a full-screen app comes or the screen locks, or out again as
    /// the app goes or it's unlocked, unless the other still holds it there.
    private func keepToCamera() {
        if fullScreen || locked {
            close(holdUntilExit: false, intoHousing: true)
        } else {
            withAnimation(IslandMotion.open) { model.collapsed = false }
        }
        placeTouchTarget()
    }

    /// In full screen, with no camera, the notch follows the menu bar. Returns true while it's tucked away, when
    /// the pointer has nothing else to do with it.
    private func followMenuBar(_ p: CGPoint) -> Bool {
        let frame = screen.frame
        let onDisplay = p.x >= frame.minX && p.x <= frame.maxX && p.y >= frame.minY && p.y <= frame.maxY + 1
        if tucked {
            // Pushing the pointer against the top edge brings it down, as it does the menu bar.
            if onDisplay, p.y >= frame.maxY - 2 {
                if revealTask == nil {
                    revealTask = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(120))
                        guard let self, !Task.isCancelled else { return }
                        revealTask = nil
                        untuck()
                    }
                }
            } else {
                revealTask?.cancel()
                revealTask = nil
            }
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            return true
        }
        // Shown: it goes once the pointer is below the menu bar and off the notch, unless open.
        let inMenuBar = onDisplay && p.y >= frame.maxY - slideDistance
        if model.state == .closed, reopening == nil, !inMenuBar, !interactiveZone.contains(p) {
            tuck()
            return true
        }
        return false
    }

    private func tuck(atOnce: Bool = false) {
        guard !tucked else { return }
        tucked = true
        revealTask?.cancel()
        revealTask = nil
        close(holdUntilExit: false)
        panel.ignoresMouseEvents = true
        placeTouchTarget()
        let panel = panel, raised = raisedFrame
        if atOnce {
            panel.setFrame(raised, display: false)
            panel.alphaValue = 0
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(raised, display: true)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { if self?.tucked == true { panel.orderOut(nil) } }
        }
    }

    private func untuck() {
        guard tucked else { return }
        tucked = false
        revealTask?.cancel()
        revealTask = nil
        panel.setFrame(raisedFrame, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        let panel = panel, resting = CGRect(origin: restingOrigin, size: panel.frame.size)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(resting, display: true)
            panel.animator().alphaValue = 1
        }
        placeTouchTarget()
    }

    /// As far as the menu bar slides, and as tall as its band.
    private var slideDistance: CGFloat { max(model.closedSize.height, 24) + 6 }

    /// Out of sight above the top of the screen.
    private var raisedFrame: CGRect {
        CGRect(origin: CGPoint(x: restingOrigin.x, y: restingOrigin.y + slideDistance), size: panel.frame.size)
    }

    // MARK: Pointer

    /// The time of the move that brought it, when one did. A move over the notch comes up to three
    /// times: from the app's watch, then twice from the notch's own view (see `NotchEventView`). It's
    /// followed once; the shrunk arrow is put back each time, as macOS may have set its own between.
    func pointerMoved(to p: CGPoint, move: TimeInterval? = nil) {
        guard !tornDown else { return }
        defer { pointerShrink.moved(to: p) }
        followed = p
        if let move {
            guard move != followedMove else { return }
            followedMove = move
        }
        // Keep one geometry target through both legs. Re-evaluate the pointer once it settles.
        if model.activityControlsHidden {
            closeTask?.cancel()
            closeTask = nil
            if let openingZone, !openingZone.contains(p) {
                openTask?.cancel()
                self.openingZone = nil
                restPoint = nil
            }
            NotchSwipes.shared.set(nil, for: self)
            panel.ignoresMouseEvents = true
            return
        }
        // Where three fingers are the notch's, kept up to date as it opens and closes.
        NotchSwipes.shared.set(swipeZone, for: self)
        // Dragged, it stays as the drag has it, wherever the pointer goes.
        if dragging {
            closeTask?.cancel()
            closeTask = nil
            return
        }
        // So does a level as its slider's dragged.
        if showsLevel, LevelActivity.shared.isPressed { return }
        // Locked with no camera, it's up out of sight, and stays there (see `locked`).
        if locked, !model.hasCamera {
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            return
        }
        if fullScreen, !model.hasCamera, followMenuBar(p) { return }
        let button = alertButton(at: p)
        if model.hoveredButton != button { model.hoveredButton = button }
        // Set only when it changes: each setting redraws the whole notch, and this runs on every move
        // of the pointer, anywhere on the screen (2026-12-20: the notch lagged through a call).
        let pressed = alertPress.highlight(over: button, alert: model.alert?.id)
        if model.pressedAlertButton != pressed { model.pressedAlertButton = pressed }
        // On the closed notch or its bubble once the arrow touches it, as the pointer starts shrinking.
        let touch = model.state == .open ? (notch: false, bubble: false) : touching(at: p)
        // On a level's slider, as on a button of an alert's.
        let onSlider = levelSlider(at: p)
        // The pointer brought to a level holds it, as it does macOS's banner; one resting there as it came doesn't. Where
        // the notch opens under the pointer, or is to open again after it, only on its slider.
        onLevel =
            showsLevel && touch.notch && (onLevel || hypot(p.x - levelRest.x, p.y - levelRest.y) > Self.restTremble)
            && (onSlider || !Opening.current.onHover && reopening == nil)
        menuTitles?.pointerMoved(to: p, onNotch: touch.notch || touch.bubble || model.state == .open && openZone.contains(p))
        switch model.state {
        case .closed, .peek:
            let onBubble = button == nil && !onSlider && touch.bubble
            if onBubble != model.bubbleHovered { hoverBubble(onBubble, at: p) }
            let onNotch = button == nil && !onSlider && !onBubble && touch.notch
            // The outline swells under the pointer, leaning toward it, the notch's or the bubble's,
            // even with nothing to open (the user, 2026-12-07: "the notch should follow").
            model.hover(at: onNotch && model.swells ? IslandSwell.place(of: p, in: restingRect, rightToLeft: Self.readsRightToLeft) : nil)
            model.hoverBubble(at: onBubble ? bubbleZone.map { IslandSwell.place(of: p, in: $0, rightToLeft: Self.readsRightToLeft) } : nil)
            if button != nil || onSlider {
                // On a done timer's button, or a level's slider, the notch stays as it is, so a click there is the button's.
                openTask?.cancel()
            } else if onBubble {
                // The bubble's own: the notch beside it stays as it is.
                openOnRest(at: p)
            } else if onNotch {
                if model.state == .closed, !holdUntilExit { peek() }
                openOnRest(at: p)
            } else {
                holdUntilExit = false
                if model.state == .peek { settle(at: p) }
            }
        case .open:
            // The open notch takes no notice of the pointer.
            model.hover(at: nil)
            model.hoverBubble(at: nil)
            pageTurnZone = pageTurnZone.flatMap { Self.pageNavigationZone(from: $0, to: openZone, pointer: p) }
            // Once the pointer has been on it, it closes as usual when the pointer leaves.
            if openZone.contains(p) { holds.subtract([.keyboard, .touch, .presented]) }
            // Share's picker over it holds it open too, as a menu from it does.
            if Tray.shared.sharing || openZone.contains(p) || pageTurnZone != nil {
                closeTask?.cancel()
                closeTask = nil
            } else if let wait = closesAfter {
                if closeTask == nil { scheduleClose(after: wait) }
            } else {
                closeTask?.cancel()
                closeTask = nil
            }
        }
        // Only swallow clicks while the pointer is actually on the notch, or while a finger holds it
        // open, with no pointer on it.
        if !model.pressed {
            let capture =
                (model.state == .open ? interactiveZone.contains(p) : touch.notch || touch.bubble)
                || (model.state == .open && holds.contains(.touch))
            if panel.ignoresMouseEvents == capture { panel.ignoresMouseEvents = !capture }
        }
        // With the pointer on the tray, new copies wait, so its row doesn't move under it.
        Tray.shared.hold(model.state == .open && model.page == .tray && openZone.contains(p), for: self)
    }

    /// The pointer onto a bubble beside the notch, or off it: it swells, as the notch does (see
    /// `pointerMoved`). Only a click opens it, to what it shows.
    private func hoverBubble(_ on: Bool, at p: CGPoint) {
        if on, model.state == .peek { settle(at: p) }
        openTask?.cancel()
        restPoint = nil
        model.bubbleHovered = on
        if on {
            Self.arrivalTap()
            startPolling()
        } else if model.state == .closed {
            stopPolling()
        }
    }

    /// The button of a timer that's done, or Low Battery's, in the closed notch, at a point on the
    /// screen.
    private func alertButton(at p: CGPoint) -> AlertButton? {
        guard !model.activityControlsHidden, !locked, model.alert?.tall == true, model.state != .open, let view = panel.contentView else { return nil }
        let local = view.convert(panel.convertPoint(fromScreen: p), from: nil)
        let inNotch = CGPoint(x: local.x, y: local.y - Layout.pastTop)
        return model.alertButtons.first { $0.value.contains(inNotch) }?.key
    }

    /// Whether a level shows here, whose slider takes its own clicks though the notch is closed. Not over the lock
    /// screen, where nothing of the notch's does.
    private var showsLevel: Bool { model.alert?.kind == .level && model.state != .open && !locked }

    /// Whether what's announced may have a control of macOS's own, which takes its own clicks as well.
    private var showsMacControl: Bool { model.alert?.kind.hasMacControl == true && model.state != .open && !locked }

    /// Whether a point on the screen is on that slider.
    private func levelSlider(at p: CGPoint) -> Bool {
        guard showsLevel, !model.activityControlsHidden, let view = panel.contentView else { return false }
        return onControl(view.convert(panel.convertPoint(fromScreen: p), from: nil))
    }

    /// Whether a point in the notch's window is on a control that shows.
    private func onControl(_ point: CGPoint) -> Bool {
        // In the notch's own points, which start below the strip past the top.
        let inNotch = CGPoint(x: point.x, y: point.y - Layout.pastTop)
        return model.controlFrames.contains { $0.contains(inNotch) }
    }

    func clicked(outsideAt p: CGPoint) {
        guard !holds.contains(.sound), !holds.contains(.tour) || closesOnClick else { return }
        // On Siri's panel, the click is Siri's; anywhere else, Siri's turn is over too.
        if holds.contains(.siri) {
            if SiriPanel.frame?.contains(p) == true { return }
            siriDone(closing: false)
        }
        if model.state == .open, !rect(for: .open).contains(p) { close(holdUntilExit: false) }
        if model.state != .open, !interactiveZone.contains(p) { forgetPlace() }
    }

    /// A click in one of Glance's own windows, such as Settings, at a point on the screen, which
    /// the watch on other apps' clicks never hears. Off the notch, it closes it as a click in
    /// another app does (see `clickIsOutside`).
    func clicked(inGlance window: NSWindow?, at p: CGPoint) {
        if closesOnClick, window is TourPanel { return }
        let look = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil
        let outside = Self.clickIsOutside(
            in: window, own: [panel, touchTarget].compactMap { $0 }, menuUp: holds.contains(.menu), sharing: Tray.shared.sharing,
            quickLook: look?.isVisible == true ? look : nil)
        if outside { clicked(outsideAt: p) }
    }

    /// Whether a click in one of Glance's own windows is outside the notch. Its own window and
    /// touch target take their clicks themselves (see `press` and `tapped`), and what it keeps open
    /// takes its own: a menu opened from it, Share's picker over the tray, Quick Look showing the
    /// tray's items. Anywhere else, Settings or another notch included, is outside.
    static func clickIsOutside(in window: NSWindow?, own: [NSWindow], menuUp: Bool, sharing: Bool, quickLook: NSWindow?) -> Bool {
        if let window, own.contains(where: { $0 === window }) { return false }
        if menuUp || sharing { return false }
        if let window, let quickLook, window === quickLook { return false }
        return true
    }

    /// Pressing the closed notch gives back its swell's width, and letting go opens it, at a point on
    /// the screen. A click outside the open notch closes it, and so does a tap in its window's margin,
    /// which takes them while a finger holds it open.
    private func press(at p: CGPoint) {
        guard !holds.contains(.sound), !model.activityControlsHidden else {
            Self.clicks.notice(
                "Press ignored: Sound open \(self.holds.contains(.sound), privacy: .public), folding \(self.model.activityFolded, privacy: .public), opening \(self.model.activityOpening, privacy: .public)"
            )
            return
        }
        // A done timer's buttons, in the closed notch, are buttons of their own.
        alertPress.begin(on: alertButton(at: p), alert: model.alert?.id)
        model.pressedAlertButton = alertPress.highlight(over: alertButton(at: p), alert: model.alert?.id)
        if alertPress.isActive { return }
        pressBeganClosed = model.state != .open
        if !pressBeganClosed, !openZone.contains(p) { return close(holdUntilExit: false) }
        // From here it may turn into a drag. A bubble has only its click.
        if !model.bubbleHovered { dragFrom = p }
        // A click on the tray, off its items, lets go of any chosen ones, as in Finder.
        if !pressBeganClosed, model.page == .tray { Tray.shared.deselect() }
        guard pressBeganClosed else { return }
        let opening = Opening.current
        // With two activities, a press isn't a pointer coming to rest.
        if model.detached != nil {
            openTask?.cancel()
            restPoint = nil
        }
        if model.bubbleHovered {
            model.pressBubble(true)
        } else {
            model.press(true)
        }
        // With a hold delay, the notch opens while the button is still down.
        if opening.onClick, opening.clickDelay > 0 {
            scheduleOpen(after: opening.clickDelay, byClick: true)
        }
    }

    /// The button held on the notch itself and moved, with a mouse or the trackpad clicked: as a
    /// finger dragged on it (see `panned`), no longer a click.
    private func dragged(to p: CGPoint) {
        guard let from = dragFrom, !model.activityControlsHidden, !locked else { return }
        let defaults = UserDefaults.standard
        if !dragging {
            guard hypot(p.x - from.x, p.y - from.y) > Self.dragSlop,
                defaults.bool(forKey: Preferences.swipeToOpen) || defaults.bool(forKey: Preferences.swipeToSkip)
            else { return }
            dragging = true
            dragSpeed = 0
            openTask?.cancel()
            model.press(false)
            swipeBegan()
        }
        dragFrom = p
        // Sideways the way the page reads, as with a scroll; down is positive.
        let across = Self.readsRightToLeft ? from.x - p.x : p.x - from.x
        let down = from.y - p.y
        timeRow(by: across)
        swipeMoved(down: down, right: across, scroll: CGPoint(x: across, y: down), turnsPages: false)
    }

    /// How fast what may take the tray's row along goes.
    private func timeRow(by across: CGFloat) {
        let passed = max(Date.now.timeIntervalSince(dragTold), 1 / 240)
        dragTold = .now
        if passed < 0.1 { dragSpeed += (across / passed - dragSpeed) * 0.5 }
    }

    /// How far the button goes before it's dragging, as AppKit's own drags start.
    private static let dragSlop: CGFloat = 3

    /// The drag let go of; whether there was one.
    private func endDrag() -> Bool {
        defer { (dragFrom, dragging, pressBeganClosed) = (nil, false, dragging ? false : pressBeganClosed) }
        guard dragging else { return false }
        if overRow, scrollAxis == .horizontal { letRowGo() }
        swipeEnded()
        return true
    }

    private func release(at p: CGPoint) {
        if endDrag() { return }
        guard !model.activityControlsHidden else {
            openTask?.cancel()
            openingZone = nil
            _ = alertPress.end(over: nil, alert: model.alert?.id)
            model.pressedAlertButton = nil
            model.pressBubble(false)
            model.press(false)
            pressBeganClosed = false
            return
        }
        if alertPress.isActive {
            let button = alertPress.end(over: alertButton(at: p), alert: model.alert?.id)
            model.pressedAlertButton = nil
            if let button { perform(button) }
            return
        }
        guard pressBeganClosed else { return }
        let onBubble = model.bubblePressed
        if onBubble {
            model.pressBubble(false)
        } else {
            model.press(false)
        }
        let opening = Opening.current
        if opening.clickDelay > 0 {
            // Let go before a hold delay ran out: no open.
            if model.state != .open { openTask?.cancel() }
        } else if opening.onClick, onBubble ? bubbleZone?.contains(p) == true || touching(at: p).bubble : interactiveZone.contains(p) || touching(at: p).notch {
            open(byClick: true)
        } else {
            Self.clicks.notice("Release opened nothing: on click \(opening.onClick, privacy: .public), on the notch \(self.interactiveZone.contains(p), privacy: .public)")
        }
    }

    /// A done timer's button, or Low Battery's, in the closed notch, clicked or tapped.
    private func perform(_ button: AlertButton) {
        guard !model.activityControlsHidden else { return }
        switch button {
        case .again: ClockActivity.shared.repeatTimer()
        case .stop: ClockActivity.shared.stopRing()
        case .accept: CallWatch.shared.accept()
        case .decline: CallWatch.shared.decline()
        case .snooze: AlarmActivity.shared.perform(.snooze, expectedID: model.alarm?.alarm.id)
        case .alarmStop: AlarmActivity.shared.perform(.stop, expectedID: model.alarm?.alarm.id)
        case .lowPower:
            LowPowerMode.shared.toggle()
        }
        model.hoveredButton = nil
    }

    // MARK: Touch

    /// Whether this display takes a finger, and so has a touch target.
    private var takesTouch: Bool { touchTarget != nil }

    /// A tap with a finger, at a point on the screen: as a click, whether the notch opens on a click
    /// or not, a finger having no other way to open it. A bubble opens to what it shows; a done
    /// timer's buttons are pressed; off the open notch, in its window's margin, it closes.
    private func tapped(at p: CGPoint) {
        guard !model.activityControlsHidden, !locked else { return }
        if let button = alertButton(at: p) { return perform(button) }
        guard model.state != .open else {
            if !openZone.contains(p) { close(holdUntilExit: false) }
            return
        }
        guard !tucked else { return }
        model.bubbleHovered = bubbleZone?.contains(p) == true
        open()
    }

    /// A finger dragged on the notch, as two fingers on the trackpad: pushed up, it closes, or its
    /// live activity goes; sideways, the song changes, or the tray's row scrolls, gliding on as it's
    /// let go; pulled down, it opens. Two fingers sideways on the open notch turn the page, as three
    /// do on the trackpad, where three on the display are the system's.
    private func panned(_ pan: NSPanGestureRecognizer) {
        guard !model.activityControlsHidden, !locked else {
            if pan.state == .ended || pan.state == .cancelled { swipeEnded() }
            return
        }
        guard #available(macOS 27, *) else { return }
        // In the notch's flipped points: down is positive.
        let dragged = pan.translation(in: pan.view)
        pan.setTranslation(.zero, in: pan.view)
        // Sideways the way the page reads, as with a scroll.
        let moved = CGPoint(x: Self.readsRightToLeft ? -dragged.x : dragged.x, y: dragged.y)
        if pan.state == .began { swipeBegan() }
        // Two fingers going sideways turn the page; up or down, they're as one.
        let sideways = scrollAxis.map { $0 == .horizontal } ?? (abs(moved.x) > abs(moved.y))
        let pages = turnsPages(pan.minimumNumberOfTouches > 1 && sideways)
        switch pan.state {
        case .began, .changed:
            // A finger takes the row and the song along with it, as natural scrolling does.
            swipeMoved(down: moved.y, right: moved.x, scroll: moved, turnsPages: pages)
        case .ended, .cancelled:
            if model.state == .open, model.page == .tray, scrollAxis == .horizontal, !pages {
                let speed = pan.velocity(in: pan.view).x
                glideTray(at: Self.readsRightToLeft ? -speed : speed)
            }
            swipeEnded()
        default:
            break
        }
    }

    /// Held still before it's let go, the row stays where it is.
    private func letRowGo() {
        glideTray(at: Date.now.timeIntervalSince(dragTold) < 0.08 ? dragSpeed : 0)
    }

    /// The tray's row let go of by a finger: it glides on as far as the finger's speed carries it,
    /// and stops within its ends.
    private func glideTray(at velocity: CGFloat) {
        let target = min(max(model.trayScroll - velocity * 0.3, 0), trayReach)
        withAnimation(.smooth(duration: 0.5)) { model.trayScroll = target }
    }

    /// Over the closed notch, as it is now; out of the way while it's open, when its own window takes
    /// the touches, while it's tucked away in full screen, and once it's taken down (see `tearDown`).
    private func placeTouchTarget() {
        guard let touchTarget else { return }
        guard model.state != .open, !model.activityControlsHidden, !tucked, touchWatch != nil else { return touchTarget.orderOut(nil) }
        let zone = interactiveZone
        if touchTarget.frame != zone { touchTarget.setFrame(zone, display: false) }
        if !touchTarget.isVisible { touchTarget.orderFrontRegardless() }
    }

    // MARK: Transitions

    private func peek() {
        model.peek()
        NotchSwipes.shared.start()
        Self.arrivalTap()
        startPolling()
        let opening = Opening.current
        let announcement = model.alert.flatMap { model.collapsed ? nil : $0 }
        // Back on one that's still extended: it stays as long again.
        lingerTask?.cancel()
        if model.alertExtended, let announcement { Activities.shared.keep(announcement.kind, for: announcement.seconds) }
        let outcome = Self.hoverOutcome(
            onHover: opening.onHover, buttonHeld: Opening.buttonHeld(), announcement: announcement != nil,
            extendable: announcement.map { Self.extendedWing(for: $0, closed: model.closedSize) != nil || model.announced != nil } ?? false,
            twoActivities: model.detached != nil)
        // Opening extends an announcement that has an extended view, or opens to what it's of (see
        // `open`). With nothing to open, it only swells.
        if outcome != .swell, opensOnHover { scheduleOpen(after: opening.hoverDelay) }
    }

    /// The pointer coming onto the closed notch or its bubble, with `Haptic feedback` on: one light
    /// tap, as it swells, whether hovering opens it or not. Not with a button held, which is a
    /// window or a file being dragged past. AppKit hands it to the window server with no check of
    /// which app is in front; the trackpad drops it only without a finger on it.
    private static func arrivalTap() {
        guard !Opening.buttonHeld() else { return }
        Opening.tap()
    }

    /// What the pointer coming to rest on the closed notch leads to.
    enum HoverOutcome: Equatable { case swell, open, extend }

    /// What the pointer on the closed notch does, the same for every live activity, by **Open with**
    /// (the user, 2026-12-03: "ANY live activity is click to open or hover to open, like the
    /// settings"). With `Click`, it only swells, whatever shows. Otherwise, after the hover delay,
    /// the notch opens, or an announcement with an extended view, a device or a Focus, extends; one
    /// without stays as it is, and the notch opens once it's over (see `show`). With the button held,
    /// something's being dragged: a window, which shouldn't open the notch, or something for the
    /// tray, which opens it as it comes over (see `dragEntered`). With two activities showing, it
    /// waits for the pointer to stop (see `openOnRest`).
    nonisolated static func hoverOutcome(onHover: Bool, buttonHeld: Bool, announcement: Bool, extendable: Bool, twoActivities: Bool) -> HoverOutcome {
        guard onHover, !buttonHeld else { return .swell }
        if announcement { return extendable ? .extend : .swell }
        return twoActivities ? .swell : .open
    }

    /// With two activities showing, either opens only once the pointer has stopped on it, so a pointer
    /// passing over them opens neither: any move that's more than a tremble starts the wait over.
    private func openOnRest(at p: CGPoint) {
        let opening = Opening.current
        guard model.detached != nil, !holdUntilExit, opening.onHover, NSEvent.pressedMouseButtons & 1 == 0 else { return }
        if let restPoint, hypot(p.x - restPoint.x, p.y - restPoint.y) < Self.restTremble { return }
        restPoint = p
        scheduleOpen(after: opening.hoverDelay + Self.restTime)
    }

    /// How wide each wing is for an announcement's extended view, for one that has one: a device
    /// arriving or running low says what it is, a Focus changing its name. It extends only clicked, or
    /// with the pointer on it when the notch opens on hover, as every live activity's extended view
    /// does, never by itself (the user, 2026-11-28: the extended view "is a view for when the user
    /// clicks/hovers on the notch"; 2026-12-16, of AirPods running low: "shows in line and on hover
    /// expands").
    static func extendedWing(for alert: NotchAlert, closed: CGSize) -> CGFloat? {
        if !alert.tall, alert.kind != .charging, let wing = MacAlerts.openWing(for: alert, restingHeight: closed.height, closedWidth: closed.width) {
            return wing
        }
        return switch alert.content {
        case .device: ExpandedDeviceLayout.wing(name: alert.name ?? "", restingHeight: closed.height, closedWidth: closed.width)
        case .status where alert.kind == .focus: FocusExtendedView.wing(restingHeight: closed.height, closedWidth: closed.width)
        default: nil
        }
    }

    /// An announcement with an extended view extends, clicked or under the pointer as **Open with**
    /// allows, and stays as long again.
    private func extend(_ alert: NotchAlert) {
        guard let wing = Self.extendedWing(for: alert, closed: model.closedSize) else { return }
        model.alertExtendedWing = wing
        lingerTask?.cancel()
        model.extend()
        Activities.shared.keep(alert.kind, for: alert.seconds)
        // Extended by a finger, with no pointer on it, it goes back as one the pointer has left.
        startPolling()
    }

    /// The pointer has left an extended announcement: it stays so for `lingers`, or, extended by the
    /// pointer, not at all, then goes back beside the camera for a moment, as it came, and goes.
    private func linger(_ alert: NotchAlert) {
        let wait = openedByHover ? Self.grace : Self.lingers
        Activities.shared.keep(alert.kind, for: wait + Self.compactAgain)
        lingerTask?.cancel()
        lingerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled, self.model.alert?.id == alert.id, self.model.state == .closed else { return }
            self.model.unextend()
        }
    }

    /// An announcement folds away when the notch is opened anyway, from a click or a shortcut, and
    /// the notch opens only once it has, as the Dynamic Island finishes one activity's motion before
    /// the next. One with buttons, as a rung timer, stays for them.
    private func foldAnnouncement() {
        guard let alert = model.alert, !alert.tall, model.state != .open else { return }
        Activities.shared.dismiss(alert.kind)
    }

    private func scheduleOpen(after delay: Double, byClick: Bool = false) {
        openTask?.cancel()
        let target = model.activityFolded ? openZone : interactiveZone
        openingZone = target
        openTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            self.openingZone = nil
            // Nor under a menu of its own, which the pointer goes to through the notch.
            guard target.contains(NSEvent.mouseLocation), RunLoop.main.currentMode != .eventTracking else { return }
            self.open(byClick: byClick, byHover: !byClick)
        }
    }

    private func settle(at p: CGPoint) {
        openTask?.cancel()
        restPoint = nil
        model.settle()
        model.hoverBubble(at: nil)
        stopPolling()
        if model.alertExtended, let alert = model.alert { linger(alert) }
    }

    /// Opens on the player, unless told otherwise; for something dragged to it, with its places to
    /// drop. An announcement folds away first, unless it's to go with the opening, for fingers
    /// already pulling the notch down, which a wait would leave stretching it.
    private func open(on asked: NotchPage = .player, forDrop: Bool = false, byClick: Bool = false, byHover: Bool = false) {
        guard model.state != .open else { return }
        cameFrom = nil
        // On the lock screen, nothing opens, a click included (see `locked`).
        guard !locked else {
            if byClick { Self.clicks.notice("Click on the lock screen: nothing opens") }
            return
        }
        // Closed for a moment: what's announced goes, and it opens back to where it was, but for what has
        // a view of its own to open to.
        if !forDrop, !holds.contains(.keyboard), reopening != nil, let alert = model.alert, !alert.stays, model.announced == nil,
            Self.extendedWing(for: alert, closed: model.closedSize) == nil
        {
            if byClick {
                reopening?.holds.insert(.clicked)
                Self.clicks.notice("Back to where it was, on a click")
            }
            return Activities.shared.dismiss(alert.kind)
        }
        // An announcement with an extended view opens to that, as clicking any live activity opens
        // its own; the keyboard still opens the player.
        if !forDrop, !holds.contains(.keyboard), let alert = model.alert, !model.collapsed,
            Self.extendedWing(for: alert, closed: model.closedSize) != nil
        {
            if byClick { Self.clicks.notice("Extending an announcement on a click: \(String(describing: alert.kind), privacy: .public)") }
            openedByHover = byHover
            if !model.alertExtended { extend(alert) }
            return
        }
        // With no song and no live activity, there's no player to open to: the tray instead, or
        // nothing, as the Dynamic Island has nothing to expand with nothing going on. A paused song
        // gone from the notch opens to the tray too, from a click or the pointer; its shortcut still
        // opens the player.
        // A lesson of the tour is on the page it asked for.
        let paused = !holds.contains(.keyboard) && songOutOfSight && !touring
        // It opens to what was clicked, as the Dynamic Island expands it: a bubble's own activity, or the
        // notch's; a timer to its own view, music to the player.
        let expansion = forDrop || holds.contains(.keyboard) ? nil : model.expansion(fromBubble: model.bubbleHovered)
        guard let page = Self.openingPage(asked, forDrop: forDrop, playerEmpty: playerEmpty && expansion == nil, paused: paused, trayOn: Tray.isOn) else {
            Self.clicks.notice(
                "Nothing to open: song \(self.nowPlaying.hasMedia, privacy: .public), playing \(self.nowPlaying.isPlaying, privacy: .public), activities \(self.model.activities.count, privacy: .public)"
            )
            return
        }
        reopening = nil
        // Dismissing the announcement and choosing the open destination share one housing fold. Opened to
        // what it's of, the notch grows out of it instead.
        let fromAnnouncement = model.announced != nil && expansion == model.announced
        if !forDrop, !fromAnnouncement { foldAnnouncement() }
        // The screen recording's countdown has nothing to open to, as on the iPhone.
        if !forDrop, model.opensToNothing(fromBubble: model.bubbleHovered) {
            Self.clicks.notice("Opens to nothing: a recording's countdown")
            return
        }
        // At the bench, it opens only to what's being tried, never to the player, unless what's tried
        // is announced, which is what opening is tried against.
        if !ActivityBench.opensToPlayer, expansion == nil {
            Self.clicks.notice("Bench: not opening to the player")
            return
        }
        if byClick { Self.clicks.notice("Opening to \(String(describing: page), privacy: .public) on a click, playing \(self.nowPlaying.isPlaying, privacy: .public)") }
        // A timer that's done has been seen: it's no longer said.
        ClockActivity.shared.dismissRing()
        // On a display that takes a finger, with the pointer elsewhere and not from the keyboard, a
        // finger opened it.
        if takesTouch, !forDrop, !holds.contains(.keyboard), !interactiveZone.contains(NSEvent.mouseLocation) {
            holds.insert(.touch)
        }
        openTask?.cancel()
        restPoint = nil
        closeTask?.cancel()
        closeTask = nil
        popTask?.cancel()
        // Closed, nothing of either page shows: the page is simply set.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            // What an announcement folded away for shows in the open notch.
            if model.alert == nil { model.change(\.switching, to: false) }
            if model.chosenLayout != PlayerLayout.current {
                relayoutTask?.cancel()
                model.use(PlayerLayout.current)
            }
            model.change(\.alertExtended, to: false)
            // A new song announced ahead of its place opens its player as the bubble it goes back to
            // would.
            model.change(\.openedFromBubble, to: (model.bubbleHovered && model.detached != nil) || (page == .player && expansion == nil && model.songAnnouncedAhead))
            model.change(\.bubbleHovered, to: false)
            model.change(\.expanded, to: page == .player ? expansion : nil)
            model.change(\.page, to: page)
            model.change(\.pageStretch, to: 0)
            if !forDrop {
                model.change(\.dropping, to: false)
                model.change(\.dropTarget, to: nil)
            }
        }
        // Opened with a click, the player and the tray stay open until a click outside them, as the
        // Mac's island does (see `closesAfter`).
        openedByHover = byHover
        if byClick { stayOpen() }
        if touring, !rehearses { holds.insert(.tour) }
        openMerging(ending: fromAnnouncement)
        if fromAnnouncement { Activities.shared.dismiss(.control) }
        startPolling()
        // Accessibility may have been allowed since.
        NotchSwipes.shared.start()
    }

    /// What opening the notch shows: the page asked for; the tray in place of a player with nothing in
    /// it, or nothing with the tray off too; the tray in place of a paused song's player once its
    /// live activity has left the notch, the player hidden behind it rather than gone, so with the
    /// tray off it's the player (the user, 2026-12-03).
    nonisolated static func openingPage(_ asked: NotchPage, forDrop: Bool, playerEmpty: Bool, paused: Bool = false, trayOn: Bool) -> NotchPage? {
        guard asked == .player, !forDrop else { return asked }
        if playerEmpty { return trayOn ? .tray : nil }
        return paused && trayOn ? .tray : asked
    }

    /// Nothing for the player to show: no song, and no live activity it would open to or show. App Control,
    /// there all day, isn't one: its own view is opened from it.
    private var playerEmpty: Bool { Self.playerEmpty(hasMedia: nowPlaying.hasMedia, activities: model.activities) }

    nonisolated static func playerEmpty(hasMedia: Bool, activities: [NotchModel.Activity]) -> Bool {
        !hasMedia && activities.allSatisfy { $0 == .music || $0 == .control }
    }

    /// A song that isn't playing, with nothing in the closed notch: its live activity folds away a
    /// moment after a pause, and a click there then isn't on the song (the user, 2026-12-03: "song
    /// is paused and when I click the notch it still opens the player").
    private var songOutOfSight: Bool {
        Self.songOutOfSight(playing: nowPlaying.isPlaying, activities: model.activities)
    }

    nonisolated static func songOutOfSight(playing: Bool, activities: [NotchModel.Activity]) -> Bool {
        !playing && activities.isEmpty
    }

    /// Whether hovering the closed notch leads anywhere: with an empty player and the tray off,
    /// there's nothing to open, unless an announcement is showing, or App Control. It still swells under
    /// the pointer and gives under a click, as the Mac's own island does with nothing going on.
    private var opensOnHover: Bool { !playerEmpty || Tray.isOn || model.alert != nil || model.activities.first == .control }

    /// Whether the open notch can turn to a page: never to an empty player.
    private func canTurn(to page: NotchPage) -> Bool { page != .player || !playerEmpty }

    /// A page's shortcut: opens the notch on that page, switches to it if the notch is open on the
    /// other, or closes the notch if it's already showing it. With nothing for the player to show,
    /// its shortcut does nothing. While something announced has buttons, as a call ringing or a timer
    /// that's done, the player's shortcut goes to them first; pressed again, it opens the player.
    func toggleFromKeyboard(_ page: NotchPage) {
        guard page == .player || Tray.isOn, ActivityBench.scene == nil else { return }
        if page == .player, model.focusedAlertButton == nil, !tucked, !locked, let first = announcedButtons.first {
            focus(on: Self.readsRightToLeft ? announcedButtons.last ?? first : first)
            takeKeys()
            return
        }
        if model.focusedAlertButton != nil {
            model.focusedAlertButton = nil
            // The keys stay with what opens now; with nothing to open, they go back.
            if page == .player, playerEmpty { return giveBackKeys() }
        }
        turnFromKeyboard(to: page)
    }

    /// Shortcuts' Open Player and Open Tray: as the page's keyboard shortcut, but for a notch already
    /// showing it, which stays open.
    func openForShortcuts(_ page: NotchPage) throws(GlanceActionError) {
        guard page == .player || Tray.isOn else { throw .trayOff }
        guard !tucked, !locked, ActivityBench.scene == nil else { throw .notchAway }
        if model.state == .open, model.page == page { return }
        guard page == .tray || !playerEmpty else { throw .playerEmpty }
        turnFromKeyboard(to: page)
    }

    private func turnFromKeyboard(to page: NotchPage) {
        if page == .player, playerEmpty, !(model.state == .open && model.page == .player) { return }
        if model.state == .open {
            guard model.page != page else { return close(holdUntilExit: false) }
            turn(to: page)
            takeKeys()
            return
        }
        guard !tucked, !locked else { return }
        holds.insert(.keyboard)
        open(on: page)
        takeKeys()
    }

    // MARK: The keyboard

    private var lookWatch: AnyCancellable?
    private var focusWatch: AnyCancellable?
    private var soundTurned = Date.distantPast

    /// The buttons of what's announced in the closed notch, from left to right, while it can be
    /// pressed.
    private var announcedButtons: [AlertButton] {
        guard !model.activityControlsHidden, model.alert?.tall == true, model.state != .open else { return [] }
        return model.alertButtons.sorted { $0.value.minX < $1.value.minX }.map(\.key)
    }

    /// The ring goes to a button of what's announced, its name said to VoiceOver.
    private func focus(on button: AlertButton) {
        model.focusedAlertButton = button
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: button.spoken, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        // Over, or pressed, it takes the ring with it, and the keyboard goes back where it was.
        focusWatch = model.$focusedAlertButton.dropFirst().filter { $0 == nil }.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.model.focusedAlertButton == nil, self.model.state != .open else { return }
                    self.giveBackKeys()
                }
            }
    }

    /// A key typed with the ring on an announcement's buttons.
    private func typed(_ event: NSEvent, on button: AlertButton) -> Bool {
        let shift = event.modifierFlags.contains(.shift)
        switch AlertButton.typed(
            key: Int(event.keyCode), shift: shift, on: button, among: announcedButtons, rightToLeft: Self.readsRightToLeft)
        {
        case .moved(let next): focus(on: next)
        case .pressed: perform(button)
        case .left: giveBackKeys()
        case .none: return false
        }
        return true
    }

    /// The notch takes the keyboard, and every key typed comes to it, ahead of Glance's menus, so
    /// ⌘Q or ⌘H can't quit or hide it from there. Never on the lock screen, whose password field
    /// keeps it.
    private func takeKeys() {
        guard !hasKeys, !locked else { return }
        hasKeys = true
        panel.takesKeys = true
        panel.makeKey()
        keyWatch = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            let used = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.hasKeys, event.window === self.panel else { return false }
                // Native menus own their keys until tracking ends.
                guard !self.holds.contains(.menu), !self.holds.contains(.sound) else { return false }
                // A click goes where it's aimed, and the ring goes.
                guard event.type == .keyDown else {
                    self.model.keys.clear()
                    return false
                }
                if !self.typed(event) { NSSound.beep() }
                return true
            }
            return used ? nil : event
        }
    }

    /// Back to the window that had the keyboard before the notch took it.
    private func giveBackKeys() {
        guard hasKeys else { return }
        hasKeys = false
        model.keys.clear()
        focusWatch = nil
        if model.focusedAlertButton != nil { model.focusedAlertButton = nil }
        if let keyWatch { NSEvent.removeMonitor(keyWatch) }
        keyWatch = nil
        lookWatch = nil
        let wasKey = panel.isKeyWindow
        panel.takesKeys = false
        if wasKey, panel.isVisible {
            // A window can't hand the keyboard to another app's. Out of sight for an instant and
            // back, the notch lets it go back to where it was.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        // Quick Look brought Glance to the front; with no window of its own up, the app that was in
        // front before comes back. The tour's card is one: the keyboard goes back to its buttons.
        // Not while Share's picker, which needs Glance in front, is up.
        if NSApp.isActive, !Tray.shared.sharing, !NSApp.windows.contains(where: { $0.isVisible && (!($0 is NSPanel) || $0 is TourPanel) }) {
            NSApp.deactivate()
        }
    }

    /// The keyboard went elsewhere, as to a window clicked or an app switched to: the notch's turn
    /// is over. Quick Look, showing the tray's items, only borrows it, and gives it back as it goes.
    private func lostKeys() {
        guard hasKeys else { return }
        // Asked a moment later, once the keyboard has landed.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.hasKeys, !self.panel.isKeyWindow else { return }
                if QLPreviewPanel.sharedPreviewPanelExists(), let look = QLPreviewPanel.shared(), look.isVisible {
                    self.lookWatch = NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: look)
                        .sink { [weak self] _ in
                            DispatchQueue.main.async { MainActor.assumeIsolated { self?.quickLookDone() } }
                        }
                    return
                }
                if self.holds.contains(.menu) || self.holds.contains(.sound) { return }
                self.giveBackKeys()
                // Siri, asked from its menu, took it: the notch stays for Siri to see.
                if self.askedSiri() { return }
                // Share's picker took it: the notch stays under it.
                if self.model.state == .open, !Tray.shared.sharing { self.close(holdUntilExit: false) }
                if self.model.state != .open { self.forgetPlace() }
            }
        }
    }

    private func quickLookDone() {
        guard hasKeys else { return }
        lookWatch = nil
        let look = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil
        if look?.isVisible != true, NSApp.isActive, model.state == .open {
            panel.makeKey()
        } else {
            giveBackKeys()
        }
    }

    /// A key typed while the notch has the keyboard: Escape closes it. On the player, Tab goes from
    /// control to control, Space or Return presses the one it's on, and otherwise Space plays or
    /// pauses and the arrows go to the song before or after, or through the song on the progress
    /// bar; up and down go to a live activity's own view, or from line to line of the lyrics, or turn
    /// the sound up and down on Sound Output. On the tray, the arrows choose an item (with Shift, a run of them), Space shows the
    /// chosen ones in Quick Look, Return pastes them, ⌘C copies them, ⌘A chooses everything, ⌘Delete removes
    /// them, and ⌘Z brings back what was last removed. Returns whether the notch had a use for the
    /// key.
    private func typed(_ event: NSEvent) -> Bool {
        if let button = model.focusedAlertButton { return typed(event, on: button) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command), shift = flags.contains(.shift)
        let code = Int(event.keyCode)
        // ⌘ and a letter, wherever the letter is on this keyboard.
        let letter = command ? event.charactersIgnoringModifiers?.lowercased() : nil
        if (code == kVK_Escape && !command) || letter == "w" {
            close(holdUntilExit: false)
            return true
        }
        // Closed for a moment, as for a level: what a key would act on isn't in sight.
        if reopening != nil, model.state != .open { return true }
        if model.activityControlsHidden {
            // Navigation can replace the destination; hidden controls cannot perform actions.
            if !command, flags.isDisjoint(with: [.control, .option]), model.page == .player {
                if code == kVK_UpArrow { return showActivity(by: -1) }
                if code == kVK_DownArrow { return showActivity(by: 1) }
            }
            return true
        }
        guard model.page == .tray else {
            guard !command, flags.isDisjoint(with: [.control, .option]) else { return false }
            return typedOnPlayer(key: code, shift: shift)
        }
        let tray = Tray.shared
        // The tray's row runs the way people read, and its arrows with it. The player's don't turn
        // round: its buttons and progress run left to right in every language.
        let key = Self.readingOrder(code, rightToLeft: Self.readsRightToLeft)
        switch (key, letter) {
        case (kVK_LeftArrow, nil), (kVK_RightArrow, nil):
            guard let id = tray.move(by: key == kVK_LeftArrow ? -1 : 1, extending: shift) else { return false }
            reveal(id)
        case (kVK_Space, nil) where Date.now.timeIntervalSince(typedAt) < Self.typingPause:
            // Partway through typing a name, as in Finder, a space is part of it.
            return choose(typing: event)
        case (kVK_Space, nil):
            let urls = tray.files(of: tray.chosen)
            guard !urls.isEmpty else { return false }
            TrayQuickLook.shared.show(urls)
        case (kVK_Return, nil), (kVK_ANSI_KeypadEnter, nil):
            guard !tray.chosen.isEmpty else { return false }
            tray.paste(tray.chosen)
        case (_, "c"):
            guard !tray.chosen.isEmpty else { return false }
            tray.copy(tray.chosen)
        case (_, "a"):
            tray.choose(all: tray.items)
        case (_, "z"):
            // What was last taken out comes back, chosen, in sight.
            guard let first = tray.undoRemove().first else { return false }
            reveal(first)
        case (kVK_Delete, _) where command, (kVK_ForwardDelete, _) where command:
            guard !tray.chosen.isEmpty else { return false }
            tray.remove(Set(tray.chosen.map(\.id)))
        default:
            return choose(typing: event)
        }
        return true
    }

    /// Glance's language reads right to left, so the notch's contents are mirrored.
    static var readsRightToLeft: Bool { NSApp.userInterfaceLayoutDirection == .rightToLeft }

    /// An arrow key as what it means on the tray's row: where it runs right to left, the left arrow
    /// is the one going on through it.
    nonisolated static func readingOrder(_ key: Int, rightToLeft: Bool) -> Int {
        guard rightToLeft else { return key }
        switch key {
        case kVK_LeftArrow: return kVK_RightArrow
        case kVK_RightArrow: return kVK_LeftArrow
        default: return key
        }
    }

    /// The buttons of the activity's own view that's open.
    private var activityControls: [PlayerControl]? {
        switch model.expanded {
        case .timer, .stopwatch: [.activityFirst, .activitySecond]
        case .call:
            model.call.map { ExpandedCallView.controls(for: $0, microphoneAvailable: CallMicrophone.canMute, sourceAvailable: $0.sourceURL != nil) } ?? []
        case .airdrop: model.airdrop?.asking == true ? [.activityFirst, .activitySecond] : model.airdrop?.offersStop == true ? [.activityFirst] : []
        case .alarm: model.alarm.map(AlarmActivityView.controls(for:)) ?? []
        case .recognition: model.recognition.map(MusicRecognitionActivityView.controls(for:)) ?? []
        case .shortcut: model.shortcut.map(ShortcutRunView.controls(for:)) ?? []
        case .voiceMemo: [.activityFirst]
        case .screenSharing: AppRowIcons.controls(among: model.screenSharing?.apps.count ?? 0)
        case .control: AppRowIcons.controls(among: model.control?.apps.count ?? 0)
        // Saving, never saved and unavailable saved files have no action to focus.
        case .screenRecording:
            {
                if case .saving = model.screenRecording { return [] }
                if case .notSaved = model.screenRecording { return [] }
                if case .saved = model.screenRecording, !ScreenRecordingWatch.shared.canOpenSaved { return [] }
                return [.activityFirst]
            }()
        case .music, nil: nil
        }
    }

    /// Up or down: from the player to each live activity's own view, the ring on its first button,
    /// and on back to the player.
    private func showActivity(by step: Int) -> Bool {
        let views: [NotchModel.Activity?] = [nil] + model.openableActivities.filter { $0 != .music }
        guard views.count > 1, let place = views.firstIndex(of: model.expanded) else { return false }
        let next = views[(place + step + views.count) % views.count]
        model.keys.clear()
        model.changeActivityPresentation(animation: NotchMotion.expand) { model.expanded = next }
        if next != nil, let first = activityControls?.first { model.keys.focus(on: first) }
        return true
    }

    /// Up or down on Sound Output: the sound of the app playing, by a tenth, said to VoiceOver. Music's
    /// and Spotify's own volume is read afresh first, unless it's only just been turned.
    private func turnSound(by step: Double) -> Bool {
        let volume = AppVolume.shared
        guard volume.canChange else { return false }
        let turning = Date.now.timeIntervalSince(soundTurned) < 2
        soundTurned = .now
        Task {
            if !turning { await volume.refresh() }
            volume.set(volume.level + step)
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: String(localized: "Volume \(Int((volume.level * 100).rounded())) percent"), .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        return true
    }

    /// A key on the player: the ring moves and presses by itself, and the rest is the song's.
    private func typedOnPlayer(key: Int, shift: Bool) -> Bool {
        let step = PlayerKeys.seekStep
        switch model.keys.typed(key: key, shift: shift, hasMedia: nowPlaying.hasMedia, activity: activityControls) {
        case .moved, .pressed: break
        case .louder: return turnSound(by: 0.1)
        case .quieter: return turnSound(by: -0.1)
        case .activityBefore: return showActivity(by: -1)
        case .activityAfter: return showActivity(by: 1)
        case .playPause: nowPlaying.togglePlayPause()
        case .previous: nowPlaying.previous()
        case .next: nowPlaying.next()
        case .seekBack: nowPlaying.seek(to: max(nowPlaying.position(at: .now) - step, 0))
        case .seekAhead: nowPlaying.seek(to: min(nowPlaying.position(at: .now) + step, nowPlaying.duration))
        case .none: return false
        }
        return true
    }

    /// A name typed in the tray, as in a Finder window: each letter typed soon after the last adds
    /// to it, and the first item whose name starts with it is chosen, in sight.
    private func choose(typing event: NSEvent) -> Bool {
        // Not ⌘ or Control keys, nor the arrows, function keys, Tab, Return or Delete.
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .function]), let characters = event.characters,
            !characters.isEmpty, characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
        else { return false }
        let now = Date.now
        typedName = now.timeIntervalSince(typedAt) < Self.typingPause ? typedName + characters : characters
        typedAt = now
        if let id = Tray.shared.first(named: typedName) {
            Tray.shared.choose(id)
            reveal(id)
        }
        return true
    }

    /// Longer than this between letters, and a new name is being typed.
    static let typingPause: TimeInterval = 1

    /// The tray's row scrolled, if it must be, so the item the keyboard is on shows whole.
    private func reveal(_ id: UUID) {
        let tray = Tray.shared
        guard let index = tray.items.firstIndex(where: { $0.id == id }) else { return }
        let width = model.trayWidth
        let start = CGFloat(index) * (Shelf.tile.width + Shelf.spacing)
        let end = start + Shelf.tile.width + Shelf.inset * 2
        var scroll = model.trayScroll
        if start < scroll { scroll = start }
        if end > scroll + width { scroll = end - width }
        scroll = min(max(scroll, 0), trayReach)
        guard scroll != model.trayScroll else { return }
        withAnimation(.smooth(duration: 0.3)) { model.trayScroll = scroll }
    }

    private func close(holdUntilExit hold: Bool, intoHousing: Bool = false) {
        reopening = nil
        pageTurnZone = nil
        cameFrom = nil
        giveBackKeys()
        // A menu's hold lasts until the menu is gone (see `menuClosed`).
        holds.subtract([.keyboard, .touch, .drag, .clicked, .tour])
        siriDone(closing: false)
        watchEscape(false)
        // The places to drop stay as the notch closes, rather than the tray showing on its way
        // out; once it's shut, they go.
        if model.dropping { clearDropOnceClosed() }
        model.dropTarget = nil
        Tray.shared.deselect()
        NotchSwipes.shared.set(nil, for: self)
        openTask?.cancel()
        closeTask?.cancel()
        closeTask = nil
        holdUntilExit = hold
        model.close(intoHousing: intoHousing)
        stopPolling()
        pointerMoved(to: NSEvent.mouseLocation)
    }

    /// Opened with a click: the player and the tray stay open with the pointer away, until a click
    /// outside, a swipe up or Escape.
    private func stayOpen() {
        holds.insert(.clicked)
        watchEscape(true)
    }

    private func watchEscape(_ on: Bool) {
        if on, escapeWatch == nil, NotchSwipes.isGlance {
            escapeWatch = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == UInt16(kVK_Escape) else { return }
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard self.model.state == .open else { return self.forgetPlace() }
                    guard self.holds.contains(.clicked) else { return }
                    self.close(holdUntilExit: false)
                }
            }
        } else if !on, let escapeWatch {
            NSEvent.removeMonitor(escapeWatch)
            self.escapeWatch = nil
        }
    }

    /// A right click on the notch or a circle: macOS's own menu for the Live Activity there (see `NotchMenu`). On an
    /// announcement, the tray or nothing at all, it's for those hidden, and the menu bar.
    private func menu() -> NSMenu? {
        guard !touring, !locked, !model.activityControlsHidden, !holds.contains(.sound) else { return nil }
        openTask?.cancel()
        restPoint = nil
        let clicked: NotchModel.Activity? =
            if model.alert != nil {
                nil
            } else if model.state == .open {
                model.page == .tray ? nil : model.expanded ?? (model.activity ? .music : nil)
            } else {
                model.bubbleHovered ? model.detached : model.activities.first
            }
        let player = musicSource.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.map(SystemNotices.name)
        let hidden = HiddenActivities.shared.list.map { ($0, $0 == .music ? player ?? model.name(of: $0) : model.name(of: $0)) }
        return NotchMenu.make(for: clicked.flatMap { NotchMenu.canHide($0, in: model) ? $0 : nil }, hidden: hidden) { [weak self] choice in
            switch choice {
            case .hide(let activity):
                if self?.model.state == .open { self?.close(holdUntilExit: true) }
                HiddenActivities.shared.hide(activity)
            case .show(let activity): HiddenActivities.shared.show(activity)
            case .settings: NSWorkspace.shared.open(NotchMenu.settings)
            }
        }
    }

    private func follow(hidden list: [NotchModel.Activity]) {
        guard !touring, model.hidden != Set(list) else { return }
        let music = model.hidden.contains(.music) != list.contains(.music)
        model.changeActivityPresentation(animation: list.count > model.hidden.count ? IslandMotion.fold : IslandMotion.open) { model.hidden = Set(list) }
        if music { showActivity(nowPlaying.isPlaying, immediately: true) }
    }

    /// A menu opened while the pointer is in the open notch was opened from it.
    private func menuOpened() {
        guard model.state == .open, hasKeys || openZone.contains(NSEvent.mouseLocation) else { return }
        holds.insert(.menu)
        menuChose = false
        closeTask?.cancel()
        closeTask = nil
    }

    /// With the menu gone, the notch closes as usual if the pointer is no longer on it, unless Siri
    /// was asked from the menu. Gone with nothing chosen in it, the menu may have closed on a question
    /// typed in its Ask Siri field, so the notch waits a moment for Siri's panel.
    private func menuClosed() {
        guard holds.remove(.menu) != nil else { return }
        menuEnded = .now
        if !askedSiri(), !menuChose { awaitSiri() }
        pointerMoved(to: NSEvent.mouseLocation)
    }

    /// Something chosen in a menu: if it's the notch's, the menu didn't close on Siri, so the notch
    /// stops waiting for Siri's panel, which hasn't come.
    private func menuItemChosen() {
        if holds.contains(.menu) { menuChose = true }
        guard holds.contains(.siri), !siriSeen, Date.now.timeIntervalSince(menuEnded) < SiriPanel.comingUp else { return }
        siriDone(closing: false)
        pointerMoved(to: NSEvent.mouseLocation)
    }

    // MARK: Siri

    /// Ask Siri, chosen in one of the notch's menus (macOS 27 puts it in every menu): Siri looks at
    /// what's on the screen where it was asked, so the notch stays open under Siri's panel until the
    /// panel goes, another app comes to the front, or a click lands outside them both. Whether Siri
    /// has taken over, from its panel or from its app in front, a moment after the menu closed.
    private func askedSiri() -> Bool {
        guard model.state == .open, !holds.contains(.siri),
            SiriPanel.askedFromMenu(menuUp: holds.contains(.menu), menuEnded: menuEnded),
            SiriPanel.isSiri(NSWorkspace.shared.frontmostApplication) || SiriPanel.frame != nil
        else { return holds.contains(.siri) }
        holdForSiri(waiting: SiriPanel.afterMenu)
        return true
    }

    /// The menu closed with nothing chosen: the notch stays a moment, in case it was a question for
    /// Siri, whose panel comes up just after (see `SiriPanel`).
    private func awaitSiri() {
        guard model.state == .open, !holds.contains(.siri) else { return }
        holdForSiri(waiting: SiriPanel.comingUp)
    }

    /// The notch stays open for Siri, waiting `wait` seconds for its panel if it isn't up yet, then
    /// as long as it is.
    private func holdForSiri(waiting wait: TimeInterval) {
        holds.insert(.siri)
        closeTask?.cancel()
        closeTask = nil
        siriSeen = SiriPanel.frame != nil
        watchSiri(every: siriSeen ? 0.5 : 0.1, waiting: wait)
        siriFronts = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    guard let self, !SiriPanel.isSiri(app), app?.processIdentifier != getpid() else { return }
                    self.siriDone(closing: true)
                }
            }
    }

    /// Siri's panel looked for every `interval` seconds: often until it's up, `wait` seconds at most,
    /// then every half second, to see it go.
    private func watchSiri(every interval: TimeInterval, waiting wait: TimeInterval) {
        siriWatch?.invalidate()
        let started = Date.now
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if SiriPanel.frame != nil {
                    guard !self.siriSeen else { return }
                    self.siriSeen = true
                    self.watchSiri(every: 0.5, waiting: 0)
                } else if self.siriSeen || Date.now.timeIntervalSince(started) > wait {
                    // Its panel has gone, or never came.
                    self.siriDone(closing: true)
                }
            }
        }
        timer.tolerance = interval / 5
        RunLoop.main.add(timer, forMode: .common)
        siriWatch = timer
    }

    /// Siri's turn is over: the notch closes, as it would have when the keyboard went to Siri,
    /// unless the pointer is on it.
    private func siriDone(closing: Bool) {
        guard holds.remove(.siri) != nil else { return }
        siriWatch?.invalidate()
        siriWatch = nil
        siriFronts = nil
        siriSeen = false
        guard closing, model.state == .open else { return }
        if openZone.contains(NSEvent.mouseLocation) {
            pointerMoved(to: NSEvent.mouseLocation)
        } else {
            close(holdUntilExit: false)
        }
    }

    /// How long a live activity stays expanded once the pointer has left it, before it goes back
    /// beside the camera by itself; the pointer back on it, the time starts over (the user,
    /// 2026-12-16: "after a certain time it collapses into inline for all", three seconds).
    nonisolated static let lingers = 3.0
    /// How long an announcement then shows beside the camera before it goes.
    nonisolated static let compactAgain = 1.5
    /// A short grace period so grazing the edge doesn't snap the notch shut.
    nonisolated static let grace = 0.28

    /// How long the open notch stays open with the pointer away, in seconds; nil for until it's closed.
    /// Opened by the pointer resting on it, whatever it shows goes as the pointer does (the user,
    /// 2026-12-20: "the hover to open should also close when no longer hovering"). Otherwise a live
    /// activity's own view goes back beside the camera after `lingers`; clicked open, the player and
    /// the tray stay (the user, 2026-12-16), and so does whatever a menu, the keyboard, a finger or
    /// what needs the user holds open.
    nonisolated static func closesAfter(held: Bool, clicked: Bool, hovered: Bool, showing spot: NotchSpot) -> Double? {
        if held { return nil }
        if hovered, !clicked { return grace }
        if case .activity = spot { return lingers }
        if clicked { return nil }
        return spot == .player ? lingers : grace
    }

    private var closesAfter: Double? {
        Self.closesAfter(
            held: !holds.subtracting([.clicked]).isEmpty, clicked: holds.contains(.clicked), hovered: openedByHover, showing: model.spot)
    }

    private func scheduleClose(after wait: Double) {
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.closeTask = nil
            guard self.closesAfter != nil else { return }
            self.close(holdUntilExit: false)
        }
    }

    // MARK: Dropping in the tray

    /// A drag from another app carrying something for the tray: once it comes near the notch and
    /// rests there a moment, as a folder springs open under a dragged file, the notch opens on the
    /// tray to take it. The pointer needn't reach the notch, where the top edge would bring up
    /// Mission Control, nor click it; a drag passing by, or anywhere else on the screen, leaves it
    /// be. Taken away, or let go somewhere else, and the notch closes again.
    func dragMoved(to p: CGPoint, carrying: Bool) {
        let near = rect(for: .open).insetBy(dx: -Self.dropReach, dy: -Self.dropReach)
        if carrying, near.contains(p) {
            guard !holds.contains(.drag), dropDwell == nil, !tucked, Tray.isOn else { return }
            dropDwell = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.25))
                guard let self, !Task.isCancelled else { return }
                self.dropDwell = nil
                self.openForDrop()
            }
            return
        }
        dropDwell?.cancel()
        dropDwell = nil
        // A little further out before it closes again, so its edge doesn't flicker.
        if holds.contains(.drag), !carrying || !near.insetBy(dx: -40, dy: -40).contains(p) {
            holds.remove(.drag)
            // Let go on the notch itself, with nothing dropped: it stays, and shows the tray.
            if !carrying, model.dropping, model.state == .open, openZone.contains(p) {
                withAnimation(.smooth(duration: 0.3)) { model.dropping = false }
            }
            // Closed now unless the pointer is on it, its places to drop still in it as it goes.
            pointerMoved(to: p)
        }
    }

    /// The places to drop go once the notch has shut, without a fade: closing, it never shows the
    /// tray behind them on its way out.
    private func clearDropOnceClosed() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.45))
            guard let self, self.model.state == .closed, !self.holds.contains(.drag) else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                self.model.dropping = false
                self.model.dropTarget = nil
            }
        }
    }

    /// How far around the open notch a drag for the tray opens it.
    static let dropReach: CGFloat = 80

    private func openForDrop() {
        holds.insert(.drag)
        withAnimation(.smooth(duration: 0.3)) {
            model.dropping = true
            model.trayScroll = 0
        }
        if model.state != .open { open(on: .tray, forDrop: true) } else { turn(to: .tray) }
    }

    /// Something dragged over the notch, at a point in the window's own (flipped) points. From
    /// another app, the notch opens on the tray with its two places to drop: the tray, and
    /// AirDrop. Dragged out of the tray, it's on its way elsewhere: the notch takes nothing back.
    private func dragMoved(_ pasteboard: NSPasteboard, at point: CGPoint, own: Bool) -> NSDragOperation {
        guard Tray.isOn, !tucked, !own, !model.activityControlsHidden else { return [] }
        let target = dropTarget(at: point)
        if model.dropTarget != target {
            withAnimation(.smooth(duration: 0.25)) { model.dropTarget = target }
            if target == .airDrop { Opening.tap(.alignment) }
        }
        guard Tray.accepts(pasteboard) else { return [] }
        // Back to the row, with a place at its front for the drop.
        if !model.dropping {
            withAnimation(.smooth(duration: 0.3)) {
                model.dropping = true
                model.trayScroll = 0
            }
        }
        if model.state != .open {
            open(on: .tray, forDrop: true)
        } else if model.page != .tray {
            turn(to: .tray)
        }
        return .copy
    }

    /// The place to drop the drag is over, at a point in the window's own (flipped) points.
    private func dropTarget(at point: CGPoint) -> DropTarget? {
        guard model.state == .open, !model.activityControlsHidden, model.page == .tray else { return nil }
        return Self.dropTarget(at: CGPoint(x: point.x, y: point.y - Layout.pastTop), keep: model.keepFrame, airDrop: model.airDropFrame)
    }

    /// Which place to drop a drag is over, if either, in the notch's own points: lit only while the
    /// pointer is over it, with a little room around each, as a target is easy to hit.
    nonisolated static func dropTarget(at point: CGPoint, keep: CGRect?, airDrop: CGRect?) -> DropTarget? {
        if let airDrop, airDrop.insetBy(dx: -6, dy: -6).contains(point) { return .airDrop }
        if let keep, keep.insetBy(dx: -6, dy: -6).contains(point) { return .keep }
        return nil
    }

    /// The drag left the notch's window. Its places to drop stay: near the notch, for the drop; going
    /// away, they close with the notch (see `close`).
    private func dragExited() {
        if model.dropTarget != nil { withAnimation(.smooth(duration: 0.25)) { model.dropTarget = nil } }
    }

    /// Onto AirDrop's place: sent, as soon as a device is picked. Anywhere else on the notch: kept in
    /// the tray.
    private func dropped(_ pasteboard: NSPasteboard, at point: CGPoint, own: Bool) -> Bool {
        guard !own, !model.activityControlsHidden else { return false }
        let onWell = dropTarget(at: point) == .airDrop
        withAnimation(.smooth(duration: 0.3)) {
            model.dropping = false
            model.dropTarget = nil
        }
        if onWell {
            let items = Self.shareable(from: pasteboard)
            guard !items.isEmpty else { return false }
            Tray.shared.airDrop(items)
            return true
        }
        let taken = Tray.shared.drop(pasteboard)
        if taken { Opening.tap() }
        return taken
    }

    /// What a drag carries, as AirDrop takes it: files, or else links, or else text.
    private static func shareable(from pasteboard: NSPasteboard) -> [Any] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return urls
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty { return urls }
        return (pasteboard.readObjects(forClasses: [NSString.self]) as? [String]) ?? []
    }

    // MARK: Scroll: pull down to open, push up to dismiss, swipe sideways to skip

    private func scrolled(_ event: NSEvent) {
        guard !model.activityControlsHidden, !locked, !NotchSwipes.shared.isTheirs(event, onceSure: overRow) else {
            if event.phase == .ended || event.phase == .cancelled { swipeEnded() }
            return
        }
        // Over the lyrics, a scroll goes through them, and never closes or collapses the notch: from
        // the middle of the gap between the player and the lyrics to the notch's right edge (the
        // user, 2026-12-10). Shift still turns the pages. Decided as each gesture starts, so a swipe
        // that wanders across keeps doing what it started doing.
        if event.momentumPhase.isEmpty, event.phase == .began || event.phase == .mayBegin || event.phase.isEmpty {
            scrollingLyrics = !event.modifierFlags.contains(.shift) && overLyrics(NSEvent.mouseLocation)
        }
        if scrollingLyrics {
            guard model.state == .open, model.showsLyrics else {
                scrollingLyrics = false
                return
            }
            model.lyricsScroll.move(by: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas)
            return
        }
        // Which way the notch goes, from the scroll as every app sees it, so it follows how scrolling
        // goes for whoever uses this Mac: natural or not, a trackpad or a mouse, or turned around by
        // another app. Against what scrolls: with the fingers when scrolling isn't natural, against
        // them when it is (the user, 2026-12-05). Positive is down, or right.
        let down = -event.scrollingDeltaY
        // Sideways the way the page reads: to the right in a language read left to right.
        let sideways = Self.readsRightToLeft ? -event.scrollingDeltaX : event.scrollingDeltaX
        let right = -sideways
        let onTray = model.state == .open && model.page == .tray
        // A swipe on the tray let go: the row glides on, and settles within its ends.
        guard event.momentumPhase.isEmpty else {
            guard trayGliding, onTray else { return }
            glideCheck?.cancel()
            scrollTray(by: sideways)
            // Gliding past an end, it bounces back rather than running on.
            let past = model.trayScroll < -24 || model.trayScroll > trayReach + 24
            if past || event.momentumPhase == .ended || event.momentumPhase == .cancelled {
                trayGliding = false
                settleTray()
            }
            return
        }
        // Scrolling with Shift held goes sideways along the pages, as Shift makes any scroll go
        // sideways: on toward the tray, which is to the right, or back toward the player and the live
        // activities' own views.
        let switches = turnsPages(event.modifierFlags.contains(.shift))
        // A mouse's wheel on a tray with more than fits scrolls its row, as a wheel scrolls any row on
        // a Mac: down or with Shift, toward its end; up, back. A notch at a time, gliding there.
        if overRow, event.phase.isEmpty {
            let along = sideways != 0 ? sideways : event.scrollingDeltaY
            return wheelTray(by: along * (event.hasPreciseScrollingDeltas ? 1 : 24), switches: switches)
        }
        // A wheel, a notch at a time.
        if switches, event.phase.isEmpty {
            let along = right != 0 ? right : down
            if along != 0 { turnPage(by: Self.pageStep(along)) }
            return
        }

        if event.phase.isEmpty {
            // A wheel mouse: each click is a decisive flick. Where the notch has nowhere to go, it
            // gives and bounces back.
            guard UserDefaults.standard.bool(forKey: Preferences.swipeToOpen) else { return }
            let went = down > 0 ? pulledDown() : down < 0 && pushedUp()
            if !went { flicked(down: down, right: right) }
            return
        }

        switch event.phase {
        case .began, .mayBegin, .changed:
            if event.phase != .changed { swipeBegan() }
            guard down != 0 || right != 0 else { return }
            scrollAxis = slide.read(right: right, down: down, overRow: overRow && !switches, at: event.timestamp)
            let scroll = CGPoint(x: sideways, y: event.scrollingDeltaY)
            swipeMoved(down: down, right: right, scroll: scroll, turnsPages: switches)
        default:
            if overRow, slide.whole == .horizontal, !switches {
                // Let go: it glides on if the fingers were still moving; if they'd stopped, it
                // just settles.
                trayGliding = true
                glideCheck?.cancel()
                glideCheck = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(120))
                    guard let self, !Task.isCancelled, self.trayGliding else { return }
                    self.trayGliding = false
                    self.settleTray()
                }
            }
            swipeEnded()
        }
    }

    /// Two fingers with the pointer off the notch, for the lesson that teaches them: only the way it's taught, as
    /// whatever is under the pointer scrolls too. Whether the pointer is where they'd count.
    func scrolled(awayWith event: NSEvent, at p: CGPoint) -> Bool {
        guard let lessonSwipe, screenFrame.contains(p) else { return false }
        guard event.momentumPhase.isEmpty, !model.activityControlsHidden, !locked, !NotchSwipes.shared.isTheirs(event) else { return true }
        let sideways = Self.readsRightToLeft ? -event.scrollingDeltaX : event.scrollingDeltaX, down = -event.scrollingDeltaY, right = -sideways
        switch event.phase {
        // Closed by it, the rest of it does nothing more.
        case .began, .mayBegin: awaySwipe = model.state == .open ? (.zero, nil) : nil
        case .changed:
            guard var swipe = awaySwipe else { break }
            swipe.gone = CGPoint(x: swipe.gone.x + right, y: swipe.gone.y + down)
            let across = abs(swipe.gone.x), along = abs(swipe.gone.y)
            if swipe.counts == nil, across + along > 4 {
                swipe.counts =
                    switch lessonSwipe {
                    case .songs: across > along
                    case .close: along > across
                    case .pages: turnsPages(event.modifierFlags.contains(.shift))
                    }
                if swipe.counts == true {
                    swipeBegan()
                    scrollAxis = across > along ? .horizontal : .vertical
                }
            }
            awaySwipe = swipe
            guard swipe.counts == true, model.state == .open else { break }
            swipeMoved(
                down: lessonSwipe == .songs ? 0 : down, right: lessonSwipe == .close ? 0 : right, scroll: .zero, turnsPages: lessonSwipe == .pages)
        default:
            if awaySwipe?.counts == true { swipeEnded() }
            awaySwipe = nil
        }
        return true
    }

    /// Whether the pointer is over the lyrics of the open player, the side they scroll from.
    private func overLyrics(_ point: CGPoint) -> Bool {
        guard model.state == .open, model.showsLyrics, model.spot == .player, openZone.contains(point) else { return false }
        return Self.overLyrics(x: point.x, center: centerX, player: model.openSize.width, lyrics: model.lyricsWidth)
    }

    /// The player and the lyrics sit side by side, centered on the notch; their side begins at the
    /// middle of the gap between them: the player's padding on its right, and the lyrics' inset on
    /// their left.
    nonisolated static func overLyrics(x: CGFloat, center: CGFloat, player: CGFloat, lyrics: CGFloat) -> Bool {
        let left = center - (player + lyrics) / 2
        return x >= left + player + (LyricsView.inset - PlayerLayout.padding) / 2
    }

    /// Whether a swipe goes along the pages, rather than changing songs or scrolling the tray: on
    /// the open notch with more than one page, when asked for, by Shift on the trackpad or two
    /// fingers on the display.
    private func turnsPages(_ asked: Bool) -> Bool {
        asked && model.state == .open && pageRow.count > 1 && UserDefaults.standard.bool(forKey: Preferences.swipeToSwitch)
    }

    /// Fingers down on the notch, two on the trackpad or one on the display: a new swipe.
    private func swipeBegan() {
        pull = 0
        across = 0
        swipe = 0
        pullFired = false
        scrollAxis = nil
        slide = SwipeAxis()
    }

    /// The fingers moved: `down` and `right` the way the notch and its pages go, as `scrolled`
    /// says, or along with a finger on the display; `scroll` as far as the tray's row scrolls under
    /// them, as any row on this Mac does. Their first movement settles which way the swipe goes, but for
    /// two fingers on the trackpad (see `SwipeAxis`).
    private func swipeMoved(down: CGFloat, right: CGFloat, scroll: CGPoint, turnsPages: Bool) {
        if scrollAxis == nil {
            guard abs(down) + abs(right) > 2 else { return }
            scrollAxis = abs(right) > abs(down) ? .horizontal : .vertical
        }
        if turnsPages { return swipedPage(by: scrollAxis == .horizontal ? right : down) }
        // What it does goes one way, but it stretches the way the fingers go: at a slant, both ways.
        pull += down
        across += right
        let defaults = UserDefaults.standard
        if scrollAxis == .horizontal {
            // The row scrolls the way everything else does on this Mac, rather than the notch leaning.
            // With nothing more to scroll to, it has nowhere to go, and leans.
            if overRow {
                stretch(sideways: false)
                return scrollTray(by: scroll.x)
            }
            stretch(sideways: true)
            // Songs change from the player, or the closed notch; never from the tray or a live
            // activity's own view, where the song isn't what shows.
            let skips = defaults.bool(forKey: Preferences.swipeToSkip) && (model.state != .open || model.spot == .player)
            return skips ? swiped(by: right) : ()
        }
        guard defaults.bool(forKey: Preferences.swipeToOpen) else { return }
        // Pushing up on the closed notch, it waits to open on hover: it's being swiped away. Pulled
        // down, it opens, as pushing it up closes it (the user, 2026-12-18: "the same way i can close
        // by sliding my fingers, allow me open with that movement too"; taken out on 2026-12-07).
        if model.state != .open, pull < 0 { openTask?.cancel() }
        if !pullFired, model.state != .open, pull > 40 {
            pullFired = pulledDown()
            // Pulled on from here, it's what opened that's pulled.
            if pullFired { pull = 0 }
        } else if !pullFired, pull < (model.state == .open ? -48 : -30) {
            pullFired = pushedUp()
            if pullFired { return }
        }
        // Closed by this very push, it folds away without a squeeze from what's left of it.
        if pullFired, model.state != .open, pull < 0 { return }
        stretch(sideways: true)
    }

    /// Pulled down while it's closed: it opens, and stays open as from a click. Whether it did: with
    /// nothing to open to, or open already, it has nowhere to go.
    private func pulledDown() -> Bool {
        guard model.state != .open else { return false }
        let extended = model.alertExtended
        open(byClick: true)
        return model.state == .open || model.alertExtended != extended
    }

    /// One flick of a wheel with nowhere to go: the notch gives that way, and bounces back.
    private func flicked(down: CGFloat, right: CGFloat) {
        swipeBegan()
        pull = down == 0 ? 0 : down > 0 ? 60 : -60
        across = right == 0 ? 0 : right > 0 ? 60 : -60
        stretch(sideways: true)
        flickTask?.cancel()
        flickTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled else { return }
            self?.swipeEnded()
        }
    }

    /// The notch, and what's in it a little less, stretches after the fingers, more and more slowly:
    /// down; up, only once it's open, as closed it's against the screen's edge already, and spreads
    /// along it; across, either way, alike on both sides, as it stays centered.
    private func stretch(sideways: Bool) {
        guard !model.activityControlsHidden else { return }
        let open = model.state == .open
        let spread = open ? 0 : -Self.rubberBand(min(pull, 0))
        withAnimation(ToolMotion.tracking) {
            model.stretch = Self.rubberBand(open ? pull : max(pull, 0))
            if sideways { model.lean = Self.sideBand(across) + (across < 0 ? -spread : spread) }
        }
    }

    /// The fingers let go: whatever stretched along with them bounces back to rest.
    private func swipeEnded() {
        pull = 0
        swipe = 0
        scrollAxis = nil
        across = 0
        withAnimation(ToolMotion.release) {
            model.stretch = 0
            model.lean = 0
            model.nudge = 0
            model.pageStretch = 0
        }
    }

    /// A swipe up, as the iPhone's island takes one. What only says something is over ends: a notice
    /// folds away, a timer that's ringing stops, and a result, as no song found, a shortcut that
    /// couldn't finish or a recording saved, goes. What's still going on is put away: open, the notch
    /// closes back to it beside the camera; closed, it steps away for a moment, unless it's a call or a
    /// recording, which stay for as long as they last (the user, 2026-12-14: "if its just an alarm,
    /// terminate the activity", and hide what's "actively still running").
    /// Whether it did anything: with nothing there to go, the notch has nowhere to go either.
    @discardableResult
    private func pushedUp() -> Bool {
        if model.state == .open {
            if case .activity(let shown) = model.spot, Self.isOver(shown, in: model) { end(shown) }
            if model.state == .open { close(holdUntilExit: true) }
            return true
        }
        forgetPlace()
        // The tour's song stays in sight, for what it teaches next.
        guard !touring else { return false }
        if let alert = model.alert {
            if alert.kind == .timerDone { ClockActivity.shared.stopRing() } else { Activities.shared.dismiss(alert.kind) }
        } else if let first = model.activities.first, Self.isOver(first, in: model) {
            end(first)
        } else if let first = model.activities.first, Self.stepsAway(first) {
            dismiss(first)
        } else {
            return false
        }
        // It stays closed until the pointer leaves it and comes back.
        close(holdUntilExit: true)
        return true
    }

    /// Whether a swipe up on the closed notch puts it away for a moment: not a call, a recording or the
    /// screen shared.
    nonisolated static func stepsAway(_ activity: NotchModel.Activity) -> Bool {
        ![.call, .screenRecording, .screenSharing, .voiceMemo, .recognition, .alarm].contains(activity)
    }

    /// Whether what a live activity shows is over, only saying how it went: music recognition's
    /// result, a shortcut that's done, stopped or couldn't finish, or a recording saved or not. A
    /// swipe up ends it.
    static func isOver(_ activity: NotchModel.Activity, in model: NotchModel) -> Bool {
        switch activity {
        case .recognition: model.recognition.map { !$0.isWorking } == true
        case .shortcut: model.shortcut.map { !$0.run.state.active } == true
        case .screenRecording: model.screenRecording?.hasEnded == true
        default: false
        }
    }

    /// Ends what's over, as its own Done does.
    private func end(_ activity: NotchModel.Activity) {
        switch activity {
        case .recognition: MusicRecognitionActivity.shared.dismiss()
        case .shortcut: if let id = model.shortcut?.run.id { ShortcutActivity.shared.dismiss(id) }
        case .screenRecording: ScreenRecordingWatch.shared.dismissResult()
        default: break
        }
    }

    /// The pointer's on an announcement, or the keyboard, which waits for it while it has a button.
    var holdsAlert: Bool {
        if model.alert?.kind == .level { return onLevel || showsLevel && LevelActivity.shared.isPressed }
        return model.alert != nil && (model.hoveredButton != nil || model.focusedAlertButton != nil || interactiveZone.contains(NSEvent.mouseLocation))
    }

    /// A live activity swiped away, for a moment: still going, it comes back by itself after
    /// `swipedAway`, and sooner if it changes: music with the next song, or when it plays again; a
    /// timer or the stopwatch when it's started, paused or ended; AirDrop with the next file; a call
    /// when it's answered.
    private func dismiss(_ activity: NotchModel.Activity) {
        model.changeActivityPresentation(animation: IslandMotion.fold) {
            if activity == .music {
                musicDismissed = true
                activityTask?.cancel()
                popTask?.cancel()
                model.activity = false
                model.pop = false
            } else {
                model.dismissed.insert(activity)
                ActivityBench.shared.stopped(activity)
            }
        }
        returns[activity]?.cancel()
        if activity == .alarm {
            returns[activity] = nil
            return
        }
        returns[activity] = Task { [weak self] in
            try? await Task.sleep(for: Self.swipedAway)
            guard let self, !Task.isCancelled else { return }
            returns[activity] = nil
            if activity == .music {
                guard musicDismissed else { return }
                musicDismissed = false
                showActivity(nowPlaying.isPlaying, immediately: true)
            } else if model.dismissed.contains(activity) {
                self.model.changeActivityPresentation { _ = self.model.dismissed.remove(activity) }
            }
        }
    }

    /// How long a swiped away live activity stays away while it's still going.
    static let swipedAway: Duration = .seconds(2)
    private var returns: [NotchModel.Activity: Task<Void, Never>] = [:]
    private var flickTask: Task<Void, Never>?

    // MARK: The player and the tray

    /// The widest the tray grows: six items and the next peeking, and never closer than 100
    /// points to either side of the display.
    static func widestTray(on screen: NSScreen) -> CGFloat {
        min(Shelf.peekWidth, screen.frame.width - 200)
    }

    /// Whether a swipe with three fingers or more starting here is the notch's: on it, open or closed.
    func takesSwipe(at p: CGPoint) -> Bool {
        swipeZone?.contains(p) ?? false
    }

    /// Where swipes with three fingers or more are the notch's: all of it, open or closed, but while
    /// it's put away.
    private var swipeZone: CGRect? {
        guard !model.activityControlsHidden, !tucked, !locked, UserDefaults.standard.bool(forKey: Preferences.swipeToSwitch) else { return nil }
        guard model.state == .open else { return interactiveZone }
        return lessonSwipe == .pages ? screenFrame : pageTurnZone ?? openZone
    }

    /// Three fingers or more on the notch. Sideways on the open one, the page follows them, and turns
    /// to the next one along the row past a point on the way; with no other page, or closed, it only
    /// leans. On the tray with more than fits, its row goes along where there's no page that way. Up
    /// and down, it's as with two. Let go, it bounces back into place.
    func swipe(_ motion: NotchSwipes.Motion) {
        guard !model.activityControlsHidden else {
            if case .ended = motion { swipeEnded() }
            return
        }
        switch motion {
        case .began:
            swipeBegan()
            dragSpeed = 0
            // What of it scrolled the row before it was sure.
            if overRow { settleTray() }
        case .moved(let share):
            // Toward the page on the right counts down, as with a scroll.
            let points = Self.scrolled(share) * Self.swipeTravel
            let right = Self.readsRightToLeft ? points : -points
            if takesRow(swipe + right) {
                swipe += right
                timeRow(by: -right)
                return scrollTray(by: -right)
            }
            guard model.state == .open, pageRow.count > 1 else {
                across += right
                return stretch(sideways: true)
            }
            swipedPage(by: right)
        case .movedDown(let share):
            scrollAxis = .vertical
            swipeMoved(down: Self.scrolled(share) * Self.swipeTravel, right: 0, scroll: .zero, turnsPages: false)
        case .ended(let flick):
            // Flicked, without getting that far.
            if !pullFired, model.state == .open, let flick, turnPage(by: Self.flickStep(flick, natural: Self.scrollsNaturally, rightToLeft: Self.readsRightToLeft)) {
                Opening.tap(.alignment)
            } else if takesRow(swipe) {
                letRowGo()
            }
            swipeEnded()
        }
    }

    /// Whether three fingers going this way take the tray's row along: past the last page, they turn none.
    private func takesRow(_ swipe: CGFloat) -> Bool {
        overRow && swipe != 0 && !pullFired && NotchModel.spot(after: model.spot, by: Self.pageStep(swipe), in: pageRow) == nil
    }

    /// How many points a whole three-finger swipe is, on the scale of a scroll's.
    static let swipeTravel: CGFloat = 520

    /// Three fingers go between the pages as two do (the user, 2026-12-05): toward the page on the
    /// right with the fingers going left when scrolling is natural, as a page follows them, going
    /// right when it isn't.
    /// macOS doesn't scroll with three fingers, so no app can turn them around: they go by the
    /// trackpad's own setting.
    nonisolated static func scrolled(_ share: CGFloat, natural: Bool = scrollsNaturally) -> CGFloat {
        natural ? -share : share
    }

    /// Whether this Mac scrolls naturally, as Trackpad settings keep it: on unless it's turned off.
    nonisolated static var scrollsNaturally: Bool {
        UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
    }

    /// Shift and a scroll, or three fingers: the pages move as a page scrolled sideways does, the
    /// way this Mac scrolls, one page a swipe along the row: the live activities' own views, the
    /// player, then the tray to its right. The notch stretches, and what's in it with it, then the
    /// page turns, and it goes on stretching; past either end, it only stretches.
    private func swipedPage(by delta: CGFloat) {
        swipe += delta
        if !pullFired, abs(swipe) > Self.pageTurn, turnPage(by: Self.pageStep(swipe)) {
            pullFired = true
            Opening.tap(.alignment)
        }
        guard !model.activityControlsHidden else { return }
        withAnimation(ToolMotion.tracking) {
            model.pageStretch = abs(Self.pageLean(swipe))
        }
    }

    /// How far a swipe goes before the page turns.
    static let pageTurn: CGFloat = 56

    /// How far the notch has stretched sideways, more and more slowly, up to a limit, as it stretches
    /// when pulled down.
    nonisolated static func pageLean(_ swipe: CGFloat) -> CGFloat {
        (swipe >= 0 ? 1 : -1) * 20 * (1 - 1 / (abs(swipe) * 0.012 + 1))
    }

    /// Which way along the row a sideways swipe or scroll goes, given the way the notch goes, as
    /// `right` says it for a scroll: toward the right, on toward the tray; toward the left, back
    /// toward the live activities' own views, as the tray's own row scrolls.
    nonisolated static func pageStep(_ swipe: CGFloat) -> Int {
        swipe > 0 ? 1 : -1
    }

    /// Which way along the row three fingers flicked go: as they would have gone dragged that far,
    /// the way `Natural scrolling` is set, and mirrored where the notch reads right to left.
    nonisolated static func flickStep(_ flick: Bool, natural: Bool, rightToLeft: Bool) -> Int {
        (natural ? flick : !flick) != rightToLeft ? 1 : -1
    }

    /// The live activity's view a page was turned from since the notch opened, which turning back
    /// comes to again.
    private var cameFrom: NotchModel.Activity?

    /// The open notch's pages, in order: see `NotchModel.pageRow`.
    private var pageRow: [NotchSpot] {
        NotchModel.pageRow(
            opened: cameFrom.flatMap { model.openableActivities.contains($0) ? $0 : nil }, player: nowPlaying.hasMedia || model.activities.contains(.music), tray: Tray.isOn,
            current: model.spot)
    }

    /// One page on along the row, or back; false past either end, where it only stretches.
    @discardableResult
    private func turnPage(by step: Int) -> Bool {
        guard let next = NotchModel.spot(after: model.spot, by: step, in: pageRow) else { return false }
        if case .activity(let shown) = model.spot { cameFrom = shown }
        go(to: next)
        return true
    }

    /// Keep the same open surface while its page and width change.
    private func turn(to page: NotchPage) {
        guard canTurn(to: page) else { return }
        go(to: page == .tray ? .tray : .player)
    }

    private func go(to spot: NotchSpot) {
        let previousZone = pageTurnZone ?? openZone
        closeTask?.cancel()
        closeTask = nil
        // The ring on a button of a live activity's view goes, coming to the view or leaving it.
        let toView = if case .activity = spot { true } else { false }
        if model.spot != spot, toView || model.expanded != nil { model.keys.clear() }
        model.go(to: spot)
        if model.state == .open {
            pageTurnZone = Self.pageNavigationZone(from: previousZone, to: openZone, pointer: NSEvent.mouseLocation)
        }
    }

    /// Preserve the old footprint until the pointer enters the new page or leaves both pages.
    nonisolated static func pageNavigationZone(from original: CGRect, to destination: CGRect, pointer: CGPoint) -> CGRect? {
        guard !destination.contains(pointer), original.contains(pointer) else { return nil }
        return original.union(destination)
    }

    private func scrollTray(by delta: CGFloat) {
        model.slideTray(by: delta, reach: trayReach)
    }

    /// A wheel's notch: the row glides there, never past its ends. With Shift held, scrolling on
    /// past its end toward the player turns back to the page before, as Shift turns the pages
    /// everywhere else; only after a moment there, so a wheel spun along the row stops at its end
    /// first.
    private func wheelTray(by delta: CGFloat, switches: Bool) {
        // Toward the player: back along the row.
        let towardPlayer = delta > 0
        if switches, towardPlayer, abs(model.trayScroll) < 0.5, NotchModel.spot(after: model.spot, by: -1, in: pageRow) != nil {
            if let since = trayEdgeSince, Date.now.timeIntervalSince(since) > Self.edgePause {
                trayEdgeSince = nil
                turnPage(by: -1)
            } else if trayEdgeSince == nil {
                trayEdgeSince = .now
            }
            return
        }
        let target = min(max(model.trayScroll - delta, 0), trayReach)
        trayEdgeSince = switches && towardPlayer && abs(target) < 0.5 ? .now : nil
        guard target != model.trayScroll else { return }
        withAnimation(.smooth(duration: 0.2)) { model.trayScroll = target }
    }

    /// How long a wheel rests at the row's end before scrolling on turns the page.
    private static let edgePause = 0.25

    private func settleTray() {
        model.settleTray(reach: trayReach)
    }

    /// The open tray, with more in its row than fits.
    private var overRow: Bool { model.state == .open && model.page == .tray && trayReach > 0 }

    private var trayReach: CGFloat {
        Shelf.reach(count: model.trayItems, in: model.trayWidth)
    }

    /// Two fingers sideways: left for the next song, right for the previous one, in every language,
    /// as next is on the right in every language. The artwork leans along, then skips.
    private func swiped(by delta: CGFloat) {
        guard nowPlaying.hasMedia, !pullFired else { return }
        swipe += delta
        if abs(swipe) > 56 {
            pullFired = true
            if Self.bringsNextSong(swipe, rightToLeft: Self.readsRightToLeft) { nowPlaying.next() } else { nowPlaying.previous() }
            Opening.tap()
            withAnimation(NotchMotion.spring(response: 0.4, dampingFraction: 0.6)) { model.nudge = 0 }
            return
        }
        let lean = (swipe >= 0 ? 1 : -1) * 14 * (1 - 1 / (abs(swipe) * 0.04 + 1))
        withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.86)) { model.nudge = lean }
    }

    /// Whether a swipe that's gone far enough is toward the next song. Where the notch reads right
    /// to left, a swipe's sign is the other way round, as its pages' and the tray's row are.
    nonisolated static func bringsNextSong(_ swipe: CGFloat, rightToLeft: Bool) -> Bool {
        rightToLeft ? swipe > 0 : swipe < 0
    }

    /// Down, more and more slowly up to a limit; pushed up, less.
    nonisolated static func rubberBand(_ x: CGFloat) -> CGFloat {
        let limit: CGFloat = x >= 0 ? 18 : 10
        return (x >= 0 ? 1 : -1) * limit * (1 - 1 / (abs(x) * 0.45 / limit + 1))
    }

    /// Across, the same way, less: the notch widens on both sides.
    nonisolated static func sideBand(_ x: CGFloat) -> CGFloat {
        let limit: CGFloat = 12
        return (x >= 0 ? 1 : -1) * limit * (1 - 1 / (abs(x) * 0.35 / limit + 1))
    }

    // MARK: Geometry (screen coordinates)

    private var restingRect: CGRect {
        let width = model.restingWidth, height = model.restingHeight
        return CGRect(x: centerX - width / 2, y: topY - height, width: width - model.metrics(for: .closed).fold, height: height)
    }

    private func rect(for state: NotchState) -> CGRect {
        let m = model.metrics(for: state, housingPhase: state != .open)
        return CGRect(x: centerX - m.totalWidth / 2, y: topY - m.height, width: m.totalWidth - m.fold, height: m.height)
    }

    /// Where the pointer counts as "on" the notch, or the bubbles beside it. Reaches slightly past
    /// the top edge.
    private var interactiveZone: CGRect {
        // Up to the top edge, so pushing the pointer to the top finds it. Worked out once: it's
        // asked for on every move of the pointer.
        let rest = restingRect
        var resting = CGRect(x: rest.minX - 4, y: rest.minY - 4, width: rest.width + 8, height: rest.height + 6)
        if let bubbleZone { resting = resting.union(bubbleZone) }
        switch model.state {
        case .closed: return resting
        case .peek: return resting.union(rect(for: .peek))
        case .open:
            let open = rect(for: .open)
            return CGRect(x: open.minX, y: open.minY, width: open.width, height: open.height + 2)
        }
    }

    /// Where the detached activity is, while there's one (see `IslandBubble`), with the same margin
    /// as the notch's, up to the top edge.
    private var bubbleZone: CGRect? {
        guard model.detached != nil else { return nil }
        let h = model.closedSize.height
        let m = model.metrics(for: .closed)
        let out = m.bodyWidth / 2 - m.fold + h * IslandBubble.gap
        // Beside the notch's far end, as people read: to its left, right to left.
        let left = Self.readsRightToLeft ? centerX - out - h : centerX + out
        return CGRect(x: left - 4, y: topY - h - 4, width: h + 8, height: h + 6)
    }

    /// Where the pointer is on the open notch: its body, and nothing round it, neither its shadow
    /// nor the width its top corners flare out to (the user, 2026-12-20: "only hovering the body of
    /// the notch should keep it open"). Up past the top edge, which the pointer can't cross.
    private var openZone: CGRect {
        let open = rect(for: .open), flare = model.metrics(for: .open).flare
        return CGRect(x: open.minX + flare, y: open.minY, width: max(open.width - flare * 2, 0), height: open.height + 8)
    }

    /// What the pointer shrinks into, as they're drawn: the closed notch, swell and all, and the
    /// bubble beside it. Never the open notch, whose buttons it's needed for (see `PointerShrink`), nor
    /// something announced in a view of its own, opened by the pointer or by itself (the user,
    /// 2026-12-19).
    var pointerShapes: [PointerShrink.Shape] {
        guard let targets = pointerTargets else { return [] }
        return (model.restingTall ? [] : [targets.notch]) + (targets.bubble.map { [$0] } ?? [])
    }

    /// The notch's and the bubble's swell as they're drawn, still on their way where they're going:
    /// the pointer leaves the notch at the edge it sees.
    private var drawnOutline = IslandSwell.Drawn()
    private var drawnBubbleOutline = IslandSwell.Drawn()

    private var pointerTargets: (notch: PointerShrink.Shape, bubble: PointerShrink.Shape?)? {
        guard !tornDown, !tucked, model.state != .open, !model.activityControlsHidden else { return nil }
        let m = model.metrics(for: model.state), now = CACurrentMediaTime()
        let swell = drawnOutline.follow(model.outline, at: now), rightToLeft = Self.readsRightToLeft
        // As it's drawn, still on its way where it's going, and slid up through the top edge as it
        // comes and goes.
        let drawn = model.drawn
        let width = drawn.width ?? m.bodyWidth, height = drawn.height ?? m.height, fold = drawn.fold ?? m.fold
        let lift = (drawn.vanish ?? model.vanish) * (model.closedSize.height + 2)
        // Up past the top edge, which the pointer can't go beyond.
        let notch = CGRect(
            x: centerX - width / 2 - (rightToLeft ? swell.trailing : swell.leading), y: topY - height - swell.bottom + lift,
            width: width - fold + swell.across, height: height + swell.bottom + 4)
        let radius = model.corners.radii(forHeight: height, wingEnds: model.wing > 0 ? 1 : 0).bottom
        guard let zone = bubbleZone else { return (PointerShrink.Shape(rect: notch, radius: radius, top: topY), nil) }
        let bubble = drawnBubbleOutline.follow(model.bubbleOutline, at: now), push = swell.trailing / 2 * (rightToLeft ? -1 : 1)
        let h = model.closedSize.height
        let beside = CGRect(
            x: zone.minX + 4 + push - (rightToLeft ? bubble.trailing : bubble.leading), y: topY - h - bubble.bottom + lift,
            width: zone.width - 8 + bubble.across, height: h + bubble.bottom + 4)
        return (PointerShrink.Shape(rect: notch, radius: radius, top: topY), PointerShrink.Shape(rect: beside, radius: h / 2, top: topY))
    }

    /// Whether the arrow at a point touches the closed notch or the bubble beside it, as they're
    /// drawn: the moment it starts shrinking into one is the moment that one swells, and the moment
    /// it leaves, both go back (the user, 2026-12-09).
    private func touching(at p: CGPoint) -> (notch: Bool, bubble: Bool) {
        guard let targets = pointerTargets else { return (false, false) }
        let bubble = targets.bubble.map { pointerShrink.touches(p, [$0]) } ?? false
        return (!bubble && pointerShrink.touches(p, [targets.notch]), bubble)
    }

    // MARK: Helpers

    /// While peeking or open, poll the pointer so leaving is always noticed, even without events.
    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved(to: NSEvent.mouseLocation) }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}

/// A clear, borderless panel that floats above the menu bar. It can't be dragged, and it takes the
/// keyboard only while the notch is opened from it, as Spotlight's window does, without making
/// Glance the app in front.
final class NotchPanel: NSPanel {
    private static let resting = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    private static var isOverCovers = false

    /// Above the covers Glance puts over macOS's banners, while one's up, then back where it was. They
    /// have to be above the banners, which are above the notch, and one comes down over the place the
    /// notch opens in: as a timer ended on 2026-12-19, it hid the notch opening to say so.
    static func overCovers(_ over: Bool) {
        isOverCovers = over
        // Only one that's where the notch goes: a picture's is kept out of sight.
        for case let panel as NotchPanel in NSApp?.windows ?? [] where panel.level == panel.place(overCovers: !over) {
            panel.level = panel.place(overCovers: over)
        }
    }

    /// Under the notch, taking its touches.
    var isTouchTarget = false { didSet { level = place(overCovers: Self.isOverCovers) } }

    private func place(overCovers: Bool) -> NSWindow.Level {
        NSWindow.Level(rawValue: (overCovers ? Cover.level + 2 : Self.resting.rawValue) - (isTouchTarget ? 1 : 0))
    }

    /// Opened with a shortcut: the notch has the keyboard until it closes.
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }

    /// Siri, asked from one of the notch's menus, reads the window the menu came from by its
    /// picture, and AppKit leaves every panel and borderless window out of that, so Siri found
    /// nothing to read (its log, 2026-12-07). The notch is what Siri was asked about (see `SiriPanel`).
    @objc(_skipIntelligenceWindowSnapshot) private func keepsIntelligenceSnapshot() -> Bool { false }

    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = place(overCovers: Self.isOverCovers)
        // Allowed over full-screen apps; the "Hide in full screen" setting folds it there, or with no
        // camera makes it follow the menu bar.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        animationBehavior = .none
        ignoresMouseEvents = true
        // Worked out by AppKit when Tab is pressed. Off, as a panel has it, SwiftUI works the whole
        // order out again on every frame of the notch opening, a sixth of what each one took, and
        // left out every button under the title (2026-12-21).
        autorecalculatesKeyViewLoop = true
    }

    /// Every scroll on the notch, handed to the notch's own handling before AppKit's dispatch: that
    /// dispatch drops the trackpad's momentum, the scroll that carries on after the fingers lift, so
    /// the tray's row stopped dead instead of gliding on. Nothing else in the notch scrolls.
    var onScroll: (@MainActor (NSEvent) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let onScroll { return onScroll(event) }
        if event.type == .gesture { NotchSwipes.shared.given(event) }
        super.sendEvent(event)
    }

    /// Free to slide above the top of the screen when it tucks away in full screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Each time it comes on screen, into the layer that swiping between Spaces leaves in place, so
    /// it stays on the camera rather than sliding off with the desktop it was on.
    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        NotchSpace.add(self)
    }

    override func orderOut(_ sender: Any?) {
        NotchSpace.remove(self)
        super.orderOut(sender)
    }

    /// Private AppKit hook. Liquid Glass renders a flat, frosted fallback in windows that don't look
    /// active, and this panel is never key (so it never steals focus). Claiming the active appearance
    /// regardless of key focus, as AppKit's own glass windows do, gets real glass, refraction included.
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
}

/// Catches every pointer event and touch aimed at the notch, except on the player's controls, which
/// SwiftUI handles. Clicks and taps come with where they landed on the screen.
final class NotchEventView: NSView {
    /// Whether a point (top-left origin, like SwiftUI) is on a control.
    var passesThrough: (@MainActor (CGPoint) -> Bool)?
    var onMouseDown: (@MainActor (CGPoint) -> Void)?
    var onMouseDragged: (@MainActor (CGPoint) -> Void)?
    var onMouseUp: (@MainActor (CGPoint) -> Void)?
    /// The menu for a right click, or for one with Control held.
    var onMenu: (@MainActor () -> NSMenu?)?
    var onScroll: (@MainActor (NSEvent) -> Void)?
    /// With the move's time, or none for the pointer leaving. A move comes twice: from this view's own
    /// tracking area, and passed up by SwiftUI's view in it.
    var onMouseMoved: (@MainActor (TimeInterval?) -> Void)?
    var onTap: (@MainActor (CGPoint) -> Void)?
    /// A finger, or two, dragged on the notch.
    var onPan: (@MainActor (NSPanGestureRecognizer) -> Void)?
    /// Something dragged over the notch, and dropped on it.
    /// With where it is, in this view's points, and whether it came from the tray itself.
    var onDragMoved: (@MainActor (NSPasteboard, CGPoint, Bool) -> NSDragOperation)?
    var onDragExited: (@MainActor () -> Void)?
    var onDrop: (@MainActor (NSPasteboard, CGPoint, Bool) -> Bool)?
    private var dragOperation: NSDragOperation = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        recognizeTouches()
        // A trackpad's too: its window is given them (see `NotchSwipes.given`).
        allowedTouchTypes.insert(.indirect)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        let local = convert(point, from: superview)
        guard passesThrough?(local) == true else { return self }
        // A tray item gets its own clicks, found by where it is. Asked, SwiftUI could answer with
        // a layer over it that isn't even showing, and the click went nowhere, or a right-click to
        // the notch's own menu.
        return tile(at: local) ?? super.hitTest(point)
    }

    /// The tray item, on the page showing, at a point in this view's own points.
    private func tile(at point: CGPoint) -> TileInteractionView? {
        func search(_ view: NSView) -> TileInteractionView? {
            for child in view.subviews.reversed() {
                if let tile = child as? TileInteractionView {
                    if tile.live, tile.convert(tile.bounds, to: self).contains(point) { return tile }
                } else if let found = search(child) {
                    return found
                }
            }
            return nil
        }
        return search(self)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self
            ))
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let menu = menu(for: event) { return NSMenu.popUpContextMenu(menu, with: event, for: self) }
        onMouseDown?(screenPoint(event.locationInWindow))
    }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu?() }
    override func mouseDragged(with event: NSEvent) { onMouseDragged?(screenPoint(event.locationInWindow)) }
    override func mouseUp(with event: NSEvent) { onMouseUp?(screenPoint(event.locationInWindow)) }
    override func scrollWheel(with event: NSEvent) { onScroll?(event) }
    override func mouseMoved(with event: NSEvent) { onMouseMoved?(event.timestamp) }
    override func mouseExited(with event: NSEvent) { onMouseMoved?(nil) }

    private func screenPoint(_ inWindow: CGPoint) -> CGPoint {
        window?.convertPoint(toScreen: inWindow) ?? inWindow
    }

    // MARK: Touch

    /// A tap, a finger dragged, and two fingers dragged, from a display alone: the mouse and the
    /// trackpad keep to the events above, as they always have.
    private func recognizeTouches() {
        guard #available(macOS 27, *) else { return }
        let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped))
        let pan = NSPanGestureRecognizer(target: self, action: #selector(panned))
        pan.maximumNumberOfTouches = 1
        let twoFingers = NSPanGestureRecognizer(target: self, action: #selector(panned))
        twoFingers.minimumNumberOfTouches = 2
        twoFingers.maximumNumberOfTouches = 2
        // No mouse button: a finger alone.
        tap.buttonMask = 0
        pan.buttonMask = 0
        twoFingers.buttonMask = 0
        for recognizer in [tap, pan, twoFingers] {
            recognizer.allowedTouchTypes = .direct
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
    }

    @objc private func tapped(_ tap: NSClickGestureRecognizer) {
        onTap?(screenPoint(convert(tap.location(in: self), to: nil)))
    }

    @objc private func panned(_ pan: NSPanGestureRecognizer) { onPan?(pan) }

    // Drags from the tray itself have a source here; they're on their way out, and only the AirDrop
    // well takes them.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { moved(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { moved(sender) }

    private func moved(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragOperation =
            onDragMoved?(sender.draggingPasteboard, convert(sender.draggingLocation, from: nil), sender.draggingSource is TileInteractionView) ?? []
        return dragOperation
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dragOperation = []
        onDragExited?()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !dragOperation.isEmpty else { return false }
        dragOperation = []
        return onDrop?(sender.draggingPasteboard, convert(sender.draggingLocation, from: nil), sender.draggingSource is TileInteractionView) ?? false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        guard !dragOperation.isEmpty else { return }
        dragOperation = []
        onDragExited?()
    }
}

extension NotchEventView: NSGestureRecognizerDelegate {
    /// Not on the controls, which take a finger themselves, as they do a click; on the tray's items,
    /// only a drag, to scroll the row.
    func gestureRecognizer(_ recognizer: NSGestureRecognizer, shouldReceive touch: NSTouch) -> Bool {
        let point = touch.location(in: self)
        guard passesThrough?(point) == true else { return true }
        return recognizer is NSPanGestureRecognizer && tile(at: point) != nil
    }

    /// On a tray item, a finger going sideways scrolls the row; going down, it drags the item out.
    func gestureRecognizerShouldBegin(_ recognizer: NSGestureRecognizer) -> Bool {
        guard let pan = recognizer as? NSPanGestureRecognizer, tile(at: pan.location(in: self)) != nil else { return true }
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }
}

/// Lets the first click on a control act right away, though the notch's window is never key.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
