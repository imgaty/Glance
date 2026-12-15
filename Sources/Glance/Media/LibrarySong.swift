//
//  LibrarySong.swift
//  Glance
//
//  Created by Gaty on 15/12/2026.
//

import AppKit
import CryptoKit

/// A song as the user's library in Music has it, downloaded or only in iCloud. What macOS says of the
/// song Music plays is as Apple's catalog has it, whatever the user changed in its info: a composer of
/// the user's own never showed, nor lyrics they wrote (the user, 2026-12-15, macOS 27.3). So the
/// library comes first, and what macOS says only fills in what it leaves empty.
struct LibrarySong: Equatable, Sendable {
    /// Music's persistent ID, which macOS gives for the song it says is playing.
    var id = ""
    var title = ""
    var artist = ""
    var album = ""
    var composer = ""
    var duration = 0.0
    /// The user's own, or those in the song's file; never those in Apple's catalog.
    var lyrics = ""
    var cover: Cover?

    struct Cover: Equatable, @unchecked Sendable {
        /// Told apart by their files.
        let key: String
        let picture: CGImage
        /// See `MotionArtworkStore.thumbnail`.
        let look: [Double]

        /// No larger than the one macOS gives, since a library's can be thousands of pixels wide.
        init?(_ file: Data) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 600,
            ]
            guard let source = CGImageSourceCreateWithData(file as CFData, nil),
                let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { return nil }
            self.picture = picture
            look = MotionArtworkStore.thumbnail(picture)
            key = "library:" + SHA256.hash(data: file).map { String(format: "%02x", $0) }.joined()
        }

        static func == (a: Cover, b: Cover) -> Bool { a.key == b.key }

        /// Whether it's the picture macOS gives, which Music makes smaller from the same one: those
        /// differ by under a hundredth.
        func isSame(as encoded: String) -> Bool {
            guard let data = Data(base64Encoded: encoded), let image = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else { return false }
            return MotionArtworkStore.difference(MotionArtworkStore.thumbnail(image), look) < 0.03
        }
    }

    /// The id as Music writes it, from the signed number macOS gives.
    static func id(from number: Int64) -> String? {
        number == 0 ? nil : String(format: "%016llX", UInt64(bitPattern: number))
    }

    /// Music's answer to what it knows of a track: a record of every property it has.
    init?(_ record: NSAppleEventDescriptor) {
        func text(_ code: OSType) -> String {
            // A song that can't have one answers with a type's name, not with text.
            guard let value = record.forKeyword(code), value.descriptorType != typeType else { return "" }
            return (value.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        id = text(PlayerScripting.trackID)
        title = text(PlayerScripting.trackName)
        guard !title.isEmpty else { return nil }
        artist = text(PlayerScripting.trackArtist)
        album = text(PlayerScripting.trackAlbum)
        composer = text(PlayerScripting.trackComposer)
        lyrics = text(PlayerScripting.trackLyrics)
        duration = record.forKeyword(PlayerScripting.trackDuration)?.doubleValue ?? 0
    }

    init(id: String, title: String, artist: String = "", album: String = "", composer: String = "", duration: Double = 0, lyrics: String = "", cover: Cover? = nil) {
        (self.id, self.title, self.artist, self.album) = (id, title, artist, album)
        (self.composer, self.duration, self.lyrics, self.cover) = (composer, duration, lyrics, cover)
    }
}
