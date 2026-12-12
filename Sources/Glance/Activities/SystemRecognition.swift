//
//  SystemRecognition.swift
//  Glance
//
//  Created by Gaty on 29/11/2026.
//

import CoreAudio
import Foundation
import os

/// Song searches macOS runs for someone else: Control Center's Recognize Music, Siri's "What song
/// is this?" and any app's ShazamKit search. All of them listen through ShazamKit's own service,
/// which Core Audio shows as `com.apple.ShazamKit` recording from the microphone: seen on macOS 27.3
/// within 80 ms of Control Center's run starting and a second of Siri's, and stopping as each ended.
/// Their Live Activity is Music Recognition's, which `Hide native Live Activities` turns off, and
/// none says what it found to anyone else, so Glance listens along with a search of its own and
/// shows it as its own (see `MusicRecognitionActivity.follow`). Control Center's also comes out as a
/// shortcut's run, unnamed, which isn't shown as one (see `ShortcutActivity.absorbRecent`).
@MainActor
final class SystemRecognitionWatch {
    static let shared = SystemRecognitionWatch()

    /// The bundle Core Audio gives ShazamKit's service, which records for every song search.
    nonisolated static let recorder = "com.apple.ShazamKit"
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "songSearches")

    /// A song search started by something else began listening, once each time.
    var began: () -> Void = {}
    /// It stopped listening.
    var ended: () -> Void = {}
    /// Whether Glance's own search is listening, which records through the same service and so
    /// isn't someone else's.
    var isOwn: () -> Bool = { false }
    /// When someone else's search last began, for a shortcut's run that's really one.
    private(set) var lastBegan: Date?

    /// When someone else's search going on now began; nil with none.
    private(set) var goingSince: Date?

    private var edge = RecognitionEdge()
    private var started = false
    nonisolated private static let queue = DispatchQueue(label: "Glance.SystemRecognition", qos: .utility)

    func start() {
        guard !started else { return }
        started = true
        Self.queue.async { Self.watch() }
    }

    /// Whether ShazamKit's service is recording, each time that may have changed.
    func heard(_ listening: Bool) {
        // Glance's own search starting is no one else's, and neither is it ending.
        let own = isOwn()
        let was = edge.listening
        if !listening { goingSince = nil }
        if listening != was { Self.log.notice("ShazamKit recording: \(listening, privacy: .public), Glance's own: \(own, privacy: .public)") }
        if edge.heard(listening) {
            guard !own else { return }
            lastBegan = .now
            goingSince = lastBegan
            began()
        } else if was, !listening, !own {
            ended()
        }
    }

    /// Asks again every tenth of a second for a few seconds: a shortcut's progress just came out,
    /// which a song search begun from Control Center or Siri does, as a second way to hear it.
    func lookClosely() {
        Self.queue.async { Self.lookClosely() }
    }

    nonisolated private static func lookClosely() {
        closeLook?.cancel()
        let started = DispatchTime.now()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.1)
        timer.setEventHandler {
            refresh()
            if DispatchTime.now() > started + closeLookFor { closeLook?.cancel() }
        }
        closeLook = timer
        timer.resume()
    }

    nonisolated static let closeLookFor: DispatchTimeInterval = .seconds(3)

    // MARK: Core Audio, away from the main thread

    nonisolated(unsafe) private static var watched: Set<AudioObjectID> = []
    nonisolated(unsafe) private static var closeLook: DispatchSourceTimer?
    /// Asks again while it records, till it stops.
    nonisolated(unsafe) private static var whileRecording: DispatchSourceTimer?
    /// How often: macOS's search can end at any moment, as it finds the song.
    nonisolated static let recordingCheck: DispatchTimeInterval = .milliseconds(300)

    /// Listens for processes coming to Core Audio, and for each of ShazamKit's starting or stopping.
    /// Core Audio tells of a process starting or stopping, but never of its recording alone changing
    /// (seen on macOS 27.3), so each time it's asked whether it records. Every answer waits on
    /// macOS's sound service, so it's all asked on its own queue.
    nonisolated private static func watch() {
        var processes = AudioProperty.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioProperty.system, &processes, queue) { _, _ in refresh() }
        refresh()
    }

    nonisolated private static func refresh() {
        let recorders = AudioProperty.readArray(AudioProperty.system, kAudioHardwarePropertyProcessObjectList).filter { bundle(of: $0) == recorder }
        for process in recorders where !watched.contains(process) {
            watched.insert(process)
            var running = AudioProperty.address(kAudioProcessPropertyIsRunning)
            AudioObjectAddPropertyListenerBlock(process, &running, queue) { _, _ in refresh() }
        }
        let listening = AudioProperty.recording(recorders)
        // Core Audio tells of its starting, but not always of its stopping (seen on macOS 27.3: a
        // search that found its song at 15:55:07 was never heard to stop), so while it records it's
        // asked again and again.
        if listening, whileRecording == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + recordingCheck, repeating: recordingCheck)
            timer.setEventHandler { refresh() }
            whileRecording = timer
            timer.resume()
        } else if !listening, let timer = whileRecording {
            timer.cancel()
            whileRecording = nil
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { shared.heard(listening) } }
    }

    nonisolated private static func bundle(of process: AudioObjectID) -> String? {
        var name: Unmanaged<CFString>?
        guard AudioProperty.read(process, kAudioProcessPropertyBundleID, &name) else { return nil }
        return name?.takeRetainedValue() as String?
    }
}

/// A search beginning: recording where it wasn't, told once however often it's asked.
struct RecognitionEdge {
    private(set) var listening = false

    /// Whether this is a search beginning.
    mutating func heard(_ now: Bool) -> Bool {
        defer { listening = now }
        return now && !listening
    }
}
