//
//  TourLessons.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import Combine

/// Has each step of the welcome tour done at the notch: opens or closes it for the step, hears what's done
/// on it, and goes on from there by itself.
@MainActor
final class TourLessons {
    let progress = TourProgress()
    /// The notch plays it while the tour is on, so nothing done in a lesson changes what the Mac plays.
    let song = NowPlaying.playlist(FeaturedSong.playlist)
    let permissions: Permissions
    /// The photo is being dragged: the notches look where it is.
    let dragged: () -> Void
    private let ended: () -> Void
    private(set) var steps: [TourStep] = []
    private var notch: NotchController?
    private var watches: Set<AnyCancellable> = []
    /// What comes next, by itself: the next step, or the notch open again for the one that's on.
    private var next: Task<Void, Never>?
    private var hops: Task<Void, Never>?
    /// The photo to drag, until the tour ends.
    private(set) lazy var photo: URL? = {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        return Tray.photo(in: Self.folder)
    }()
    private static let folder = FileManager.default.temporaryDirectory.appending(path: "Glance Tour")
    /// The Live Activities, one after another.
    let round = TourRound()
    /// The place for them the pointer is on, on the card.
    private var pointed: LiveActivityPlace?
    private var pointing: Task<Void, Never>?
    /// What the tray has kept it as, remembered should Glance quit before the tour ends.
    private var kept: Set<UUID> {
        get { Set((UserDefaults.standard.stringArray(forKey: Self.keptKey) ?? []).compactMap(UUID.init)) }
        set { UserDefaults.standard.set(newValue.isEmpty ? nil : newValue.map(\.uuidString), forKey: Self.keptKey) }
    }
    static let keptKey = "tourPhotos"

    init(permissions: Permissions, access: TourAccess, dragged: @escaping () -> Void, ended: @escaping () -> Void) {
        self.permissions = permissions
        self.dragged = dragged
        self.ended = ended
        progress.access = access
    }

    // MARK: From one step to the next

    func start() {
        tidy()
        // What's allowed already isn't asked for, and has nothing else to show.
        steps = TourStep.all(.here).filter { $0.hasLesson || !progress.access.missing(at: $0, permissions).isEmpty }
        if let first = steps.first { arrive(at: first) }
    }

    /// The tour's notch is there, or another one, as its display changed.
    func take(_ notch: NotchController) {
        self.notch = notch
        watches = []
        notch.made = { [weak self] in self?.made($0) }
        notch.model.$opened.dropFirst().sink { [weak self] open in
            // Once it's open, or shut: it's told just before.
            Task { self?.turned(open: open) }
        }.store(in: &watches)
        Tray.shared.$items.dropFirst().sink { [weak self] items in Task { self?.look(in: items) } }.store(in: &watches)
        if !steps.isEmpty { ready() }
    }

    private func arrive(at step: TourStep) {
        progress.arrive(at: step, permissions)
        song.isUnheard = progress.access.read(permissions, .audio) != .granted
        ready()
        say()
    }

    /// The notch as the step needs it.
    private func ready() {
        next?.cancel()
        hops?.cancel()
        pointing?.cancel()
        pointed = nil
        // With none to be shown there, its song doesn't come back to it either.
        notch?.rehearses = progress.step == .activities || progress.step == .ready && LiveActivityPlace.current() == .menuBar
        if progress.step == .activities { playActivities() } else { round.stop() }
        switch progress.step {
        case .songs, .close: open()
        case .pages where !progress.asking: open()
        case .open: invite()
        case .sound, .players, .drop, .screenshots, .pages, .activities, .ready: notch?.closeAfterLesson()
        }
    }

    /// Where they're pointed at, or else where they're set to show.
    private func playActivities() {
        guard progress.step == .activities, let notch else { return }
        round.play(on: notch.model, song: song, inMenuBar: (pointed ?? .current()) == .menuBar)
    }

    /// The pointer came onto one of their two places on the card, or left it: they go there to be seen, and
    /// back.
    func point(at place: LiveActivityPlace, _ isOn: Bool) {
        if isOn { pointed = place } else if pointed == place { pointed = nil }
        pointing?.cancel()
        pointing = Task {
            // Not for one only passed over on the way to the other.
            try? await Task.sleep(for: .seconds(0.12))
            guard !Task.isCancelled else { return }
            playActivities()
        }
    }

