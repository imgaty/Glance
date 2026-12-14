//
//  Updater.swift
//  Glance
//
//  Created by Gaty on 11/10/2026.
//

import AppKit
import Sparkle

/// Check for Updates…, through Sparkle: it reads the appcast (`updater/appcast.xml`) uploaded with
/// Glance's latest GitHub release, and downloads a newer release's disk image, installing it once its
/// signature matches the key in Info.plist. By default it looks once a day, downloads on its own,
/// and installs when Glance quits. release.sh makes the releases.
///
/// What it finds shows in Settings > General as Software Update shows macOS's, rather than in
/// Sparkle's own windows: Glance draws each step, and Sparkle looks, downloads and installs as before.
@MainActor
final class Updater: NSObject, ObservableObject {
    static let shared = Updater()

    /// False in builds without an update key, which can't check.
    @Published private(set) var isAvailable = false
    /// False while a check is underway, and when the updater isn't available.
    @Published private(set) var canCheck = false
    /// The version of a newer release Sparkle found that isn't installed yet: the menu bar icon has a
    /// dot, and Check for Updates… reads Update…, until it's installed, skipped or no longer offered.
    /// Kept between launches, so the dot doesn't wait for the next day's check.
    @Published private(set) var foundVersion: String?
    /// Where Settings' Software Update group is: looking, up to date, found, downloading, installing.
    let flow = UpdateFlow()

    /// Looking every day, downloading and installing, all without asking.
    var updatesAutomatically: Bool {
        get { updater?.automaticallyDownloadsUpdates ?? false }
        set {
            objectWillChange.send()
            updater?.automaticallyChecksForUpdates = newValue
            updater?.automaticallyDownloadsUpdates = newValue
        }
    }

    /// Opens Settings on General, where the update shows, when Sparkle asks for it.
    var onShow: (() -> Void)?

    private var updater: SPUUpdater?
    private var driver: UpdateDriver?
    private var canCheckWatch: NSKeyValueObservation?
    /// When Settings last looked, so going from page to page doesn't ask GitHub each time.
    private var lastLook: Date?

    /// Builds made before the update key existed have none to check signatures against, and Sparkle
    /// would greet them with an error, so they leave it off.
    func start() {
        guard updater == nil, Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let driver = UpdateDriver(flow: flow) { [weak self] in self?.onShow?() }
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)
        self.driver = driver
        self.updater = updater
        flow.check = { [weak updater] in updater?.checkForUpdates() }
        do {
            try updater.start()
        } catch {
            return
        }
        isAvailable = true
        found(Self.waiting(UserDefaults.standard.string(forKey: Preferences.updateFound), installed: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String))
        canCheckWatch = updater.observe(\.canCheckForUpdates, options: [.initial]) { [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheck = can }
        }
    }

    /// Busy with an update already, Settings shows it rather than looking again.
    func checkForUpdates() {
        guard canCheck else { return onShow?() ?? () }
        lastLook = .now
        updater?.checkForUpdates()
    }

    /// Settings > General shows: it looks again, as Software Update does when it opens, unless it
    /// looked a moment ago or is busy with an update.
    func look() {
        guard isAvailable, canCheck, Date.now.timeIntervalSince(lastLook ?? .distantPast) > 60 else { return }
        switch flow.status {
        case .idle, .upToDate, .available, .failed: checkForUpdates()
        case .checking, .downloading, .installing: break
        }
    }

    /// A release found earlier, if it's still newer than the version running, which it isn't once
    /// it's installed. Compared as Sparkle compares versions.
    nonisolated static func waiting(_ found: String?, installed: String?) -> String? {
        guard let found, let installed else { return nil }
        return SUStandardVersionComparator.default.compareVersion(installed, toVersion: found) == .orderedAscending ? found : nil
    }

    func found(_ version: String?) {
        foundVersion = version
        if let version {
            UserDefaults.standard.set(version, forKey: Preferences.updateFound)
        } else {
            UserDefaults.standard.removeObject(forKey: Preferences.updateFound)
        }
    }
}

