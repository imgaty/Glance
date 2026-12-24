//
//  SharingPillCover.swift
//  Glance
//
//  Created by Gaty on 09/12/2026.
//

import AppKit
import ScreenCaptureKit
import os

/// macOS 27.3 shows what's being captured in its Audio and Video pill in the menu bar, left of the
/// status items: MenuBarAgent's `av-module-pill-<UUID>` ("AV Controls"), with a symbol for each thing:
/// `mic.fill` ("Microphone") while the microphone records (read by Accessibility 2026-12-13, a probe
/// recording), `rectangle.inset.filled.and.person.filled` while the screen is captured (2026-12-09,
/// Discord sharing the screen in a call). No setting hides it: it isn't one of the Live Activities
/// Menu Bar settings lists, and the menu bar's own way to hide it needs Apple's entitlement (see
/// `MenuBarLiveActivities`). So it's covered, as `BannerCover` covers a banner: by a window of Glance's
/// above it showing what's behind it. The status items are all drawn in WindowServer's "Menubar"
/// window, not in MenuBarAgent's, so the picture leaves that window out and shows the wallpaper the
/// menu bar stands on. The pill comes in left of the status items without moving them, so covered,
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
/// it, it's found in a still of the menu bar. With Screen Recording the cover shows what the screen does
/// behind the pill; without it, the wallpaper there, shaded as macOS shades it (see `MenuBarStill`), which
/// any app may picture. Only where that isn't what's there, as with the menu bar's background shown, or
/// before macOS 27, does a cover need them, and until then the share is left to the pill alone (see
/// `ScreenSharingWatch`).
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
    /// WindowServer's window the menu bar's items are drawn in, one a display.
    nonisolated static let menuBarWindow = "Menubar"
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
    /// Each menu bar as last read, for where a pill comes, the pills left out.
    private var lastBars: [Bar] = []
    /// What ScreenCaptureKit knows of the screen, fetched ahead, as it takes 30 to 60 ms.
    private var content: SCShareableContent?
    /// What each display's pill showed as it was covered, for the copy opened after a relaunch.
    private var shown: [CGDirectDisplayID: Set<String>] = [:]
    /// What the copy before covered, handed over as it quit to be opened again.
    private var handedOver = HandedOver()

    /// Where the pills covered before a relaunch are kept for the new copy.
    nonisolated static let handedOverKey = "relaunchCoveredPills"
    /// How long the new copy covers them by what was handed over, by when it has heard for itself.
    nonisolated static let handedOverFor: TimeInterval = 15

    /// The welcome tour is open, with Live Activities to show in the notch: every display's pill is covered
    /// while the screen's shared, as after it, though the tour's notch shows its own song and no share. The
    /// tour asks where they show, and macOS's still there with the notch picked looked broken (the user,
    /// 2026-12-24: "other ones are showing even if on the notch").
    private var touring = false

    func tour(_ covers: Bool) {
        // Its tests, run by another app, leave the menu bar's pills be.
        guard covers != touring, NotchSwipes.isGlance else { return }
        observe()
        touring = covers
        Self.log.notice("The welcome tour \(covers ? "covers" : "leaves", privacy: .public) the share's pill")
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
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SharingPillCover.shared.fetchContent() }
        }
        handedOver = HandedOver.take()
        // The menu bar's windows are made again with the Spaces, and the screen's displays as they wake.
        let workspace = NSWorkspace.shared.notificationCenter
        for change in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(forName: change, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SharingPillCover.shared.newSpace() }
            }
        }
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
        if Relaunch.quitting {
            HandedOver(pills: shown.filter { covers[$0.key]?.isClosed == false }).save()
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
    nonisolated static func coversMicrophone(defaults: UserDefaults = .standard) -> Bool {
        BannerCover.covers(nil, defaults: defaults)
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
    /// own song search too, and the screen captured by an app other than Glance.
    struct Capture: Equatable {
        var microphone = false
        var othersScreen = false
    }

    /// A line of Control Center's list read for the pill, or nil for any other line.
    nonisolated static func capture(in message: String, own: Set<String>) -> Capture? {
        guard let attributions = SensorAttributions.parse(message) else { return nil }
        return Capture(
            microphone: attributions.contains { $0.kind == microphoneKind },
            othersScreen: attributions.contains { $0.kind == SensorAttributions.screen && !own.contains($0.bundle) })
    }

    /// Whether a pill can be covered at all: found, and what's behind it pictured.
    nonisolated static var isAllowed: Bool { finds && pictures }

    /// By Accessibility, or in a still of the menu bar.
    nonisolated private static var finds: Bool { AXIsProcessTrusted() || MenuBarStill.isAvailable }

    /// With Screen Recording, or from the wallpaper, where the menu bar stands on nothing else.
    nonisolated private static var pictures: Bool { ScreenCapture.isAllowed || MenuBarStill.isAvailable && MenuBarStill.isClear }

    /// Asks macOS, once, for the Screen Recording a cover needs, as there's a pill to cover and no other
    /// way to picture what's behind it. Not where the pill couldn't be found; nor over the welcome tour;
    /// nor with an app in full screen on every display, whose menu bar is hidden.
    static func askToCover() {
        guard finds, !pictures, !OnboardingWindowController.isOpen else { return }
        guard !Set(NSScreen.screens.compactMap(\.displayNumber)).subtracting(fullScreenDisplays()).isEmpty else { return }
        ScreenCapture.askOnce()
    }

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
        let on = Self.coversMicrophone()
        guard on != following else { return }
        if on {
            following = true
            follow()
            fetchContent()
            Self.log.notice("Covering the microphone's pill, as Live Activities show in the notch")
        } else {
            unfollow()
            Self.log.notice("Leaving the microphone's pill to macOS")
        }
        watch(now: true)
    }

    private func unfollow() {
        following = false
        restart?.cancel()
        reader?.stop()
        reader = nil
        capture = Capture()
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
        guard generation == self.generation, following, capture != self.capture else { return }
        let began = capture.microphone && !self.capture.microphone
        self.capture = capture
        if began { noPill = [] }
        if began { place(lastBars, allowed: Self.isAllowed, adding: true) }
        watch(now: began)
    }

    /// Another Space, or the displays awake: the menu bar's windows are made again, and what's behind a
    /// pill may be another wallpaper, so each cover takes a picture at once, resting or not.
    private func newSpace() {
        fetchContent()
        covers.values.forEach { $0.pictureNow() }
    }

    fileprivate func fetchContent() {
        guard following, ScreenCapture.isAllowed else { return }
        Task {
            let fetched = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard self.following else { return }
            self.content = fetched
        }
    }

    // MARK: Covering

    /// Whether the menu bars are looked at: while a notch shows the share, a cover's up, the microphone
    /// records with its pill to be covered, or the welcome tour is open.
    private var active: Bool { touring || !notches.displays.isEmpty || !covers.isEmpty || (following && capture.microphone) }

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
            for cover in covers.values { cover.close("it can't be found or pictured any more") }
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
            let full = fullScreen.contains(display)
            let mic = microphone && !full
            let share = Self.coversShare(notchShows: touring || notches.displays.contains(display), fullScreen: full)
            let look = Look(
                pill: pill,
                covered: pill.map {
                    Self.covers($0.symbols, microphone: mic, share: share, capture: capture) || !full && handedOver.covers($0.symbols, on: display)
                } ?? false,
                coming: mic && capture.microphone && !noPill.contains(display),
                expected: Self.expected(on: bounds, among: bars))
            var cover = covers[display]
            let step = Self.step(look, on: bounds, quiet: cover.map(\.quiet))
            // A cover left with its last picture as its pill faded, wanted again: a new one, pictured anew.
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
                fetchContent()
            case .cover(let area):
                let shows = pill.map { !$0.symbols.isEmpty } ?? false
                if !shows { waiting = true }
                if let pill, shows { shown[display] = pill.symbols }
                if let cover {
                    cover.cover(area, seen: shows)
                } else {
                    let cover = PillCover(display: display, bounds: bounds, area: area, seen: shows)
                    covers[display] = cover
                    cover.start(content: content)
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
    /// point, where a window right under it has the line round it.
    nonisolated static func expected(on display: CGRect, among bars: [Bar]) -> CGRect? {
        guard let bar = bars.first(where: { $0.itemsStart != nil && display.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }),
            let start = bar.itemsStart
        else { return nil }
        return CGRect(x: start - 62, y: bar.frame.minY, width: 56, height: bar.frame.height - 1).intersection(display)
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

    /// Of ScreenCaptureKit's windows, the menu bar's own, WindowServer's, which belong to no app.
    nonisolated static func isMenuBarWindow(title: String?, app: String?) -> Bool {
        title == menuBarWindow && (app ?? "").isEmpty
    }

    /// The menu bar's windows on a display, among those ScreenCaptureKit knows, on the screen or not.
    nonisolated static func menuBarWindows(in content: SCShareableContent, on display: CGRect) -> [SCWindow] {
        content.windows.filter { isMenuBarWindow(title: $0.title, app: $0.owningApplication?.bundleIdentifier) && $0.frame.intersects(display) }
    }

    /// Whether what ScreenCaptureKit knew before still has a display's menu bar windows as they are now.
    /// They're made again now and then, as with a full-screen app's Space (seen 2026-12-13), and one left
    /// out of what's left out would put the pill in the cover's picture.
    nonisolated static func isCurrent(_ content: SCShareableContent, on display: CGRect) -> Bool {
        let known = Set(menuBarWindows(in: content, on: display).map(\.windowID))
        let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let now = Set(
            windows.compactMap { info -> CGWindowID? in
                guard info[kCGWindowName as String] as? String == menuBarWindow,
                    let bounds = info[kCGWindowBounds as String], let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary),
                    frame.intersects(display)
                else { return nil }
                return (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
            })
        return !known.isEmpty && known == now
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
    /// Where it's to be: pictured there, and the window goes there with the picture.
    private(set) var area: CGRect
    /// Whether it's been over its pill showing something, or waits where the pill's to come.
    private(set) var seen: Bool
    private var quietSince = ContinuousClock.now
    private let window: NSPanel
    private let image = CALayer()
    private let picture: PillPicture
    private(set) var isClosed = false
    /// Whether it's left with its last picture, as its pill fades out.
    private(set) var faded = false
    private var shown = false

    /// How long since it covered a pill showing something, or since it went up.
    var quiet: Duration { ContinuousClock.now - quietSince }

    init(display: CGDirectDisplayID, bounds: CGRect, area: CGRect, seen: Bool) {
        self.display = display
        self.area = area
        self.seen = seen
        let screen = NSScreen.screens.first { $0.displayNumber == display }
        let scale = screen?.backingScaleFactor ?? 2
        picture = PillPicture(display: display, bounds: bounds, scale: scale, area: area)
        window = NSPanel(contentRect: BannerCover.flipped(area), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: CoverLevel.value)
        // Clicks over the pill stop here (see `ClickStop`).
        window.ignoresMouseEvents = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // Out of every picture of the screen: a call's, and its own.
        window.sharingType = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary, .transient]
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.hidesOnDeactivate = false
        let view = ClickStop(frame: NSRect(origin: .zero, size: area.size))
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        image.frame = view.bounds
        image.contentsGravity = .resize
        image.contentsScale = scale
        image.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        image.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
        view.layer?.addSublayer(image)
        window.contentView = view
    }

    func start(content: SCShareableContent?) {
        picture.show = { [weak self] picture, area in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(picture, at: area) } }
        }
        picture.failed = { [weak self] why in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.close("not pictured: \(why)") } }
        }
        let picture = self.picture
        Task.detached(priority: .userInitiated) { await picture.start(content: content) }
    }

    /// A picture taken: shown where it was taken, the window moved there with it.
    private func show(_ picture: CGImage, at area: CGRect) {
        guard !isClosed else { return }
        let frame = BannerCover.flipped(area)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if window.frame != frame { window.setFrame(frame, display: false) }
        image.contents = picture
        CATransaction.commit()
        guard !shown else { return }
        shown = true
        window.orderFrontRegardless()
        SharingPillCover.log.notice("Pill covered on display \(self.display, privacy: .public)")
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
        picture.move(to: place)
    }

    /// What's behind it may have changed: pictured again at once.
    func pictureNow() { picture.wake() }

    /// Its pill fades out: no more pictures, as each would light the screen in the pill again.
    func fade() {
        guard !faded else { return }
        faded = true
        picture.stop()
        // Never pictured, it has nothing to show.
        if !shown { close("its pill went before it was pictured") }
    }

    func close(_ why: String) {
        guard !isClosed else { return }
        isClosed = true
        picture.stop()
        window.orderOut(nil)
        window.close()
        SharingPillCover.log.notice("Pill uncovered on display \(self.display, privacy: .public): \(why, privacy: .public)")
    }
}

