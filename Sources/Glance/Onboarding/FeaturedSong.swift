//
//  FeaturedSong.swift
//  Glance
//
//  Created by Gaty on 10/10/2026.
//

import AppKit

/// A real song the pictures of the notch play. Only its name, its album's number in Apple's catalog
/// and its length are kept here: the cover and half a minute of its sound, for the waveform, come
/// from Apple when a picture first plays it, and the words as for any song the Mac plays, those
/// Music keeps, sung word by word, first (see `LyricsStore.loadPictured`).
struct FeaturedSong {
    let title: String
    let artist: String
    let album: String
    /// The album in Apple's catalog, asked for directly: Apple's search ranks covers and karaoke
    /// versions above some songs.
    let albumID: Int
    /// Its length, as Apple has it, until Apple has answered.
    let length: Double
    /// Apple has a moving cover for its album.
    var hasMovingCover = false
    /// Its album's songs in order, and how long each is: Settings' picture of changing songs goes to
    /// the ones either side of it, with the album's cover, so it needs nothing from the internet.
    var albumSongs: [AlbumSong] = []

    /// A song on the album, and how long it is.
    struct AlbumSong: Equatable {
        let title: String
        let length: Double
    }

    /// The song the tour plays.
    static let tour = FeaturedSong(
        title: "Paranoid", artist: "Black Sabbath", album: "Paranoid", albumID: 785232473, length: 168,
        albumSongs: [
            AlbumSong(title: "War Pigs", length: 477), AlbumSong(title: "Paranoid", length: 168),
            AlbumSong(title: "Planet Caravan", length: 272), AlbumSong(title: "Iron Man", length: 356),
            AlbumSong(title: "Electric Funeral", length: 293), AlbumSong(title: "Hand of Doom", length: 428),
            AlbumSong(title: "Rat Salad", length: 150), AlbumSong(title: "Fairies Wear Boots", length: 375),
        ])

    /// The songs the pictures go round, each played through, from its start to its end (the user,
    /// 2026-12-20), then the next, so their buttons have songs to play, pause and skip too.
    static let playlist = [tour, blindingLights, dreams]
    static let dreams = FeaturedSong(title: "Dreams", artist: "Fleetwood Mac", album: "Rumours", albumID: 594061854, length: 257.8, hasMovingCover: true)
    static let blindingLights = FeaturedSong(
        title: "Blinding Lights", artist: "The Weeknd", album: "After Hours", albumID: 1499378108, length: 200.05, hasMovingCover: true)

    /// Where its cover, its length, its sound's readings and its words are kept once they've come from
    /// Apple.
    static let kept = URL.cachesDirectory.appending(path: "dev.vibe.Glance/Featured Songs")

    /// Its cover as it was kept the last time it came from Apple, for when it can't be had now.
    var keptCover: NSImage? { (try? Data(contentsOf: Self.kept.appending(path: "\(albumID).jpg"))).flatMap(NSImage.init(data:)) }

    /// Its cover, large, and its length, from Apple's catalog; nil if it can't be found or reached.
    /// The song is picked from its album's tracks, or, should the album have moved, searched for.
    func lookUp() async -> (artwork: NSImage, duration: Double)? {
        // Kept from the last time, so the tour opening again (as it does with each new build) asks
        // Apple for nothing.
        let folder = Self.kept
        let coverFile = folder.appending(path: "\(albumID).jpg"), lengthFile = folder.appending(path: "\(albumID).txt")
        if let image = (try? Data(contentsOf: coverFile)).flatMap(NSImage.init(data:)),
            let duration = (try? String(contentsOf: lengthFile, encoding: .utf8)).flatMap(Double.init)
        {
            return (image, duration)
        }
        guard let found = await fetchFromApple() else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? found.cover.write(to: coverFile)
        try? String(found.duration).write(to: lengthFile, atomically: true, encoding: .utf8)
        return (found.image, found.duration)
    }

    /// What it sounds like, kept from the last time, or worked out from the half minute of it in
    /// Apple's catalog, which goes once it's been read. Nil if it can't be reached.
    func sound() async -> SongSound? {
        let file = Self.kept.appending(path: "\(albumID).sound")
        if let kept = (try? Data(contentsOf: file)).flatMap({ try? PropertyListDecoder().decode(SongSound.self, from: $0) }) { return kept }
        guard let clip = await clip() else { return nil }
        let heard = FileManager.default.temporaryDirectory.appending(path: "Glance-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: heard) }
        guard (try? clip.write(to: heard)) != nil, let sound = await SongSound.heard(in: heard) else { return nil }
        try? FileManager.default.createDirectory(at: Self.kept, withIntermediateDirectories: true)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try? encoder.encode(sound).write(to: file)
        return sound
    }

    /// The half minute of it in Apple's catalog, or nil if it can't be reached.
    func clip() async -> Data? {
        guard let address = await fromApple()?.previewUrl.flatMap(URL.init(string:)) else { return nil }
        return await Self.fetch(address)
    }

    /// The song as Apple's catalog has it, from its album, or, should the album have moved, searched
    /// for.
    private func fromApple() async -> Item? {
        if let song = await Self.items(["id": String(albumID), "entity": "song"], endpoint: "lookup")?.first(where: isThisSong) { return song }
        return await Self.items(["term": artist + " " + title, "entity": "song", "limit": "50"])?.first(where: isThisSong)
    }

    private func fetchFromApple() async -> (image: NSImage, cover: Data, duration: Double)? {
        guard let song = await fromApple(), let duration = song.trackTimeMillis, let small = song.artworkUrl100,
            let address = URL(string: small.replacingOccurrences(of: "100x100bb", with: "600x600bb")),
            let cover = await Self.fetch(address), let image = NSImage(data: cover)
        else { return nil }
        return (image, cover, duration / 1000)
    }

    private struct Item: Decodable {
        let trackName: String?
        let artistName: String?
        let collectionName: String?
        let artworkUrl100: String?
        let trackTimeMillis: Double?
        let previewUrl: String?
    }

    /// The song itself, from its album rather than a single or a compilation.
    private func isThisSong(_ item: Item) -> Bool {
        LyricsMatch.core(item.trackName ?? "") == LyricsMatch.core(title)
            && !LyricsMatch.artists(item.artistName ?? "").isDisjoint(with: LyricsMatch.artists(artist))
            && LyricsMatch.normalized(item.collectionName ?? "") == LyricsMatch.normalized(album)
    }

    private static func items(_ query: [String: String], endpoint: String = "search") async -> [Item]? {
        struct Reply: Decodable { let results: [Item] }
        var components = URLComponents(string: "https://itunes.apple.com/" + endpoint)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url, let data = await fetch(url) else { return nil }
        return try? JSONDecoder().decode(Reply.self, from: data).results
    }

    private static func fetch(_ url: URL) async -> Data? {
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 8)),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }
}
