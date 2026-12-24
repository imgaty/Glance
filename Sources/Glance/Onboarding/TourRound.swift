//
//  TourRound.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import SwiftUI

/// Live Activities on the welcome tour's notch, made up, one after another for as long as their step is on,
/// or in the menu bar while that's pointed at or picked. Pointed at on the card, one shows at once, and again
/// and again until the pointer leaves it.
@MainActor
final class TourRound: ObservableObject {
    /// The one that shows, or on its way there.
    @Published private(set) var shown: PreviewActivity?
    private(set) var inMenuBar = false
    /// Has the menu bar show one, or none; a test's own shows it elsewhere.
    var menuBar: (PreviewActivity?) -> Void = TourMenuBar().show
    private var turns: ActivityTurns?
    private var song: NowPlaying?
    private var pointed: PreviewActivity?
    private var task: Task<Void, Never>?

    /// Those with nothing to be pressed while they only show beside the camera. What's playing stands in for
    /// the battery on a Mac without one.
    static let activities: [PreviewActivity] = [
        .call, .timer, .device, .airDrop,
        .level, .focus, BatteryWatch.hasBattery ? .charging : .announcement, .screenRecording,
        .voiceMemo, .stopwatch, .recognition, .shortcut,
    ]

    /// Long enough to see what it is, one after the other.
    private let holds: Double
    private let rests: Double

    init(holds: Double = 2.8, rests: Double = 0.35) {
        self.holds = holds
        self.rests = rests
    }

    func play(on model: NotchModel, song: NowPlaying, inMenuBar: Bool = false) {
        guard turns?.model !== model || task == nil else { return move(toMenuBar: inMenuBar) }
        self.inMenuBar = inMenuBar
        // Do Not Disturb, whose moon stands for every Focus on the card.
        let focus = FocusChange(name: String(localized: "Focus"), symbol: "moon.fill", state: .on, stateText: String(localized: "On"))
        (turns, self.song) = (ActivityTurns(model: model, rests: rests, holds: holds, width: 460, focus: focus.alert(kind: .focus)), song)
        // The AirPods turn in 3D: read before it's their turn.
        Task { _ = await DeviceTurn.prepare(.airpodsPro2) }
        go(on: shown ?? Self.activities[0])
    }

    func stop() {
        guard let turns else { return }
        task?.cancel()
        (task, self.turns, pointed) = (nil, nil, nil)
        clear(turns)
        shown = nil
    }

    /// Over to the menu bar or back to the notch, at once, with the one that shows.
    private func move(toMenuBar: Bool) {
        guard toMenuBar != inMenuBar, let turns else { return }
        task?.cancel()
        clear(turns)
        inMenuBar = toMenuBar
        go(on: shown ?? Self.activities[0])
    }

    /// Whether one shows where they do now: some macOS only announces, under the menu bar.
    private func fits(_ activity: PreviewActivity) -> Bool { !inMenuBar || MenuBarPill.has(activity) }

    /// The pointer came onto a kind on the card, or left it.
    func point(at activity: PreviewActivity, _ isOn: Bool) {
        guard isOn else {
            if pointed == activity { pointed = nil }
            return
        }
        pointed = activity
        guard activity != shown, fits(activity), let turns else { return }
        task?.cancel()
        clear(turns)
        go(on: activity)
    }

    private func go(on first: PreviewActivity) {
        task?.cancel()
        task = Task { [weak self] in
            var place = Self.activities.firstIndex(of: first) ?? 0
            while let self, let turns = self.turns, let song = self.song, !Task.isCancelled {
                while !self.fits(Self.activities[place]) { place = (place + 1) % Self.activities.count }
                // A call coming in, or a timer that's done, isn't made up, and has the notch first; nor does one
                // come while it's open.
                while !self.inMenuBar, self.isTaken(turns.model) {
                    try? await Task.sleep(for: .seconds(0.3))
                    guard !Task.isCancelled else { return }
                }
                self.shown = Self.activities[place]
                if self.inMenuBar {
                    self.menuBar(Self.activities[place])
                    try? await Task.sleep(for: .seconds(self.holds))
                    guard !Task.isCancelled else { return }
                    self.menuBar(nil)
                } else {
                    await turns.show(Self.activities[place], song: song)
                }
                try? await Task.sleep(for: .seconds(self.rests))
                guard !Task.isCancelled else { return }
                if self.pointed == nil { place = (place + 1) % Self.activities.count }
            }
        }
    }

    private func isTaken(_ model: NotchModel) -> Bool { model.state == .open || model.alert.map { !Self.says($0) } == true }

    /// Whether an announcement can be one of these.
    private static func says(_ alert: NotchAlert) -> Bool { !alert.stays && ![.incomingCall, .timerDone, .alarm].contains(alert.kind) }

    private func clear(_ turns: ActivityTurns) {
        if inMenuBar { menuBar(nil) }
        turns.clear(alert: turns.model.alert.map(Self.says) ?? true)
    }
}
