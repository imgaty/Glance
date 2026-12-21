//
//  PlayerRequest.swift
//  Glance
//
//  Created by Gaty on 21/12/2026.
//

import AppKit
import Carbon

/// What Glance asks of Music and Spotify.
enum PlayerRequest: Equatable {
    /// Shuffle, repeat and favorite, as `PlayerScripting.options(from:app:dj:)` reads them.
    case options
    /// State, title, artist, album, length and position (in whole milliseconds, so no locale's decimal
    /// comma gets in), and for Spotify the artwork's address, with `PlayerScripting.separator` between.
    case status
    case state
    /// Properties of the song playing, a line each.
    case track([OSType])
    case shuffle(Bool)
    case repeatMode(RepeatMode)
    case favorite(Bool)
    case playPause, next, previous, play
    /// To so many seconds into the song.
    case seek(Double)
    /// Spotify plays what's at an address.
    case playTrack(String)
    /// Music shows the song playing in its window, and comes to the front.
    case reveal

    /// Whether the app has it: only Music has favorites, and shows its song; only Spotify plays an address.
    func suits(_ app: String) -> Bool {
        switch self {
        case .favorite, .reveal: app == PlayerScripting.music
        case .playTrack: app == PlayerScripting.spotify
        default: [PlayerScripting.music, PlayerScripting.spotify].contains(app)
        }
    }
}

/// A request as the Apple Events AppleScript sends for it, one for each thing got or set, and what's
/// answered as the text a script would give. Sent directly rather than as a script: the first script an
/// app compiles has macOS load its malware rules into the app to check it by, 13 MB that then stay
/// there (XProtect, macOS 27.3, 2026-12-21), and compiling takes 25 ms besides.
struct PlayerEvents {
    let app: String
    /// Sends an event, and gives what it's answered with, null when that's nothing; nil if the app
    /// couldn't do it, which ends the request, as it ends a script.
    let send: (NSAppleEventDescriptor) -> NSAppleEventDescriptor?

    /// The answer, empty where there's none to give; nil if the app couldn't do it.
    func answer(to request: PlayerRequest) -> String? {
        guard request.suits(app) else { return nil }
        let isMusic = app == PlayerScripting.music
        switch request {
        case .options: return isMusic ? musicOptions() : spotifyOptions()
        case .status: return status()
        case .state: return state()
        case .track(let codes):
            var lines: [String] = []
            for code in codes {
                guard let value = text(code, of: PlayerScripting.playingTrack) else { return nil }
                lines.append(value)
            }
            return lines.joined(separator: "\n")
        case .shuffle(let on): return set(isMusic ? Code.shuffleEnabled : Code.shuffling, to: Self.word(on))
        case .repeatMode(let mode):
            // Spotify's own only goes on and off.
            return isMusic ? set(Code.songRepeat, to: .init(enumCode: Code.repeats[mode]!)) : set(Code.repeating, to: Self.word(mode != .off))
        case .favorite(let on): return favoriteTrack().flatMap { set(Code.favorited, to: Self.word(on), of: $0) }
        case .playPause: return command(Code.playPause)
        case .next: return command(Code.next)
        case .previous: return command(Code.previous)
        case .play: return command(Code.play)
        case .seek(let seconds): return set(PlayerScripting.playerPosition, to: .init(double: seconds))
        case .playTrack(let address): return command(Code.playTrack, .init(string: address))
        case .reveal:
            guard command(Code.reveal, PlayerScripting.playingTrack) != nil else { return nil }
            return command(OSType(kAEActivate), suite: OSType(kAEMiscStandards))
        }
    }

    // MARK: What each asks

    private func musicOptions() -> String? {
        guard let track = favoriteTrack(), let shuffle = flag(Code.shuffleEnabled), let mode = get(Code.songRepeat),
            let favorite = flag(Code.favorited, of: track)
        else { return nil }
        let word = Code.repeats.first { $0.value == mode.enumCodeValue }?.key.rawValue ?? ""
        return "\(shuffle)|\(word)|\(favorite)"
    }

    /// Shuffle and repeat aren't offered while the DJ chooses the music, its own words included
    /// (a spotify:media: address); that's how the DJ is told apart from a playlist.
    private func spotifyOptions() -> String? {
        let address = text(Code.address, of: PlayerScripting.playingTrack) ?? ""
        guard let shuffle = flag(Code.shuffling), let repeats = flag(Code.repeating), let offered = flag(Code.offered) else { return nil }
        return "\(shuffle)|\(repeats)|\(offered)|\(address)"
    }

