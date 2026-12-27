//
//  TourRound.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import SwiftUI

/// Live Activities on the welcome tour's notch, made up, one after another for as long as their step is on,
/// or in the menu bar while that's picked. One clicked on the card shows at once and stays, until it's clicked
/// again, another is, or it's ended with its own button (the user, 2026-12-27: "instead of showing the live
/// activity on hover, it should show on clicking", "clicking to lock it in").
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
        /// It went by itself: it was ended on its card.
        var isOver: () -> Bool = { false }
    }

    /// Long enough to see what it is, one after the other.
    private let holds: Double
    private let rests: Double

    init(holds: Double = 2.8, rests: Double = 0.35) {
        self.holds = holds
        self.rests = rests
        if #available(macOS 27.3, *) {
            let bar = TourMenuBar()
            menuBar = MenuBar(prepare: bar.prepare, show: bar.show, end: bar.end, isHeld: { bar.isHeld }, isOver: { bar.isOver })
        } else {
            menuBar = MenuBar(show: { _, _ in }, end: {})
        }
    }

    func play(on model: NotchModel, song: NowPlaying, inMenuBar: Bool = false) {
        MenuBarLiveActivities.shared.tour(true)
        guard turns?.model !== model || task == nil else { return move(toMenuBar: inMenuBar) }
        self.inMenuBar = inMenuBar
        // Do Not Disturb, whose moon stands for every Focus on the card.
        let focus = FocusChange(name: String(localized: "Focus"), symbol: "moon.fill", state: .on, stateText: String(localized: "On"))
        menuBar.prepare(song)
        turns = ActivityTurns(model: model, rests: rests, holds: holds, width: 460, focus: focus.alert(kind: .focus), isHeld: { [weak self] in self?.locked != nil })
        self.song = song
        // The AirPods turn in 3D: read before it's their turn.
        Task { _ = await DeviceTurn.prepare(.airpodsPro2) }
        go(on: shown ?? Self.activities[0])
    }

    func stop() {
        guard let turns else { return }
        MenuBarLiveActivities.shared.tour(false)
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

    /// A kind was clicked on the card. A click on the one that's locked in lets it go.
    func choose(_ activity: PreviewActivity) {
        guard let turns else { return }
        guard activity != locked else { return letGo() }
        locked = activity
        guard activity != shown || isBetween else { return }
        // Lit before anything else is done about it.
        shown = activity
        if !inMenuBar { clearNotch(turns) }
        go(on: activity)
    }

    /// The next has its turn, as once this one was ended with its own button.
    func letGo() { locked = nil }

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
                (self.since, self.isBetween, start) = (start ?? (one == .stopwatch ? .now - ActivityTurns.stopwatch.gone : .now), false, nil)
                if self.inMenuBar {
                    self.menuBar.show(one, self.since)
                    var end = Date.now + self.holds
                    while .now < end || self.locked != nil, !self.menuBar.isOver() {
                        try? await Task.sleep(for: .seconds(self.locked == nil ? min(max(end.timeIntervalSinceNow, 0.01), 0.25) : 0.25))
                        guard !Task.isCancelled else { return }
                        if self.menuBar.isHeld() { end = .now + self.holds }
                    }
                    // Ended on its card.
                    if self.menuBar.isOver() { self.letGo() }
                    self.menuBar.show(nil, .now)
                } else {
                    await turns.show(one, song: song, since: self.since)
                }
                self.isBetween = true
                try? await Task.sleep(for: .seconds(self.rests))
                guard !Task.isCancelled else { return }
                one = Self.next(after: one)
            }
        }
    }

    private func isTaken(_ model: NotchModel) -> Bool { model.state == .open || model.alert.map { !Self.says($0) } == true }

    /// Whether an announcement can be one of these.
    private static func says(_ alert: NotchAlert) -> Bool { !alert.stays && ![.incomingCall, .timerDone, .alarm].contains(alert.kind) }

    private func clearNotch(_ turns: ActivityTurns) { turns.clear(alert: turns.model.alert.map(Self.says) ?? true) }
}
