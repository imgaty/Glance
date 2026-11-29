//
//  CallLiveActivity.swift
//  Glance
//
//  Created by Gaty on 29/11/2026.
//

import AppKit
import ApplicationServices
import os
@preconcurrency import ScreenCaptureKit

/// A call through the iPhone on macOS 27.3, which shows no popup any more but a Live Activity of the
/// Mac's own call service (`MacInCallService`, as `com.apple.InCallService`): a banner under the
/// menu bar while it rings, the caller's picture, name and "From Your iPhone" beside a red and a
/// green button, folding after about five seconds into a pill in the menu bar (seen 2026-11-29).
/// Accessibility shows neither's words nor buttons, and System Settings lists no switch for it.
///
/// So the notch stands in for both (the user, 2026-11-29: the notch only, with its buttons): the
/// banner is taken out of sight the moment the menu bar makes it (see `MenuBarBanners`), read from
/// its picture as the old popup was (see `CallPopup`), and then the whole Live Activity is kept out
/// of the menu bar (see `MenuBarDenyList`). How the call goes on is followed in the system log,
/// where Control Center notes each change of its status. A button pressed in the notch brings the
/// Live Activity back for that moment, opens its banner if it has folded, and presses the same
/// button on it.
@MainActor
final class CallLiveActivity {
    static let shared = CallLiveActivity()

