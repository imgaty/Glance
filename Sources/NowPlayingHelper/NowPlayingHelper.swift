//
//  NowPlayingHelper.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

// Runs inside /usr/bin/perl, not the app. Since macOS 15.4, MediaRemote (the system's Now Playing
// service, behind Control Center's media controls) only answers Apple-signed processes. perl is
// one, and it can load this library. The app starts perl, reads what's playing as JSON lines from
// its output, and writes playback commands to its input.

import Foundation
import IOKit.hidsystem

private typealias InfoCallback = @convention(block) (NSDictionary?) -> Void
private typealias GetInfo = @convention(c) (DispatchQueue, @escaping InfoCallback) -> Void
private typealias PlayingCallback = @convention(block) (Bool) -> Void
private typealias GetPlaying = @convention(c) (DispatchQueue, @escaping PlayingCallback) -> Void
private typealias ClientCallback = @convention(block) (AnyObject?) -> Void
private typealias GetClient = @convention(c) (DispatchQueue, @escaping ClientCallback) -> Void
private typealias PIDCallback = @convention(block) (Int32) -> Void
private typealias GetPID = @convention(c) (DispatchQueue, @escaping PIDCallback) -> Void
private typealias ClientString = @convention(c) (AnyObject) -> NSString?
private typealias Register = @convention(c) (DispatchQueue) -> Void
private typealias SendCommand = @convention(c) (Int32, NSDictionary?) -> Bool
private typealias SetElapsed = @convention(c) (Double) -> Void
private typealias CommandsCallback = @convention(block) (NSArray?) -> Void
private typealias CopyCommands = @convention(c) (DispatchQueue, @escaping CommandsCallback) -> Void
private typealias CommandOf = @convention(c) (AnyObject) -> Int32
private typealias EnabledOf = @convention(c) (AnyObject) -> Bool
private typealias ValueOf = @convention(c) (AnyObject, NSString) -> AnyObject?
private typealias CreateQueueRequest = @convention(c) (CFIndex, CFIndex) -> Unmanaged<AnyObject>?
private typealias SetIncluded = @convention(c) (AnyObject, Bool) -> Void
private typealias SetArtworkSize = @convention(c) (AnyObject, Double, Double) -> Void
private typealias QueueCallback = @convention(block) (AnyObject?, AnyObject?) -> Void
/// The request, the player and the origin, both as they are when left out, and who to tell.
private typealias RequestQueue = @convention(c) (AnyObject, AnyObject?, AnyObject?, DispatchQueue, @escaping QueueCallback) -> Void
/// One player's, by its path.
private typealias RequestQueueOf = @convention(c) (AnyObject, AnyObject, DispatchQueue, @escaping QueueCallback) -> Void
private typealias QueueRange = @convention(c) (AnyObject) -> CFRange
private typealias CopyItems = @convention(c) (AnyObject) -> Unmanaged<NSArray>?
private typealias ItemString = @convention(c) (AnyObject) -> Unmanaged<NSString>?
private typealias ItemData = @convention(c) (AnyObject) -> Unmanaged<NSData>?
private typealias ItemNumber = @convention(c) (AnyObject) -> Double
private typealias ItemID = @convention(c) (AnyObject) -> Int64

private let mediaRemote = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)

private func load<T>(_ name: String, _: T.Type) -> T? {
    guard let mediaRemote, let symbol = dlsym(mediaRemote, name) else { return nil }
    return unsafeBitCast(symbol, to: T.self)
}

