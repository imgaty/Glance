//
//  SettingsPreview.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import Combine
import SwiftUI

/// The notch above the Appearance, Player, Tray, Live Activities and Behavior pages: live, in the look of
/// the display chosen in Appearance. One for the window, so it carries on between pages, open; on the
/// Behavior and Live Activities pages it rests closed and works as the real one does.
@MainActor
final class SettingsPreview: ObservableObject {
    /// One model for the life of the window, including when the selected display changes.
    let model: NotchModel
    let scrollClock = ScrollClock()
    /// Read afresh in production; isolated scenes can supply their own opening configuration.
    private let opening: () -> Opening
    private let openingFeedback: (() -> Void)?
    @Published var display: String {
        didSet { followDisplay() }
    }
    /// Another, pictured in its place for a moment.
    @Published var shownDisplay: String? {
        didSet { if shownDisplay != oldValue { followDisplay() } }
    }
    var picturedDisplay: String { shownDisplay ?? display }

    /// Whether it has opened since the window did.
    var revealed = false

    /// The picture has moved along the screen to the menu bar's end, as what it shows is there; and
    /// what has come in there (see `MenuBarEnd`).
    @Published var showsMenuBar = false
    @Published var menuBarActivity: PreviewActivity?

    /// The song the Behavior page's gestures are made on.
    let gestureSong = GestureSong()
    /// The player's two buttons, arranged by hand.
    let carrier = ControlCarrier()
    private var revealTask: Task<Void, Never>?

    /// The display with a notch, if there's one; otherwise the main display.
    static var defaultDisplay: String {
        (NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main)?.notchID ?? ""
    }