/// Pictures of what's behind the pill, without the menu bar's windows: the wallpaper it stands on,
/// taken one after another, five a second while it moves and every ten seconds once it stays the same,
/// as soon as one's wanted and again as the place changes.
/// Still pictures, never a stream: macOS shows a screen being captured in this very pill for as long
/// as an app streams the screen (see `BannerCover`'s `Mirror`), so a stream would light the pill it
/// covers, and keep it lit once what it covered had gone. A still opens no such session. Without Screen
/// Recording it's the wallpaper alone that's pictured (see `MenuBarStill`), which macOS doesn't count.
final class PillPicture: @unchecked Sendable {
    let display: CGDirectDisplayID
    let bounds: CGRect
    let scale: CGFloat
    private let lock = NSLock()
    private var area: CGRect
    private var stopped = false
    private var pictures = 0
    private var awake = false
    var show: (@Sendable (CGImage, CGRect) -> Void)?
    var failed: (@Sendable (String) -> Void)?

    /// The soonest a picture is taken after the one before began: a wallpaper moves slowly, and a cover
    /// may stay up for a whole call. A picture takes 35 to 100 ms.
    static let every: Duration = .milliseconds(200)
    /// And after two alike in a row: a cover can stay up for hours, over a timer or a whole call, over a
    /// wallpaper that never moves, and each picture shows for a moment in the pill of an app using the
    /// camera. Five a second, over two displays' pills through a call, kept macOS's privacy indicator
    /// service busy with a whole core, and the Mac lagged (2026-12-20).
    static let rest: Duration = .seconds(10)
    /// And between two of the wallpaper alone, which show nowhere and take 5 ms: a window's shadow on the
    /// menu bar comes and goes with it.
    static let wallpaperRest: Duration = .seconds(1)