    private func status() -> String? {
        guard let state = state() else { return nil }
        guard state != "stopped" else { return state }
        guard let track = get(PlayerScripting.currentTrack),
            let title = text(PlayerScripting.trackName, of: track), let artist = text(PlayerScripting.trackArtist, of: track),
            let album = text(PlayerScripting.trackAlbum, of: track), let length = number(PlayerScripting.trackDuration, of: track),
            let position = number(PlayerScripting.playerPosition)
        else { return nil }
        // Music's length is in seconds, Spotify's already in milliseconds.
        let isMusic = app == PlayerScripting.music
        var parts = [state, title, artist, album, String(Int((isMusic ? length * 1000 : length).rounded())), String(Int((position * 1000).rounded()))]
        if !isMusic {
            guard let cover = text(Code.artworkAddress, of: track) else { return nil }
            parts.append(cover)
        }
        return parts.joined(separator: PlayerScripting.separator)
    }

    private func state() -> String? {
        guard let state = get(Code.playerState) else { return nil }
        return switch state.enumCodeValue {
        case Code.stopped: "stopped"
        case Code.paused: "paused"
        case Code.playing: "playing"
        default: "seeking"
        }
    }

    /// The song whose favorite counts. A song streamed from Apple Music and its copy in the library are
    /// separate tracks: the library's is the real favorite, and a change to the streamed one can't take
    /// it away.
    private func favoriteTrack() -> NSAppleEventDescriptor? {
        guard let playing = get(PlayerScripting.currentTrack), let kind = get(OSType(pClass), of: playing) else { return nil }
        guard kind.typeCodeValue == Code.streamedTrack else { return playing }
        guard let title = text(PlayerScripting.trackName, of: playing), let artist = text(PlayerScripting.trackArtist, of: playing),
            let album = text(PlayerScripting.trackAlbum, of: playing),
            let copies = send(Self.libraryCopies(title: title, artist: artist, album: album))
        else { return nil }
        return copies.numberOfItems > 0 ? copies.atIndex(1) : playing
    }

    /// `every track of library playlist 1 whose name is … and artist is … and album is …`, capitals or not.
    static func libraryCopies(title: String, artist: String, album: String) -> NSAppleEventDescriptor {
        func record(_ type: OSType, _ fields: [(Int, NSAppleEventDescriptor)]) -> NSAppleEventDescriptor {
            let record = NSAppleEventDescriptor.record()
            for (key, value) in fields { record.setDescriptor(value, forKeyword: AEKeyword(key)) }
            return record.coerce(toDescriptorType: type) ?? record
        }
        func both(_ first: NSAppleEventDescriptor, _ second: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
            let terms = NSAppleEventDescriptor.list()
            terms.insert(first, at: 1)
            terms.insert(second, at: 2)
            return record(DescType(typeLogicalDescriptor), [(keyAELogicalOperator, .init(enumCode: OSType(kAEAND))), (keyAELogicalTerms, terms)])
        }
        func whose(_ property: OSType, _ value: String) -> NSAppleEventDescriptor {
            let examined = NSAppleEventDescriptor(descriptorType: DescType(typeObjectBeingExamined), data: nil) ?? .null()
            let object = PlayerScripting.specifier(DescType(typeProperty), DescType(formPropertyID), .init(typeCode: property), of: examined)
            return record(
                DescType(typeCompDescriptor),
                [(keyAECompOperator, .init(enumCode: OSType(kAEEquals))), (keyAEObject1, object), (keyAEObject2, .init(string: value))])
        }
        let test = both(both(whose(PlayerScripting.trackName, title), whose(PlayerScripting.trackArtist, artist)), whose(PlayerScripting.trackAlbum, album))
        let library = PlayerScripting.specifier(Code.libraryPlaylist, DescType(formAbsolutePosition), .init(int32: 1), of: .null())
        let event = PlayerScripting.empty(AEEventClass(kAECoreSuite), AEEventID(kAEGetData), for: PlayerScripting.music)
        event.setParam(PlayerScripting.specifier(Code.track, DescType(formTest), test, of: library), forKeyword: AEKeyword(keyDirectObject))
        // Without these, which AppleScript sends too, capitals would have to match.
        let ignored = NSAppleEventDescriptor.list()
        ignored.insert(.init(enumCode: OSType(kAECase)), at: 1)
        event.setAttribute(ignored, forKeyword: AEKeyword(enumConsiderations))
        return event
    }

