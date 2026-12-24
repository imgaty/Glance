import Foundation

/// What the playing app lets the player's skip buttons do, as it tells macOS. macOS's own Now Playing
/// activity, read from NowPlayingUI, picks each button from it: back or ahead by the app's own number
/// of seconds (ten when it gives none) when the app allows skipping, else previous or next, else
/// nothing; held, rewinding or fast forwarding, when the app allows that. A video skips by seconds
/// in every app that lets it: by ten, moving the position itself, when the app has no skipping of
/// its own but can be moved.
struct RemoteControls: Equatable {
    var previous = true
    var next = true
    var rewind = false
    var fastForward = false
    /// Seconds, when the app skips by them.
    var skipBackward: Double?
    var skipForward: Double?
    /// The skips are a video's, from an app without skipping: they move the position instead.
    var movesPosition = false
    /// The app lets the player move it to a position: macOS's own timeline is dragged only then
    /// (TimelineControlViewModel's canSeek). True when the app says nothing either way.
    var seeks = true

    /// A video's skip, when the app gives none.
    static let videoSkip: Double = 10

    /// What one of the two buttons does.
    enum Action: Equatable {
        case track
        case skip(Double)
        case none
    }

    init() {}

    /// From the helper's report. Without one, previous and next, as an app that says nothing has.
    /// A video's skips move the position only where the app lets them. `page`: a browser's, which says
    /// it skips by ten seconds for any page, while the page goes as far as it likes, as YouTube's five;
    /// one that can be moved is moved by those ten itself (see `PageSkip` for one that can't).
    /// `dj`: Spotify's DJ chooses the music; through its words, and for a moment after, Spotify says
    /// there's nothing next, but goes on to it all the same when asked itself (see `NowPlaying.next`).
    init(_ said: [String: Any]?, video: Bool = false, seeks: Bool = true, page: Bool = false, dj: Bool = false) {
        self.seeks = seeks
        if let said {
            previous = said["previous"] as? Bool ?? false
            next = said["next"] as? Bool ?? false
            rewind = said["rewind"] as? Bool ?? false
            fastForward = said["fastForward"] as? Bool ?? false
            skipBackward = (said["skipBackward"] as? NSNumber)?.doubleValue
            skipForward = (said["skipForward"] as? NSNumber)?.doubleValue
        }
        if dj {
            next = true
            skipForward = nil
            return
        }
        guard video, seeks, page || skipBackward == nil || skipForward == nil else { return }
        skipBackward = skipBackward ?? Self.videoSkip
        skipForward = skipForward ?? Self.videoSkip
        movesPosition = true
    }

    var back: Action { skipBackward.map { .skip(-$0) } ?? (previous ? .track : .none) }
    var ahead: Action { skipForward.map { .skip($0) } ?? (next ? .track : .none) }

    /// Whether holding the button rewinds or fast forwards.
    func holds(forward: Bool) -> Bool { forward ? fastForward : rewind }
}

/// The first skip in a browser's page that can't be moved to a position. The page decides how far it
/// goes, whatever it's asked: YouTube's goes five seconds where the button says ten. So once the browser
/// says where it got to, it's skipped again for what's left, and from then on as many times at once.
struct PageSkip {
    /// How long the page has to get there.
    static let within: TimeInterval = 1.5
    /// The most skips at once, should a page go hardly anywhere.
    static let most = 6

    /// How far, ahead or back, in seconds; pressed again before it got there, so much further.
    var by: Double
    let from: Double
    let began: Date

    func waits(at now: Date) -> Bool { now.timeIntervalSince(began) < Self.within }

    /// How many skips go that far, back for less than nothing, each as long as one of the page's.
    static func count(_ seconds: Double, step: Double) -> Int {
        min(max(Int((seconds / step).rounded()), -most), most)
    }

    /// Where the page has got to: how long one of its skips is, and how many more it takes, nil while
    /// it hasn't moved. Playing meanwhile isn't moving.
    func got(to position: Double, at now: Date, rate: Double) -> (step: Double, more: Int)? {
        let moved = position - from - now.timeIntervalSince(began) * rate
        guard abs(moved) >= 1 else { return nil }
        return (abs(moved), Self.count(by - moved, step: abs(moved)))
    }
}

/// Music's own fast forward and rewind, read from its code, for when its player can't scan: a tick
/// every 0.2 s; a step at the first tick, the next 0.5 s after it, each gap 1/30 s shorter than
/// the one before down to 0.25 s; each step 5 s on plus 0.15 s × the square of its number, which
/// stops growing at the tenth. Past the start it stops at the start, past the end at the end.
struct HeldScan {
    static let tick: TimeInterval = 0.2
    /// Each step's own part, in milliseconds, as Music counts.
    static let length = 5000

    private let length: Int
    private var next: Date
    private var gap: TimeInterval = 0.5
    private var count = 0

    init(forward: Bool, from start: Date) {
        length = forward ? Self.length : -Self.length
        next = start
    }

    /// Where a tick at `now` moves the song from `position`, nil while the next step isn't due.
    /// `ends` when the step reached the start or the end, which ends the scan.
    mutating func step(at now: Date, from position: TimeInterval, duration: TimeInterval) -> (position: TimeInterval, ends: Bool)? {
        guard now >= next else { return nil }
        next += gap
        gap = max(gap - 1.0 / 30, 0.25)
        count = min(count + 1, 10)
        // Whole milliseconds, divided as Music divides them: toward zero.
        let moved = length * count * count * 3 / 100 + length + Int(position * 1000)
        if moved < 0 { return (0, true) }
        if moved > Int(duration * 1000) { return (duration, true) }
        return (Double(moved) / 1000, false)
    }
}
