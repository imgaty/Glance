//
//  ActivityDisplay.swift
//  Glance
//
//  Created by Gaty on 15/12/2026.
//

import Combine
import Foundation

/// With several displays, which one's notch shows what comes and goes: the one in focus as it comes,
/// where it stays until it's over, whatever display is in focus by then. What goes on for long, as
/// music, a timer, an alarm, a call or a recording, shows on every one (the user, 2026-12-15).
@MainActor
final class ActivityDisplay {
    static let shared = ActivityDisplay()

    /// What comes and goes among the activities beside the camera; what's announced has a place of its
    /// own (see `NotchAlert.display`). A call and a recording go on for long, but a call ringing and
    /// what came of a recording don't.
    enum Passing: Hashable { case airdrop, recognition, shortcut, ringing, recordingResult }

    /// The displays with a notch, by their identifiers (see `NSScreen.notchID`), the main one first.
    let notches = CurrentValueSubject<[String], Never>([])
    /// The display in focus, and whether a display's notch is in sight, from the notches.
    var focused: () -> String? = { nil }
    var inSight: (String) -> Bool = { _ in true }

    private var places: [Passing: (id: AnyHashable, display: String)] = [:]

    /// Where something that comes now shows; nil with no notch to show it.
    func current() -> String? { Self.choose(focused: focused(), among: notches.value, inSight: inSight) }

    /// The display in focus, if its notch is in sight; otherwise the first whose is, since what comes
    /// would go unseen where there's no notch, or where a full-screen app hides it.
    nonisolated static func choose(focused: String?, among notches: [String], inSight: (String) -> Bool) -> String? {
        let focused = focused.flatMap { notches.contains($0) ? $0 : nil }
        if let focused, inSight(focused) { return focused }
        return notches.first(where: inSight) ?? focused ?? notches.first
    }

    /// Whether an activity shows on a display: the first notch to ask has its place chosen, which it
    /// keeps while it's the same one and that display has a notch.
    func shows(_ activity: Passing, _ id: AnyHashable = true, on display: String) -> Bool {
        guard notches.value.contains(display), let place = place(of: activity, id) else { return true }
        return place == display
    }

    /// The display an activity shows on, chosen if it's only now come; nil with no notch to show it.
    func place(of activity: Passing, _ id: AnyHashable = true) -> String? {
        if let place = places[activity], place.id == id, notches.value.contains(place.display) { return place.display }
        guard let chosen = current() else { return nil }
        places[activity] = (id, chosen)
        return chosen
    }

    /// It's over: the next one's place is chosen again.
    func ended(_ activity: Passing) { places[activity] = nil }
}
