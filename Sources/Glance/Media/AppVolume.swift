//
//  AppVolume.swift
//  Glance
//
//  Created by Gaty on 10/10/2026.
//

import AppKit
import CoreAudio
import os

/// How loud the playing app plays, apart from the Mac's own volume, for the slider in the sound
/// output menu. Music and Spotify have a volume of their own, which their scripting sets. Any other
/// app, Safari say, is turned down through a Core Audio process tap: the app is quieted and its
/// sound played on, softer. Only while it's turned down: at full volume nothing stands between an
/// app and the speakers, and if Glance quits, macOS gives the app its sound back. Never while it
/// records, as an app on a call does: then it's left at full volume.
@MainActor
final class AppVolume: ObservableObject {
    static let shared = AppVolume()

    /// 0...1, the playing app's.
    @Published private(set) var level: Double = 1
    /// The playing app, by bundle ID.
    @Published private(set) var app: String?
    private var pid: pid_t = 0
    /// The apps turned down through a tap, and how far, by bundle ID.
    private var levels: [String: Double] = [:]
    private var taps: [String: VolumeTap] = [:]
    /// The latest volume for Music or Spotify, sent once the one before it has been.
    private var wanted: Int?
    private var sending = false
    /// When the slider last moved: each move after a pause is written in the log.
    private var movedAt = Date.distantPast
    /// One drag of the slider, for the log once it stops: how many moves, how many volumes sent,
    /// and the slowest answer, so a slider that lags can be told from an app that does.
    private var run = (moves: 0, sent: 0, slowest: Duration.zero)
    private var runEnds: Task<Void, Never>?
    /// Once a drag stops, whether the app kept the last volume sent.
    private var check: Task<Void, Never>?
    private var resent = 0
    /// What the slider does, in the system log, so a slider that does nothing can be traced.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "volume")