/// perl installs this as a subroutine and calls it. It never returns: it reports every change
/// until the app closes its input.
@_cdecl("notch_now_playing_run")
public func notchNowPlayingRun(_ perl: UnsafeMutableRawPointer?, _ cv: UnsafeMutableRawPointer?) {
    guard let register = load("MRMediaRemoteRegisterForNowPlayingNotifications", Register.self),
        let getInfo = load("MRMediaRemoteGetNowPlayingInfo", GetInfo.self),
        let getPlaying = load("MRMediaRemoteGetNowPlayingApplicationIsPlaying", GetPlaying.self),
        let send = load("MRMediaRemoteSendCommand", SendCommand.self),
        let setElapsed = load("MRMediaRemoteSetElapsedTime", SetElapsed.self)
    else {
        FileHandle.standardError.write(Data("MediaRemote is unavailable\n".utf8))
        exit(1)
    }
    let getClient = load("MRMediaRemoteGetNowPlayingClient", GetClient.self)
    let bundleOf = load("MRNowPlayingClientGetBundleIdentifier", ClientString.self)
    // Browsers play through a helper (com.apple.WebKit.GPU); the parent is the real app.
    let parentOf = load("MRNowPlayingClientGetParentAppBundleIdentifier", ClientString.self)
    // The process actually making the sound, which the app taps to move the waveform.
    let getPID = load("MRMediaRemoteGetNowPlayingApplicationPID", GetPID.self)
    // What the playing app lets other apps do, which picks the player's skip buttons as macOS's own
    // Now Playing activity picks its own.
    let copyCommands = load("MRMediaRemoteCopySupportedCommands", CopyCommands.self)
    let commandOf = load("MRMediaRemoteCommandInfoGetCommand", CommandOf.self)
    let enabledOf = load("MRMediaRemoteCommandInfoGetEnabled", EnabledOf.self)
    let valueOf = load("MRMediaRemoteCommandInfoCopyValueForKey", ValueOf.self)
    let intervalsKey = mediaRemote.flatMap { dlsym($0, "kMRMediaRemoteCommandInfoPreferredIntervalsKey") }
        .map { $0.assumingMemoryBound(to: NSString.self).pointee }

    /// Next and previous, holding to fast forward and rewind, and skipping by seconds, each when the
    /// app turns it on, with the first of the skip lengths it would rather have, or ten seconds when it
    /// gives none, as macOS's own media service (mediaremoted) does. Safari gives none for its videos.
    func controls(_ commands: NSArray?) -> [String: Any]? {
        guard let commands, let commandOf, let enabledOf else { return nil }
        // A Swift array: on the NSArray itself, `contains { }` is NSArray's own contains(_:), which
        // looks for the closure as an element and never finds it.
        let infos = commands.map { $0 as AnyObject }
        // An app that lists none of them says nothing about them: previous and next stay, as before.
        let listed = infos.contains { [4, 5, 17, 18].contains(commandOf($0)) }
        guard listed else { return nil }
        var on: [String: Any] = [:]
        for info in infos {
            guard enabledOf(info) else { continue }
            switch commandOf(info) {
            case 4: on["next"] = true
            case 5: on["previous"] = true
            case 8: on["fastForward"] = true
            case 10: on["rewind"] = true
            case 17, 18:
                let lengths = intervalsKey.flatMap { valueOf?(info, $0) as? [NSNumber] } ?? []
                let first = lengths.first?.doubleValue ?? 10
                on[commandOf(info) == 17 ? "skipForward" : "skipBackward"] = first > 0 ? first : 10
            default: break
            }
        }
        return on
    }

    /// Whether the app lets other apps move it to a position (command 24, which the system's own
    /// MRMediaRemoteSetElapsedTime sends), nil when it lists no commands at all. A page in Safari
    /// that doesn't allow it answers each move with a failure, and its video stays where it is.
    func seeks(_ commands: NSArray?) -> Bool? {
        guard let commands, commands.count > 0, let commandOf, let enabledOf else { return nil }
        return commands.map { $0 as AnyObject }.contains { commandOf($0) == 24 && enabledOf($0) }
    }

    var lastArtwork: Data?
    var lastTrack = ""
    var pending = false

    func emit(_ info: NSDictionary?, playing: Bool, app: String?, pid: Int32, controls: [String: Any]?, seeks: Bool? = nil) {
        let info = info as? [String: Any] ?? [:]
        func number(_ key: String) -> Double? { (info["kMRMediaRemoteNowPlayingInfo" + key] as? NSNumber)?.doubleValue }
        var report: [String: Any] = ["playing": playing]
        report["title"] = info["kMRMediaRemoteNowPlayingInfoTitle"] as? String
        report["artist"] = info["kMRMediaRemoteNowPlayingInfoArtist"] as? String
        report["album"] = info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String
        report["explicit"] = number("IsExplicitTrack").map { $0 != 0 }
        report["composer"] = info["kMRMediaRemoteNowPlayingInfoComposer"] as? String
        // Music, audio, video, podcast: whether it's a song with lyrics at all.
        report["mediaType"] = [info["kMRMediaRemoteNowPlayingInfoMediaType"], info["kMRMediaRemoteNowPlayingInfoStrictMediaType"]]
            .compactMap { $0 as? String }.joined(separator: " ")
        // Music says which album in its catalog is playing, which finds the album's moving cover.
        let albumID = info["kMRMediaRemoteNowPlayingInfoAlbumiTunesStoreAdamIdentifier"]
        report["albumID"] = (albumID as? NSNumber)?.intValue ?? (albumID as? String).flatMap { Int($0) }
        // And which song: the id Music asks Apple's catalog for its lyrics by.
        let songID = info["kMRMediaRemoteNowPlayingInfoiTunesStoreIdentifier"]
        report["songID"] = ((songID as? NSNumber)?.intValue ?? (songID as? String).flatMap { Int($0) }).flatMap { $0 > 0 ? $0 : nil }
        // And which in the user's library (Music's persistent ID, as a number), to ask Music about it.
        report["libraryID"] = (info["kMRMediaRemoteNowPlayingInfoUniqueIdentifier"] as? NSNumber)?.int64Value
        report["duration"] = number("Duration")
        report["elapsed"] = number("ElapsedTime")
        report["rate"] = number("PlaybackRate")
        report["timestamp"] = (info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date)?.timeIntervalSince1970
        report["app"] = app
        if pid > 0 { report["pid"] = pid }
        report["controls"] = controls
        report["seeks"] = seeks
        // Artwork is large, so it's only sent when it changes; "" clears it. Around play and pause
        // some apps briefly report a track without its artwork; keep it until the track changes.
        let track = [report["title"], report["artist"]].map { $0 as? String ?? "" }.joined(separator: "\u{1F}")
        let artwork = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
        if artwork != lastArtwork, artwork != nil || track != lastTrack {
            lastArtwork = artwork
            report["artwork"] = artwork?.base64EncodedString() ?? ""
        }
        lastTrack = track
        guard let line = try? JSONSerialization.data(withJSONObject: report) else { return }
        FileHandle.standardOutput.write(line + Data("\n".utf8))
    }

    func report() {
        // A track change sends several notifications at once; answer them together.
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            pending = false
            getInfo(.main) { info in
                getPlaying(.main) { playing in
                    let finish = { (app: String?) in
                        let withControls = { (pid: Int32) in
                            guard let copyCommands else { return emit(info, playing: playing, app: app, pid: pid, controls: nil) }
                            copyCommands(.main) { commands in
                                emit(info, playing: playing, app: app, pid: pid, controls: controls(commands), seeks: seeks(commands))
                            }
                        }
                        guard let getPID else { return withControls(0) }
                        getPID(.main) { pid in withControls(pid) }
                    }
                    guard let getClient else { return finish(nil) }
                    getClient(.main) { client in
                        finish(client.flatMap { parentOf?($0) ?? bundleOf?($0) } as String?)
                    }
                }
            }
        }
    }

    /// The playing app's queue, from the song playing on, as far as the app gives it: Music gives the
    /// songs up next, with their covers; an app that keeps its queue to itself, the one playing. Asked
    /// for only, it changes nothing about what plays.
    func reportQueue() {
        func answer(_ songs: [[String: Any]]) {
            guard let line = try? JSONSerialization.data(withJSONObject: ["queue": songs]) else { return }
            FileHandle.standardOutput.write(line + Data("\n".utf8))
        }
        guard let create = load("MRPlaybackQueueRequestCreate", CreateQueueRequest.self),
            let request = load("MRMediaRemoteRequestNowPlayingPlaybackQueue", RequestQueue.self),
            let includeMetadata = load("MRPlaybackQueueRequestSetIncludeMetadata", SetIncluded.self),
            let includeArtwork = load("MRPlaybackQueueRequestSetIncludeArtwork", SetArtworkSize.self),
            let rangeOf = load("MRPlaybackQueueGetRange", QueueRange.self),
            let copyItems = load("MRPlaybackQueueCopyContentItems", CopyItems.self),
            let titleOf = load("MRContentItemGetTitle", ItemString.self),
            let artistOf = load("MRContentItemGetTrackArtistName", ItemString.self),
            let albumOf = load("MRContentItemGetAlbumName", ItemString.self),
            let durationOf = load("MRContentItemGetDuration", ItemNumber.self),
            let artworkOf = load("MRContentItemGetArtworkData", ItemData.self),
            let wanted = create(0, 3)?.takeRetainedValue()
        else { return answer([]) }
        includeMetadata(wanted, true)
        includeArtwork(wanted, 300, 300)
        request(wanted, nil, nil, .main) { queue, _ in
            guard let queue, let items = copyItems(queue)?.takeRetainedValue() else { return answer([]) }
            let first = rangeOf(queue).location
            answer(
                items.enumerated().map { index, item in
                    let item = item as AnyObject
                    var song: [String: Any] = ["place": first + index, "duration": durationOf(item)]
                    song["title"] = titleOf(item)?.takeUnretainedValue() as String?
                    song["artist"] = artistOf(item)?.takeUnretainedValue() as String?
                    song["album"] = albumOf(item)?.takeUnretainedValue() as String?
                    song["artwork"] = (artworkOf(item)?.takeUnretainedValue() as Data?)?.base64EncodedString()
                    return song
                })
        }
    }

    /// Music's own player, whatever else plays.
    func music() -> AnyObject? {
        typealias Make = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?, AnyObject?) -> Unmanaged<AnyObject>?
        let here = NSSelectorFromString("localOrigin"), named = NSSelectorFromString("initWithBundleIdentifier:"), placed = NSSelectorFromString("initWithOrigin:client:player:")
        let alloc = NSSelectorFromString("alloc")
        guard let origins = NSClassFromString("MROrigin") as? NSObject.Type, origins.responds(to: here), let clients = NSClassFromString("MRClient") as? NSObject.Type,
            clients.instancesRespond(to: named), let paths = NSClassFromString("MRPlayerPath") as? NSObject.Type, paths.instancesRespond(to: placed),
            let client = clients.perform(alloc)?.takeUnretainedValue().perform(named, with: "com.apple.Music")?.takeUnretainedValue(),
            let blank = paths.perform(alloc)?.takeUnretainedValue()
        else { return nil }
        return unsafeBitCast(paths.instanceMethod(for: placed), to: Make.self)(blank, placed, origins.perform(here)?.takeUnretainedValue(), client, nil)?.takeUnretainedValue()
    }

    /// Asks Music for its song with its lyrics. To answer, Music asks Apple for them, as it does for its own lyrics view,
    /// open or not, and keeps what it gets, where the app reads it: Apple's aren't in the answer. That's which song it is,
    /// and the ids Apple may have its lyrics under. Whether it has any isn't to be gone by: for a song that hadn't begun
    /// to play, Music said it had none where Apple had some (2027-01-01).
    func reportLyrics() {
        func answer(_ title: String?, _ ids: [Int64], error: String? = nil) {
            var report: [String: Any] = ["title": title ?? "", "ids": ids.filter { $0 > 0 }]
            report["error"] = error
            guard let line = try? JSONSerialization.data(withJSONObject: ["lyrics": report]) else { return }
            FileHandle.standardOutput.write(line + Data("\n".utf8))
        }
        guard let create = load("MRPlaybackQueueRequestCreate", CreateQueueRequest.self),
            let request = load("MRMediaRemoteRequestNowPlayingPlaybackQueueForPlayer", RequestQueueOf.self),
            let includeMetadata = load("MRPlaybackQueueRequestSetIncludeMetadata", SetIncluded.self),
            let includeLyrics = load("MRPlaybackQueueRequestSetIncludeLyrics", SetIncluded.self),
            let copyItems = load("MRPlaybackQueueCopyContentItems", CopyItems.self),
            let titleOf = load("MRContentItemGetTitle", ItemString.self),
            let music = music(), let wanted = create(0, 1)?.takeRetainedValue()
        else { return answer(nil, [], error: "MediaRemote no longer takes a request for Music's song with its lyrics") }
        let ids = ["LyricsAdamID", "ITunesStoreSubscriptionIdentifier", "ITunesStoreIdentifier"].compactMap { load("MRContentItemGet\($0)", ItemID.self) }
        includeMetadata(wanted, true)
        includeLyrics(wanted, true)
        request(wanted, music, .main) { queue, _ in
            guard let queue, let song = copyItems(queue)?.takeRetainedValue().firstObject as AnyObject? else { return answer(nil, []) }
            answer(titleOf(song)?.takeUnretainedValue() as String?, ids.map { $0(song) })
        }
    }

    register(.main)
    for name in [
        "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
        "kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
        "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
        "kMRMediaRemoteSupportedCommandsDidChangeNotification",
    ] {
        NotificationCenter.default.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in report() }
    }
    report()

    // One command per line. The app closing the pipe means it quit, so stop too.
    Thread.detachNewThread {
        while let line = readLine() {
            DispatchQueue.main.async {
                let words = line.split(separator: " ")
                switch words.first {
                case "toggle": _ = send(2, nil)
                case "queue": reportQueue()
                case "lyrics": reportLyrics()
                case "next": _ = send(4, nil)
                case "previous": _ = send(5, nil)
                // Held: fast forward or rewind from the press until it's let go.
                case "fastForward": _ = send(words.dropFirst().first == "end" ? 9 : 8, nil)
                case "rewind": _ = send(words.dropFirst().first == "end" ? 11 : 10, nil)
                // By the seconds given, ahead or back.
                case "skip":
                    if words.count > 1, let seconds = Double(words[1]), seconds != 0 {
                        _ = send(seconds > 0 ? 17 : 18, ["kMRMediaRemoteOptionSkipInterval": NSNumber(value: abs(seconds))])
                    }
                // Repeat (off 1, one 2, all 3) and shuffle (off 1, songs 3), the way the system's
                // own remote sets them.
                case "repeat", "shuffle":
                    if words.count > 1, let mode = Int(words[1]) {
                        let repeating = words[0] == "repeat"
                        _ = send(repeating ? 25 : 26, [(repeating ? "kMRMediaRemoteOptionRepeatMode" : "kMRMediaRemoteOptionShuffleMode"): NSNumber(value: mode)])
                    }
                case "seek":
                    if words.count > 1, let seconds = Double(words[1]) {
                        setElapsed(seconds)
                        report()
                    }
                default: break
                }
            }
        }
        exit(0)
    }
    CFRunLoopRun()
}