    init(opening: @escaping () -> Opening = { .current }, openingFeedback: (() -> Void)? = nil) {
        self.opening = opening
        self.openingFeedback = openingFeedback
        let display = Self.defaultDisplay
        self.display = display
        model = .picture(of: ScreenTop(NSScreen.with(id: display) ?? NSScreen.main), state: .closed)
        model.openBubble = { [weak self] in self?.open(fromBubble: true) }
        model.openNotch = { [weak self] in self?.open(fromBubble: false) }
        motionWatch = model.placeChanges.sink { [weak self] _ in
            // Published sends before its value changes. Reuse the real pointer's last position
            // after the phase commits, without treating the shrinking shape as a pointer exit.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let geometry = self.pointerGeometry else { return }
                    self.pointer(at: self.pointerLocation, geometry)
                }
            }
        }
    }

    /// The notch is the display's: as large.
    private func followDisplay() {
        let top = self.top
        guard model.closedSize != top.notch || model.hasCamera != top.camera else { return }
        withAnimation(model.interactingWithTools ? ToolMotion.open : NotchMotion.expand) { model.useDisplay(size: top.notch, camera: top.camera) }
    }

    /// The top of the display shown, as the pictures of it draw it.
    var top: ScreenTop { ScreenTop(NSScreen.with(id: picturedDisplay) ?? NSScreen.main) }

    /// The first time it shows, the notch opens as it does when the pointer reaches it, on the
    /// notch's own eased motion; from then on it stays open.
    func reveal() {
        guard !revealed, !interactive else { return }
        revealed = true
        revealTask?.cancel()
        revealTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.3))
            guard let self, !Task.isCancelled, !self.interactive else { return }
            self.model.open()
        }
    }

    // MARK: Working it, as the real notch works (see NotchController)

    private(set) var interactive = false
    /// Opened by the pointer showing how, it gives no tap.
    var feelsOpening = true
    /// The pointer showing how is showing a click: resting on the notch doesn't open it first.
    var holdsHoverOpening = false
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var motionWatch: AnyCancellable?
    private var pointerLocation: CGPoint?
    private var pointerGeometry: Geometry?
    private var openingZone: CGRect?
    private var pressBeganClosed = false
    private var pressOnBubble = false
    /// Opened with a click: it stays open with the pointer away, as on screen.
    private var openedByClick = false
    private var restPoint: CGPoint?

    /// On the Behavior page it closes, to be opened; leaving, it opens again and stays open, as it
    /// does after the Tray page's drag, which leaves it closed. It folds and opens as the notch on
    /// screen does.
    func setInteractive(_ on: Bool, animated: Bool) {
        guard on != interactive || (!on && revealed && model.state != .open) else { return }
        let tools = model.interactingWithTools
        model.cancelActivityTransition()
        model.toolPresentation = tools
        pointerLocation = nil
        pointerGeometry = nil
        openingZone = nil
        interactive = on
        restPoint = nil
        model.bubbleHovered = false
        model.bubblePressed = false
        model.bubbleMerged = false
        model.openedFromBubble = false
        openTask?.cancel()
        closeTask?.cancel()
        closeTask = nil
        let motion = tools ? (on ? ToolMotion.close : ToolMotion.open) : (on ? IslandMotion.fold : NotchMotion.expand)
        var transaction = Transaction(animation: animated ? motion : nil)
        transaction.disablesAnimations = !animated
        if on {
            revealTask?.cancel()
            withTransaction(transaction) {
                model.state = .closed
                model.pressed = false
            }
        } else {
            revealed = true
            withTransaction(transaction) {
                model.state = .open
                model.pressed = false
                model.hoverPlace = nil
                model.bubbleHoverPlace = nil
            }
        }
    }

    // MARK: The row shown

    /// What the row last under the pointer has the picture show, as Trackpad settings plays the
    /// gesture of the row under the pointer: it stays once the pointer leaves, until another row is
    /// hovered, the page changes, or, on the Behavior page, the pointer comes to the picture to try
    /// the notch (see `PreviewRow`). A gesture is made on the notch that's already there, from however
    /// it stands, and the pointer, real or showing how, lets go of it first.
    @Published var choice: PreviewChoice? {
        willSet {
            guard newValue?.usesNotch == true, choice?.usesNotch != true else { return }
            letGo()
            gestureSong.start()
        }
        didSet {
            // Back to the page it rests on, for the notch to be tried.
            guard choice?.usesNotch != true, oldValue?.usesNotch == true else { return }
            openedByClick = false
            if model.page != restingPage { model.turn(to: restingPage) }
        }
    }

    /// The page the picture rests on.
    var restingPage: NotchPage = .player

    /// Nothing the pointer began, on the notch or leaving it, goes on.
    private func letGo() {
        for task in [openTask, closeTask, homeTask, lingerTask] { task?.cancel() }
        (closeTask, homeTask, openingZone, restPoint) = (nil, nil, nil, nil)
        cancelPress()
        if model.bubbleHovered { model.bubbleHovered = false }
        model.hoverBubble(at: nil)
        if model.state == .peek { model.settle() } else { model.hover(at: nil) }
    }

    // MARK: What shows beside the camera

    /// Turned on, on the Live Activities page: the picture shows it now and carries on from there
    /// (see `playActivities`).
    private(set) var requestedActivity: PreviewActivity?
    /// How much of the screen's width the picture has in sight round the notch.
    var screenShown = PreviewHeader.width
    /// The scene the picture plays by itself now, which ends the one before it at once.
    var playingDemo: NotchDemo?
    /// A picture's song as it was before a control was shown in use, and what its Sound Output plays to
    /// meanwhile.
    var optionsBefore: PlaybackOptions?
    @Published var picturedOutput: ControlLook?
    /// How long the picture rests between one and the next.
    var restsBetween = 1.6
    /// How long what stays by itself on screen, like a timer, shows here.
    var showsFor = 4.0
    @Published private(set) var activityRequests = 0

    func show(_ activity: PreviewActivity) {
        requestedActivity = activity
        activityRequests += 1
    }

    /// Where the notch is in the preview, for each of its states.
    struct Geometry {
        let rect: (NotchState) -> CGRect
        /// Preview points per screen point.
        let scale: CGFloat
        var bubble: () -> CGRect? = { nil }
    }

    /// Where the pointer counts as on the notch: a little past the closed notch, or the notch as
    /// it peeks or stands open.
    private func zone(_ g: Geometry) -> CGRect {
        let resting = g.rect(.closed).insetBy(dx: -4 * g.scale, dy: -4 * g.scale)
        return switch model.state {
        case .closed: resting
        case .peek: resting.union(g.rect(.peek))
        case .open: g.rect(.open)
        }
    }

    /// nil when the pointer has left the preview. Over it, the notch answers the pointer as the real
    /// one does; once it leaves, the notch goes back to how it rests here.
    func pointer(at p: CGPoint?, _ g: Geometry) {
        guard choice?.usesNotch != true else { return }
        pointerLocation = p
        pointerGeometry = g
        if p != nil {
            homeTask?.cancel()
            homeTask = nil
        }
        if model.activityControlsHidden {
            closeTask?.cancel()
            closeTask = nil
            let leftTarget = p.map { point in openingZone.map { !$0.contains(point) } ?? false } ?? true
            if leftTarget {
                openTask?.cancel()
                openingZone = nil
                restPoint = nil
            }
            return
        }
        guard let p else { return goHome(g) }
        switch model.state {
        case .closed, .peek:
            let onBubble = g.bubble()?.contains(p) == true
            let onNotch = zone(g).contains(p) && !onBubble
            if onBubble != model.bubbleHovered {
                openTask?.cancel()
                restPoint = nil
                model.bubbleHovered = onBubble
            }
            // The outline swells under the pointer, leaning toward it, as on screen.
            model.hover(at: onNotch && model.swells ? Self.place(of: p, in: g.rect(.closed)) : nil)
            model.hoverBubble(at: onBubble ? g.bubble().map { Self.place(of: p, in: $0) } : nil)
            if onBubble || onNotch {
                if onNotch, model.state == .closed { peek() }
                let opening = self.opening()
                if model.detached != nil, opening.onHover, !holdsHoverOpening, !pressBeganClosed {
                    if restPoint == nil || hypot(p.x - restPoint!.x, p.y - restPoint!.y) >= 3 * g.scale {
                        restPoint = p
                        scheduleOpen(after: opening.hoverDelay + 0.25)
                    }
                }
            } else {
                openTask?.cancel()
                restPoint = nil
                if model.state == .peek { settle() }
            }
        case .open:
            let wait = NotchController.closesAfter(held: false, clicked: openedByClick, hovered: !openedByClick, showing: model.spot)
            if let wait, !g.rect(.open).insetBy(dx: -8 * g.scale, dy: -8 * g.scale).contains(p) {
                scheduleClose(after: wait)
            } else {
                closeTask?.cancel()
                closeTask = nil
            }
        }
    }

    /// Closes by itself, as on screen, unless it's about to already.
    private func scheduleClose(after wait: Double) {
        guard closeTask == nil else { return }
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    /// Interactive, it rests closed, to be opened; otherwise open. The pointer gone, a closed notch
    /// settles at once, as on screen; one that rests open opens again a moment later.
    private func goHome(_ g: Geometry) {
        openTask?.cancel()
        restPoint = nil
        // Only if it changes: told again with every move of the pointer showing how, it redrew the
        // whole notch each time.
        if model.bubbleHovered { model.bubbleHovered = false }
        model.hoverBubble(at: nil)
        switch model.state {
        case .closed, .peek:
            if model.state == .peek { settle() } else { model.hover(at: nil) }
            guard !interactive, homeTask == nil else { return }
            homeTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.5))
                guard let self, !Task.isCancelled else { return }
                homeTask = nil
                model.open()
            }
        case .open:
            guard interactive else {
                // It rests open: it stays.
                closeTask?.cancel()
                closeTask = nil
                return
            }
            if openedByClick, case .activity = model.spot { scheduleClose(after: NotchController.lingers) } else { scheduleClose(after: NotchController.grace) }
        }
    }

    private var homeTask: Task<Void, Never>?
    /// An extended announcement, left by the pointer, on its way back beside the camera.
    private var lingerTask: Task<Void, Never>?

    // MARK: Sliding the tray's row, as on the notch

    private var scrollWatch: Any?

    /// While the pointer is over the Tray page's picture, two fingers slide its row and a wheel steps
    /// along it. Nil stops watching.
    func slidesTray(_ tray: Tray?) {
        if let scrollWatch { NSEvent.removeMonitor(scrollWatch) }
        scrollWatch = nil
        guard let tray else { return }
        scrollWatch = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.slide(event, count: tray.items.count) } ? nil : event
        }
    }

    /// Whether it was the row's to take: with more in the row than fits, on the tray, open.
    func slide(_ event: NSEvent, count: Int) -> Bool {
        let reach = Shelf.reach(count: count, in: model.trayWidth)
        guard model.state == .open, !model.activityControlsHidden, model.page == .tray, reach > 0 else { return false }
        // A wheel, a notch at a time, gliding there.
        if event.phase.isEmpty, event.momentumPhase.isEmpty {
            let along = event.scrollingDeltaX != 0 ? event.scrollingDeltaX : event.scrollingDeltaY
            let target = min(max(model.trayScroll - along * (event.hasPreciseScrollingDeltas ? 1 : 24), 0), reach)
            withAnimation(.smooth(duration: 0.2)) { model.trayScroll = target }
            return true
        }
        // Let go, the row glides on, and stops at its ends rather than giving way.
        guard event.momentumPhase.isEmpty else {
            model.trayScroll = min(max(model.trayScroll - event.scrollingDeltaX, 0), reach)
            return true
        }
        model.slideTray(by: event.scrollingDeltaX, reach: reach)
        if event.phase == .ended || event.phase == .cancelled { model.settleTray(reach: reach) }
        return true
    }

    /// Pressing the closed notch squeezes it, and letting go opens it (or holding, with a hold time).
    func press(at p: CGPoint, _ g: Geometry) {
        guard !model.activityControlsHidden, choice?.usesNotch != true else { return }
        pointerLocation = p
        pointerGeometry = g
        pressOnBubble = g.bubble()?.contains(p) == true
        pressBeganClosed = model.state != .open && (zone(g).contains(p) || pressOnBubble)
        // A click outside the open notch closes it, as on screen.
        if model.state == .open, !g.rect(.open).insetBy(dx: -8 * g.scale, dy: -8 * g.scale).contains(p) { return close() }
        guard pressBeganClosed else { return }
        model.bubbleHovered = pressOnBubble
        if pressOnBubble { model.pressBubble(true) } else { model.press(true) }
        let opening = self.opening()
        if opening.onClick, opening.clickDelay > 0 { scheduleOpen(after: opening.clickDelay) }
    }

    func release(at p: CGPoint, _ g: Geometry) {
        pointerLocation = p
        pointerGeometry = g
        guard pressBeganClosed else { return }
        pressBeganClosed = false
        model.press(false)
        model.pressBubble(false)
        guard !model.activityControlsHidden else {
            openTask?.cancel()
            openingZone = nil
            return
        }
        let opening = self.opening()
        if opening.clickDelay > 0 {
            if model.state != .open { openTask?.cancel() }
        } else if opening.onClick, pressOnBubble ? g.bubble()?.contains(p) == true : zone(g).contains(p) {
            open(byClick: true)
        }
    }

    private func peek() {
        lingerTask?.cancel()
        model.peek()
        let opening = self.opening()
        if opening.onHover, !holdsHoverOpening, model.detached == nil { scheduleOpen(after: opening.hoverDelay) }
    }

    /// A press that won't be let go, as the pointer showing how gives way: the notch eases back, and
    /// doesn't open.
    func cancelPress() {
        guard pressBeganClosed else { return }
        pressBeganClosed = false
        openTask?.cancel()
        model.press(false)
        model.pressBubble(false)
    }

    private func settle() {
        openTask?.cancel()
        restPoint = nil
        model.settle()
        // An extended announcement goes back beside the camera a while after, as on screen.
        guard model.alertExtended, let alert = model.alert else { return }
        let wait = openedByClick ? NotchController.lingers : NotchController.grace
        lingerTask?.cancel()
        lingerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled, self.model.alert?.id == alert.id, self.model.state == .closed else { return }
            self.model.unextend()
        }
    }

    /// Where the pointer is on a shape in the preview, whose points count down from the top.
    private static func place(of p: CGPoint, in shape: CGRect) -> CGPoint {
        IslandSwell.place(of: CGPoint(x: p.x, y: 2 * shape.midY - p.y), in: shape)
    }

    private func scheduleOpen(after delay: Double) {
        openTask?.cancel()
        guard let geometry = pointerGeometry else { return }
        let target = zone(geometry).union(geometry.bubble() ?? .null)
        openingZone = target
        openTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            self.openingZone = nil
            guard let point = self.pointerLocation, target.contains(point) else { return }
            self.open()
        }
    }

    private func open(fromBubble: Bool? = nil, byClick: Bool = false) {
        guard model.state != .open else { return }
        // An announcement with an extended view, as a device arriving, opens to that, as on screen
        // (see `NotchController.open`).
        if let alert = model.alert, !model.collapsed, NotchController.extendedWing(for: alert, closed: model.closedSize) != nil {
            openTask?.cancel()
            restPoint = nil
            openedByClick = byClick
            if !model.alertExtended { model.extend() }
            return
        }
        openedByClick = byClick
        let bubble = fromBubble ?? model.bubbleHovered
        guard !model.opensToNothing(fromBubble: bubble) else { return }
        openTask?.cancel()
        restPoint = nil
        closeTask?.cancel()
        closeTask = nil
        let expansion = model.expansion(fromBubble: bubble)
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            model.expanded = expansion
            model.openedFromBubble = bubble && model.detached != nil
            model.bubbleHovered = false
        }
        model.open { [weak self] in
            guard let self, self.feelsOpening, self.opening().haptics else { return }
            (self.openingFeedback ?? (self.model.expanded == nil ? { Opening.tap() } : Opening.openingTap))()
        }
    }

    private func close() {
        openTask?.cancel()
        closeTask = nil
        openedByClick = false
        model.close()
    }

}