    private init() {
        // An app that quits takes its tap with it.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, let app else { return }
                self.taps.removeValue(forKey: app)?.stop()
                self.levels[app] = nil
            }
        }
        // Played through the device the Mac plays on: a new one, and the taps are made again for it.
        var address = AudioProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioProperty.system, &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.retap() }
        }
    }

    /// Whether the slider can change the playing app: Music and Spotify always; another app once
    /// audio capture is allowed.
    var canChange: Bool {
        guard let app else { return false }
        return Self.scriptable(app) || Permissions.audioCapture == .granted
    }

    /// The app Now Playing names, and the process making its sound.
    func follow(app: String?, pid: pid_t) {
        guard app != self.app || pid != self.pid else { return }
        let samePlayer = app == self.app
        self.app = app
        self.pid = pid
        Self.log.notice("Following \(app ?? "no app", privacy: .public), pid \(pid, privacy: .public)")
        guard let app else { return level = 1 }
        if Self.scriptable(app) {
            if !samePlayer { Task { await refresh() } }
        } else {
            level = levels[app] ?? 1
            // A new process (a browser's new tab plays through another), tapped afresh.
            if level < 1, pid > 0 { tap(app) }
        }
    }

    /// Music's and Spotify's volume can change in the app itself, so it's read as the menu opens.
    func refresh() async {
        guard let app, Self.scriptable(app), let volume = await Self.volume(of: app), app == self.app else { return }
        level = min(max(Double(volume) / 100, 0), 1)
    }

    func set(_ value: Double) {
        let value = min(max(value, 0), 1)
        level = value
        if Date.now.timeIntervalSince(movedAt) > 1 {
            Self.log.notice("Slider to \(Int((value * 100).rounded()), privacy: .public)% for \(self.app ?? "no app", privacy: .public), pid \(self.pid, privacy: .public)")
        }
        movedAt = .now
        guard let app else { return }
        if Self.scriptable(app) {
            run.moves += 1
            resent = 0
            check?.cancel()
            endRun(of: app)
            return send(Int((value * 100).rounded()), to: app)
        }
        if value > 0.995 {
            // Back to full: the tap goes, and the app plays straight to the speakers again.
            levels[app] = nil
            taps.removeValue(forKey: app)?.stop()
        } else if let tap = taps[app], !tap.ended {
            levels[app] = value
            tap.gain = Float(value)
        } else {
            levels[app] = value
            tap(app)
        }
    }

    /// A tap that has stopped by itself, its sound never heard, is made again on the next move.
    private func tap(_ app: String) {
        taps.removeValue(forKey: app)?.stop()
        guard pid > 0, Permissions.audioCapture == .granted else {
            Self.log.notice("No tap for \(app, privacy: .public): pid \(self.pid, privacy: .public), audio capture \(String(describing: Permissions.audioCapture), privacy: .public)")
            return
        }
        taps[app] = VolumeTap(pid: pid, gain: Float(levels[app] ?? 1)) { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.recording(app) } }
        }
    }

    /// An app recording, on a call most likely, isn't turned down here: its tap would mute it where
    /// it plays and play it on through the Mac's output, which needn't be where the call plays, as
    /// Discord keeps devices of its own. It plays as loud as it likes, and the slider says so.
    func recording(_ app: String) {
        Self.log.notice("\(app, privacy: .public) is recording: left at full volume")
        taps.removeValue(forKey: app)?.stop()
        levels[app] = nil
        if app == self.app { level = 1 }
    }

    /// Every app turned down, made again for the device now playing.
    private func retap() {
        for (app, tap) in taps {
            tap.stop()
            taps[app] = nil
            if app == self.app { self.tap(app) }
        }
    }

    /// Sliding sends a lot of volumes; each goes once the one before has, and only the latest.
    private func send(_ volume: Int, to app: String) {
        wanted = volume
        guard !sending else { return }
        sending = true
        Task {
            var slowest: Duration = .zero
            let clock = ContinuousClock()
            var last = volume
            while let volume = wanted {
                wanted = nil
                last = volume
                let sent = clock.now
                if !(await Self.setVolume(volume, for: app)) {
                    Self.log.error("\(app, privacy: .public) didn't take its volume")
                }
                slowest = max(slowest, clock.now - sent)
                run.sent += 1
                run.slowest = max(run.slowest, clock.now - sent)
            }
            sending = false
            checkKept(last, by: app)
            // A slider that lags can be traced: how long the slowest of a run of moves took.
            if slowest > .milliseconds(100) { Self.log.notice("\(app, privacy: .public) took \(slowest, privacy: .public) for a volume") }
        }
    }

    /// Music sometimes ends a fast drag on a volume from the middle of it, though the last one
    /// sent was taken and answered (seen 2026-11-30: flung down and back to full, Music stayed at
    /// half), so a moment after the last, it's read back, and sent again if it's not what it has.
    private func checkKept(_ volume: Int, by app: String) {
        check?.cancel()
        check = Task { [weak self] in
            try? await Task.sleep(for: Self.keptAfter)
            guard let self, !Task.isCancelled, !sending, app == self.app, let has = await Self.volume(of: app) else { return }
            guard !Task.isCancelled, !sending, app == self.app, abs(has - volume) > 1, resent < Self.resends else { return }
            resent += 1
            Self.log.notice("\(app, privacy: .public) kept \(has, privacy: .public) of \(volume, privacy: .public) sent: sent again")
            send(volume, to: app)
        }
    }

    /// How long after the last volume it's read back, and how often it's sent again.
    static let keptAfter: Duration = .milliseconds(350)
    static let resends = 2

    // MARK: The bench's made-up player

    /// At the bench, a player that takes its volume as Music does, tens of milliseconds a time, and
    /// is no app: the slider can be tried with nothing real changed.
    nonisolated static let benchPlayer = "dev.vibe.Glance.bench.player"
    nonisolated private static let benchVolume = OSAllocatedUnfairLock(initialState: 50)
    nonisolated static var benchHas: Int { benchVolume.withLock { $0 } }

    /// The slider follows the made-up player.
    func followBenchPlayer() {
        app = Self.benchPlayer
        pid = 0
        level = Double(Self.benchHas) / 100
    }

    private static func setVolume(_ volume: Int, for app: String) async -> Bool {
        guard app == benchPlayer else { return await PlayerScripting.setVolume(volume, for: app) }
        try? await Task.sleep(for: .milliseconds(60))
        benchVolume.withLock { $0 = volume }
        return true
    }

    private static func volume(of app: String) async -> Int? {
        app == benchPlayer ? benchHas : await PlayerScripting.volume(of: app)
    }

    /// A second after the last move, the drag is written in the log.
    private func endRun(of app: String) {
        runEnds?.cancel()
        runEnds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled else { return }
            Self.log.notice("Slider drag for \(app, privacy: .public): \(self.run.moves, privacy: .public) moves, \(self.run.sent, privacy: .public) volumes sent, slowest answer \(self.run.slowest, privacy: .public)")
            run = (0, 0, .zero)
        }
    }

    private static func scriptable(_ app: String) -> Bool {
        app == PlayerScripting.music || app == PlayerScripting.spotify || app == benchPlayer
    }
}

