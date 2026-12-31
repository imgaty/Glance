//
//  ApplePill.swift
//  Glance
//
//  Created by Gaty on 25/12/2026.
//

import AppKit

/// One of macOS's own pills and the card that opens from it, for the welcome tour's menu bar (see `TourItem`). Apple's own
/// code for it runs in two helpers (see `GlancePills`): in one of its own what the app draws in both, and in one for all of
/// them what macOS's menu bar has round that, and what a click does. Each goes on in layers that are shown elsewhere as they
/// go on, the app's in the pill and its card, and the pill in Glance's item; the card is a window of the menu bar's code's own.
/// As that's this Mac's own copy of the code, they look and move as macOS's do after every update of macOS. Glance draws none
/// itself, and only says where the pill is and what was pressed: one that's ever gone from macOS doesn't show, and
/// `MacActivitiesTests` names it.
@available(macOS 27.3, *)
@MainActor
@Observable
final class ApplePill {
    enum Kind: String, CaseIterable {
        case call, timer, stopwatch, airDrop, voiceMemo, screenRecording, recognition, shortcut

        /// Nil for what plays (see `TourSong`), what macOS only announces (see `TourBanner`), and what the tour leaves out.
        init?(_ activity: PreviewActivity) {
            switch activity {
            case .call: self = .call
            case .timer: self = .timer
            case .stopwatch: self = .stopwatch
            case .airDrop: self = .airDrop
            case .voiceMemo: self = .voiceMemo
            case .screenRecording: self = .screenRecording
            case .recognition: self = .recognition
            case .shortcut: self = .shortcut
            case .announcement, .lowBattery, .charging, .device, .focus, .level, .screenSharing, .alarm, .control: return nil
            }
        }

        /// What runs it.
        var program: URL {
            switch self {
            case .timer, .stopwatch, .airDrop, .screenRecording, .recognition, .shortcut: PillsHelper.program
            case .call, .voiceMemo: PillsHelper.catalyst
            }
        }

        /// For VoiceOver.
        var name: String {
            switch self {
            case .call: String(localized: "Calls")
            case .timer: String(localized: "Timer")
            case .stopwatch: String(localized: "Stopwatch")
            case .airDrop: String(localized: "AirDrop")
            case .voiceMemo: String(localized: "Voice Memo")
            case .screenRecording: String(localized: "Screen Recording")
            case .recognition: String(localized: "Music Recognition")
            case .shortcut: String(localized: "Shortcuts")
            }
        }

        /// What Apple's code is told of it, for those it has to say something of: the same as on the notch.
        @MainActor fileprivate var title: String {
            switch self {
            case .call: ActivityTurns.call(since: .now).name
            case .airDrop: ActivityTurns.airDrop.sender
            case .shortcut: ShortcutRun.fixture().shortcut.name
            case .timer, .stopwatch, .voiceMemo, .screenRecording, .recognition: ""
            }
        }
    }

    /// A layer in a helper, and how large what's in it is.
    struct Layer: Encodable, Equatable { var number: UInt32, size: CGSize }

    /// Where the card is on the screen, and the level its window is at.
    struct Card: Equatable { var frame: CGRect, level: Int }

    /// One of Glance's own, over one of Apple's on the card: what it's called, where it is from the card's top left corner, what
    /// opens from it, and what else it does.
    struct CardButton { var name: String, place = CGRect.zero, menu: Layer? = nil, press: () -> Void = {} }

    /// What has been pressed: the pill, or anything but it and its card. By the pointer, the pill as it goes down on it and up
    /// again, wherever that is.
    enum Click: String, Encodable { case pill, down, up, elsewhere }

    /// Where the pill is, and where another menu bar has a copy of it, each as high as its menu bar.
    struct Place: Equatable {
        /// From the top left corner of the first display.
        var own: CGRect, copy: CGRect?
        var isDark = true
        /// Not in a test, whose card is only to be tried.
        var isSeen = true

        /// Before macOS has put it anywhere: on the display that's in use, and on another if there's one.
        @MainActor static var coming: Place {
            let screens = NSScreen.screens, main = NSScreen.main ?? screens.first
            func corner(_ screen: NSScreen) -> CGRect {
                CGRect(x: screen.frame.minX, y: fromTop(screen.frame).minY, width: 0, height: NotchController.resting(on: screen).menuBar)
            }
            return Place(own: main.map(corner) ?? .zero, copy: NSScreen.screensHaveSeparateSpaces ? screens.first { $0 != main }.map(corner) : nil)
        }