/// What Sparkle found, for the dot and Update…. Nothing here changes how updates are looked for,
/// downloaded or installed, so releases and the appcast stay as every installed version reads them.
extension Updater: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.versionString
        Task { @MainActor in self.found(version) }
    }

    /// Up to date, or the newest release needs a newer macOS, or was skipped.
    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Task { @MainActor in self.found(nil) }
    }

    nonisolated func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem, state: SPUUserUpdateState) {
        guard choice == .skip else { return }
        Task { @MainActor in self.found(nil) }
    }

    /// Glance quits to be opened again as the new version: what it hides in the menu bar stays
    /// hidden in between (see `Relaunch`).
    nonisolated func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        FileManager.default.createFile(atPath: Relaunch.marker.path, contents: nil)
    }
}

/// What Settings shows of Glance's updates, as Software Update shows macOS's.
enum UpdateStatus: Equatable {
    /// Not looked for since Glance opened.
    case idle
    case checking
    case upToDate
    case available(UpdateOffer)
    /// How much has come and how much there is: 0 while that's not known.
    case downloading(UpdateOffer, received: Int64, expected: Int64)
    /// Unpacked and put in place; Glance opens again on the new version.
    case installing(UpdateOffer)
    case failed(UpdateFailure)
}

enum UpdateFailure: Equatable {
    case check
    /// The release found, to try again.
    case download(UpdateOffer)
}

/// A newer release, as the appcast describes it.
struct UpdateOffer: Equatable {
    var version: String
    /// In bytes, when the appcast says.
    var size: Int64?
    /// What's new, as plain text with a bullet in front of each change.
    var notes: String
    /// A release that can only be read about, on this page, rather than installed.
    var infoURL: URL?

