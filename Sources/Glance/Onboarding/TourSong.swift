//
//  TourSong.swift
//  Glance
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import Combine

/// The welcome tour's song, as macOS has it in the menu bar: macOS is told it plays, the way any player tells it, and shows
/// its own pill for it, and its own player once that's opened. Nothing of either is Glance's, so a later macOS shows them as
/// it then does (the user, 2026-12-25: "i dont want you to recreate them"). A program of its own tells it (see
/// `GlancePills`), as macOS takes whatever last played for what plays until that has quit. Nothing sounds, and what the Mac
/// really plays goes on.
@MainActor
final class TourSong {
    /// What macOS calls that program, and the app it says it plays for: Glance, whose icon macOS then puts on the cover.
    nonisolated static let players: Set<String> = ["dev.vibe.Glance.Pills", MenuBarLiveActivities.glance]

    /// What there is to say of a song (see `GlancePills`).
    struct Order: Codable {
        var title: String, artist: String, album: String, length: Double
        /// When it would have begun, to be where it is, and since when it's paused, in seconds of `Date`'s own.
        var start: Double, stopped: Double?
        var picture: String?

        /// Whether macOS, told `last`, has any of it wrong by `now`.
        func isNews(after last: Order?, now: Double) -> Bool {
            guard let last else { return true }
            let place = (stopped ?? now) - start, lastPlace = (last.stopped ?? now) - last.start
            return (title, artist, album, length) != (last.title, last.artist, last.album, last.length) || picture != last.picture
                || (stopped == nil) != (last.stopped == nil) || abs(place - lastPlace) > 0.5
        }
    }

    private let song: NowPlaying, helper: PillsHelper, folder: URL
    private var told: Order?, cover: NSImage?, covers = 0
    private var changes: AnyCancellable?

    /// Nil if there's no telling macOS.
    init?(_ song: NowPlaying, program: URL = PillsHelper.program) {
        folder = FileManager.default.temporaryDirectory.appending(path: "Glance-song-\(UUID().uuidString)", directoryHint: .isDirectory)
        guard let helper = PillsHelper("song", folder: folder, program: program) else { return nil }
        (self.song, self.helper) = (song, helper)
        helper.heard = { [weak self] in self?.press($0) }
        tell()
        // Said before it changes.
        changes = song.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.tell() } }
    }

    /// Whether macOS has taken it for what plays.
    func isThere() async -> Bool {
        if helper.isReady { return !helper.isOver }
        return await helper.says("ready", within: .seconds(2.5))
    }

    /// Not before `time` is over: macOS folds its pill first, which would else show the user's own song as it goes.
    func leave(after time: Duration = .zero) {
        changes = nil
        Task {
            try? await Task.sleep(for: time)
            helper.stop()
        }
    }

    private func tell(now: Date = .now) {
        if song.artwork !== cover {
            (cover, covers) = (song.artwork, covers + 1)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? cover?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])?.write(to: picture)
        }
        let start = now - song.position(at: now)
        let order = Order(
            title: song.title, artist: song.artist, album: song.album, length: song.duration, start: start.timeIntervalSinceReferenceDate,
            stopped: song.isPlaying ? nil : now.timeIntervalSinceReferenceDate, picture: cover == nil ? nil : picture.path)
        guard order.isNews(after: told, now: now.timeIntervalSinceReferenceDate) else { return }
        told = order
        helper.tell(order)
    }

    private var picture: URL { folder.appending(path: "cover-\(covers)") }

    /// What macOS's player, or a key for it, asks of what plays. The song does so, and macOS is told how it then is.
    private func press(_ said: String) {
        let words = said.split(separator: " ")
        switch words.first {
        case "play" where !song.isPlaying, "pause" where song.isPlaying, "toggle": song.togglePlayPause()
        case "next": song.next()
        case "previous": song.previous()
        case "seek": if let time = words.last.flatMap({ Double($0) }) { song.seek(to: time) }
        default: break
        }
    }
}
