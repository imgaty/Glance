//
//  SharingPillCover.swift
//  Glance
//
//  Created by Gaty on 09/12/2026.
//

import AppKit
import os

/// macOS 27.3 shows what's being captured in its Audio and Video pill in the menu bar, left of the
/// status items: MenuBarAgent's `av-module-pill-<UUID>` ("AV Controls"), with a symbol for each thing:
/// `mic.fill` ("Microphone") while the microphone records (read by Accessibility 2026-12-13, a probe
/// recording), `rectangle.inset.filled.and.person.filled` while the screen is captured (2026-12-09,
/// Discord sharing the screen in a call). It isn't one of the Live Activities Menu Bar settings lists,
/// and the menu bar's own way to hide it needs Apple's entitlement (see `MenuBarLiveActivities`), but
/// one with no room in the menu bar isn't placed there at all, so its room is taken away while the
/// notch shows what it would (see `hides` and `SharingPillRoom`).
///
/// One that was up before its room could go, as Glance opened in the middle of a call or a camera was
/// turned off in one, stays till what it shows ends (see `room`). That one, and one that shows with no
/// room, as another version of macOS might have it, is covered, as `BannerCover`
/// covers a banner: by a window of Glance's above it showing what's behind it. The status items are all
/// drawn in WindowServer's "Menubar" window, not in MenuBarAgent's, so the cover leaves that window out
/// and shows the wallpaper the menu bar stands on. The pill comes in left of the status items without moving them, so covered,
/// the menu bar looks as it did before. The cover is left out of every picture of the screen, a
/// call's included, and it takes the clicks over the pill and does nothing with them, as the menu bar
/// would with no pill there: through to the pill, a click opened its controls (the user, 2026-12-14).
///
/// What's covered (see `covers`): the share, on a display whose notch shows it; and the microphone,
/// with the notch on and Live Activities not set to show in the menu bar, as the user wants no
/// microphone pill then (2026-12-13). Neither on a display showing a full-screen app: there the menu
/// bar is hidden until the pointer brings it down over the app, and a cover could only show the app
/// through it, or a video call's frames late. A game in full screen, under the share's cover through a
/// call, was a corner of it drawn late, pictured five times a second, and the Mac lagged (2026-12-20).
/// The camera, or anything else, leaves the pill as it is.
///
/// None of it needs the user to allow anything. With Accessibility the pill is asked for by name; without
/// it, it's found in a still of the menu bar (see `MenuBarStill`), from macOS 27. What's behind it is shown
/// by macOS itself (see `PillBackground`).
///
/// The microphone's pill fades in about 70 ms after Control Center lists the microphone (see
/// `SensorAttributions`; measured 2026-12-13 from stills of the menu bar), so its cover goes up as
/// soon as that's read, where the pill comes (see `expected`), and is fitted to the pill once
/// Accessibility has it, about 80 ms after the line. It stays while the pill fades out.
///
/// Glance quitting to be opened again (see `Relaunch`) hands over which pills it covered, and what
/// they showed: the new copy covers them again as soon as it finds them, before it has heard for
/// itself what's being captured, which reading the log's last hour takes seconds for.
@MainActor
final class SharingPillCover {
    static let shared = SharingPillCover()

    /// `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "sharingCover"'`.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "sharingCover")
    nonisolated static let menuBarAgent = "com.apple.MenuBarAgent"
    nonisolated static let pillPrefix = "av-module-pill-"
    /// The pill's symbol while the screen is captured.
    nonisolated static let screenSymbol = "rectangle.inset.filled.and.person.filled"
    /// The pill's symbol while the microphone records.
    nonisolated static let microphoneSymbol = "mic.fill"
    /// What the microphone recording is called in Control Center's list.
    nonisolated static let microphoneKind = "mic"
    /// What the camera in use is called there.
    nonisolated static let cameraKind = ScreenSharing.App.Use.camera.rawValue
    /// How often the pill is looked for while it's covered, as it moves when a status item comes or goes.
    nonisolated static let every: Duration = .milliseconds(500)
    /// How often while a cover waits for its pill to come, or to go.
    nonisolated static let soon: Duration = .milliseconds(100)
    /// How long a cover waits for its pill once the microphone's said to record: it took 70 to 100 ms.
    nonisolated static let comesWithin: Duration = .milliseconds(1500)
    /// How long a cover stays over an empty pill, fading out: it was gone 0.8 s after its symbol.
    nonisolated static let fadesWithin: Duration = .seconds(2)
    /// How long a cover stays over a pill showing what isn't covered, in case it's for a moment: a
    /// picture shows in it about 40 ms, and Glance's own as it covers.
    nonisolated static let holds: Duration = .seconds(1)
    /// How long a pill is looked for once its room's taken away, or something new is captured with none:
    /// one still showing then came anyway.
    nonisolated static let settlesWithin: Duration = .seconds(3)

