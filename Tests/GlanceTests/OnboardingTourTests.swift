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
        #expect(all.prefix(4).allSatisfy { $0.asksFirst.isEmpty })
        let asked = all.flatMap(\.asksFirst)
        #expect(asked == [.audio, .music, .spotifyControl, .captures, .power])
        #expect(Set(all.map { TourWords($0).title }).count == all.count)
    }

    @Test("What's done in the player comes before it's closed, and the photo is found right after it's dropped")
    func order() throws {
        let all = TourStep.allCases
        func place(_ step: TourStep) throws -> Int { try #require(all.firstIndex(of: step)) }
        #expect(Array(all.prefix(4)) == [.open, .songs, .lyrics, .close])
        #expect(try place(.pages) == place(.drop) + 1 && place(.screenshots) == place(.pages) + 1)
        // The bars Glance may hear, and the battery's button, right after what they're part of.
        #expect(try place(.sound) == place(.close) + 1 && place(.battery) == place(.activities) + 1)
        #expect(all.last == .ready)
    }

    @Test("Skipped, the photo is in the tray all the same, to be found there, and goes with the tour")
    func skippedPhoto() throws {
        Preferences.registerDefaults()
        let access = TourAccess(dialogs: { [] }, read: { _, _ in .granted }, ask: { _, _ in }), tray = Tray.empty()
        let lessons = TourLessons(permissions: .shared, access: access, tray: tray, dragged: {}, ended: {})
        defer { lessons.end() }
        lessons.start()
        guard lessons.steps.contains(.pages), let photo = lessons.photo else { return }
        while lessons.progress.step != .drop { lessons.goOn() }
        #expect(tray.items.isEmpty)
        // Gone back to and skipped again, it's still the one.
        for _ in 0..<2 {
            lessons.goOn()
            #expect(lessons.progress.step == .pages && tray.items.map(\.names) == [[photo.lastPathComponent]])
            lessons.goBack()
        }
        lessons.tidy()
        #expect(tray.items.isEmpty)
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

    @Test("Each of macOS's dialogs is waited for, however long, and the next comes once one is allowed")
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
        #expect(!at(500, dialog: true) && tour.locked)
        // Answered, but Music's second question is just behind it.
        #expect(!at(500.3, dialog: false))
        #expect(!at(502, dialog: false) && tour.locked)
        #expect(!at(502.5, dialog: true) && tour.locked)
        // With that allowed too, Spotify's comes at the very next look.
        answers.states[.music] = .granted
        #expect(at(502.75, dialog: false))
        tour.goOn(permissions)
        #expect(answers.asked == [.music, .spotifyControl] && tour.locked)
        answers.states[.spotifyControl] = .granted
        _ = tour.look(permissions, dialogs: [Self.other])
        #expect(tour.look(permissions, dialogs: [], now: .now + 1))
        tour.goOn(permissions)
        #expect(!tour.asking && !tour.locked)
        // Nor is it asked for again.
        tour.arrive(at: .players, permissions)
        #expect(!tour.asking)
    }

    @Test("Turned down, it's asked for again for as long as it takes: nothing goes on without it")
    func required() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour(), start = Date.now
        tour.arrive(at: .sound, permissions)
        for time in [0.0, 100, 200] {
            tour.goOn(permissions, now: start + time)
            #expect(tour.locked)
            _ = tour.look(permissions, dialogs: [Self.other], now: start + time + 1)
            answers.states[.audio] = .denied
            #expect(!tour.look(permissions, dialogs: [], now: start + time + 1.5) && tour.asking && !tour.locked)
        }
        #expect(answers.asked == [.audio, .audio, .audio])
        // Turned on in System Settings instead, it needs no more asking.
        answers.states[.audio] = .granted
        #expect(tour.look(permissions, dialogs: [], now: start + 300))
        tour.goOn(permissions)
        #expect(!tour.asking && answers.asked.count == 3)
    }

    @Test("A question that never came can be asked for again, and one that comes late is waited for")
    func neverAsked() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour(), start = Date.now
        // Turned down before: that isn't the answer to this one.
        answers.states[.audio] = .denied
        tour.arrive(at: .sound, permissions)
        tour.goOn(permissions, now: start)
        #expect(!tour.look(permissions, dialogs: [], now: start + 2) && tour.locked)
        #expect(!tour.look(permissions, dialogs: [], now: start + 9) && !tour.locked && tour.asking)
        #expect(!tour.look(permissions, dialogs: [Self.other], now: start + 10) && tour.locked)
        _ = tour.look(permissions, dialogs: [], now: start + 11)
        tour.goOn(permissions)
        #expect(tour.asking && answers.asked == [.audio, .audio])
    }

    private static let other = PermissionDialog(number: 1, level: 8)
    private static let accessibility = PermissionDialog(number: 2, level: 0, accessibility: true)

    @Test("A dialog behind another app's window never locks the tour: Allow brings it back")
    func hiddenDialog() {
        let answers = Answers(), permissions = Permissions(), tour = answers.tour(), start = Date.now
        var hidden = Self.other
        hidden.covered = true
        tour.arrive(at: .sound, permissions)
        tour.goOn(permissions, now: start)
        for time in [1.0, 3] {
            _ = tour.look(permissions, dialogs: [Self.other], now: start + time)
            #expect(tour.locked && tour.hidden == nil)
            _ = tour.look(permissions, dialogs: [hidden], now: start + time + 1)
            #expect(!tour.locked && tour.hidden == hidden)
        }
        #expect(answers.asked == [.audio])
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
        answers.states = [.audio: .granted, .spotifyControl: .notInstalled, .power: .notInstalled]
        for step in [TourStep.sound, .open, .songs, .close, .lyrics, .drop, .pages, .activities, .battery, .ready] {
            tour.arrive(at: step, permissions)
            #expect(!tour.asking)
        }
        #expect(tour.access.missing(at: .players, permissions) == [.music])
        tour.arrive(at: .screenshots, permissions)
        #expect(tour.asking && !tour.look(permissions, dialogs: []))
        // Turned on in System Settings meanwhile.
        answers.states[.captures] = .granted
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

    @Test("Every step that asks says why, and has nothing else to do")
    func reasons() {
        for step in TourStep.allCases where !step.asksFirst.isEmpty {
            #expect(!TourWords(step).title.isEmpty && !TourWords(step).text.isEmpty && !step.hasLesson)
        }
    }

    @Test("Live Activities' card says where they show now, and only there do its words change")
    func places() {
        let notch = TourWords(.activities), bar = TourWords(.activities, inMenuBar: true)
        #expect(notch.title != bar.title && notch.text == bar.text)
        #expect(TourWords.steps.contains(notch) && TourWords.steps.contains(bar))
        for step in TourStep.allCases where step != .activities { #expect(TourWords(step, inMenuBar: true) == TourWords(step)) }
    }

    @Test("Every card is one size: the longest words and what's under them, beside the picture")
    func oneSize() async throws {
        let size = CGSize(width: TourCard.width, height: TourPicture.size.height + TourCard.room * 2)
        for step in TourStep.allCases {
            for taught in [false, true] where taught || !step.asksFirst.isEmpty {
                let lessons = TourLessons(
                    permissions: .shared,
                    access: TourAccess(dialogs: { [] }) { _, _ in
                        taught ? .granted : .notDetermined
                    } ask: { _, _ in
                    }, tray: .empty(), dragged: {}, ended: {})
                lessons.progress.arrive(at: step, .shared)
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
        #expect((NotchGesture.towardNextSong > 0) == (next == "right"))
        #expect(TourWords(.songs).text == "Swipe left or right with two fingers, or click the player's buttons.")
        let tray = NotchController.pageStep(right) == 1 ? "right" : "left"
        #expect(TourWords(.pages).text.hasPrefix("Swipe \(tray) with three fingers, or two while holding Shift"))
        // Pushed up, it closes: against the scroll too.
        #expect(TourWords(.close).text.hasPrefix("Swipe \(natural ? "down" : "up") with two fingers"))
    }

    @Test("Every way a card names has its picture, and the shortcut that closes the notch is the open page's own")
    func ways() throws {
        guard Shortcuts.shared.taken.isEmpty else { return }
        let player = try #require(TourWay.combo(for: .player)), tray = try #require(TourWay.combo(for: .tray))
        #expect(player != tray)
        for (step, page, combo) in [(TourStep.open, NotchPage.player, player), (.close, .player, player), (.close, .tray, tray), (.pages, .player, tray)] {
            let words = TourWords(step, page: page)
            // There and back, where its words name both.
            #expect(words.ways.last == .keys(combo.keys, back: step == .pages ? player.keys : nil) && words.text.contains(combo.symbols), "\(step): \(words.text)")
        }
        #expect(!TourWords(.close, page: .tray).text.contains(player.symbols) && !TourWords(.close).text.contains(tray.symbols))
        // Each closes its own page, and no more is said of it.
        #expect(TourWords(.close).title == "Close the player" && TourWords(.close, page: .tray).title == "Close the tray")
        // One sentence, but for the way back from the tray.
        for step in TourStep.allCases where step.hasLesson && ![.pages, .ready].contains(step) {
            #expect(TourWords(step).text.filter { ".!?".contains($0) }.count == 1, "\(TourWords(step).text)")
        }
    }

    @Test("Nothing is taught that this Mac doesn't have, or that's off")
    func fewerSteps() {
        let still: [TourStep] = [.open, .lyrics, .sound, .players, .drop, .screenshots, .activities, .battery, .ready]
        #expect(TourStep.all(TourStep.Room(trackpad: false)) == still)
        #expect(TourStep.all(TourStep.Room(skips: false, closes: false, turns: false)) == still)
        #expect(!TourStep.all(TourStep.Room(players: false)).contains(.players))
        // With Reduce Motion they hold still, so there's nothing to listen for.
        #expect(!TourStep.all(TourStep.Room(barsMove: false)).contains(.sound))
        #expect(!TourStep.all(TourStep.Room(lyrics: false)).contains(.lyrics))
        // Not kept in the tray, or with no tray, they need no folder seen.
        #expect(!TourStep.all(TourStep.Room(screenshots: false)).contains(.screenshots))
        #expect(!TourStep.all(TourStep.Room(tray: false)).contains(.screenshots))
        // A desktop Mac has none to run low.
        #expect(!TourStep.all(TourStep.Room(battery: false)).contains(.battery))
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

    @Test("The song's bars stand still, as macOS's do for one that plays unheard, until Glance may hear what plays")
    func unheard() {
        let song = NowPlaying.demo(.tour, looksUpSong: false)
        song.isUnheard = true
        #expect(song.picturedSound?.levels(at: 3) == WaveformGlyph.motionless)
        song.isUnheard = false
        #expect(song.picturedSound?.levels(at: 3) == WaveformGlyph.demoLevels(at: 3))
    }

    @Test("The large bars go through the song reading by reading, however late a beat comes, and before Glance may hear it too")
    func largeBars() {
        let song = NowPlaying.demo(.tour, looksUpSong: false)
        song.isUnheard = true
        for beat in 0..<400 {
            let late = [0, 0.02, 0.06][beat % 3]
            #expect(TourBars.levels(of: song, after: Double(beat) / TourBars.pace + late) == WaveformGlyph.demoLevels(at: (Double(beat) + 0.5) / WaveformGlyph.demoRate))
        }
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
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.activityCalls], in: defaults)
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
        // What's playing comes first, and a screen recording only on a Mac without a battery.
        #expect(TourRound.activities.first == .announcement && TourRound.activities.count == 12)
        #expect(TourRound.activities.contains(.screenRecording) == !BatteryWatch.hasBattery)
        #expect(Set(looks.map(\.symbol)).count == looks.count)
    }

    @Test("The Live Activities show one after another; one clicked shows at once and stays, or comes again and again, and stopped, they leave the notch bare")
    func round() async throws {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        let round = TourRound(holds: 0.4, rests: 0.05, returns: 0.3), song = NowPlaying.demo(.tour, looksUpSong: false)
        round.play(on: model, song: song)
        #expect(round.shown == nil || round.shown == .announcement)
        try await settle("No call") { model.call != nil }
        #expect(round.shown == .call)
        try await settle("Nothing after the call") { model.call == nil && model.timer != nil }
        #expect(round.shown == .timer)
        round.choose(.stopwatch)
        // Lit there and then.
        #expect(round.shown == .stopwatch && round.locked == .stopwatch)
        try await settle("No stopwatch") { model.stopwatch != nil && model.timer == nil }
        // All along, and not again and again: for longer than one takes, and the wait for the next.
        for _ in 0..<15 {
            try await Task.sleep(for: .seconds(0.1))
            #expect(round.shown == .stopwatch && model.stopwatch != nil)
        }
        // It begins with nothing, as Clock's does.
        #expect(model.stopwatch.map { $0.isRunning && $0.elapsed() < 5 } == true)
        // Ended with its own button, it's gone, and comes back from the start, still the one that was clicked.
        let start = model.stopwatch
        round.end()
        try await settle("Never ended") { model.stopwatch == nil }
        #expect(round.shown == .stopwatch && round.locked == .stopwatch)
        try await settle("Never came back") { model.stopwatch != nil && model.stopwatch != start }
        // Another takes its place. One that's only announced goes after its time, and clicked while it's away, it's back.
        round.choose(.focus)
        #expect(round.shown == .focus && round.locked == .focus)
        try await settle("No Focus") { model.alert?.kind == .focus && model.stopwatch == nil }
        try await settle("The Focus never goes") { model.alert == nil }
        #expect(round.shown == .focus && round.locked == .focus)
        round.choose(.focus)
        try await settle("No Focus once it was clicked") { model.alert?.kind == .focus }
        // Clicked while it shows, it's let go of.
        #expect(round.locked == .focus)
        round.choose(.focus)
        #expect(round.locked == nil)
        try await settle("Never went on") { model.alert?.kind != .focus && round.shown != .focus }
        // Ended without having been clicked, it comes back once, and then the next has its turn.
        round.choose(.stopwatch)
        try await settle("No stopwatch again") { model.stopwatch != nil }
        let again = model.stopwatch
        round.choose(.stopwatch)
        round.end()
        try await settle("Never came back though nobody clicked it") { model.stopwatch != nil && model.stopwatch != again }
        #expect(round.locked == nil)
        try await settle("Never went on once it was back") { round.shown == .recognition }
        round.stop()
        #expect(round.shown == nil && round.locked == nil)
        try await settle("Left something behind") { model.recognition == nil && model.stopwatch == nil && model.alert == nil }
    }

    /// Out of anyone's sight, and nothing the pointer is moved for.
    private func outOfSight(_ view: NSView, _ size: CGSize) -> NSWindow {
        let window = TourPanel(frame: CGRect(origin: CGPoint(x: -30000, y: 500), size: size), content: view)
        window.ignoresMouseEvents = false
        window.orderFront(nil)
        return window
    }

    @Test("The pointer coming onto the Live Activities' symbols is known however often it leaves them and comes back")
    func pointer() async throws {
        let size = CGSize(width: 160, height: 128), view = PointerPlaceView(frame: CGRect(origin: .zero, size: size))
        var told = 0, place = CGPoint(x: -20, y: 10)
        view.moved = { told += 1 }
        // The window it's in takes no clicks, as the card's doesn't where there's no card.
        let window = outOfSight(view, size), frame = window.frame
        window.ignoresMouseEvents = true
        view.pointer = { CGPoint(x: frame.minX + place.x, y: frame.maxY - place.y) }
        defer { window.orderOut(nil) }
        for _ in 0..<3 {
            // Onto them once, and off them once, wherever to.
            for (next, times) in [(CGPoint(x: 5, y: 10), 1), (CGPoint(x: -20, y: 10), 1), (CGPoint(x: -400, y: 900), 0)] {
                (place, told) = (next, 0)
                try await Task.sleep(for: .seconds(0.1))
                #expect(told == times)
            }
        }
    }

    @Test("A click on a symbol locks its Live Activity in, anywhere on its part of the grid, and another lets it go")
    func clicks() async throws {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        let round = TourRound(holds: 0.4, rests: 0.05), cell = TourActivities.cell, columns = TourActivities.columns
        round.play(on: model, song: NowPlaying.demo(.tour, looksUpSong: false))
        defer { round.stop() }
        let size = CGSize(width: cell.width * CGFloat(columns), height: cell.height * 3)
        let window = outOfSight(NotchHostingView(rootView: TourActivities(round: round).frame(width: size.width, height: size.height)), size)
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .seconds(0.1))
        func click(_ x: CGFloat, _ y: CGFloat) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(
                    try #require(
                        NSEvent.mouseEvent(
                            with: type, location: CGPoint(x: x, y: size.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
        }
        // Near one corner of its part or another, off the symbol itself: no room between them has none.
        let corners = [CGPoint(x: 0.02, y: 0.02), CGPoint(x: 0.98, y: 0.02), CGPoint(x: 0.02, y: 0.98), CGPoint(x: 0.98, y: 0.98)]
        for (index, activity) in TourRound.activities.enumerated() {
            let (row, column) = (index / columns, index % columns), corner = corners[(row + column) % 4]
            try click((CGFloat(column) + corner.x) * cell.width, (CGFloat(row) + corner.y) * cell.height)
            try await settle("\(activity) isn't locked in") { round.locked == activity }
        }
        try click((CGFloat(11 % columns) + 0.5) * cell.width, (CGFloat(11 / columns) + 0.5) * cell.height)
        try await settle("It's never let go of") { round.locked == nil }
    }

    @Test("In the menu bar every one shows as macOS has it, a pill or a banner, with the notch bare, and back in the notch it's the same one")
    func roundInMenuBar() async throws {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
        let round = TourRound(holds: 0.3, rests: 0.05, returns: 0.2), song = NowPlaying.demo(.tour, looksUpSong: false)
        var pills: [PreviewActivity?] = [], since = Date.distantPast, ended = 0, isOver = false, isMissing = false
        round.menuBar = .init(
            show: {
                pills.append($0)
                since = $1
            },
            end: {
                pills.append(nil)
                ended += 1
            }, isOver: { isOver }, isMissing: { isMissing }, lasts: { MacBanners.has($0) ? 0.3 : nil })
        round.play(on: model, song: song)
        try await settle("No call") { model.call != nil }
        #expect(pills.isEmpty)
        round.play(on: model, song: song, inMenuBar: true)
        try await settle("No call in the menu bar") { pills.last == .call && model.call == nil }
        // One taken away before the next, all the way round.
        // Longer than it takes, as macOS wakes everything else late while a game is in front.
        try await settle("Never came round again", timeout: .seconds(15)) { pills.filter { $0 == .call }.count == 2 }
        #expect(zip(pills, pills.dropFirst()).allSatisfy { $0 == nil || $1 == nil })
        #expect(TourRound.activities.allSatisfy { pills.contains($0) })
        // A song of macOS's own, Apple's code or a banner.
        if #available(macOS 27.3, *) { #expect(TourRound.activities.allSatisfy { [$0 == .announcement, ApplePill.Kind($0) != nil, MacBanners.has($0)].filter(\.self).count == 1 }) }
        #expect(model.call == nil && model.timer == nil && model.stopwatch == nil && model.alert == nil)
        // A banner that was clicked goes by itself, and comes again and again.
        round.choose(.device)
        try await settle("No AirPods under the menu bar") { pills.last == .device }
        let banners = pills.count
        if #available(macOS 27.3, *) {
            try await settle("The banner doesn't come again") { pills.count >= banners + 4 }
            #expect(pills[(banners - 1)...].prefix(5) == [.device, nil, .device, nil, .device] && round.locked == .device)
        }
        let count = pills.count
        round.choose(.stopwatch)
        try await settle("No stopwatch in the menu bar") { pills.last == .stopwatch }
        // Straight from one to the other, and then there until it's let go of.
        try await Task.sleep(for: .seconds(0.8))
        #expect(pills.count == count + 1 && pills.last == .stopwatch)
        // Ended on its card, it comes back from the start, still the one that was clicked.
        let first = since
        (isOver, round.menuBar.show) = (true, { [show = round.menuBar.show] in (isOver, isMissing, _) = (false, false, show($0, $1)) })
        try await settle("Never came back") { pills.suffix(3) == [.stopwatch, nil, .stopwatch] }
        #expect(round.locked == .stopwatch && since > first)
        // One this macOS doesn't have isn't waited for.
        (isOver, isMissing) = (true, true)
        try await settle("Never went on") { pills.last == .recognition }
        #expect(round.locked == nil)
        round.choose(.stopwatch)
        try await settle("No stopwatch again") { pills.last == .stopwatch }
        let start = since
        round.play(on: model, song: song)
        // What's ready for the menu bar stays so until the step is over.
        #expect(pills.last == .some(nil) && ended == 0)
        // The same one, on from the time it was at.
        try await settle("No stopwatch back in the notch") { model.stopwatch == .running(since: start) }
        round.stop()
        #expect(ended == 1)
        // And stopped there, none is left in it.
        round.play(on: model, song: song, inMenuBar: true)
        try await settle("No call in the menu bar") { pills.last == .call }
        round.stop()
        #expect(pills.last == .some(nil) && ended == 2)
    }

    @Test("What flies speeds up, goes on at that speed and slows down again, and gets all the way")
    func trip() throws {
        for far: CGFloat in [98, 632, 1100] {
            let trip = TourTrip(far: far), every = 0.001
            let speeds: [Double] = stride(from: 0, through: trip.takes, by: every).map { trip.speed(at: $0) }
            let top = try #require(speeds.max()), first = try #require(speeds.firstIndex { $0 > top - 0.01 }), last = try #require(speeds.lastIndex { $0 > top - 0.01 })
            #expect(speeds[0] == 0 && zip(speeds[...first], speeds[1...first]).allSatisfy { $0 <= $1 })
            #expect(Double(last - first) * every > 0.02 && top <= TourTrip.fastest + 1)
            #expect(zip(speeds[last...], speeds[(last + 1)...]).allSatisfy { $0 >= $1 } && trip.speed(at: trip.takes) == 0)
            // It's as far as those speeds take it.
            let sum = speeds.reduce(0, +) * every
            #expect(trip.gone(at: 0) == 0 && trip.gone(at: trip.takes) == far && abs(sum - far) < 1)
        }
        // On its way up a tall display it's at full speed for a while.
        #expect(abs(TourTrip(far: 632).speed(at: 0.2) - TourTrip.fastest) < 1)
    }

    @Test("The welcome folds into a drop, which goes up, runs together with the notch and is it; the lessons' card falls out of it the same way")
    func liquid() {
        func pieces(_ path: Path) -> Int {
            var count = 0
            path.forEach { if case .move = $0 { count += 1 } }
            return count
        }
        /// What's drawn of it on the display: at rest most of the notch is past its top.
        func seen(_ path: Path) -> CGRect { path.intersection(Path(CGRect(x: 0, y: 0, width: 2304, height: 1296))).boundingRect }
        let notch = CGSize(width: 185, height: 32), rest = seen(TourShape.resting(notch, x: 1152).path(in: .zero))
        func isSame(_ one: CGRect, _ other: CGRect, by far: CGFloat = 1) -> Bool {
            abs(one.minX - other.minX) < far && abs(one.maxX - other.maxX) < far && abs(one.minY - other.minY) < far && abs(one.maxY - other.maxY) < far
        }
        let hello = CGRect(x: 962, y: 478, width: 380, height: 340), lesson = CGRect(x: 912, y: 40, width: 480, height: 149)
        for (card, corner, isThere) in [(hello, 44.0, false), (hello, 44, true), (lesson, 36, true)] {
            let flight = TourFlight(card: card, corner: corner, notch: notch, center: 1152, isThere: isThere)
            #expect(isSame(seen(TourFlightShape(flight: flight, time: 0).path(in: .zero)), card))
            #expect(isSame(flight.liquid(at: 0.001).path().boundingRect.intersection(card.insetBy(dx: -4, dy: -4)), card, by: 5))
            // Nothing jumps as the real notch takes its place, but for the ends of its flare, too thin to see, nor is
            // any of it past the top of the screen.
            #expect(isSame(flight.liquid(at: flight.ends - 0.001).path().boundingRect, rest, by: 2))
            let times = stride(from: 0.01, to: flight.ends, by: 0.02).map { ($0, flight.liquid(at: $0).path()) }
            #expect(times.allSatisfy { $0.1.boundingRect.minY >= 0 && $0.1.boundingRect.width < card.width + 30 })
            // Once it touches the notch, or what comes down to it from the top of the screen, they're one for good.
            let joined = times.first { $0.1.boundingRect.minY < 1 && pieces($0.1) == 1 }?.0 ?? .infinity
            #expect(times.allSatisfy { pieces($0.1) <= ($0.0 < joined ? 2 : 1) && ($0.0 >= joined || !isThere || pieces($0.1) == 2) })
            #expect(joined <= flight.touch + 0.02)
            // Its bottom goes on up from there as it came, slower and slower: nothing of it stops, or goes at once.
            let bottoms = stride(from: flight.touch - 0.1, to: flight.ends, by: 1 / 60.0).map { flight.liquid(at: $0).path().boundingRect.maxY }
            let steps = zip(bottoms, bottoms.dropFirst()).map { $0 - $1 }
            #expect(zip(steps, steps.dropFirst()).allSatisfy { abs($0 - $1) < 45 })
            // It splashes into the notch that's there, and comes out again a little.
            #expect(!isThere || steps.contains { $0 < -0.5 })
        }
        // A drop on its way, longer than it's wide.
        let up = TourFlight(card: hello, corner: 44, notch: notch, center: 1152, isThere: false), drop = up.liquid(at: 0.25).path().boundingRect
        #expect((60...90).contains(drop.width) && (1.2...2.2).contains(drop.height / drop.width) && abs(drop.midX - 1152) < 1)
        let pour = TourPour(card: lesson, corner: 36, notch: notch, center: 1152)
        #expect(isSame(pour.liquid(at: 0).path().boundingRect, rest, by: 2))
        let times = stride(from: 0.01, to: pour.parts, by: 0.01).map { pieces(pour.liquid(at: $0).path()) }
        #expect(times.first == 1 && times.last == 2 && zip(times, times.dropFirst()).allSatisfy(<=))
        #expect(isSame(pour.liquid(at: pour.ends).block?.rect ?? .zero, lesson))
    }

    /// The sharpest turn of an outline within a couple of points, in degrees, under the top of the screen.
    private func sharpest(_ path: Path) -> Double {
        var lines: [[CGPoint]] = []
        path.forEach { element in
            switch element {
            case .move(let to): lines.append([to])
            case .line(let to): lines[lines.count - 1].append(to)
            case .quadCurve(let to, let by):
                let from = lines[lines.count - 1].last ?? to
                for part in stride(from: 0.125, through: 1, by: 0.125) {
                    let left = 1 - part
                    lines[lines.count - 1].append(
                        CGPoint(
                            x: left * left * from.x + 2 * left * part * by.x + part * part * to.x,
                            y: left * left * from.y + 2 * left * part * by.y + part * part * to.y))
                }
            default: break
            }
        }
        var most = 0.0
        for line in lines where line.count > 8 {
            // Clear of the top of the screen, which cuts it off square, and of the notch's own small flare there.
            for one in line.indices where line[one].y > 9 {
                let from = line[(one + line.count - 1) % line.count], here = line[one], to = line[(one + 1) % line.count]
                guard hypot(here.x - from.x, here.y - from.y) > 0.05, hypot(to.x - here.x, to.y - here.y) > 0.05 else { continue }
                let turn = atan2(to.y - here.y, to.x - here.x) - atan2(here.y - from.y, here.x - from.x)
                most = max(most, abs(atan2(sin(turn), cos(turn))) * 180 / .pi)
            }
        }
        return most
    }

    @Test("Nothing of the welcome or of a card has a corner as it goes into the notch or comes out of it, and a card comes out of the splash where that is")
    func noCorners() {
        let notch = CGSize(width: 185, height: 32)
        let hello = CGRect(x: 962, y: 478, width: 380, height: 340), lesson = CGRect(x: 926, y: 42, width: 452, height: 149)
        for (card, corner, isThere) in [(hello, 44.0, true), (hello, 44, false), (lesson, 36, true)] {
            let flight = TourFlight(card: card, corner: corner, notch: notch, center: 1152, isThere: isThere)
            for time in stride(from: 0.05, to: flight.ends, by: 0.01) {
                let sharp = sharpest(flight.liquid(at: time).path())
                #expect(sharp < 25, "\(sharp)° at \(time), camera \(isThere)")
            }
            guard card == hello else { continue }
            // Where there was no notch, it's just as large as that from when it takes over: past it, corners show.
            if !isThere {
                #expect(
                    stride(from: flight.lands, to: flight.ends, by: 0.02).allSatisfy {
                        let block = flight.liquid(at: $0).block?.rect ?? .zero
                        return abs(block.width - notch.width) < 0.01 && abs(block.maxY - notch.height) < 0.01
                    })
            }
            // From another window's middle it's the same, moved.
            let since = flight.takesOver - flight.touch + TourFlight.pours, moved = flight.moved(to: 320)
            let pour = TourPour(card: lesson.offsetBy(dx: 320 - 1152, dy: 0), corner: 36, notch: notch, center: 320, splash: moved, since: since)
            let left = flight.liquid(at: flight.touch + since).path().boundingRect, first = pour.liquid(at: 0.001).path().boundingRect
            #expect(abs(left.maxY - first.maxY) < 2 && abs(left.width - first.width) < 2 && abs(first.midX - 320) < 1)
            for time in stride(from: 0.01, to: pour.ends, by: 0.01) {
                let sharp = sharpest(pour.liquid(at: time).path())
                #expect(sharp < 25, "\(sharp)° at \(time), coming out, camera \(isThere)")
            }
        }
    }

    @Test("A card's words stay within it as it folds and as it spreads, and are left alone while it's still or not measured yet")
    func fold() {
        let notch = CGSize(width: 185, height: 32), hello = CGRect(x: 962, y: 478, width: 380, height: 340), lesson = CGRect(x: 912, y: 42, width: 480, height: 149)
        /// Where the words are drawn: they're in the middle of the card, as large as it, until they're moved.
        func words<Moving: TourMovingCard>(_ shape: Moving) -> CGRect {
            let size = shape.card.size, corners = [CGPoint.zero, CGPoint(x: size.width, y: size.height)].map { $0.applying(TourFold(shape: shape).effectValue(size: size)) }
            return CGRect(x: corners[0].x, y: corners[0].y, width: corners[1].x - corners[0].x, height: corners[1].y - corners[0].y)
                .offsetBy(dx: shape.card.minX, dy: shape.card.minY)
        }
        func follow<Moving: TourMovingCard>(_ shape: Moving) -> Bool {
            guard let moved = shape.moved else { return words(shape) == shape.card }
            let words = words(shape)
            return moved.insetBy(dx: -0.01, dy: -0.01).contains(words) && abs(words.midX - moved.midX) < 0.01 && abs(words.width / words.height - shape.card.width / shape.card.height) < 0.01
        }
        for isThere in [false, true] {
            let flight = TourFlight(card: hello, corner: 44, notch: notch, center: 1152, isThere: isThere)
            #expect(stride(from: 0, to: flight.ends, by: 0.01).allSatisfy { follow(TourFlightShape(flight: flight, time: $0)) })
            #expect(words(TourFlightShape(flight: flight, time: 0.1)).width < 300)
        }
        func turned(_ turn: Double, _ card: CGRect) -> TourPourShape { TourPourShape(card: card, corner: 36, notch: notch, center: 1152, turn: turn, alone: true) }
        #expect(stride(from: 0, through: 3, by: 0.01).allSatisfy { follow(turned($0, lesson)) })
        #expect(words(turned(0.2, lesson)).width < 200 && words(turned(1.1, lesson)).width < 400)
        // Buttons drawn where there's no place at all crash the app.
        let unmeasured = CGRect(x: 912, y: 42, width: 480, height: 0)
        #expect(stride(from: 0, through: 2, by: 0.1).allSatisfy { TourFold(shape: turned($0, unmeasured)).effectValue(size: lesson.size).isIdentity })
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
        // What's behind is drawn straight in toward the card on every side, most at its edge and not at all past the lens.
        let bend = try #require(ShadowBlurView.bend(around: path, in: size, stands: true)), data = try #require(bend.dataProvider?.data as Data?)
        func moved(_ x: CGFloat, _ y: CGFloat) -> CGSize {
            let at = Int(y) * bend.bytesPerRow + Int(x) * 4
            return CGSize(width: CGFloat(data[at]) - ShadowBlurView.still, height: CGFloat(data[at + 1]) - ShadowBlurView.still)
        }
        let edge = moved(card.midX, card.maxY + 1), further = moved(card.midX, card.maxY + 4)
        #expect(edge.height < -50 && abs(edge.width) < 4 && further.height < -10 && further.height > edge.height * 0.7)
        #expect(moved(card.midX, card.minY - 1).height > 50 && moved(card.minX - 1, card.midY).width > 50 && moved(card.maxX + 1, card.midY).width < -50)
        // Round a corner too, and never along it, which twisted what's there.
        let slant = 0.5.squareRoot(), inset = 36 * (1 - slant) - 3 * slant, corner = moved(card.minX + inset, card.maxY - inset)
        #expect(corner.width > 12 && corner.height < -12 && abs(corner.width + corner.height) < 8)
        let past = OpenShadow.lens.reach + 2
        #expect(moved(card.midX, card.maxY + past) == .zero && moved(card.minX - past, card.midY) == .zero && moved(4, 4) == .zero)
        // Everything out there shows once and in order, so nothing moving past runs backwards.
        let shown = stride(from: 0, through: past, by: 0.25).map { $0 - OpenShadow.lens.amount * OpenShadow.lens(at: $0) }
        #expect(zip(shown, shown.dropFirst()).allSatisfy { $0 < $1 })
        // In a window as tall as it may have to go down, only around the card.
        let view = ShadowBlurView(frame: CGRect(x: 0, y: 0, width: 440 + room * 4, height: 640 + room * 2)), there = card.offsetBy(dx: room, dy: 42)
        view.set(amount: 1, stands: true) { _ in CGPath(roundedRect: there, cornerWidth: 36, cornerHeight: 36, transform: nil) }
        let backdrop = try #require(view.layer?.sublayers?.first)
        #expect(!backdrop.isHidden && backdrop.frame == there.insetBy(dx: -room, dy: -room))
        view.set(amount: 0, stands: true) { _ in path }
        #expect(backdrop.isHidden)
    }

    @Test("A card takes its shadow along as it folds, so nothing of it is left where the card was, and has it whole again the next time")
    func shadowFolds() async throws {
        _ = NSApplication.shared
        let place = TourCardPlace(), size = CGSize(width: 480, height: 280)
        let card = HangingCard(place: place, closed: CGSize(width: 185, height: 32), pushed: 0, width: 300, window: size) { Color.clear.frame(width: 300, height: 100) }
        let panel = TourPanel(frame: CGRect(origin: CGPoint(x: 200, y: 200), size: size), content: NSHostingView(rootView: card))
        (panel.ignoresMouseEvents, panel.isReleasedWhenClosed) = (true, false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        func find(in view: NSView) -> ShadowBlurView? { view as? ShadowBlurView ?? view.subviews.lazy.compactMap { find(in: $0) }.first }
        /// How wide it is in the window, and whether it shows.
        func shadow() -> (wide: CGFloat, shows: Bool) {
            guard let content = panel.contentView, let layer = find(in: content)?.layer, let around = layer.sublayers?.first, let all = content.layer else { return (0, false) }
            return (around.convert(around.bounds, to: all).width, !around.isHidden)
        }
        for _ in 0..<2 {
            place.out = true
            try await settle("Its shadow never came") { shadow().shows }
            #expect(shadow().wide > 300)
            place.out = false
            try await settle("Its shadow stayed as wide as the card") { shadow().wide < 150 && !shadow().shows }
        }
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

    @Test("The tour's notch is made before the welcome goes up to it, once and out of sight, and goes if it's skipped")
    func madeBefore() async throws {
        let windows = { NSApplication.shared.windows.filter(\.isVisible) }, before = windows()
        let manager = NotchManager(nowPlaying: .demo(.tour, looksUpSong: false)), song = NowPlaying.demo(.tour, looksUpSong: false)
        manager.readyTour(playing: song)
        #expect(manager.tour == nil)
        manager.beginTour()
        manager.readyTour(playing: song)
        let notch = try #require(manager.tour), made = windows().filter { !before.contains($0) }
        #expect(notch.touring && !made.isEmpty && made.allSatisfy { $0.alphaValue == 0 && $0.contentView?.isAccessibilityHidden() == true })
        manager.readyTour(playing: song)
        #expect(manager.tour === notch)
        // With the notch off, none shows on this Mac's own display after it.
        let defaults = UserDefaults.standard, isOn = defaults.object(forKey: Preferences.notchEnabled)
        defaults.set(false, forKey: Preferences.notchEnabled)
        manager.endTour()
        defaults.set(isOn, forKey: Preferences.notchEnabled)
        #expect(manager.tour == nil)
        try await settle("Its windows stayed") { !made.contains(where: \.isVisible) }
    }

    /// The user, 2026-12-27: "on the onboarding none should show besides the simulated ones".
    @Test("Only the tour's display has a notch while it's open, whatever is set for it, and after it every one that's to")
    func others() {
        func isWanted(_ display: String, isBuiltIn: Bool = false, enabled: Bool = true, hidden: Set<String> = [], tour: String? = nil) -> Bool {
            NotchManager.isWanted(on: display, isBuiltIn: isBuiltIn, enabled: enabled, hidden: hidden, tour: tour)
        }
        #expect(isWanted("main", enabled: false, hidden: ["main"], tour: "main"))
        #expect(!isWanted("laptop", isBuiltIn: true, tour: "main") && !isWanted("other", tour: "main"))
        #expect(isWanted("laptop", isBuiltIn: true, hidden: ["laptop"]) && isWanted("other") && !isWanted("other", hidden: ["other"]))
        #expect(!isWanted("laptop", isBuiltIn: true, enabled: false))
    }

    @Test("The liquid's whole way is handed to macOS before it leaves, and plays on with Glance too busy to draw")
    func playsByItself() throws {
        let frames = TourFrames(lasts: 0.5, appears: true, goes: true) { Path(CGRect(x: 0, y: 0, width: 10 + $0 * 100, height: 10)) }
        // Nothing before it and nothing after, and two for each frame of the fastest display.
        #expect(frames.paths.count == 121 && frames.paths.first?.isEmpty == true && frames.paths.last?.isEmpty == true)
        #expect(zip(frames.paths.dropFirst(), frames.paths.dropFirst(2).dropLast()).allSatisfy { $0.boundingBox.width < $1.boundingBox.width })

        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 80, height: 20), styleMask: .borderless, backing: .buffered, defer: false)
        (window.isReleasedWhenClosed, window.ignoresMouseEvents) = (false, true)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        let view = TourBlackView(frame: CGRect(x: 0, y: 0, width: 80, height: 20)), still = CGPath(rect: CGRect(x: 0, y: 0, width: 5, height: 5), transform: nil)
        window.contentView = view
        window.orderFrontRegardless()
        defer { window.close() }
        // Slow enough not to be over by the last look at it, however late macOS wakes this.
        let slow = TourFrames(lasts: 2, appears: true, goes: true) { Path(CGRect(x: 0, y: 0, width: 10 + $0 * 400, height: 10)) }
        view.show(still, TourRun(frames: slow, begins: CACurrentMediaTime()))
        CATransaction.flush()
        let black = try #require(view.layer?.sublayers?.compactMap { $0 as? CAShapeLayer }.first)
        // As it is on screen, with this thread held up all along.
        var widths: [CGFloat] = []
        for _ in 0..<4 {
            usleep(90_000)
            // Only for the clock it's read by: nothing of it is drawn here.
            CATransaction.flush()
            widths.append(black.presentation()?.path?.boundingBox.width ?? 0)
        }
        #expect(zip(widths, widths.dropFirst()).allSatisfy(<) && widths[0] > 10)
        // Told the same again, it doesn't begin anew; without one, it's what it is while still.
        view.show(still, nil)
        CATransaction.flush()
        #expect(black.animationKeys()?.isEmpty != false && black.path == still)
    }

    @Test("The words go with the liquid by themselves: folded as it is, faded, and left there at the end")
    func wordsServed() throws {
        let place = CGAffineTransform(scaleX: 0.5, y: 0.5)
        let frames = TourFrames(lasts: 0.4, fade: .init(shows: true, after: 0.1, takes: 0.2), words: { $0 < 0.39 ? place : .identity }) { _ in Path() }
        #expect(frames.moves.count == frames.paths.count && CATransform3DEqualToTransform(frames.moves[0], CATransform3DMakeAffineTransform(place)))
        let view = TourServedView(rootView: AnyView(Text(verbatim: "Words")))
        view.frame = CGRect(x: 0, y: 0, width: 80, height: 20)
        view.wantsLayer = true
        view.show(nil, shows: false)
        #expect(view.alphaValue == 0)
        let run = TourRun(frames: frames, begins: CACurrentMediaTime())
        view.show(run, shows: false)
        #expect(view.alphaValue == 1 && Set(view.layer?.animationKeys() ?? []).isSuperset(of: ["words", "fade"]))
        let back = TourFrames(lasts: 0.4, fade: .init(shows: false, after: 0, takes: 0.1), words: { _ in place }) { _ in Path() }
        view.show(TourRun(frames: back, begins: CACurrentMediaTime()), shows: true)
        #expect(view.alphaValue == 0)
        view.show(nil, shows: true)
        #expect(view.alphaValue == 1 && view.layer?.animation(forKey: "words") == nil)
    }

    @Test("What a picture sets for itself stays as the card is drawn again: right to left, the pointer went missing")
    func picturesKeepTheirDirection() async throws {
        final class Beat: ObservableObject { @Published var count = 0 }
        /// A pointer 20 points into a picture, which is drawn left to right whichever way the words read.
        struct Picture: View {
            @ObservedObject var beat: Beat
            let seen: (CGFloat) -> Void
            var body: some View {
                TimelineView(.animation) { _ in
                    Color.white
                        .frame(width: 10, height: 10)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.frame(in: .global).minX
                        } action: {
                            seen($0)
                        }
                        .offset(x: 20 + CGFloat(beat.count))
                }
                .frame(width: 100, height: 20, alignment: .topLeading)
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        struct Card: View {
            @ObservedObject var beat: Beat
            let picture: Beat
            let seen: (CGFloat) -> Void
            var body: some View {
                TourServed(run: nil, shows: true) { Picture(beat: picture, seen: seen).padding(.top, CGFloat(beat.count) * 0) }
                    .frame(width: 100, height: 20)
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
        _ = NSApplication.shared
        let card = Beat(), picture = Beat()
        var places: [CGFloat] = []
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let panel = TourPanel(
            frame: CGRect(x: screen.frame.minX, y: screen.frame.minY, width: 100, height: 20),
            content: NSHostingView(rootView: Card(beat: card, picture: picture) { places.append($0) }))
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let first = await eventually(timeout: .seconds(2)) { places.last == 20 }
        #expect(first, "drawn at \(places)")
        for count in 1...3 {
            card.count = count
            try await Task.sleep(for: .milliseconds(60))
            picture.count = count
            let there = await eventually(timeout: .seconds(2)) { places.last == 20 + CGFloat(count) }
            #expect(there, "drawn at \(places)")
        }
    }

    @Test("One step's words fade out before the next one's come in")
    func stepsFade() async throws {
        Preferences.registerDefaults()
        let access = TourAccess(dialogs: { [] }, read: { _, _ in .granted }, ask: { _, _ in })
        let lessons = TourLessons(permissions: .shared, access: access, tray: .empty(), dragged: {}, ended: {})
        lessons.start()
        defer { lessons.end() }
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true), place = TourCardPlace()
        place.out = true
        let host = NotchHostingView(rootView: TourCard(progress: lessons.progress, model: model, place: place, lessons: lessons))
        host.sizingOptions = []
        // Nothing fades out of a window: in one behind the wallpaper, taking nothing from the real pointer.
        let screen = try #require(NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.main)
        let panel = TourPanel(frame: CGRect(origin: screen.frame.origin, size: TourCard.window), content: host)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        /// How much of the title shows: as much as whatever is drawn in its place, with all that's in.
        func light() -> Float {
            guard let root = host.layer, place.frame.height > 0 else { return 0 }
            let title = CGRect(
                x: place.frame.minX + TourCard.room * 2 + TourPicture.size.width - 4, y: place.frame.minY + TourCard.room - 8, width: TourCard.column + 8, height: 28)
            func most(_ layer: CALayer, _ through: Float) -> Float {
                let shows = layer.isHidden ? 0 : through * layer.opacity
                let own = layer.contents != nil && title.contains(layer.convert(layer.bounds, to: root)) ? shows : 0
                return (layer.sublayers ?? []).reduce(own) { max($0, most($1, shows)) }
            }
            return most(root, 1)
        }
        try await settle("No title on the card") { light() > 0.9 }
        // Another step should the Mac have been too busy to draw this one's fade.
        var least: Float = 1
        for turn in 0..<6 where least > 0.4 {
            turn.isMultiple(of: 2) ? lessons.goOn() : lessons.goBack()
            let since = ContinuousClock.now
            while .now - since < .seconds(0.5) {
                least = min(least, light())
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        #expect(least < 0.4)
        try await settle("The next step's title never came") { light() > 0.9 }
    }

    @Test("A drawing holds still while desktops slide, and goes on from there")
    func holds() {
        let clock = TourLoop<EmptyView>.Clock(), start = Date(timeIntervalSinceReferenceDate: 1000)
        #expect(clock.gone(at: start, held: false) == 0 && clock.gone(at: start + 2, held: false) == 2)
        #expect(clock.gone(at: start + 3, held: true) == 3 && clock.gone(at: start + 5, held: true) == 3)
        #expect(clock.gone(at: start + 6, held: false) == 3 && clock.gone(at: start + 7, held: false) == 4)
    }

    @Test("Three fingers on the trackpad begin a slide, which is over a little after they lift")
    func calm() async throws {
        let calm = TourCalm()
        calm.touched(false)
        #expect(!calm.isSliding)
        calm.touched(true)
        #expect(calm.isSliding)
        calm.touched(false)
        #expect(calm.isSliding)
        // Down again before the first is over, it's one slide.
        calm.touched(true)
        try await Task.sleep(for: .seconds(1.3))
        #expect(calm.isSliding)
        calm.touched(false)
        try await settle("Never over") { !calm.isSliding }
        calm.touched(true)
        calm.end()
        #expect(!calm.isSliding)
    }

    @Test("The tour's windows are on none of the desktops, so they stay on the display as those slide, however they're put in order")
    func staysOnItsDisplay() async throws {
        _ = NSApplication.shared
        let skyLight = try #require(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY))
        let connection = unsafeBitCast(try #require(dlsym(skyLight, "SLSMainConnectionID")), to: (@convention(c) () -> Int32).self)()
        let copy = unsafeBitCast(
            try #require(dlsym(skyLight, "SLSCopySpacesForWindows")), to: (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?).self)
        // 7: every kind there is, but for a layer beside them.
        func desktops(_ window: NSWindow) -> Int {
            RunLoop.main.run(until: .now + 0.1)
            return (copy(connection, 7, [window.windowNumber] as CFArray)?.takeRetainedValue() as? [NSNumber])?.count ?? -1
        }
        let frame = CGRect(x: 200, y: 200, width: 20, height: 20), hidden = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        let panel = TourPanel(frame: frame, content: NSView()), other = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        other.collectionBehavior = panel.collectionBehavior
        for window in [panel, other] {
            (window.level, window.ignoresMouseEvents, window.isReleasedWhenClosed) = (hidden, true, false)
            window.orderFrontRegardless()
        }
        defer { [panel, other].forEach { $0.orderOut(nil) } }
        #expect(desktops(other) > 0)
        #expect(desktops(panel) == 0)
        // As it goes under what macOS asks with, and comes back.
        panel.order(.below, relativeTo: other.windowNumber)
        #expect(desktops(panel) == 0)
        panel.level = NSWindow.Level(rawValue: hidden.rawValue - 1)
        #expect(desktops(panel) == 0)
        panel.orderOut(nil)
        panel.orderFrontRegardless()
        #expect(desktops(panel) == 0)
        // Gone in the middle of a slide, it's clear at once and never handed to the desktops, which would show the last
        // of it until they're done.
        panel.orderOut(nil)
        #expect(panel.alphaValue == 0)
        for _ in 0..<4 { #expect(desktops(panel) == 0) }
        try await settle("It stayed") { !panel.isVisible }
        #expect(desktops(panel) <= 0)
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

extension Tray {
    /// Nothing a test does is kept in the tray of whoever's Mac it runs on.
    static func empty() -> Tray { Tray(folder: FileManager.default.temporaryDirectory.appending(path: "GlanceTray-\(UUID().uuidString)")) }
}