extension NotchModel {
    /// A notch for Settings' pictures: the display's own at rest, playing, and open unless said.
    static func picture(of top: ScreenTop, layout: PlayerLayout = .current, state: NotchState = .open) -> NotchModel {
        let model = NotchModel(closedSize: top.notch, layout: layout, hasCamera: top.camera)
        model.activity = true
        model.state = state
        return model
    }
}

/// Which page of Settings shows. The notches pictured on the others hold still.
@MainActor
@Observable
final class ShownPage {
    var page: SettingsPane
    /// A page inside it, such as General's Software Update.
    var subpage: SettingsSubpage?
    /// General's header, with its name, is in sight: the window's title stays hidden.
    var headerHoldsTitle = true

    init(page: SettingsPane = .general) {
        self.page = page
    }
}

extension EnvironmentValues {
    @Entry var shownPage: ShownPage? = nil
    /// The page a view is on.
    @Entry var settingsPage: SettingsPane? = nil
}

/// Time for the preview's page to scroll by, that can be paused and carries on where it stopped.
@MainActor
final class ScrollClock {
    private var start = Date.now
    private var pausedAt: Date?

    func time(at date: Date) -> Double { (pausedAt ?? date).timeIntervalSince(start) }

    func pause() {
        if pausedAt == nil { pausedAt = .now }
    }

