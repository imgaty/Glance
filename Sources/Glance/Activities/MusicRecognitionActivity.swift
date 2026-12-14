//
//  MusicRecognitionActivity.swift
//  Glance
//
//  Created by Gaty on 14/11/2026.
//

import AVFoundation
import AppKit
import Security
import ShazamKit
import os

/// A recognition session started in Glance, or one following a song search macOS began for
/// someone else (see `follow`). It never writes songs to the person's Shazam library.
@MainActor
final class MusicRecognitionActivity: ObservableObject {
    static let shared = MusicRecognitionActivity(
        isEnabled: {
            (UserDefaults.standard.object(forKey: Preferences.activityRecognition) as? Bool ?? true)
                && (UserDefaults.standard.object(forKey: Preferences.notchEnabled) as? Bool ?? true)
        }, followsElsewhere: { LiveActivityPlace.allowsRecognitionsElsewhere() }, listens: { MusicRecognitionActivity.signedForShazam })

    /// Whether this copy of Glance is signed as an app of a developer team, which ShazamKit needs
    /// to match a song. Built and signed on a Mac without a paid developer account, it isn't, and
    /// every match is refused as "Missing entitlements" (seen 2026-11-29): a song search begun
    /// elsewhere is then shown as it listens, without listening along (see `follow`).
    nonisolated static let signedForShazam: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.application-identifier" as CFString, nil) != nil
    }()

    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "songSearches")

    enum Permission: Equatable {
        case notDetermined, authorized, denied, restricted
    }

    struct Song: Equatable, Sendable {
        let title: String
        let artist: String?
        let artworkURL: URL?
        let musicURL: URL?
        let webURL: URL?

        init(title: String?, artist: String?, artworkURL: URL? = nil, musicURL: URL? = nil, webURL: URL? = nil) {
            self.title = Self.nonempty(title) ?? String(localized: "Song Found")
            self.artist = Self.nonempty(artist)
            self.artworkURL = Self.webLink(artworkURL)
            self.musicURL = Self.webLink(musicURL)
            self.webURL = Self.webLink(webURL)
        }

        private static func nonempty(_ value: String?) -> String? {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }

        private static func webLink(_ url: URL?) -> URL? {
            guard let url, url.scheme?.lowercased() == "https", url.host != nil else { return nil }
            return url
        }
    }

    enum Failure: Equatable, Sendable {
        case connection, recognition, configuration

        var title: String {
            switch self {
            case .connection: String(localized: "Connection Problem")
            case .recognition: String(localized: "Couldn't Recognize Music")
            case .configuration: String(localized: "Music Recognition Unavailable")
            }
        }

        var message: String {
            switch self {
            case .connection: String(localized: "Check your internet connection, then try again.")
            case .recognition: String(localized: "Music recognition is unavailable right now. Try again.")
            case .configuration: String(localized: "Music recognition isn't available in this build of Glance.")
            }
        }
    }

    enum Result: Equatable, Sendable {
        case match(Song), noMatch, failure(Failure)
    }

    enum State: Equatable {
        case idle, requestingPermission, recognizing, match(Song), noMatch, denied, restricted, failure(Failure), cancelled

        var isWorking: Bool {
            self == .requestingPermission || self == .recognizing
        }

        var title: String {
            switch self {
            case .idle: String(localized: "Recognize Music")
            case .requestingPermission: String(localized: "Microphone Access")
            case .recognizing: String(localized: "Recognizing Music…")
            case .match(let song): song.title
            case .noMatch: String(localized: "No Song Found")
            case .denied: String(localized: "Microphone Access Is Off")
            case .restricted: String(localized: "Microphone Access Is Restricted")
            case .failure(let failure): failure.title
            case .cancelled: String(localized: "Recognition Canceled")
            }
        }
    }

    /// A fresh session for each request prevents a cancelled session's delayed result or cancel
    /// command from affecting a later request. Test sessions must supply their own operations.
    @MainActor
    struct Session {
        var result: @MainActor () async -> Result
        var cancel: @MainActor () -> Void
    }

    @MainActor
    struct Backend {
        var permission: () -> Permission
        var requestPermission: () async -> Bool
        var makeSession: () -> Session
        var openURL: (URL) -> Bool
        var openMicrophoneSettings: () -> Bool
        /// The song a search macOS ran found, if it found one, begun since then (see `ShazamHistory`).
        var foundSince: (Date) async -> Song? = { _ in nil }
        /// A found song's cover, fetched before it shows, so it comes in whole rather than after a
        /// stand-in.
        var loadCover: (URL) async -> NSImage? = { _ in nil }

        static var native: Backend {
            Backend(
                permission: Native.permission,
                requestPermission: { await AVCaptureDevice.requestAccess(for: .audio) },
                makeSession: Native.session,
                openURL: { NSWorkspace.shared.open($0) },
                openMicrophoneSettings: {
                    guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") else { return false }
                    return NSWorkspace.shared.open(url)
                }, foundSince: { await ShazamHistory.waitForSong(since: $0) },
                loadCover: { url in
                    var request = URLRequest(url: url, timeoutInterval: 3)
                    request.cachePolicy = .returnCacheDataElseLoad
                    guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
                    return NSImage(data: data)
                })
        }
    }

    @Published private(set) var state: State = .idle {
        didSet {
            guard state.isWorking != oldValue.isWorking else { return }
            listeningSince = state.isWorking ? .now : nil
            if state.isWorking {
                // Only the real notch listens for its waveform; the bench and tests make one up.
                levels.madeUp = benched || !live
                // Showing someone else's search, it listens only with the microphone already allowed.
                if !mirroring || levels.madeUp || backend.permission() == .authorized { levels.start() }
            } else {
                levels.stop()
            }
            // As the iPhone's: "No song found." shows a moment, then the activity goes.
            if state == .noMatch { closeLater(after: noMatchDelay) }
        }
    }
    @Published private(set) var actionFailure: String?
    /// The found song's cover, fetched before the song shows. Kept once the song is put away, as the
    /// notch closing over it still shows it, until the next search starts.
    @Published private(set) var cover: NSImage?
    @Published private(set) var identity: UUID?
    /// When it began listening, for the words that follow "Listening…" as it goes on.
    @Published private(set) var listeningSince: Date?
    /// How loud what it hears is, for the waveform beside the camera, as the iPhone's.
    let levels = RecordingLevels()
    /// How long Canceled and "No song found." show before the activity goes, as the iPhone's leave
    /// once canceled, and once nothing was found.
    private let closeDelay: Duration
    private let noMatchDelay: Duration
    private var closing: Task<Void, Never>?

    var isPresented: Bool { state != .idle }
    var isWorking: Bool { state.isWorking }

    private let backend: Backend
    private let isEnabled: () -> Bool
    private let followsElsewhere: () -> Bool
    /// Whether this copy of Glance can match a song, to listen along with a search begun elsewhere.
    private let listens: () -> Bool
    /// Stops the search macOS began that this one follows, as Cancel stops this one.
    var stopFollowed: @MainActor () -> Void = {}
    /// Whether this search follows one macOS began (see `follow`).
    private(set) var following = false
    /// ShazamKit refused this copy of Glance: a search begun elsewhere is only shown from then on.
    private(set) var unavailable = false
    /// Showing a search macOS runs for someone else without listening along, as AirDrop's progress
    /// is shown from what macOS says of it: from when ShazamKit's service starts recording for it
    /// until it stops, then the song it found, from the Shazam library it's saved to, or none.
    private(set) var mirroring = false
    /// When the search shown began.
    private var mirroredSince: Date?
    private let live: Bool
    private var benched = false
    private var settingsObserver: NSObjectProtocol?
    private var shutdownObserver: NSObjectProtocol?
    private var task: Task<Void, Never>?
    private var session: Session?
    private var request: UUID?

    init(
        backend: Backend? = nil, closeDelay: Duration = .seconds(1.2), noMatchDelay: Duration = .seconds(ShazamLook.showsNoMatch),
        isEnabled: @escaping () -> Bool = { true }, followsElsewhere: @escaping () -> Bool = { true },
        listens: @escaping () -> Bool = { true }
    ) {
        self.backend = backend ?? .native
        self.live = backend == nil
        self.closeDelay = closeDelay
        self.noMatchDelay = noMatchDelay
        self.isEnabled = isEnabled
        self.followsElsewhere = followsElsewhere
        self.listens = listens
        levels.withBands = true
    }

    /// Goes once the state it shows has been seen, unless something else happened meanwhile.
    private func closeLater(after delay: Duration) {
        let shown = (state, identity)
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, state == shown.0, identity == shown.1 else { return }
            dismiss()
        }
    }

    /// Observe only lifecycle preferences here. Starting Glance never starts recognition.
    func start() {
        guard settingsObserver == nil else { return }
        wasEnabled = isEnabled()
        settingsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
        shutdownObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
    }

    func settingsChanged() {
        guard !benched else { return }
        let enabled = isEnabled()
        if !enabled { dismiss() }
        defer { wasEnabled = enabled }
        // Chosen for the notch while macOS listens for someone else: shown from here.
        if enabled, wasEnabled == false, let since = goingElsewhere() { follow(since: since) }
    }

    private var wasEnabled: Bool?
    /// When a search macOS runs for someone else began, while one's going on (see
    /// `SystemRecognitionWatch`).
    var goingElsewhere: () -> Date? = { nil }

    /// A song search macOS began for someone else, from Control Center, Siri or another app, began
    /// listening (see `SystemRecognitionWatch`): Glance listens along with a search of its own, so the
    /// notch shows it as its own, with the song it finds. It never asks for the microphone itself:
    /// without access already given, or in a copy that can't match songs, it shows the search as it
    /// listens instead (see `mirroring`). With Menu Bar chosen, it's left to macOS.
    func follow(since began: Date = .now) {
        guard !isWorking, !benched, followsElsewhere() else { return }
        guard listens(), !unavailable, backend.permission() == .authorized else {
            Self.log.notice("Showing a song search begun elsewhere: unavailable \(self.unavailable, privacy: .public), signed \(Self.signedForShazam, privacy: .public)")
            return mirror(since: began)
        }
        recognize()
        following = isWorking
    }

    /// Shows the search macOS runs, listening to nothing to name the song.
    private func mirror(since began: Date) {
        guard isEnabled(), !live || ActivityBench.scene == nil else { return }
        endRequest()
        closing?.cancel()
        cover = nil
        mirroring = true
        mirroredSince = began
        following = true
        identity = UUID()
        actionFailure = nil
        state = .recognizing
    }

    /// The search macOS ran for someone else stopped listening: one only shown ends on the song it
    /// found, saved to the person's Shazam library a moment after, or on "No song found."
    func followedEnded() {
        guard mirroring, isWorking, request == nil else { return }
        // A moment's slack: the song's date is when macOS began, a little before it was heard.
        let since = (mirroredSince ?? listeningSince ?? .now) - 5
        let token = UUID()
        request = token
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            let song = await backend.foundSince(since)
            guard request == token, !Task.isCancelled else { return }
            if let url = song?.artworkURL {
                cover = await backend.loadCover(url)
                guard request == token, !Task.isCancelled else { return }
            }
            mirroring = false
            following = false
            finish(token)
            state = song.map { .match($0) } ?? .noMatch
        }
    }

    /// Call only in response to an explicit Recognize Music or Try Again action, or to follow a
    /// search macOS began (see `follow`). Constructing the model, enabling the activity, opening its
    /// view and expanding the notch never start recording.
    func recognize() {
        guard !isWorking else { return }
        following = false
        mirroring = false
        cover = nil
        guard benched || isEnabled(), benched || !live || ActivityBench.scene == nil else { return }
        identity = UUID()
        actionFailure = nil
        if benched {
            state = .recognizing
            return
        }
        switch backend.permission() {
        case .denied:
            state = .denied
            return
        case .restricted:
            state = .restricted
            return
        case .authorized:
            state = .recognizing
        case .notDetermined:
            state = .requestingPermission
        }

        let token = UUID()
        request = token
        task = Task { @MainActor [weak self] in
            guard let self, request == token, !Task.isCancelled else { return }
            guard isEnabled() else {
                dismiss()
                return
            }
            if state == .requestingPermission {
                let allowed = await backend.requestPermission()
                guard request == token, !Task.isCancelled else { return }
                guard isEnabled() else {
                    dismiss()
                    return
                }
                guard allowed else {
                    state = backend.permission() == .restricted ? .restricted : .denied
                    finish(token)
                    return
                }
            }
            // Recheck after the async permission prompt and before creating any recording session.
            guard backend.permission() == .authorized else {
                state = backend.permission() == .restricted ? .restricted : .denied
                finish(token)
                return
            }
            let current = backend.makeSession()
            session = current
            state = .recognizing
            let result = await current.result()
            guard request == token, !Task.isCancelled else { return }
            if case .match(let song) = result, let url = song.artworkURL {
                cover = await backend.loadCover(url)
                guard request == token, !Task.isCancelled else { return }
            }
            // Even a framework failure must leave the microphone off. Stop before publishing a
            // terminal state so the visible result never implies recording has finished early.
            current.cancel()
            session = nil
            guard isEnabled() else {
                dismiss()
                return
            }
            switch backend.permission() {
            case .denied: state = .denied
            case .restricted: state = .restricted
            default:
                switch result {
                case .match(let song): state = .match(song)
                case .noMatch: state = .noMatch
                case .failure(.configuration) where following:
                    // The search someone else began goes on in macOS: it's shown till it ends.
                    unavailable = true
                    mirroring = true
                    mirroredSince = listeningSince
                    finish(token)
                    return
                case .failure(let failure):
                    if failure == .configuration { unavailable = true }
                    state = .failure(failure)
                }
            }
            finish(token)
        }
    }

    func cancel() {
        guard isWorking else { return }
        if following { stopFollowed() }
        following = false
        mirroring = false
        endRequest()
        state = .cancelled
        actionFailure = nil
        closeLater(after: closeDelay)
    }

    /// Used for Done, disabling the activity or app shutdown. Collapsing the notch should leave
    /// the request running and keep Cancel available when the activity is expanded again.
    func dismiss() {
        endRequest()
        following = false
        mirroring = false
        state = .idle
        identity = nil
        actionFailure = nil
        if benched { ActivityBench.shared.stopped(.recognition) }
    }

    func openSong() {
        guard case .match(let song) = state, let url = song.musicURL ?? song.webURL else { return }
        guard !benched, !live || ActivityBench.scene == nil else {
            actionFailure = nil
            return
        }
        actionFailure = backend.openURL(url) ? nil : String(localized: "The song couldn't be opened. Try again.")
    }

    func openMicrophoneSettings() {
        guard state == .denied else { return }
        guard !benched, !live || ActivityBench.scene == nil else {
            actionFailure = nil
            return
        }
        actionFailure = backend.openMicrophoneSettings() ? nil : String(localized: "Open System Settings, then Privacy & Security → Microphone.")
    }

    /// Inert source-build presentation. Neither its buttons nor rendering reach the microphone,
    /// the recognition service, or another app.
    /// At the bench: the search going on finds its song, as one search does, its cover fetched.
    func benchFound(_ song: Song, cover: NSImage?) {
        guard benched else { return }
        self.cover = cover
        state = .match(song)
    }

    func bench(_ state: State, actionFailure: String? = nil) {
        endRequest()
        benched = true
        identity = state == .idle ? nil : UUID()
        self.state = state
        self.actionFailure = actionFailure
    }

    private func endRequest() {
        request = nil
        task?.cancel()
        task = nil
        session?.cancel()
        session = nil
    }

    private func finish(_ token: UUID) {
        guard request == token else { return }
        request = nil
        task = nil
    }

    /// Shazam's general match-attempt error also covers service/configuration failures, so it
    /// must not be labeled "No Internet" without an actual underlying networking error.
    static func failure(for error: Error) -> Failure {
        var current = error as NSError
        for _ in 0..<8 {
            // 202 alone is a general match failure, not proof of a signing problem. Only
            // the explicitly observed framework diagnostic supports this nonretryable state.
            if current.domain == SHError.errorDomain, current.code == SHError.Code.matchAttemptFailed.rawValue {
                let messages = [NSLocalizedDescriptionKey, NSLocalizedFailureReasonErrorKey, NSDebugDescriptionErrorKey]
                    .compactMap { current.userInfo[$0] as? String }
                if messages.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("Missing entitlements") == .orderedSame }) {
                    return .configuration
                }
            }
            if current.domain == NSURLErrorDomain,
                [
                    NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotConnectToHost,
                    NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorTimedOut,
                ].contains(current.code)
            {
                return .connection
            }
            guard let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
            current = underlying
        }
        return .recognition
    }

    @MainActor
    private enum Native {
        static func permission() -> Permission {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .notDetermined: .notDetermined
            case .authorized: .authorized
            case .denied: .denied
            case .restricted: .restricted
            @unknown default: .restricted
            }
        }

        static func session() -> Session {
            let managed = SHManagedSession()
            return Session(
                result: {
                    // Do not call prepare(): it starts prerecording. Only this explicit request
                    // starts SHManagedSession, which manages its own microphone capture.
                    guard !Task.isCancelled else { return .failure(.recognition) }
                    return await withTaskCancellationHandler {
                        switch await managed.result() {
                        case .match(let match):
                            guard let item = match.mediaItems.first else { return .failure(.recognition) }
                            return .match(
                                Song(
                                    title: item.title, artist: item.artist, artworkURL: item.artworkURL,
                                    musicURL: item.appleMusicURL, webURL: item.webURL))
                        case .noMatch: return .noMatch
                        case .error(let error, _): return .failure(MusicRecognitionActivity.failure(for: error))
                        }
                    } onCancel: {
                        managed.cancel()
                    }
                }, cancel: { managed.cancel() })
        }
    }
}