    // MARK: One event at a time

    private func get(_ code: OSType, of object: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor? {
        send(PlayerScripting.event(kAEGetData, code, of: object, for: app))
    }

    private func set(_ code: OSType, to value: NSAppleEventDescriptor, of object: NSAppleEventDescriptor = .null()) -> String? {
        let event = PlayerScripting.event(kAESetData, code, of: object, for: app)
        event.setParam(value, forKeyword: AEKeyword(keyAEData))
        return send(event).map { _ in "" }
    }

    /// One of the app's own commands, which both name alike but file apart, or one every app has.
    private func command(_ id: OSType, _ object: NSAppleEventDescriptor? = nil, suite: OSType? = nil) -> String? {
        let event = PlayerScripting.empty(suite ?? (app == PlayerScripting.music ? Code.musicSuite : Code.spotifySuite), id, for: app)
        if let object { event.setParam(object, forKeyword: AEKeyword(keyDirectObject)) }
        event.setAttribute(.null(), forKeyword: AEKeyword(keySubjectAttr))
        return send(event).map { _ in "" }
    }

    /// Yes or no as AppleScript says it, a type of its own for each with nothing in it.
    private static func word(_ on: Bool) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(descriptorType: DescType(on ? typeTrue : typeFalse), data: nil) ?? .init(boolean: on)
    }

    private func flag(_ code: OSType, of object: NSAppleEventDescriptor = .null()) -> Bool? { get(code, of: object)?.booleanValue }

    /// A property that a song can't have is answered with a type's name, not with text or a number.
    private func text(_ code: OSType, of object: NSAppleEventDescriptor = .null()) -> String? {
        guard let value = get(code, of: object), value.descriptorType != DescType(typeType) else { return nil }
        return value.stringValue
    }

    private func number(_ code: OSType, of object: NSAppleEventDescriptor = .null()) -> Double? {
        guard let value = get(code, of: object), value.descriptorType != DescType(typeType) else { return nil }
        return value.coerce(toDescriptorType: DescType(typeIEEE64BitFloatingPoint))?.doubleValue
    }

    /// The names of what's asked, in both apps' scripting dictionaries.
    enum Code {
        static let musicSuite: OSType = 0x686F_6F6B  // 'hook'
        static let spotifySuite: OSType = 0x7370_6679  // 'spfy'
        static let playPause: OSType = 0x506C_5073  // 'PlPs'
        static let next: OSType = 0x4E65_7874  // 'Next'
        static let previous: OSType = 0x5072_6576  // 'Prev'
        static let play: OSType = 0x506C_6179  // 'Play'
        static let playTrack: OSType = 0x5043_7478  // 'PCtx'
        static let reveal: OSType = 0x5265_766C  // 'Revl'

        static let playerState: OSType = 0x7050_6C53  // 'pPlS'
        static let stopped: OSType = 0x6B50_5353  // 'kPSS'
        static let paused: OSType = 0x6B50_5370  // 'kPSp'
        static let playing: OSType = 0x6B50_5350  // 'kPSP'

        /// Music's.
        static let shuffleEnabled: OSType = 0x7053_6845  // 'pShE'
        static let songRepeat: OSType = 0x7052_7074  // 'pRpt'
        static let repeats: [RepeatMode: OSType] = [.off: 0x6B52_704F, .one: 0x6B52_7031, .all: 0x6B41_6C6C]  // 'kRpO', 'kRp1', 'kAll'
        static let favorited: OSType = 0x704C_6F76  // 'pLov'
        static let track: OSType = 0x6354_726B  // 'cTrk'
        /// `URL track`, one streamed from Apple Music.
        static let streamedTrack: OSType = 0x6355_5254  // 'cURT'
        static let libraryPlaylist: OSType = 0x634C_6950  // 'cLiP'

        /// Spotify's.
        static let shuffling: OSType = 0x7053_6875  // 'pShu'
        static let repeating: OSType = 0x7052_6570  // 'pRep'
        /// `shuffling enabled`, and `repeating enabled` too: Spotify files both under one.
        static let offered: OSType = 0x7052_6545  // 'pReE'
        static let id: OSType = 0x4944_2020  // 'ID  '
        static let address: OSType = 0x7370_7572  // 'spur'
        static let artworkAddress: OSType = 0x6155_726C  // 'aUrl'
    }
}
