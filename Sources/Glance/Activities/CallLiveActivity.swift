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
/// A call placed on the Mac shows the pill alone while it's dialled, and a banner only once it's
/// over, to say so (seen 2026-12-03). Accessibility shows neither's words nor buttons, and System
/// Settings lists no switch for it.
///
/// So the notch stands in for both (the user, 2026-11-29: the notch only, with its buttons), as long as
/// it can press those (see `pressable`); if it can't, they're left where they are, to be pressed there. How
/// each call goes is followed in the system log from the start, where Control Center notes each
/// change of its status. One coming in has its banner taken out of sight the moment the menu bar
/// makes it (see `MenuBarBanners`), read from its picture as the old popup was (see `CallPopup`),
/// and then the whole Live Activity is kept out of the menu bar (see `MenuBarDenyList`). One going
/// out is kept out of the menu bar as soon as Control Center says it's being placed, before the
/// menu bar draws its pill, with the name the call service logs as it's dialled. After either, it
/// stays out a moment longer, until macOS has said it's over. A button pressed in the notch brings
/// the Live Activity back for that moment, opens its banner if it has folded, and presses the same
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

    /// The call as read off its banner, or placed on the Mac, until it's over; nil without one.
    private(set) var reading: CallPopup? {
        didSet { if reading == nil { placedOnMac = false } }
    }
    /// That call was placed on the Mac, which Control Center says only of phone calls, rather than
    /// read off a banner.
    private(set) var placedOnMac = false
    /// Told whenever that changes.
    var changed: ((CallPopup?) -> Void)?

    private let denyList: MenuBarDenyList
    private let canPress: () -> Bool

    init(denyList: MenuBarDenyList? = nil, canPress: @escaping () -> Bool = { AXIsProcessTrusted() && ScreenCapture.isAllowed }) {
        self.denyList = denyList ?? MenuBarDenyList(apps: [Self.bundle])
        self.canPress = canPress
    }

    /// Whether the notch can press its buttons: Accessibility finds its banner, and Screen Recording shows
    /// where they are on it.
    var pressable: Bool { benched || canPress() }

    /// The system log's lines on calls, followed while the notch shows calls.
    private var reader: LogFeed.Reader?
    private var following = false
    /// Whether the notch shows calls. One under way as they're left to the menu bar is still followed,
    /// to its end.
    private var shows = false
    private var partial = ""
    /// The last status heard, and when.
    private var heardStatus: (status: Status, at: Date)?
    /// The name the call service logged for the last call dialled on the Mac, and when.
    private var dialled: (name: String, at: Date)?
    /// After a call, while its Live Activity is still kept out of the menu bar.
    private var afterEnd: Task<Void, Never>?
    /// The call service's Live Activity ended since the last call did.
    private var activityEnded = false
    /// The call service's process, as it was when the last call ended.
    private var servicePID: pid_t?
    /// A call that rang out unanswered, if nothing in the log says so.
    private var unanswered: Task<Void, Never>?
    private var pressing = false
    /// Where the banner shows, while it's brought back to press one of its buttons.
    private var shownAt: CGRect?
    /// At the bench, where nothing is hidden.
    private var benched = false

    /// The banners' thread reads this as each banner is made: brought back to be pressed, it's left.
    nonisolated private static let leaving = OSAllocatedUnfairLock(initialState: false)
    nonisolated static var leavesBanner: Bool { leaving.withLock { $0 } }

    /// How long a call's Live Activity stays out of the menu bar after the call, at least: macOS
    /// shows a banner to say a call placed on the Mac is over half a second later, and lets the
    /// Live Activity go within another second (seen 2026-12-03).
    nonisolated static let afterEndHold: Duration = .seconds(2)
    /// And at most, should macOS keep it longer, as when the call is placed again from that banner.
    nonisolated static let afterEndLongest: Duration = .seconds(20)
    /// A status said to be ringing or dialling, heard longer ago than this, is taken as stale.
    nonisolated static let statusLasts: TimeInterval = 120

    /// What a Glance that didn't quit cleanly left on the menu bar's list goes back.
    func start() {
        denyList.apply(hiding: false)
    }

    /// Follows the calls while the notch shows them, and stops, putting back anything hidden, when it
    /// doesn't. One under way then is followed to its end, its Live Activity back in the menu bar: the
    /// notch shows it as it stands, and hides that again, should it be chosen again. Asked as often as
    /// anything changes; only a change does anything.
    func follow(_ on: Bool) {
        guard on != shows else { return }
        shows = on
        if on {
            if following {
                if reading != nil, !pressing, !benched { denyList.apply(hiding: pressable) }
                return
            }
            following = true
            followStatus()
            return
        }
        if reading != nil {
            if !pressing { denyList.apply(hiding: false) }
            return
        }
        stopFollowing()
    }

    private func stopFollowing() {
        following = false
        reader?.stop()
        reader = nil
        partial = ""
        heardStatus = nil
        dialled = nil
        afterEnd?.cancel()
        afterEnd = nil
        unanswered?.cancel()
        if !pressing { denyList.apply(hiding: false) }
    }

    /// The call's status as last heard: nil while nothing's heard, and for one said to be ringing or
    /// dialling too long ago to still be so.
    var status: Status? {
        guard let heardStatus else { return nil }
        if heardStatus.status.dialling, Date.now.timeIntervalSince(heardStatus.at) > Self.statusLasts { return nil }
        return heardStatus.status
    }

    // MARK: The banner

    /// The call's banner was made: `inWindow` is where the call's part is in its window, which is
    /// `windowSize`; `onScreen` is where it shows, when it was left in place.
    func bannerShown(inWindow: CGRect, windowSize: CGSize, onScreen: CGRect?) {
        if Self.leavesBanner {
            shownAt = onScreen
            return
        }
        // Only while the notch shows calls. One call is read once, as it's told again as other
        // windows come; a call placed on the Mac has nothing to read; and a call just over has its
        // banner made only to say so.
        guard following, reading == nil, afterEnd == nil else { return }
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
        guard following, reading == nil else { return }
        reading = popup
        changed?(popup)
        denyList.apply(hiding: true)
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
        benched = true
        following = true
        afterEnd?.cancel()
        afterEnd = nil
        var popup = CallPopup.read(banner, accurate: false, banner: true)
        popup.name = popup.name.map { CallPhotos.fullName(startingWith: $0) ?? $0 }
        Self.log.notice("Stand-in call read: name \(popup.name ?? "none", privacy: .public), green \(popup.green != nil, privacy: .public), red \(popup.red != nil, privacy: .public)")
        reading = popup
        changed?(popup)
    }

    /// At the bench: a line as Control Center or the call service writes it in the log, with nothing
    /// hidden.
    func simulateLog(_ line: String) {
        benched = true
        following = true
        heard(line + "\n")
    }

    // MARK: The call's status, from the log

    enum Status: Equatable {
        /// Coming in, and placed on the Mac and being dialled: Control Center's "Ringing" and "Sending".
        case ringing, sending, connected, ended

        /// Not yet answered, either way.
        var dialling: Bool { self == .ringing || self == .sending }
    }

    /// What one of the log's lines says.
    enum Heard: Equatable {
        /// A call's status changed; `phone` for a call through the iPhone, as Control Center names it.
        case status(Status, phone: Bool)
        /// A call was dialled on the Mac, to someone the call service names, or doesn't.
        case dialled(name: String?)
        /// A Live Activity ended, of the process with that ID.
        case activityEnded(pid: pid_t)
    }

    nonisolated static let predicate =
        #"(process == "ControlCenter" AND eventMessage CONTAINS "resolvedStatusChangedForCall") OR (process == "callservicesd" AND eventMessage CONTAINS "Incoming message of type CallDisconnected") OR (process == "callservicesd" AND eventMessage BEGINSWITH "dialRequest:") OR (process == "liveactivitiesd" AND eventMessage BEGINSWITH "Ending activity")"#

    /// What a line of `log stream --style ndjson` says, or a bare message, as the bench writes them.
    nonisolated static func heard(in line: String) -> Heard? {
        let message = Self.message(in: line)
        // A dial request describes the call before it's placed, "stat=Idle" and all.
        if message.hasPrefix("dialRequest:") { return .dialled(name: dialledName(in: message)) }
        if message.hasPrefix("Ending activity") {
            guard let match = message.firstMatch(of: #/^Ending activity [0-9A-Fa-f-]+\.(\d+)/#), let pid = pid_t(match.output.1) else { return nil }
            return .activityEnded(pid: pid)
        }
        guard let status = status(in: message) else { return nil }
        return .status(status, phone: message.contains("svc=Telephony") || message.contains("p=com.apple.coretelephony"))
    }

    /// The log's message, from a line of `log stream --style ndjson`; anything else as it is.
    nonisolated static func message(in line: String) -> String {
        guard line.first == "{", let data = line.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let message = object["eventMessage"] as? String
        else { return line }
        return message
    }

    /// A status from one of Control Center's lines: "stat=Active", or the iPhone saying the call's over.
    nonisolated static func status(in line: String) -> Status? {
        if line.contains("CallDisconnected") { return .ended }
        guard let range = line.range(of: #"stat=[A-Za-z]+"#, options: .regularExpression) else { return nil }
        switch line[range].dropFirst(5) {
        case "Ringing": return .ringing
        case "Sending": return .sending
        case "Active", "Held": return .connected
        case "Disconnected", "Disconnecting", "Idle": return .ended
        default: return nil
        }
    }

    /// Who a call dialled on the Mac is to, as the call service describes the request: "displayContext:
    /// <TUCallDisplayContext 0x… name=Sam Taylor personNameComponents=…". The contact's name, or what
    /// the Phone app shows for a number; nil where it names no one.
    nonisolated static func dialledName(in message: String) -> String? {
        guard let context = message.range(of: "displayContext: <TUCallDisplayContext "),
            let start = message.range(of: " name=", range: context.upperBound..<message.endIndex),
            let end = message.range(of: " personNameComponents=", range: start.upperBound..<message.endIndex)
        else { return nil }
        let name = message[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name == "(null)" ? nil : name
    }

    private func followStatus() {
        guard reader == nil, following else { return }
        reader = LogFeed.shared.read(.calls) { data in
            guard let text = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { CallLiveActivity.shared.heard(text) } }
        } ended: {
            // Should it stop, as when the log's own service starts again, it's started again.
            CallLiveActivity.shared.reader = nil
            CallLiveActivity.shared.partial = ""
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated { CallLiveActivity.shared.followStatus() }
            }
        }
        if reader == nil { Self.log.error("Call status can't be followed") }
    }

    /// The log's lines, as they come.
    func heard(_ text: String) {
        let lines = (partial + text).split(separator: "\n", omittingEmptySubsequences: false)
        partial = text.hasSuffix("\n") ? "" : String(lines.last ?? "")
        for line in lines.dropLast(text.hasSuffix("\n") ? 0 : 1) {
            switch Self.heard(in: String(line)) {
            case .status(let status, let phone): statusChanged(status, phone: phone)
            case .dialled(let name): named(name)
            case .activityEnded(let pid): if pid == servicePID { activityEnded = true }
            case nil: break
            }
        }
    }

    private func statusChanged(_ status: Status, phone: Bool) {
        guard following else { return }
        heardStatus = (status, .now)
        switch status {
        case .sending:
            guard phone, reading == nil else { return }
            placed()
        case .ringing:
            // Its banner is read before anything's hidden: one just over hides nothing any more.
            guard reading == nil, afterEnd != nil else { return }
            afterEnd?.cancel()
            afterEnd = nil
            if !benched { denyList.apply(hiding: false) }
        case .connected:
            guard var reading, reading.started == nil else { return }
            Self.log.notice("Call answered")
            answered(&reading)
        case .ended:
            guard reading != nil else { return }
            Self.log.notice("Call over")
            ended()
        }
    }

    /// A call placed on the Mac: kept out of the menu bar before it's drawn there, unless only there can it
    /// be ended, and shown in the notch until it's answered or over.
    private func placed() {
        afterEnd?.cancel()
        afterEnd = nil
        let pressable = pressable
        if !benched { denyList.apply(hiding: pressable) }
        var popup = CallPopup()
        if let dialled, Date.now.timeIntervalSince(dialled.at) < 10 { popup.name = dialled.name }
        let left = benched ? "at the bench" : pressable ? "kept out of the menu bar" : "left in the menu bar, as its buttons can't be pressed"
        Self.log.notice("Call placed: \(left, privacy: .public), name \(popup.name != nil, privacy: .public)")
        placedOnMac = true
        reading = popup
        changed?(popup)
    }

    /// The call service named who a call dialled on the Mac is to, before Control Center says it's
    /// being placed, or, should the lines come the other way round, after.
    private func named(_ name: String?) {
        guard let name else { return dialled = nil }
        dialled = (name, .now)
        guard var reading, reading.name == nil, reading.green == nil, reading.red == nil, reading.started == nil else { return }
        reading.name = name
        self.reading = reading
        changed?(reading)
    }

    /// Answered, here or on the iPhone, or picked up by whoever was called: its time starts now.
    private func answered(_ reading: inout CallPopup) {
        unanswered?.cancel()
        reading.green = nil
        reading.started = .now
        self.reading = reading
        changed?(reading)
    }

    private func ended() {
        unanswered?.cancel()
        reading = nil
        changed?(nil)
        // Over in the menu bar: macOS says so itself, and there's nothing more to follow.
        guard shows || benched else { return stopFollowing() }
        if !pressing { keepOutAfterEnd() }
    }

    /// The call's Live Activity stays out of the menu bar a moment after the call, while macOS says
    /// it's over, then goes back for the next call's banner to show and be read. A call coming in
    /// meanwhile puts it back at once.
    private func keepOutAfterEnd() {
        afterEnd?.cancel()
        activityEnded = false
        servicePID = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundle).first?.processIdentifier
        afterEnd = Task { [weak self] in
            try? await Task.sleep(for: Self.afterEndHold)
            let deadline = ContinuousClock.now + Self.afterEndLongest - Self.afterEndHold
            while !Task.isCancelled, ContinuousClock.now < deadline, self?.waitsForActivityEnd == true {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard let self, !Task.isCancelled else { return }
            afterEnd = nil
            if !benched { denyList.apply(hiding: false) }
        }
    }

    /// The call service is still running, and its Live Activity hasn't ended since the call did.
    private var waitsForActivityEnd: Bool {
        guard let servicePID, !activityEnded else { return false }
        return NSRunningApplication(processIdentifier: servicePID) != nil
    }

    // MARK: Pressing its buttons

    /// Presses one of its buttons, where it shows: it's brought back for that moment, opened from
    /// the menu bar if it has folded, and hidden again after while the call goes on. One that couldn't be
    /// pressed stays, for a person to press.
    func press(_ button: CallBanners.Button) {
        guard !pressing, reading != nil, !benched else { return }
        pressing = true
        Task { [weak self] in
            let pressed = await self?.pressNow(button) == true
            guard let self else { return }
            pressing = false
            Self.leaving.withLock { $0 = false }
            guard shows, pressed else { return denyList.apply(hiding: false) }
            denyList.apply(hiding: true)
            if reading == nil { keepOutAfterEnd() }
        }
    }

    /// Whether it was found and pressed.
    private func pressNow(_ button: CallBanners.Button) async -> Bool {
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
            return false
        }
        let popup = await Task.detached { CallPopup.read(image, accurate: false, banner: true) }.value
        guard let spot = button == .green ? popup.green : popup.red else {
            Self.log.error("Call's \(button == .green ? "green" : "red", privacy: .public) button wasn't found")
            return false
        }
        await CallBanners.click(at: CGPoint(x: shown.minX + shown.width * spot.x, y: shown.minY + shown.height * spot.y))
        Self.log.notice("Pressed the call's \(button == .green ? "green" : "red", privacy: .public) button")
        try? await Task.sleep(for: .milliseconds(400))
        if button == .green, var reading { answered(&reading) }
        return true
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