    func resume() {
        guard let pausedAt else { return }
        start += Date.now.timeIntervalSince(pausedAt)
        self.pausedAt = nil
    }
}

/// The live notch, pinned above the page while the page scrolls, as a group of its own: as wide as
/// the page's groups, as far in from the window's edges, and rounded as they are, on the same
/// background (the page's forms draw none of their own).
struct PreviewHeader: View {
    /// As wide as the page's groups.
    static let width = SettingsWindowController.width - SettingsWindowController.sidebarWidth - 40

    let pane: SettingsPane
    @EnvironmentObject private var preview: SettingsPreview
    @AppStorage(Preferences.sameLook) private var sameLook = false
    @AppStorage(Preferences.musicLayout) private var layout = PlayerLayout.top
    @AppStorage(Preferences.tray) private var trayOn = true
    @AppStorage(Preferences.liveActivityPlace) private var place = LiveActivityPlace.notch
    @AppStorage(LiveActivityPlace.hiddenKey) private var hidden = ""
    private var controls = ChosenControls()
    @EnvironmentObject private var nowPlaying: NowPlaying
    @ObservedObject private var motion = MotionArtworkStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A moment after the tray shows, it's shown how something's dragged there, round after round.
    @State private var showsDrop = false
    /// The pointer is over the picture: the drag gives way, and the tray is there to touch.
    @State private var pointerOver = false

