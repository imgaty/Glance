//
//  TourLessonsTests.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// Each lesson of the welcome tour done every way there is, on a notch of the test's own: what it's told by its
/// window is handed to it here, never posted to the Mac.
@Suite("Every way through a lesson", .serialized)
@MainActor
struct TourLessonsTests {
    @MainActor private struct Tour {
        let lessons: TourLessons
        let notch: NotchController
        let panel: NotchPanel
        /// On the closed notch, in its middle.
        let middle: CGPoint
        var isOpen: Bool { notch.model.state == .open }
        var isDone: Bool { lessons.progress.done }

        func end() {
            lessons.end()
            notch.tearDown()
        }
    }

    /// The tour at a step, with all macOS asks about allowed.
    private func tour(at step: TourStep) async throws -> Tour {
        _ = NSApplication.shared
        Preferences.registerDefaults()
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let access = TourAccess(dialogs: { [] }, read: { _, _ in .granted }, ask: { _, _ in })
        let lessons = TourLessons(permissions: Permissions(), access: access, tray: .empty(), dragged: {}, ended: {})
        let notch = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: lessons.song, touring: true))
        let panel = try #require(NSApp.windows.compactMap { $0 as? NotchPanel }.first { !before.contains(ObjectIdentifier($0)) && $0.contentView is NotchEventView })
        // Behind the wallpaper, and taking nothing from the real pointer.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        panel.ignoresMouseEvents = true
        lessons.start()
        lessons.take(notch)
        try #require(lessons.steps.contains(step))
        while lessons.progress.step != step { lessons.goOn() }
        let tour = Tour(
            lessons: lessons, notch: notch, panel: panel, middle: CGPoint(x: NotchController.resting(on: screen).centerX, y: screen.frame.maxY - 8))
        if step != .open { try await settle("Not open for the lesson") { tour.isOpen } }
        // Whatever the steps before it left on its way.
        try await Task.sleep(for: .milliseconds(100))
        #expect(!tour.isDone)
        return tour
    }

    /// Two fingers, or with Shift held.
    /// `away`: with the pointer there, off the notch. Whether they'd count where they are.
    @discardableResult
    private func swipe(_ tour: Tour, dx: Int32 = 0, dy: Int32 = 0, shift: Bool = false, away: CGPoint? = nil) throws -> Bool {
        var counts = true
        for (phase, times) in [(1, 1), (2, 8), (4, 1)] {
            for _ in 0..<times {
                let moves: Int32 = phase == 2 ? 1 : 0
                let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy * moves, wheel2: dx * moves, wheel3: 0))
                event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase))
                event.flags = shift ? .maskShift : []
                let scroll = try #require(NSEvent(cgEvent: event))
                if let away { counts = tour.lessons.scrolled(scroll, at: away) && counts } else { tour.panel.onScroll?(scroll) }
            }
        }
        return counts
    }

    /// Toward the page on the right, as a page follows the fingers.
    private var onward: Int32 { NotchController.readsRightToLeft ? 12 : -12 }

    @Test("The notch is opened with a click or either of its shortcuts")
    func opens() async throws {
        let ways: [(Tour) -> Void] = [
            {
                ($0.panel.contentView as? NotchEventView)?.onMouseDown?($0.middle)
                ($0.panel.contentView as? NotchEventView)?.onMouseUp?($0.middle)
            },
            { $0.notch.toggleFromKeyboard(.player) }, { $0.notch.toggleFromKeyboard(.tray) },
        ]
        for (index, way) in ways.enumerated() {
            let tour = try await tour(at: .open)
            // Its song has just come to it.
            try await settle("Not at rest") { tour.notch.model.activityTransitionTask == nil && !tour.notch.model.activityControlsHidden }
            way(tour)
            try await settle("Way \(index) didn't count") { tour.isDone }
            tour.end()
        }
    }

    @Test("A song is changed with two fingers or with the player's own buttons, and not by one coming to its end")
    func songs() async throws {
        let ways: [(Tour) throws -> Void] = [
            { try swipe($0, dx: 12) }, { try swipe($0, dx: -12) }, { $0.lessons.song.next() }, { $0.lessons.song.previous() },
        ]
        for (index, way) in ways.enumerated() {
            let tour = try await tour(at: .songs)
            tour.lessons.song.play(listed: tour.lessons.song.listed + 1)
            try await Task.sleep(for: .milliseconds(100))
            #expect(!tour.isDone)
            try way(tour)
            try await settle("Way \(index) didn't count") { tour.isDone }
            tour.end()
        }
    }

    @Test("The notch is closed with two fingers, its shortcut or a click outside it, but not one on the tour's card, nor in another lesson")
    func closes() async throws {
        let up: Int32 = 12
        let ways: [(Tour) throws -> Void] = [
            { try swipe($0, dy: up) }, { $0.notch.toggleFromKeyboard(.player) }, { $0.notch.clicked(outsideAt: CGPoint(x: $0.middle.x, y: $0.middle.y - 600)) },
        ]
        for (index, way) in ways.enumerated() {
            let tour = try await tour(at: .close), below = CGPoint(x: tour.middle.x, y: tour.middle.y - 300)
            tour.notch.clicked(inGlance: TourPanel(frame: CGRect(x: 0, y: 0, width: 100, height: 100), content: NSView()), at: below)
            #expect(tour.isOpen && !tour.isDone)
            try way(tour)
            try await settle("Way \(index) didn't count") { tour.isDone && !tour.isOpen }
            tour.end()
        }
        let tour = try await tour(at: .songs)
        tour.notch.clicked(outsideAt: CGPoint(x: tour.middle.x, y: tour.middle.y - 600))
        #expect(tour.isOpen)
        tour.end()
    }

    @Test("The tray is come to with three fingers, Shift and two, or its shortcut, whether the notch is open or shut")
    func pages() async throws {
        let along: CGFloat = NotchController.scrollsNaturally != NotchController.readsRightToLeft ? 0.05 : -0.05
        let ways: [(Tour) throws -> Void] = [
            { tour in
                tour.notch.swipe(.began)
                for _ in 0..<4 { tour.notch.swipe(.moved(along)) }
                tour.notch.swipe(.ended(flick: nil))
            },
            { try swipe($0, dx: onward, shift: true) }, { $0.notch.toggleFromKeyboard(.tray) },
            {
                $0.notch.closeAfterLesson()
                $0.notch.toggleFromKeyboard(.tray)
            },
        ]
        for (index, way) in ways.enumerated() {
            let tour = try await tour(at: .pages)
            #expect(tour.notch.model.page == .player)
            try way(tour)
            try await settle("Way \(index) didn't count") { tour.isDone && tour.notch.model.page == .tray }
            tour.end()
        }
    }

    @Test("Fingers count with the pointer anywhere on the display, the way each lesson teaches them and no other, whatever its picture shows")
    func fingersAnywhere() async throws {
        let display = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main).frame
        let places = [CGPoint(x: display.midX, y: display.maxY - 320), CGPoint(x: display.minX + 30, y: display.minY + 30)]
        for place in places {
            let songs = try await tour(at: .songs)
            #expect(try swipe(songs, dy: 12, away: place))
            #expect(songs.isOpen && !songs.isDone)
            #expect(try swipe(songs, dx: 12, away: place))
            try await settle("No other song") { songs.isDone }
            songs.end()

            let closes = try await tour(at: .close)
            #expect(try swipe(closes, dx: 12, away: place))
            #expect(closes.isOpen && !closes.isDone)
            #expect(try swipe(closes, dy: 12, away: place))
            try await settle("Never closed") { closes.isDone && !closes.isOpen }
            closes.end()

            let pages = try await tour(at: .pages)
            #expect(try swipe(pages, dx: onward, away: place))
            #expect(pages.notch.model.page == .player && !pages.isDone)
            #expect(pages.notch.takesSwipe(at: place))
            #expect(try swipe(pages, dx: onward, shift: true, away: place))
            try await settle("Never got to the tray") { pages.isDone && pages.notch.model.page == .tray }
            pages.end()
        }
        // On another display they're that one's, and in any other lesson only the notch has them.
        let pages = try await tour(at: .pages)
        #expect(try !swipe(pages, dx: onward, shift: true, away: CGPoint(x: display.maxX + 5000, y: 0)))
        #expect(!pages.notch.takesSwipe(at: CGPoint(x: display.maxX + 5000, y: 0)))
        pages.end()
        let lyrics = try await tour(at: .lyrics)
        #expect(!lyrics.notch.takesSwipe(at: places[0]))
        #expect(try !swipe(lyrics, dy: 12, away: places[0]))
        #expect(lyrics.isOpen)
        lyrics.end()
    }

    @Test("The tour opening the notch again by itself is no way to the tray, not even with its song paused and gone from the closed notch")
    func opensOnThePlayer() async throws {
        let tour = try await tour(at: .pages)
        defer { tour.end() }
        tour.lessons.song.togglePlayPause()
        try await settle("Its song stayed") { !tour.notch.model.activity }
        for _ in 0..<2 {
            tour.notch.toggleFromKeyboard(.player)
            try await settle("Never closed") { !tour.isOpen }
            try await settle("Never opened again") { tour.isOpen }
            #expect(tour.notch.model.page == .player && !tour.isDone)
        }
    }

    @Test("The arrow goes back a step, with the notch as that one needs it, past what has nothing left to show, and isn't there on the first")
    func goesBack() async throws {
        let tour = try await tour(at: .lyrics)
        defer { tour.end() }
        // All is allowed here, so the bars' step, which only asks, isn't among them.
        #expect(tour.lessons.canGoBack && !tour.lessons.steps.contains(.sound))
        let before = Array(tour.lessons.steps.prefix { $0 != .lyrics }.reversed())
        #expect(before.last == .open)
        for step in before {
            tour.lessons.goBack()
            #expect(tour.lessons.progress.step == step && !tour.isDone)
            try await settle("The notch isn't as \(step) needs it") { tour.isOpen == (step != .open) }
        }
        #expect(!tour.lessons.canGoBack)
        tour.lessons.goBack()
        #expect(tour.lessons.progress.step == .open)
        tour.lessons.goOn()
        #expect(tour.lessons.canGoBack)
    }

    @Test("Skip goes on to the very next step, and nothing goes past what macOS has to allow")
    func skipsOneStep() async throws {
        _ = NSApplication.shared
        Preferences.registerDefaults()
        var allowed: Set<Permissions.Permission> = []
        let access = TourAccess(dialogs: { [] }, read: { allowed.contains($1) ? .granted : .notDetermined }, ask: { _, _ in })
        let lessons = TourLessons(permissions: Permissions(), access: access, tray: .empty(), dragged: {}, ended: {})
        lessons.start()
        defer { lessons.end() }
        let steps = TourStep.all(.here)
        #expect(lessons.steps == steps && steps.contains { !$0.asksFirst.isEmpty })
        for (step, next) in zip(steps, steps.dropFirst()) {
            #expect(lessons.progress.step == step && lessons.progress.asking == !step.asksFirst.isEmpty)
            if lessons.progress.asking {
                lessons.goOn()
                #expect(lessons.progress.step == step)
                allowed.formUnion(step.asksFirst)
                #expect(lessons.progress.look(lessons.permissions, dialogs: []))
                lessons.progress.goOn(lessons.permissions)
            }
            lessons.goOn()
            #expect(lessons.progress.step == next)
        }
        // What was skipped can be come back to, one at a time as well.
        for step in steps.dropLast().reversed() where step.hasLesson {
            lessons.goBack()
            #expect(lessons.progress.step == step)
        }
    }

    @Test("Power control is asked for only with Live Activities in the notch, which is where the battery's button is")
    func batteryInNotch() throws {
        Preferences.registerDefaults()
        try #require(LiveActivityPlace.current() == .notch)
        let access = TourAccess(dialogs: { [] }, read: { _, _ in .notDetermined }, ask: { _, _ in })
        let lessons = TourLessons(permissions: Permissions(), access: access, tray: .empty(), dragged: {}, ended: {})
        lessons.start()
        defer {
            lessons.end()
            LiveActivityPlace.choose(.notch)
        }
        let steps = lessons.steps
        #expect(steps.contains(.battery) == (BatteryWatch.read() != nil))
        lessons.choose(.menuBar)
        #expect(lessons.steps == steps.filter { $0 != .battery })
        lessons.choose(.notch)
        #expect(lessons.steps == steps)
    }

    @Test("Each Live Activity lights in the color it has on the notch, and never in that of one next to it")
    func colors() {
        let kinds = TourRound.activities, all = kinds.map { TourActivities.color(of: $0) }, wide = TourActivities.columns
        #expect(TourActivities.color(of: .recognition) == ShazamLook.blue && TourActivities.color(of: .stopwatch) == TimerLayout.ink)
        for one in kinds.indices {
            for next in kinds.indices where next > one && next / wide - one / wide < 2 && abs(next % wide - one % wide) < 2 {
                #expect(all[one] != all[next], "\(kinds[one]) and \(kinds[next])")
            }
        }
    }
}
