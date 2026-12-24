import Foundation
import Testing

@testable import Glance

@Suite("What the skip buttons do")
struct RemoteControlsTests {
    @Test("An app that says nothing keeps previous and next, and holding does nothing")
    func saysNothing() {
        let remote = RemoteControls(nil)
        #expect(remote.back == .track)
        #expect(remote.ahead == .track)
        #expect(!remote.holds(forward: true) && !remote.holds(forward: false))
        #expect(!remote.movesPosition)
    }

    @Test("An app's own skip lengths win over previous and next, as in macOS's own activity")
    func appSkips() {
        let remote = RemoteControls(["previous": true, "next": true, "skipBackward": 15.0, "skipForward": 30.0])
        #expect(remote.back == .skip(-15))
        #expect(remote.ahead == .skip(30))
        #expect(!remote.movesPosition)
    }

    @Test("Without previous or next, the button does nothing")
    func nothing() {
        let remote = RemoteControls(["next": true])
        #expect(remote.back == RemoteControls.Action.none)
        #expect(remote.ahead == .track)
    }

    @Test("The DJ can be skipped while it talks, though Spotify says there's nothing next")
    func djTalks() {
        for said: [String: Any] in [["previous": false, "next": false], [:], ["skipForward": 15.0]] {
            let remote = RemoteControls(said, dj: true)
            #expect(remote.ahead == .track)
            #expect(remote.back == RemoteControls.Action.none)
        }
        #expect(RemoteControls([:]).ahead == RemoteControls.Action.none)
    }

    @Test("In the player, next stays on through the DJ's words, then follows Spotify again")
    @MainActor
    func djInPlayer() {
        let player = NowPlaying(followsPlayers: false)
        var report: [String: Any] = [
            "app": PlayerScripting.spotify, "playing": true, "title": "Up next", "artist": "DJ X", "album": "DJ", "duration": 0.0, "elapsed": 0.0,
            "mediaType": "music", "artwork": "", "controls": [String: Any](),
        ]
        player.apply(report)
        #expect(player.djTalking && player.remote.ahead == .track)
        // Marked as a podcast, so that nothing's looked up for it here.
        report.merge(["title": "A Song", "album": "An Album", "duration": 200.0, "mediaType": "podcast"]) { _, new in new }
        player.apply(report)
        #expect(!player.djTalking && player.remote.ahead == RemoteControls.Action.none)
        // The DJ still chooses the music, and Spotify says there's nothing next for a moment more.
        player.setDemoOptions(PlaybackOptions(dj: true))
        player.apply(report)
        #expect(!player.djTalking && player.djPlaying && player.remote.ahead == .track)
    }

    @Test("Holding rewinds or fast forwards only when the app allows it")
    func holding() {
        let remote = RemoteControls(["next": true, "previous": true, "fastForward": true])
        #expect(remote.holds(forward: true))
        #expect(!remote.holds(forward: false))
    }

    @Test("A video skips by ten seconds in any app, moving the position when the app can't skip")
    func video() {
        let remote = RemoteControls(["next": true, "previous": true], video: true)
        #expect(remote.back == .skip(-10))
        #expect(remote.ahead == .skip(10))
        #expect(remote.movesPosition)
        #expect(RemoteControls(nil, video: true).ahead == .skip(10))
    }

    @Test("A video whose app skips keeps the app's own skip")
    func videoWithAppSkips() {
        let remote = RemoteControls(["skipBackward": 15.0, "skipForward": 15.0], video: true)
        #expect(remote.back == .skip(-15))
        #expect(!remote.movesPosition)
    }

    @Test("A browser's video is moved to the second, whatever its page's own skip does, when it can be moved")
    func pageVideo() {
        let said: [String: Any] = ["skipBackward": 10.0, "skipForward": 10.0]
        let moved = RemoteControls(said, video: true, seeks: true, page: true)
        #expect(moved.ahead == .skip(10) && moved.back == .skip(-10))
        #expect(moved.movesPosition)
        #expect(!RemoteControls(said, video: true, seeks: false, page: true).movesPosition)
        #expect(!RemoteControls(said, video: false, seeks: true, page: true).movesPosition)
    }
}

@Suite("A browser's page that skips its own length")
struct PageSkipTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test("Five seconds where the button says ten takes one more, playing or not")
    func fiveForTen() throws {
        let skip = PageSkip(by: 10, from: 100, began: start)
        // It hasn't moved yet, only played on.
        #expect(skip.got(to: 100.3, at: start + 0.3, rate: 1) == nil)
        let got = try #require(skip.got(to: 105.4, at: start + 0.4, rate: 1))
        #expect(abs(got.step - 5) < 0.01 && got.more == 1)
        #expect(PageSkip(by: -10, from: 100, began: start).got(to: 95, at: start + 0.4, rate: 0)?.more == -1)
    }

    @Test("A page that goes the whole ten takes no more")
    func wholeTen() {
        #expect(PageSkip(by: 10, from: 100, began: start).got(to: 110, at: start + 0.2, rate: 0)?.more == 0)
    }

    @Test("Pressed again before it got there, it makes up for both, even back again")
    func again() {
        var skip = PageSkip(by: 10, from: 100, began: start)
        skip.by += 10
        #expect(skip.got(to: 105, at: start + 0.2, rate: 0)?.more == 3)
        skip.by -= 20
        #expect(skip.got(to: 105, at: start + 0.2, rate: 0)?.more == -1)
    }

    @Test("Once known, all at once, and never many")
    func known() {
        #expect(PageSkip.count(10, step: 5) == 2)
        #expect(PageSkip.count(-10, step: 5.1) == -2)
        #expect(PageSkip.count(10, step: 10) == 1)
        #expect(PageSkip.count(10, step: 1) == PageSkip.most)
        #expect(PageSkip(by: 10, from: 0, began: start).waits(at: start + 1))
        #expect(!PageSkip(by: 10, from: 0, began: start).waits(at: start + 2))
    }
}

@Suite struct HeldScanTests {
    /// Steps at the ticks Music's timer takes them, by its lengths: 5 s plus 0.15 s × n².
    @Test func stepsGrowAndCloseUp() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var scan = HeldScan(forward: true, from: start)
        var position: TimeInterval = 10
        var taken: [(at: Double, by: Double)] = []
        for tick in 1...20 {
            // A millisecond late, as a timer's ticks come, never right on a step's time.
            let now = start + Double(tick) * HeldScan.tick + 0.001
            guard let step = scan.step(at: now, from: position, duration: 600) else { continue }
            taken.append((now.timeIntervalSince(start), step.position - position))
            position = step.position
        }
        let at = taken.map { ($0.at * 10).rounded() / 10 }
        let by = taken.map { ($0.by * 1000).rounded() / 1000 }
        #expect(at == [0.2, 0.6, 1.0, 1.4, 1.8, 2.2, 2.6, 2.8, 3.2, 3.4, 3.6, 4.0])
        #expect(by.prefix(4) == [5.15, 5.6, 6.35, 7.4])
        #expect(by.suffix(2) == [20, 20])
    }

    @Test func rewindStopsAtTheStart() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var scan = HeldScan(forward: false, from: start)
        let step = scan.step(at: start + HeldScan.tick, from: 3, duration: 200)
        #expect(step?.position == 0)
        #expect(step?.ends == true)
    }

    @Test func fastForwardStopsAtTheEnd() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var scan = HeldScan(forward: true, from: start)
        let step = scan.step(at: start + HeldScan.tick, from: 198, duration: 200)
        #expect(step?.position == 200)
        #expect(step?.ends == true)
    }
}
