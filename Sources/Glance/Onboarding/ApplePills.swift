//
//  ApplePills.swift
//  Glance
//
//  Created by Gaty on 25/12/2026.
//

import Foundation

/// What's in macOS's own pills, for the welcome tour's: a helper runs the code Apple draws them with (see `GlancePills`)
/// and films it, a little ahead of time, for GlanceLive to play. As that's this Mac's own copy of the code, they look as
/// macOS's do after every update of macOS. If it's ever not to be had, Glance draws them itself (`TourLiveStart`).
@available(macOS 27.3, *)
@MainActor
final class ApplePills {
    private typealias Film = TourActivity.Film

    private struct Order: Encodable {
        var title: String, length: Double, start: Double, stopped: Double?, levels: String?, waits: Bool?
    }

    private let kind: TourActivity.Kind, name = UUID().uuidString, helper: PillsHelper
    private var turn = 0, heard: String?, files = 0

    /// Those with nothing to show yet, each with what it's to show, and when that began. From nothing a helper takes a
    /// second, and a pointer may be gone by then.
    private static var waiting: [TourActivity.Kind: (pills: ApplePills, state: TourActivity.ContentState)] = [:]
    private static var preparing: Task<Void, Never>?

    /// Has one wait for each kind, one after another, and another in its place after a while, as a timer's time is already
    /// going by.
    static func prepare(_ song: NowPlaying) {
        preparing?.cancel()
        preparing = Task {
            while true {
                for kind in TourActivity.Kind.allCases where kind.program != nil && waiting[kind].map({ $0.state.start < .now - 60 }) ?? true {
                    try? await Task.sleep(for: .seconds(0.15))
                    guard !Task.isCancelled, let pills = ApplePills(kind) else { return }
                    let state = TourActivity.ContentState(kind, song: song, since: .now)
                    pills.show(state, song: song, waits: true)
                    waiting.updateValue((pills, state), forKey: kind)?.pills.stop()
                }
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
            }
        }
    }

    /// The one that waits, to be shown.
    static func waiting(for kind: TourActivity.Kind) -> (pills: ApplePills, state: TourActivity.ContentState)? {
        guard let one = waiting.removeValue(forKey: kind) else { return nil }
        if !one.pills.helper.isOver { return one }
        one.pills.stop()
        return nil
    }

    /// For good.
    static func stop() {
        preparing?.cancel()
        waiting.values.forEach { $0.pills.stop() }
        waiting = [:]
    }

    /// Nil if there's no helper for it.
    init?(_ kind: TourActivity.Kind, helpers: URL = PillsHelper.program.deletingLastPathComponent()) {
        guard let program = kind.program.map({ helpers.appending(path: $0.lastPathComponent) }), let helper = PillsHelper(kind.rawValue, folder: Film.folder.appending(path: name), program: program)
        else { return nil }
        (self.kind, self.helper) = (kind, helper)
    }

    /// Which moment of it to show, and what of.
    func show(_ state: TourActivity.ContentState, song: NowPlaying?, waits: Bool? = nil) {
        let folder = Film.folder.appending(path: name)
        if heard != state.title {
            (heard, files) = (state.title, files + 1)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Self.levels(song?.picturedSound ?? PicturedSound(), for: max(state.length, 60)).write(to: folder.appending(path: "levels-\(files)"))
        }
        let order = Order(
            title: state.title, length: state.length, start: state.start.timeIntervalSinceReferenceDate, stopped: state.stopped?.timeIntervalSinceReferenceDate,
            levels: folder.appending(path: "levels-\(files)").path, waits: waits)
        helper.tell(order)
    }

    /// What to play from `now` until the next update.
    func film(at now: Date = .now) -> TourActivity.Film? { film(from: Int((now.timeIntervalSinceReferenceDate * Film.rate).rounded(.down)), step: step) }

    /// What it's like after the last order, standing still. It takes the helper about a second from nothing, and no time
    /// if it waited.
    func still() async -> TourActivity.Film? { await helper.says("still", within: .seconds(2.5)) ? film(from: 0, step: 0) : nil }

    /// Every other picture will do for what only creeps.
    private var step: Int { (kind.moves ?? 0) <= 0.5 ? 1 : 2 }

    /// As many each time, whether they move or not: macOS would have any more of them come in over the last.
    private func film(from first: Int, step: Int) -> TourActivity.Film? {
        guard !helper.isOver, Film(name: name, first: first).isThere else { return nil }
        turn += 1
        return Film(name: name, first: first, count: max(Int(((kind.moves ?? 0) * Film.rate).rounded()) / self.step, 1), step: step, turn: turn)
    }

    /// The helper then takes its pictures away, a little later, as it does if Glance is gone.
    func stop() { helper.stop() }

    /// Six bars for each reading, from nothing to 255.
    private static func levels(_ sound: PicturedSound, for time: Double) -> Data {
        let every = TourActivity.Sound.every
        return Data((0..<Int(min(time, 600) / every)).flatMap { sound.levels(at: sound.start + (Double($0) + 0.5) * every).map { UInt8(min(max($0, 0), 1) * 255) } })
    }
}

@available(macOS 27.3, *)
extension TourActivity.Kind {
    /// What films it. What plays needs no film (see `TourSong`).
    var program: URL? {
        switch self {
        case .timer, .stopwatch, .airDrop, .screenRecording, .recognition, .shortcut: PillsHelper.program
        case .call, .voiceMemo: PillsHelper.catalyst
        case .playing: nil
        }
    }
}