    private var notches = SharingNotches()
    private var covers: [CGDirectDisplayID: PillCover] = [:]
    private var watching: Task<Void, Never>?
    private var observing = false

    /// Control Center's list followed, while the microphone's pill is covered (see `coversMicrophone`).
    private var started = false
    private var following = false
    private var reader: LogFeed.Reader?
    private var restart: Task<Void, Never>?
    private var generation = 0
    private var capture = Capture()
    /// The displays whose pill didn't come since the microphone began, left uncovered till it next does.
    private var noPill: Set<CGDirectDisplayID> = []
    /// Set once Glance quits: the pill's room, given back then, isn't taken away again.
    private var stopping = false
    /// The pill's room is to go, once none's up (see `room`).
    private var awaitsNoPill = false
    /// One was up when last looked for, so it's said once.
    private var leftUp = false
    /// A line of Control Center's list has come since it's followed, so `capture` is what's in use.
    private var listed = false
    /// The pill's room in the menu bar is taken away, so none's expected there (see `SharingPillRoom`).
    private var noRoom = false
    /// Whether no pill comes, as macOS gives it no room, or has none before macOS 27.3.
    var keepsOut: Bool { !LiveActivityPlace.hasMenuBar || noRoom && !comesAnyway }
    /// A pill showed with its room taken away: from then on it's covered as if it had it.
    private var comesAnyway = false
    /// When a pill with no room is to have gone, or not have come.
    private var settles = ContinuousClock.now
    /// Each menu bar as last read, for where a pill comes, the pills left out.
    private var lastBars: [Bar] = []
    /// What each display's pill showed as it was covered, for the copy opened after a relaunch.
    private var shown: [CGDirectDisplayID: Set<String>] = [:]
    /// What the copy before covered, handed over as it quit to be opened again.
    private var handedOver = HandedOver()

    /// Where the pills covered before a relaunch are kept for the new copy.
    nonisolated static let handedOverKey = "relaunchCoveredPills"
    /// How long the new copy covers them by what was handed over, by when it has heard for itself.
    nonisolated static let handedOverFor: TimeInterval = 15

    /// The welcome tour is open: every display's pill is covered while the screen's shared or the microphone's on,
    /// wherever Live Activities are to show, though the tour's notch shows neither. macOS's still there beside those
    /// the tour makes up looked broken (the user, 2026-12-24: "other ones are showing even if on the notch", and
    /// 2026-12-27: "none should show besides the simulated ones").
    private var touring = false

    func tour(_ covers: Bool) {
        // Its tests, run by another app, leave the menu bar's pills be.
        guard covers != touring, NotchSwipes.isGlance else { return }
        observe()
        touring = covers
        Self.log.notice("The welcome tour \(covers ? "covers" : "leaves", privacy: .public) the share's pill")
        started ? update() : makeRoom()
        watch(now: true)
    }

    /// A display's notch shows the share, or no longer does.
    func notch(_ notch: ObjectIdentifier, on display: CGDirectDisplayID, shows: Bool) {
        observe()
        let change = notches.set(notch, on: display, shows: shows)
        for added in change.added {
            Self.log.notice("The notch on display \(added, privacy: .public) shows the share: covering its pill")
        }
        watch(now: !change.added.isEmpty || !change.removed.isEmpty)
    }

