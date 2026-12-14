//
//  RecordingToTrayTests.swift
//  GlanceTests
//
//  Created by Gaty on 14/12/2026.
//

import AppKit
import Combine
import Testing
import os

@testable import Glance

/// A screen recording stopped: straight into the tray when the tray keeps recordings; otherwise
/// waiting for macOS to save it while its thumbnail is up, and saying where it went, or that it
/// wasn't saved (the user, 2026-12-14). Nothing of macOS's own is read or opened here.
@MainActor
@Suite("Screen recording saved or not", .serialized)
struct RecordingToTrayTests {
    /// What macOS shows, as each test sets it.
    private final class Mac: Sendable {
        let indicator = OSAllocatedUnfairLock<String?>(initialState: "Stop Recording")
        let thumbnail = OSAllocatedUnfairLock(initialState: false)
        let saved = OSAllocatedUnfairLock<URL?>(initialState: nil)
    }

    private func watch(_ mac: Mac, keepsInTray: Bool, toTray: @escaping @MainActor (ClosedRange<Date>) async -> URL? = { _ in nil }) -> ScreenRecordingWatch {
        let watch = ScreenRecordingWatch(
            readIndicator: { mac.indicator.withLock { $0 } }, isEnabled: { true }, captureIsRunning: { true },
            access: RecordingAccess(isGranted: { true }, request: { false }),
            stopRecording: {}, findSavedFile: {}, fileIsAvailable: { _ in true }, openFile: { _ in true },
            waitForSavedDismissal: { try await Task.sleep(for: .seconds(60)) },
            readThumbnail: { mac.thumbnail.withLock { $0 } }, findSaved: { _ in mac.saved.withLock { $0 } },
            keepsInTray: { keepsInTray }, takeToTray: toTray)
        watch.notSavedWait = 0.2
        return watch
    }

    /// Looks again and again, as the watch's clock does, until it holds.
    private func look(_ watch: ScreenRecordingWatch, _ comment: Comment, until condition: () -> Bool) async throws {
        try await settle(comment) {
            watch.refresh()
            return condition()
        }
    }

    @Test("With the tray keeping recordings, a stopped one goes straight in, never saving")
    func straightToTray() async throws {
        let mac = Mac()
        var asked: ClosedRange<Date>?
        let watch = watch(mac, keepsInTray: true) {
            asked = $0
            return URL(fileURLWithPath: "/isolated-review/Tray/Screen Recording.mov")
        }
        var shown: [ScreenRecording] = []
        let following = watch.$recording.sink { if let state = $0 { shown.append(state) } }
        defer { following.cancel() }
        try await look(watch, "The recording wasn't seen") { watch.recording?.isRecording == true }
        let stopped = Date.now
        mac.indicator.withLock { $0 = nil }
        try await look(watch, "It didn't go to the tray") { watch.recording?.isSaved == true }
        guard case .saved(_, let folder, _)? = watch.recording else { return }
        #expect(folder == ScreenRecordingWatch.trayName)
        #expect(!shown.contains { $0.isSaving })
        #expect(watch.canOpenSaved)
        let range = try #require(asked)
        #expect(range.upperBound >= stopped)
    }

    @Test("Not taken into the tray, it waits for macOS's copy, as without the tray")
    func trayRefused() async throws {
        let mac = Mac()
        let watch = watch(mac, keepsInTray: true) { _ in nil }
        try await look(watch, "The recording wasn't seen") { watch.recording?.isRecording == true }
        mac.indicator.withLock { $0 = nil }
        try await look(watch, "It didn't wait for macOS's copy") { watch.recording?.isSaving == true }
    }

