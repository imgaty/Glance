//
//  TourMenuBar.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import ActivityKit
import AppKit
import OSLog
import SwiftUI

/// The welcome tour's Live Activities in the menu bar, as macOS has its own. What plays is macOS's own pill (see
/// `TourSong`). The rest macOS shows only for Apple's own programs, so each is a Live Activity of Glance's, whose pill and
/// card macOS draws there (see `TourActivity`), or, for what macOS only announces, macOS's own banner, on the tour's
/// display (see `TourBanner`). Not before macOS 27.3, whose menu bar has none.
@available(macOS 27.3, *)
@MainActor
final class TourMenuBar {
    private static let log = Logger(subsystem: "dev.vibe.Glance", category: "tour")
    private var song: NowPlaying?
    private var shown: PreviewActivity?
    private var pill: (activity: Activity<TourActivity>, state: TourActivity.ContentState)?
    /// What's in it, as Apple's own code draws it.
    private var apple: ApplePills?
    /// What plays, as macOS has been told.
    private var told: TourSong?
    private var banner: TourBanner?
    /// The last ones, while they still go: macOS has one at a time.
    private var going: [TourBanner] = []
    /// The Mac's icons are known only while they're watched, and a banner hangs from one.
    private var watchesIcons = false {
        didSet { if watchesIcons != oldValue { watchesIcons ? MenuBarItems.shared.watch() : MenuBarItems.shared.unwatch() } }
    }
    private var following: Task<Void, Never>?
    private var presses: Task<Void, Never>?
    private var quits: NSObjectProtocol?

