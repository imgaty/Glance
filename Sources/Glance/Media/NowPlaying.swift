//
//  NowPlaying.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI
import os

/// Whatever the system is playing, from any app, read through NowPlayingHelper running inside perl.
@MainActor
final class NowPlaying: ObservableObject {
    @NotchValue private(set) var title = ""
    @NotchValue private(set) var artist = ""
    @NotchValue private(set) var album = ""
    /// The album's id in Apple's catalog, when the playing app knows it (Music does).
    @NotchValue private(set) var albumID: Int?
    /// The song's id in Apple's catalog, when the playing app knows it (Music does), by which
    /// Music's own lyrics for it are found.
    private(set) var songID: Int?
    /// The song is marked explicit, which Music reports.
    @NotchValue private(set) var explicit = false
    /// Who wrote the song, which Music reports.
    @NotchValue private(set) var composer = ""
    /// The lyrics the user's library in Music has for the song, as the user wrote them.
    private(set) var savedLyrics = ""
    /// The cover is the user's own, not the one Apple has for the song.
    @NotchValue private(set) var hasOwnCover = false
    /// The song as macOS names it, where the user's library names it otherwise (see `LibrarySong`).
    private var reported: CatalogSong?
    /// The song by the names Apple's catalog knows it by, which is looked up by them: not by those the
    /// user gave it.
    var catalogSong: CatalogSong { reported ?? CatalogSong(title: title, artist: artist, album: album, duration: duration) }
    struct CatalogSong: Equatable {
        var title: String, artist: String, album: String, duration: Double
    }
    /// Something is loaded and it's a song, not a video, a podcast or an audiobook, so it can have
    /// lyrics.
    @NotchValue private(set) var isSong = false
    @NotchValue private(set) var duration: Double = 0
    @NotchValue private(set) var isPlaying = false
    @NotchValue private(set) var artwork: NSImage? { didSet { if artwork !== oldValue { light(by: artwork) } } }
    /// The cover whose colors light the open player (see `light(by:)`).
    @NotchValue private(set) var lightArtwork: NSImage?
    /// The wait for a new song's cover, which the last one's light stays on for.
    private var lightDue: Task<Void, Never>?
    @NotchValue private(set) var appIcon: NSImage?
    /// The artwork's colors mixed into one, for the glow and the progress bar.
    @NotchValue private(set) var accent = Color.white
    /// Shuffle, repeat and favorite, where the playing app lets other apps change them.
    @NotchValue private(set) var options = PlaybackOptions()
    /// Counts the songs switched to while the player shows that are favorites, once Music says so:
    /// the star plays its save effect for each, as saving one does.
    @NotchValue private(set) var favoritesSwitchedTo = 0
    /// The playing app, when it's one the user chose to show.
    @NotchValue private(set) var appBundleID: String?
    /// What the playing app lets the skip buttons do.
    @NotchValue private(set) var remote = RemoteControls()
    /// Whether the song can be moved to a position from here: always in Music and Spotify, which are
    /// told by script; elsewhere when the app lets the system's remote move it.
    var canSeek: Bool { directApp != nil || remote.seeks }
    /// The latest report and artwork, kept so they can be shown again when the chosen sources change.
    private var latest: [String: Any] = [:]
    private var latestArtwork: String?
    private var shownArtwork: String?
    private var shownSources = ""
    /// Music or Spotify, read directly while the system's Now Playing belongs to an app that's off.
    private var directApp: String? {
        // Whether the song can be moved follows it.
        didSet { if directApp != oldValue { objectWillChange.send() } }
    }
    private var directPoll: Task<Void, Never>?
    private var directArtwork: (track: String, base64: String?)?
    /// The song whose artwork Spotify was last asked for.
    private var spotifyArtworkAsked: String?
    /// Songs Apple's catalog was asked about, and what it said.
    private var explicitAsked: Set<String> = []
    private var catalogExplicit: [String: Bool] = [:]
    private var lastShownApp: String?
    /// The read-back that follows a change to shuffle, repeat or favorite.
    private var settle: Task<Void, Never>?
    /// When a setting was last changed from here, which Spotify takes a moment to report.
    private var changedAt = Date.distantPast
    private var requestedRepeat: RepeatMode?
    /// After a press of the star, what it asked for: Music takes seconds to save a song new to the
    /// library, and says it isn't a favorite until then.
    private var heldFavorite: (value: Bool, track: String, until: Date)?
    /// When the star was last pressed, until Music agrees: how long Music takes goes in the log.
    private var favoritePressedAt: Date?
    /// What the star does, in the system log, so a slow save can be timed.
    nonisolated static let favoriteLog = Logger(subsystem: "dev.vibe.Glance", category: "favorite")
    /// Each step of a press of the DJ's button, to tell where one that does nothing stops.
    nonisolated static let djLog = Logger(subsystem: "dev.vibe.Glance", category: "dj")

    // The position as last reported, which the clock advances while playing.
    private var elapsed: Double = 0 {
        // Playing, what shows it follows a clock of its own; paused, it only moves when it's moved.
        didSet { if !isPlaying, elapsed != oldValue { objectWillChange.send() } }
    }
    private var reportedAt = Date()
    private var rate: Double = 1
    /// After a play/pause click, the state it set, held until the helper agrees or briefly
    /// disagrees; reports already on their way would otherwise flip it back and forth.
    private var heldPlaying: (value: Bool, until: Date)?

    /// The song Music plays, as the user's library has it, and the one it was last asked for.
    private var library: LibrarySong?
    private var libraryAsked: String?
    private var libraryRead: Task<Void, Never>?
    /// A new song waits for Music's answer, so it never shows as macOS names it first.
    private var awaitsLibrary = false
    private let readLibrary: @Sendable () async -> LibrarySong?
    /// Whether the library's cover is another than the one macOS gives, for the last two compared.
    private var coverCompared: (key: String, encoded: String, isOwn: Bool)?
    /// How long a new song waits, in seconds: Music answers in 5 to 70 ms (macOS 27.3).
    nonisolated static let libraryWait = 0.25

    /// Plays a made-up song, for the welcome tour's pictures, rather than what the Mac plays.
    private(set) var isDemo = false
    /// Where its lyrics come from: the playing app or LRCLIB, or for the made-up song, the song itself.
    private(set) var lyricsStore = LyricsStore.shared
    private var demoLoop: Task<Void, Never>?
    private var demoLookup: Task<Void, Never>?

    private var helper: Process?
    /// Where the helper reads what it's asked, and `receive` what it answers.
    var commands: FileHandle? {
        // Asked anything once it has quit, as it's a few seconds before it's back, it would take Glance with it.
        didSet { if let commands { _ = fcntl(commands.fileDescriptor, F_SETNOSIGPIPE, 1) } }
    }
    private var buffer = Data()

    /// Presentation fixtures can apply reports without polling real players or following their audio.
    private let followsPlayers: Bool
    /// The same controls can be exercised against a made-up player without sending commands to apps.
    enum DemoCommand: Equatable {
        case playPause, previous, next, openSource, differentDJPicks
        case seek(Double), shuffle(Bool), repeatMode(RepeatMode), favorite(Bool)
    }
    private let demoCommand: ((DemoCommand) -> Void)?

    init(
        followsPlayers: Bool = true, lyrics: LyricsStore? = nil, library: @escaping @Sendable () async -> LibrarySong? = { await PlayerScripting.librarySong() },
        onDemoCommand: ((DemoCommand) -> Void)? = nil
    ) {
        if let lyrics { lyricsStore = lyrics }
        readLibrary = library
        self.followsPlayers = followsPlayers
        isDemo = !followsPlayers
        demoCommand = followsPlayers ? nil : onDemoCommand
    }