        /// AppKit counts from the bottom.
        @MainActor static func fromTop(_ frame: CGRect) -> CGRect {
            CGRect(x: frame.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - frame.maxY, width: frame.width, height: frame.height)
        }
    }

    /// Which moment the app's is to show, and what of (see `GlancePills`).
    private struct Order: Encodable {
        var title: String, length = 300.0, start: Double, stopped: Double?, laps: [Double], isMuted: Bool, isVideo: Bool, picture: String?, levels: String?, shows: Bool
    }

    /// What of the Mac's an app uses, which macOS says itself at the end of its pill, in place of what the app has there.
    enum Use: String, Encodable { case camera, mic }

    /// All that the menu bar's code is to go by for one of them (see `MenuBarPill` there).
    struct BarOrder: Encodable {
        var kind: String, name: String, layers: [String: Layer] = [:], tint: [Double]?, uses: Use?
        var place: CGRect, copy: CGRect?, isDark: Bool, isMirrored: Bool
        var click: Click?, isHidden: Bool

        @MainActor init(_ kind: Kind, at place: Place) {
            (self.kind, name, isMirrored) = (kind.rawValue, kind.name, NotchController.readsRightToLeft)
            (self.place, copy, isDark, isHidden) = (place.own, place.copy, place.isDark, !place.isSeen)
        }
    }

    /// Where what it's of stands: since when it's on or stopped, and what else was pressed on its card.
    private struct Moment { var start = Date.now, stopped: Date?, laps: [Double] = [], isMuted = false, isVideo = false }

    let kind: Kind
    private(set) var pill: Layer?
    /// The same for the other menu bars, where it stays closed.
    private(set) var copy: Layer?
    /// While it's open.
    private(set) var card: Card?
    var isOpen: Bool { card != nil }
    /// Without macOS's own sign for what its app uses, which this macOS has another way.
    private(set) var isUnsigned = false
    var isOver: Bool { app.isOver || bar.isOver }
    /// What the app draws, by macOS's names for the ends of a pill and its card.
    private var layers: [String: Layer] = [:]
    /// What opens from one of its card's buttons.
    private var menu: Layer?
    /// Where the card's buttons are, in the order they're read, and from the top down where one is over another.
    private var places: [CGRect] = []
    private var tint: [Double]?
    private var moment: Moment
    /// What the menu bar's code was last told that the app uses.
    @ObservationIgnored private var saidUse: Use?
    /// It's to go: it was ended on its card, or Apple's code has quit.
    @ObservationIgnored var leaves: () -> Void = {}
    @ObservationIgnored private var place = Place.coming
    @ObservationIgnored private var isShown = false
    @ObservationIgnored private var resting: Task<Void, Never>?
    private let app: PillsHelper, bar: PillsHelper, levels: URL?

    /// Drawn, and seen by nobody yet. Nil if there's no helper for it. The menu bar's code runs in `bar`, `rooms` is how much
    /// room that says there is for what's drawn in it, and `sound` is that of the song to be recognized.
    init?(_ kind: Kind, in bar: PillsHelper, rooms: String, sound: PicturedSound? = nil, helpers: URL) {
        let folder = PillsHelper.folder()
        guard let app = PillsHelper(kind.rawValue, folder: folder, program: helpers.appending(path: kind.program.lastPathComponent), rooms: rooms) else { return nil }
        (self.kind, self.app, self.bar, levels, moment) = (kind, app, bar, kind == .recognition ? folder.appending(path: "levels") : nil, Self.beginning(of: kind))
        if let levels {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Self.levels(of: sound ?? PicturedSound()).write(to: levels)
        }
        app.heard = { [weak self] in self?.hear($0) }
        app.quit = { [weak self] in self?.leaves() }
        tell()
    }

    /// Whether it comes in time. One that was ready is there already.
    func isThere() async -> Bool {
        let late = ContinuousClock.now + .seconds(2.5)
        while pill == nil, !isOver, .now < late, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
        return pill != nil && !isOver
    }

    /// From here on it's seen, as far along as if it had begun at `start`.
    func show(since start: Date) {
        resting?.cancel()
        (isShown, moment) = (true, Self.beginning(of: kind, at: start))
        tell()
    }