    /// How long after a picture begins till the next is taken: soon, or a while once it's the same as
    /// the one before.
    static func pause(after picture: Data?, last: Data?, rest: Duration = PillPicture.rest) -> Duration {
        picture != nil && picture == last ? rest : every
    }
    /// Pictures that may fail in a row, the last one staying meanwhile, before the cover gives up.
    static let failures = 3

    init(display: CGDirectDisplayID, bounds: CGRect, scale: CGFloat, area: CGRect) {
        self.display = display
        self.bounds = bounds
        self.scale = scale
        self.area = area
    }

    func start(content known: SCShareableContent?) async {
        guard ScreenCapture.isAllowed else {
            let bounds = self.bounds
            return await keep(rest: Self.wallpaperRest) { area in
                guard let image = MenuBarStill.behind(area, on: bounds) else { throw CocoaError(.featureUnsupported) }
                return image
            }
        }
        var content = known.flatMap { SharingPillCover.isCurrent($0, on: bounds) ? $0 : nil }
        if content == nil {
            do {
                content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            } catch {
                return fail("\(error)")
            }
        }
        guard let content, let screen = content.displays.first(where: { $0.displayID == display }) else { return fail("no display \(display)") }
        var known = content
        let menuBars = SharingPillCover.menuBarWindows(in: content, on: bounds)
        // Without the menu bar's windows to leave out, the picture would show the pill itself.
        guard !menuBars.isEmpty else { return fail("the menu bar's window unknown") }
        // Nor what's over the cover, which comes and goes: known afresh as something new is.
        var filter = SCContentFilter(display: screen, excludingWindows: menuBars)
        var leftOut: Set<CGWindowID> = []
        // A screenshot's own configuration, as `BannerCover`'s: the screen to the pixel.
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        configuration.ignoreShadows = false
        configuration.dynamicRange = .sdr
        await keep(rest: Self.rest) { [bounds, scale] area in
            let over = Set(BannerCover.over(area, among: BannerCover.shownWindows()).map(\.id))
            if over != leftOut {
                if !over.isSubset(of: known.windows.map(\.windowID)), let fresh = try? await BannerCover.askContent() { known = fresh }
                filter = SCContentFilter(display: screen, excludingWindows: menuBars + known.windows.filter { over.contains($0.windowID) })
                leftOut = over
            }
            configuration.sourceRect = area.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            configuration.width = Int((area.width * scale).rounded())
            configuration.height = Int((area.height * scale).rounded())
            let output = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
            guard let image = output.sdrImage else { throw CocoaError(.featureUnsupported) }
            return image
        }
    }

