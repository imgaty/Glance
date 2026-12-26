//
//  Song.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import MediaPlayer

/// A made-up song, told to macOS as any player tells it what plays: what then shows in the menu bar is macOS's own pill, and
/// what opens from it macOS's own player. It makes no sound. What it's asked for there it says, a word at a time.
@MainActor final class Song: Show {
    private var cover: (file: String, picture: MPMediaItemArtwork)?

    init() {
        // On the cover macOS puts the icon of the app it's from, which this isn't: Glance's then, as a browser's for the
        // program that plays its videos.
        let remote = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)
        if let here = dlsym(remote, "MRMediaRemoteGetLocalOrigin"), let set = dlsym(remote, "MRMediaRemoteSetParentApplication") {
            let mac = unsafeBitCast(here, to: (@convention(c) () -> Unmanaged<AnyObject>?).self)()
            unsafeBitCast(set, to: (@convention(c) (AnyObject?, CFString) -> Void).self)(mac?.takeUnretainedValue(), "dev.vibe.Glance" as CFString)
        }
        let asks = MPRemoteCommandCenter.shared()
        for (ask, word) in [
            (asks.playCommand, "play"), (asks.pauseCommand, "pause"), (asks.togglePlayPauseCommand, "toggle"), (asks.nextTrackCommand, "next"),
            (asks.previousTrackCommand, "previous"),
        ] {
            ask.addTarget { _ in
                print(word)
                return .success
            }
        }
        asks.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            print("seek \(event.positionTime)")
            return .success
        }
    }

    func take(_ line: Data) throws {
        let order = try Order(line)
        let isPlaying = order.stopped == nil
        // The same one as long as it's the same cover, or macOS fetches it again.
        if let file = order.picture, file != cover?.file, let picture = NSImage(contentsOfFile: file) {
            cover = (file, MPMediaItemArtwork(boundsSize: picture.size) { _ in picture })
        }
        var song: [String: Any] = [
            MPMediaItemPropertyTitle: order.title, MPMediaItemPropertyPlaybackDuration: order.length, MPNowPlayingInfoPropertyElapsedPlaybackTime: order.gone,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0, MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        song[MPMediaItemPropertyArtist] = order.artist
        song[MPMediaItemPropertyAlbumTitle] = order.album
        song[MPMediaItemPropertyArtwork] = cover?.picture
        MPNowPlayingInfoCenter.default().nowPlayingInfo = song
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        print("ready")
    }

    /// macOS's own pill has gone by then, and until this quits, macOS goes on taking it for what plays, even stopped, and
    /// the play key with it.
    func end() -> UInt32 { 0 }
}