    /// Nobody is to see it any longer. Its card closes, and once macOS has taken the pill away too, it's as new.
    func hide() {
        leaves = {}
        if isOpen { click(.elsewhere) }
        resting?.cancel()
        resting = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            (isShown, moment) = (false, Self.beginning(of: kind))
            tell()
        }
    }

    /// For good.
    func stop() {
        leaves = {}
        resting?.cancel()
        app.stop()
    }

    /// macOS has it there, and the pointer was pressed on it, or elsewhere while it's open. What comes of that is up to
    /// Apple's code.
    func click(_ click: Click, at place: Place? = nil) {
        self.place = place ?? self.place
        tellBar(click)
    }

    /// Apple's own are only seen: pressed, they could reach what's really going on, such as the user's own stopwatch. These are
    /// over them, and do the same to what's made up. A card with others than it's known to have can only be ended, by its last.
    var buttons: [CardButton] {
        let all = does, known = places.count == all.count ? all : Array(repeating: nil, count: max(places.count - 1, 0)) + all.suffix(1)
        return zip(places, known).compactMap { place, button in
            guard var button else { return nil }
            button.place = place
            return button
        }
    }

    /// In the order they're read, and nil for one that does nothing here: the keypad, which a FaceTime call has no use for.
    private var does: [CardButton?] {
        func button(_ name: String, _ change: @escaping (inout Moment) -> Void) -> CardButton {
            CardButton(name: name) { [weak self] in
                guard let self else { return }
                change(&moment)
                tell()
            }
        }
        let end = CardButton(name: kind == .call ? String(localized: "End") : String(localized: "Stop")) { [weak self] in self?.leaves() }
        let pause = button(moment.stopped == nil ? String(localized: "Pause") : String(localized: "Resume")) { now in
            (now.start, now.stopped) = now.stopped.map { (now.start + Date.now.timeIntervalSince($0), nil) } ?? (now.start, .now)
        }
        switch kind {
        case .timer: return [pause, end]
        case .stopwatch: return [pause, moment.stopped == nil ? button(String(localized: "Lap")) { $0.laps.append(Date.now.timeIntervalSince($0.start)) } : end]
        case .call:
            let video = button(String(localized: "Video")) { $0.isVideo.toggle() }, mute = button(moment.isMuted ? String(localized: "Unmute") : String(localized: "Mute")) { $0.isMuted.toggle() }
            let more = CardButton(name: String(localized: "More"), menu: menu)
            // With the camera on the keypad is gone. Over the last there's then what brings FaceTime itself to the front, which
            // closes the card, but not with the Mac locked.
            let info = CardButton(name: String(localized: "Info")) { [weak self] in self?.click(.elsewhere) }
            let isOverLast = places.count == 5 && Self.areInOneColumn(places[3], places[4])
            return [video, mute] + (isOverLast ? [more, info] : places.count == 4 ? [more] : [nil, more]) + [end]
        case .airDrop, .voiceMemo, .screenRecording, .recognition, .shortcut: return [end]
        }
    }

    /// A call is one with the camera on.
    private static func beginning(of kind: Kind, at start: Date = .now) -> Moment { Moment(start: start, isVideo: kind == .call) }

    private var use: Use? {
        switch kind {
        case .call: moment.isVideo ? .camera : .mic
        case .voiceMemo: .mic
        case .timer, .stopwatch, .airDrop, .screenRecording, .recognition, .shortcut: nil
        }
    }

    private func tell() {
        app.tell(
            Order(
                title: kind.title, start: moment.start.timeIntervalSinceReferenceDate, stopped: moment.stopped?.timeIntervalSinceReferenceDate, laps: moment.laps,
                isMuted: moment.isMuted, isVideo: moment.isVideo, picture: kind == .airDrop ? ActivityBench.photoFile?.path : nil, levels: levels?.path, shows: isShown))
        if use != saidUse { tellBar() }
    }

    /// Not before the app has drawn all of it: its card comes last.
    private func tellBar(_ click: Click? = nil) {
        guard layers["banner"] != nil else { return }
        var order = BarOrder(kind, at: place)
        (order.layers, order.tint, order.uses, order.click) = (layers, tint, use, click)
        saidUse = use
        bar.tell(order)
    }

    /// Of the app's: the number of each layer, how wide and how high it is, where the card's buttons are and what tint its
    /// glass is to have. Of the menu bar's: the pill's layers the same way, and where its card is, and at which level.
    fileprivate func hear(_ line: String) {
        let words = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init), rest = words.count > 1 ? words[1] : ""
        let numbers = rest.split(separator: " ").compactMap { Double($0) }
        let layer = numbers.count == 3 ? UInt32(exactly: numbers[0]).map { Layer(number: $0, size: CGSize(width: numbers[1], height: numbers[2])) } : nil
        switch words[0] {
        case "pill": pill = layer ?? pill
        case "copy": copy = layer ?? copy
        case "card":
            card = numbers.count == 5 ? Int(exactly: numbers[4]).map { Card(frame: CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]), level: $0) } : nil
        case "compactLeading", "compactTrailing", "banner":
            layers[words[0]] = layer
            tellBar()
        case "unsigned": isUnsigned = true
        case "menu": menu = layer
        case "buttons":
            let all = try? JSONDecoder().decode([[Double]].self, from: Data(rest.utf8)), isMirrored = NotchController.readsRightToLeft
            places = (all?.filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) } ?? [])
                .sorted { Self.areInOneColumn($0, $1) ? $0.minY < $1.minY : ($0.midX < $1.midX) != isMirrored }
        case "tint":
            tint = numbers.count == 4 ? numbers : nil
            tellBar()
        default: break
        }
    }

    private static func areInOneColumn(_ one: CGRect, _ other: CGRect) -> Bool { abs(one.midX - other.midX) < 4 }

    /// How far up each of six bars of sound is, from nothing to 255, for every 4,096 samples of the 48,000 a second.
    private static func levels(of sound: PicturedSound) -> Data {
        let every = 4096.0 / 48000
        return Data((0..<Int(60 / every)).flatMap { sound.levels(at: sound.start + (Double($0) + 0.5) * every).map { UInt8(min(max($0, 0), 1) * 255) } })
    }
}

