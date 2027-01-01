//
//  MainThreadWatchTests.swift
//  GlanceTests
//
//  Created by Gaty on 08/11/2026.
//

import AppKit
import Testing

@testable import Glance

/// How often in a row the main thread hasn't answered, which stops a frozen Glance.
@Suite("Main thread watch", .serialized)
@MainActor
struct MainThreadWatchTests {
    @Test("Responsive menu and modal loops answer even while a main-queue task is open", arguments: [RunLoop.Mode.eventTracking, .modalPanel])
    func menuTracking(mode: RunLoop.Mode) async {
        _ = NSApplication.shared
        let watch = MainThreadWatch()
        let unanswered = await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                // A menu can run this nested loop without returning from its caller.
                let timer = Timer(timeInterval: 0.05, repeats: true) { _ in watch.ask() }
                RunLoop.current.add(timer, forMode: mode)
                let end = Date.now.addingTimeInterval(0.8)
                while Date.now < end { RunLoop.current.run(mode: mode, before: end) }
                timer.invalidate()
                continuation.resume(returning: watch.unanswered)
            }
        }
        // Of some sixteen, all but one that was just asked.
        #expect(unanswered <= 1)
    }

    @Test("Questions count while the main thread is busy, and no longer once it answers")
    func silence() async throws {
        let watch = MainThreadWatch()
        for _ in 0..<MainThreadWatch.limit { watch.ask() }
        // The main thread held, as when frozen: they wait.
        stallMainThread()
        #expect(watch.unanswered == MainThreadWatch.limit)
        // Free again, it answers, as soon as the main thread gets to it.
        #expect(await eventually { watch.unanswered == 0 })
    }

    @Test("However long one question waits, as while the Mac hibernates, it's one")
    func hibernation() {
        let watch = MainThreadWatch()
        watch.ask()
        stallMainThread()
        #expect(watch.unanswered == 1)
    }

    /// Deliberately block rather than suspend: the watchdog must detect a thread that cannot run.
    private func stallMainThread() { Thread.sleep(forTimeInterval: 1.2) }

}