    /// Before the first. macOS keeps them whether Glance is open or not, so none is left as it quits.
    func prepare(_ song: NowPlaying) {
        self.song = song
        ApplePills.prepare(song)
        quits =
            quits
            ?? NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Self.clear(waits: true) }
            }
    }

    /// Takes away any that's there, such as one left by a Glance that never got to quit.
    static func clear(waits: Bool = false) {
        let left = Activity<TourActivity>.activities, gone = DispatchSemaphore(value: 0)
        guard !left.isEmpty else { return }
        Task.detached {
            for one in left { await one.end(nil, dismissalPolicy: .immediate) }
            gone.signal()
        }
        if waits { _ = gone.wait(timeout: .now() + 0.5) }
    }

    /// Nil takes it away. `start` is when a call, a timer or a recording began.
    func show(_ activity: PreviewActivity?, since start: Date = .now) {
        guard activity != shown else { return }
        following?.cancel()
        presses?.cancel()
        takePillAway()
        if let banner {
            going.append(banner)
            banner.leave { [weak self] in self?.going.removeAll { $0 === banner } }
        }
        (banner, shown) = (nil, activity)
        guard let activity else { return }
        watchesIcons = true
        if activity == .announcement, let song, let told = TourSong(song) {
            play(told)
        } else if let kind = TourActivity.Kind(activity) {
            ask(for: kind, since: start)
        } else {
            announce(activity)
        }
    }

    /// For good.
    func end() {
        show(nil)
        watchesIcons = false
        ApplePills.stop()
    }

    /// It's open, or the pointer is on it, or by it in the menu bar.
    var isHeld: Bool {
        if banner?.hasPointer == true { return true }
        guard pill != nil || told != nil else { return false }
        return Self.hasPointer || Self.isOpen
    }

    // MARK: Pills

    /// macOS's own pill for it, or, if there's no telling macOS, one like the others.
    private func play(_ told: TourSong) {
        self.told = told
        following = Task { [weak self] in
            let isThere = await told.isThere()
            guard !Task.isCancelled, let self else { return }
            guard isThere else {
                takePillAway()
                return ask(for: .playing, since: .now)
            }
            MenuBarLiveActivities.shared.tour(true, showing: MenuBarLiveActivities.nowPlayingPill)
        }
    }

    private func ask(for kind: TourActivity.Kind, since start: Date) {
        let waited = ApplePills.waiting(for: kind), apple = waited?.pills ?? ApplePills(kind)
        var state = waited?.state ?? TourActivity.ContentState(kind, song: song, since: start)
        self.apple = apple
        apple?.show(state, song: song)
        following = Task { [weak self] in
            state.film = await apple?.still()
            guard !Task.isCancelled, let self else { return }
            if waited != nil { state.move(kind, song: song, for: Self.settles) }
            do {
                pill = (try Activity.request(attributes: TourActivity(kind: kind), content: .init(state: state, staleDate: nil)), state)
            } catch {
                return Self.log.error("macOS shows no \(kind.rawValue, privacy: .public): \(error, privacy: .public). \(Self.reason, privacy: .public)")
            }
            TourPress.pressed = { [weak self] in self?.press($0) }
            follow(after: Self.settles)
        }
    }

    /// macOS goes by Glance's name, not by which one asks, and has the one in Applications before any other: an older one
    /// there, which knows nothing of Live Activities, and none shows (the user, 2026-12-25: "no live activities showed").
    /// They can also be off in System Settings > Menu Bar.
    private static var reason: String {
        let taken = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MenuBarLiveActivities.glance)
        return taken?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL ? "It takes this for Glance." : "It takes \(taken?.path ?? "nothing") for Glance."
    }

    /// How long the first update waits. Each has macOS begin again, so none can come before the pill has, which takes up
    /// to a second.
    static let settles = 1.6

    /// Updates it from here on: macOS keeps a picture of it, not the views, so what moves goes from one update to the next.
    /// Each begins where the last one ends, so they come as they're due, not one wait after another.
    private func follow(after first: Double) {
        following?.cancel()
        guard let activity = pill?.activity, let every = activity.attributes.kind.moves else { return }
        following = Task { [weak self] in
            var due = ContinuousClock.now + .seconds(first)
            while true {
                try? await Task.sleep(until: due, tolerance: .zero, clock: .continuous)
                guard !Task.isCancelled, let self, pill?.activity.id == activity.id, pill?.state.stopped == nil else { return }
                update()
                due = max(due + .seconds(every), .now)
            }
        }
    }

    private func update() {
        guard let pill else { return }
        let kind = pill.activity.attributes.kind
        self.pill?.state.move(kind, song: song)
        self.pill?.state.film = apple?.film()
        guard let state = self.pill?.state else { return }
        Task { await pill.activity.update(.init(state: state, staleDate: nil)) }
    }

    /// Its buttons change only what's made up.
    private func press(_ button: TourActivity.Button) {
        guard let pill else { return }
        guard button != .stop else { return takePillAway() }
        if pill.activity.attributes.kind == .playing, let song {
            switch button {
            case .previous: song.previous()
            case .next: song.next()
            default: song.togglePlayPause()
            }
        } else if let stopped = pill.state.stopped {
            self.pill?.state.start += Date.now.timeIntervalSince(stopped)
            self.pill?.state.stopped = nil
        } else {
            self.pill?.state.stopped = .now
        }
        guard let apple else {
            update()
            return follow(after: pill.activity.attributes.kind.moves ?? 0)
        }
        following?.cancel()
        self.pill?.state.move(pill.activity.attributes.kind, song: song)
        guard let state = self.pill?.state else { return }
        apple.show(state, song: song)
        following = Task { [weak self] in
            // As it now stands, then on from there.
            let still = await apple.still()
            guard !Task.isCancelled, let self, self.pill?.activity.id == pill.activity.id else { return }
            self.pill?.state.film = still
            if let state = self.pill?.state { await pill.activity.update(.init(state: state, staleDate: nil)) }
            follow(after: Self.settles)
        }
    }

    private func takePillAway() {
        if let told {
            // Unless the tour is over, which has the Mac's own back already.
            if MenuBarLiveActivities.tours { MenuBarLiveActivities.shared.tour(true) }
            told.leave(after: .seconds(0.6))
            self.told = nil
        }
        apple?.stop()
        apple = nil
        // The pointer may well come back to it.
        if let song { ApplePills.prepare(song) }
        guard let pill else { return }
        self.pill = nil
        Task { await pill.activity.end(nil, dismissalPolicy: .immediate) }
    }

    /// In the part of the menu bar that has them.
    private static var hasPointer: Bool {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) else { return false }
        let resting = NotchController.resting(on: screen), far = resting.size.width / 2
        guard pointer.y > screen.frame.maxY - resting.menuBar else { return false }
        return NotchController.readsRightToLeft ? pointer.x < resting.centerX - far : pointer.x > resting.centerX + far
    }

    /// A pill's card is a window of the menu bar's own program, taller than the menu bar.
    private static var isOpen: Bool {
        let agents = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").map(\.processIdentifier))
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains {
            guard let owner = $0[kCGWindowOwnerPID] as? pid_t, agents.contains(owner), let bounds = $0[kCGWindowBounds] as? [String: CGFloat] else { return false }
            return (bounds["Height"] ?? 0) > 50 && (bounds["Width"] ?? 0) < 600
        }
    }

    // MARK: Banners

    private func announce(_ activity: PreviewActivity) {
        following = Task { [weak self] in
            while self?.going.isEmpty == false {
                try? await Task.sleep(for: .seconds(0.02))
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled, let self, let screen = NSScreen.screens.first else { return }
            if activity == .level { presses = ActivityTurns.turnUpSound() }
            banner = TourBanner(activity, on: screen)
        }
    }
}