    init(pane: SettingsPane) { self.pane = pane }

    private var onTray: Bool { pane == .tray && trayOn }

    /// What the picture plays. On the Live Activities page, while yours isn't playing, the pictures'
    /// own songs, so what's playing is there to see among the rest, as it is with nothing playing at all.
    /// While a gesture plays on the Behavior page, the copy of yours that it can change.
    private var song: NowPlaying {
        // The words of what's playing, or, with none to show, of the pictures' own song.
        if preview.choice == .lyrics { return nowPlaying.lyricsStore.content.hasWords ? nowPlaying : NowPlaying.fallback }
        if chosenDemo != nil { return preview.gestureSong.song }
        // One whose cover moves.
        if shownLook == .animatedCover, motion.video(of: nowPlaying.motionAlbum) == nil { return NowPlaying.fallback }
        return pane == .activities && !nowPlaying.isPlaying ? NowPlaying.fallback : nowPlaying
    }

    private var demo: NotchDemo? { chosenDemo ?? (onTray && showsDrop ? .dropInTray : nil) }

    var body: some View {
        // Keep the same scene when its display or appearance scope changes, and for the gesture of the
        // row picked on the Behavior page, which the same notch answers, from however it stands.
        NotchPreview(
            model: preview.model, display: preview.picturedDisplay, top: preview.top,
            interactive: pane.restsClosed, hintsOpening: pane == .opening, still: !pane.showsPreview, demo: demo,
            pointerOver: $pointerOver, menuBar: pane == .activities, arranges: pane == .player
        )
        .environment(\.notchPaused, !pane.showsPreview)
        .environment(\.previewPageMotion, true)
        .environment(\.livesBars, true)
        .modifier(LookShown(setting: shownLook, showsApp: preview.choice?.showsApp == true, display: preview.display, shared: sameLook))
        // A made-up tray: what's really in yours stays out of the picture.
        .environment(\.tray, .demo)
        .environmentObject(song)
        .gesturesFollow(nowPlaying, playing: chosenDemo != nil)
        .frame(height: NotchPreview.size.height)
        // As the page's groups are rounded.
        .clipShape(RoundedRectangle(cornerRadius: GroupMetrics.radius, style: .continuous))
        .pictureEdge(radius: GroupMetrics.radius)
        .padding([.horizontal, .top], 20)
        // A new layout reshapes the open notch in place, as the real one does; on a page without
        // it, it simply takes it, rather than animating what can't be seen.
        .onChange(of: shownLayout) {
            withAnimation(pane.showsPreview ? .spring(response: 0.5, dampingFraction: 1) : nil) { preview.model.use(shownLayout) }
        }
        // From a page that shows the notch, it closes (or opens) before your eyes; from one without
        // it, it's simply there, as the page wants it. The Tray page shows it open on the tray, or
        // with the tray off, on the player.
        .onChange(of: pane, initial: true) { old, new in
            if old != new { preview.choice = nil }
            settle(animated: old != new && old.showsPreview && new.showsPreview)
        }
        // Coming to try the notch, the picture is the notch's again.
        .onChange(of: pointerOver) { if pointerOver, chosenDemo != nil { preview.choice = nil } }
        // Turned on and off, the tray and the player slide past each other, as swiping does; and once a
        // row's scene is over, the notch is as the page has it.
        .onChange(of: trayOn) { settle(animated: true) }
        .onChange(of: chosenDemo == nil) { if chosenDemo == nil, pane != .opening { settle(animated: true) } }
        // Opened the first time it shows.
        .onChange(of: pane.showsPreview, initial: true) { if pane.showsPreview { preview.reveal() } }
        .task(id: "\(onTray) \(pointerOver)") {
            showsDrop = false
            preview.slidesTray(onTray && pointerOver ? .demo : nil)
            guard onTray else { return }
            if pointerOver { return preview.model.open() }
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.3)) { preview.model.trayScroll = 0 }
            showsDrop = true
        }
        // On the Live Activities page, each kind in turn, in the notch or the menu bar, wherever it
        // shows; with Reduce Motion, it rests.
        .task(id: "\(pane == .activities) \(place) \(hidden) \(preview.activityRequests) \(reduceMotion) \(identity) \(chosenActivities ?? []) \(pane == .activities ? ObjectIdentifier(song) : nil)") {
            preview.clearActivities()
            guard pane == .activities, !reduceMotion else {
                return preview.turnPicture(toMenuBar: pane == .activities && place == .menuBar && LiveActivityPlace.hasMenuBar)
            }
            await preview.playActivities(song: song, startingAt: preview.requestedActivity, only: chosenActivities)
        }
        .onDisappear { preview.slidesTray(nil) }
    }

    /// As this page wants it: from the player to the tray and back as swiping turns them.
    private func settle(animated: Bool) {
        preview.setInteractive(pane.restsClosed, animated: animated)
        let page: NotchPage = onTray ? .tray : .player
        preview.restingPage = page
        preview.model.turn(to: page, animated: animated)
    }

    /// What a row has the picture play on the notch: a gesture on the Behavior page, a control in use on
    /// the Player page, something copied on the Tray page; with Reduce Motion, nothing.
    private var chosenDemo: NotchDemo? {
        [.opening, .player, .tray].contains(pane) && !reduceMotion ? preview.choice?.demo(with: controls.sides, after: preview.carrier.last) : nil
    }

    /// The setting of the look a row has it show.
    private var shownLook: LookSetting? {
        guard [.appearance, .player].contains(pane), case .look(let setting) = preview.choice else { return nil }
        return setting
    }

    /// The layout chosen, or the one under the pointer.
    private var shownLayout: PlayerLayout { if case .layout(let layout) = shownLook { layout } else { layout } }

    /// The Live Activities a row on the Live Activities page has the picture show, in place of all
    /// that are turned on.
    private var chosenActivities: [PreviewActivity]? {
        guard pane == .activities, case .activities(let activities) = preview.choice else { return nil }
        return activities
    }

    /// The current display and appearance scope, used to restart the activity sequence.
    private var identity: String {
        "\(sameLook)-\(preview.display)-\(ObjectIdentifier(preview.model).hashValue)"
    }
}

