//
//  SystemRecognition.swift
//  Glance
//
//  Created by Gaty on 29/11/2026.
//

import CoreAudio
import Foundation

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

    /// A song search started by something else began listening, once each time.
    var began: () -> Void = {}
    /// Whether Glance's own search is listening, which records through the same service and so
    /// isn't someone else's.
    var isOwn: () -> Bool = { false }
    /// When someone else's search last began, for a shortcut's run that's really one.
    private(set) var lastBegan: Date?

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
        guard edge.heard(listening), !own else { return }
        lastBegan = .now
        began()
    }

    // MARK: Core Audio, away from the main thread

    nonisolated(unsafe) private static var watched: Set<AudioObjectID> = []

    /// Listens for processes coming to Core Audio, and for each of ShazamKit's starting or stopping
    /// recording. Every answer waits on macOS's sound service, so it's all asked on its own queue.
    nonisolated private static func watch() {
        var processes = AudioProperty.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioProperty.system, &processes, queue) { _, _ in refresh() }
        refresh()
    }

    nonisolated private static func refresh() {
        let recorders = AudioProperty.readArray(AudioProperty.system, kAudioHardwarePropertyProcessObjectList).filter { bundle(of: $0) == recorder }
        for process in recorders where !watched.contains(process) {
            watched.insert(process)
            var running = AudioProperty.address(kAudioProcessPropertyIsRunningInput)
            AudioObjectAddPropertyListenerBlock(process, &running, queue) { _, _ in refresh() }
        }
        let listening = AudioProperty.recording(recorders)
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
