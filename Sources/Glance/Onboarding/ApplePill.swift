//
//  ApplePill.swift
//  Glance
//
//  Created by Gaty on 25/12/2026.
//

import AppKit

/// One of macOS's own pills and the card that opens from it, for the welcome tour's menu bar (see `TourItem`). Apple's own
/// code for it runs in two helpers (see `GlancePills`): in one what the app draws in both, and in the other all that macOS's
/// menu bar has round that, and what a click does. Each goes on in layers that are shown elsewhere as they go on, the app's in
/// the pill and its card, and the pill in Glance's item; the card is a window of the menu bar's code's own. As that's this
/// Mac's own copy of the code, they look and move as macOS's do after every update of macOS. Glance draws none itself, and
/// only says where the pill is and what was pressed: one that's ever gone from macOS doesn't show, and `MacActivitiesTests`
/// names it.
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

    /// One of Glance's own, over one of Apple's on the card: what it's called, where it is from the card's top left corner, and
    /// what it does.
    struct CardButton { var name: String, place: CGRect, press: () -> Void }

    /// What the pointer has been pressed on: the pill, or anything but it and its card.
    enum Click: String, Encodable { case pill, elsewhere }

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
    private struct Order: Encodable { var title: String, length: Double, start: Double, stopped: Double?, picture: String?, levels: String?, shows: Bool }

    /// All that the menu bar's code is to go by (see `MenuBarPill` there).
    struct BarOrder: Encodable {
        struct Button: Encodable { var name: String, place: CGRect }
        var name = "", layers: [String: Layer] = [:], buttons: [Button] = [], tint: [Double]?
        var place: CGRect, copy: CGRect?, isDark: Bool, isMirrored: Bool
        var click: Click?, isOver = false, isHidden: Bool

        @MainActor init(_ place: Place) {
            (self.place, copy, isDark, isHidden, isMirrored) = (place.own, place.copy, place.isDark, !place.isSeen, NotchController.readsRightToLeft)
        }
    }

    let kind: Kind
    private(set) var pill: Layer?
    /// The same for the other menu bars, where it stays closed.
    private(set) var copy: Layer?
    /// Where its card is on the screen, while it's open.
    private(set) var card: CGRect?
    var isOpen: Bool { card != nil }
    var isOver: Bool { app.isOver }
    /// What the app draws, by macOS's names for the ends of a pill and its card.
    private var layers: [String: Layer] = [:]
    private var places: [CGRect] = []
    private var tint: [Double]?
    private var stopped: Date?
    /// It's to go: the last button on its card was pressed, or Apple's code has quit.
    @ObservationIgnored var leaves: () -> Void = {}
    @ObservationIgnored private var start = Date.now
    @ObservationIgnored private var place = Place.coming
    @ObservationIgnored private var bar: PillsHelper?
    private let app: PillsHelper, levels: URL?

    /// Nil if there's no helper for it. `rooms` is how much room the menu bar has for what's drawn in it, as its own code says,
    /// and `sound` that of the song to be recognized.
    init?(_ kind: Kind, rooms: String, sound: PicturedSound? = nil, helpers: URL) {
        let folder = PillsHelper.folder()
        guard let app = PillsHelper(kind.rawValue, folder: folder, program: helpers.appending(path: kind.program.lastPathComponent), rooms: rooms) else { return nil }
        (self.kind, self.app, levels) = (kind, app, kind == .recognition ? folder.appending(path: "levels") : nil)
        if let levels {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Self.levels(of: sound ?? PicturedSound()).write(to: levels)
        }
        app.heard = { [weak self] in self?.hear($0) }
        app.quit = { [weak self] in self?.quit() }
        tell()
    }

    /// From here on it's seen, as far along as if it had begun at `start`, in the menu bar whose code runs in `bar`.
    func show(since start: Date, in bar: PillsHelper) {
        (self.start, self.bar) = (start, bar)
        bar.heard = { [weak self] in self?.hear($0) }
        bar.quit = { [weak self] in self?.quit() }
        tell()
    }

    /// Whether it comes in time. One that was ready takes no more than a moment.
    func isThere() async -> Bool {
        if pill == nil { _ = await bar?.says("pill", within: .seconds(2.5)) }
        return pill != nil && !isOver && bar?.isOver == false
    }

    /// macOS has it there, and the pointer was pressed on it, or elsewhere while it's open. What comes of that is up to
    /// Apple's code.
    func click(_ click: Click, at place: Place? = nil) {
        self.place = place ?? self.place
        tellBar(click)
    }

    /// For good. Its card closes, and not before `time` is over it's gone: macOS folds it first.
    func stop(after time: Duration = .zero) {
        leaves = {}
        tellBar(isOver: true)
        Task {
            try? await Task.sleep(for: time)
            app.stop()
            bar?.stop()
        }
    }

    /// One can't do without the other.
    private func quit() {
        app.stop()
        bar?.stop()
        leaves()
    }

    /// Apple's own are only seen: pressed, they could reach what's really going on, such as the user's own stopwatch. These are
    /// over them, and change only what's made up. The last ends it, and the first of Clock's stops the time or has it go on.
    /// The others do nothing here.
    var buttons: [CardButton] {
        let places = NotchController.readsRightToLeft ? places.reversed() : places
        return places.enumerated().compactMap { index, place in
            if index == places.count - 1 {
                return CardButton(name: kind == .call ? String(localized: "End") : String(localized: "Stop"), place: place) { [weak self] in self?.leaves() }
            }
            guard index == 0, kind == .timer || kind == .stopwatch else { return nil }
            return CardButton(name: stopped == nil ? String(localized: "Pause") : String(localized: "Resume"), place: place) { [weak self] in self?.pause() }
        }
    }

    private func pause() {
        (start, stopped) = stopped.map { (start + Date.now.timeIntervalSince($0), nil) } ?? (start, .now)
        tell()
        tellBar()
    }

    private func tell() {
        app.tell(
            Order(
                title: kind.title, length: 300, start: start.timeIntervalSinceReferenceDate, stopped: stopped?.timeIntervalSinceReferenceDate,
                picture: kind == .airDrop ? ActivityBench.photoFile?.path : nil, levels: levels?.path, shows: bar != nil))
    }

    /// Not before the app has drawn all of it: its card comes last.
    private func tellBar(_ click: Click? = nil, isOver: Bool = false) {
        guard layers["banner"] != nil else { return }
        var order = BarOrder(place)
        (order.name, order.layers, order.tint, order.click, order.isOver) = (kind.name, layers, tint, click, isOver)
        order.buttons = buttons.map { .init(name: $0.name, place: $0.place) }
        bar?.tell(order)
    }

    /// Of the app's: the number of each layer, how wide and how high it is, where the card's buttons are and what tint its
    /// glass is to have. Of the menu bar's: the pill's layers the same way, where its card is, and which button was pressed.
    private func hear(_ line: String) {
        let words = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init), rest = words.count > 1 ? words[1] : ""
        let numbers = rest.split(separator: " ").compactMap { Double($0) }
        let layer = numbers.count == 3 ? UInt32(exactly: numbers[0]).map { Layer(number: $0, size: CGSize(width: numbers[1], height: numbers[2])) } : nil
        switch words[0] {
        case "pill": pill = layer ?? pill
        case "copy": copy = layer ?? copy
        case "card": card = numbers.count == 4 ? CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]) : nil
        case "press": if let button = Int(rest), buttons.indices.contains(button) { buttons[button].press() }
        case "compactLeading", "compactTrailing", "banner":
            layers[words[0]] = layer
            tellBar()
        case "buttons":
            let all = try? JSONDecoder().decode([[Double]].self, from: Data(rest.utf8))
            places = all?.filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) } ?? []
            tellBar()
        case "tint":
            tint = numbers.count == 4 ? numbers : nil
            tellBar()
        default: break
        }
    }

    /// How far up each of six bars of sound is, from nothing to 255, for every 4,096 samples of the 48,000 a second.
    private static func levels(of sound: PicturedSound) -> Data {
        let every = 4096.0 / 48000
        return Data((0..<Int(60 / every)).flatMap { sound.levels(at: sound.start + (Double($0) + 0.5) * every).map { UInt8(min(max($0, 0), 1) * 255) } })
    }
}