    /// Covers the microphone's pill from now on, while it's to be (see `coversMicrophone`).
    func start() {
        guard !started, ActivityBench.scene == nil else { return }
        started = true
        observe()
        let center = NotificationCenter.default
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SharingPillCover.shared.update() }
        }
        handedOver = HandedOver.take()
        update()
        if !handedOver.pills.isEmpty { watch(now: true) }
    }

    private func observe() {
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SharingPillCover.shared.closeAll() }
        }
    }

    /// What the copy before a relaunch covered: each display's pill, by what it showed.
    struct HandedOver: Equatable {
        var pills: [CGDirectDisplayID: Set<String>] = [:]
        var until = Date.distantPast

        /// Whether a pill showing these is covered as it was before: on the same display, showing
        /// nothing it didn't, within `handedOverFor` of the new copy starting.
        func covers(_ symbols: Set<String>, on display: CGDirectDisplayID, now: Date = .now) -> Bool {
            guard now < until, !symbols.isEmpty, let before = pills[display] else { return false }
            return symbols.isSubset(of: before)
        }

        /// Kept as Glance quits, with when, so a later launch can tell it's old.
        func save(in defaults: UserDefaults = .standard, now: Date = .now) {
            guard !pills.isEmpty else { return defaults.removeObject(forKey: SharingPillCover.handedOverKey) }
            let list = Dictionary(uniqueKeysWithValues: pills.map { (String($0.key), $0.value.sorted()) })
            defaults.set(["at": now, "pills": list] as [String: Any], forKey: SharingPillCover.handedOverKey)
        }

        /// What was kept, as the new copy starts, if it's new enough, and taken away.
        static func take(from defaults: UserDefaults = .standard, now: Date = .now) -> Self {
            defer { defaults.removeObject(forKey: SharingPillCover.handedOverKey) }
            guard let kept = defaults.dictionary(forKey: SharingPillCover.handedOverKey), let at = kept["at"] as? Date,
                Relaunch.isFresh(at, now: now), let list = kept["pills"] as? [String: [String]]
            else { return Self() }
            let pills = Dictionary(uniqueKeysWithValues: list.compactMap { key, symbols in UInt32(key).map { ($0, Set(symbols)) } })
            return Self(pills: pills, until: now.addingTimeInterval(SharingPillCover.handedOverFor))
        }
    }

    private func closeAll() {
        stopping = true
        if Relaunch.quitting {
            HandedOver(pills: shown.filter { covers[$0.key]?.isClosed == false }).save()
        } else if NotchSwipes.isGlance, !Relaunch.quittingForFreshStart {
            // Not between two copies: a pill in use would come back, and stay up over the new one.
            SharingPillRoom().apply(hiding: false)
        }
        notches = SharingNotches()
        touring = false
        unfollow()
        watching?.cancel()
        watching = nil
        for cover in covers.values { cover.close("Glance quit") }
        covers = [:]
    }

    // MARK: What's covered

    /// Whether the microphone's pill is covered: with the notch on, unless Live Activities show in the
    /// menu bar, as a banner the notch has nothing for is (see `BannerCover.covers`).
    /// While the welcome tour is open it's covered either way.
    nonisolated static func coversMicrophone(touring: Bool = false, defaults: UserDefaults = .standard) -> Bool {
        touring || BannerCover.covers(nil, defaults: defaults)
    }

    /// Whether the pill's room in the menu bar is taken away, so it doesn't come at all: whatever it would
    /// show while the welcome tour is open, and else while the microphone's is to be out of sight, unless
    /// it has something left to macOS: the screen being shared, with `share` off, or a camera in
    /// use with no share, as a share's own names the apps using one.
    nonisolated static func hides(touring: Bool = false, share: Bool, capture: Capture, defaults: UserDefaults = .standard) -> Bool {
        touring || coversMicrophone(defaults: defaults) && (capture.othersScreen ? share : !capture.camera)
    }

    /// What becomes of the pill's room in the menu bar.
    enum Room: Equatable {
        case taken, given
        /// Left as it is while a pill's up.
        case left
    }

    /// Whether the pill's room goes, given back otherwise. Not with a pill `up`: it would stay, only cut in
    /// half (see `SharingPillRoom`), so it's left whole till it goes. Nil until one's been looked for; with the
    /// room `gone` already, there's nothing to look for.
    nonisolated static func room(hides: Bool, gone: Bool, up: Bool?) -> Room? {
        guard hides else { return .given }
        return gone ? .taken : up.map { $0 ? .left : .taken }
    }

    /// Whether a pill showing these symbols is covered. The share's is, on a display whose notch shows
    /// it, whatever else it shows, as it always was. The microphone's is while it's to be. The pill shows
    /// one symbol at a time, the latest use's: while the microphone records, every picture of the screen
    /// any app takes shows the screen in it for about 40 ms, Glance's own cover's too (seen 2026-12-13),
    /// as does a call's popup Glance reads during the call (see `CallPopupWave`). So with the microphone
    /// recording the screen is covered too, unless an app other than Glance captures it. The camera, or
    /// anything else, is left to macOS.
    nonisolated static func covers(_ symbols: Set<String>, microphone: Bool, share: Bool, capture: Capture) -> Bool {
        if share && symbols.contains(screenSymbol) { return true }
        guard microphone, symbols.contains(microphoneSymbol) || capture.microphone else { return false }
        return !symbols.isEmpty && symbols.isSubset(of: capture.othersScreen ? [microphoneSymbol] : [microphoneSymbol, screenSymbol])
    }

    /// Whether a display's pill is covered for the share its notch shows: not with a full-screen app
    /// on it, whose menu bar is hidden (see the class's comment).
    nonisolated static func coversShare(notchShows: Bool, fullScreen: Bool) -> Bool {
        notchShows && !fullScreen
    }

    /// What Control Center's list says the pill shows: the microphone recording, for any app, Glance's
    /// own song search too, the screen captured by an app other than Glance, and a camera in use.
    struct Capture: Equatable {
        var microphone = false
        var othersScreen = false
        var camera = false
    }

    /// A line of Control Center's list read for the pill, or nil for any other line.
    nonisolated static func capture(in message: String, own: Set<String>) -> Capture? {
        guard let attributions = SensorAttributions.parse(message) else { return nil }
        return Capture(
            microphone: attributions.contains { $0.kind == microphoneKind },
            othersScreen: attributions.contains { $0.kind == SensorAttributions.screen && !own.contains($0.bundle) },
            camera: attributions.contains { $0.kind == cameraKind })
    }

    /// Whether a pill can be found, and so covered: by Accessibility, or in a still of the menu bar.
    nonisolated static var isAllowed: Bool { AXIsProcessTrusted() || MenuBarStill.isAvailable }

    /// Glance's own apps, as it's built.
    nonisolated static var own: Set<String> { [Bundle.main.bundleIdentifier ?? "dev.vibe.Glance", "dev.vibe.Glance"] }

    /// What's seen of a display's menu bar: its pill, if it shows one, whether that pill is covered,
    /// whether the microphone's said to record with its pill covered here, so that one's coming, and
    /// where a pill comes.
    struct Look: Equatable {
        var pill: Pill?
        var covered = false
        var coming = false
        var expected: CGRect?
    }

    /// What a display's cover does next.
    enum Step: Equatable {
        /// Up there, or moved there.
        case cover(CGRect)
        /// Left as it is, while its pill comes, or shows something else for a moment.
        case keep
        /// Left with its last picture, while its pill fades out: a picture taken then would light the
        /// screen in the pill again.
        case fade
        /// Taken down, or none put up, and why.
        case none(String)
    }

    /// A display's next step, from what's seen of its menu bar and the cover up there, if any: how long
    /// it's been since it covered a pill that showed something, or since it went up.
    nonisolated static func step(_ look: Look, on display: CGRect, quiet: Duration?) -> Step {
        if let pill = look.pill, !pill.symbols.isEmpty {
            if look.covered { return .cover(covered(pill.frame, on: display)) }
            // Another app's picture of the screen shows in it for a moment.
            if let quiet, quiet < holds { return .keep }
            return .none("the pill shows what's left to macOS")
        }
        // No pill, or an empty one, coming in or fading out.
        if let quiet {
            if look.coming { return quiet < comesWithin ? .keep : .none("no pill came") }
            if look.pill != nil { return quiet < fadesWithin ? .fade : .none("the pill stayed empty") }
            return .none("the pill's gone")
        }
        guard look.coming, let place = look.pill.map({ covered($0.frame, on: display) }) ?? look.expected else { return .none("nothing to cover") }
        return .cover(place)
    }

    // MARK: Following Control Center

    private func update() {
        defer { makeRoom() }
        let on = Self.coversMicrophone(touring: touring)
        guard on != following else { return }
        if on {
            following = true
            follow()
            Self.log.notice("Covering the microphone's pill, as \(self.touring ? "the tour is open" : "Live Activities show in the notch", privacy: .public)")
        } else {
            unfollow()
            Self.log.notice("Leaving the microphone's pill to macOS")
        }
        watch(now: true)
    }

    /// Takes the pill's room in the menu bar away, or gives it back, as it's to be now. Whether one's `up` is
    /// looked for first when it isn't known yet (see `watch`).
    private func makeRoom(up: Bool? = nil) {
        // Its tests, run by another app, leave the menu bar's pills be, and before macOS 27.3 there's none.
        guard NotchSwipes.isGlance, !stopping, LiveActivityPlace.hasMenuBar else { return }
        let setting = SharingPillRoom()
        let share = ScreenSharingWatch.enabled || LiveActivityPlace.hides(Preferences.activityScreenSharing)
        let hides = Self.hides(touring: touring, share: share, capture: capture)
        let room = Self.room(hides: hides, gone: setting.isGone, up: up)
        if room == .left, !leftUp { Self.log.notice("The microphone and sharing pill is up already: its room goes once it has") }
        if room != nil { leftUp = room == .left }
        let noRoom =
            switch room {
            case .taken: setting.apply(hiding: true)
            case .given: setting.apply(hiding: false)
            case .left, nil: false
            }
        awaitsNoPill = room == nil || room == .left
        if awaitsNoPill { watch() }
        guard noRoom != self.noRoom else { return }
        self.noRoom = noRoom
        settles = .now + Self.settlesWithin
        Self.log.notice("The microphone and sharing pill has \(noRoom ? "no room" : "its room", privacy: .public) in the menu bar")
    }

    /// Whether a pill's up, by the menu bars just looked at. With none in sight, as under a full-screen app, one
    /// is on the desktops' while anything's in use: by Control Center's list, or until a line of it has come, by
    /// the microphone, as macOS's sound service has it. Glance's own process, which plays into what counts as
    /// one there, is left out.
    private func isUp(in bars: [Bar]) async -> Bool {
        guard bars.isEmpty else { return bars.contains { $0.pill != nil } }
        if listed { return capture != Capture() }
        let own = Self.own
        return await Task.detached(priority: .userInitiated) { CallAudio.bundlesOnMicrophone().contains { !own.contains($0) } }.value
    }

    private func unfollow() {
        following = false
        restart?.cancel()
        reader?.stop()
        reader = nil
        capture = Capture()
        listed = false
    }

    private func follow() {
        guard following, reader == nil else { return }
        generation += 1
        let generation = self.generation
        let lines = LogLines()
        let own = Self.own
        let reader = LogFeed.shared.read(.capture) { chunk in
            let captures = lines.lines(adding: chunk).compactMap(ScreenSharingWatch.message).compactMap { Self.capture(in: $0.text, own: own) }
            guard let last = captures.last else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { SharingPillCover.shared.heard(last, generation: generation) } }
        } ended: {
            SharingPillCover.shared.ended(generation)
        }
        guard let reader else { return scheduleRestart() }
        self.reader = reader
    }

    private func ended(_ generation: Int) {
        guard generation == self.generation else { return }
        reader = nil
        scheduleRestart()
    }

    private func scheduleRestart() {
        guard following else { return }
        restart?.cancel()
        restart = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.follow()
        }
    }

    /// Control Center's list changed. The microphone starting is covered where its pill comes at once,
    /// by the menu bars as last read, ahead of Accessibility having it.
    private func heard(_ capture: Capture, generation: Int) {
        guard generation == self.generation, following else { return }
        listed = true
        guard capture != self.capture else { return }
        let began = capture.microphone && !self.capture.microphone
        self.capture = capture
        settles = .now + Self.settlesWithin
        makeRoom()
        if began { noPill = [] }
        if began { place(lastBars, allowed: Self.isAllowed, adding: true) }
        watch(now: began)
    }

    // MARK: Covering

    /// Whether the menu bars are looked at: while a notch shows the share, a cover's up, the microphone
    /// records with its pill to be covered, a pill's to have gone for its room to go, or the welcome tour
    /// is open. With no room for a pill, only until it's clear that none comes.
    private var active: Bool {
        if !covers.isEmpty || awaitsNoPill { return true }
        // A second past it, as the menu bars are looked at once more by then.
        if keepsOut, ContinuousClock.now > settles + .seconds(1) { return false }
        return touring || !notches.displays.isEmpty || following && capture.microphone
    }

    /// Looks for the pills while anything's to be covered or a cover's up, every half second, or every
    /// tenth while a cover waits for its pill to come or go; `now` looks at once.
    private func watch(now: Bool = false) {
        if now {
            watching?.cancel()
            watching = nil
        }
        guard watching == nil, now || active else { return }
        watching = Task { [weak self] in
            while !Task.isCancelled {
                let allowed = Self.isAllowed
                let bars = allowed ? await Task.detached(priority: .userInitiated) { Self.bars() }.value : []
                guard let self, !Task.isCancelled else { return }
                if self.awaitsNoPill {
                    let up = await self.isUp(in: bars)
                    guard !Task.isCancelled else { return }
                    self.makeRoom(up: up)
                }
                if allowed { self.lastBars = bars.map { Bar(frame: $0.frame, itemsStart: $0.itemsStart, pill: nil) } }
                let waiting = self.place(bars, allowed: allowed)
                guard self.active else {
                    self.watching = nil
                    return
                }
                try? await Task.sleep(for: waiting ? Self.soon : Self.every)
            }
        }
    }

    /// Each display's cover, by what its menu bar shows, or only those still to go up (`adding`):
    /// whether any waits for its pill to come or go.
    @discardableResult
    private func place(_ bars: [Bar], allowed: Bool, adding: Bool = false) -> Bool {
        for (display, cover) in covers where cover.isClosed {
            covers[display] = nil
            shown[display] = nil
        }
        guard allowed else {
            for cover in covers.values { cover.close("it can't be found any more") }
            covers = [:]
            return false
        }
        let microphone = following
        let fullScreen = Self.fullScreenDisplays()
        let displays = Set(NSScreen.screens.compactMap(\.displayNumber)).union(covers.keys)
        var waiting = false
        for display in displays where !adding || covers[display] == nil {
            let bounds = CGDisplayBounds(display)
            let pill = Self.pill(on: bounds, among: bars.compactMap(\.pill))
            if keepsOut, ContinuousClock.now > settles, pill?.symbols.isEmpty == false {
                comesAnyway = true
                Self.log.notice("The pill shows with no room for it: covering it instead")
            }
            let full = fullScreen.contains(display)
            let mic = microphone && !full
            let share = Self.coversShare(notchShows: touring || notches.displays.contains(display), fullScreen: full)
            let look = Look(
                pill: pill,
                covered: pill.map {
                    Self.covers($0.symbols, microphone: mic, share: share, capture: capture) || !full && handedOver.covers($0.symbols, on: display)
                } ?? false,
                coming: mic && capture.microphone && !noPill.contains(display) && !keepsOut,
                expected: Self.expected(on: bounds, among: bars))
            var cover = covers[display]
            let step = Self.step(look, on: bounds, quiet: cover.map(\.quiet))
            // One left up as its pill faded, wanted again: a new one.
            if case .cover = step, let faded = cover, faded.faded {
                faded.close("wanted again")
                covers[display] = nil
                cover = nil
            }
            switch step {
            case .keep:
                waiting = true
            case .fade:
                waiting = true
                cover?.fade()
            case .none(let why):
                if look.coming { waiting = true }
                guard let cover else { break }
                if look.coming, !cover.seen { noPill.insert(display) }
                cover.close(why)
                covers[display] = nil
                shown[display] = nil
            case .cover(let area):
                let shows = pill.map { !$0.symbols.isEmpty } ?? false
                if !shows { waiting = true }
                if let pill, shows { shown[display] = pill.symbols }
                if let cover {
                    cover.cover(area, seen: shows)
                } else {
                    let cover = PillCover(display: display, bounds: bounds, area: area, seen: shows)
                    covers[display] = cover
                    cover.start()
                    Self.log.notice("Covering the pill at \("\(area)", privacy: .public) on display \(display, privacy: .public)")
                }
            }
        }
        return waiting
    }

    /// The displays showing a full-screen app, whose menu bar is hidden.
    static func fullScreenDisplays() -> Set<CGDirectDisplayID> {
        let ids = NotchSpace.fullScreenDisplays()
        guard !ids.isEmpty else { return [] }
        return Set(NSScreen.screens.filter { ids.contains($0.notchID) }.compactMap(\.displayNumber))
    }

    // MARK: Finding the pill

    /// The Audio and Video pill on one display's menu bar: where it is, with what's drawn round it
    /// as it's opened, and the symbols it shows, none while it fades out.
    struct Pill: Equatable {
        let frame: CGRect
        let symbols: Set<String>

        var screen: Bool { symbols.contains(SharingPillCover.screenSymbol) }
    }

    /// A display's menu bar, as MenuBarAgent tells Accessibility, or as it's drawn (see `MenuBarStill`):
    /// where it is, where its status items begin, the pill left out, and its pill. A display can have two,
    /// with the same items.
    struct Bar: Equatable {
        let frame: CGRect
        let itemsStart: CGFloat?
        let pill: Pill?
    }

    /// The one on a display, by its middle.
    nonisolated static func pill(on display: CGRect, among pills: [Pill]) -> Pill? {
        pills.first { display.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
    }

    /// What's covered: the pill and a point round it, inside its display.
    nonisolated static func covered(_ pill: CGRect, on display: CGRect) -> CGRect {
        pill.insetBy(dx: -1, dy: -1).integral.intersection(display)
    }

    /// Where a display's pill comes as it's made: its covered place is 7 to 56 points left of the status
    /// items, 46 wide with its outline (read 2026-12-13 on both displays, menu bars 30 and 33 tall), so
    /// that and a few points more to its left, for a wider one, the menu bar's height but for its last
    /// point, where a window right under it has the line round it. Nil if none of that is on the display,
    /// as while the displays change and the items are read where they were: no window can go there.
    nonisolated static func expected(on display: CGRect, among bars: [Bar]) -> CGRect? {
        guard let bar = bars.first(where: { $0.itemsStart != nil && display.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }),
            let start = bar.itemsStart
        else { return nil }
        let place = CGRect(x: start - 62, y: bar.frame.minY, width: 56, height: bar.frame.height - 1).intersection(display)
        return place.isEmpty ? nil : place
    }

    /// Every display's pills.
    nonisolated static func pills() -> [Pill] { bars().compactMap(\.pill) }

    /// Every display's menu bar: one Accessibility window each, two for a display with a full-screen app.
    /// Without Accessibility, from a still of each.
    nonisolated static func bars() -> [Bar] {
        guard AXIsProcessTrusted() else { return MenuBarStill.isAvailable ? MenuBarStill.bars() : [] }
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgent).first else { return [] }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let windows = SystemNotices.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.compactMap { window in
            guard let frame = Self.frame(of: window) else { return nil }
            var start: CGFloat?
            var pill: Pill?
            for item in SystemNotices.value(window, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                if (SystemNotices.value(item, kAXIdentifierAttribute) as? String)?.hasPrefix(pillPrefix) == true {
                    if pill == nil { pill = Self.pill(of: item) }
                } else if let item = Self.frame(of: item) {
                    start = min(start ?? item.minX, item.minX)
                }
            }
            return Bar(frame: frame, itemsStart: start, pill: pill)
        }
    }

    nonisolated private static func pill(of item: AXUIElement) -> Pill? {
        var frame = Self.frame(of: item) ?? .null
        var symbols: Set<String> = []
        visit(item, depth: 0) { element in
            if let inner = Self.frame(of: element) { frame = frame.union(inner) }
            if SystemNotices.value(element, kAXRoleAttribute) as? String == kAXImageRole,
                let symbol = SystemNotices.value(element, kAXIdentifierAttribute) as? String, !symbol.isEmpty
            {
                symbols.insert(symbol)
            }
        }
        return frame.isNull ? nil : Pill(frame: frame, symbols: symbols)
    }

    nonisolated private static func visit(_ element: AXUIElement, depth: Int, _ each: (AXUIElement) -> Void) {
        guard depth < 5 else { return }
        for child in SystemNotices.value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            each(child)
            visit(child, depth: depth + 1, each)
        }
    }

    nonisolated static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = SystemNotices.value(element, kAXPositionAttribute), let size = SystemNotices.value(element, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
            AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(size as! AXValue, .cgSize, &extent),
            extent.width > 0, extent.height > 0
        else { return nil }
        return CGRect(origin: point, size: extent)
    }
}

