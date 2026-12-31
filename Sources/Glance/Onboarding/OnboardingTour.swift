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
/// there's something at the top of the screen to use, so first it's found and opened. What's done in the player comes
/// next, all of it before that's closed again, and asks for nothing: then what macOS has to allow for it, with the notch
/// out of the way of its questions, then the tray, then what comes by itself (the user, 2026-12-31: "reorder the steps
/// of the onboarding so they are more fitting and prudent"). A permission comes with what it's for in sight, and is asked
/// for before that's taught (the user, 2026-12-22: "it should ask before"). How the notch looks is for Settings.
enum TourStep: CaseIterable {
    /// Closed, to be opened.
    case open
    /// Two fingers sideways.
    case songs
    /// The player's bars, clicked for the words to the song (the user, 2026-12-24: "teach that the waveform on the player
    /// opens lyrics").
    case lyrics
    /// Two fingers up or down.
    case close
    /// The same bars, beside the camera now, that move with what's playing: audio from apps.
    case sound
    /// The player's buttons: control of Music and Spotify.
    case players
    /// A photo, to be dragged up into the tray.
    case drop
    /// Three fingers, from the player to that photo.
    case pages
    /// Screenshots going into the tray by themselves: the folder macOS saves them in.
    case screenshots
    /// What comes to the notch by itself, there one after another (the user, 2026-12-23: "a page on the
    /// onboarding dedicated to live activities"), and whether it does or stays in the menu bar.
    case activities
    /// The battery running low, with its button for Low Power Mode: Glance's helper for that (the user, 2026-12-31:
    /// "the onboarding should request power control"). After the step that says where Live Activities show, as only the
    /// notch's has that button.
    case battery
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
        /// There's one, and the notch says when it's low.
        var battery = true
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
            case .battery: room.battery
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
        case .battery: [.power]
        case .open, .songs, .close, .lyrics, .drop, .pages, .activities, .ready: []
        }
    }

    /// Something to do once it's asked for: the rest only show what was allowed at work.
    var hasLesson: Bool { ![.sound, .players, .screenshots, .battery].contains(self) }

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
            players: !TourWords.players.isEmpty, tray: Tray.isOn, screenshots: Tray.keepsScreenshots,
            battery: BatteryWatch.read() != nil && defaults.bool(forKey: Preferences.activityLowBattery))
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
    /// Those it names, for the picture.
    let ways: [TourWay]

    /// `page`: the one the notch is open to. `inMenuBar`: Live Activities are, and not in the notch.
    @MainActor
    init(_ step: TourStep, page: NotchPage = .player, inMenuBar: Bool = false) {
        ways = TourWay.all(for: step, page: page)
        switch step {
        case .open:
            title = String(localized: "Open the player")
            let click = Opening.current.onClick
            if let keys = TourWay.combo(for: .player)?.symbols {
                text = click ? String(localized: "Click the notch or press \(keys).") : String(localized: "Point at the notch or press \(keys).")
            } else {
                text = click ? String(localized: "Click the notch.") : String(localized: "Point at the notch.")
            }
        case .songs:
            title = String(localized: "Change songs")
            text = String(localized: "Swipe left or right with two fingers, or click the player's buttons.")
        case .close:
            // By the page that's open: its shortcut closes the notch only from there (the user, 2026-12-27: "cmd option 1 doesnt
            // close the notch, it closes the player").
            title = page == .tray ? String(localized: "Close the tray") : String(localized: "Close the player")
            let down = NotchGesture.towardClosed > 0
            if let keys = TourWay.combo(for: page)?.symbols {
                text =
                    down
                    ? String(localized: "Swipe down with two fingers, click outside it or press \(keys).")
                    : String(localized: "Swipe up with two fingers, click outside it or press \(keys).")
            } else {
                text =
                    down ? String(localized: "Swipe down with two fingers or click outside it.") : String(localized: "Swipe up with two fingers or click outside it.")
            }
        case .sound:
            title = String(localized: "Bring the bars to life")
            text = String(localized: "To move them with your music, Glance listens to the app that's playing. Nothing is recorded.")
        case .lyrics:
            title = String(localized: "Show the lyrics")
            text = String(localized: "Click the bars in the player.")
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
        case .pages:
            title = String(localized: "Find the photo")
            let right = NotchGesture.towardTray > 0
            if let (tray, player) = TourWay.thereAndBack.map({ ($0.symbols, $1.symbols) }) {
                text =
                    right
                    ? String(localized: "Swipe right with three fingers, or two while holding Shift, or press \(tray). \(player) goes back to the player.")
                    : String(localized: "Swipe left with three fingers, or two while holding Shift, or press \(tray). \(player) goes back to the player.")
            } else {
                text =
                    right
                    ? String(localized: "Swipe right with three fingers, or two while holding Shift.")
                    : String(localized: "Swipe left with three fingers, or two while holding Shift.")
            }
        case .activities:
            title = inMenuBar ? String(localized: "In the menu bar") : String(localized: "In the notch")
            text = String(localized: "Calls, timers, recordings and more show up here.")
        case .battery:
            title = String(
                localized: "Turn on Low Power Mode (tour)", defaultValue: "Turn on Low Power Mode",
                comment: "The title of the welcome tour's step for it, on one line: only the mode's name where the whole is too long")
            text = String(localized: "To do it from the notch when your battery is low, turn on Glance in System Settings.")
        case .ready:
            title = String(localized: "You're all set")
            text = String(localized: "Settings are in the menu bar.")
        }
    }

    /// The same step, with its swipe made somewhere else.
    init(missed words: TourWords) {
        ways = []
        title = words.title
        text = String(localized: "Move the pointer onto the notch first.")
    }

    /// Everything the steps can say on this Mac.
    @MainActor static var steps: [TourWords] {
        let said = TourStep.allCases.flatMap { [TourWords($0), TourWords($0, page: .tray), TourWords($0, inMenuBar: true)] }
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
    var read: (Permissions, Permissions.Permission) -> Permissions.State
    var ask: (Permissions, Permissions.Permission) -> Void

    static let real = TourAccess { permissions, permission in
        switch permission {
        case .audio: permissions.audio
        // Two questions, the second just after the first.
        case .music: permissions.musicControl == .granted ? MusicLibraryAccess.answer : permissions.musicControl
        case .spotify: permissions.spotify
        case .spotifyControl: permissions.spotifyControl
        case .accessibility: permissions.accessibility
        case .captures: permissions.captures
        case .screen: permissions.screen
        case .power: permissions.powerControl
        }
    } ask: { permissions, permission in
        permissions.allow(permission)
    }

    /// What a step still has to ask for, an app that isn't on this Mac aside.
    func missing(at step: TourStep, _ permissions: Permissions) -> [Permissions.Permission] {
        step.asksFirst.filter { ![.granted, .notInstalled].contains(read(permissions, $0)) }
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
    /// The step says why it needs something, until all of it is allowed (the user, 2026-12-26: "it should always be
    /// required to accept each permission").
    @Published private(set) var asking = false
    /// macOS is asking, or System Settings is open for it.
    @Published private(set) var asked = false
    /// Its dialog is behind another app's window: Allow brings it back.
    @Published private(set) var covered: PermissionDialog?
    /// The one asked for last at this step: it can be allowed any time after, in System Settings too.
    @Published private(set) var current: Permissions.Permission?
    private var seen = false
    /// Since when no dialog has been up, the asking itself at the latest.
    private var clear = Date.distantPast

    /// Nothing goes on until macOS's question is answered (the user, 2026-12-22).
    var locked: Bool { asking && asked && covered == nil }

    func arrive(at step: TourStep, _ permissions: Permissions) {
        self.step = step
        (done, missed, asked, covered, current) = (false, false, false, nil, nil)
        asking = !access.missing(at: step, permissions).isEmpty
    }

    /// Asks for the first that's missing, or with none left, goes on to what they're for.
    func goOn(_ permissions: Permissions, now: Date = .now) {
        guard asking, !locked else { return }
        (asked, covered, seen, clear) = (false, nil, false, now)
        current = access.missing(at: step, permissions).first
        guard let current else { return asking = false }
        asked = true
        access.ask(permissions, current)
    }

    /// The dialog to bring back rather than ask again.
    var hidden: PermissionDialog? { asked ? covered : nil }

    /// Looks again at whether macOS is still asking, and what was answered. Whether to go on by itself.
    func look(_ permissions: Permissions, dialogs: [PermissionDialog], now: Date = .now) -> Bool {
        guard asking else { return false }
        // Allowed from elsewhere, it needs no asking.
        guard let current else { return access.missing(at: step, permissions).isEmpty }
        // Accessibility's, for something else, isn't this one's.
        let mine = dialogs.first { !$0.accessibility }, hides = mine?.covered == true ? mine : nil
        if covered != hides { covered = hides }
        guard mine == nil else {
            // However late it came.
            if !asked { asked = true }
            (seen, clear) = (true, now)
            return false
        }
        let quiet = now.timeIntervalSince(clear)
        switch access.read(permissions, current) {
        // The next question comes as soon as this one's gone (the user, 2026-12-24: "the spotify prompt takes more
        // time to show than the others").
        case .granted, .notInstalled:
            if quiet > 0.2 {
                asked = false
                return true
            }
        // Turned down, it's still needed: Allow is there again, which has macOS forget that and ask anew. One turned
        // down before is forgotten first, and with no question seen, its list may be about to open (see
        // `PermissionList`).
        case .denied where seen: if asked, quiet > 0.2 { asked = false }
        // Nor is a question that never came waited for forever, as with an app that doesn't open.
        case .denied, .notDetermined: if asked, quiet > (seen ? 3 : 8) { asked = false }
        }
        return false
    }
}
