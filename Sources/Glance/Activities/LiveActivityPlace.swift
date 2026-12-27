//
//  LiveActivityPlace.swift
//  Glance
//
//  Created by Gaty on 19/11/2026.
//

import Foundation

/// Where all Live Activities show: the notch, macOS's menu bar, none in the notch, not even the
/// song's, or each where the user picks (the user, 2026-12-03: "either ALL on the notch or NONE on
/// the notch... or custom, the user can pick which show where", named "show all in: notch,
/// menubar, custom"). Any that don't show in the notch, macOS shows as it does without Glance: in
/// the menu bar, or as its own banner. The choice works by each kind's own switch, which everything
/// reads where it always did: Notch turns every one on, Menu Bar every one off, and Custom puts back
/// the user's own (see `choose`). With Custom, a kind can also be hidden: off as for the menu bar, with
/// macOS's own kept out of sight as for the notch (see `KindPlace`).
enum LiveActivityPlace: String, CaseIterable, Identifiable {
    case notch, menuBar, custom

    var id: Self { self }

    /// Whether macOS's menu bar has Live Activities of the Mac's own, as from macOS 27.3. Before, one the notch
    /// doesn't show is said as macOS always did, if at all, and there's no such place to choose.
    static let hasMenuBar = if #available(macOS 27.3, *) { true } else { false }

    var title: String { title(hasMenuBar: Self.hasMenuBar) }

    func title(hasMenuBar: Bool) -> String {
        switch self {
        case .notch: String(localized: "Notch")
        case .menuBar: hasMenuBar ? String(localized: "Menu Bar") : String(localized: "Off")
        case .custom: String(localized: "Custom")
        }
    }

    /// Every kind's switch: what `Notch` turns on, `Menu Bar` off, and `Custom` leaves to the user.
    static var switches: [String] { [Preferences.liveActivity] + ActivitiesPage.previews.map(\.key) }
    /// The user's own switches, kept apart for `Custom` while another choice holds.
    static let customKey = "liveActivityCustom"
    /// The switches of the kinds that show nowhere with `Custom` chosen, comma separated: each is off.
    static let hiddenKey = "liveActivityHidden"

    /// Makes the choice: saves it and sets every kind's switch to match, at once.
    static func choose(_ place: LiveActivityPlace, in defaults: UserDefaults = .standard) {
        defaults.set(place.rawValue, forKey: Preferences.liveActivityPlace)
        apply(in: defaults)
    }

    /// Sets every kind's switch to what the choice says, should something else have changed one.
    static func apply(in defaults: UserDefaults = .standard) {
        let place = current(in: defaults)
        let custom = defaults.dictionary(forKey: customKey) as? [String: Bool] ?? [:]
        for key in switches {
            let on: Bool
            switch place {
            case .notch: on = true
            case .menuBar: on = false
            case .custom: on = custom[key] ?? true
            }
            if defaults.object(forKey: key) as? Bool != on { defaults.set(on, forKey: key) }
        }
    }

    /// Where a kind is to show with `Custom` chosen, by its switches: kept for when Custom is chosen
    /// again. Everything follows each of these at once, so what's to be hidden is said first, and what no
    /// longer is last: macOS's own never comes for a moment in between.
    static func setCustom(_ place: KindPlace, for keys: [String], in defaults: UserDefaults = .standard) {
        let hidden = hidden(defaults.string(forKey: hiddenKey) ?? "").filter { !keys.contains($0) } + (place == .hide ? keys : [])
        func saveHidden() { defaults.set(hidden.joined(separator: ","), forKey: hiddenKey) }
        if place == .hide { saveHidden() }
        var custom = defaults.dictionary(forKey: customKey) as? [String: Bool] ?? [:]
        for key in keys {
            custom[key] = place == .notch
            defaults.set(place == .notch, forKey: key)
        }
        defaults.set(custom, forKey: customKey)
        if place != .hide { saveHidden() }
    }

    /// Where a kind shows with `Custom` chosen, by its switches: the notch while any of them is on.
    static func custom(_ keys: [String], in defaults: UserDefaults = .standard) -> KindPlace {
        keys.contains { defaults.bool(forKey: $0) } ? .notch : keys.contains { hides($0, in: defaults) } ? .hide : .menuBar
    }

    /// The switches of the kinds hidden, as they're saved.
    static func hidden(_ saved: String) -> [String] { saved.split(separator: ",").map(String.init) }

    /// Whether a kind shows nowhere, by its switch's key: nothing of it in the notch, nor macOS's own.
    static func hides(_ key: String, in defaults: UserDefaults = .standard) -> Bool {
        current(in: defaults) == .custom && hidden(defaults.string(forKey: hiddenKey) ?? "").contains(key)
    }

    /// Whether macOS's own of a kind is kept out of sight, by its switch's key: the notch shows it, or
    /// nothing is to.
    static func silences(_ key: String, in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key) || hides(key, in: defaults)
    }

    // MARK: As one switch, in the welcome tour

    /// All of them in the notch, or, turned off, left to macOS in the menu bar. Turned back on, those
    /// turned off by themselves stay off.
    static func turn(on: Bool, in defaults: UserDefaults = .standard) {
        // With `Notch` chosen, every one is on, whatever `Custom` once had.
        if current(in: defaults) == .notch { for key in [customKey, hiddenKey] { defaults.removeObject(forKey: key) } }
        choose(!on ? .menuBar : switches.allSatisfy { isOn([$0], in: defaults) } ? .notch : .custom, in: defaults)
    }

    /// Whether a kind is on, or would be with them all turned back on.
    static func isOn(_ keys: [String], in defaults: UserDefaults = .standard) -> Bool {
        guard current(in: defaults) != .notch else { return true }
        let custom = defaults.dictionary(forKey: customKey) as? [String: Bool] ?? [:]
        return keys.contains { custom[$0] ?? true }
    }

    static func current(in defaults: UserDefaults = .standard) -> LiveActivityPlace {
        defaults.string(forKey: Preferences.liveActivityPlace).flatMap(Self.init(rawValue:)) ?? .notch
    }

    /// Whether the choice lets the notch show a kind of activity, by its switch's key: its own
    /// switch, read beside this, says the rest, as the choice sets it.
    static func allows(_ key: String, in defaults: UserDefaults = .standard) -> Bool { current(in: defaults) != .menuBar }

    /// Whether shortcuts' runs, all started outside Glance, show in the notch.
    static func allowsShortcutsElsewhere(in defaults: UserDefaults = .standard) -> Bool { current(in: defaults) != .menuBar }

    /// Whether song searches begun outside Glance, from Control Center, Siri or another app, show in
    /// the notch, as shortcuts run elsewhere do.
    static func allowsRecognitionsElsewhere(in defaults: UserDefaults = .standard) -> Bool { current(in: defaults) != .menuBar }
}

/// Where one kind shows with `Custom` chosen: in either place, or in neither, with nothing said of it either
/// (the user, 2026-12-27: "add another that is just hide so it never shows nor alerts the user in anyway").
enum KindPlace: CaseIterable, Identifiable {
    case notch, menuBar, hide

    var id: Self { self }

    var title: String {
        switch self {
        case .notch: LiveActivityPlace.notch.title
        case .menuBar: LiveActivityPlace.menuBar.title
        case .hide: String(localized: "Hide")
        }
    }
}
