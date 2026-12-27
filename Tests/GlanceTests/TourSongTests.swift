//
//  TourSongTests.swift
//  GlanceTests
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// None of these tells macOS anything: a script stands in for the program that would, or macOS would take the made-up song
/// for what plays.
@MainActor
struct TourSongTests {
    init() { _ = NSApplication.shared }

    private let folder = FileManager.default.temporaryDirectory.appending(path: "Glance-tour-song-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// It keeps what it's told, a line each.
    private func program(_ script: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appending(path: "program")
        try Data("#!/bin/sh\ncd '\(folder.path)'\n\(script)".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        return program
    }

    private func told() -> [TourSong.Order] {
        let lines = (try? String(contentsOf: folder.appending(path: "told"), encoding: .utf8))?.split(separator: "\n") ?? []
        return lines.compactMap { try? JSONDecoder().decode(TourSong.Order.self, from: Data($0.utf8)) }
    }

    @Test("macOS is told the tour's song as it is, again only as it changes, and what macOS's player asks for is done")
    func tells() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // Asks for one thing after each it's told.
        let program = try program(
            "for ask in pause 'seek 30' play; do read -r line; echo \"$line\" >> told; echo ready; echo \"$ask\"; done; while read -r line; do echo \"$line\" >> told; done; touch over")
        let song = NowPlaying.demo(.tour, looksUpSong: false)
        let macOS = try #require(TourSong(song, clips: TourClips { _ in nil }, program: program))
        #expect(await macOS.isThere())
        try await settle("Not told of every change") { told().count == 4 }
        let told = told(), now = Date.now.timeIntervalSinceReferenceDate
        #expect(told.allSatisfy { $0.title == song.title && $0.artist == song.artist && $0.album == song.album && $0.length == song.duration && $0.sound == nil })
        #expect(told.map { $0.stopped == nil } == [true, false, false, true])
        let paused = try #require(told[2].stopped) - told[2].start
        #expect(abs(paused - 30) < 0.5 && song.isPlaying && abs(now - told[3].start - song.position(at: .now)) < 0.5)
        if song.artwork != nil {
            let picture = try #require(told[0].picture)
            #expect(NSImage(contentsOfFile: picture) != nil)
        }
        song.objectWillChange.send()
        try await Task.sleep(for: .seconds(0.2))
        #expect(self.told().count == 4)
        // Over for macOS as it's over here, and nothing's left to be taken for what plays.
        macOS.leave()
        try await settle("Never quits") { FileManager.default.fileExists(atPath: folder.appending(path: "over").path) }
    }

    @Test("Half a minute of it goes along for macOS's own bars, fetched once for the whole tour, and it begins again once its pill is up")
    func sounds() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var asked: [String] = []
        let clips = TourClips { song in
            asked.append(song.title)
            return Data(song.title.utf8)
        }
        let program = try program("while read -r line; do echo \"$line\" >> told; echo ready; done")
        let song = NowPlaying(followsPlayers: false)
        song.receive(Data("{\"title\": \"Paranoid\", \"artist\": \"Black Sabbath\", \"playing\": true, \"app\": \"com.example.player\", \"artwork\": \"\"}\n".utf8))
        func heard(_ order: TourSong.Order?) -> String? { order?.sound.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } }
        for _ in 1...2 {
            try? FileManager.default.removeItem(at: folder.appending(path: "told"))
            let macOS = try #require(TourSong(song, clips: clips, program: program))
            try await settle("Its sound never comes") { heard(told().last) == "Paranoid" }
            // At once, whether or not its sound is there.
            #expect(told()[0].sound == nil && told()[0].stopped == nil && told().count == 2)
            macOS.beginAgain(after: .seconds(0.05))
            try await settle("Never begins again") { told().count == 4 }
            let last = told().suffix(2)
            #expect(last.map { $0.stopped == nil } == [false, true] && abs(last.first!.start - last.last!.start) < 0.2 && heard(last.last) == "Paranoid")
            macOS.leave()
        }
        #expect(asked == ["Paranoid"] && song.isPlaying)
        // A song of no album of the tour's has none.
        #expect(await clips.clip(of: "Someone's own") == nil && asked.count == 1)
    }

    @Test("Without the program, or with one that quits, there's no waiting for macOS's pill, and Glance goes on")
    func fails() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let song = NowPlaying.demo(.tour, looksUpSong: false)
        let clips = TourClips { _ in nil }
        #expect(TourSong(song, clips: clips, program: folder.appending(path: "none")) == nil)
        let macOS = try #require(TourSong(song, clips: clips, program: program("exit 1")))
        let start = ContinuousClock.now
        #expect(await !macOS.isThere())
        #expect(ContinuousClock.now - start < .seconds(2))
        // Told something once it has quit.
        song.togglePlayPause()
        try await Task.sleep(for: .seconds(0.1))
        macOS.leave()
    }

    @Test("It's news for macOS if it's another song or cover, paused or playing again, or somewhere else in it")
    func news() {
        let song = TourSong.Order(title: "Paranoid", artist: "Black Sabbath", album: "Paranoid", length: 172, start: 100, stopped: nil, picture: "cover-1")
        func isNews(now: Double = 130, _ change: (inout TourSong.Order) -> Void) -> Bool {
            var next = song
            change(&next)
            return next.isNews(after: song, now: now)
        }
        #expect(song.isNews(after: nil, now: 130) && !isNews { _ in })
        #expect(isNews { $0.title = "Iron Man" } && isNews { $0.picture = "cover-2" } && isNews { $0.picture = nil } && isNews { $0.sound = "clip" })
        #expect(isNews { $0.stopped = 130 } && isNews { $0.start = 90 } && !isNews { $0.start = 100.2 })
        // Paused, it stays where it is, however late it's said again.
        var paused = song, later = song
        (paused.stopped, later.start, later.stopped) = (130, 160, 190)
        #expect(!later.isNews(after: paused, now: 190))
    }

    @Test("macOS's own music pill shows while it has the tour's song, and none of the others")
    func pill() {
        let playing = MenuBarLiveActivities.nowPlayingPill, seen: Set<String> = ["com.example.timer"]
        let all = MenuBarLiveActivities.hidden(seen: seen, tours: true, tourPill: nil)
        #expect(all.isSuperset(of: [playing, MenuBarLiveActivities.voiceMemos, MenuBarLiveActivities.airDrop, "com.example.timer"]))
        #expect(MenuBarLiveActivities.hidden(seen: seen, tours: true, tourPill: playing) == all.subtracting([playing]))
    }

    @Test("What the Mac really plays stays in the notch while macOS is told of the tour's song")
    func ignored() {
        let player = NowPlaying(followsPlayers: false)
        func report(_ title: String, from app: String) {
            player.receive(Data("{\"title\": \"\(title)\", \"artist\": \"Someone\", \"playing\": true, \"app\": \"\(app)\", \"artwork\": \"\"}\n".utf8))
        }
        report("Mine", from: "com.example.player")
        #expect(player.title == "Mine" && player.appBundleID == "com.example.player")
        #expect(TourSong.players.count == 2)
        for one in TourSong.players {
            report("Made up", from: one)
            #expect(player.title == "Mine" && player.appBundleID == "com.example.player")
        }
        report("Next", from: "com.example.player")
        #expect(player.title == "Next")
    }

    private func read(_ path: String) throws -> String {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: sources.appending(path: path), encoding: .utf8)
    }

    @Test("The program goes by the names Glance knows it by, and takes what it's told")
    func sameProgram() throws {
        let signed = try #require(read("build.sh").components(separatedBy: "\n").first { $0.contains("--identifier") && $0.contains("GlancePills") })
        #expect(TourSong.players.contains { signed.contains("--identifier \($0) ") } && !signed.contains("--identifier \(MenuBarLiveActivities.glance) "))
        #expect(try read("Sources/GlancePills/Mac/Song.swift").contains("\"\(MenuBarLiveActivities.glance)\" as CFString"))
        let said = Swift.Mirror(reflecting: TourSong.Order(title: "", artist: "", album: "", length: 0, start: 0, stopped: nil, picture: nil)).children
        let taken = try #require(read("Sources/GlancePills/Show.swift").components(separatedBy: "struct Order: Decodable {").last?.components(separatedBy: "\n}").first)
        for name in said.compactMap(\.label) { #expect(taken.contains(" \(name)"), "\(name)") }
    }

    @Test("Each of the others is asked of the program that has Apple's code for it, and both programs come with Glance")
    func programs() throws {
        guard #available(macOS 27.3, *) else { return }
        let build = try read("build.sh")
        for (program, side) in [(PillsHelper.program, "Mac"), (PillsHelper.catalyst, "Catalyst")] {
            let made = try read("Sources/GlancePills/\(side)/Pills.swift")
            for kind in ApplePill.Kind.allCases { #expect(made.contains("case \"\(kind.rawValue)\": ") == (kind.program == program), "\(kind)") }
            #expect(build.contains("\"$APP/Contents/Helpers/\(program.lastPathComponent)\""))
        }
    }
}
