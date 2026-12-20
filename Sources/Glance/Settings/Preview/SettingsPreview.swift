//
//  SettingsPreview.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import Combine
import SwiftUI

/// The notch above the Appearance, Player, Tray, Live Activities and Opening pages: live, in the look of
/// the display chosen in Appearance. One for the window, so it carries on between pages, open; on the
/// Opening and Live Activities pages it rests closed and works as the real one does.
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

    /// Whether it has opened since the window did.
    var revealed = false

    /// The Opening page's gesture picture: its own notch and its copy of the song, made once and
    /// kept from one row to the next, so going down the rows only starts the next gesture, rather
    /// than making a notch, and waiting for its cover, each time.
    private(set) lazy var gestures = GesturePicture.Kept(
        model: .picture(of: ScreenTop(NSScreen.with(id: Self.defaultDisplay) ?? NSScreen.main)),
        song: NowPlaying.fallback.pictured())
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
        // A readable lyrics column inside the smaller Settings scene.
        model.lyricsWidth = 170
        model.openBubble = { [weak self] in self?.open(fromBubble: true) }
        model.openNotch = { [weak self] in self?.open(fromBubble: false) }
        motionWatch = model.$activityFolded.combineLatest(model.$activityOpening).dropFirst().sink { [weak self] _ in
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
    var top: ScreenTop { ScreenTop(NSScreen.with(id: display) ?? NSScreen.main) }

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
    /// Opened by the tour's pointer, showing how, it gives no tap.
    var feelsOpening = true
    /// The tour's pointer is showing a click: resting on the notch doesn't open it first.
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

    /// On the Opening page it closes, to be opened; leaving, it opens again and stays open, as it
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
        model.bubbleReach = 0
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
    /// hovered, the page changes, or, on the Opening page, the pointer comes to the picture to try
    /// the notch (see `PreviewRow`).
    @Published var choice: PreviewChoice?

    // MARK: What shows beside the camera

    /// Turned on, on the Live Activities page: the picture shows it now and carries on from there
    /// (see `playActivities`).
    private(set) var requestedActivity: PreviewActivity?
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
        guard !model.activityControlsHidden else { return }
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

    /// A press that won't be let go, as the tour's pointer gives way: the notch eases back, and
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
            model.bubbleReach = 0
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
    /// As wide as the page's groups, which the welcome tour's pictures are drawn to the scale of.
    static let width = SettingsWindowController.width - SettingsWindowController.sidebarWidth - 40

    let pane: SettingsPane
    @EnvironmentObject private var preview: SettingsPreview
    @AppStorage(Preferences.sameLook) private var sameLook = false
    @AppStorage(Preferences.musicLayout) private var layout = PlayerLayout.top
    @AppStorage(Preferences.tray) private var trayOn = true
    @EnvironmentObject private var nowPlaying: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A moment after the tray shows, it's shown how something's dragged there, round after round.
    @State private var showsDrop = false
    /// The pointer is over the picture: the drag gives way, and the tray is there to touch.
    @State private var pointerOver = false

    private var onTray: Bool { pane == .tray && trayOn }

    /// What the picture plays. On the Live Activities page, while yours isn't playing, the tour's
    /// song, so what's playing is there to see among the rest, as it is with nothing playing at all.
    private var song: NowPlaying { pane == .activities && !nowPlaying.isPlaying ? NowPlaying.fallback : nowPlaying }

    var body: some View {
        ZStack {
            // Keep the same scene when its display or appearance scope changes.
            NotchPreview(
                model: preview.model, display: preview.display, top: preview.top,
                interactive: pane.restsClosed, hintsOpening: pane == .opening && chosenGesture == nil, still: !pane.showsPreview,
                demo: onTray && showsDrop ? .dropInTray : nil,
                pointerOver: $pointerOver
            )
            // Under a gesture's picture, it holds still, unseen, rather than playing on.
            .environment(\.notchPaused, !pane.showsPreview || chosenGesture != nil)
            .environment(\.previewPageMotion, true)
            .environment(\.livesBars, true)
            // The made-up tray the welcome tour shows: what's really in yours stays out of the picture.
            .environment(\.tray, .demo)
            .environmentObject(song)
            // The gesture picked on the Opening page, on a picture of its own over this one, so
            // the notch to try there is left as it was. Made as the page shows, and kept, unseen
            // while no row is picked, so it's ready the moment one is.
            if pane == .opening, !reduceMotion {
                GesturePicture(gesture: chosenGesture)
                    .opacity(chosenGesture == nil ? 0 : 1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: chosenGesture)
        .frame(height: 200)
        // As the page's groups are rounded.
        .clipShape(RoundedRectangle(cornerRadius: GroupMetrics.radius, style: .continuous))
        .padding([.horizontal, .top], 20)
        // A new layout reshapes the open notch in place, as the real one does; on a page without
        // it, it simply takes it, rather than animating what can't be seen.
        .onChange(of: layout) {
            withAnimation(pane.showsPreview ? .spring(response: 0.5, dampingFraction: 1) : nil) { preview.model.use(layout) }
        }
        // From a page that shows the notch, it closes (or opens) before your eyes; from one without
        // it, it's simply there, as the page wants it. The Tray page shows it open on the tray, or
        // with the tray off, on the player.
        .onChange(of: pane, initial: true) { old, new in
            if old != new { preview.choice = nil }
            settle(animated: old != new && old.showsPreview && new.showsPreview)
        }
        // Coming to try the notch, the picture is the notch's again.
        .onChange(of: pointerOver) { if pointerOver, chosenGesture != nil { preview.choice = nil } }
        // Turned on and off, the tray and the player slide past each other, as swiping does.
        .onChange(of: trayOn) { settle(animated: true) }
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
        // On the Live Activities page, what's turned on there, in turn; with Reduce Motion, it rests.
        .task(id: "\(pane == .activities) \(preview.activityRequests) \(reduceMotion) \(identity) \(chosenActivities ?? []) \(ObjectIdentifier(song))") {
            preview.clearActivities()
            guard pane == .activities, !reduceMotion else { return }
            await preview.playActivities(song: song, startingAt: preview.requestedActivity, only: chosenActivities)
        }
        .onDisappear { preview.slidesTray(nil) }
    }

    /// As this page wants it: from the player to the tray and back as swiping turns them.
    private func settle(animated: Bool) {
        preview.setInteractive(pane.restsClosed, animated: animated)
        let page: NotchPage = onTray ? .tray : .player
        preview.model.turn(to: page, animated: animated)
    }

    /// The gesture a row on the Opening page has the picture play; with Reduce Motion, none.
    private var chosenGesture: NotchGesture? {
        guard pane == .opening, !reduceMotion, case .gesture(let gesture) = preview.choice else { return nil }
        return gesture
    }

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
}

/// A row that has the picture at the top show what it's about while the pointer is over it, and
/// is picked out while it does, as Trackpad settings' rows play their gestures.
struct PreviewRow: ViewModifier {
    let choice: PreviewChoice
    @EnvironmentObject private var preview: SettingsPreview

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onHover { if $0 { preview.choice = choice } }
            .formRowHighlighted(preview.choice == choice)
    }
}

extension View {
    /// Shows `choice` in the picture at the top while the pointer is over it (see `PreviewRow`).
    func showsInPreview(_ choice: PreviewChoice) -> some View { modifier(PreviewRow(choice: choice)) }
}

/// The gesture picked on the Opening page, made round after round on a picture of the notch of its
/// own, with the look and layout yours has, and the welcome tour's song, so there's a song to swipe.
struct GesturePicture: View {
    /// None picked, it rests, still and unseen.
    let gesture: NotchGesture?
    @EnvironmentObject private var preview: SettingsPreview

    /// Its own notch, and for changing songs a copy of the pictures' own song, which it changes to
    /// the songs either side of it on its album: what plays on the Mac doesn't change, and no one's
    /// queue can be read. Kept by `SettingsPreview` rather than watched: the notch answers them
    /// itself, and this picture redrawn with every step of a swipe looked up the display each time.
    final class Kept {
        let model: NotchModel
        let song: NowPlaying
        init(model: NotchModel, song: NowPlaying) {
            self.model = model
            self.song = song
        }
    }

    private var kept: Kept { preview.gestures }

    var body: some View {
        let top = preview.top
        NotchPreview(model: kept.model, display: preview.display, top: top, still: true, demo: gesture.map { .gesture($0) })
            // One song for every gesture, so going from one to the next never swaps the cover and
            // the song's name partway, as going from what's playing to the copy did.
            .environmentObject(kept.song)
            .environment(\.notchPaused, gesture == nil)
            // Made before the pictures' song had its cover, the copy takes it on as it comes: a
            // moment after it's said, once the song has it and its colors.
            .onReceive(NowPlaying.fallback.$artwork) { cover in
                guard kept.song.artwork == nil, cover != nil else { return }
                Task { @MainActor in kept.song.copy(from: .fallback) }
            }
            // The made-up tray, as the picture under it has: what's really in yours stays out of it.
            .environment(\.tray, .demo)
            .allowsHitTesting(false)
            .onChange(of: "\(top.notch) \(top.camera)", initial: true) {
                kept.model.useDisplay(size: top.notch, camera: top.camera)
            }
    }
}