@available(macOS 27.3, *)
extension TourActivity.Kind {
    /// Nil for what macOS doesn't have in the menu bar itself.
    init?(_ activity: PreviewActivity) {
        switch activity {
        case .announcement: self = .playing
        case .call: self = .call
        case .timer: self = .timer
        case .stopwatch: self = .stopwatch
        case .airDrop: self = .airDrop
        case .voiceMemo: self = .voiceMemo
        case .screenRecording: self = .screenRecording
        case .recognition: self = .recognition
        case .shortcut: self = .shortcut
        case .lowBattery, .charging, .device, .focus, .level, .screenSharing, .alarm, .control: return nil
        }
    }

    /// How long what moves on it does so for in each update, in seconds: a recording's dot as long as macOS's own takes to
    /// get dimmer, or back.
    var moves: Double? {
        switch self {
        case .playing, .recognition: TourActivity.Sound.lasts
        case .voiceMemo: TourActivity.voiceUpdates
        case .screenRecording: 0.75
        case .timer, .stopwatch: 1
        case .call, .airDrop, .shortcut: nil
        }
    }
}

/// What each says, as it does on the notch.
@available(macOS 27.3, *)
@MainActor
extension TourActivity.ContentState {
    init(_ kind: TourActivity.Kind, song: NowPlaying?, since start: Date) {
        self.init(title: "", start: start)
        switch kind {
        case .playing: colors = song?.flow(from: .artwork).map { Self.colors(of: $0.bars) } ?? []
        case .call: title = ActivityTurns.call(since: start).name
        case .timer: (title, length) = (String(localized: "Timer"), 300)
        case .stopwatch: title = String(localized: "Stopwatch")
        case .airDrop: (title, detail) = ("AirDrop", ExpandedAirDropView.from(ActivityTurns.airDrop))
        case .voiceMemo: title = String(localized: "Voice Memo")
        case .screenRecording: title = String(localized: "Screen Recording")
        case .recognition: (title, detail, colors) = (String(localized: "Music Recognition"), String(localized: "Listening…"), [0x0088FF])
        case .shortcut:
            let shown = ShortcutShown(run: .fixture())
            (title, detail) = (shown.run.shortcut.name, shown.status)
            picture = ShortcutTileDrawer.tile(rgba: ShortcutPalette.newShortcut, isFlat: true).flatMap(Self.small)
        }
        move(kind, song: song, for: TourMenuBar.settles)
    }

    /// As it is now, and where what moves is to be as the next update comes, `time` seconds from now.
    mutating func move(_ kind: TourActivity.Kind, song: NowPlaying?, now: Date = .now, for time: Double? = nil) {
        let next = elapsed(now) + (stopped == nil ? time ?? kind.moves ?? 0 : 0)
        switch kind {
        case .playing:
            guard let song else { return }
            if title != song.title { (picture, sound.next) = (song.artwork.flatMap(Self.small), 0) }
            (title, detail, length) = (song.title, song.artist, song.duration)
            (start, stopped) = (now - song.position(at: now), song.isPlaying ? nil : now)
            hear(song.picturedSound, now)
        case .stopwatch: moves = [next / 60]
        case .timer: moves = [min(next / length, 1)]
        // These go on from where they were, whatever the time: the first update comes late, and they would rush by.
        case .recognition:
            moves = [(moves.first ?? 0) + TourActivity.Sound.lasts]
            hear(song?.picturedSound, now)
        case .voiceMemo: moves = [(moves.first ?? elapsed(now)) + TourActivity.voiceUpdates]
        case .screenRecording: moves = [moves.first == 1 ? 0.8 : 1]
        case .call, .airDrop, .shortcut: break
        }
    }