/// Another perl calls this one, and waits in it for as long as Glance is open (see KeyReturn in LevelKeyMap.swift).
/// Glance writes which keys it may have the keyboards send as others, and however it ends, its end of the line goes
/// with it. Then every keyboard has those keys as they are again, and keeps what anything else has them sent as.
@_cdecl("glance_give_keys_back")
public func glanceGiveKeysBack(_ perl: UnsafeMutableRawPointer?, _ cv: UnsafeMutableRawPointer?) {
    // Told to end, as everything is when the user logs out, it has them to give back first.
    for told in [SIGTERM, SIGINT, SIGHUP] { signal(told, SIG_IGN) }
    let said = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    let own = Set(said.split(separator: "\n").map(String.init))
    let map = "UserKeyMapping" as CFString, client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    for service in IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? [] {
        guard let pairs = IOHIDServiceClientCopyProperty(service, map) as? [[String: NSNumber]] else { continue }
        let others = pairs.filter { pair in
            guard let from = pair["HIDKeyboardModifierMappingSrc"], let to = pair["HIDKeyboardModifierMappingDst"] else { return true }
            return !own.contains("\(from) \(to)")
        }
        if others.count < pairs.count { IOHIDServiceClientSetProperty(service, map, others as CFArray) }
    }
    exit(0)
}
