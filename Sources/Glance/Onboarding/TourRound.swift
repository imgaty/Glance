//
//  TourRound.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import SwiftUI

/// Live Activities on the welcome tour's notch, made up, one after another for as long as their step is on,
/// or in the menu bar while that's picked. One clicked on the card shows at once and stays, until it's clicked
/// again or another is (the user, 2026-12-27: "instead of showing the live activity on hover, it should show on
/// clicking", "clicking to lock it in"). What's only announced goes by itself and comes again, and one that's
/// ended or closed with its own button comes back too (the user, 2026-12-27: "the banners and live activities
/// should loop, when stopped or closed they should reappear a couple of seconds later").
@MainActor
final class TourRound: ObservableObject {
    /// The one that shows, and when it came.
    @Published private(set) var shown: PreviewActivity?
    private var since = Date.now
    @Published private(set) var inMenuBar = false
    var menuBar: MenuBar
    private var turns: ActivityTurns?
    private var song: NowPlaying?
    /// The one that was clicked, for as long as it stays.
    @Published private(set) var locked: PreviewActivity?
    /// The last is over, and the next isn't there yet.
    private var isBetween = false
    /// The one that shows was ended or closed.
    private var isEnded = false
    private var task: Task<Void, Never>?

    /// Those with nothing to be pressed while they only show beside the camera, what's playing first (the user,
    /// 2026-12-24: "so play has more priority in the list"). A screen recording stands in for the battery on a Mac
    /// without one.
    static let activities: [PreviewActivity] = [
        .announcement, .call, .timer, .device,
        .airDrop, .level, .focus, BatteryWatch.hasBattery ? .charging : .screenRecording,
        .voiceMemo, .stopwatch, .recognition, .shortcut,
    ]

    /// macOS's menu bar has none of its own before.
    static let hasMenuBar = if #available(macOS 27.3, *) { true } else { false }

    /// Has the menu bar show one since a time, or none until the next, or none for good. A test's own does it
    /// elsewhere.
    struct MenuBar {
        var prepare: (NowPlaying) -> Void = { _ in }
        var show: (PreviewActivity?, Date) -> Void
        /// The step is over, wherever they showed: nothing's kept ready.
        var end: () -> Void
        /// It's open, or has the pointer on it: it stays for as long.
        var isHeld: () -> Bool = { false }
        /// It was ended on its card, or closed.
        var isOver: () -> Bool = { false }
        /// This macOS has none of its own, or it broke off.
        var isMissing: () -> Bool = { false }
        /// How long what's only announced shows. Nil for one that stays.
        var lasts: (PreviewActivity) -> Double? = { _ in nil }
    }

    /// Long enough to see what it is, one after the other.
    private let holds: Double
    private let rests: Double
    /// Until the same one comes back: as long as the notch leaves out one that's swiped away.
    private let returns: Double

