//
//  PlayerScripting.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import ApplicationServices

extension NSWorkspace {
    /// An installed app's icon, by its bundle identifier.
    func icon(forApp bundleID: String) -> NSImage? {
        urlForApplication(withBundleIdentifier: bundleID).map { icon(forFile: $0.path) }
    }
}

enum RepeatMode: String {
    case off, all, one

    /// Off, all, one, as in Music and Spotify.
    var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// Shuffle, repeat and favorite for the playing app; nil where the app doesn't offer it.
struct PlaybackOptions: Equatable {
    var shuffle: Bool?
    var repeatMode: RepeatMode?
    var favorite: Bool?
    /// Spotify's DJ is choosing the music.
    var dj = false
}

/// Spotify's own Playback ▸ Repeat command, which steps through off, all and one like its button;
/// its scripting only turns repeat on and off. Pressing a menu item in another app takes the
/// Accessibility permission.
enum SpotifyMenu {
    static var allowed: Bool { AXIsProcessTrusted() }

    /// macOS shows its own prompt, which leads to Privacy & Security ▸ Accessibility.
    static func askForPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func pressRepeat() -> Bool {
        guard allowed, let spotify = NSRunningApplication.runningApplications(withBundleIdentifier: PlayerScripting.spotify).first
        else { return false }
        let app = AXUIElementCreateApplication(spotify.processIdentifier)
        guard let menuBar: AXUIElement = value(of: app, kAXMenuBarAttribute),
            let playback = child(of: menuBar, titled: "Playback"),
            let menu = children(of: playback).first,
            let repeatItem = child(of: menu, titled: "Repeat")
        else { return false }
        return AXUIElementPerformAction(repeatItem, kAXPressAction as CFString) == .success
    }

    private static func value<T>(of element: AXUIElement, _ attribute: String) -> T? {
        SystemNotices.value(element, attribute) as? T
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        value(of: element, kAXChildrenAttribute) ?? []
    }

    private static func child(of element: AXUIElement, titled title: String) -> AXUIElement? {
        children(of: element).first { (value(of: $0, kAXTitleAttribute) as String?) == title }
    }
}

/// The apps whose music can show in the notch, like the list of apps in System Settings'
/// Notifications: every app that has played something, each turned on or off.
enum MusicApps {
    private static var defaults: UserDefaults { .standard }

    /// Kept as comma-separated bundle identifiers, which Settings can watch.
    static var hidden: [String] { list(Preferences.musicHiddenApps) }
    /// Apps only: a helper that once got through in an app's place (see `isHelper`) isn't listed.
    static var seen: [String] { list(Preferences.musicSeenApps).filter { !isHelper($0) } }

    /// A process apps play through rather than an app of its own, such as WebKit's GPU process,
    /// which plays Safari's video: running, it's a service inside a framework (or a helper inside
    /// another app), not an app. WebKit's are known by name too, for when they aren't running.
    static func isHelper(_ app: String) -> Bool {
        if app.hasPrefix("com.apple.WebKit.") { return true }
        guard let url = NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.bundleURL else { return false }
        return url.pathExtension != "app" || url.path.contains(".app/Contents/")
    }

    private static func list(_ key: String) -> [String] {
        (defaults.string(forKey: key) ?? "").split(separator: ",").map(String.init)
    }

    /// On unless turned off, even before the app's defaults are registered.
    static var showsNewApps: Bool { defaults.object(forKey: Preferences.musicShowsNewApps) as? Bool ?? true }

    /// Changes whenever the choice of apps does.
    static var signature: String { hidden.sorted().joined(separator: ",") }

    static func shows(_ app: String?) -> Bool {
        guard let app else { return true }
        return !hidden.contains(app)
    }

    static func set(_ app: String, shown: Bool) {
        var apps = hidden.filter { $0 != app }
        if !shown { apps.append(app) }
        defaults.set(apps.joined(separator: ","), forKey: Preferences.musicHiddenApps)
    }

    /// An app playing for the first time joins the list, off if new apps aren't to show.
    static func remember(_ app: String) {
        guard !isHelper(app), join(app) else { return }
        if !showsNewApps { set(app, shown: false) }
    }

    /// Chosen in Settings before it has played: listed, and on.
    static func add(_ app: String) {
        join(app)
        set(app, shown: true)
    }