/// What a row of a page has the picture at its top show (see `SettingsPreview.choice`).
enum PreviewChoice: Hashable {
    case gesture(NotchGesture)
    case activities([PreviewActivity])
    /// How the notch or the player looks, with this setting as it could be.
    case look(LookSetting)
    /// A click on the waveform for the words.
    case lyrics
    /// What one of the settings for the tray, or for opening the notch, does.
    case tray(TrayLesson)
    case opening(OpeningLesson)
    /// This app playing, or an app new to Glance.
    case source(String)
    case newApp
    /// One of the player's controls, clicked.
    case control(PicturedControl)

    var gesture: NotchGesture? { if case .gesture(let gesture) = self { gesture } else { nil } }
    var control: PicturedControl? { if case .control(let control) = self { control } else { nil } }

    /// Whether the picture goes on with it once the pointer has left its row, as Trackpad settings' does.
    var stays: Bool {
        switch self {
        case .gesture, .activities, .control: true
        default: false
        }
    }

    /// It's about the app playing.
    var showsApp: Bool {
        switch self {
        case .source, .newApp: true
        default: false
        }
    }

    /// Played on the notch as it stands, whose own pointer then lets go of it.
    var usesNotch: Bool {
        switch self {
        case .gesture, .control, .lyrics, .tray, .opening, .source, .newApp: true
        case .activities, .look: false
        }
    }

