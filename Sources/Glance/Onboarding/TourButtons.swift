//
//  TourButtons.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import SwiftUI

/// The buttons of the tour's Live Activities, which are made up: they work on those alone, never on a real timer
/// or recording, so they need no permission either (the user, 2026-12-24: "the timer and clock controls dont work
/// on the onboarding").
extension NotchModel {
    private func turn(_ change: () -> Void) { withAnimation(IslandMotion.resize, change) }

    var clockActions: ClockActions {
        guard rehearses else { return ClockActions() }
        return ClockActions(
            canControl: true,
            toggleTimer: { [weak self] in
                guard let self, let timer else { return }
                turn { self.timer = timer.turned }
            },
            cancelTimer: { [weak self] in self?.endRehearsed?() },
            repeatTimer: {},
            dismissRing: { [weak self] in self?.endRehearsed?() },
            startStopStopwatch: { [weak self] in
                guard let self, let stopwatch else { return }
                turn { self.stopwatch = stopwatch.turned }
            },
            resetStopwatch: { [weak self] in
                guard let self, let stopwatch else { return }
                turn { self.stopwatch = stopwatch.isRunning ? .running(since: .now) : .stopped(elapsed: 0) }
            })
    }

    /// A made-up call's, which never reach a real one: End closes it, and the others do nothing.
    var madeUpCallActions: CallActions {
        CallActions(openSource: {}, accept: {}, decline: {}, end: { [weak self] in self?.endRehearsed?() }, output: { _ in })
    }

    /// Stops the recording made up: the screen's is saved, as a real one is, and goes a while after, and a voice memo
    /// goes at once.
    func stopRehearsed(_ activity: Activity) {
        guard activity == .screenRecording, let recording = screenRecording, recording.isRecording else {
            endRehearsed?()
            return
        }
        let folder = FileManager.default.displayName(atPath: NSHomeDirectory() + "/Desktop")
        turn { screenRecording = .saved(length: recording.length(), folder: folder, preview: ActivityBench.photo()) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(ScreenRecordingWatch.savedFor))
            if self?.screenRecording?.isSaved == true { self?.endRehearsed?() }
        }
    }
}

extension NotchTimer.State {
    /// Paused, or going on from where it was.
    var turned: Self {
        switch self {
        case .running: .paused(left: left(), total: total)
        case .paused(let left, let total): .running(until: .now + left, total: total)
        }
    }
}

extension Stopwatch {
    /// Stopped, or going on from where it was.
    var turned: Self { isRunning ? .stopped(elapsed: elapsed()) : .running(since: .now - elapsed()) }
}
