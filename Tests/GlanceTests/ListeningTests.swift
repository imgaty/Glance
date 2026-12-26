//
//  ListeningTests.swift
//  GlanceTests
//
//  Created by Gaty on 26/12/2026.
//

import AVFoundation
import Testing

@testable import Glance

/// The waveforms' listening, in music and on a call: asked for where there's first something to hear, taken up as soon
/// as it's allowed, and tried again while an app has no sound yet.
@Suite("Listening")
@MainActor
struct ListeningTests {
    /// Stands in for the Mac's sound, and for what macOS answers.
    @MainActor
    final class Mac {
        var state: Permissions.State
        var asked = 0
        /// Those listened to, one after another, and the ones that can't be, as macOS knows of no sound of theirs.
        var heard: [pid_t] = []
        var silent: Set<pid_t> = []
        private(set) var tries = 0
        private(set) var publish: ((AudioReading) -> Void)?

        init(_ state: Permissions.State) { self.state = state }

        final class Ear: Listening { func stop() {} }

        var hearing: AppHearing {
            AppHearing(state: { self.state }, ask: { self.asked += 1 }) { pid, publish, failed in
                self.tries += 1
                if self.silent.contains(pid) {
                    failed()
                } else {
                    self.heard.append(pid)
                    self.publish = publish
                }
                return Ear()
            }
        }
    }

    @Test("Music has macOS ask as it plays, should the welcome not have, and its bars move as soon as that's allowed")
    func asksAsMusicPlays() async throws {
        let mac = Mac(.notDetermined), levels = AudioLevels(hearing: mac.hearing)
        levels.follow(pid: 7, playing: false)
        #expect(mac.asked == 0)
        levels.follow(pid: 7, playing: true)
        #expect(mac.asked == 1 && mac.heard.isEmpty)
        mac.state = .granted
        levels.permissionChanged()
        #expect(mac.heard == [7])
        mac.publish?(AudioReading(levels: [1, 1, 1, 1, 1, 1], beat: 0))
        try await settle("The bars never moved") { levels.levels == [1, 1, 1, 1, 1, 1] }
        // Listened to already: nothing starts over as the welcome ends.
        levels.lookAgain()
        #expect(mac.heard == [7] && mac.asked == 1)
    }

    @Test("Turned down, nothing's asked again")
    func turnedDown() {
        let mac = Mac(.denied), levels = AudioLevels(hearing: mac.hearing)
        levels.follow(pid: 7, playing: true)
        levels.lookAgain()
        #expect(mac.asked == 0 && mac.tries == 0)
    }

    @Test("A player just opened, with no sound macOS knows of yet, is tried again until it has")
    func triesAgain() async throws {
        let mac = Mac(.granted), levels = AudioLevels(hearing: mac.hearing)
        mac.silent = [7]
        levels.follow(pid: 7, playing: true)
        #expect(mac.tries == 1 && mac.heard.isEmpty)
        mac.silent = []
        try await settle("It was never tried again") { mac.heard == [7] }
        // Paused before that, it isn't.
        mac.silent = [8]
        levels.follow(pid: 8, playing: true)
        levels.follow(pid: 8, playing: false)
        let tries = mac.tries
        try await Task.sleep(for: AudioLevels.pause + .milliseconds(300))
        #expect(mac.tries == tries)
    }

    @Test("A call already going on is listened to once that's allowed, and again if it couldn't be")
    func callGoingOn() async throws {
        let mac = Mac(.notDetermined)
        let voices = CallVoices(hearing: mac.hearing, microphone: MicrophoneAccess(state: { .denied })) { _ in 9 }
        voices.start(callIn: "made.up", microphone: true)
        defer { voices.stop() }
        try await settle("Nothing was asked on the call") { mac.asked == 1 }
        mac.state = .granted
        mac.silent = [9]
        voices.lookAgain()
        try await settle("It wasn't listened to once it was allowed") { mac.tries == 1 }
        mac.silent = []
        try await settle("It was never tried again") { mac.heard == [9] }
        voices.lookAgain()
        try await Task.sleep(for: .milliseconds(200))
        #expect(mac.heard == [9])
    }

    @Test("On a call as the welcome opens, the microphone is asked for once that's over")
    func microphoneAfterWelcome() async throws {
        var welcomes = true, requests = 0
        let access = MicrophoneAccess(state: { .notDetermined }, waits: { welcomes }) {
            requests += 1
            return false
        }
        let voices = CallVoices(hearing: Mac(.denied).hearing, microphone: access) { _ in 9 }
        voices.start(callIn: "made.up", microphone: true)
        defer { voices.stop() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(requests == 0)
        welcomes = false
        voices.lookAgain()
        try await settle("It was never asked for") { requests == 1 }
    }

    @Test("A call off, or read off macOS's own popup, is never listened to")
    func neverListened() async throws {
        let mac = Mac(.granted)
        let voices = CallVoices(hearing: mac.hearing, microphone: MicrophoneAccess(state: { .denied })) { _ in 9 }
        voices.lookAgain()
        voices.start(callIn: "made.up", microphone: false)
        defer { voices.stop() }
        voices.lookAgain()
        try await Task.sleep(for: .milliseconds(200))
        #expect(mac.tries == 0)
    }

    @Test("A call's sound button shows what it plays on, and for the Mac's own speakers the same speaker at any volume")
    func callOutput() {
        #expect(["airpods.pro", "headphones", "display"].map(AudioOutput.callSymbol) == ["airpods.pro", "headphones", "display"])
        for symbol in ["speaker.slash.fill", "speaker.wave.1.fill", "speaker.wave.3.fill"] { #expect(AudioOutput.callSymbol(symbol) == "speaker.wave.3.fill") }
    }
}