    @Test("It waits while macOS's thumbnail is up, and once it goes with nothing saved, says so")
    func notSaved() async throws {
        let mac = Mac()
        mac.thumbnail.withLock { $0 = true }
        let watch = watch(mac, keepsInTray: false)
        try await look(watch, "The recording wasn't seen") { watch.recording?.isRecording == true }
        mac.indicator.withLock { $0 = nil }
        try await look(watch, "It didn't start saving") { watch.recording?.isSaving == true }
        // Held back by the thumbnail, longer than it waits once the thumbnail goes.
        let held = ContinuousClock.now
        while ContinuousClock.now - held < .milliseconds(500) {
            watch.refresh()
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(watch.recording?.isSaving == true)
        mac.thumbnail.withLock { $0 = false }
        try await look(watch, "It never said it wasn't saved") { watch.recording?.isNotSaved == true }
        #expect(watch.recording?.title == String(localized: "Recording Not Saved"))
        #expect(!watch.canOpenSaved)
    }

    @Test("Saved where macOS saves them, it says where, without waiting for Spotlight")
    func savedFound() async throws {
        let mac = Mac()
        mac.thumbnail.withLock { $0 = true }
        let watch = watch(mac, keepsInTray: false)
        try await look(watch, "The recording wasn't seen") { watch.recording?.isRecording == true }
        mac.indicator.withLock { $0 = nil }
        try await look(watch, "It didn't start saving") { watch.recording?.isSaving == true }
        mac.thumbnail.withLock { $0 = false }
        mac.saved.withLock { $0 = URL(fileURLWithPath: "/isolated-review/Movies/Screen Recording.mov") }
        try await look(watch, "It didn't say where it was saved") { watch.recording?.isSaved == true }
        guard case .saved(_, let folder, _)? = watch.recording else { return }
        #expect(folder == "Movies")
    }

    @Test("macOS's thumbnail is told from Screenshot's other windows")
    func thumbnailWindow() {
        #expect(ScreenRecordingWatch.isThumbnail(subrole: kAXSystemDialogSubrole, children: [kAXButtonRole]))
        #expect(!ScreenRecordingWatch.isThumbnail(subrole: kAXSystemDialogSubrole, children: [kAXButtonRole, kAXButtonRole]))
        #expect(!ScreenRecordingWatch.isThumbnail(subrole: kAXStandardWindowSubrole, children: [kAXButtonRole]))
        #expect(!ScreenRecordingWatch.isThumbnail(subrole: nil, children: []))
    }

    @Test("A recording is found by when it was made, the newest of them")
    func newestMovie() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlanceRecordings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let start = Date.now.addingTimeInterval(-100)
        for (name, made) in [("old.mov", start - 600), ("first.mov", start + 1), ("second.mov", start + 5), ("picture.png", start + 9)] {
            let file = folder.appending(path: name)
            try Data([0]).write(to: file)
            try FileManager.default.setAttributes([.creationDate: made], ofItemAtPath: file.path)
        }
        #expect(ScreenRecordingWatch.newestMovie(in: folder, recorded: start...start + 10)?.lastPathComponent == "second.mov")
        #expect(ScreenRecordingWatch.newestMovie(in: folder, recorded: start + 20...start + 30) == nil)
    }

    @Test("The tray keeps its own copy, and macOS's, saved later, isn't added again")
    func trayCopy() throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "GlanceTray-\(UUID().uuidString)")
        let tray = Tray(folder: place, pasteboard: NSPasteboard(name: .init("dev.vibe.Glance.tests.\(UUID().uuidString)")))
        let source = FileManager.default.temporaryDirectory.appending(path: "GlanceRecording-\(UUID().uuidString).mov")
        try Data("moov".utf8).write(to: source)
        defer {
            try? FileManager.default.removeItem(at: place)
            try? FileManager.default.removeItem(at: source)
        }
        let start = Date.now.addingTimeInterval(-10)
        let copy = try #require(tray.addRecording(source, recorded: start...Date.now))
        #expect(copy.path.hasPrefix(place.path))
        #expect(FileManager.default.contentsEqual(atPath: copy.path, andPath: source.path))
        #expect(tray.items.count == 1)
        #expect(tray.items.first?.origin == .screenshot)
        #expect(tray.items.first?.kept == false)
        #expect(tray.urls(of: try #require(tray.items.first)).map(\.lastPathComponent) == [copy.lastPathComponent])
        // macOS's own copy, made when the recording started, turns up once: it isn't added.
        #expect(tray.alreadyTaken(start + 2))
        #expect(!tray.alreadyTaken(start + 2))
        #expect(!tray.alreadyTaken(nil))
        #expect(!tray.alreadyTaken(start - 60))
    }

    @Test("The tray's copy is named as macOS names the recordings it saves")
    func recordingName() {
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second) = (2026, 12, 14, 10, 23, 15)
        let made = Calendar.current.date(from: parts)!
        let name = Tray.recordingName(made: made)
        #expect(name.hasSuffix(".mov"))
        #expect(name.contains("2026-12-14"))
        #expect(!name.contains(":"))
    }

    @Test("Never saved, it says so, and has nothing to open")
    func notSavedWords() {
        let screen = ScreenRecording.notSaved(length: 12)
        #expect(screen.length() == 12)
        #expect(screen.isNotSaved && !screen.isSaved && !screen.isSaving)
        #expect(ScreenRecordingButton.title(for: screen, needsPermission: false, savedFileState: .unavailable) == String(localized: "Recording Not Saved"))
        #expect(Recording.screen(screen).spoken() == String(localized: "Screen recording not saved"))
    }

    @Test("The notch's Stop goes to the recorder, the first screencapture, not the toolbar's opened later")
    func recorderIsOldest() {
        #expect(ScreenRecordingWatch.oldest([(pid: 412, started: 2_000), (pid: 398, started: 1_000), (pid: 430, started: 3_000)]) == 398)
        #expect(ScreenRecordingWatch.oldest([]) == nil)
        #expect(!ScreenRecordingWatch.isRecorder(getpid()))
    }
}