extension NSScreen {
    /// The number macOS gives the display.
    var displayNumber: CGDirectDisplayID? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
}

/// Each notch showing the share, and its display, by the number macOS gives it. A display's notch made
/// again says so before the one it replaces goes, so they're kept by notch: the old one going leaves
/// the display wanted.
struct SharingNotches {
    private var showing: [ObjectIdentifier: CGDirectDisplayID] = [:]

    var displays: Set<CGDirectDisplayID> { Set(showing.values) }

    /// A notch shows the share, or no longer does: the displays that came to be wanted, and those no
    /// longer wanted.
    mutating func set(_ notch: ObjectIdentifier, on display: CGDirectDisplayID, shows: Bool) -> (added: Set<CGDirectDisplayID>, removed: Set<CGDirectDisplayID>) {
        let before = displays
        if shows { showing[notch] = display } else { showing[notch] = nil }
        let after = displays
        return (after.subtracting(before), before.subtracting(after))
    }
}

/// One display's pill covered: a window over it showing the picture of what's behind it.
@MainActor
final class PillCover {
    let display: CGDirectDisplayID
    /// The pill's place, covered in all the menu bar's height.
    private(set) var area: CGRect
    /// Whether it's been over its pill showing something, or waits where the pill's to come.
    private(set) var seen: Bool
    private var quietSince = ContinuousClock.now
    private let bounds: CGRect
    private let window: NSPanel
    private(set) var isClosed = false
    /// Whether it's left up as its pill fades out.
    private(set) var faded = false

