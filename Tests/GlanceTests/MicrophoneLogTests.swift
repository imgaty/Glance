//
//  MicrophoneLogTests.swift
//  GlanceTests
//
//  Created by Gaty on 24/12/2026.
//

import Foundation
import Testing
@testable import Glance

@MainActor
@Suite("A call that was already going on")
struct MicrophoneLogTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func line(_ apps: String, _ after: TimeInterval) -> MicrophoneLog.Line {
        .init(text: "Sorted active attributions from SystemStatus update: [\(apps)]", date: start + after)
    }
    private let discord = "[mic] Discord (com.hnc.Discord)", other = "[mic] Glance (dev.vibe.Glance)"

    @Test("It began as its app last took the microphone, whoever else used it and however briefly it let go")
    func began() {
        let lines = [
            line("[scr] Discord (com.hnc.Discord)", 0), line(discord, 60), line(other, 100), line(discord, 400), line("\(discord), \(other)", 500),
            line(other, 520), line("\(other), \(discord)", 526), line(discord, 900),
        ]
        #expect(MicrophoneLog.start(of: "com.hnc.Discord", in: lines)?.date == start + 400)
        #expect(MicrophoneLog.start(of: "com.hnc.Discord.helper", in: lines)?.isFirst == false)
        #expect(MicrophoneLog.start(of: "com.hnc.Discord", in: Array(lines.dropFirst(3)))?.isFirst == true)
        #expect(MicrophoneLog.start(of: "us.zoom.xos", in: lines) == nil)
    }

    /// Reads this Mac's log, so only by hand: `GLANCE_MIC_LOG=com.hnc.Discord`.
    @Test("Found in the log itself", .enabled(if: ProcessInfo.processInfo.environment["GLANCE_MIC_LOG"] != nil))
    func real() {
        let began = Date.now, found = MicrophoneLog.start(of: ProcessInfo.processInfo.environment["GLANCE_MIC_LOG"] ?? "")
        print("MICLOG", found.map { "\($0)" } ?? "none", "in", Date.now.timeIntervalSince(began))
    }

    @Test("Its time goes from then on, but its app's own wins")
    func clock() {
        var clock = CallClock()
        let now = start + 20_000
        #expect(clock.going(shown: nil, at: now, waitsForTime: false) == now)
        clock.began(start)
        #expect(clock.going(shown: nil, at: now + 1, waitsForTime: false) == start)
        let shown = clock.going(shown: 90, at: now + 2, waitsForTime: false)
        #expect(shown.map { abs($0.timeIntervalSince(now + 2 - 90)) < 2 } == true)
    }

    @Test("The tour's buttons pause and go on with what it made up")
    func buttons() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .current, hasCamera: true), now = Date.now
        model.rehearses = true
        model.timer = .running(until: now + 200, total: 300)
        model.clockActions.toggleTimer()
        guard case .paused(let left, 300)? = model.timer else { return #expect(Bool(false)) }
        #expect(abs(left - 200) < 1)
        model.clockActions.toggleTimer()
        #expect(model.timer.map { abs($0.left() - 200) < 1 } == true)
        model.stopwatch = .running(since: now - 30)
        model.clockActions.startStopStopwatch()
        #expect(model.stopwatch.map { !$0.isRunning && abs($0.elapsed() - 30) < 1 } == true)
        model.clockActions.resetStopwatch()
        #expect(model.stopwatch == .stopped(elapsed: 0))
        model.screenRecording = .recording(since: now - 5)
        model.stopRehearsed(.screenRecording)
        #expect(model.screenRecording?.isSaved == true)
        var ended = 0
        model.endRehearsed = { ended += 1 }
        model.madeUpCallActions.end()
        #expect(ended == 1 && CallMicrophone.madeUp !== CallMicrophone.shared)
    }
}