/// An app's sound, quieted where it plays and played on through the Mac's output at a gain: a
/// process tap that mutes the app while it's read, in a private aggregate device with the output
/// device, whose IO copies the tap's sound to the output, scaled. Set up and torn down on its own
/// queue; the audio thread only reads the gain.
private final class VolumeTap: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Glance.AppVolume")
    private let gainBox = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    /// Whether the tap's sound has reached the IO.
    private let heard = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
    private var tapID = AudioObjectID(0)
    private var aggregateID = AudioObjectID(0)
    private var ioProc: AudioDeviceIOProcID?
    /// Looks once a second for its app recording, which lets it go.
    private var watch: DispatchSourceTimer?
    /// Told, off the main thread, when it lets go of its app, or never taps it, as it's recording.
    private let recording: @Sendable () -> Void
    private let endedLock = NSLock()
    private var endedValue = false
    /// Stopped, by itself or asked to: its app plays straight to the speakers again.
    var ended: Bool { endedLock.withLock { endedValue } }

    var gain: Float {
        get { gainBox.pointee }
        set { gainBox.pointee = newValue }
    }

    init(pid: pid_t, gain: Float, recording: @escaping @Sendable () -> Void) {
        gainBox.initialize(to: gain)
        heard.initialize(to: false)
        self.recording = recording
        queue.async { [self] in
            let processes = AudioProperty.processes(of: pid)
            // An app recording, on a call most likely, is never quieted (see `AppVolume.recording`).
            guard !AudioProperty.recording(processes) else {
                tearDown()
                return recording()
            }
            guard start(processes) else {
                AppVolume.log.error("Couldn't tap pid \(pid, privacy: .public)")
                return tearDown()
            }
            watchForRecording(processes)
            // Quieted but never heard, the app would go silent: without the tap's sound, it's let go.
            queue.asyncAfter(deadline: .now() + 0.5) { [self] in
                guard !heard.pointee else { return }
                AppVolume.log.error("Tap of pid \(pid, privacy: .public) heard nothing")
                tearDown()
            }
        }
    }

    /// Turned down, an app that starts recording, as a call starts, is let go of within a second.
    private func watchForRecording(_ processes: [AudioObjectID]) {
        let watch = DispatchSource.makeTimerSource(queue: queue)
        watch.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        watch.setEventHandler { [weak self] in
            guard let self, AudioProperty.recording(processes) else { return }
            tearDown()
            recording()
        }
        watch.resume()
        self.watch = watch
    }

    deinit {
        gainBox.deallocate()
        heard.deallocate()
    }

    func stop() {
        queue.async { [self] in tearDown() }
    }

    private func start(_ processes: [AudioObjectID]) -> Bool {
        guard !processes.isEmpty, let output = Self.output() else { return false }
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "Glance volume"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        guard AudioHardwareCreateProcessTap(description, &tapID) == noErr, tapID != 0 else { return false }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Glance volume",
            kAudioAggregateDeviceUIDKey: AudioProperty.ownDevicePrefix + "volume." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: output.uid,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output.uid]],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true,
                ]
            ],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID) == noErr, aggregateID != 0
        else { return false }

        let gain = gainBox, heard = heard
        let created = AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregateID, nil) { _, input, _, output, _ in
            let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            if Self.play(input, into: UnsafeMutableAudioBufferListPointer(output), gain: gain.pointee) { heard.pointee = true }
        }
        guard created == noErr, let ioProc else { return false }
        // Only the tap's sound is wanted in. The output device's own microphone (AirPods have one)
        // stays off, so playing through them never switches them to headset mode.
        AudioProperty.leaveOff(kAudioObjectPropertyScopeInput, first: output.inputStreams, of: aggregateID, for: ioProc)
        return AudioDeviceStart(aggregateID, ioProc) == noErr
    }

    private func tearDown() {
        endedLock.withLock { endedValue = true }
        watch?.cancel()
        watch = nil
        if aggregateID != 0 {
            if let ioProc {
                AudioDeviceStop(aggregateID, ioProc)
                AudioDeviceDestroyIOProcID(aggregateID, ioProc)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != 0 { AudioHardwareDestroyProcessTap(tapID) }
        ioProc = nil
        aggregateID = 0
        tapID = 0
    }

    /// The tap's sound into the output's channels, left and right in turn, scaled; false if there
    /// was none to play. Runs on the audio thread, so it allocates nothing. Input buffers left off
    /// carry no data.
    @discardableResult private static func play(
        _ input: UnsafeMutableAudioBufferListPointer, into output: UnsafeMutableAudioBufferListPointer, gain: Float
    ) -> Bool {
        var sourceChannels = 0
        for buffer in input where buffer.mData != nil { sourceChannels += Int(buffer.mNumberChannels) }
        var firstChannel = 0
        for buffer in output {
            guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            memset(samples, 0, Int(buffer.mDataByteSize))
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, sourceChannels > 0 else { continue }
            let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
            for channel in 0..<channels {
                // Which of the tap's channels, and in which of its buffers.
                var wanted = (firstChannel + channel) % sourceChannels
                for source in input {
                    guard let data = source.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    let count = Int(source.mNumberChannels)
                    guard wanted < count else {
                        wanted -= count
                        continue
                    }
                    let sourceFrames = Int(source.mDataByteSize) / (MemoryLayout<Float>.size * max(count, 1))
                    for frame in 0..<min(frames, sourceFrames) {
                        samples[frame * channels + channel] = data[frame * count + wanted] * gain
                    }
                    break
                }
            }
            firstChannel += channels
        }
        return sourceChannels > 0
    }

    /// The device the Mac plays on: its ID, and how many input streams it has of its own.
    private static func output() -> (uid: String, inputStreams: Int)? {
        var device = AudioObjectID(0)
        guard AudioProperty.read(AudioProperty.system, kAudioHardwarePropertyDefaultOutputDevice, &device), device != 0
        else { return nil }
        guard let uid = AudioProperty.uid(of: device) else { return nil }
        let streams = AudioProperty.size(of: device, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        return (uid, Int(streams) / MemoryLayout<AudioStreamID>.size)
    }
}