/// One of each kind, drawn and waiting, and the menu bar's code for all of them: from nothing one takes half a second, and a
/// click on its symbol is to show it at once.
@available(macOS 27.3, *)
@MainActor
final class ApplePills {
    private let helpers: URL
    private var all: [ApplePill.Kind: ApplePill] = [:]
    private var bar: PillsHelper?
    /// As the menu bar's code says it, which the apps' are told as they start.
    private var rooms: String?
    private var preparing: Task<Void, Never>?

    init(helpers: URL = PillsHelper.program.deletingLastPathComponent()) { self.helpers = helpers }

    /// Has one of each kind there is none of, one after another.
    func prepare(_ song: NowPlaying?) {
        preparing?.cancel()
        preparing = Task {
            for kind in ApplePill.Kind.allCases where all[kind]?.isOver != false {
                _ = await pill(kind, song)
                try? await Task.sleep(for: .seconds(0.15))
                guard !Task.isCancelled else { return }
            }
        }
    }

    /// The one there is, once it can be shown at once.
    func ready(_ kind: ApplePill.Kind) -> ApplePill? { all[kind].flatMap { $0.pill != nil && !$0.isOver ? $0 : nil } }

    /// The one there is, or else a new one. Nil if this macOS has none.
    func pill(_ kind: ApplePill.Kind, _ song: NowPlaying?) async -> ApplePill? {
        guard let rooms = await room(), !Task.isCancelled, let bar else { return nil }
        if let pill = all[kind], !pill.isOver { return pill }
        all[kind] = ApplePill(kind, in: bar, rooms: rooms, sound: song?.picturedSound, helpers: helpers)
        return all[kind]
    }

    /// None waits any longer. A card that's still open has the time to close.
    func forget() {
        preparing?.cancel()
        let pills = Array(all.values), bar = bar
        (all, self.bar) = ([:], nil)
        Task {
            try? await Task.sleep(for: .seconds(1))
            pills.forEach { $0.stop() }
            bar?.stop()
        }
    }

    /// How much there is for what an app draws, once the menu bar's code runs.
    private func room() async -> String? {
        if bar?.isOver != false { (bar, rooms) = (start(), nil) }
        guard let bar else { return nil }
        if rooms == nil { _ = await bar.says("rooms", within: .seconds(2.5)) }
        return bar.isOver ? nil : rooms
    }

    private func start() -> PillsHelper? {
        let bar = PillsHelper("menuBar", folder: PillsHelper.folder(), program: helpers.appending(path: PillsHelper.program.lastPathComponent))
        bar?.heard = { [weak self] in self?.hear($0) }
        bar?.quit = { [weak self] in self?.all.values.forEach { $0.leaves() } }
        // What it says of the room there is goes for all of them.
        bar?.tell(ApplePill.BarOrder(.timer, at: .coming))
        return bar
    }

    /// The room there is, or which of the pills it's about and what it has to say of that.
    private func hear(_ line: String) {
        let words = line.split(separator: " ", maxSplits: 1).map(String.init)
        guard words.count == 2 else { return }
        if words[0] == "rooms" { rooms = words[1] } else { ApplePill.Kind(rawValue: words[0]).flatMap { all[$0] }?.hear(words[1]) }
    }
}
