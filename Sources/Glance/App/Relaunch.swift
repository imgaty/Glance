//
//  Relaunch.swift
//  Glance
//
//  Created by Gaty on 14/12/2026.
//

import AppKit

/// Glance quit only to be opened again straight away, as `build.sh --run`, and so Rebuild, does it,
/// and as an update does once it's installed. What it hides in the menu bar is left hidden for the
/// new copy to take on, and what only a running copy can cover, it covers again as soon as it starts
/// (see `SharingPillCover`). Before, macOS's own came back until the new copy had heard for itself:
/// 2.4 s for Now Playing's, 8 s for the microphone's (seen 2026-12-13).
@MainActor
enum Relaunch {
    /// Left by `build.sh` just before it quits Glance to open the new build, or by Glance itself as an
    /// update is to relaunch it, in the user's own temporary folder, which the script reads with
    /// `getconf DARWIN_USER_TEMP_DIR`.
    nonisolated static var marker: URL { URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "dev.vibe.Glance.relaunch") }
    /// Left by `build.sh` in its place when everything Glance keeps is erased before the new build opens,
    /// as Rebuild has it. Which of the menu bar's own Live Activities Glance hid is lost with it, so the
    /// old copy shows those again; what needs nothing kept to be taken on stays as it is (see
    /// `SharingPillRoom`).
    nonisolated static var freshStartMarker: URL { URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "dev.vibe.Glance.freshstart") }
    /// How old a marker, or what the old copy handed over, can be and still count: the script leaves
    /// the marker a moment before Glance is quit, and opens the new copy once the old one has gone.
    nonisolated static let fresh: TimeInterval = 30

    private static var asked: Bool?
    private static var askedFreshStart: Bool?

    /// Whether Glance is quitting to be opened again. The marker's read once, as quitting begins, and
    /// taken away, so it counts for this quit alone.
    static var quitting: Bool {
        if let asked { return asked }
        let relaunching = take(marker)
        asked = relaunching
        return relaunching
    }

    /// Whether Glance is quitting to be opened again with all it keeps erased. Read once too.
    static var quittingForFreshStart: Bool {
        if let askedFreshStart { return askedFreshStart }
        let starting = take(freshStartMarker)
        askedFreshStart = starting
        return starting
    }

    /// A marker left for a copy that wasn't running, taken away as Glance starts, so it can't count
    /// for a quit long after.
    static func launched() {
        for marker in [marker, freshStartMarker] { try? FileManager.default.removeItem(at: marker) }
    }

    /// Whether there's a marker made within `fresh` of `now`, taken away as it's read.
    nonisolated static func take(_ marker: URL, now: Date = .now) -> Bool {
        // From the file itself each time: a URL keeps what it read of a file, a deleted one's too.
        let made = (try? FileManager.default.attributesOfItem(atPath: marker.path))?[.modificationDate] as? Date
        try? FileManager.default.removeItem(at: marker)
        return made.map { isFresh($0, now: now) } ?? false
    }

    nonisolated static func isFresh(_ date: Date, now: Date = .now) -> Bool {
        let age = now.timeIntervalSince(date)
        return age >= -fresh && age <= fresh
    }

    // MARK: Quit & Reopen

    /// System Settings' Privacy & Security, whose own process quits an app on "Quit & Reopen".
    nonisolated static let privacySettings = "com.apple.settings.PrivacySecurity.extension"

    /// The process quitting Glance to open it again, when "Quit & Reopen" was clicked as something was
    /// allowed; nil for any other quit.
    static func reopener(
        of event: NSAppleEventDescriptor?,
        sender: (NSAppleEventDescriptor) -> pid_t? = { $0.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value },
        named name: (pid_t) -> String? = { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
    ) -> pid_t? {
        guard let event, event.eventClass == kCoreEventClass, event.eventID == kAEQuitApplication, let process = sender(event), name(process) == privacySettings else { return nil }
        return process
    }

    /// Has Glance opened again once it's quit by "Quit & Reopen". System Settings opens it, but only 3
    /// seconds after quitting it, and never once it's been closed itself: closed 2.7 seconds after, it
    /// left Glance shut (2026-12-23). So Glance leaves a script behind, which opens it as soon as System
    /// Settings has gone, or once System Settings had its time, and leaves alone a copy already open.
    static func reopen(from settings: pid_t) {
        let script = Process()
        script.executableURL = URL(fileURLWithPath: "/bin/sh")
        script.arguments = ["-c", reopening, "sh", "\(getpid())", "\(settings)", ProcessInfo.processInfo.processName, "40", "/usr/bin/open", "-g", Bundle.main.bundlePath]
        script.standardInput = FileHandle.nullDevice
        script.standardOutput = FileHandle.nullDevice
        script.standardError = FileHandle.nullDevice
        try? script.run()
    }

    /// Takes the copy quitting, System Settings' process, the app's name, how many tenths of a second
    /// System Settings has to open it, then the command that does otherwise. A copy that hasn't quit
    /// after 10 seconds isn't about to, and there's nothing to open.
    nonisolated static let reopening = """
        quitting=$1 settings=$2 name=$3 left=$4 tries=100; shift 4
        running() { pgrep -qx -U "$(id -u)" "$name"; }
        while kill -0 "$quitting" 2>/dev/null; do
            [ $((tries -= 1)) -gt 0 ] || exit
            sleep 0.1
        done
        while [ $((left -= 1)) -ge 0 ] && kill -0 "$settings" 2>/dev/null; do
            running && exit
            sleep 0.1
        done
        running || exec "$@"
        """
}