    init(holds: Double = 2.8, rests: Double = 0.35, returns: Double = NotchController.swipedAway / .seconds(1)) {
        self.holds = holds
        self.rests = rests
        self.returns = returns
        if #available(macOS 27.3, *) {
            let bar = TourMenuBar()
            menuBar = MenuBar(
                prepare: bar.prepare, show: bar.show, end: bar.end, isHeld: { bar.isHeld }, isOver: { bar.isOver }, isMissing: { bar.isMissing }, lasts: TourMenuBar.lasts)
        } else {
            menuBar = MenuBar(show: { _, _ in }, end: {})
        }
    }

    func play(on model: NotchModel, song: NowPlaying, inMenuBar: Bool = false) {
        guard turns?.model !== model || task == nil else { return move(toMenuBar: inMenuBar) }
        self.inMenuBar = inMenuBar
        // Do Not Disturb, whose moon stands for every Focus on the card.
        let focus = FocusChange(name: String(localized: "Focus"), symbol: "moon.fill", state: .on, stateText: String(localized: "On"))
        menuBar.prepare(song)
        turns = ActivityTurns(
            model: model, rests: rests, holds: holds, width: 460, focus: focus.alert(kind: .focus), isHeld: { [weak self] in self?.locked != nil },
            isEnded: { [weak self] in self?.isEnded == true })
        self.song = song
        // The AirPods turn in 3D: read before it's their turn.
        Task { _ = await DeviceTurn.prepare(.airpodsPro2) }
        go(on: shown ?? Self.activities[0])
    }

    func stop() {
        guard let turns else { return }
        task?.cancel()
        (task, self.turns) = (nil, nil)
        menuBar.end()
        clearNotch(turns)
        (shown, locked) = (nil, nil)
    }

    /// Over to the menu bar or back to the notch, at once, with the one that shows, which goes on from the time
    /// it's at.
    private func move(toMenuBar: Bool) {
        guard toMenuBar != inMenuBar, let turns else { return }
        task?.cancel()
        toMenuBar ? clearNotch(turns) : menuBar.show(nil, .now)
        inMenuBar = toMenuBar
        go(on: shown ?? Self.activities[0], since: shown == nil ? nil : since)
    }

    private static func next(after one: PreviewActivity) -> PreviewActivity {
        activities[((activities.firstIndex(of: one) ?? -1) + 1) % activities.count]
    }

    /// A kind was clicked on the card. A click on the one that's locked in lets it go, or brings it back at once
    /// while it's away.
    func choose(_ activity: PreviewActivity) {
        guard let turns else { return }
        if activity == locked, !isBetween {
            locked = nil
            return
        }
        locked = activity
        guard activity != shown || isBetween else { return }
        // Lit before anything else is done about it.
        shown = activity
        if !inMenuBar { clearNotch(turns) }
        go(on: activity)
    }

    /// The one that shows was ended with its own button: it goes, and comes back.
    func end() { isEnded = true }

    private func go(on first: PreviewActivity, since start: Date? = nil) {
        task?.cancel()
        task = Task { [weak self] in
            var one = first, start = start
            while let self, let turns = self.turns, let song = self.song, !Task.isCancelled {
                // A call coming in, or a timer that's done, isn't made up, and has the notch first; nor does one
                // come while it's open.
                while !self.inMenuBar, self.isTaken(turns.model) {
                    try? await Task.sleep(for: .seconds(0.3))
                    guard !Task.isCancelled else { return }
                }
                if self.shown != one { self.shown = one }
                (self.since, self.isBetween, self.isEnded, start) = (start ?? .now, false, false, nil)
                if self.inMenuBar { await self.showInMenuBar(one) } else { await turns.show(one, song: song, since: self.since) }
                guard !Task.isCancelled else { return }
                self.isBetween = true
                let comesBack = self.isEnded || self.locked == one
                try? await Task.sleep(for: .seconds(comesBack ? self.returns : self.rests))
                guard !Task.isCancelled else { return }
                if !comesBack { one = Self.next(after: one) }
            }
        }
    }

    /// Until it's had its time, or for as long as it's locked in, unless it's only announced.
    private func showInMenuBar(_ one: PreviewActivity) async {
        menuBar.show(one, since)
        let lasts = menuBar.lasts(one)
        var left = lasts ?? holds, looked = ContinuousClock.now
        while !menuBar.isOver(), left > 0 || lasts == nil && locked != nil {
            try? await Task.sleep(for: .seconds(left > 0 ? min(left, 0.25) : 0.25))
            guard !Task.isCancelled else { return }
            let now = ContinuousClock.now
            // Under the pointer, what's announced has its time stand still, and one that stays has all of it again.
            if !menuBar.isHeld() { left -= (now - looked) / .seconds(1) } else if lasts == nil { left = holds }
            looked = now
        }
        isEnded = menuBar.isOver() && !menuBar.isMissing()
        // There's no waiting for one that never comes.
        if menuBar.isMissing() { locked = nil }
        menuBar.show(nil, .now)
    }

    private func isTaken(_ model: NotchModel) -> Bool { model.state == .open || model.alert.map { !Self.says($0) } == true }

    /// Whether an announcement can be one of these.
    private static func says(_ alert: NotchAlert) -> Bool { !alert.stays && ![.incomingCall, .timerDone, .alarm].contains(alert.kind) }

    private func clearNotch(_ turns: ActivityTurns) { turns.clear(alert: turns.model.alert.map(Self.says) ?? true) }
}
