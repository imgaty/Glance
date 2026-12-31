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
    /// Where the photo goes: a test has one of its own.
    private let tray: Tray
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

    init(permissions: Permissions, access: TourAccess, tray: Tray, dragged: @escaping () -> Void, ended: @escaping () -> Void) {
        self.permissions = permissions
        self.tray = tray
        self.dragged = dragged
        self.ended = ended
        progress.access = access
        song.skipped = { [weak self] in if self?.progress.step == .songs { self?.did() } }
    }

    // MARK: From one step to the next

    func start() {
        tidy()
        plan()
        if let first = steps.first { arrive(at: first) }
    }

    /// What there is to teach. What's allowed already isn't asked for, and has nothing else to show.
    private func plan() { steps = TourStep.all(.here).filter(shows) }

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
        tray.$items.dropFirst().sink { [weak self] items in Task { self?.look(in: items) } }.store(in: &watches)
        if !steps.isEmpty { ready() }
    }

    private func arrive(at step: TourStep) {
        canGoBack = before(step) != nil
        progress.arrive(at: step, permissions)
        song.isUnheard = progress.access.read(permissions, .audio) != .granted
        if step == .pages { leavePhoto() }
        ready()
        say()
    }

    /// Skipped, the photo is in the tray all the same, for this one to have it found.
    private func leavePhoto() {
        guard let photo, !tray.items.contains(where: { kept.contains($0.id) }) else { return }
        let before = Set(tray.items.map(\.id)), board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.writeObjects([photo as NSURL])
        tray.drop(board)
        kept.formUnion(tray.items.map(\.id).filter { !before.contains($0) })
    }

    /// The notch as the step needs it.
    private func ready() {
        next?.cancel()
        hops?.cancel()
        // With none to be shown there, its song doesn't come back to it either.
        notch?.rehearses = progress.step == .activities || progress.step == .ready && LiveActivityPlace.current() == .menuBar
        notch?.closesOnClick = progress.step == .close
        notch?.lessonSwipe =
            switch progress.step {
            case .songs: .songs
            case .close: .close
            case .pages: .pages
            default: nil
            }
        if progress.step == .activities { playActivities() } else { round.stop() }
        if notch?.model.lyrics == true { withAnimation(ToolMotion.open) { notch?.model.lyrics = false } }
        switch progress.step {
        case .songs, .close, .lyrics: open()
        case .pages where !progress.asking: open()
        case .open:
            // Gone back to, it's still open.
            notch?.closeAfterLesson()
            invite()
        case .sound, .players, .drop, .screenshots, .pages, .activities, .battery, .ready: notch?.closeAfterLesson()
        }
    }

    /// Where they're set to show.
    private func playActivities() {
        guard progress.step == .activities, let notch else { return }
        round.play(on: notch.model, song: song, inMenuBar: LiveActivityPlace.current() == .menuBar)
        // Ended with its own button, it goes, and comes back.
        notch.model.endRehearsed = { [weak self] in
            self?.notch?.closeAfterLesson()
            self?.round.end()
        }
    }

    /// In the notch, or left to macOS in the menu bar: they go there to be seen, and the step stays, to try
    /// the other.
    func choose(_ place: LiveActivityPlace) {
        LiveActivityPlace.turn(on: place != .menuBar)
        // What only the notch's have is asked for with them there.
        plan()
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

    /// To the next, once all this one needs is allowed. Skip does no more than that (the user, 2026-12-26: "make skip
    /// skip only that step and skip to the next, not to the next permission").
    func goOn() {
        guard !progress.asking else { return }
        next?.cancel()
        guard let place = steps.firstIndex(of: progress.step), let after = steps[(place + 1)...].first(where: shows) else { return end() }
        arrive(at: after)
    }

    /// To the step before, whether or not it was done.
    func goBack() {
        guard !progress.locked, let before = before(progress.step) else { return }
        arrive(at: before)
    }
    /// As the step came, for the card to keep it as it goes.
    private(set) var canGoBack = false

    private func before(_ step: TourStep) -> TourStep? { steps.firstIndex(of: step).flatMap { steps[..<$0].last(where: shows) } }

    /// Once allowed, what's only asked for has nothing else to show.
    private func shows(_ step: TourStep) -> Bool { step.hasLesson || !progress.access.missing(at: step, permissions).isEmpty }

    /// Done, or allowed: its tick shows, for as long as every other's, and the next step comes.
    private func tick() {
        (progress.done, progress.missed) = (true, false)
        next?.cancel()
        next = Task {
            try? await Task.sleep(for: .seconds(Self.ticks))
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
        notch?.lessonSwipe = nil
        steps = []
        ended()
    }

    /// Nothing of the lessons is left in the tray.
    func tidy() {
        if !kept.isEmpty { tray.remove(kept) }
        kept = []
        try? FileManager.default.removeItem(at: Self.folder)
    }

    // MARK: What's done at the notch

    /// How long a step's tick shows, whatever the step was (the user, 2026-12-26: "a fixed timer ... no step should
    /// overflow it"): drawn, and seen.
    static let ticks = 1.0

    private func did() {
        guard !progress.done else { return }
        hops?.cancel()
        tick()
    }

    private func turned(open isOpen: Bool) {
        guard let notch, (notch.model.state == .open) == isOpen, !steps.isEmpty else { return }
        switch progress.step {
        case .open where isOpen: did()
        case .close where !isOpen: did()
        case .pages where isOpen: turned()
        // Closed before the lesson was done in it.
        case .songs where !isOpen, .lyrics where !isOpen, .pages where !isOpen:
            if !progress.done { open(after: 0.25) }
        default: break
        }
    }

    /// To the tray, with fingers, the keyboard or something dragged there: the tour itself only opens the player.
    private func turned() {
        guard progress.step == .pages, let model = notch?.model, model.state == .open, model.page == .tray else { return }
        did()
    }

    private func look(in items: [TrayItem]) {
        guard let name = photo?.lastPathComponent, progress.step == .drop, let new = items.first(where: { $0.names == [name] && !kept.contains($0.id) }) else { return }
        kept.insert(new.id)
        did()
    }

    /// Fingers went across on another display than the notch's, or between desktops.
    func missed() {
        guard [.songs, .close, .pages].contains(progress.step), !progress.done, !progress.missed else { return }
        progress.missed = true
        notch?.hop()
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            progress.missed = false
        }
    }

    /// Fingers somewhere else than on the notch, which hears its own. Whether they count there for this step.
    func scrolled(_ event: NSEvent, at p: CGPoint = NSEvent.mouseLocation) -> Bool { covers(p) || notch?.scrolled(awayWith: event, at: p) == true }

    private func covers(_ point: CGPoint) -> Bool { notch?.covers(point) == true }

    // MARK: What macOS has to allow

    /// Has macOS ask, or, with its question lost behind another window, brings that back.
    func ask() {
        if let dialog = progress.hidden { return OnboardingWindowController.bringForward(dialog) }
        progress.goOn(permissions)
        settle()
    }

    /// Whether macOS is still asking, and what was answered.
    func look(_ dialogs: [PermissionDialog]) {
        guard progress.look(permissions, dialogs: dialogs) else { return }
        progress.goOn(permissions)
        settle()
    }

    /// All of it allowed: on to what it was for.
    private func settle() {
        guard !progress.asking else { return }
        song.isUnheard = progress.access.read(permissions, .audio) != .granted
        tick()
    }

    /// Read out by VoiceOver, which stays wherever it was.
    private func say() {
        let words = TourWords(progress.step, page: notch?.model.page ?? .player, inMenuBar: LiveActivityPlace.current() == .menuBar)
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: "\(words.title). \(words.text)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