/// One of each kind, seen by nobody yet, and the menu bar's code for whichever is next: from nothing they take half a second,
/// and a pointer may be gone by then.
@available(macOS 27.3, *)
@MainActor
final class ApplePills {
    private let helpers: URL
    private var waiting: [ApplePill.Kind: ApplePill] = [:]
    private var bar: PillsHelper?
    /// As the menu bar's code says it, which the apps' are told as they start.
    private var rooms: String?
    private var preparing: Task<Void, Never>?

    init(helpers: URL = PillsHelper.program.deletingLastPathComponent()) { self.helpers = helpers }

    /// Has one wait for each kind that has none, one after another.
    func prepare(_ song: NowPlaying?) {
        preparing?.cancel()
        preparing = Task {
            for kind in ApplePill.Kind.allCases where waiting[kind] == nil {
                guard !Task.isCancelled, let rooms = await room() else { return }
                try? await Task.sleep(for: .seconds(0.15))
                guard !Task.isCancelled else { return }
                waiting[kind] = ApplePill(kind, rooms: rooms, sound: song?.picturedSound, helpers: helpers)
            }
        }
    }

    /// The one that waits, or else a new one, as far along as if it had begun at `start`. Nil if this macOS has none.
    func next(_ kind: ApplePill.Kind, _ song: NowPlaying?, since start: Date) async -> ApplePill? {
        guard let rooms = await room(), !Task.isCancelled, let bar else { return nil }
        let ready = waiting.removeValue(forKey: kind)
        guard let pill = ready?.isOver == false ? ready : ApplePill(kind, rooms: rooms, sound: song?.picturedSound, helpers: helpers) else { return nil }
        pill.show(since: start, in: bar)
        self.bar = nextBar()
        return pill
    }

    /// None waits any longer.
    func forget() {
        preparing?.cancel()
        waiting.values.forEach { $0.stop() }
        bar?.stop()
        (waiting, bar) = ([:], nil)
    }

    /// How much there is for what an app draws, once the menu bar's code runs.
    private func room() async -> String? {
        if bar?.isOver != false { bar = nextBar() }
        guard let bar else { return nil }
        if rooms == nil { _ = await bar.says("rooms", within: .seconds(2.5)) }
        return bar.isOver ? nil : rooms
    }

    private func nextBar() -> PillsHelper? {
        let bar = PillsHelper("menuBar", folder: PillsHelper.folder(), program: helpers.appending(path: PillsHelper.program.lastPathComponent))
        bar?.heard = { [weak self] line in if line.hasPrefix("rooms ") { self?.rooms = String(line.dropFirst(6)) } }
        bar?.tell(ApplePill.BarOrder(.coming))
        return bar
    }
}
