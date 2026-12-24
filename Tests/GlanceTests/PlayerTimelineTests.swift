//
//  PlayerTimelineTests.swift
//  GlanceTests
//
//  Created by Gaty on 13/11/2026.
//

import Carbon.HIToolbox
import Testing

@testable import Glance

@MainActor
@Suite("Player timeline availability")
struct PlayerTimelineTests {
    @Test("Unknown and invalid durations have no seekable timeline", arguments: [0.0, -1, .infinity, -.infinity, .nan])
    func unknownDuration(_ duration: Double) {
        #expect(!NowPlayingView.timelineAvailable(hasMedia: true, duration: duration, djTalking: false))
    }

    @Test("A duration only belongs to loaded media, and not to the DJ's speech")
    func context() {
        #expect(NowPlayingView.timelineAvailable(hasMedia: true, duration: 180, djTalking: false))
        #expect(!NowPlayingView.timelineAvailable(hasMedia: false, duration: 180, djTalking: false))
        #expect(!NowPlayingView.timelineAvailable(hasMedia: true, duration: 180, djTalking: true))
    }

    @Test("Losing the duration clears the seek focus and leaves playback reachable")
    func durationChanges() {
        let keys = PlayerKeys()
        keys.usable = [.position, .playPause]
        keys.focus(on: .position)
        let timed = NowPlayingView.timelineAvailable(hasMedia: true, duration: 0, djTalking: false)
        keys.usable = (timed ? [.position] : []) + [.playPause]
        #expect(keys.focus == nil)
        #expect(keys.typed(key: kVK_Tab, shift: false, hasMedia: true) == .moved)
        #expect(keys.focus == .playPause)
        #expect(keys.typed(key: kVK_Space, shift: false, hasMedia: true) == .pressed)
    }
}

@Suite("Stretching the timeline past its ends")
struct TimelineStretchTests {
    /// The row's width in the activity drawn for the measurements, times included.
    private let row = 321.0

    @Test("Inside the bar, a drag goes where the pointer takes it")
    func inside() {
        #expect(TimelineStretch.held(0) == 0)
        #expect(TimelineStretch.held(0.3) == 0.3)
        #expect(TimelineStretch.held(1) == 1)
        #expect(TimelineStretch.scale(0.3) == CGSize(width: 1, height: 1))
    }

    @Test(
        "Past the end, it stretches as the activity's bar did, drawn for real",
        // The pointer's travel past the end, and how far the bar's end went, in points of a 252 point
        // bar that starts 31 points into the row.
        arguments: [(5.0, 0.34), (20, 1.255), (80, 3.765), (320, 7.54), (1280, 10.06), (5120, 10.97)])
    func pastTheEnd(travel: Double, moved: Double) {
        let place = TimelineStretch.held(1 + travel / row)
        let wider = TimelineStretch.scale(place).width - 1
        #expect(abs(wider * (31 + 252) - moved) < 0.03)
    }

    @Test("It never stretches more than 4% wider or 20% thinner, and the start is the end's mirror")
    func limits() {
        let far = TimelineStretch.scale(TimelineStretch.held(1000))
        #expect(far.width < 1.04 && far.width > 1.0399)
        #expect(far.height > 0.8 && far.height < 0.8002)
        #expect(abs(TimelineStretch.held(-0.25) + (TimelineStretch.held(1.25) - 1)) < 1e-12)
        let before = TimelineStretch.scale(-0.01), after = TimelineStretch.scale(1.01)
        #expect(abs(before.width - after.width) < 1e-9 && abs(before.height - after.height) < 1e-9)
    }
}
