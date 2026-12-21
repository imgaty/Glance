import Foundation
import Testing

@testable import Glance

/// Model-only motion contracts. No windows, native actions, global preferences or animation pace
/// changes are involved; payloads remain in memory and every delayed task is cancelled on exit.
@MainActor
@Suite("Activity presentation motion", .serialized)
struct ActivityMotionTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func model(reduced: Bool = false) -> NotchModel {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        model.activityReducesMotion = reduced
        return model
    }

    private func install(_ activity: NotchModel.Activity, in model: NotchModel) {
        switch activity {
        case .music: model.activity = true
        case .timer: model.timer = .paused(left: 75, total: 120)
        case .stopwatch: model.stopwatch = .stopped(elapsed: 31)
        case .airdrop: model.airdrop = AirDropShown(id: "motion-transfer", sender: "Alex", preview: nil, fraction: 0.3)
        case .call: model.call = CallShown(name: "Alex", over: "Phone", phase: .connected(since: start))
        case .screenRecording: model.screenRecording = .recording(since: start)
        case .screenSharing: model.screenSharing = ScreenSharing(apps: [.init(name: "Discord", bundle: "com.hnc.Discord")])
        case .voiceMemo: model.voiceMemo = .recording(since: start)
        case .alarm: model.alarm = ActivityBench.alarmFixture()
        case .shortcut: model.shortcut = .init(run: .fixture())
        case .recognition:
            model.recognitionIdentity = UUID()
            model.recognition = .recognizing
        }
    }

    private func expectHardware(_ model: NotchModel) {
        #expect(model.activityFolded)
        #expect(model.metrics.bodyWidth == model.closedSize.width)
        #expect(model.metrics.height == model.closedSize.height)
        #expect(model.metrics.fold == 0)
        #expect(model.bubbleReach == 0)
        #expect(!model.expandedShown)
        #expect(model.detached == nil)
    }

    private func finishFold(_ model: NotchModel) async throws {
        // Other suites can occupy the main actor before this task begins its bounded sleep.
        // Await the captured transition rather than counting from the caller's wall-clock time.
        let transition = try #require(model.activityTransitionTask)
        await transition.value
    }

    @Test("Alone, each activity opens straight out of its compact and closes straight back, as the player does", arguments: NotchModel.Activity.allCases)
    func familyOpenClose(_ activity: NotchModel.Activity) async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(activity, in: model)
        model.expanded = activity == .music ? nil : activity
        let order = model.activities

        // Existing hover/press/gesture deformation must not leak into the hardware midpoint.
        model.state = .peek
        model.hoverPlace = .zero
        model.pressed = true
        model.stretch = 12
        model.lean = 9
        model.pageStretch = 7
        model.open()
        if activity == .music {
            #expect(!model.activityControlsHidden)
            #expect(model.stretch == 12 && model.lean == 9 && model.pageStretch == 7)
            #expect(!model.pressed)
        } else {
            // Alone, it grows out of its compact as the Dynamic Island's does when held, measured on
            // iOS 27: nothing folds, and its controls wait for the reveal.
            #expect(!model.activityFolded && model.activityOpening && model.activityControlsHidden)
            #expect(model.metrics.bodyWidth > model.closedSize.width)
        }
        #expect(model.state == .open)
        #expect(!model.activityReturnsInline)
        let opening = model.activityTransitionID
        model.pressed = false
        model.stretch = 0
        model.lean = 0
        model.pageStretch = 0
        if activity == .music { await model.activityTransitionTask?.value } else { try await finishFold(model) }
        #expect(!model.activityFolded)
        #expect(model.activityTransitionTask == nil)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
        #expect(model.metrics.height > model.closedSize.height)
        #expect(model.expanded == (activity == .music ? nil : activity))

        model.close()
        // What the notch shows doesn't change hands, so it goes straight back, with no housing.
        #expect(!model.activityFolded)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
        #expect(model.activityReturnsInline == (activity != .music))
        #expect(model.state == .closed)
        #expect(model.activityTransitionID > opening)
        if activity == .music { await model.activityTransitionTask?.value } else { try await finishFold(model) }
        #expect(!model.activityFolded)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
        #expect(model.activities == order)
    }

    @Test("Music in the bubble opens through the housing, and reopening supersedes an unfinished closing")
    func detachedPlayerReopening() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.timer, in: model)
        install(.music, in: model)
        model.openedFromBubble = true
        let order = model.activities
        #expect(model.detached == .music)
        var taps = 0
        model.open { taps += 1 }
        #expect(taps == 1)
        expectHardware(model)
        #expect(model.openedFromBubble && model.bubbleMerged)
        try await finishFold(model)
        #expect(model.state == .open && model.expanded == nil && !model.bubbleMerged)
        model.close()
        expectHardware(model)
        let closing = try #require(model.activityTransitionTask)
        model.open { taps += 1 }
        #expect(taps == 2)
        await closing.value
        try await settle { model.state == .open && model.activityTransitionTask == nil }
        #expect(model.expanded == nil && !model.activityControlsHidden)
        #expect(model.activities == order)
    }

    @Test("Player closing restores its compact pose and detached bubble without a housing excursion", arguments: [false, true], [false, true])
    func playerClosing(reduced: Bool, fromBubble: Bool) async {
        let model = model(reduced: reduced)
        defer { model.cancelActivityTransition() }
        if fromBubble { install(.timer, in: model) }
        install(.music, in: model)
        if !fromBubble { install(.timer, in: model) }
        let order = model.activities
        model.openedFromBubble = fromBubble
        model.open()
        let opening = model.activityTransitionTask
        await opening?.value
        model.close()
        let closing = model.activityTransitionTask
        // From the bubble, it changes hands, so it folds; from the notch, it goes straight back.
        #expect(model.state == .closed && model.activityFolded == (fromBubble && !reduced))
        #expect(!model.activityReturnsInline && model.bubbleMerged == !reduced)
        #expect(model.activityFolded || model.metrics.bodyWidth > model.closedSize.width)
        #expect(model.bubbleReach == 0)
        await opening?.value
        await closing?.value
        #expect(model.state == .closed && !model.activityControlsHidden)
        #expect(model.bubbleReach == 0 && !model.openedFromBubble)
        #expect(model.activities == order && model.detached == order[1])
        #expect(model.activityTransitionTask == nil)
    }

    @Test("The compact return spring cannot leak into arrivals, replacements or a reversed opening")
    func compactReturnScope() {
        let model = model()
        defer { model.cancelActivityTransition() }
        model.changeActivityPresentation { model.timer = .paused(left: 75, total: 120) }
        model.expanded = .timer
        #expect(!model.activityReturnsInline)
        model.open()
        model.close()
        #expect(model.activityReturnsInline)
        model.open()
        #expect(!model.activityReturnsInline)
        model.close()
        #expect(model.activityReturnsInline)
        model.changeActivityPresentation { model.activity = true }
        #expect(!model.activityReturnsInline)
        model.open()
        model.close()
        #expect(model.activityReturnsInline)
        model.cancelActivityTransition()
        #expect(!model.activityReturnsInline)
    }

    @Test("Primary player opening and detached activity opening restore the same activity order", arguments: [false, true])
    func detachedOrigins(_ fromBubble: Bool) async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.music, in: model)
        install(.timer, in: model)
        #expect(model.detached == .timer)
        model.expanded = fromBubble ? .timer : nil
        model.openedFromBubble = fromBubble
        model.bubbleReach = fromBubble ? model.bubbleSpan : 0
        let order = model.activities

        model.open()
        if fromBubble {
            expectHardware(model)
            #expect(model.bubbleMerged)
            try await finishFold(model)
        } else {
            // The notch's own music opens straight, taking the bubble in at once.
            #expect(!model.activityControlsHidden)
            #expect(model.state == .open && model.bubbleMerged)
        }
        #expect(model.state == .open && !model.activityFolded)
        #expect(model.openedFromBubble == fromBubble)
        #expect(model.detached == nil)

        model.close()
        if fromBubble { expectHardware(model) } else { #expect(!model.activityFolded) }
        try await finishFold(model)
        #expect(model.detached == .timer)
        #expect(!model.bubbleMerged)
        #expect(!model.openedFromBubble)
        #expect(model.bubbleReach == 0)
        #expect(model.activities == order)
    }

    @Test("A device extends straight out of its compact and settles straight back, as an activity opens and closes, keeping the announcement")
    func deviceExpansion() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        let alert = NotchAlert(kind: .device, content: .device(model: .airpodsPro, battery: 78), spoken: "Fixture headphones")
        model.alert = alert
        model.alertWing = 60
        model.alertExtendedWing = 130
        model.extend()
        #expect(!model.activityFolded)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
        #expect(model.alertExtended && model.state == .peek)
        try await finishFold(model)
        #expect(model.metrics.height > model.closedSize.height)
        let expanded = model.activityTransitionID

        // The pointer gone, it stays a while, then goes back.
        model.settle()
        #expect(model.alertExtended && model.activityTransitionID == expanded)
        model.unextend()
        #expect(!model.activityFolded)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
        #expect(model.activityTransitionID > expanded)
        try await finishFold(model)
        #expect(model.state == .closed && !model.alertExtended)
        #expect(model.alert?.id == alert.id)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
    }

    @Test("Replacing and removing an announcement preserve the underlying activity")
    func announcementReplacement() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.music, in: model)
        let first = NotchAlert(kind: .device, content: .device(model: .airpodsPro, battery: 78), spoken: "First")
        let second = NotchAlert(kind: .device, content: .device(model: .airpodsMax, battery: 65), spoken: "Second")
        model.alert = first
        model.alertWing = 60
        model.changeActivityPresentation { model.alert = second }
        expectHardware(model)
        #expect(model.alert?.id == second.id)
        try await finishFold(model)
        #expect(model.alert?.id == second.id)
        let replacement = model.activityTransitionID

        model.changeActivityPresentation { model.alert = nil }
        expectHardware(model)
        #expect(model.activityTransitionID > replacement)
        try await finishFold(model)
        #expect(model.alert == nil)
        #expect(model.activities == [.music])
        #expect(model.metrics.bodyWidth > model.closedSize.width)
    }

    @Test("Routine progress, time and capability updates neither start nor restart a fold")
    func routineUpdates() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.airdrop, in: model)
        install(.timer, in: model)
        install(.call, in: model)
        install(.voiceMemo, in: model)
        install(.screenRecording, in: model)
        install(.stopwatch, in: model)
        let initial = model.activityTransitionID
        model.changeActivityPresentation {
            model.airdrop?.fraction = 0.4
            model.timer = .paused(left: 74, total: 120)
            model.call?.phase = .connected(since: start + 1)
            model.voiceMemo = .recording(since: start + 1)
            model.screenRecording = .recording(since: start + 1)
            model.stopwatch = .stopped(elapsed: 32)
        }
        #expect(model.activityTransitionID == initial)
        #expect(!model.activityFolded)

        // The bubble's, so the notch folds first.
        model.expanded = .timer
        model.openedFromBubble = true
        model.open()
        let opening = model.activityTransitionID
        model.changeActivityPresentation { model.airdrop?.fraction = 0.8 }
        #expect(model.activityTransitionID == opening)
        expectHardware(model)
        try await finishFold(model)
        #expect(!model.activityFolded)
        #expect(model.airdrop?.fraction == 0.8)
    }

    @Test("Tray and player navigation stays open without folding or hiding controls")
    func pageNavigationStaysOpen() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.music, in: model)
        model.open()
        #expect(model.activityTransitionTask == nil)
        for page in [NotchPage.tray, .player, .tray, .player] {
            model.turn(to: page)
            #expect(model.state == .open)
            #expect(model.page == page)
            #expect(!model.activityFolded && !model.activityOpening)
            #expect(!model.activityControlsHidden)
            #expect(model.activityTransitionTask == nil)
            #expect(model.metrics.height > model.closedSize.height)
        }
    }

    @Test("Navigating during opening cancels the old deferred presentation")
    func pageNavigationDuringOpening() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.timer, in: model)
        model.expanded = .timer
        model.open()
        let oldOpening = try #require(model.activityTransitionTask)
        model.turn(to: .tray)
        await oldOpening.value
        #expect(model.state == .open && model.page == .tray)
        #expect(model.expanded == nil)
        #expect(!model.activityControlsHidden && !model.activityFolded)
        #expect(model.activityTransitionTask == nil)
    }

    /// The user, 2026-12-21: a slide from a live activity "does not cycle all others, it goes straight
    /// to the player/tray".
    @Test("The pages go in one row: the live activity opened, the player, then the tray, and none of the others")
    func pageRow() {
        let row = NotchModel.pageRow(opened: nil, player: true, tray: true, current: .activity(.call))
        #expect(row == [.activity(.call), .player, .tray])
        // On from there, back comes to it again, and to no other.
        #expect(NotchModel.pageRow(opened: .call, player: true, tray: true, current: .player) == row)
        #expect(NotchModel.pageRow(opened: .call, player: true, tray: true, current: .tray) == row)
        // Opened to the player, there's none before it.
        #expect(NotchModel.pageRow(opened: nil, player: true, tray: true, current: .player) == [.player, .tray])
        #expect(NotchModel.pageRow(opened: .music, player: true, tray: true, current: .player) == [.player, .tray])
        // Come to by the arrow keys, another one takes its place.
        #expect(NotchModel.pageRow(opened: .call, player: true, tray: true, current: .activity(.timer)) == [.activity(.timer), .player, .tray])
        // No song: the call, then the tray. The tray off: the call, then the player.
        #expect(NotchModel.pageRow(opened: nil, player: false, tray: true, current: .activity(.call)) == [.activity(.call), .tray])
        #expect(NotchModel.pageRow(opened: nil, player: true, tray: false, current: .activity(.call)) == [.activity(.call), .player])
        #expect(NotchModel.pageRow(opened: nil, player: false, tray: false, current: .tray) == [.tray])
    }

    @Test("Opened on a call, onward reaches the player before the tray, and back goes the same way; nothing past the ends")
    func pageSteps() {
        let row: [NotchSpot] = [.activity(.call), .player, .tray]
        #expect(NotchModel.spot(after: .activity(.call), by: 1, in: row) == .player)
        #expect(NotchModel.spot(after: .player, by: 1, in: row) == .tray)
        #expect(NotchModel.spot(after: .tray, by: 1, in: row) == nil)
        #expect(NotchModel.spot(after: .tray, by: -1, in: row) == .player)
        #expect(NotchModel.spot(after: .player, by: -1, in: row) == .activity(.call))
        #expect(NotchModel.spot(after: .activity(.call), by: -1, in: row) == nil)
        #expect(NotchModel.spot(after: .activity(.timer), by: 1, in: row) == nil)
    }

    @Test("A live activity's own view is a page like the player and the tray: reached and left without folding")
    func activityPages() {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.music, in: model)
        install(.call, in: model)
        model.expanded = .call
        model.open()
        #expect(model.spot == .activity(.call))
        for spot in [NotchSpot.player, .tray, .player, .activity(.call), .tray, .activity(.call)] {
            model.go(to: spot)
            #expect(model.spot == spot)
            #expect(model.state == .open)
            #expect(model.page == (spot == .tray ? .tray : .player))
            #expect(model.expanded == (spot == .activity(.call) ? .call : nil))
            #expect(!model.activityFolded && !model.activityOpening && !model.activityControlsHidden)
            #expect(model.activityTransitionTask == nil)
        }
    }

    @Test("Opened from the bubble, the notch's own activity beside it goes once its own page shows")
    func activityPagesBesideBubble() {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.music, in: model)
        install(.call, in: model)
        model.expanded = .call
        model.openedFromBubble = true
        model.open()
        model.go(to: .tray)
        #expect(model.openedFromBubble)
        // Music has the notch: its player is its own page.
        model.go(to: .player)
        #expect(!model.openedFromBubble)
    }

    @Test("A tray-to-player swipe preserves the pointer's old footprint until it leaves or enters the player")
    func pageNavigationPointer() {
        let tray = CGRect(x: 100, y: 0, width: 700, height: 180)
        let player = CGRect(x: 200, y: 0, width: 500, height: 160)
        let retained = NotchController.pageNavigationZone(from: tray, to: player, pointer: CGPoint(x: 750, y: 100))
        #expect(retained == tray)
        #expect(NotchController.pageNavigationZone(from: tray, to: player, pointer: CGPoint(x: 500, y: 100)) == nil)
        #expect(NotchController.pageNavigationZone(from: tray, to: player, pointer: CGPoint(x: 850, y: 100)) == nil)
        #expect(NotchController.pageNavigationZone(from: tray, to: player, pointer: CGPoint(x: 750, y: 220)) == nil)
    }

    @Test("Rapid reversal and queued selections settle on the latest target without reordering")
    func latestSelectionWins() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.music, in: model)
        install(.timer, in: model)
        install(.call, in: model)
        let order = model.activities
        model.open()
        let opening = model.activityTransitionID
        model.close()
        model.open()
        #expect(model.selectActivity(.timer))
        #expect(model.selectActivity(.call))
        let latest = model.activityTransitionID
        #expect(latest > opening)
        expectHardware(model)
        #expect(model.expanded == .call && model.state == .open)
        try await finishFold(model)
        #expect(model.activityTransitionID == latest)
        #expect(!model.activityFolded)
        #expect(model.expanded == .call && model.expandedShown)
        #expect(model.activities == order)
        #expect(model.second == .timer)
    }

    @Test("A source ending during the fold cannot reopen an obsolete expanded page")
    func sourceEnds() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.timer, in: model)
        model.expanded = .timer
        model.open()
        let opening = model.activityTransitionID
        model.changeActivityPresentation { model.timer = nil }
        #expect(model.expandedGone)
        model.close()  // Controller's existing expandedGone route.
        #expect(model.activityTransitionID > opening)
        try await finishFold(model)
        #expect(model.state == .closed)
        #expect(model.activities.isEmpty)
        #expect(!model.expandedShown && !model.activityFolded)
        #expect(model.metrics.bodyWidth == model.closedSize.width)
        #expect(model.metrics.height == model.closedSize.height)
    }

    @Test("Teardown invalidates a pending reopen and leaves only the hardware")
    func teardown() async throws {
        let model = model()
        install(.music, in: model)
        model.open()
        let opening = model.activityTransitionID
        model.collapseAway()
        let cancelled = model.activityTransitionID
        #expect(cancelled > opening)
        #expect(model.activityTransitionTask == nil)
        try await Task.sleep(for: .seconds(NotchModel.activityFoldDuration + 0.12))
        #expect(model.activityTransitionID == cancelled)
        #expect(model.state == .closed && model.collapsed)
        #expect(!model.activityFolded && !model.activity)
        #expect(model.metrics.bodyWidth == model.closedSize.width)
        #expect(model.metrics.height == model.closedSize.height)
    }

    @Test("Reduced Motion uses destination geometry without a hardware excursion", arguments: NotchModel.Activity.allCases)
    func reducedMotion(_ activity: NotchModel.Activity) {
        let model = model(reduced: true)
        defer { model.cancelActivityTransition() }
        install(activity, in: model)
        model.expanded = activity == .music ? nil : activity
        model.open()
        #expect(!model.activityFolded && model.activityTransitionTask == nil)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
        #expect(model.metrics.height > model.closedSize.height)
        model.close()
        #expect(!model.activityFolded && model.activityTransitionTask == nil)
        #expect(!model.activityReturnsInline)
        #expect(model.state == .closed)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
    }

    @Test("Enabling Reduce Motion during a fold cancels its deferred destination")
    func reducedMotionDuringFold() async throws {
        let model = model()
        defer { model.cancelActivityTransition() }
        install(.timer, in: model)
        // The bubble's activity, so opening folds first.
        install(.stopwatch, in: model)
        model.expanded = .stopwatch
        model.openedFromBubble = true
        model.open()
        expectHardware(model)
        model.activityReducesMotion = true
        model.close()
        #expect(!model.activityFolded)
        #expect(model.metrics.bodyWidth > model.closedSize.width)
        try await Task.sleep(for: .seconds(NotchModel.activityFoldDuration + 0.12))
        #expect(model.state == .closed && !model.activityFolded)
    }
}