    /// Picked: in the notch, or left to macOS in the menu bar.
    func choose(_ place: LiveActivityPlace) {
        LiveActivityPlace.turn(on: place != .menuBar)
        pointing?.cancel()
        pointed = nil
        playActivities()
        did()
    }

    private func open(after wait: Double = 0) {
        guard wait > 0 else {
            notch?.open(forLesson: .player)
            return
        }
        next = Task {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            open()
        }
    }

    /// Hops now and then, to be found.
    private func invite() {
        hops = Task {
            while true {
                try? await Task.sleep(for: .seconds(2.6))
                guard !Task.isCancelled else { return }
                notch?.hop()
            }
        }
    }

    /// Past this one, whether or not it was done.
    func skip() { goOn() }

    private func goOn() {
        next?.cancel()
        guard let place = steps.firstIndex(of: progress.step), steps.indices.contains(place + 1) else { return end() }
        arrive(at: steps[place + 1])
    }

    private func goOn(after wait: Double) {
        next?.cancel()
        next = Task {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            goOn()
        }
    }

    /// Done with, from the last step or before.
    func end() {
        next?.cancel()
        hops?.cancel()
        pointing?.cancel()
        round.stop()
        watches = []
        notch?.made = nil
        steps = []
        ended()
    }

    /// Nothing of the lessons is left in the tray.
    func tidy() {
        if !kept.isEmpty { Tray.shared.remove(kept) }
        kept = []
        try? FileManager.default.removeItem(at: Self.folder)
    }

    // MARK: What's done at the notch

    /// How long what was done stays in sight before the next step.
    private static let look = 1.3

    private func did() {
        guard !progress.done else { return }
        hops?.cancel()
        (progress.done, progress.missed) = (true, false)
        goOn(after: Self.look)
    }

    private func turned(open isOpen: Bool) {
        guard let notch, (notch.model.state == .open) == isOpen, !steps.isEmpty else { return }
        switch progress.step {
        case .open where isOpen: did()
        case .close where !isOpen: did()
        // Closed before the lesson was done in it.
        case .songs where !isOpen, .pages where !isOpen && !progress.asking:
            if !progress.done { open(after: 0.7) }
        default: break
        }
    }

    private func made(_ gesture: NotchGesture) {
        switch (gesture, progress.step) {
        case (.songs, .songs), (.close, .close): did()
        case (.tools, .pages) where !progress.asking && notch?.model.page == .tray: did()
        default: break
        }
    }

    private func look(in items: [TrayItem]) {
        guard let name = photo?.lastPathComponent, progress.step == .drop, let new = items.first(where: { $0.names == [name] && !kept.contains($0.id) }) else { return }
        kept.insert(new.id)
        did()
    }

    /// Fingers went across somewhere else than on the notch, or between desktops.
    func missed() {
        guard [.songs, .close, .pages].contains(progress.step), !progress.asking, !progress.done, !progress.missed else { return }
        progress.missed = true
        notch?.hop()
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            progress.missed = false
        }
    }

    func covers(_ point: CGPoint) -> Bool { notch?.covers(point) == true }

    // MARK: What macOS has to allow

    /// Has macOS ask, or, with its question lost behind another window, brings that back.
    func ask() {
        if let dialog = progress.fetch() { return OnboardingWindowController.bringForward(dialog) }
        progress.goOn(permissions)
        settle()
    }

    /// Whether macOS is still asking, and what was answered.
    func look(_ dialogs: [PermissionDialog]) {
        guard progress.look(permissions, dialogs: dialogs) else { return }
        progress.asked ? progress.answered(permissions) : progress.show()
        settle()
    }

    /// Answered: on to what it was for.
    private func settle() {
        guard !progress.asking else { return }
        let step = progress.step
        song.isUnheard = progress.access.read(permissions, .audio) != .granted
        guard !step.hasLesson else {
            ready()
            return say()
        }
        // Turned down, there's nothing to show for it.
        guard step.asksFirst.contains(where: { progress.access.read(permissions, $0) == .granted }) else { return goOn() }
        progress.done = true
        goOn(after: Self.look * 1.4)
    }

    /// Read out by VoiceOver, which stays wherever it was.
    private func say() {
        let words = TourWords(progress.step, asking: progress.asking, allowed: progress.access.read(permissions, .accessibility) == .granted)
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: "\(words.title). \(words.text)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