    /// What plays it, with the player's controls where they are.
    func demo(with sides: ControlSides, after last: ControlPlace?) -> NotchDemo? {
        switch self {
        case .gesture(let gesture): .gesture(gesture)
        case .control(let control): .control(control, control.place(in: sides, after: last))
        case .lyrics: .lyrics
        case .tray(let lesson): .tray(lesson)
        case .opening(let lesson): .opening(lesson)
        case .source(let app): .source(app)
        case .newApp: .newApp
        case .activities, .look: nil
        }
    }
}

/// A row that has the picture at the top show what it's about while the pointer is over it, and
/// is picked out while it does, as Trackpad settings' rows play their gestures.
struct PreviewRow: ViewModifier {
    let choice: PreviewChoice
    let stays: Bool
    @EnvironmentObject private var preview: SettingsPreview

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .modifier(PreviewHover(choice: choice, stays: stays))
            .formRowHighlighted(preview.choice == choice)
    }
}

/// Has the picture show `choice` while the pointer is on this.
struct PreviewHover: ViewModifier {
    let choice: PreviewChoice?
    /// The picture goes on showing it with the pointer gone, until it's on another. Where that would leave
    /// the picture unlike what's set, or it has something of its own to show, it doesn't.
    var stays = false
    @EnvironmentObject private var preview: SettingsPreview
    @State private var moving: Task<Void, Never>?

