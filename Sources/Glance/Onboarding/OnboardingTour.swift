//
//  OnboardingTour.swift
//  Glance
//
//  Created by Gaty on 10/10/2026.
//

import AppKit
import IOKit
import SwiftUI

/// What the welcome tour teaches, one thing at a time, by having it done at the notch itself. Nothing shows
/// there's something at the top of the screen to use, so first it's found and opened. What macOS has to
/// allow comes where it's first of use, with what it's for in sight, and is asked for before that's taught
/// (the user, 2026-12-22: "it should ask before"). How the notch looks is for Settings.
enum TourStep: CaseIterable {
    /// Closed, to be opened.
    case open
    /// Two fingers sideways, then two up or down.
    case songs, close
    /// The bars that move with what's playing: audio from apps.
    case sound
    /// The same bars, clicked in the player, for the words to the song (the user, 2026-12-24: "teach that the
    /// waveform on the player opens lyrics").
    case lyrics
    /// The player's buttons: control of Music and Spotify.
    case players
    /// A photo, to be dragged up into the tray.
    case drop
    /// Screenshots going into the tray by themselves: the folder macOS saves them in.
    case screenshots
    /// Three fingers, from the player to that photo: Accessibility.
    case pages
    /// What comes to the notch by itself, there one after another (the user, 2026-12-23: "a page on the
    /// onboarding dedicated to live activities"), and whether it does or stays in the menu bar.
    case activities
    /// Whether Glance opens with the Mac, and where its settings are.
    case ready

    /// What this Mac has, and what's on, for each to have something to teach.
    struct Room {
        var trackpad = true
        var skips = true
        var closes = true
        var turns = true
        /// They hold still with Reduce Motion.
        var barsMove = true
        var lyrics = true
        var players = true
        var tray = true
        var screenshots = true
    }

    static func all(_ room: Room) -> [TourStep] {
        allCases.filter { step in
            switch step {
            case .songs: room.trackpad && room.skips
            case .close: room.trackpad && room.closes
            case .sound: room.barsMove
            case .lyrics: room.lyrics
            case .players: room.players
            case .drop: room.tray
            case .screenshots: room.tray && room.screenshots
            case .pages: room.tray && room.trackpad && room.turns
            case .open, .activities, .ready: true
            }
        }
    }

    /// Asked for before it's taught.
    var asksFirst: [Permissions.Permission] {
        switch self {
        case .sound: [.audio]
        // Control alone: Repeat One's Accessibility has a step of its own.
        case .players: [.music, .spotifyControl]
        case .screenshots: [.captures]
        case .pages: [.accessibility]
        case .open, .songs, .close, .lyrics, .drop, .activities, .ready: []
        }
    }

    /// Something to do once it's asked for: the rest only show what was allowed at work.
    var hasLesson: Bool { ![.sound, .players, .screenshots].contains(self) }

    /// Something to pick or turn on, with the keyboard too: a switch is gray without it.
    var takesKeyboard: Bool { [.activities, .ready].contains(self) }
}

extension TourStep.Room {
    @MainActor static var here: TourStep.Room {
        let defaults = UserDefaults.standard
        return TourStep.Room(
            trackpad: hasTrackpad, skips: defaults.bool(forKey: Preferences.swipeToSkip), closes: defaults.bool(forKey: Preferences.swipeToOpen),
            turns: defaults.bool(forKey: Preferences.swipeToSwitch), barsMove: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            lyrics: defaults.bool(forKey: Preferences.lyrics),
            players: !TourWords.players.isEmpty, tray: Tray.isOn, screenshots: Tray.keepsScreenshots)
    }

    /// Whether there's a trackpad or a Magic Mouse to swipe on, as macOS lists what takes fingers.
    private static var hasTrackpad: Bool {
        let found = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"))
        defer { if found != 0 { IOObjectRelease(found) } }
        return found != 0
    }
}

/// What a step says: what to do, and how, or why macOS asks.
struct TourWords: Hashable {
    let title: String
    let text: String
    /// Beside the title, the button out of the tour altogether: but for while macOS has something to ask, as
    /// only its answer leads on.
    let closes: Bool