    /// On to the next readings, or down to nothing while it's stopped, with those it goes on with after that.
    private mutating func hear(_ heard: PicturedSound?, _ now: Date) {
        typealias Sound = TourActivity.Sound
        let heard = heard ?? PicturedSound()
        // Counted from the song's own start, which moves on with each pause.
        let first = sound.next > 0 ? sound.next : Int(max(now.timeIntervalSinceReferenceDate - heard.start, 0) / Sound.every)
        func readings(_ range: Range<Int>) -> [UInt8] {
            range.flatMap { heard.levels(at: heard.start + (Double($0) + 0.5) * Sound.every) }.map { UInt8(min(max($0, 0), 1) * 255) }
        }
        let after = stopped == nil ? first + Sound.readings : first
        let now = stopped == nil ? readings(first..<after) : Array(repeating: 0, count: Sound.readings * Sound.bars)
        sound = Sound(turn: sound.turn + 1, next: after, bars: Data(now + readings(after..<after + Sound.readings - 1)))
    }

    /// One for each bar.
    private static func colors(of strip: CGImage) -> [UInt32] {
        let strip = NSBitmapImageRep(cgImage: strip)
        return (0..<AudioLevels.bands).compactMap { band in
            let x = Int((Double(band) + 0.5) / Double(AudioLevels.bands) * Double(strip.pixelsWide))
            guard let color = strip.colorAt(x: x, y: strip.pixelsHigh / 2)?.usingColorSpace(.sRGB) else { return nil }
            return [color.redComponent, color.greenComponent, color.blueComponent].reduce(0) { $0 << 8 | UInt32(($1 * 255).rounded()) }
        }
    }

    /// Small enough to go with the rest. A JPEG, as macOS takes a second longer over a HEIC, and with no color profile,
    /// which alone would be too large.
    static func small(_ image: NSImage) -> Data? {
        for (side, quality) in [(72, 0.6), (72, 0.45), (56, 0.45), (40, 0.4)] {
            guard
                let small = CGContext(
                    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let whole = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else { return nil }
            small.interpolationQuality = .high
            // Over a larger one, which an icon's round corners, clear and so black in a JPEG, then show.
            let square = CGRect(x: 0, y: 0, width: side, height: side)
            small.draw(whole, in: square.insetBy(dx: -square.width / 4, dy: -square.width / 4))
            small.draw(whole, in: square)
            let data = NSMutableData()
            guard let drawn = small.makeImage(), let file = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(file, drawn, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(file), data.length < 2400 { return data as Data }
        }
        return nil
    }
}

/// A banner of macOS's (see `MacBanner`), in a window as large as macOS gives one, where macOS would put it on a
/// display. With the pointer on it, it's as much in use; the room round it takes nothing.
@MainActor
final class TourBanner {
    /// Over the menu bar and its items. The notch itself is one above.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)

    private let window: TourPanel
    private let view: NSView
    private let go: (@escaping () -> Void) -> Void
    private var monitors: [Any] = []

    /// Nil for what macOS has in the menu bar itself, or doesn't announce.
    init?(_ activity: PreviewActivity, on screen: NSScreen, level: NSWindow.Level = TourBanner.level) {
        guard #available(macOS 27.3, *), let banner = MacBanner(activity) else { return nil }
        let view = NotchHostingView(rootView: banner.view)
        view.sizingOptions = []
        (self.view, go) = (view, { banner.leave(gone: $0) })
        window = TourPanel(
            frame: MacBanners.frame(
                middle: MacBanners.middle(activity), on: screen.frame, menuBar: NotchController.resting(on: screen).menuBar,
                isMirrored: NotchController.readsRightToLeft),
            content: view)
        window.ignoresMouseEvents = true
        window.becomesKeyOnlyIfNeeded = true
        window.setAccessibilityElement(false)
        window.level = level
        window.orderFrontRegardless()
        // A test's is out of reach.
        guard level == Self.level else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in MainActor.assumeIsolated { self?.takeClicks() } },
            NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                MainActor.assumeIsolated { self?.takeClicks() }
                return event
            },
        ].compactMap { $0 }
    }

    /// The banner itself, as it's drawn now, or nil once it's closed.
    var frame: CGRect? {
        guard let drawn = view.layer?.sublayers?.first(where: { $0.frame.height > 40 }) else { return nil }
        return window.convertToScreen(view.convert(drawn.frame, to: nil))
    }

    var hasPointer: Bool { frame?.contains(NSEvent.mouseLocation) == true }

    private func takeClicks() {
        // Not in the middle of a drag, which may well go past it.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let takes = hasPointer
        if window.ignoresMouseEvents == takes { window.ignoresMouseEvents = !takes }
    }

    func leave(gone: @escaping () -> Void = {}) {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        window.ignoresMouseEvents = true
        // Held until it's gone.
        go {
            self.window.orderOut(nil)
            gone()
        }
    }
}