    /// One picture after another of where it's to be, each shown as it's taken, till it's stopped.
    private func keep(rest: Duration, _ take: (CGRect) async throws -> CGImage) async {
        var failedInARow = 0
        var last: Data?
        while let area = lock.withLock({ stopped ? nil : self.area }) {
            let began = ContinuousClock.now
            var pause = Self.every
            lock.withLock { awake = false }
            do {
                let image = try await take(area)
                let wanted: Bool = lock.withLock {
                    guard !stopped else { return false }
                    pictures += 1
                    return true
                }
                if wanted { show?(image, area) }
                let data = image.dataProvider?.data as Data?
                pause = Self.pause(after: data, last: last, rest: rest)
                last = data
                failedInARow = 0
            } catch {
                failedInARow += 1
                // The first picture failing leaves nothing to cover with; later ones, the last stays.
                if lock.withLock({ pictures == 0 }) || failedInARow >= Self.failures { return fail("\(error)") }
            }
            // Again once it's time, or at once for a new place.
            while ContinuousClock.now < began + pause, lock.withLock({ !stopped && !awake && self.area == area }) {
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    private func fail(_ why: String) {
        guard lock.withLock({ !stopped }) else { return }
        failed?(why)
    }

    func move(to area: CGRect) {
        lock.withLock { self.area = area }
    }

    func wake() {
        lock.withLock { awake = true }
    }

    func stop() {
        lock.withLock { stopped = true }
    }
}

/// Takes every click over a covered pill and does nothing with it, as the menu bar does where no pill
/// is: the pill's hidden, so it isn't to be opened. Its panel never comes to the front of the apps, nor
/// takes the keyboard.
final class ClickStop: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func otherMouseUp(with event: NSEvent) {}
}