    /// Seed only made-up players; a live player's options always come from its source app.
    /// `saved`: the song has just been, for the star to say so.
    func setDemoOptions(_ options: PlaybackOptions, saved: Bool = false) {
        guard isDemo else { return }
        self.options = options
        if saved { favoritesSwitchedTo += 1 }
    }

    /// Returns true when this request belongs to the demo and must not reach a real player.
    private func recordDemo(_ command: DemoCommand) -> Bool {
        guard isDemo else { return false }
        demoCommand?(command)
        return true
    }

    var hasMedia: Bool { !title.isEmpty }

    /// Spotify's DJ is talking: what it says plays as a song of no length on an album called DJ.
    var djTalking: Bool { appBundleID == PlayerScripting.spotify && album == "DJ" && duration <= 0 && hasMedia }

    /// Spotify's DJ is choosing the music, or talking about it.
    var djPlaying: Bool { options.dj || djTalking }
    /// Whether the DJ chooses the music, from what Spotify has shown of it.
    private var djReading = DJReading()
    /// How soon to read Spotify's bar again: soon while the DJ may have just stopped.
    var djCheck: TimeInterval { djReading.unsure(at: .now) ? DJReading.soon : DJReading.usual }

    /// The song, as the lookups made for it are kept.
    private var track: String { title + "\u{1F}" + artist }

    /// How far from where a paused song shows a player's report may be and still be the same place:
    /// players report where they were a moment ago, not where they stopped. Further, it was moved.
    private nonisolated static let pausedSlip = 5.0

    /// Where a report puts the song: where it says, or where it was if it doesn't say and it's the
    /// same song; a new song without one starts at the beginning.
    nonisolated static func reportedPosition(_ reported: Double?, shown: Double, sameSong: Bool) -> Double {
        reported ?? (sameSong ? shown : 0)
    }

    /// Where a paused song stays: where it's shown, unless the report says it was moved. `movedOn`:
    /// where the report puts it now, when it still says the song moves, from where it was then;
    /// taken as where it stopped, it put the bar back where the song last started, then forward
    /// again as the next report came (the user, 2026-12-13).
    nonisolated static func pausedPosition(reported: Double, movedOn: Double? = nil, shown: Double) -> Double {
        let same = abs(reported - shown) < pausedSlip || movedOn.map { abs($0 - shown) < pausedSlip } == true
        return same ? shown : reported
    }

    func position(at date: Date) -> Double {
        let position = isPlaying ? elapsed + date.timeIntervalSince(reportedAt) * rate : elapsed
        return duration > 0 ? min(max(position, 0), duration) : max(position, 0)
    }

    func togglePlayPause() {
        if !recordDemo(.playPause) { command("toggle", .playPause) }
        // Answer the click at once; the helper's report confirms it a moment later.
        elapsed = position(at: .now)
        reportedAt = .now
        isPlaying.toggle()
        heldPlaying = (isPlaying, .now + 1.5)
    }

    /// Asking Spotify's DJ for different picks, until it's done.
    private var pickingDJ = false

