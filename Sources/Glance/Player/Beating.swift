//
//  Beating.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import SwiftUI

/// What's drawn again several times a second, `every` so often, and held still while `paused`.
///
/// SwiftUI's own timelines work out the whole view they're in at every one of the screen's frames
/// once their next time is under about a quarter of a second away, however few of those draw
/// anything: 126 passes a second for a bar drawn 15 times (measured 2026-12-19). In the notch that
/// kept a core busy for as long as a song's progress showed. Here nothing runs between two beats.
/// What moves at every frame still belongs in a `TimelineView`, and what's every half second or
/// slower too: there it rests as it should.
struct Beating<Content: View>: View {
    let every: TimeInterval
    var paused = false
    /// What to draw, with the time it is.
    @ViewBuilder let content: (Date) -> Content
    @State private var beat = 0

    var body: some View {
        // Read, so each beat draws it again.
        let _ = beat
        content(.now)
            .task(id: "\(paused) \(every)") {
                guard !paused, every > 0 else { return }
                let clock = ContinuousClock()
                var next = clock.now
                while !Task.isCancelled {
                    // From the last beat, not from when it was drawn, so they keep time; one that comes
                    // late, after the Mac slept say, starts them over.
                    next = max(next + .seconds(every), clock.now)
                    try? await clock.sleep(until: next, tolerance: .milliseconds(2))
                    guard !Task.isCancelled else { return }
                    beat &+= 1
                }
            }
    }
}
