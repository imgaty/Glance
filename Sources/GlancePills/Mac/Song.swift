//
//  Song.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import AVFoundation
import AppKit
import CoreAudio
import MediaPlayer

/// A made-up song, told to macOS as any player tells it what plays: what then shows in the menu bar is macOS's own pill, and
/// what opens from it macOS's own player. Nothing of it is heard (see `Unheard`). What it's asked for there it says, a word at
/// a time.
@MainActor final class Song: Show {
    private var cover: (file: String, picture: MPMediaItemArtwork)?
    private let sound = Unheard()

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
        sound.play(order)
        print("ready")
    }

    /// macOS's own pill has gone by then, and until this quits, macOS goes on taking it for what plays, even stopped, and
    /// the play key with it.
    func end() -> UInt32 { 0 }
}

/// The song's sound, for macOS's own pill, whose bars go by what the program that plays is heard to play. It's kept from every
/// speaker, as macOS keeps that of a program muted by one that listens to it, and as there, what listens still hears it. Not a
/// note plays unless macOS says it's so.
@MainActor private final class Unheard {
    private var player: AVAudioPlayer?, file: String?

    init() {
        // The program all of the Mac's sound goes through began anew, and no longer knows that this one is muted.
        var restarted = Self.address(kAudioHardwarePropertyServiceRestarted)
        AudioObjectAddPropertyListenerBlock(Self.system, &restarted, .main) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.player?.stop()
                self?.player = nil
            }
        }
    }

    /// From where the song is, again and again, as there's only half a minute of it.
    func play(_ order: Order) {
        if order.sound != file {
            player?.stop()
            file = order.sound
            player = file.flatMap { try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: $0)) }
            // The Mac's own, or AirPods would leave the iPhone they're on for it.
            player?.currentDevice = "BuiltInSpeakerDevice"
            player?.numberOfLoops = -1
        }
        guard let player else { return }
        guard order.stopped == nil, Self.isMuted() else { return player.pause() }
        player.currentTime = order.gone.truncatingRemainder(dividingBy: player.duration)
        player.play()
    }

    /// Has macOS mute this program, which it may ask of itself, and whether it has.
    private static func isMuted() -> Bool {
        var find = address(kAudioHardwarePropertyTranslatePIDToProcessObject), id = getpid(), program = AudioObjectID(kAudioObjectUnknown)
        // "pomt", as CoreAudio has it for what a program puts out.
        var mute = address(0x706F_6D74), on: UInt32 = 1, isOn: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(system, &find, UInt32(MemoryLayout<pid_t>.size), &id, &size, &program) == noErr,
            AudioObjectSetPropertyData(program, &mute, 0, nil, size, &on) == noErr, AudioObjectGetPropertyData(program, &mute, 0, nil, &size, &isOn) == noErr
        else { return false }
        return isOn == 1
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