    /// Different picks from Spotify's DJ (see `SpotifyDJ`), Spotify left where it is.
    func differentDJPicks() {
        guard !recordDemo(.differentDJPicks) else { return }
        guard !pickingDJ else { return Self.djLog.notice("Pressed while the last press is still going") }
        pickingDJ = true
        // Spotify takes its button away while the DJ finds new picks: it's still the DJ.
        djReading.heldUntil = .now + DJReading.afterPress
        Task {
            if await SpotifyDJ.press() {
                Self.djLog.notice("Pressed Spotify's button")
            } else {
                let went = await SpotifyDJ.goToNextTalk()
                Self.djLog.notice("Went on to the DJ's next talk: \(went ? "done" : "Spotify didn't take it", privacy: .public)")
            }
            // A second click a moment later, meant as part of the first, would skip those picks too.
            try? await Task.sleep(for: .seconds(1))
            pickingDJ = false
        }
    }

    func next() {
        wentBackAt = nil
        guard !recordDemo(.next) else { return }
        guard djPlaying else { return command("next", .next) }
        // While its DJ talks, and for a moment after, Spotify tells macOS there's nothing to skip to, and
        // macOS then keeps the press from it. Asked itself, it goes on to the next song all the same.
        Task {
            if await PlayerScripting.ask(.next, of: PlayerScripting.spotify) == nil { send("next") }
        }
    }

    func previous() {
        wentBackAt = .now
        guard !recordDemo(.previous) else { return }
        command("previous", .previous)
    }

    /// Held down: fast forwards or rewinds from now until it's let go. The app does it when it says
    /// it can, all but Spotify, which says so and does nothing. Anywhere else the song is moved on in
    /// steps, as Music moves its own when its player can't scan (see `HeldScan`).
    func hold(forward: Bool, down: Bool) {
        guard !isDemo else { return }
        scanning?.cancel()
        scanning = nil
        if down { appHolds = remote.holds(forward: forward) && appBundleID != PlayerScripting.spotify }
        if appHolds { return send((forward ? "fastForward" : "rewind") + (down ? "" : " end")) }
        guard down, duration > 0 else { return }
        scanning = Task { @MainActor [weak self] in
            var scan = HeldScan(forward: forward, from: .now)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HeldScan.tick))
                guard !Task.isCancelled, let self else { return }
                let position = self.position(at: .now)
                guard let step = scan.step(at: .now, from: position, duration: self.duration) else { continue }
                self.seek(to: step.position)
                if step.ends { return }
            }
        }
    }

    /// The hold under way is the app's own.
    private var appHolds = false
    /// The hold under way, stepped here.
    private var scanning: Task<Void, Never>?

    /// Ahead, or back for less than nothing, by a number of seconds: the app's own skip, or, for a
    /// video in an app without one, moving the position.
    func skip(by seconds: Double) {
        guard !isDemo else { return }
        let moved = max(position(at: .now) + seconds, 0)
        if remote.movesPosition { return seek(to: duration > 0 ? min(moved, duration) : moved) }
        if MusicApps.isBrowser(appBundleID) { skipPage(by: seconds) } else { send("skip \(seconds)") }
        elapsed = duration > 0 ? min(moved, duration) : moved
        reportedAt = .now
        soughtAt = .now
    }

    /// The first skip under way in a browser's page, and how far one goes there, at the speed it plays.
    private var pageSkip: PageSkip?
    private var pageStep: (track: String, rate: Double, seconds: Double)?

    private func skipPage(by seconds: Double) {
        if let pageStep, pageStep.track == track, pageStep.rate == rate {
            return sendSkips(PageSkip.count(seconds, step: pageStep.seconds))
        }
        if pageSkip?.waits(at: .now) == true {
            pageSkip?.by += seconds
        } else {
            pageSkip = PageSkip(by: seconds, from: position(at: .now), began: .now)
            sendSkips(seconds > 0 ? 1 : -1)
        }
    }

    private func sendSkips(_ count: Int) {
        for _ in 0..<abs(count) { send("skip \(count > 0 ? RemoteControls.videoSkip : -RemoteControls.videoSkip)") }
    }

    /// The browser says where its page got to: skipped again for what's left, the bar staying where
    /// it's going meanwhile.
    private func finishPageSkip(sameSong: Bool) {
        guard let skip = pageSkip else { return }
        guard sameSong, skip.waits(at: .now) else { return pageSkip = nil }
        let playing = isPlaying ? rate : 0
        guard let got = skip.got(to: position(at: .now), at: .now, rate: playing) else { return }
        pageSkip = nil
        pageStep = (track, rate, got.step)
        guard got.more != 0 else { return }
        sendSkips(got.more)
        let there = max(skip.from + skip.by + Date.now.timeIntervalSince(skip.began) * playing, 0)
        elapsed = duration > 0 ? min(there, duration) : there
        reportedAt = .now
    }

    /// When previous was last pressed here: a new cover in the next few seconds is a song brought
    /// back, so it turns in the other way (see `CoverTurn`). Every other new cover is a song brought
    /// on, with next or by itself; what's pressed in the playing app itself can't be told apart.
    private var wentBackAt: Date?
    /// Longer than a player takes to bring the song before and its cover; shorter than any song,
    /// for previous only starts the song again once it has played a few seconds.
    nonisolated static let backReach: TimeInterval = 3

    /// The new cover is a song brought back.
    var cameBack: Bool { wentBackAt.map { Date.now.timeIntervalSince($0) < Self.backReach } ?? false }

    /// To the player shown: through the system's remote, or straight to Music or Spotify while
    /// they're followed directly (the system's remote would reach the app it reports instead).
    private func command(_ remote: String, _ request: PlayerRequest) {
        guard !isDemo else { return }
        guard let app = directApp else { return send(remote) }
        Task { _ = await PlayerScripting.ask(request, of: app) }
    }

    // MARK: Shuffle, repeat and favorite

    /// Reads them from the app again. The player asks whenever it comes into sight, and as the
    /// song changes while it shows.
    func refreshOptions(songChanged: Bool = false) {
        guard !isDemo else { return }
        // The user may have changed the song's info in Music since it started.
        if !songChanged, let libraryAsked { readSong(libraryAsked) }
        guard let app = appBundleID, PlayerRequest.options.suits(app) else {
            options = PlaybackOptions()
            return
        }
        let asked = track
        Task {
            let reply = await PlayerScripting.ask(.options, of: app)
            guard app == appBundleID else { return }
            // Spotify's own bar says whether the DJ chooses the music, where Spotify shows it to other
            // apps; elsewhere, what Spotify was last asked to play does, which also holds from the
            // moment Glance opens, the DJ silent or not.
            var dj: Bool?
            if app == PlayerScripting.spotify {
                var inBar = await SpotifyDJ.djInBar()
                if inBar == nil { inBar = await Task.detached { PlayingSource.spotifyAskedForDJ() }.value }
                dj = djReading.update(talking: djTalking, inBar: inBar, now: .now)
            }
            guard app == appBundleID else { return }
            var read = reply.map { PlayerScripting.options(from: $0, app: app, dj: dj) } ?? PlaybackOptions()
            // Spotify's scripting only says whether repeat is on, so its own button says which;
            // where that can't be read, on is one song if the last click asked for one.
            if app == PlayerScripting.spotify, read.repeatMode != nil {
                if let shown = await SpotifyDJ.repeatShown() {
                    read.repeatMode = shown
                } else if read.repeatMode == .all, requestedRepeat == .one {
                    read.repeatMode = .one
                }
                guard app == appBundleID else { return }
            }
            read.favorite = favorite(reading: read.favorite)
            options = read
            if Self.greetsFavorite(songChanged: songChanged, asked: asked, playing: track, favorite: read.favorite) {
                favoritesSwitchedTo += 1
            }
        }
    }

    /// A song switched to plays the star's save effect once Music says it's a favorite; not when
    /// the song changed again while Music was asked, as what it said was for neither for sure.
    nonisolated static func greetsFavorite(songChanged: Bool, asked: String, playing: String, favorite: Bool?) -> Bool {
        songChanged && asked == playing && favorite == true
    }

    /// Spotify doesn't say when the DJ stops choosing the music, and just after a change of song it
    /// can still report the last one's, so the player asks again while it shows, unless a setting
    /// was just changed from here and is still settling.
    func syncDJ() {
        guard appBundleID == PlayerScripting.spotify, Date.now.timeIntervalSince(changedAt) > 2.5 else { return }
        refreshOptions()
    }

    /// Music doesn't say when a favorite changes, so the player asks while it shows.
    func syncFavorite() async {
        guard !isDemo, let app = appBundleID, app == PlayerScripting.music,
            // Asking an app that isn't open would open it.
            !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty
        else { return }
        let track = track
        guard let reply = await PlayerScripting.ask(.options, of: app), app == appBundleID, track == self.track else { return }
        let favorite = favorite(reading: PlayerScripting.options(from: reply, app: app).favorite)
        if favorite != options.favorite { options.favorite = favorite }
    }

    /// What Music said, unless a press of the star still stands against it.
    private func favorite(reading read: Bool?) -> Bool? {
        if let pressed = favoritePressedAt, let held = heldFavorite, read == held.value {
            let seconds = Date.now.timeIntervalSince(pressed)
            Self.favoriteLog.notice("Music reads the star back after \(String(format: "%.1f", seconds), privacy: .public) s")
            favoritePressedAt = nil
        }
        guard let held = heldFavorite else { return read }
        guard Self.holdsFavorite(held.value, against: read, sameTrack: held.track == track, until: held.until, at: .now) else {
            heldFavorite = nil
            return read
        }
        return held.value
    }

    /// Long enough for Music to save a song new to the library, which took it up to seven seconds.
    private nonisolated static let favoriteHold = 10.0

    /// A press stands until Music agrees or the song changes. If Music still disagrees once it has
    /// had time, the press didn't take, and what Music says is true.
    nonisolated static func holdsFavorite(_ pressed: Bool, against read: Bool?, sameTrack: Bool, until: Date, at date: Date) -> Bool {
        read != pressed && sameTrack && date < until
    }

    /// Set both ways: the app's scripting, and the system's remote command, which is what changes
    /// the queue that's actually playing.
    func toggleShuffle() {
        guard let shuffle = options.shuffle, let app = appBundleID else { return }
        options.shuffle = !shuffle
        guard !recordDemo(.shuffle(!shuffle)) else { return }
        readBack(after: .shuffle(!shuffle))
        send("shuffle \(shuffle ? 1 : 3)")
    }

    func cycleRepeat() {
        guard let mode = options.repeatMode, let app = appBundleID else { return }
        let next = mode.next
        if isDemo {
            options.repeatMode = next
            _ = recordDemo(.repeatMode(next))
            return
        }
        if app == PlayerScripting.spotify { return repeatSpotify(next) }
        options.repeatMode = next
        requestedRepeat = next
        readBack(after: .repeatMode(next))
        send("repeat \(next == .off ? 1 : next == .one ? 2 : 3)")
    }

    /// Spotify's scripting only turns repeat on and off: `set repeating to false` leaves one song
    /// repeating, and the system's command is refused. Its Playback menu's Repeat is greyed out
    /// while Spotify is behind other apps (1.3.13). So its own Repeat button is pressed, as a click
    /// does, till it shows what was asked; quick clicks meanwhile only change what that is.
    private func repeatSpotify(_ mode: RepeatMode) {
        options.repeatMode = mode
        requestedRepeat = mode
        changedAt = .now
        settle?.cancel()
        guard !steppingRepeat else { return }
        steppingRepeat = true
        Task {
            let done = await Self.stepRepeat(
                to: { self.requestedRepeat }, shown: { await SpotifyDJ.repeatShown(searching: true) }, press: { await SpotifyDJ.pressRepeat() })
            steppingRepeat = false
            if done { return readBack() }
            // Where Spotify's bar can't be read, as in most: its script for all and off, and for one its
            // command line tool, or in a Spotify without it its menu, when it isn't greyed out.
            let wanted = requestedRepeat ?? mode
            guard wanted == .one else { return readBack(after: .repeatMode(wanted)) }
            if await !SpotifyDJ.repeatOne(), !SpotifyMenu.pressRepeat() { PermissionList.shared.askForAccessibility() }
            readBack()
        }
    }

    /// Spotify's Repeat button is being pressed toward what was asked.
    private var steppingRepeat = false

    /// Presses a Repeat button that steps off, all, one, off, till it shows what's wanted, read
    /// before each press as clicks meanwhile may want another, and each press waited for. Whether
    /// it got there; false where the button can't be read or pressed.
    static func stepRepeat(to wanted: () -> RepeatMode?, shown: () async -> RepeatMode?, press: () async -> Bool) async -> Bool {
        for _ in 0..<6 {
            guard let current = await shown() else { return false }
            guard let target = wanted(), current != target else { return true }
            guard await press() else { return false }
            await hold(current.next, shown: shown)
        }
        return await shown() == wanted()
    }

    /// Waits till the button has shown `expected` for a moment. Spotify shows a press at once, then
    /// for about 90 ms again what it was, then the press for good, so the first sight of it isn't
    /// enough: taken for done, a second press overshot (all to one, measured on 1.3.13, 2026-12-14).
    private static func hold(_ expected: RepeatMode, shown: () async -> RepeatMode?) async {
        let deadline = Date.now + 1.5
        var since: Date?
        while Date.now < deadline {
            if await shown() == expected {
                let first = since ?? .now
                since = first
                if Date.now.timeIntervalSince(first) >= 0.15 { return }
            } else {
                since = nil
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    func toggleFavorite() {
        guard let favorite = options.favorite, let app = appBundleID else { return }
        options.favorite = !favorite
        guard !recordDemo(.favorite(!favorite)) else { return }
        heldFavorite = (!favorite, track, .now + Self.favoriteHold)
        let pressed = Date.now
        favoritePressedAt = pressed
        Self.favoriteLog.notice("Star pressed, to \(favorite ? "not favorite" : "favorite", privacy: .public)")
        readBack(after: .favorite(!favorite)) { answered in
            let milliseconds = Int(Date.now.timeIntervalSince(pressed) * 1000)
            Self.favoriteLog.notice("Music answered the star in \(milliseconds, privacy: .public) ms\(answered ? "" : ", with an error", privacy: .public)")
        }
    }

    /// Sends the change, then tells `answered`, if anyone listens, whether the app took it. Written
    /// as `answered?(await run(request) != nil)`, a call skipped when no one listened left out its
    /// own argument too, so shuffle and repeat were never sent, only the system's command, which
    /// Spotify doesn't take: each press of either went back off (the user, 2026-12-14).
    static func change(_ request: PlayerRequest?, through run: (PlayerRequest) async -> String?, answered: ((Bool) -> Void)?) async {
        guard let request else { return }
        let reply = await run(request)
        answered?(reply != nil)
    }

    /// Changes a setting, then reads it back so the buttons show what the app really did. Spotify
    /// reports the old value for a moment after a change, so the read waits for it to settle, and
    /// quick clicks (off, all, one) read back once, after the last of them.
    private func readBack(after request: PlayerRequest? = nil, answered: ((Bool) -> Void)? = nil) {
        guard let app = appBundleID, !isDemo else { return }
        changedAt = .now
        settle?.cancel()
        settle = Task {
            await Self.change(request, through: { await PlayerScripting.ask($0, of: app) }, answered: answered)
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            refreshOptions()
        }
    }

    /// Spotify tells Now Playing where it is only now and then, and not exactly, so the clock drifts
    /// from the song; the players themselves know exactly. The player reads it while it shows.
    func syncPosition() async {
        guard !isDemo, isPlaying, let app = appBundleID else { return }
        let track = title
        guard let answer = await PlayerScripting.position(of: app), app == appBundleID, track == title, isPlaying,
            Self.takes(answer.seconds, over: position(at: answer.at), sinceSeek: answer.at.timeIntervalSince(soughtAt))
        else { return }
        elapsed = answer.seconds
        reportedAt = answer.at
    }

    /// Whether the player's own place replaces the one shown. Within a hundredth of a second they're
    /// the same: the words' light would only twitch. Just after a jump, the player may not have made
    /// it yet, and a place far from it is the one it's leaving.
    nonisolated static func takes(_ answer: Double, over shown: Double, sinceSeek: TimeInterval) -> Bool {
        let apart = abs(answer - shown)
        return apart > 0.01 && !(sinceSeek < 1.5 && apart > 1)
    }

    /// When the song was last moved from the notch.
    private var soughtAt = Date.distantPast

    func seek(to seconds: Double) {
        if !recordDemo(.seek(seconds)) { command("seek \(seconds)", .seek(seconds)) }
        // A picture's waveform and colors go by where it is in its song.
        if isDemo { objectWillChange.send() }
        elapsed = seconds
        reportedAt = .now
        soughtAt = .now
    }

    /// Where it plays from: its tab, its playlist, or else the app (see `PlayingSource`).
    func openSource() {
        guard let appBundleID, !recordDemo(.openSource) else { return }
        PlayingSource.open(app: appBundleID, title: title)
    }

    // MARK: The pictures' songs

    /// The songs Settings' pictures of the notch play while nothing else is playing.
    static let fallback = NowPlaying.playlist(FeaturedSong.playlist)

    /// A player for the bench and for tests, always playing one song, round and round: as Apple
    /// Music and LRCLIB have it, or made up, with nothing fetched.
    static func demo(_ song: FeaturedSong, looksUpSong: Bool = true, madeUp: DemoSong = DemoSong()) -> NowPlaying {
        guard !looksUpSong else { return playlist([song]) }
        let player = NowPlaying(followsPlayers: false)
        player.plays(listed: false)
        player.playMadeUp(madeUp)
        return player
    }

    /// Playing, as Music would: the controls need the app a song is from, though nothing they ask
    /// leaves the picture.
    private func plays(listed: Bool) {
        isSong = true
        isPlaying = true
        appBundleID = PlayerScripting.music
        // At the bench nothing can be saved, so the star says so.
        options = PlaybackOptions(shuffle: false, repeatMode: .off, favorite: listed || ActivityBench.scene == nil ? false : nil)
        appIcon = NSWorkspace.shared.icon(forApp: PlayerScripting.music)
        lyricsStore = LyricsStore()
    }

    /// Made up, it takes on `source` as it is now: its song, cover and place in it, playing on from
    /// there, for a picture whose song can change, as Settings' picture of changing songs changes it,
    /// while what the Mac plays stays as it is. With `source` playing the made-up song, as
    /// the pictures do when their own songs can't be had, offline say, it's the first of those, so
    /// changing songs still goes through its album, with its cover kept from the last time, if any.
    func copy(from source: NowPlaying) {
        guard isDemo else { return }
        explicit = source.explicit
        isSong = source.isSong
        isPlaying = true
        appBundleID = source.appBundleID
        options = source.options
        appIcon = source.appIcon
        title = source.title
        artist = source.artist
        album = source.album
        duration = source.duration
        artwork = source.artwork
        accent = source.accent
        elapsed = source.position(at: .now)
        reportedAt = .now
        sound = source.sound
        hearsMusic = !source.isDemo && source.isPlaying && Permissions.audioCapture == .granted
        let tour = FeaturedSong.tour
        guard source.isDemo, !(tour.albumSongs.map(\.title) + FeaturedSong.playlist.map(\.title)).contains(source.title) else { return }
        title = tour.title
        artist = tour.artist
        album = tour.album
        duration = tour.length
        if let cover = tour.keptCover { show(artwork: cover, encoded: nil) }
    }

    /// A picture's player: it goes round `songs`, each played through, from its start to its end, and
    /// then the next (the user, 2026-12-20), with its cover, and its sound for the waveform, from
    /// Apple's catalog, and, `words` wanted, its words from LRCLIB. If those can't be had, offline
    /// say, it plays the made-up song. Its buttons work: play and pause, the star, shuffle, repeat
    /// and seeking change it as they would a real one, and skipping goes to the next song or the one
    /// before. Nothing it's asked reaches the Mac's players (the user, 2026-12-17).
    static func playlist(_ songs: [FeaturedSong], words: Bool = true) -> NowPlaying {
        let told = Told()
        let player = NowPlaying(followsPlayers: false) { command in told.player?.skip(command) }
        told.player = player
        player.playlist = songs
        player.wantsWords = words
        player.plays(listed: true)
        player.play(listed: 0)
        return player
    }

    /// Where a picture's player's commands go, made before the player is.
    private final class Told {
        weak var player: NowPlaying?
    }

    /// The songs a picture's player goes round, and which one plays.
    private var playlist: [FeaturedSong] = []
    private(set) var listed = 0
    private var wantsWords = true
    /// What the song of a picture's player sounds like, once it's known.
    @NotchValue private(set) var sound: SongSound?
    private var demoSound: Task<Void, Never>?
    /// The picture's a copy of what the Mac plays, which is there to be heard: its waveform is the
    /// music's.
    private var hearsMusic = false

    /// Glance can't hear it yet, as the welcome tour's song until audio from apps is allowed: its bars
    /// and its colors keep still.
    @NotchValue var isUnheard = false

    /// What moves a picture's waveform and colors; nil where the music itself does.
    var picturedSound: PicturedSound? {
        isDemo && !hearsMusic
            ? PicturedSound(sound: sound, start: reportedAt.timeIntervalSinceReferenceDate - elapsed, isSilent: isUnheard) : nil
    }

    /// Told as a picture's player is asked for another song, rather than going on to it by itself: with a button, a
    /// swipe or the keyboard, for the tour that teaches it.
    var skipped: (() -> Void)?

    private func skip(_ command: DemoCommand) {
        switch command {
        case .next: play(listed: listed + 1)
        case .previous: play(listed: listed - 1)
        default: return
        }
        skipped?()
    }

    /// One of the playlist's songs, round from the last to the first and back, on to the next as
    /// it ends.
    func play(listed index: Int) {
        guard isDemo, !playlist.isEmpty else { return }
        let count = playlist.count
        listed = (index % count + count) % count
        let song = playlist[listed]
        title = song.title
        artist = song.artist
        album = song.album
        duration = song.length
        elapsed = 0
        reportedAt = .now
        let kept = song.keptCover
        if let kept { show(artwork: kept, encoded: nil) }
        hear(song)
        demoLoop?.cancel()
        demoLoop = Task { [weak self] in
            while !Task.isCancelled {
                let left = self.map { $0.isPlaying ? $0.duration - $0.position(at: .now) : 0.5 } ?? 0
                try? await Task.sleep(for: .seconds(min(max(left, 0.01), 0.5)))
                guard let self, !Task.isCancelled else { return }
                if isPlaying, duration > 0, position(at: .now) >= duration - 0.01 { return play(listed: listed + 1) }
            }
        }
        demoLookup?.cancel()
        demoLookup = Task { [weak self] in
            let found = await song.lookUp()
            guard let self, !Task.isCancelled, title == song.title else { return }
            if let found {
                duration = found.duration
                // The cover fades in, and the colors with it, rather than popping in.
                if kept == nil { withAnimation(.easeInOut(duration: 0.5)) { self.show(artwork: found.artwork, encoded: nil) } }
            }
            if wantsWords {
                let words = found == nil && kept == nil ? nil : await demoLyrics()
                guard !Task.isCancelled, title == song.title else { return }
                guard words != nil else { return playMadeUp() }
            }
            // The others' covers and sounds, ready for when they come on.
            for other in playlist where other.title != song.title && !Task.isCancelled {
                _ = await other.lookUp()
                _ = await other.sound()
            }
        }
    }

    /// Finds out what `song` sounds like; until then, its waveform moves to a made-up beat.
    private func hear(_ song: FeaturedSong?) {
        sound = nil
        demoSound?.cancel()
        guard let song else { return }
        demoSound = Task { [weak self] in
            let sound = await song.sound()
            guard let self, !Task.isCancelled, title == song.title else { return }
            self.sound = sound
        }
    }

    /// Another song comes on, from its start, its cover turning in if it's another, as one does
    /// changing songs; `back`, the way one gone back to does. Only a made-up player's: what the Mac
    /// plays never changes here.
    func playPictured(_ song: PicturedSong, back: Bool = false) {
        guard isDemo else { return }
        wentBackAt = back ? .now : nil
        title = song.title
        artist = song.artist
        album = song.album
        explicit = song.explicit
        duration = song.duration
        elapsed = 0
        reportedAt = .now
        hear(FeaturedSong.playlist.first { $0.title == song.title })
        if song.artwork !== artwork { show(artwork: song.artwork, encoded: nil) }
    }

    /// The song as this app would play it, or, for an app kept out of the notch, nothing playing. Only a
    /// made-up player's, too.
    func playPictured(from app: String?) {
        guard isDemo else { return }
        appBundleID = app
        appIcon = app.flatMap(NSWorkspace.shared.icon(forApp:))
        guard app == nil else { return }
        (title, artist, album) = ("", "", "")
        (explicit, isSong, isPlaying) = (false, false, false)
        (duration, elapsed) = (0, 0)
        show(artwork: nil, encoded: nil)
    }

    /// The song's timed words, sung word by word if Music keeps them for it, or else from LRCLIB,
    /// asked for again a couple of times if they don't come, as when LRCLIB is too busy to answer,
    /// before giving up on them.
    private func demoLyrics() async -> TimedLyrics? {
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
            guard !Task.isCancelled else { return nil }
            await lyricsStore.loadPictured(title: title, artist: artist, album: album, duration: duration)
            answer: for await content in lyricsStore.$content.values {
                switch content {
                case .none, .loading: continue
                case .timed(let lyrics): return lyrics
                case .unavailable, .unreachable: break answer
                // Words without timing, or none to sing, can't play along.
                case .plain, .instrumental: return nil
                }
            }
        }
        return nil
    }

    /// The song made up for the pictures, drawn and written here, for when the real ones can't be
    /// fetched.
    private func playMadeUp(_ song: DemoSong = DemoSong()) {
        title = song.title
        artist = song.artist
        album = song.album
        duration = song.duration
        hear(nil)
        show(artwork: song.artwork, encoded: nil)
        lyricsStore = LyricsStore(demo: song.lyrics, credits: LyricsStore.Credits(writers: song.artist))
        loop(song.loop)
    }

    /// Plays a stretch of the song, again and again.
    private func loop(_ stretch: ClosedRange<Double>) {
        demoLoop?.cancel()
        demoLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                elapsed = stretch.lowerBound
                reportedAt = .now
                try? await Task.sleep(for: .seconds(stretch.upperBound - stretch.lowerBound))
            }
        }
    }

    // MARK: Helper

    func start() {
        guard followsPlayers else { return }
        // Choosing which apps to show takes effect at once.
        if shownSources.isEmpty {
            shownSources = MusicApps.signature
            NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, MusicApps.signature != self.shownSources else { return }
                    self.shownSources = MusicApps.signature
                    withAnimation(.easeInOut(duration: 0.4)) { self.take(self.latest) }
                }
            }
        }
        SpotifyAnnouncements.shared.start()
        guard helper == nil, let library = Self.helperLibrary else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", Self.loader(for: "notch_now_playing_run"), library.path]
        let output = Pipe(), input = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            // The main queue keeps chunks in order, so lines arrive whole.
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(data) } }
        }
        process.terminationHandler = { [weak self] _ in
            // If the helper ever dies, bring it back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                MainActor.assumeIsolated {
                    self?.helper = nil
                    // Whatever half a line the old one left would spoil the new one's first.
                    self?.buffer.removeAll()
                    self?.start()
                }
            }
        }
        guard (try? process.run()) != nil else { return }
        helper = process
        commands = input.fileHandleForWriting
        MusicLyrics.asker.withLock { $0 = { [weak self] title in await self?.askForLyrics(title) ?? [] } }
    }

    private func send(_ command: String) {
        try? commands?.write(contentsOf: Data((command + "\n").utf8))
    }

    /// What's asked of the helper and not answered yet, by number: for the queue, and for Music's song with its lyrics.
    private var queueAsked: [Int: CheckedContinuation<[[String: Any]], Never>] = [:]
    private var lyricsAsked: [Int: CheckedContinuation<[[String: Any]], Never>] = [:]
    private var asks = 0
    /// The song before this one, as it was shown, and the app that played it; none after going back,
    /// when that's the one up next.
    private var before: (song: PicturedSong, app: String?)?

    private typealias Waiting = ReferenceWritableKeyPath<NowPlaying, [Int: CheckedContinuation<[[String: Any]], Never>]>

    private func answer(_ waiting: Waiting, _ songs: [[String: Any]]) {
        let asked = self[keyPath: waiting].values
        self[keyPath: waiting] = [:]
        asked.forEach { $0.resume(returning: songs) }
    }

    /// The songs the helper answers with, none if it doesn't in time.
    private func ask(_ command: String, _ waiting: Waiting, within time: Duration) async -> [[String: Any]] {
        asks += 1
        let ask = asks
        return await withCheckedContinuation { asked in
            self[keyPath: waiting][ask] = asked
            send(command)
            // A helper on its way back never answers.
            Task {
                try? await Task.sleep(for: time)
                self[keyPath: waiting].removeValue(forKey: ask)?.resume(returning: [])
            }
        }
    }

    /// Has Music ask Apple for the lyrics of its song, which by itself it does only while its own lyrics are open (the
    /// user, 2026-12-31: "find function that requests and run it without having to open the view"). The ids it may ask for
    /// them by; none if it plays another song by now.
    func askForLyrics(_ title: String) async -> [Int] {
        guard commands != nil, let song = await ask("lyrics", \.lyricsAsked, within: .seconds(AppLyrics.patience)).first else { return [] }
        if let error = song["error"] as? String { MacTroubles.tell("Music's lyrics", error) }
        guard LyricsMatch.core(song["title"] as? String ?? "") == LyricsMatch.core(title) else { return [] }
        return (song["ids"] as? [NSNumber])?.map(\.intValue) ?? []
    }

    /// The song playing and those up next in its app's queue, with the one that played before it, if
    /// Glance saw it, at the front; and which of them is playing. Nothing if the app showing isn't the
    /// one macOS would answer for, and the song alone from an app that keeps its queue to itself.
    func queue() async -> (songs: [PicturedSong], playing: Int) {
        guard hasMedia else { return ([], 0) }
        var songs = [pictured(of: self)]
        if directPoll == nil, commands != nil, let said = latest["title"] as? String {
            songs += PicturedSong.upNext(in: await ask("queue", \.queueAsked, within: .seconds(1)), after: said, cover: artwork)
        }
        guard let before, before.app == appBundleID, !songs.contains(where: { $0.title == before.song.title }) else { return (songs, 0) }
        return ([before.song] + songs, 1)
    }

    private func pictured(of player: NowPlaying) -> PicturedSong {
        PicturedSong(
            title: player.title, artist: player.artist, album: player.album, duration: player.duration, explicit: player.explicit, artwork: player.artwork)
    }

    func receive(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if var report = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                // What's up next, asked for by Settings' pictures.
                if let songs = report["queue"] as? [[String: Any]] {
                    answer(\.queueAsked, songs)
                    continue
                }
                if let song = report["lyrics"] as? [String: Any] {
                    answer(\.lyricsAsked, [song])
                    continue
                }
                // The welcome tour's, made up: what the Mac really played stays, and is said again once that's over.
                if let app = report["app"] as? String, TourSong.players.contains(app) { continue }
                report["app"] = Self.app(of: report)
                if let id = (report["libraryID"] as? NSNumber)?.int64Value { report["libraryID"] = LibrarySong.id(from: id) }
                if let artwork = report["artwork"] as? String { latestArtwork = artwork }
                take(report)
            }
        }
    }

    // MARK: The user's library

    /// Shows a report as it comes. A song new in Music waits a moment for what the user's library has
    /// for it; each report of the same one reads it again, as the user can change it while it plays.
    func take(_ report: [String: Any]) {
        latest = report
        guard report["app"] as? String == PlayerScripting.music, MusicApps.shows(PlayerScripting.music), let id = report["libraryID"] as? String else {
            libraryAsked = nil
            libraryRead?.cancel()
            libraryRead = nil
            awaitsLibrary = false
            return apply(report)
        }
        if id != libraryAsked {
            libraryAsked = id
            libraryRead?.cancel()
            libraryRead = nil
            awaitsLibrary = library?.id != id
            if awaitsLibrary {
                Task {
                    try? await Task.sleep(for: .seconds(Self.libraryWait))
                    if libraryAsked == id, awaitsLibrary { showLatest() }
                }
            }
        }
        readSong(id)
        if !awaitsLibrary { apply(report) }
    }

    /// Reads the song from the library, and shows it if that says anything new.
    private func readSong(_ id: String) {
        guard libraryRead == nil else { return }
        libraryRead = Task {
            let found = await librarySong(id)
            guard !Task.isCancelled, libraryAsked == id else { return }
            libraryRead = nil
            let isNews = found != nil && found != library
            if let found { library = found }
            if isNews || awaitsLibrary { showLatest() }
        }
    }

    private func showLatest() {
        awaitsLibrary = false
        apply(latest)
    }

    /// Music can still be on the last song as macOS says the next one's playing, so it's asked again
    /// for a moment. nil if it doesn't answer, or Glance may not ask it.
    private func librarySong(_ id: String) async -> LibrarySong? {
        for _ in 0..<20 {
            guard var song = await readLibrary(), !Task.isCancelled else { return nil }
            // A song that isn't in the library can go by another id in Music than macOS gives.
            let isNamed = song.title == latest["title"] as? String && song.artist == latest["artist"] as? String
            if song.id == id || isNamed {
                song.id = id
                return song
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// The library's cover, if it's another than the one macOS gives, which is kept otherwise.
    private func ownCover(of song: LibrarySong?, over encoded: String) -> LibrarySong.Cover? {
        guard let cover = song?.cover, !encoded.isEmpty else { return nil }
        if let coverCompared, coverCompared.key == cover.key, coverCompared.encoded == encoded { return coverCompared.isOwn ? cover : nil }
        let isOwn = !cover.isSame(as: encoded)
        coverCompared = (cover.key, encoded, isOwn)
        return isOwn ? cover : nil
    }

    /// The app a report is about. macOS names a browser's video by the helper playing it (WebKit's
    /// GPU process) when it can't tell whose it is; the app answerable for that process is the
    /// browser.
    private static func app(of report: [String: Any]) -> String? {
        guard let app = report["app"] as? String, MusicApps.isHelper(app) else { return report["app"] as? String }
        guard let pid = (report["pid"] as? NSNumber)?.int32Value, pid > 0,
            let owner = NSRunningApplication(processIdentifier: AudioProperty.responsible(for: pid))?.bundleIdentifier
        else { return app }
        return owner
    }

    func apply(_ report: [String: Any]) {
        if followsPlayers {
            // Every app that plays something is listed in Settings, to turn on or off.
            if let app = report["app"] as? String, report["direct"] == nil { MusicApps.remember(app) }
            // The system's Now Playing belongs to an app the user chose not to show: Music and Spotify,
            // if chosen, are asked directly instead.
            guard MusicApps.shows(report["app"] as? String) else { return followDirectly() }
            if report["direct"] == nil { stopFollowingDirectly() }
        }
        lastShownApp = report["app"] as? String
        let shown = position(at: .now)
        let said = CatalogSong(
            title: report["title"] as? String ?? "", artist: report["artist"] as? String ?? "", album: report["album"] as? String ?? "",
            duration: report["duration"] as? Double ?? 0)
        let sameSong = catalogSong.title == said.title && catalogSong.artist == said.artist
        // What the user's library has comes first, and what macOS says fills in the rest.
        let own = (report["libraryID"] as? String).flatMap { id in library.flatMap { $0.id == id ? $0 : nil } }
        func first(_ own: String?, _ said: String) -> String { own.flatMap { $0.isEmpty ? nil : $0 } ?? said }
        reported = own == nil ? nil : said
        let newTitle = first(own?.title, said.title)
        if newTitle != title, !said.title.isEmpty { before = isSong && hasMedia && !cameBack ? (pictured(of: self), appBundleID) : nil }
        title = newTitle
        artist = first(own?.artist, said.artist)
        album = first(own?.album, said.album)
        albumID = (report["albumID"] as? NSNumber)?.intValue
        songID = (report["songID"] as? NSNumber)?.intValue
        // Spotify doesn't say whether a song is explicit; Apple's catalog does.
        explicit = report["explicit"] as? Bool ?? catalogExplicit[track] ?? false
        composer = first(own?.composer, report["composer"] as? String ?? "")
        savedLyrics = own?.lyrics ?? ""
        duration = own.flatMap { $0.duration > 0 ? $0.duration : nil } ?? said.duration
        let playing = report["playing"] as? Bool ?? false
        let wasPlaying = isPlaying
        // A report sent before the click arrived would undo it; ignore it while the hold lasts.
        let stale = heldPlaying.map { $0.value != playing && Date.now < $0.until } ?? false
        if !stale {
            isPlaying = playing
            heldPlaying = nil
        }
        // Around play and pause some reports leave the position out: the song stays where it is.
        let reported = Self.reportedPosition(report["elapsed"] as? Double, shown: shown, sameSong: sameSong)
        let reportedRate = report["rate"] as? Double
        let stamped = (report["timestamp"] as? Double).map(Date.init(timeIntervalSince1970:))
        rate = reportedRate.flatMap { $0 > 0 ? $0 : nil } ?? 1
        if isPlaying {
            elapsed = reported
            // macOS says whether a song plays apart from where it is, and the first can come first:
            // just started, a report can still say it's stopped, since it was paused. It plays from
            // there from now, rather than for all the time it was paused.
            let stillStopped = !wasPlaying && reportedRate == 0
            reportedAt = report["elapsed"] == nil || stillStopped ? .now : stamped ?? .now
        } else {
            // The clock and the lyrics stay where the song stopped, rather than stepping back. Just
            // paused, a report can still say where the song was as it last started, moving: from
            // there, it's where it's shown.
            let movedOn = (reportedRate ?? 0) > 0 && report["elapsed"] != nil ? stamped.map { reported + Date.now.timeIntervalSince($0) * rate } : nil
            elapsed = Self.pausedPosition(reported: reported, movedOn: movedOn, shown: shown)
            reportedAt = .now
        }
        finishPageSkip(sameSong: sameSong)
        let app = report["app"] as? String
        if app != appBundleID {
            appBundleID = app
            appIcon = app.flatMap(NSWorkspace.shared.icon(forApp:))
            // What the last app offered isn't this one's, until it's read.
            options = PlaybackOptions()
            djReading = DJReading()
            heldFavorite = nil
        }
        let encoded = report["artwork"] as? String ?? latestArtwork
        let ownCover = ownCover(of: own, over: encoded ?? "")
        if hasOwnCover != (ownCover != nil) { hasOwnCover = ownCover != nil }
        if djTalking {
            // Spotify gives no picture while its DJ talks: its own, for the colors behind the player too.
            if shownArtwork != DJCover.key { show(artwork: DJCover.picture, encoded: DJCover.key) }
        } else if let ownCover {
            if shownArtwork != ownCover.key { show(artwork: NSImage(cgImage: ownCover.picture, size: .zero), encoded: ownCover.key) }
        } else if let encoded, encoded != shownArtwork {
            show(artwork: Data(base64Encoded: encoded).flatMap(NSImage.init(data:)), encoded: encoded)
        } else if shownArtwork == DJCover.key {
            show(artwork: nil, encoded: nil)
        }
        // Gone past before its cover came: the next song's cover has the whole wait again.
        if !sameSong, artwork == nil { light(by: nil) }
        // A song, as opposed to a video, a podcast or an audiobook. Music players say what they
        // play; browsers say nothing, so there it takes an album and square artwork, as music on
        // the web has and videos don't. Past twenty minutes it's a mix, a talk or a show.
        let kind = (report["mediaType"] as? String ?? "").lowercased()
        let other = ["video", "podcast", "book"].contains { kind.contains($0) }
        let squareArtwork = artwork.map { abs($0.size.width / max($0.size.height, 1) - 1) < 0.25 } ?? true
        let looksLikeMusic = !kind.isEmpty || (!album.isEmpty && squareArtwork)
        // And it takes an artist: without one, its lyrics can't be told from another song's.
        // Nor is what Spotify's DJ says a song, though it comes with an artist and an album.
        isSong = !title.isEmpty && !artist.isEmpty && !other && looksLikeMusic && duration <= 20 * 60 && !djTalking
        // A video: the app says so, or a browser plays it with a picture wider than tall, as a
        // video's still is. Its skip buttons go by seconds.
        let wideArtwork = artwork.map { $0.size.width > $0.size.height * 1.25 } ?? false
        let video = kind.contains("video") || (kind.isEmpty && MusicApps.isBrowser(app) && wideArtwork)
        let seeks = report["seeks"] as? Bool
        remote = RemoteControls(
            report["controls"] as? [String: Any], video: video, seeks: seeks ?? true, page: seeks == true && MusicApps.isBrowser(app),
            dj: djPlaying)
        // The waveforms listen to the process making the sound while it plays, and the volume
        // slider turns it up and down.
        guard followsPlayers else { return }
        let pid = (report["pid"] as? NSNumber)?.int32Value ?? 0
        AudioLevels.shared.follow(pid: pid, playing: isPlaying)
        AppVolume.shared.follow(app: app, pid: pid)
        if artwork == nil, app == PlayerScripting.spotify, hasMedia { askSpotifyForArtwork() }
        if report["explicit"] == nil, isSong { lookUpExplicit() }
        // Found as the song starts, so they're there the moment they're asked for.
        if isSong, UserDefaults.standard.bool(forKey: Preferences.lyrics) { loadLyrics() }
    }

    /// Asked once for each song, for players that don't say: Spotify, of Spotify's own page for the
    /// song; others, of Apple's catalog.
    private func lookUpExplicit() {
        let track = track
        guard !explicitAsked.contains(track) else { return }
        explicitAsked.insert(track)
        let (song, app) = (catalogSong, appBundleID)
        Task {
            let marked =
                app == PlayerScripting.spotify
                ? await PlayerScripting.spotifyExplicit()
                : await MotionArtworkStore.isExplicit(title: song.title, artist: song.artist, album: song.album)
            guard let marked else { return }
            catalogExplicit[track] = marked
            // Coming after the song, the badge fades in; with the song, it's there with its title.
            if self.track == track { withAnimation(.easeInOut(duration: 0.3)) { explicit = marked } }
        }
    }

    /// Spotify doesn't always give the system's Now Playing a picture (its DJ doesn't); its own
    /// scripting says where the picture is, so it's fetched from there, once for each song.
    private func askSpotifyForArtwork() {
        let track = track
        guard spotifyArtworkAsked != track else { return }
        spotifyArtworkAsked = track
        Task {
            guard let reply = await PlayerScripting.ask(.track([PlayerEvents.Code.artworkAddress]), of: PlayerScripting.spotify),
                let data = await PlayerScripting.artwork(of: PlayerScripting.spotify, url: reply.trimmingCharacters(in: .whitespacesAndNewlines)),
                let image = NSImage(data: data),
                self.track == track, artwork == nil
            else { return }
            show(artwork: image, encoded: data.base64EncodedString())
        }
    }

    /// The artwork, and the colors taken from it.
    private func show(artwork image: NSImage?, encoded: String?) {
        shownArtwork = encoded
        artwork = image
        accent = image.flatMap(Self.accent(of:)) ?? .white
    }

    /// A new song's title comes first and its cover a moment later, with none in between. The last
    /// cover's light stays on meanwhile, so it's still where it was when the new colors fade into it:
    /// gone out and back, the spotlight started its way round the cover over at every song (the
    /// user, 2026-12-15). It goes out with the music, or once the song turns out to have no cover.
    private func light(by cover: NSImage?) {
        lightDue?.cancel()
        guard cover == nil, lightArtwork != nil, hasMedia else {
            if lightArtwork !== cover { lightArtwork = cover }
            return
        }
        lightDue = Task {
            try? await Task.sleep(for: .seconds(CoverTurn.coverWait / NotchMotion.pace))
            if !Task.isCancelled { lightArtwork = artwork }
        }
    }

    // MARK: Following Music and Spotify directly

    /// Reads Music and Spotify, whichever the user chose and is open, once a second while the
    /// system's Now Playing belongs to another app. One that's playing wins; otherwise the one
    /// last shown, paused. With neither, nothing plays.
    private func followDirectly() {
        guard directPoll == nil else { return }
        directPoll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.readDirectly()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func stopFollowingDirectly() {
        directPoll?.cancel()
        directPoll = nil
        directApp = nil
    }

    private func readDirectly() async {
        let candidates = [PlayerScripting.music, PlayerScripting.spotify].filter {
            // Asking an app that isn't open would open it.
            MusicApps.shows($0) && !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty
        }
        var chosen: (app: String, parts: [String])?
        for app in candidates {
            guard let reply = await PlayerScripting.ask(.status, of: app) else { continue }
            let parts = reply.components(separatedBy: PlayerScripting.separator)
            guard parts.count >= 6 else { continue }
            if parts[0] == "playing" {
                chosen = (app, parts)
                break
            }
            if chosen == nil || app == lastShownApp { chosen = (app, parts) }
        }
        // Its scripting says all that's in the library but the composer and the lyrics.
        var own: LibrarySong?
        if let chosen, chosen.app == PlayerScripting.music { own = await PlayerScripting.librarySong(withCover: false) }
        guard directPoll != nil, !Task.isCancelled else { return }
        guard let (app, parts) = chosen else {
            directApp = nil
            return showNothing()
        }
        directApp = app
        let track = parts[1] + "\u{1F}" + parts[2]
        if directArtwork?.track != track {
            directArtwork = (track, nil)
            let artwork = await PlayerScripting.artwork(of: app, url: parts.count > 6 ? parts[6] : nil)
            guard directApp == app else { return }
            directArtwork = (track, artwork?.base64EncodedString() ?? "")
        }
        var report: [String: Any] = [
            "direct": true, "app": app, "playing": parts[0] == "playing",
            "title": parts[1], "artist": parts[2], "album": parts[3],
            "duration": (Double(parts[4]) ?? 0) / 1000, "elapsed": (Double(parts[5]) ?? 0) / 1000,
            "timestamp": Date.now.timeIntervalSince1970, "mediaType": "music",
            "artwork": directArtwork?.base64 ?? "",
        ]
        if let pid = NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.processIdentifier {
            report["pid"] = NSNumber(value: pid)
        }
        if let own, own.title == parts[1] {
            library = own
            report["libraryID"] = own.id
        }
        apply(report)
    }

    /// What's playing comes from an app the user chose not to show: the player rests, as if nothing played.
    private func showNothing() {
        title = ""
        artist = ""
        album = ""
        albumID = nil
        songID = nil
        explicit = false
        composer = ""
        savedLyrics = ""
        reported = nil
        hasOwnCover = false
        isSong = false
        duration = 0
        isPlaying = false
        heldPlaying = nil
        show(artwork: nil, encoded: nil)
        appBundleID = nil
        appIcon = nil
        options = PlaybackOptions()
        djReading = DJReading()
        AudioLevels.shared.follow(pid: 0, playing: false)
        AppVolume.shared.follow(app: nil, pid: 0)
    }

    /// The artwork's strongest color (see `ArtworkPalette`), lifted to read on the dark notch. Artwork
    /// in black, white and gray gets a soft white.
    private static func accent(of image: NSImage) -> Color? {
        guard image.cgImage(forProposedRect: nil, context: nil, hints: nil) != nil else { return nil }
        guard let color = ArtworkPalette.colors(of: image).first else { return Color(white: 0.92) }
        return Color(
            hue: color.hueComponent, saturation: min(max(color.saturationComponent, 0.45), 0.85),
            brightness: max(color.brightnessComponent, 0.9))
    }

    /// Inside the app bundle, or next to the executable for `swift build` runs.
    static var helperLibrary: URL? {
        [Bundle.main.privateFrameworksURL, Bundle.main.executableURL?.deletingLastPathComponent()]
            .compactMap { $0?.appending(path: "libGlanceNowPlaying.dylib") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Has perl call a function of the library.
    static func loader(for function: String) -> String {
        """
        use DynaLoader;
        my $library = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
        my $run = DynaLoader::dl_find_symbol($library, "\(function)") or die DynaLoader::dl_error();
        DynaLoader::dl_install_xsub("main::run", $run);
        run();
        """
    }
}