    /// How long since it covered a pill showing something, or since it went up.
    var quiet: Duration { ContinuousClock.now - quietSince }

    init(display: CGDirectDisplayID, bounds: CGRect, area: CGRect, seen: Bool) {
        self.display = display
        self.area = area
        self.seen = seen
        self.bounds = bounds
        window = NSPanel(
            contentRect: BannerCover.flipped(Self.strip(over: area, on: bounds)), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: CoverLevel.value)
        // Clicks over the pill stop here (see `ClickStop`), and don't take it along.
        window.ignoresMouseEvents = false
        window.isMovable = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // Out of every picture of the screen, such as a call's.
        window.sharingType = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary, .transient]
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.hidesOnDeactivate = false
        window.contentView = ClickStop(frame: NSRect(origin: .zero, size: window.frame.size))
        window.contentView?.wantsLayer = true
    }

    /// The pill is in the middle of the menu bar's height.
    static func strip(over area: CGRect, on display: CGRect) -> CGRect {
        CGRect(x: area.minX, y: display.minY, width: area.width, height: ((area.midY - display.minY) * 2).rounded())
    }

    func start() {
        guard layOut() else { return close("macOS has no filter for it") }
        window.orderFrontRegardless()
        SharingPillCover.log.notice("Pill covered on display \(self.display, privacy: .public)")
    }

    private func layOut() -> Bool {
        let frame = BannerCover.flipped(Self.strip(over: area, on: bounds)), screen = NSScreen.screens.first { $0.displayNumber == display }
        guard let colors = (screen?.colorSpace ?? window.colorSpace)?.cgColorSpace,
            let layers = PillBackground.layers(size: frame.size, scale: screen?.backingScaleFactor ?? 2, colors: colors)
        else { return false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        window.setFrame(frame, display: false)
        window.contentView?.layer?.sublayers = layers
        CATransaction.commit()
        return true
    }

    /// To stay up over this place: the pill's, as it showed something (`seen`), or where it's to come.
    /// The place it waited at is kept while the pill is in it.
    func cover(_ place: CGRect, seen: Bool) {
        if seen {
            self.seen = true
            quietSince = .now
        }
        guard !place.isNull, !area.contains(place) else { return }
        area = place
        _ = layOut()
    }

    /// Its pill fades out.
    func fade() { faded = true }

    func close(_ why: String) {
        guard !isClosed else { return }
        isClosed = true
        window.orderOut(nil)
        window.close()
        SharingPillCover.log.notice("Pill uncovered on display \(self.display, privacy: .public): \(why, privacy: .public)")
    }
}

