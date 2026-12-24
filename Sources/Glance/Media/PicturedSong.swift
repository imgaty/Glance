//
//  PicturedSong.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import AppKit

/// A song Settings' picture of the notch can go to, as swiping goes to the next one: from the queue of
/// the app playing, or from the tour's album.
struct PicturedSong {
    let title: String
    let artist: String
    let album: String
    let duration: Double
    var explicit = false
    var artwork: NSImage?

    /// The songs up next in a queue, as the helper reports it, if it's the queue of the song that's
    /// playing, `title`. One with the same cover as that song, as the next on its album, has the very
    /// one shown, `cover`, so it doesn't turn over for itself.
    static func upNext(in queue: [[String: Any]], after title: String, cover: NSImage?) -> [PicturedSong] {
        func place(_ song: [String: Any]) -> Int { (song["place"] as? NSNumber)?.intValue ?? -1 }
        guard let playing = queue.first(where: { place($0) == 0 }), playing["title"] as? String == title else { return [] }
        var covers: [String: NSImage] = [:]
        if let encoded = playing["artwork"] as? String { covers[encoded] = cover }
        return queue.filter { place($0) > 0 }.sorted { place($0) < place($1) }.compactMap { song in
            guard let title = song["title"] as? String, !title.isEmpty else { return nil }
            let encoded = song["artwork"] as? String ?? ""
            if covers[encoded] == nil { covers[encoded] = Data(base64Encoded: encoded).flatMap(NSImage.init(data:)) }
            return PicturedSong(
                title: title, artist: song["artist"] as? String ?? "", album: song["album"] as? String ?? "",
                duration: (song["duration"] as? NSNumber)?.doubleValue ?? 0, artwork: covers[encoded])
        }
    }
}

/// The song Settings' gestures are made on: a copy of the one playing, with the songs either side of
/// it in its queue, so that changing songs goes through what's really up next while what the Mac plays
/// stays as it is. The tour's album stands in for a queue that can't be had: with nothing playing, or
/// from an app that keeps its queue to itself, as Spotify does.
@MainActor
final class GestureSong {
    let song = NowPlaying(followsPlayers: false)
    /// What plays, or with nothing playing, the pictures' own song.
    weak var source: NowPlaying?
    private(set) var songs: [PicturedSong] = []
    /// Which of them the picture shows, and which one really plays.
    private(set) var shown = 0
    private var playing = 0
    private var onward = true
    private var asked: Task<Void, Never>?

    /// From the song playing, as it is now.
    func start() {
        guard let source else { return }
        song.copy(from: source)
        take(Self.around(song, isPicture: source.isDemo))
        asked?.cancel()
        guard !source.isDemo else { return }
        asked = Task { [weak self] in
            let queue = await source.queue()
            guard let self, !Task.isCancelled, shown == playing, queue.songs.count > 1, queue.songs[queue.playing].title == song.title else { return }
            take(queue)
        }
    }

    func take(_ queue: (songs: [PicturedSong], playing: Int)) {
        (songs, shown, playing, onward) = (queue.songs, queue.playing, queue.playing, true)
    }

    /// Another song came on, or this one's cover came.
    func follow() {
        guard let source else { return }
        guard song.title == source.title || songs.indices.contains(playing) && songs[playing].title == source.title else { return start() }
        if shown == playing { song.copy(from: source) }
        if songs.indices.contains(playing) { songs[playing].artwork = source.artwork }
    }

    /// Which way the next swipe goes: on to the last song there is, then back to the first, and so on.
    var goesOnward: Bool {
        if shown + 1 >= songs.count { return false }
        return shown == 0 || onward
    }

    func change(onward: Bool) {
        let next = shown + (onward ? 1 : -1)
        guard songs.indices.contains(next) else { return }
        self.onward = onward
        shown = next
        song.playPictured(songs[next], back: !onward)
    }

    /// The songs round the one playing: the rest of the pictures' own, while one of those plays and
    /// their covers have come; otherwise the tour's album, its own neighbors for a song of it, and for
    /// any other, two of its songs after it.
    static func around(_ song: NowPlaying, isPicture: Bool, covers: [NSImage?] = FeaturedSong.playlist.map(\.keptCover)) -> (songs: [PicturedSong], playing: Int) {
        let tour = FeaturedSong.tour
        let playing = PicturedSong(
            title: song.title, artist: song.artist, album: song.album, duration: song.duration, explicit: song.explicit, artwork: song.artwork)
        if isPicture, let place = FeaturedSong.playlist.firstIndex(where: { $0.title == song.title }), !covers.contains(where: { $0 == nil }) {
            var songs = zip(FeaturedSong.playlist, covers).map { PicturedSong(title: $0.title, artist: $0.artist, album: $0.album, duration: $0.length, artwork: $1) }
            songs[place] = playing
            return (songs, place)
        }
        let place = isPicture ? tour.albumSongs.firstIndex { $0.title == song.title } : nil
        let cover = place == nil ? tour.keptCover ?? NowPlaying.fallback.artwork : song.artwork
        func pictured(_ other: FeaturedSong.AlbumSong) -> PicturedSong {
            PicturedSong(title: other.title, artist: tour.artist, album: tour.album, duration: other.length, artwork: cover)
        }
        guard let place else { return ([playing] + tour.albumSongs[1...2].map(pictured), 0) }
        let before = tour.albumSongs[..<place].suffix(1).map(pictured), after = tour.albumSongs[(place + 1)...].prefix(1).map(pictured)
        return (before + [playing] + after, before.count)
    }
}