    /// Puts it on the list; returns whether it's new there.
    @discardableResult private static func join(_ app: String) -> Bool {
        guard !seen.contains(app) else { return false }
        defaults.set((seen + [app]).joined(separator: ","), forKey: Preferences.musicSeenApps)
        return true
    }

    /// Music and Spotify stay while they're installed; any other app can be taken off the list
    /// (until it plays again).
    static func removable(_ app: String) -> Bool {
        ![PlayerScripting.music, PlayerScripting.spotify].contains(app) || NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) == nil
    }

    static func forget(_ app: String) {
        defaults.set(seen.filter { $0 != app }.joined(separator: ","), forKey: Preferences.musicSeenApps)
        set(app, shown: true)
    }

    /// Music and Spotify, when installed, then every other app that has played, by name.
    static var listed: [String] { listed(seen: seen) }

    static func listed(seen: [String]) -> [String] {
        let players = [PlayerScripting.music, PlayerScripting.spotify].filter {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil || seen.contains($0)
        }
        let others = seen.filter { !players.contains($0) }.sorted { name(of: $0).localizedStandardCompare(name(of: $1)) == .orderedAscending }
        return players + others
    }

    /// An app no longer installed is named from its identifier: com.google.Chrome as Chrome.
    static func name(of app: String) -> String {
        InstalledApps.name(app) ?? app.split(separator: ".").last.map(String.init) ?? app
    }
}

enum PlayerScripting {
    static let music = "com.apple.Music"
    static let spotify = "com.spotify.client"
    /// Spotify's DJ, at the same address for everyone.
    static let djAddress = "spotify:playlist:37i9dQZF1EYkqdzj48dyYq"

    private static let queue = DispatchQueue(label: "Glance.PlayerScripting")

    /// Finds the song whose favorite counts, as `t`. A song streamed from Apple Music and its copy
    /// in the library are separate tracks: the library's is the real favorite, and a change to the
    /// streamed one can't take it away.
    private static let favoriteTrack = """
        set t to current track
            if class of t is URL track then
                set {songName, songArtist, songAlbum} to {name of t, artist of t, album of t}
                set libraryCopies to (every track of library playlist 1 whose name is songName and artist is songArtist and album is songAlbum)
                if libraryCopies is not {} then set t to item 1 of libraryCopies
            end if
        """