    /// The release notes, which release.sh writes as HTML, as lines of text.
    static func text(fromHTML html: String) -> String {
        var text = html
        for (pattern, replacement) in [
            (#"(?i)<li[^>]*>"#, "• "), (#"(?i)</(li|p|h[1-6])>|<br\s*/?>"#, "\n"), (#"<[^>]+>"#, ""),
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// What to tell Sparkle about an update it found or has ready.
enum UpdateChoice {
    case install, dismiss
}

/// The steps of looking for, downloading and installing an update, from what Sparkle reports, kept
/// apart from Sparkle so each can be tried. An update found while Settings shows waits for Update Now;
/// one found by the daily check is set aside, and Update Now looks again and installs what it finds.
@MainActor
final class UpdateFlow: ObservableObject {
    @Published private(set) var status = UpdateStatus.idle
    /// Asks Sparkle to look, as Check for Updates does.
    var check: () -> Void = {}

    private var offer: UpdateOffer?
    private var choice: ((UpdateChoice) -> Void)?
    private var cancelDownload: (() -> Void)?
    /// Update Now was chosen: what's found next, or ready, is installed without asking again.
    private var installing = false
    private var received: Int64 = 0
    private var expected: Int64 = 0
    private var shownAt = Date.distantPast

    /// Looking.
    func checkStarted() {
        // Looking again to install what's found keeps showing the download about to start.
        if !installing { status = .checking }
    }

    func found(_ offer: UpdateOffer, userInitiated: Bool, reply: @escaping (UpdateChoice) -> Void) {
        self.offer = offer
        if installing, offer.infoURL == nil {
            status = .downloading(offer, received: 0, expected: offer.size ?? 0)
            reply(.install)
        } else if userInitiated, offer.infoURL == nil {
            choice = reply
            status = .available(offer)
        } else {
            installing = false
            reply(.dismiss)
            status = .available(offer)
        }
    }

    /// Update Now: installs the update shown, or, if Sparkle has set it aside, looks again for it.
    /// After a download failed, it tries again.
    func install() {
        let offer: UpdateOffer
        switch status {
        case .available(let shown), .failed(.download(let shown)): offer = shown
        default: return
        }
        guard offer.infoURL == nil else { return }
        installing = true
        status = .downloading(offer, received: 0, expected: offer.size ?? 0)
        if let choice {
            self.choice = nil
            choice(.install)
        } else {
            check()
        }
    }

    /// Settings closed with an update shown: Sparkle sets it aside, and it shows again next time.
    func setAside() {
        guard let choice else { return }
        self.choice = nil
        choice(.dismiss)
    }

    func cancel() {
        cancelDownload?()
    }

    func downloadStarted(cancel: @escaping () -> Void) {
        cancelDownload = cancel
        received = 0
        expected = offer?.size ?? 0
        showDownload(force: true)
    }

    func downloadExpects(_ length: Int64) {
        expected = length
        showDownload(force: true)
    }

    func downloadReceived(_ length: Int64) {
        received += length
        showDownload(force: false)
    }

    /// The bar moves ten times a second at most, rather than with every piece that arrives.
    private func showDownload(force: Bool) {
        guard let offer, force || Date.now.timeIntervalSince(shownAt) >= 0.1 || (expected > 0 && received >= expected) else { return }
        shownAt = .now
        status = .downloading(offer, received: received, expected: expected)
    }

    /// Downloaded: unpacking, then putting it in place.
    func installStarted() {
        cancelDownload = nil
        guard let offer else { return }
        status = .installing(offer)
    }

    /// Ready to put in place: at once, after Update Now; otherwise when Update Now is chosen.
    func readyToInstall(reply: @escaping (UpdateChoice) -> Void) {
        guard let offer else { return reply(.dismiss) }
        if installing {
            status = .installing(offer)
            reply(.install)
        } else {
            choice = reply
            status = .available(offer)
        }
    }

    func notFound() {
        offer = nil
        installing = false
        status = .upToDate
    }

    func installed() {
        offer = nil
        installing = false
        status = .upToDate
    }

    func failed() {
        let wasInstalling = installing
        installing = false
        choice = nil
        cancelDownload = nil
        if wasInstalling, let offer {
            status = .failed(.download(offer))
        } else {
            status = .failed(.check)
        }
    }

    /// Sparkle stopped what it was doing: a check cancelled, or a download cancelled or given up.
    func ended() {
        choice = nil
        cancelDownload = nil
        installing = false
        switch status {
        case .checking: status = .idle
        case .downloading, .installing: status = offer.map(UpdateStatus.available) ?? .idle
        case .idle, .upToDate, .available, .failed: break
        }
    }

    /// The release notes, when they come from their own page rather than the appcast.
    func notes(_ notes: String) {
        guard var offer, !notes.isEmpty else { return }
        offer.notes = notes
        self.offer = offer
        if case .available = status { status = .available(offer) }
    }
}

/// Sparkle's steps, handed to the flow Settings shows, in place of Sparkle's own windows.
private final class UpdateDriver: NSObject, SPUUserDriver {
    private let flow: UpdateFlow
    private let show: () -> Void

    init(flow: UpdateFlow, show: @escaping () -> Void) {
        self.flow = flow
        self.show = show
    }

    /// Glance's Info.plist turns the daily check on, so Sparkle doesn't ask; if it ever does, the
    /// answer is the same.
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        MainActor.assumeIsolated { flow.checkStarted() }
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let offer = UpdateOffer(
            version: appcastItem.displayVersionString,
            size: appcastItem.contentLength > 0 ? Int64(appcastItem.contentLength) : nil,
            notes: UpdateOffer.text(fromHTML: appcastItem.itemDescription ?? ""),
            infoURL: appcastItem.isInformationOnlyUpdate ? appcastItem.infoURL : nil)
        MainActor.assumeIsolated {
            flow.found(offer, userInitiated: state.userInitiated) { reply($0 == .install ? .install : .dismiss) }
        }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        let html = String(data: downloadData.data, encoding: .utf8) ?? ""
        MainActor.assumeIsolated { flow.notes(UpdateOffer.text(fromHTML: html)) }
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        MainActor.assumeIsolated { flow.notFound() }
        acknowledgement()
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        MainActor.assumeIsolated { flow.failed() }
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        MainActor.assumeIsolated { flow.downloadStarted(cancel: cancellation) }
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        MainActor.assumeIsolated { flow.downloadExpects(Int64(clamping: expectedContentLength)) }
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        MainActor.assumeIsolated { flow.downloadReceived(Int64(clamping: length)) }
    }

    func showDownloadDidStartExtractingUpdate() {
        MainActor.assumeIsolated { flow.installStarted() }
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        MainActor.assumeIsolated {
            flow.readyToInstall { reply($0 == .install ? .install : .dismiss) }
        }
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        MainActor.assumeIsolated { flow.installStarted() }
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        MainActor.assumeIsolated { flow.installed() }
        acknowledgement()
    }

    func showUpdateInFocus() {
        MainActor.assumeIsolated { show() }
    }

    func dismissUpdateInstallation() {
        MainActor.assumeIsolated { flow.ended() }
    }
}
