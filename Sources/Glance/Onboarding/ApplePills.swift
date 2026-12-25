//
//  ApplePills.swift
//  Glance
//
//  Created by Gaty on 25/12/2026.
//

import AppKit

/// What's in macOS's own pills, for the welcome tour's: a helper runs the code Apple draws them with (see `GlancePills`)
/// and films it, a little ahead of time, for GlanceLive to play. As that's this Mac's own copy of the code, they look as
/// macOS's do after every update of macOS. If it's ever not to be had, Glance draws them itself (`TourLiveStart`).
@available(macOS 27.3, *)
@MainActor
final class ApplePills {
    private typealias Film = TourActivity.Film

    private struct Order: Encodable {
        var title: String, length: Double, start: Double, stopped: Double?, picture: String?, levels: String?
    }

    private let kind: TourActivity.Kind, name = UUID().uuidString, helper: PillsHelper
    private var turn = 0, pictured: String?, files = 0

    /// Nil if there's no helper for it.
    init?(_ kind: TourActivity.Kind) {
        guard let program = kind.program, let helper = PillsHelper(kind.rawValue, folder: Film.folder.appending(path: name), program: program) else { return nil }
        (self.kind, self.helper) = (kind, helper)
    }

    /// Which moment of it to show, and what of.
    func show(_ state: TourActivity.ContentState, song: NowPlaying?) {
        let folder = Film.folder.appending(path: name)
        if pictured != state.title {
            (pictured, files) = (state.title, files + 1)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let icon = kind == .shortcut ? ShortcutShown(run: .fixture()).shownLook.tile : nil
            try? icon?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "picture-\(files)"))
            try? Self.levels(song?.picturedSound ?? PicturedSound(), for: max(state.length, 60)).write(to: folder.appending(path: "levels-\(files)"))
        }
        let order = Order(
            title: state.title, length: state.length, start: state.start.timeIntervalSinceReferenceDate, stopped: state.stopped?.timeIntervalSinceReferenceDate,
            picture: folder.appending(path: "picture-\(files)").path, levels: folder.appending(path: "levels-\(files)").path)
        helper.tell(order)
    }

    /// Whether there's anything to play. It takes the helper about a second.
    func isThere() async -> Bool {
        if helper.isReady { return !helper.isOver }
        return await helper.says("ready", within: .seconds(2.5))
    }

    /// What to play from `now` until the next update.
    func film(at now: Date = .now) -> TourActivity.Film? { film(from: Int((now.timeIntervalSinceReferenceDate * Film.rate).rounded(.down)), step: step) }

    /// The first there is of it, standing still.
    func first(at now: Date = .now) -> TourActivity.Film? {
        let due = Int((now.timeIntervalSinceReferenceDate * Film.rate).rounded(.down))
        // It's filmed ahead of time, so what's due now may never have been.
        return (0..<Int(Film.rate * 2)).lazy.map { due + $0 }.first { Film(name: name, first: $0).isThere }.flatMap { film(from: $0, step: 0) }
    }

    /// What it's like after the last order, standing still.
    func still() async -> TourActivity.Film? {
        guard helper.isReady else { return nil }
        return await helper.says("still", within: .seconds(1.5)) ? film(from: 0, step: 0) : nil
    }

    /// Every other picture will do for what only creeps.
    private var step: Int { (kind.moves ?? 0) <= 0.5 ? 1 : 2 }

    /// As many each time, whether they move or not: macOS would have any more of them come in over the last.
    private func film(from first: Int, step: Int) -> TourActivity.Film? {
        guard helper.isReady, !helper.isOver, Film(name: name, first: first).isThere else { return nil }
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
