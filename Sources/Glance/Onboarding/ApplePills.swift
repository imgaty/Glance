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

    private let kind: TourActivity.Kind, name = UUID().uuidString, helper = Process(), orders = Pipe(), answers = Pipe()
    private var ready: [CheckedContinuation<Bool, Never>] = [], stills: [CheckedContinuation<Bool, Never>] = []
    private var isReady = false, hasFailed = false, turn = 0, pictured: String?, files = 0

    /// Nil if there's no helper for it.
    init?(_ kind: TourActivity.Kind, folder: URL = Film.folder) {
        let program = Bundle.main.bundleURL.appending(path: "Contents/Helpers/GlancePills")
        guard kind.isApples, FileManager.default.isExecutableFile(atPath: program.path) else { return nil }
        self.kind = kind
        (helper.executableURL, helper.arguments) = (program, [kind.rawValue, folder.appending(path: name).path])
        (helper.standardInput, helper.standardOutput, helper.standardError) = (orders, answers, FileHandle.nullDevice)
        answers.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let said = String(decoding: handle.availableData, as: UTF8.self)
            if said.isEmpty { handle.readabilityHandler = nil }
            Task { @MainActor in self?.hear(said) }
        }
        helper.terminationHandler = { [weak self] _ in Task { @MainActor in self?.fail() } }
        guard (try? helper.run()) != nil else { return nil }
    }

    /// Which moment of it to show, and what of.
    func show(_ state: TourActivity.ContentState, song: NowPlaying?) {
        let folder = Film.folder.appending(path: name)
        if pictured != state.title {
            (pictured, files) = (state.title, files + 1)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let cover = kind == .playing ? song?.artwork : kind == .shortcut ? ShortcutShown(run: .fixture()).shownLook.tile : nil
            try? cover?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "picture-\(files)"))
            try? Self.levels(song?.picturedSound ?? PicturedSound(), for: max(state.length, 60)).write(to: folder.appending(path: "levels-\(files)"))
        }
        let order = Order(
            title: state.title, length: state.length, start: state.start.timeIntervalSinceReferenceDate, stopped: state.stopped?.timeIntervalSinceReferenceDate,
            picture: folder.appending(path: "picture-\(files)").path, levels: folder.appending(path: "levels-\(files)").path)
        guard var line = try? JSONEncoder().encode(order) else { return }
        line.append(0x0a)
        try? orders.fileHandleForWriting.write(contentsOf: line)
    }

    /// Whether there's anything to play. It takes the helper about a second.
    func isThere(within time: Duration = .seconds(2.5)) async -> Bool {
        guard !isReady, !hasFailed else { return isReady }
        return await withCheckedContinuation { waits in
            ready.append(waits)
            Task {
                try? await Task.sleep(for: time)
                answer(&ready, isReady)
            }
        }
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
        guard isReady, !hasFailed else { return nil }
        let isThere = await withCheckedContinuation { waits in
            stills.append(waits)
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                answer(&stills, false)
            }
        }
        return isThere ? film(from: 0, step: 0) : nil
    }

    /// Every other picture will do for what only creeps.
    private var step: Int { (kind.moves ?? 0) < 0.5 ? 1 : 2 }

    /// As many each time, whether they move or not: macOS would have any more of them come in over the last.
    private func film(from first: Int, step: Int) -> TourActivity.Film? {
        guard isReady, !hasFailed, Film(name: name, first: first).isThere else { return nil }
        turn += 1
        return Film(name: name, first: first, count: max(Int(((kind.moves ?? 0) * Film.rate).rounded()) / self.step, 1), step: step, turn: turn)
    }

    /// The helper then takes its pictures away, a little later, as it does if Glance is gone.
    func stop() {
        helper.terminationHandler = nil
        try? orders.fileHandleForWriting.close()
        fail()
    }

    private func hear(_ said: String) {
        for line in said.split(separator: "\n") {
            switch line {
            case "ready":
                isReady = true
                answer(&ready, true)
            case "still": answer(&stills, true)
            default: break
            }
        }
    }

    private func fail() {
        hasFailed = true
        answer(&ready, false)
        answer(&stills, false)
    }

    private func answer(_ waiting: inout [CheckedContinuation<Bool, Never>], _ answer: Bool) {
        let all = waiting
        waiting = []
        all.forEach { $0.resume(returning: answer) }
    }

    /// Six bars for each reading, from nothing to 255.
    private static func levels(_ sound: PicturedSound, for time: Double) -> Data {
        let every = TourActivity.Sound.every
        return Data((0..<Int(min(time, 600) / every)).flatMap { sound.levels(at: sound.start + (Double($0) + 0.5) * every).map { UInt8(min(max($0, 0), 1) * 255) } })
    }
}

@available(macOS 27.3, *)
extension TourActivity.Kind {
    /// Whether `GlancePills` has it.
    var isApples: Bool {
        switch self {
        case .playing, .timer, .stopwatch, .airDrop, .screenRecording, .recognition, .shortcut: true
        case .call, .voiceMemo: false
        }
    }
}
