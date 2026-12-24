//
//  TourLessons.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import Combine
import SwiftUI

/// Has each step of the welcome tour done at the notch: opens or closes it for the step, sees it done, whichever
/// way it was, and goes on from there by itself (the user, 2026-12-24: "allow to pass it also by clicking the
/// keyboard combination").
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
        song.skipped = { [weak self] in if self?.progress.step == .songs { self?.did() } }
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
        notch.model.$opened.dropFirst().sink { [weak self] open in
            // Once it's open, or shut: it's told just before.
            Task { self?.turned(open: open) }
        }.store(in: &watches)
        notch.model.$page.dropFirst().sink { [weak self] _ in Task { self?.turned() } }.store(in: &watches)
        notch.model.$lyrics.dropFirst().sink { [weak self] on in
            Task { if on, self?.progress.step == .lyrics { self?.did() } }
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
        // With none to be shown there, its song doesn't come back to it either.
        notch?.rehearses = progress.step == .activities || progress.step == .ready && LiveActivityPlace.current() == .menuBar
        notch?.closesOnClick = progress.step == .close
        if progress.step == .activities { playActivities() } else { round.stop() }
        if notch?.model.lyrics == true { withAnimation(ToolMotion.open) { notch?.model.lyrics = false } }
        switch progress.step {
        case .songs, .close, .lyrics: open()
        case .pages where !progress.asking: open()
        case .open: invite()
        case .sound, .players, .drop, .screenshots, .pages, .activities, .ready: notch?.closeAfterLesson()
        }
    }

    /// Where they're set to show.
    private func playActivities() {
        guard progress.step == .activities, let notch else { return }
        round.play(on: notch.model, song: song, inMenuBar: LiveActivityPlace.current() == .menuBar)
    }

    /// In the notch, or left to macOS in the menu bar: they go there to be seen, and the step stays, to try
    /// the other.
    func choose(_ place: LiveActivityPlace) {
        LiveActivityPlace.turn(on: place != .menuBar)
        playActivities()
        say()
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
        round.stop()
        notch?.model.lyrics = false
        watches = []
        notch?.closesOnClick = false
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
    private static let look = 0.7
    /// The words take a moment to come, and to be read.
    private static let reading = 3.2

    private func did() {
        guard !progress.done else { return }
        hops?.cancel()
        (progress.done, progress.missed) = (true, false)
        goOn(after: progress.step == .lyrics ? Self.reading : Self.look)
    }

    private func turned(open isOpen: Bool) {
        guard let notch, (notch.model.state == .open) == isOpen, !steps.isEmpty else { return }
        switch progress.step {
        case .open where isOpen: did()
        case .close where !isOpen: did()
        case .pages where isOpen: turned()
        // Closed before the lesson was done in it.
        case .songs where !isOpen, .lyrics where !isOpen, .pages where !isOpen && !progress.asking:
            if !progress.done { open(after: 0.25) }
        default: break
        }
    }

    /// To the tray, with fingers, the keyboard or something dragged there: the tour itself only opens the player.
    private func turned() {
        guard progress.step == .pages, !progress.asking, let model = notch?.model, model.state == .open, model.page == .tray else { return }
        did()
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
        let words = TourWords(
            progress.step, asking: progress.asking, allowed: progress.access.read(permissions, .accessibility) == .granted,
            inMenuBar: LiveActivityPlace.current() == .menuBar)
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: "\(words.title). \(words.text)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
