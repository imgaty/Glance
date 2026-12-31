//
//  MacActivitiesTests.swift
//  GlanceTests
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// Apple's own code draws the welcome tour's 12 Live Activities, and any update of macOS can change it. This asks the macOS
/// it runs on for each of them, as the tour does, and names those that no longer come. Nothing shows on the screen.
@MainActor
struct MacActivitiesTests {
    init() { _ = NSApplication.shared }

    /// The built Glance's, or those in the folder `GLANCE_PILLS` names.
    private nonisolated static let helpers =
        ProcessInfo.processInfo.environment["GLANCE_PILLS"].map { URL(filePath: $0) }
        ?? URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../build/Glance.app/Contents/Helpers").standardizedFileURL
    private nonisolated static let isBuilt = FileManager.default.isExecutableFile(atPath: helpers.appending(path: "GlancePillsCatalyst").path)

    @Test(
        "This macOS still has every Live Activity of the tour's, and the card each opens to", .enabled(if: isBuilt, "Glance isn't built"),
        .timeLimit(.minutes(1)))
    func everyone() async throws {
        guard #available(macOS 27.3, *) else { return }
        let all = ApplePills(helpers: Self.helpers)
        var pills: [ApplePill] = []
        defer { all.forget() }
        for kind in ApplePill.Kind.allCases { if let pill = await all.pill(kind, nil) { pills.append(pill) } }
        // Side by side, on a Mac that may be busy with the other tests. A pill with nothing in it doesn't come, and every card has
        // something to press.
        _ = await eventually(timeout: .seconds(20)) { pills.allSatisfy { $0.pill != nil && !$0.buttons.isEmpty } }
        // By its own code it opens as the pointer goes down on it, and closes at a click elsewhere.
        var place = ApplePill.Place.coming
        place.isSeen = false
        pills.forEach { $0.click(.down, at: place) }
        _ = await eventually(timeout: .seconds(10)) { pills.allSatisfy(\.isOpen) }
        pills.forEach { $0.click(.up) }
        let opened = Set(pills.filter(\.isOpen).map(\.kind))
        // One that's pressed gives way to another, as Pause does to Resume, and there are as many as before (2026-12-27: with
        // more, nothing but the last was known any longer). A call with its camera on has one more, unless the Mac is locked.
        let info = String(localized: "Info")
        func names() -> [[String]] { pills.map { $0.buttons.map(\.name).filter { $0 != info } } }
        // What its "..." opens is Apple's too, and goes by whether there's video.
        func menu() -> ApplePill.Layer? { pills.first { $0.kind == .call }?.buttons.compactMap(\.menu).first }
        let ready = names(), withVideo = menu()?.size
        for pill in pills where pill.buttons.count > 1 { pill.buttons[0].press() }
        _ = await eventually(timeout: .seconds(5)) { menu()?.size != withVideo && names().contains([String(localized: "Resume"), String(localized: "Stop")]) }
        try await Task.sleep(for: .seconds(1))
        let now = names(), without = menu()?.size
        #expect(now.map(\.count) == ready.map(\.count) && now.contains([String(localized: "Resume"), String(localized: "Stop")]))
        #expect(now.contains([String(localized: "Video"), String(localized: "Mute"), String(localized: "More"), String(localized: "End")]))
        #expect(without != nil && withVideo != nil && without != withVideo, "A call's menu: \(String(describing: without)), \(String(describing: withVideo)) with video")
        for pill in pills where pill.buttons.count > 1 { pill.buttons[0].press() }
        try await Task.sleep(for: .seconds(1))
        #expect(names() == ready)
        // And so is the sign for what an app uses, at the end of its pill.
        let unsigned = pills.filter(\.isUnsigned).map(\.kind)
        #expect(unsigned.isEmpty, "\(ProcessInfo.processInfo.operatingSystemVersionString) has the camera's and the microphone's sign another way: \(unsigned)")
        pills.forEach { $0.click(.elsewhere) }
        _ = await eventually(timeout: .seconds(10)) { !pills.contains(where: \.isOpen) }
        let gone = Set(TourRound.activities + [.charging, .screenRecording]).filter { activity in
            // macOS's own pill: told of a song here, it would show it.
            if activity == .announcement { return NSWorkspace.shared.urlForApplication(withBundleIdentifier: MenuBarLiveActivities.nowPlayingPill) == nil }
            guard let kind = ApplePill.Kind(activity) else { return MacBanner(activity) == nil }
            return !pills.contains { $0.kind == kind && $0.pill != nil && !$0.buttons.isEmpty && opened.contains(kind) && !$0.isOpen }
        }
        #expect(gone.isEmpty, "\(ProcessInfo.processInfo.operatingSystemVersionString) no longer has: \(gone.map { "\($0)" }.sorted().joined(separator: ", "))")
    }
}
