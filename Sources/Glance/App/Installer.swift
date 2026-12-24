//
//  Installer.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit

/// Glance moving to Applications by itself, opened from where it was downloaded (see `InstallWindowController`).
struct Installer: Sendable {
    /// This copy, where it's run from.
    let copy: URL
    /// Where it goes.
    let place: URL

    /// A copy opened from Applications by one that wasn't there, which then has nothing left to move.
    static let argument = "--installed"
    /// Asked once and left where it was: it isn't asked about again.
    static let declinedKey = "installDeclined"

    /// For a copy that isn't in Applications. One built on this Mac stays where it was built.
    static func needed(_ bundle: Bundle = .main, arguments: [String] = CommandLine.arguments, in applications: URL = Installer.applications) -> Installer? {
        let app = bundle.bundleURL
        guard app.pathExtension == "app", let id = bundle.bundleIdentifier, bundle.object(forInfoDictionaryKey: "GlanceSourceDirectory") == nil,
            !arguments.contains(argument), !isInstalled(origin(of: app))
        else { return nil }
        return Installer(copy: app, place: place(for: id, in: applications))
    }

    /// In the Mac's Applications folder or someone's own, on any disk, or in a folder in one.
    static func isInstalled(_ app: URL) -> Bool { app.deletingLastPathComponent().pathComponents.contains("Applications") }

    /// Where an app really is: macOS runs a downloaded one from a temporary place, where nothing can be changed.
    static func origin(of app: URL) -> URL {
        typealias Origin = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
            let origin = dlsym(security, "SecTranslocateCreateOriginalPathForURL"),
            let real = unsafeBitCast(origin, to: Origin.self)(app as CFURL, nil)?.takeRetainedValue()
        else { return app }
        return real as URL
    }

    /// The Mac's own, or, for someone who can't change what's in it, the one in their home folder.
    static var applications: URL {
        let shared = URL(filePath: "/Applications", directoryHint: .isDirectory)
        return FileManager.default.isWritableFile(atPath: shared.path) ? shared : .homeDirectory.appending(path: "Applications", directoryHint: .isDirectory)
    }

    /// Where it goes in there, in place of an older copy. Other apps are called Glance too: beside one, it's
    /// numbered as Finder numbers copies.
    static func place(for id: String, in applications: URL) -> URL {
        var place = applications.appending(path: "Glance.app", directoryHint: .isDirectory), number = 2
        while FileManager.default.fileExists(atPath: place.path), info(of: place)["CFBundleIdentifier"] as? String != id {
            place = applications.appending(path: "Glance \(number).app", directoryHint: .isDirectory)
            number += 1
        }
        return place
    }

    /// This version, or a later one, is there already: that's the one to open.
    var isThere: Bool {
        guard let there = Self.build(of: place), let own = Self.build(of: copy) else { return false }
        return there >= own
    }

    private static func build(of app: URL) -> Int? { (info(of: app)["CFBundleVersion"] as? String).flatMap(Int.init) }

    /// Read afresh each time, as a bundle keeps what it read once.
    private static func info(of app: URL) -> [String: Any] { CFBundleCopyInfoDictionaryInDirectory(app as CFURL) as? [String: Any] ?? [:] }

    /// Copies it there. It's whole before it takes its place, so nothing half copied is ever left there.
    func install() throws {
        let files = FileManager.default, folder = place.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
        defer { try? files.removeItem(at: work) }
        let new = work.appending(path: place.lastPathComponent, directoryHint: .isDirectory)
        try files.copyItem(at: copy, to: new)
        Self.clear(new)
        if files.fileExists(atPath: place.path) {
            _ = try files.replaceItemAt(place, withItemAt: new, options: .usingNewMetadataOnly)
        } else {
            try files.moveItem(at: new, to: place)
        }
    }

    /// Takes the mark of a download off the copy: macOS has asked about this one, and would ask once more, and
    /// run it from a temporary place too.
    private static func clear(_ app: URL) {
        let inside = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { ($0 as? URL)?.path } ?? []
        for path in [app.path] + inside { removexattr(path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    /// Opens the one that's there.
    @MainActor
    func open() async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = !Self.others.contains { $0.bundleURL?.standardizedFileURL == place.standardizedFileURL }
        configuration.arguments = [Self.argument]
        configuration.addsToRecentItems = false
        _ = try await NSWorkspace.shared.openApplication(at: place, configuration: configuration)
    }

    /// The other copies that are open.
    @MainActor
    private static var others: [NSRunningApplication] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0 != .current && !$0.isTerminated }
    }

    /// Any other copy quits, as from Terminal, which takes no permission: only one can have the notch.
    @MainActor
    static func quitOthers() async {
        let others = others
        others.forEach { kill($0.processIdentifier, SIGTERM) }
        for _ in 0..<40 where others.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(50)) }
    }
}