    func body(content: Content) -> some View {
        content.onHover { inside in
            guard let choice else { return }
            moving?.cancel()
            guard inside || !stays else { return }
            // A pointer on its way past changes nothing, and between two rows it's on neither for a moment.
            moving = Task {
                try? await Task.sleep(for: .seconds(inside ? 0.06 : 0.2))
                guard !Task.isCancelled else { return }
                if inside {
                    // Not while one of the player's controls is carried past.
                    if !preview.carrier.isBusy { preview.choice = choice }
                } else if preview.choice == choice {
                    preview.choice = nil
                }
            }
        }
    }
}

/// Keeps the song the gestures are made on to the one given, as it changes and as its cover comes.
private struct GestureSongSource: ViewModifier {
    @ObservedObject var nowPlaying: NowPlaying
    let playing: Bool
    @EnvironmentObject private var preview: SettingsPreview

    func body(content: Content) -> some View {
        content
            .onChange(of: ObjectIdentifier(nowPlaying), initial: true) {
                preview.gestureSong.source = nowPlaying
                if playing { preview.gestureSong.start() }
            }
            .onChange(of: [nowPlaying.title, nowPlaying.artist]) { if playing { preview.gestureSong.follow() } }
            .onChange(of: nowPlaying.artwork.map(ObjectIdentifier.init)) { if playing { preview.gestureSong.follow() } }
    }
}

extension View {
    /// The gestures in the picture, while they play, are made on a copy of `nowPlaying` (see `GestureSong`).
    func gesturesFollow(_ nowPlaying: NowPlaying, playing: Bool) -> some View {
        modifier(GestureSongSource(nowPlaying: nowPlaying, playing: playing))
    }

    /// Shows `choice` in the picture at the top while the pointer is over it (see `PreviewRow`).
    func showsInPreview(_ choice: PreviewChoice, stays: Bool? = nil) -> some View { modifier(PreviewRow(choice: choice, stays: stays ?? choice.stays)) }
}