    /// `asked`: macOS is asking now. `allowed`: Accessibility is, so three fingers are the notch's. `inMenuBar`:
    /// Live Activities are, and not in the notch.
    @MainActor
    init(_ step: TourStep, asking: Bool = false, asked: Bool = false, allowed: Bool = true, inMenuBar: Bool = false) {
        closes = step.hasLesson && !asking && step != .ready
        switch step {
        case .open:
            title = Opening.current.onClick ? String(localized: "Click the notch") : String(localized: "Point at the notch")
            text = String(localized: "It opens to what's playing.")
        case .songs:
            title = String(localized: "Swipe for the next song")
            text =
                NotchGesture.towardNextSong > 0
                ? String(localized: "Point at the notch and swipe right with two fingers.")
                : String(localized: "Point at the notch and swipe left with two fingers.")
        case .close:
            title = String(localized: "Swipe to close it")
            text =
                NotchGesture.towardClosed > 0
                ? String(localized: "Point at the notch and swipe down with two fingers.")
                : String(localized: "Point at the notch and swipe up with two fingers.")
        case .sound:
            title = String(localized: "Bring the bars to life")
            text = String(localized: "To move them with your music, Glance listens to the app that's playing. Nothing is recorded.")
        case .lyrics:
            title = String(localized: "Click the bars for lyrics")
            text = String(localized: "The words show beside the player.")
        case .players:
            title = String(localized: "Save and shuffle songs")
            let players = Self.players.formatted(.list(type: .and))
            text = String(localized: "To do it from the notch, Glance has to control \(players).")
        case .drop:
            title = String(localized: "Drop files in the notch")
            text = String(localized: "Drag this photo up to Keep in Tray.")
        case .screenshots:
            title = String(localized: "Keep your screenshots")
            text = String(localized: "To put them in the tray, Glance has to see your \(CaptureFolder.current.title) folder.")
        case .pages where asking:
            title = String(localized: "Swipe to your files")
            text =
                asked
                ? PermissionList.addsApps
                    ? String(localized: "Click +, then Glance, then Override System Protections, not Choose Apps.") : String(localized: "Turn on Glance in Accessibility, then come back here.")
                : String(localized: "Three fingers normally switch desktops. Accessibility lets Glance use them when you point at the notch.")
        case .pages:
            title = String(localized: "Find the photo")
            let right = NotchGesture.towardTray > 0
            text =
                switch (allowed, right) {
                case (true, true): String(localized: "Point at the notch and swipe right with three fingers.")
                case (true, false): String(localized: "Point at the notch and swipe left with three fingers.")
                case (false, true): String(localized: "Point at the notch, hold Shift and swipe right with two fingers.")
                case (false, false): String(localized: "Point at the notch, hold Shift and swipe left with two fingers.")
                }
        case .activities:
            title = inMenuBar ? String(localized: "In the menu bar") : String(localized: "In the notch")
            text = String(localized: "Calls, timers, recordings and more show up here.")
        case .ready:
            title = String(localized: "You're all set")
            text = String(localized: "Settings are in the menu bar.")
        }
    }

    /// The same step, with its swipe made somewhere else.
    init(missed words: TourWords) {
        closes = words.closes
        title = words.title
        text = String(localized: "Move the pointer onto the notch first.")
    }

    /// Everything the steps can say on this Mac.
    @MainActor static var steps: [TourWords] {
        let said = TourStep.allCases.flatMap { step in
            [
                TourWords(step), TourWords(step, inMenuBar: true), TourWords(step, allowed: false), TourWords(step, asking: true, allowed: false),
                TourWords(step, asking: true, asked: true, allowed: false),
            ]
        }
        return said + said.map(TourWords.init(missed:))
    }

    /// Those of the two on this Mac, by the names they go by here.
    static var players: [String] {
        [PlayerScripting.music, PlayerScripting.spotify].compactMap { app in
            guard let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return nil }
            let name = FileManager.default.displayName(atPath: place.path(percentEncoded: false))
            // With Finder showing every extension.
            return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        }
    }
}

