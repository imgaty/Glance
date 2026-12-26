//
//  ApplePill.swift
//  Glance
//
//  Created by Gaty on 25/12/2026.
//

import AppKit

/// One of macOS's own pills and the card that opens from it, for the welcome tour's menu bar (see `TourItem`). A helper runs
/// the code Apple draws them with (see `GlancePills`), and each goes on there in a layer that Glance shows as it goes on. As
/// that's this Mac's own copy of the code, they look and move as macOS's do after every update of macOS. Glance draws none
/// itself: one that's ever gone from macOS doesn't show, and `MacActivitiesTests` names it.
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

    /// A layer in the helper, and how large what's in it is.
    struct Layer: Equatable { var number: UInt32, size: CGSize }

    /// One of Glance's own, over one of Apple's on the card: what it's called, where it is from the card's top left corner, and
    /// what it does.
    struct CardButton { var name: String, place: CGRect, press: () -> Void }

    /// Which moment to show, and what of (see `GlancePills`).
    private struct Order: Encodable { var title: String, length: Double, start: Double, stopped: Double?, picture: String?, levels: String?, shows: Bool }

    let kind: Kind
    private(set) var pill: Layer?
    private(set) var card: Layer?
    /// Its card is open.
    var isOpen = false
    private var places: [CGRect] = []
    private var stopped: Date?
    /// It's to go: the last button on its card was pressed, or Apple's code has quit.
    @ObservationIgnored var leaves: () -> Void = {}
    @ObservationIgnored private var start = Date.now
    @ObservationIgnored private var shows = false
    private let helper: PillsHelper, levels: URL?

    /// Nil if there's no helper for it. `sound` is that of the song to be recognized.
    init?(_ kind: Kind, sound: PicturedSound? = nil, helpers: URL = PillsHelper.program.deletingLastPathComponent()) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Glance-pill-\(UUID().uuidString)", directoryHint: .isDirectory)
        guard let helper = PillsHelper(kind.rawValue, folder: folder, program: helpers.appending(path: kind.program.lastPathComponent)) else { return nil }
        (self.kind, self.helper, levels) = (kind, helper, kind == .recognition ? folder.appending(path: "levels") : nil)
        if let levels {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Self.levels(of: sound ?? PicturedSound()).write(to: levels)
        }
        helper.heard = { [weak self] in self?.hear($0) }
        helper.quit = { [weak self] in self?.leaves() }
        tell()
    }

    /// From here on it's seen, as far along as if it had begun at `start`, and its card can be opened.
    func show(since start: Date) {
        (self.start, shows) = (start, true)
        tell()
    }

    /// Whether it comes in time. One that was ready takes no more than a moment.
    func isThere() async -> Bool {
        if pill == nil { _ = await helper.says("pill", within: .seconds(2.5)) }
        return pill != nil && !helper.isOver
    }

    /// For good. Not before `time` is over: macOS folds it first.
    func stop(after time: Duration = .zero) {
        leaves = {}
        Task {
            try? await Task.sleep(for: time)
            helper.stop()
        }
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
    }

    private func tell() {
        helper.tell(
            Order(
                title: kind.title, length: 300, start: start.timeIntervalSinceReferenceDate, stopped: stopped?.timeIntervalSinceReferenceDate,
                picture: kind == .airDrop ? ActivityBench.photoFile?.path : nil, levels: levels?.path, shows: shows))
    }

    /// The number of the pill's layer or the card's, how wide and how high it is, or where the card's buttons are.
    private func hear(_ line: String) {
        let words = line.split(separator: " ", maxSplits: 1)
        guard words.count == 2 else { return }
        let numbers = words[1].split(separator: " ").compactMap { Double($0) }
        switch words[0] {
        case "pill" where numbers.count == 3: pill = Layer(number: UInt32(numbers[0]), size: CGSize(width: numbers[1], height: numbers[2]))
        case "card" where numbers.count == 3: card = Layer(number: UInt32(numbers[0]), size: CGSize(width: numbers[1], height: numbers[2]))
        case "buttons":
            let all = try? JSONDecoder().decode([[Double]].self, from: Data(words[1].utf8))
            places = all?.filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) } ?? []
        default: break
        }
    }

    /// How far up each of six bars of sound is, from nothing to 255, for every 4,096 samples of the 48,000 a second.
    private static func levels(of sound: PicturedSound) -> Data {
        let every = 4096.0 / 48000
        return Data((0..<Int(60 / every)).flatMap { sound.levels(at: sound.start + (Double($0) + 0.5) * every).map { UInt8(min(max($0, 0), 1) * 255) } })
    }

    // MARK: Ready before they're pointed at

    /// One of each kind, seen by nobody yet. From nothing one takes half a second, and a pointer may be gone by then.
    private static var waiting: [Kind: ApplePill] = [:]
    private static var preparing: Task<Void, Never>?

    /// Has one wait for each kind that has none, one after another.
    static func prepare(_ song: NowPlaying) {
        preparing?.cancel()
        preparing = Task {
            for kind in Kind.allCases where waiting[kind] == nil {
                try? await Task.sleep(for: .seconds(0.15))
                guard !Task.isCancelled else { return }
                waiting[kind] = ApplePill(kind, sound: song.picturedSound)
            }
        }
    }

    /// The one that waits, or else a new one.
    static func next(_ kind: Kind, _ song: NowPlaying?) -> ApplePill? {
        if let one = waiting.removeValue(forKey: kind), !one.helper.isOver { return one }
        return ApplePill(kind, sound: song?.picturedSound)
    }

    /// None waits any longer.
    static func forget() {
        preparing?.cancel()
        waiting.values.forEach { $0.stop() }
        waiting = [:]
    }
}