/// What's behind a pill, shown over it: the menu bar's rows just above and just under it, brought over it, the one going
/// over into the other. macOS does it itself each time it draws the screen, so it's never late, whatever goes on behind
/// the menu bar, and no picture is ever taken. With the filter its glass bends light with: a map says for each place how
/// far off what's shown there is, to its right in red and above it in green, and in blue how solid it is, in the
/// display's own colors, or they'd come out as others (found by trying it, 2026-12-25, macOS 27.4).
enum PillBackground {
    /// How far inside the menu bar's edges the rows are. A window right under it has the line round it on its last point.
    static let above: CGFloat = 1.5
    static let under: CGFloat = 1.75
    /// How far from them the pill's cover begins, or the one from under it would show what the one from above does.
    static let apart: CGFloat = 0.75

    /// For a part of the menu bar, as tall as it is. Nil where macOS has no such filter.
    @MainActor static func layers(size: CGSize, scale: CGFloat, colors: CGColorSpace) -> [CALayer]? {
        let layers = [true, false].compactMap { layer(fromAbove: $0, size: size, scale: scale, colors: colors) }
        guard layers.count == 2 else { return nil }
        let mask = CAGradientLayer()
        mask.frame = CGRect(origin: .zero, size: size)
        mask.colors = [CGColor.black, CGColor.clear]
        mask.locations = [under / size.height, 1 - above / size.height].map { $0 as NSNumber }
        layers[1].mask = mask
        return layers
    }