/// A dialog macOS asks with: where it is among the windows, which needs no permission.
struct PermissionDialog: Equatable {
    let number: Int
    let level: Int
    /// The app that shows it.
    var pid: pid_t = 0
    /// Accessibility's, which is an app of its own; the other asks for all the rest.
    var accessibility = false
    /// Another app's window is over it, as Accessibility's is one like any app's.
    var covered = false

    private static let accessibilityAsker = "com.apple.accessibility.universalAccessAuthWarn"
    /// The two that ask (macOS 27.3).
    private static let askers = ["com.apple.UserNotificationCenter", accessibilityAsker]

    /// Those on screen, the one in front first.
    static func shown() -> [PermissionDialog] {
        let apps = askers.flatMap(NSRunningApplication.runningApplications)
        guard !apps.isEmpty, let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return found(
            in: windows, askers: Set(apps.map(\.processIdentifier)),
            accessibility: Set(apps.filter { $0.bundleIdentifier == accessibilityAsker }.map(\.processIdentifier)))
    }

    /// `windows`: front to back, as WindowServer lists them.
    static func found(in windows: [[String: Any]], askers: Set<pid_t>, accessibility: Set<pid_t>, me: pid_t = getpid()) -> [PermissionDialog] {
        var above: [(level: Int, frame: CGRect)] = []
        var found: [PermissionDialog] = []
        for window in windows {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, let number = window[kCGWindowNumber as String] as? Int,
                let level = window[kCGWindowLayer as String] as? Int, let bounds = window[kCGWindowBounds as String],
                let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary)
            else { continue }
            if askers.contains(pid) {
                // The Dock and menu bar are over every app's windows, and hide nothing by it.
                let covered = above.contains { $0.level == level && $0.frame.intersects(frame) }
                found.append(PermissionDialog(number: number, level: level, pid: pid, accessibility: accessibility.contains(pid), covered: covered))
            } else if pid != me {
                above.append((level, frame))
            }
        }
        return found
    }
}

/// What macOS allows of what the tour asks for, and how it's asked. Tests have their own, so that nothing is
/// asked of this Mac.
@MainActor
struct TourAccess {
    var dialogs: () -> [PermissionDialog] = PermissionDialog.shown
    /// For three fingers, which macOS would otherwise take for a swipe between desktops. Asked for on macOS 27.4 too,
    /// where it means adding Glance by hand past macOS's warnings, as without it nothing says why they do nothing
    /// (the user, 2026-12-24: "onboarding didnt ask me for 3 finger slide permission").
    var asksForAccessibility = true
    var read: (Permissions, Permissions.Permission) -> Permissions.State
    var ask: (Permissions, Permissions.Permission) -> Void

    static let real = TourAccess { permissions, permission in
        switch permission {
        case .audio: permissions.audio
        case .music: permissions.musicControl
        case .spotify: permissions.spotify
        case .spotifyControl: permissions.spotifyControl
        case .accessibility: permissions.accessibility
        case .captures: permissions.captures
        case .screen: permissions.screen
        }
    } ask: { permissions, permission in
        permissions.allow(permission)
    }

    /// What a step still has to ask for, an app that isn't on this Mac aside.
    func missing(at step: TourStep, _ permissions: Permissions) -> [Permissions.Permission] {
        step.asksFirst.filter { ![.granted, .notInstalled].contains(read(permissions, $0)) && ($0 != .accessibility || asksForAccessibility) }
    }
}