    nonisolated static let bundle = "com.apple.InCallService"
    /// What Accessibility calls the banner's window, and the call's part of it.
    nonisolated static let expandedIdentifier = "live-activity-expanded"
    nonisolated static let serviceName = "MacInCallService"
    nonisolated static let pillIdentifier = "live-activity-pill-com.apple.InCallService"
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "callPill")

    /// The call as read off its banner, until it's over; nil without one.
    private(set) var reading: CallPopup?
    /// Told whenever that changes.
    var changed: ((CallPopup?) -> Void)?

    private let denyList = MenuBarDenyList(apps: [bundle])
    private var status: Process?
    private var partial = ""
    /// A call that rang out unanswered, if nothing in the log says so.
    private var unanswered: Task<Void, Never>?
    private var pressing = false
    /// Where the banner shows, while it's brought back to press one of its buttons.
    private var shownAt: CGRect?

    /// The banners' thread reads this as each banner is made: brought back to be pressed, it's left.
    nonisolated private static let leaving = OSAllocatedUnfairLock(initialState: false)
    nonisolated static var leavesBanner: Bool { leaving.withLock { $0 } }

    /// What a Glance that didn't quit cleanly left on the menu bar's list goes back.
    func start() {
        denyList.apply(hiding: false)
    }

    // MARK: The banner

    /// The call's banner was made: `inWindow` is where the call's part is in its window, which is
    /// `windowSize`; `onScreen` is where it shows, when it was left in place.
    func bannerShown(inWindow: CGRect, windowSize: CGSize, onScreen: CGRect?) {
        if Self.leavesBanner {
            shownAt = onScreen
            return
        }
        // Told again as other windows come: one call is read once.
        guard reading == nil else { return }
        Self.log.notice("Call banner made, taken out of sight")
        Task { await read(inWindow: inWindow, windowSize: windowSize) }
    }

    private func read(inWindow: CGRect, windowSize: CGSize) async {
        guard var popup = await Self.picture(inWindow: inWindow, windowSize: windowSize).map({ image in CallPopup.read(image, accurate: false, banner: true) })
        else {
            Self.log.error("Call banner couldn't be pictured: it's left to show")
            return
        }
        Self.log.notice("Call read: name \(popup.name != nil, privacy: .public), green \(popup.green != nil, privacy: .public), red \(popup.red != nil, privacy: .public)")
        // The banner cuts a long name off; one contact whose name starts so is who it is.
        if let name = popup.name { popup.name = await Task.detached { CallPhotos.fullName(startingWith: name) }.value ?? name }
        reading = popup
        changed?(popup)
        denyList.apply(hiding: true)
        followStatus()
        unanswered?.cancel()
        unanswered = Task { [weak self] in
            // Rung out without a word in the log: nothing rings for this long.
            try? await Task.sleep(for: .seconds(90))
            guard let self, !Task.isCancelled, reading?.green != nil else { return }
            Self.log.notice("Call rang out")
            ended()
        }
    }

    /// The call's part of the banner, from the menu bar's window, wherever it is now.
    private static func picture(inWindow: CGRect, windowSize: CGSize) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false),
            let window = content.windows.first(where: { window in
                window.owningApplication?.bundleIdentifier == "com.apple.MenuBarAgent" && abs(window.frame.width - windowSize.width) < 1
                    && abs(window.frame.height - windowSize.height) < 1
            })
        else { return nil }
        return await CallPopupCamera.picture(of: inWindow.offsetBy(dx: window.frame.minX, dy: window.frame.minY), in: window)
    }

    /// At the bench: a call read off a stand-in for its banner, with nothing hidden.
    func simulate(banner: CGImage) {
        var popup = CallPopup.read(banner, accurate: false, banner: true)
        popup.name = popup.name.map { CallPhotos.fullName(startingWith: $0) ?? $0 }
        Self.log.notice("Stand-in call read: name \(popup.name ?? "none", privacy: .public), green \(popup.green != nil, privacy: .public), red \(popup.red != nil, privacy: .public)")
        reading = popup
        changed?(popup)
    }

    /// At the bench: a line as Control Center writes it in the log.
    func simulateLog(_ line: String) {
        heard(line + "\n")
    }

    // MARK: The call's status, from the log

    enum Status: Equatable {
        case ringing, connected, ended
    }

    nonisolated static let predicate =
        #"(process == "ControlCenter" AND eventMessage CONTAINS "resolvedStatusChangedForCall") OR (process == "callservicesd" AND eventMessage CONTAINS "Incoming message of type CallDisconnected")"#

    /// A status from one of those lines: "stat=Active", or the iPhone saying the call's over.
    nonisolated static func status(in line: String) -> Status? {
        if line.contains("CallDisconnected") { return .ended }
        guard let range = line.range(of: #"stat=[A-Za-z]+"#, options: .regularExpression) else { return nil }
        switch line[range].dropFirst(5) {
        case "Ringing", "Sending": return .ringing
        case "Active", "Held": return .connected
        case "Disconnected", "Disconnecting", "Idle": return .ended
        default: return nil
        }
    }

    private func followStatus() {
        guard status == nil else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = ["stream", "--style", "ndjson", "--predicate", Self.predicate]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { CallLiveActivity.shared.heard(text) } }
        }
        do {
            try process.run()
            status = process
        } catch {
            Self.log.error("Call status can't be followed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func heard(_ text: String) {
        let lines = (partial + text).split(separator: "\n", omittingEmptySubsequences: false)
        partial = text.hasSuffix("\n") ? "" : String(lines.last ?? "")
        for line in lines.dropLast(text.hasSuffix("\n") ? 0 : 1) {
            guard let status = Self.status(in: String(line)) else { continue }
            statusChanged(status)
        }
    }

    private func statusChanged(_ status: Status) {
        guard var reading else { return }
        switch status {
        case .ringing: break
        case .connected:
            guard reading.green != nil else { return }
            Self.log.notice("Call answered")
            answered(&reading)
        case .ended:
            Self.log.notice("Call over")
            ended()
        }
    }

    /// Answered, here or on the iPhone: its time starts now.
    private func answered(_ reading: inout CallPopup) {
        unanswered?.cancel()
        reading.green = nil
        reading.started = .now
        self.reading = reading
        changed?(reading)
    }

    private func ended() {
        unanswered?.cancel()
        status?.terminate()
        status = nil
        partial = ""
        reading = nil
        changed?(nil)
        // The next call's banner shows again, to be read.
        if !pressing { denyList.apply(hiding: false) }
    }

    // MARK: Pressing its buttons

    /// Presses one of its buttons, where it shows: it's brought back for that moment, opened from
    /// the menu bar if it has folded, and hidden again after while the call goes on.
    func press(_ button: CallBanners.Button) {
        guard !pressing, reading != nil else { return }
        pressing = true
        Task { [weak self] in
            await self?.pressNow(button)
            guard let self else { return }
            pressing = false
            Self.leaving.withLock { $0 = false }
            if reading == nil { denyList.apply(hiding: false) } else { denyList.apply(hiding: true) }
        }
    }

    private func pressNow(_ button: CallBanners.Button) async {
        shownAt = nil
        Self.leaving.withLock { $0 = true }
        denyList.apply(hiding: false)
        var shown = await waitForBanner(within: 0.8)
        if shown == nil, let pill = Self.pill() {
            AXUIElementPerformAction(pill, kAXPressAction as CFString)
            shown = await waitForBanner(within: 0.8)
        }
        guard let shown, let image = await Self.screenPicture(of: shown) else {
            Self.log.error("Call's banner didn't come back to be pressed")
            return
        }
        let popup = await Task.detached { CallPopup.read(image, accurate: false, banner: true) }.value
        guard let spot = button == .green ? popup.green : popup.red else {
            Self.log.error("Call's \(button == .green ? "green" : "red", privacy: .public) button wasn't found")
            return
        }
        await CallBanners.click(at: CGPoint(x: shown.minX + shown.width * spot.x, y: shown.minY + shown.height * spot.y))
        Self.log.notice("Pressed the call's \(button == .green ? "green" : "red", privacy: .public) button")
        try? await Task.sleep(for: .milliseconds(400))
        if button == .green, var reading { answered(&reading) }
    }

    private func waitForBanner(within seconds: Double) async -> CGRect? {
        let deadline = Date.now + seconds
        while Date.now < deadline {
            if let shownAt { return shownAt }
            try? await Task.sleep(for: .milliseconds(40))
        }
        return shownAt
    }

    /// The call's pill in the menu bar.
    private static func pill() -> AXUIElement? {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return nil }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        for window in SystemNotices.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            if let found = SystemNotices.findAll(in: window, where: { SystemNotices.value($0, "AXIdentifier") as? String == pillIdentifier }).first {
                return found
            }
        }
        return nil
    }

    /// The banner where it shows, from the screen.
    private static func screenPicture(of rect: CGRect) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
            let window = content.windows.first(where: { $0.owningApplication?.bundleIdentifier == "com.apple.MenuBarAgent" && $0.frame.contains(rect) })
        else { return nil }
        return await CallPopupCamera.picture(of: rect, in: window)
    }
}