    static func readScript(for app: String) -> String? {
        switch app {
        case music:
            """
            tell application "Music"
                \(favoriteTrack)
                return (shuffle enabled as text) & "|" & (song repeat as text) & "|" & (favorited of t as text)
            end tell
            """
        case spotify:
            // Shuffle and repeat aren't offered while the DJ chooses the music, its own words included
            // (a spotify:media: address); that's how the DJ is told apart from a playlist.
            #"""
            tell application "Spotify"
                set trackAddress to ""
                try
                    set trackAddress to spotify url of current track
                end try
                return (shuffling as text) & "|" & (repeating as text) & "|" & (shuffling enabled as text) & "|" & trackAddress
            end tell
            """#
        default: nil
        }
    }

    /// `dj` is whether the DJ chooses the music, where that's known some other way: Spotify 1.3.8
    /// says shuffle isn't offered on an album too, since its scripting gives `shuffling enabled`
    /// the same code as `repeating enabled`, so that alone can't tell the DJ from an album.
    static func options(from reply: String, app: String, dj: Bool? = nil) -> PlaybackOptions {
        let parts = reply.components(separatedBy: "|")
        guard parts.count >= 2 else { return PlaybackOptions() }
        if app == spotify {
            let offered = parts.count < 4 || parts[2] != "false"
            let address = parts.count >= 4 ? parts[3] : ""
            let song = address.hasPrefix("spotify:track:") || address.hasPrefix("spotify:media:")
            if dj ?? (!offered && song) { return PlaybackOptions(dj: true) }
            // Not offered, as with a podcast: shown faint, as Spotify shows them.
            guard offered || song else { return PlaybackOptions() }
            return PlaybackOptions(shuffle: parts[0] == "true", repeatMode: parts[1] == "true" ? .all : .off)
        }
        return PlaybackOptions(
            shuffle: parts[0] == "true", repeatMode: RepeatMode(rawValue: parts[1]),
            favorite: parts.count > 2 ? parts[2] == "true" : nil)
    }

    static func setShuffle(_ on: Bool, app: String) -> String? {
        switch app {
        case music: "tell application \"Music\" to set shuffle enabled to \(on)"
        case spotify: "tell application \"Spotify\" to set shuffling to \(on)"
        default: nil
        }
    }

    static func setRepeat(_ mode: RepeatMode, app: String) -> String? {
        switch app {
        case music: "tell application \"Music\" to set song repeat to \(mode.rawValue)"
        case spotify: "tell application \"Spotify\" to set repeating to \(mode != .off)"
        default: nil
        }
    }

    static func setFavorite(_ on: Bool, app: String) -> String? {
        guard app == music else { return nil }
        return """
            tell application "Music"
                \(favoriteTrack)
                set favorited of t to \(on)
            end tell
            """
    }

    static let separator = "|~|"

    static func tell(_ app: String, _ command: String) -> String {
        "tell application \"\(app == spotify ? "Spotify" : "Music")\" to \(command)"
    }

    /// State, title, artist, album, length and position (in whole milliseconds, so no locale's
    /// decimal comma gets in), and for Spotify the artwork's address.
    static func statusScript(for app: String) -> String {
        let name = app == spotify ? "Spotify" : "Music"
        let length = app == spotify ? "(duration of t)" : "((duration of t) * 1000) as integer"
        let extra = app == spotify ? " & \"\(separator)\" & (artwork url of t)" : ""
        return """
            tell application "\(name)"
                if player state is stopped then return "stopped"
                set t to current track
                return (player state as text) & "\(separator)" & (name of t) & "\(separator)" & (artist of t) & "\(separator)" & (album of t) & "\(separator)" & (\(length)) & "\(separator)" & ((player position * 1000) as integer)\(extra)
            end tell
            """
    }

    /// Whether the song playing in Spotify is explicit. Its scripting doesn't say, but Spotify's
    /// public page for the song, the one it embeds in other sites, does.
    static func spotifyExplicit() async -> Bool? {
        guard let uri = await run(#"tell application "Spotify" to return id of current track"#, for: spotify),
            let id = spotifyTrackID(uri.trimmingCharacters(in: .whitespacesAndNewlines)),
            let url = URL(string: "https://open.spotify.com/embed/track/" + id)
        else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
            let page = String(data: data, encoding: .utf8),
            let match = page.range(of: #""isExplicit":(true|false)"#, options: .regularExpression)
        else { return nil }
        return page[match].hasSuffix("true")
    }

    /// "spotify:track:ID" as ID; nil for local files and podcast episodes.
    static func spotifyTrackID(_ uri: String) -> String? {
        let parts = uri.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify", parts[1] == "track" else { return nil }
        return String(parts[2])
    }

    /// Music hands over the artwork itself; Spotify gives an address to fetch it from.
    static func artwork(of app: String, url: String?) async -> Data? {
        if app == spotify {
            guard let url = url.flatMap(URL.init(string:)),
                let (data, _) = try? await URLSession.shared.data(from: url)
            else { return nil }
            return data
        }
        return await withCheckedContinuation { continuation in
            queue.async {
                guard isRunning(music) else { return continuation.resume(returning: nil) }
                var error: NSDictionary?
                let reply = compiled(whileRunning(#"tell application "Music" to get raw data of artwork 1 of current track"#, app: music))?
                    .executeAndReturnError(&error)
                continuation.resume(returning: error == nil ? reply?.data : nil)
            }
        }
    }

    /// Runs off the main thread, only while the target is already running. Checking on the queue
    /// matters: the player may quit while another script waits for its permission prompt.
    static func run(_ source: String, for app: String) async -> String? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard isRunning(app) else { return continuation.resume(returning: nil) }
                var error: NSDictionary?
                let reply = compiled(whileRunning(source, app: app))?.executeAndReturnError(&error)
                continuation.resume(returning: error == nil ? reply?.stringValue ?? "" : nil)
            }
        }
    }

    /// A volume, straight to Music or Spotify as one Apple Event, setting the `sound volume` both
    /// call `pVol`, on a line of its own: a slider sends dozens a second, and scripts wait their turn
    /// behind a status read or a search of the whole library for a favorite, which takes seconds.
    /// Nothing to compile, and about 8 ms to send (measured reading it, on macOS 27.3).
    static func setVolume(_ volume: Int, for app: String) async -> Bool {
        await withCheckedContinuation { continuation in
            volumeQueue.async {
                guard isRunning(app) else { return continuation.resume(returning: false) }
                let reply = try? volumeEvent(volume, for: app).sendEvent(options: [.waitForReply], timeout: 2)
                continuation.resume(returning: reply != nil && reply?.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)) == nil)
            }
        }
    }

    private static let volumeQueue = DispatchQueue(label: "Glance.PlayerVolume", qos: .userInitiated)

    /// The app's volume, 0 to 100, read the same way on the same line: a couple of milliseconds,
    /// where a script waits its turn behind the others (measured on macOS 27.3, Music playing).
    static func volume(of app: String) async -> Int? {
        await withCheckedContinuation { continuation in
            volumeQueue.async {
                guard isRunning(app) else { return continuation.resume(returning: nil) }
                let reply = try? volumeEvent(nil, for: app).sendEvent(options: [.waitForReply], timeout: 2)
                guard let reply, reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)) == nil,
                    let value = reply.paramDescriptor(forKeyword: keyDirectObject)
                else { return continuation.resume(returning: nil) }
                continuation.resume(returning: Int(value.int32Value))
            }
        }
    }

    /// Where the song is, in seconds, and when that was. Music answers with its player's own place,
    /// the one its lyrics follow (macOS 27.3). Read as the volume is, on a line of its own, since the
    /// answer is only as exact as it's quick: about a millisecond, where a script took 25 to 180 and
    /// waited its turn behind the others first (measured with Music on macOS 27.3).
    static func position(of app: String) async -> (seconds: Double, at: Date)? {
        guard [music, spotify].contains(app) else { return nil }
        return await withCheckedContinuation { continuation in
            positionQueue.async {
                guard isRunning(app) else { return continuation.resume(returning: nil) }
                let asked = Date.now
                let reply = try? positionEvent(for: app).sendEvent(options: [.waitForReply], timeout: 2)
                let took = Date.now.timeIntervalSince(asked)
                guard let reply, reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)) == nil,
                    let value = reply.paramDescriptor(forKeyword: keyDirectObject)?.coerce(toDescriptorType: DescType(typeIEEE64BitFloatingPoint))
                else { return continuation.resume(returning: nil) }
                // Halfway through the round trip is about when the player answered.
                continuation.resume(returning: (value.doubleValue, asked.addingTimeInterval(took / 2)))
            }
        }
    }

    private static let positionQueue = DispatchQueue(label: "Glance.PlayerPosition", qos: .userInitiated)

    /// The song Music plays, as the user's library has it: everything Music knows of it in one answer,
    /// so never half of one song and half of the next, then its cover. Asked as the volume is: a couple
    /// of milliseconds for each, or 50 when Music hasn't been asked for a while (macOS 27.3). Read as
    /// songs start, not because anything was clicked, so macOS never asks for permission here.
    static func librarySong(withCover: Bool = true) async -> LibrarySong? {
        await withCheckedContinuation { continuation in
            libraryQueue.async {
                func ask(_ question: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
                    let quietly = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
                    let reply = try? question.sendEvent(options: [.waitForReply, quietly], timeout: 2)
                    guard let reply, reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)) == nil else { return nil }
                    return reply.paramDescriptor(forKeyword: keyDirectObject)
                }
                guard isRunning(music), var song = ask(event(kAEGetData, allProperties, of: playingTrack, for: music)).flatMap(LibrarySong.init) else {
                    return continuation.resume(returning: nil)
                }
                if withCover {
                    let file = ask(event(kAEGetData, rawData, of: first(trackCover, of: playingTrack), for: music))
                    // The song may have changed since: its cover is the next one's.
                    if let file, ask(event(kAEGetData, trackID, of: playingTrack, for: music))?.stringValue == song.id {
                        song.cover = LibrarySong.Cover(file.data)
                    }
                }
                continuation.resume(returning: song)
            }
        }
    }

    private static let libraryQueue = DispatchQueue(label: "Glance.PlayerLibrary", qos: .userInitiated)

    /// `get player position`, as AppleScript sends it.
    static func positionEvent(for app: String) -> NSAppleEventDescriptor { event(kAEGetData, playerPosition, for: app) }

    /// `set sound volume to …`, as AppleScript sends it, or with no volume, `get sound volume`.
    static func volumeEvent(_ volume: Int?, for app: String) -> NSAppleEventDescriptor {
        let event = event(volume == nil ? kAEGetData : kAESetData, soundVolume, for: app)
        if let volume { event.setParam(NSAppleEventDescriptor(int32: Int32(min(max(volume, 0), 100))), forKeyword: AEKeyword(keyAEData)) }
        return event
    }

    /// `get` or `set`, about one of the app's own properties, or of one of its objects'.
    static func event(_ verb: OSType, _ code: OSType, of object: NSAppleEventDescriptor = .null(), for app: String) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(verb), targetDescriptor: target(app),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(specifier(DescType(typeProperty), DescType(formPropertyID), .init(typeCode: code), of: object), forKeyword: AEKeyword(keyDirectObject))
        return event
    }

    /// Music's `current track`.
    static var playingTrack: NSAppleEventDescriptor { specifier(DescType(typeProperty), DescType(formPropertyID), .init(typeCode: currentTrack), of: .null()) }

    /// The first of an object's elements, as `artwork 1 of current track`.
    static func first(_ element: OSType, of object: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(element, DescType(formAbsolutePosition), .init(int32: 1), of: object)
    }

    private static func specifier(_ want: OSType, _ form: OSType, _ data: NSAppleEventDescriptor, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let specifier = NSAppleEventDescriptor.record().coerce(toDescriptorType: DescType(typeObjectSpecifier)) ?? .record()
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: want), forKeyword: AEKeyword(keyAEDesiredClass))
        specifier.setDescriptor(NSAppleEventDescriptor(enumCode: form), forKeyword: AEKeyword(keyAEKeyForm))
        specifier.setDescriptor(data, forKeyword: AEKeyword(keyAEKeyData))
        specifier.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return specifier
    }

    /// The app's running process, as the events are sent: Spotify never answers an event addressed
    /// by its bundle identifier, the volume, the position and the permission read alike, and each
    /// waited its 2 seconds for nothing, while the same event sent to its process is answered in
    /// 50 ms (Spotify 1.3, macOS 27.3, 2026-12-14). Music answers both ways. The identifier only
    /// when the app isn't running, which every sender checks first.
    static func target(_ app: String) -> NSAppleEventDescriptor {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app).first(where: { !$0.isTerminated })
        else { return NSAppleEventDescriptor(bundleIdentifier: app) }
        return NSAppleEventDescriptor(processIdentifier: running.processIdentifier)
    }

    /// `sound volume`'s and `player position`'s codes in both apps' scripting dictionaries.
    static let soundVolume: OSType = 0x7056_6F6C  // 'pVol'
    static let playerPosition: OSType = 0x7050_6F73  // 'pPos'
    /// `current track` in Music's, all of a track's properties at once, and those Glance reads.
    static let currentTrack: OSType = 0x7054_726B  // 'pTrk'
    static let allProperties: OSType = 0x7041_4C4C  // 'pALL'
    static let trackID: OSType = 0x7050_4953  // 'pPIS'
    static let trackName: OSType = 0x706E_616D  // 'pnam'
    static let trackArtist: OSType = 0x7041_7274  // 'pArt'
    static let trackAlbum: OSType = 0x7041_6C62  // 'pAlb'
    static let trackComposer: OSType = 0x7043_6D70  // 'pCmp'
    static let trackDuration: OSType = 0x7044_7572  // 'pDur'
    static let trackLyrics: OSType = 0x704C_7972  // 'pLyr'
    /// A track's `artwork`, and an artwork's `raw data`.
    static let trackCover: OSType = 0x6341_7274  // 'cArt'
    static let rawData: OSType = 0x7052_6177  // 'pRaw'

    static func isRunning(_ app: String) -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: app).contains { !$0.isTerminated }
    }

    /// AppleScript normally launches the app named by `tell`. Its `running` property doesn't:
    /// check again inside the script, before any command that could reopen a closed player.
    private static func whileRunning(_ source: String, app: String) -> String {
        let identifier = app.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "if application id \"\(identifier)\" is not running then error number -600\n" + source
    }

    /// Scripts compiled once and kept, only ever touched on the queue: compiling is most of what a
    /// script costs, and the same few are run every second while Music or Spotify is followed.
    /// Those that set a value differ each time, so there's a limit on how many are kept.
    nonisolated(unsafe) private static var scripts: [String: NSAppleScript] = [:]

    private static func compiled(_ source: String) -> NSAppleScript? {
        if let script = scripts[source] { return script }
        guard let script = NSAppleScript(source: source) else { return nil }
        if scripts.count >= 32 { scripts.removeAll() }
        scripts[source] = script
        return script
    }
}