/// How far someone's got with what the tour has them do.
@MainActor
final class TourProgress: ObservableObject {
    var access = TourAccess.real
    @Published private(set) var step = TourStep.open
    /// What the step teaches was done, or what it asked for allowed.
    @Published var done = false
    /// A swipe was made somewhere else than on the notch.
    @Published var missed = false
    /// The step says why it needs something, before it teaches what for.
    @Published private(set) var asking = false
    /// macOS is asking, or System Settings is open for it.
    @Published private(set) var asked = false
    /// The dialog for what was asked is up, and can be seen: nothing goes on until it's answered (the user,
    /// 2026-12-22).
    @Published private(set) var dialogUp = false
    /// It's behind another app's window: Allow brings it back.
    @Published private(set) var covered: PermissionDialog?
    /// It was brought back once and is still covered, so it isn't waited for.
    private var fetched = false
    /// What was asked for has been answered, or macOS never asked.
    @Published private var acknowledged = false
    /// Asked for one after the other, the first of them now.
    private var left: [Permissions.Permission] = []
    /// Steps whose question was answered, either way: they aren't asked again.
    private(set) var settled: Set<TourStep> = []
    private var seen = false
    /// Since when no dialog has been up, the asking itself at the latest.
    private var clear = Date.distantPast

    var locked: Bool { asking && asked && covered == nil && (dialogUp || !acknowledged) }
    /// Whether the next press has macOS ask, or brings its question back, rather than only go on.
    var asksNext: Bool { !asked || covered != nil && !fetched || left.count > 1 }

    func arrive(at step: TourStep, _ permissions: Permissions) {
        self.step = step
        (done, missed, asked) = (false, false, false)
        left = settled.contains(step) ? [] : access.missing(at: step, permissions)
        asking = !left.isEmpty
    }

    /// Asks for the first, and once that's answered goes on: for the next, or to what they're for.
    func goOn(_ permissions: Permissions, now: Date = .now) {
        guard asking, !locked else { return }
        if asked { left.removeFirst() }
        let missing = access.missing(at: step, permissions)
        left.removeAll { !missing.contains($0) }
        guard let first = left.first else { return show() }
        asked = true
        (acknowledged, seen, clear) = (false, false, now)
        (dialogUp, covered, fetched) = (false, nil, false)
        access.ask(permissions, first)
    }

    /// The dialog to bring back rather than go on, once.
    func fetch() -> PermissionDialog? {
        guard asked, let covered, !fetched else { return nil }
        fetched = true
        return covered
    }

    /// The one asked for was answered: on, without waiting for a press.
    func answered(_ permissions: Permissions) {
        acknowledged = true
        (dialogUp, covered) = (false, nil)
        goOn(permissions)
    }

    /// Shows what it's for, whatever the answers were.
    func show() {
        settled.insert(step)
        (asking, asked, left) = (false, false, [])
        (dialogUp, covered) = (false, nil)
    }

    /// Looks again at whether macOS is still asking, and what was answered. Whether to go on by itself.
    func look(_ permissions: Permissions, dialogs: [PermissionDialog], now: Date = .now) -> Bool {
        guard asking, let permission = left.first else { return false }
        // Another's, as the microphone's for a call that's on, isn't this one's.
        let mine = dialogs.first { $0.accessibility == (permission == .accessibility) }
        let dialog = mine != nil
        if dialogUp != dialog { dialogUp = dialog }
        let hidden = mine?.covered == true ? mine : nil
        if covered != hidden { covered = hidden }
        let state = access.read(permissions, permission)
        // Allowed from elsewhere, it needs no asking.
        guard asked else { return access.missing(at: step, permissions).isEmpty }
        guard !dialog else {
            (seen, clear) = (true, now)
            // Turned on in System Settings, its dialog may still be there.
            return permission == .accessibility && state == .granted
        }
        let quiet = now.timeIntervalSince(clear)
        let answer =
            switch state {
            case .granted, .notInstalled: true
            // Turned down before, that's forgotten first, which takes a moment. And opening System Settings from
            // Accessibility's dialog says denied too, until it's turned on there.
            // And with no question seen, its list may be about to open (see `PermissionList`).
            case .denied: permission != .accessibility && seen
            case .notDetermined: false
            }
        // Music asks twice, the second just after the first.
        guard !answer else { return quiet > (permission == .music ? 0.8 : 0.3) }
        // A question that never came, as with an app that doesn't open, isn't waited for forever.
        if !acknowledged, quiet > (seen ? (permission == .accessibility ? 0.2 : 3) : 8) { acknowledged = true }
        return false
    }
}
