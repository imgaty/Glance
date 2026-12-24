import AppKit
import SwiftUI
import Testing

@testable import Glance

@MainActor
struct OnboardingTourTests {
    // The words read which way Glance's language runs from it.
    init() { _ = NSApplication.shared }

    @Test("The first steps ask for nothing, and each permission is asked for once, at the step it's for")
    func steps() {
        let all = TourStep.all(TourStep.Room())
        #expect(all == TourStep.allCases)
        #expect(all.prefix(3).allSatisfy { $0.asksFirst.isEmpty })
        let asked = all.flatMap(\.asksFirst)
        #expect(asked == [.audio, .music, .spotifyControl, .captures, .accessibility])
        #expect(Set(all.map { TourWords($0).title }).count == all.count)
    }

    /// Answers kept by the test: nothing is asked of this Mac.
    private final class Answers {
        var states: [Permissions.Permission: Permissions.State] = [:]
        var asked: [Permissions.Permission] = []

        @MainActor func tour() -> TourProgress {
            let progress = TourProgress()
            progress.access = TourAccess(dialogs: { [] }) { [self] in
                states[$1] ?? .notDetermined
            } ask: { [self] in
                asked.append($1)
            }
            return progress
        }
    }

    @Test("Continue waits for each of macOS's dialogs, whichever way it's answered, and only then goes on")
    func waitsForAnswers() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour(), start = Date.now
        func at(_ seconds: Double, dialog: Bool) -> Bool { tour.look(permissions, dialogs: dialog ? [Self.other] : [], now: start + seconds) }
        tour.arrive(at: .players, permissions)
        #expect(tour.asking && !tour.locked && answers.asked.isEmpty)
        tour.goOn(permissions, now: start)
        #expect(answers.asked == [.music] && tour.locked)
        tour.goOn(permissions, now: start)
        #expect(answers.asked == [.music])
        #expect(!at(0.5, dialog: true) && tour.locked)
        // However long it takes.
        #expect(!at(500, dialog: true) && tour.locked)
        answers.states[.music] = .granted
        // Answered, but the next dialog may be just behind it.
        #expect(!at(500.3, dialog: false))
        #expect(!at(500.6, dialog: true) && tour.locked)
        #expect(!at(501, dialog: false))
        #expect(at(502, dialog: false))
        tour.answered(permissions)
        #expect(answers.asked == [.music, .spotifyControl] && tour.locked)
        answers.states[.spotifyControl] = .denied
        _ = tour.look(permissions, dialogs: [Self.other])
        #expect(tour.look(permissions, dialogs: [], now: .now + 1))
        tour.answered(permissions)
        #expect(!tour.asking && !tour.locked && tour.settled == [.players])
        // Turned down, it isn't asked again: its switch is there.
        tour.arrive(at: .players, permissions)
        #expect(!tour.asking)
    }

    @Test("Accessibility's dialog closed is an answer, and turning it on goes on by itself")
    func accessibilityAnswers() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour(), start = Date.now
        tour.arrive(at: .pages, permissions)
        tour.goOn(permissions, now: start)
        #expect(!tour.look(permissions, dialogs: [Self.accessibility], now: start + 1) && tour.locked)
        answers.states[.accessibility] = .denied
        #expect(!tour.look(permissions, dialogs: [], now: start + 1.5) && !tour.locked && tour.asking)
        answers.states[.accessibility] = .granted
        #expect(tour.look(permissions, dialogs: [], now: start + 9))
    }

    @Test("A question that never came doesn't hold the tour up for good")
    func neverAsked() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour(), start = Date.now
        // Turned down before: that isn't the answer to this one.
        answers.states[.audio] = .denied
        tour.arrive(at: .sound, permissions)
        tour.goOn(permissions, now: start)
        #expect(!tour.look(permissions, dialogs: [], now: start + 2) && tour.locked)
        #expect(!tour.look(permissions, dialogs: [], now: start + 9) && !tour.locked)
        tour.goOn(permissions)
        #expect(!tour.asking)
    }

    private static let other = PermissionDialog(number: 1, level: 8)
    private static let accessibility = PermissionDialog(number: 2, level: 0, accessibility: true)

    @Test("A dialog behind another app's window never locks the tour: Continue brings it back, then goes on")
    func hiddenDialog() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour(), start = Date.now
        var hidden = Self.accessibility
        hidden.covered = true
        tour.arrive(at: .pages, permissions)
        tour.goOn(permissions, now: start)
        _ = tour.look(permissions, dialogs: [Self.accessibility], now: start + 1)
        #expect(tour.locked && tour.fetch() == nil)
        _ = tour.look(permissions, dialogs: [hidden], now: start + 2)
        #expect(!tour.locked && tour.fetch() == hidden)
        // Back in sight, it's waited for again.
        _ = tour.look(permissions, dialogs: [Self.accessibility], now: start + 3)
        #expect(tour.locked)
        _ = tour.look(permissions, dialogs: [hidden], now: start + 4)
        #expect(!tour.locked && tour.fetch() == nil)
        tour.goOn(permissions)
        #expect(!tour.asking && !tour.locked)
    }

    @Test("Only the dialog for what was asked holds the tour up")
    func otherDialogs() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour()
        _ = tour.look(permissions, dialogs: [Self.other, Self.accessibility])
        #expect(!tour.locked)
        tour.arrive(at: .sound, permissions)
        _ = tour.look(permissions, dialogs: [Self.other])
        #expect(!tour.locked)
        tour.goOn(permissions)
        // Accessibility's, left from before.
        answers.states[.audio] = .granted
        #expect(tour.look(permissions, dialogs: [Self.accessibility], now: .now + 1))
    }

    @Test("A dialog is covered by a window over it at its own level, but not by Glance's or the Dock's")
    func coveredDialog() {
        func window(_ pid: pid_t, _ level: Int, _ frame: CGRect) -> [String: Any] {
            [
                kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: Int(pid) * 10, kCGWindowLayer as String: level,
                kCGWindowBounds as String: frame.dictionaryRepresentation,
            ]
        }
        let dialog = window(5, 0, CGRect(x: 950, y: 308, width: 461, height: 181)), screen = CGRect(x: 0, y: 0, width: 2304, height: 1296)
        func covered(_ above: [[String: Any]]) -> Bool? {
            PermissionDialog.found(in: above + [dialog], askers: [5], accessibility: [5], me: 1).first?.covered
        }
        #expect(covered([]) == false)
        #expect(covered([window(9, 0, screen)]) == true)
        #expect(covered([window(9, 0, CGRect(x: -1512, y: 0, width: 1512, height: 900))]) == false)
        #expect(covered([window(1, 0, screen), window(8, 20, screen)]) == false)
        #expect(PermissionDialog.found(in: [window(9, 0, screen)], askers: [5], accessibility: [5], me: 1).isEmpty)
    }

    @Test("What's already allowed, or isn't on this Mac, isn't asked for, nor is what needs nothing")
    func asksOnlyWhatsMissing() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour()
        answers.states = [.audio: .granted, .spotifyControl: .notInstalled]
        for step in [TourStep.sound, .open, .songs, .close, .drop, .activities, .ready] {
            tour.arrive(at: step, permissions)
            #expect(!tour.asking)
        }
        #expect(tour.access.missing(at: .players, permissions) == [.music])
        tour.arrive(at: .pages, permissions)
        #expect(tour.asking && !tour.look(permissions, dialogs: []))
        // Turned on in System Settings meanwhile.
        answers.states[.accessibility] = .granted
        #expect(tour.look(permissions, dialogs: []) && answers.asked.isEmpty)
        // One of two: the other's still asked for.
        answers.states = [:]
        tour.arrive(at: .players, permissions)
        answers.states[.music] = .granted
        #expect(!tour.look(permissions, dialogs: []))
        tour.goOn(permissions)
        #expect(answers.asked == [.spotifyControl])
    }

    @Test("Its card is over everything, and while macOS asks, right under what it asks with")
    func window() {
        typealias Window = OnboardingWindowController
        let high = PermissionDialog(number: 1, level: 8), low = PermissionDialog(number: 1, level: 0)
        #expect(Window.level(under: nil, asked: false, inSettings: false) == Window.over && Window.over > .mainMenu)
        #expect(Window.front > .floating && Window.front < .modalPanel)
        #expect(Window.level(under: nil, asked: true, inSettings: false) == Window.front)
        #expect(Window.level(under: high, asked: true, inSettings: false) == Window.front)
        #expect(Window.level(under: low, asked: true, inSettings: false) == .normal)
        #expect(Window.level(under: nil, asked: true, inSettings: true) == .normal)
        // Another's dialog, which the tour didn't ask for, isn't hidden either.
        #expect(Window.level(under: high, asked: false, inSettings: false) == Window.front)
        #expect(Window.level(under: nil, asked: false, inSettings: true) == Window.over)
        // Never under one that can't be seen.
        #expect(Window.level(under: PermissionDialog(number: 1, level: 0, covered: true), asked: true, inSettings: false) == Window.front)
    }

    @Test("Every step that asks says why first, in other words than it teaches with")
    func reasons() {
        for step in TourStep.allCases where !step.asksFirst.isEmpty {
            let why = TourWords(step, asking: true)
            #expect(!why.title.isEmpty && !why.text.isEmpty)
            #expect(step.hasLesson == (why != TourWords(step)))
        }
    }

    @Test("Every card is one size: the longest words and what's under them, beside the picture")
    func oneSize() async throws {
        let size = CGSize(width: TourCard.width, height: TourPicture.size.height + TourCard.room * 2)
        for step in TourStep.allCases {
            for taught in [false, true] where taught || !step.asksFirst.isEmpty {
                let lessons = TourLessons(permissions: .shared, access: TourAccess(dialogs: { [] }) { _, _ in .notDetermined } ask: { _, _ in }, dragged: {}, ended: {})
                lessons.progress.arrive(at: step, .shared)
                if taught { lessons.progress.show() }
                let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true), place = TourCardPlace()
                place.out = true
                let host = NSHostingView(rootView: TourCard(progress: lessons.progress, model: model, place: place, lessons: lessons))
                host.frame.size = TourCard.window
                try await settle("\(step) never measured") {
                    host.layoutSubtreeIfNeeded()
                    return place.frame.height > 0
                }
                #expect(place.frame.size == size, "\(step), \(taught ? "taught" : "asking")")
            }
        }
    }

    @Test("A card says to swipe the way the notch takes it")
    func directions() {
        // How far the notch goes to the right as two fingers go there, as `NotchController.scrolled(_:)` has it.
        let natural = NotchController.scrollsNaturally, mirrored = NotchController.readsRightToLeft
        let right: CGFloat = natural == mirrored ? 60 : -60
        let next = NotchController.bringsNextSong(right, rightToLeft: mirrored) ? "right" : "left"
        #expect(TourWords(.songs).text == "Point at the notch and swipe \(next) with two fingers.")
        let tray = NotchController.pageStep(right) == 1 ? "right" : "left"
        #expect(TourWords(.pages).text == "Point at the notch and swipe \(tray) with three fingers.")
        #expect(TourWords(.pages, allowed: false).text == "Point at the notch, hold Shift and swipe \(tray) with two fingers.")
        // Pushed up, it closes: against the scroll too.
        #expect(TourWords(.close).text == "Point at the notch and swipe \(natural ? "down" : "up") with two fingers.")
    }

    @Test("Nothing is taught that this Mac doesn't have, or that's off")
    func fewerSteps() {
        #expect(TourStep.all(TourStep.Room(trackpad: false)) == [.open, .sound, .players, .drop, .screenshots, .activities, .ready])
        #expect(TourStep.all(TourStep.Room(skips: false, closes: false, turns: false)) == [.open, .sound, .players, .drop, .screenshots, .activities, .ready])
        #expect(!TourStep.all(TourStep.Room(players: false)).contains(.players))
        // With Reduce Motion they hold still, so there's nothing to listen for.
        #expect(!TourStep.all(TourStep.Room(barsMove: false)).contains(.sound))
        // Not kept in the tray, or with no tray, they need no folder seen.
        #expect(!TourStep.all(TourStep.Room(screenshots: false)).contains(.screenshots))
        #expect(!TourStep.all(TourStep.Room(tray: false)).contains(.screenshots))
        let trayless = TourStep.all(TourStep.Room(tray: false))
        #expect(!trayless.contains(.drop) && !trayless.contains(.pages))
    }

    @Test("A card at one end of its way is the notch at rest: its sides, its corners, and its top past the screen's")
    func shape() {
        let size = CGSize(width: 185, height: 32)
        let notch = TourShape.resting(size, x: 256).path(in: .zero).boundingRect.intersection(CGRect(x: 0, y: 0, width: 512, height: 640))
        #expect(notch.maxY == size.height && notch.minY == 0)
        #expect(abs(notch.midX - 256) < 0.01 && abs(notch.width - size.width - NotchCorners.restingFlare * 2) < 0.01)
        // Out, it's the card alone: nothing of the notch's corners is left above it.
        let card = CGRect(x: 60, y: 42, width: 392, height: 109), out = TourShape(rect: card, corner: 36).path(in: .zero)
        #expect(out.contains(CGPoint(x: card.midX, y: card.minY + 1)) && out.contains(CGPoint(x: card.minX + 1, y: card.midY)))
        #expect(out.contains(CGPoint(x: card.maxX - 1, y: card.midY)) && out.contains(CGPoint(x: card.midX, y: card.maxY - 1)))
        let above = stride(from: card.minX - 20, through: card.maxX + 20, by: 2).flatMap { x in stride(from: 0.5, to: card.minY, by: 2).map { CGPoint(x: x, y: $0) } }
        #expect(!above.contains { out.contains($0) })
    }

    @Test("The song's bars keep still until Glance may hear what plays")
    func unheard() {
        let song = NowPlaying.demo(.tour, looksUpSong: false)
        song.isUnheard = true
        #expect(song.picturedSound?.levels(at: 3) == WaveformGlyph.resting)
        song.isUnheard = false
        #expect(song.picturedSound?.levels(at: 3) == WaveformGlyph.demoLevels(at: 3))
    }

    @Test("Menu Bar leaves the Live Activities to macOS, and with Notch, those turned off by themselves stay off")
    func liveActivities() {
        let name = "GlanceTests.tour.\(UUID().uuidString)", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        func turn(on: Bool) -> LiveActivityPlace {
            LiveActivityPlace.turn(on: on, in: defaults)
            return LiveActivityPlace.current(in: defaults)
        }
        #expect(turn(on: false) == .menuBar && turn(on: true) == .notch)
        LiveActivityPlace.choose(.custom, in: defaults)
        LiveActivityPlace.setCustom(false, for: [Preferences.activityCalls], in: defaults)
        #expect(turn(on: false) == .menuBar && turn(on: true) == .custom)
        #expect(!defaults.bool(forKey: Preferences.activityCalls))
    }

    /// One it doesn't would leave a hole on the card: two of them are Apple's own, in no public list.
    @Test("macOS draws an icon for every kind of Live Activity on the card, no two the same, and none much larger than another")
    func activityIcons() {
        let looks = TourRound.activities.map(TourActivities.look)
        for look in looks {
            #expect(SystemSymbol.exists(look.symbol), "\(look.symbol)")
            // Measured semibold, a point wider at most than on the card; at one size for all, the battery is 31.
            let ink = SystemActivityView.symbolInk(look.symbol, size: look.size)
            #expect((13.5...24).contains(max(ink.width, ink.height)), "\(look.symbol) is \(ink)")
        }
        #expect(Set(looks.map(\.symbol)).count == looks.count)
    }

    @Test("The Live Activities show one after another; one pointed at shows at once and stays, and stopped, they leave the notch bare")
    func round() async throws {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        let round = TourRound(holds: 0.4, rests: 0.05), song = NowPlaying.demo(.tour, looksUpSong: false)
        round.play(on: model, song: song)
        try await settle("No call") { model.call != nil }
        #expect(round.shown == .call && TourRound.activities.first == .call)
        try await settle("Nothing after the call") { model.call == nil && model.timer != nil }
        #expect(round.shown == .timer)
        round.point(at: .stopwatch, true)
        #expect(round.shown == .stopwatch || model.timer == nil)
        try await settle("No stopwatch") { model.stopwatch != nil && model.timer == nil }
        // Over and over, until the pointer leaves it: longer than one takes, and the wait for the next.
        try await Task.sleep(for: .seconds(1.5))
        #expect(round.shown == .stopwatch)
        round.point(at: .stopwatch, false)
        try await settle("Never went on") { round.shown == .recognition }
        round.stop()
        #expect(round.shown == nil)
        try await settle("Left something behind") { model.recognition == nil && model.stopwatch == nil && model.alert == nil }
    }

    @Test("In the menu bar only what macOS has there shows, with the notch bare, and back in the notch it's the same one")
    func roundInMenuBar() async throws {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        let round = TourRound(holds: 0.3, rests: 0.05), song = NowPlaying.demo(.tour, looksUpSong: false)
        var pills: [PreviewActivity?] = []
        round.menuBar = { pills.append($0) }
        round.play(on: model, song: song)
        try await settle("No call") { model.call != nil }
        #expect(pills.isEmpty)
        round.play(on: model, song: song, inMenuBar: true)
        try await settle("No call in the menu bar") { pills.last == .call && model.call == nil }
        // One taken away before the next, all the way round.
        try await settle("Never came round again") { pills.filter { $0 == .call }.count == 2 }
        #expect(pills.compactMap(\.self).allSatisfy(MenuBarPill.has))
        #expect(zip(pills, pills.dropFirst()).allSatisfy { $0 == nil || $1 == nil })
        #expect(TourRound.activities.filter(MenuBarPill.has).allSatisfy { pills.contains($0) })
        #expect(model.call == nil && model.timer == nil && model.stopwatch == nil && model.alert == nil)
        // macOS only announces these, under the menu bar.
        round.point(at: .device, true)
        #expect(round.shown != .device)
        round.point(at: .device, false)
        round.point(at: .stopwatch, true)
        try await settle("No stopwatch in the menu bar") { pills.last == .stopwatch }
        round.play(on: model, song: song)
        #expect(pills.last == .some(nil))
        try await settle("No stopwatch back in the notch") { model.stopwatch != nil }
        let count = pills.count
        round.stop()
        #expect(pills.count == count)
        // And stopped there, none is left in it.
        round.play(on: model, song: song, inMenuBar: true)
        try await settle("No call in the menu bar") { pills.last == .call }
        round.stop()
        #expect(pills.last == .some(nil))
    }

    @Test("A card blurs what's behind it as its shadow falls, no further, and the notch on up past the top of the screen")
    func cardBlur() throws {
        let room = OpenShadow.room, card = CGRect(x: room, y: room, width: 440, height: 149), size = CGSize(width: 440 + room * 2, height: 149 + room * 2)
        let path = CGPath(roundedRect: card, cornerWidth: 36, cornerHeight: 36, transform: nil)
        func much(_ picture: CGImage, _ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
            let pixel = try #require(picture.cropping(to: CGRect(x: floor(x / size.width * CGFloat(picture.width)), y: floor(y / size.height * CGFloat(picture.height)), width: 1, height: 1)))
            return try CGFloat(#require(NSBitmapImageRep(cgImage: pixel).colorAt(x: 0, y: 0)).alphaComponent)
        }
        let stands = try #require(ShadowBlurView.picture(around: path, in: size, stands: true)), hangs = try #require(ShadowBlurView.picture(around: path, in: size))
        let under = try much(stands, card.midX, card.maxY + 2), beside = try much(stands, card.minX - 2, card.midY), over = try much(stands, card.midX, card.minY - 2)
        #expect(under > 0.9 && beside < under && over < beside && over > 0.05)
        for (x, y) in [(card.midX, 2), (2, card.midY), (size.width - 2, card.midY), (card.midX, size.height - 2)] { #expect(try much(stands, x, y) < 0.02) }
        #expect(try much(hangs, card.midX, card.minY - 2) > 0.9)
        // In a window as tall as it may have to go down, only around the card.
        let view = ShadowBlurView(frame: CGRect(x: 0, y: 0, width: 440 + room * 4, height: 640 + room * 2)), there = card.offsetBy(dx: room, dy: 42)
        view.set(amount: 1, stands: true) { _ in CGPath(roundedRect: there, cornerWidth: 36, cornerHeight: 36, transform: nil) }
        let backdrop = try #require(view.layer?.sublayers?.first)
        #expect(!backdrop.isHidden && backdrop.frame == there.insetBy(dx: -room, dy: -room))
        view.set(amount: 0, stands: true) { _ in path }
        #expect(backdrop.isHidden)
    }

    @Test("One that isn't made up has the notch before the tour's, and none comes while it's open")
    func roundWaits() async throws {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        let round = TourRound(), song = NowPlaying.demo(.tour, looksUpSong: false)
        let done = NotchAlert(kind: .timerDone, content: .status(symbol: "timer", tint: .orange, text: "Timer", on: true), spoken: "Timer", seconds: 60)
        model.alert = done
        round.play(on: model, song: song)
        try await Task.sleep(for: .seconds(0.5))
        #expect(model.call == nil && round.shown == nil)
        round.stop()
        #expect(model.alert == done)
        model.alert = nil
        model.state = .open
        round.play(on: model, song: song)
        try await Task.sleep(for: .seconds(0.5))
        #expect(model.call == nil && round.shown == nil)
        model.state = .closed
        try await settle("Never came") { model.call != nil }
        round.stop()
    }

    @Test("The tour's song leaves the notch to its Live Activities, and comes back after them")
    func songMakesRoom() async throws {
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let notch = try #require(NotchController(screen: screen, onExternal: true, nowPlaying: .demo(.tour, looksUpSong: false), touring: true))
        defer { notch.tearDown() }
        try await settle("Its song never came") { notch.model.activity }
        notch.rehearses = true
        try await settle("Its song stayed") { !notch.model.activity }
        notch.rehearses = false
        try await settle("Its song never came back") { notch.model.activity }
    }

    @Test("Every Live Activity there's a picture of is in one of the kinds there's a switch for")
    func everyActivity() {
        let shown = ActivitiesPage.kinds.flatMap(\.shows)
        #expect(Set(shown).count == shown.count)
        let battery: Set<PreviewActivity> = [.charging, .lowBattery]
        #expect(Set(shown).union(battery) == Set(PreviewActivity.allCases))
        #expect(ActivitiesPage.kinds.allSatisfy { !$0.shows.isEmpty })
    }

    @Test("The DJ's button is all inside its square, whatever its size")
    func djOutline() {
        for side: CGFloat in [16, 24, 48] {
            let square = CGRect(x: 3, y: 5, width: side, height: side)
            let bounds = DJGlyph().path(in: square).boundingRect
            #expect(square.insetBy(dx: -0.1, dy: -0.1).contains(bounds))
            #expect(bounds.width > side * 0.95)
        }
    }

    @Test func `The pictured menu bar has the Mac's own icons, in their order`() {
        let kept: [String: Any] = [
            "NSStatusItem VisibleCC WiFi": 1, "NSStatusItem Preferred Position WiFi": 348, "NSStatusItem VisibleCC Sound": 1,
            "NSStatusItem Preferred Position Sound": 310, "NSStatusItem VisibleCC Battery": 1, "NSStatusItem Preferred Position Battery": 268,
            "NSStatusItem VisibleCC BentoBox-0": 1, "NSStatusItem Preferred Position BentoBox-0": 140, "NSStatusItem VisibleCC Spotlight": 0,
        ]
        #expect(MenuBarItem.shown(in: kept, hasBattery: true) == [.wifi, .sound, .battery, .controlCenter])
        #expect(MenuBarItem.shown(in: kept, hasBattery: false) == [.wifi, .sound, .controlCenter])
        // Never changed, nothing is kept.
        #expect(MenuBarItem.shown(in: [:], hasBattery: true) == [.battery, .wifi, .spotlight, .controlCenter])
    }
}