    @MainActor private static func layer(fromAbove: Bool, size: CGSize, scale: CGFloat, colors: CGColorSpace) -> CALayer? {
        guard let backdrop = NSClassFromString("CABackdropLayer") as? CALayer.Type, let filter = NSClassFromString("CAFilter") as? NSObject.Type,
            let move = filter.perform(NSSelectorFromString("filterWithType:"), with: "displacementMap")?.takeUnretainedValue() as? NSObject,
            let image = map(fromAbove: fromAbove, height: size.height, scale: scale, colors: colors)
        else { return nil }
        let layer = backdrop.init(), map = CALayer()
        layer.frame = CGRect(origin: .zero, size: size)
        layer.setValue(true, forKey: "windowServerAware")
        layer.setValue(1, forKey: "scale")
        map.name = "map"
        map.frame = layer.bounds
        map.contents = image
        map.magnificationFilter = .nearest
        layer.addSublayer(map)
        move.setValue("map", forKey: "inputSourceSublayerName")
        move.setValue(fromAbove ? size.height : -size.height, forKey: "inputAmount")
        layer.filters = [move]
        return layer
    }

    /// One pixel wide, the top row first: how far each row is from the one shown there, of the whole height. The rows that
    /// aren't solid say it too: macOS goes over from each row of the map into the next, and beside one that says none, the
    /// last solid one showed what's half as far, a line of the pill.
    static func map(fromAbove: Bool, height: CGFloat, scale: CGFloat, colors: CGColorSpace) -> CGImage? {
        let rows = Int((height * scale).rounded())
        let bytes = (0..<rows).flatMap { row -> [UInt8] in
            let fromTop = (CGFloat(row) + 0.5) / scale
            let far = max(fromAbove ? fromTop - above : height - under - fromTop, 0)
            let isOver = fromTop > above + apart && fromTop < height - under - apart
            return [0, UInt8((far / height * 255).rounded()), isOver ? 255 : 0, 255]
        }
        return CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(
                width: 1, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4, space: colors,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent)
        }
    }
}

/// Takes every click over a covered pill and does nothing with it, as the menu bar does where no pill
/// is: the pill's hidden, so it isn't to be opened. Its panel never comes to the front of the apps, nor
/// takes the keyboard.
final class ClickStop: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func otherMouseUp(with event: NSEvent) {}
}
