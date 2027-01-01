//
//  MacTroubles.swift
//  Glance
//
//  Created by Gaty on 01/01/2027.
//

import Foundation

/// Something of macOS's own that Glance runs and can't reach, as after an update of macOS that moves it.
struct MacTrouble: Equatable, Sendable {
    /// As the title of an issue begins, in English as they all are.
    let part: String
    let error: String

    init(_ part: String, _ error: String) {
        // The name of the user's folder is theirs.
        (self.part, self.error) = (part, error.replacingOccurrences(of: NSHomeDirectory(), with: "~").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var title: String { "\(part) can't be reached on macOS \(Self.macOS)" }
    var body: String {
        """
        Glance couldn't reach this in macOS, and shows its own in its place.

        - macOS \(Self.macOS)
        - Glance \(BuildInfo.version)

        ```text
        \(error)
        ```
        """
    }

    /// The version and the build: 27.4 (26D5036l).
    static let macOS: String = {
        let version = ProcessInfo.processInfo.operatingSystemVersion, patch = version.patchVersion > 0 ? ".\(version.patchVersion)" : ""
        var build = [CChar](repeating: 0, count: 64)
        var size = build.count
        sysctlbyname("kern.osversion", &build, &size, nil, 0)
        return "\(version.majorVersion).\(version.minorVersion)\(patch) (\(String(decoding: build.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)))"
    }()
}

/// Says what can't be reached in an issue on Glance's repository, with the error (the user, 2026-12-31: "if apple moves, or
/// for some reason glance can't reach the code it was trying to launch, it should send an issue to the github repo").
///
/// An issue is public, and somebody's own, and Glance has no account. So it's sent only from the Mac of somebody who works
/// on Glance: one where GitHub's `gh` is signed in and may write to the repository. From any other nothing is sent. It has
/// the error and the versions of macOS and Glance in it, and nothing of the user's. There's one of each for a version of
/// macOS, whichever Glance was first to find it.
@MainActor
final class MacTroubles {
    /// None until Glance itself opens, so nothing that's only tried out can send anything.
    static var shared: MacTroubles?
    nonisolated static let repository = "imgaty/Glance"
    private static let key = "macTroublesSent"

    /// What `gh` prints; nil if it isn't there, or fails.
    typealias Tool = @Sendable (_ arguments: [String]) async -> Data?
    private let gh: Tool, kept: UserDefaults
    private var last: Task<Void, Never>?

    init(gh: @escaping Tool = MacTroubles.gh, kept: UserDefaults = .standard) { (self.gh, self.kept) = (gh, kept) }

    /// As Glance opens, with what can be told by then.
    static func start() {
        shared = MacTroubles()
        if !MacBanners.missing.isEmpty { tell("The banners' own views", "SystemBannerUI no longer has:\n" + MacBanners.missing.joined(separator: "\n")) }
    }

    nonisolated static func tell(_ part: String, _ error: String) {
        Task { @MainActor in shared?.tell(MacTrouble(part, error)) }
    }

    /// One after another, so two of the same are one.
    private func tell(_ trouble: MacTrouble) {
        last = Task { [last = self.last] in
            await last?.value
            await send(trouble)
        }
    }

    /// Whether there's an issue for it now, this one or one from before.
    @discardableResult
    func send(_ trouble: MacTrouble) async -> Bool {
        let sent = kept.stringArray(forKey: Self.key) ?? []
        guard !sent.contains(trouble.title) else { return true }
        guard await said(["api", "repos/\(Self.repository)", "--jq", ".permissions.push"]) == ["true"],
            let there = await said(["issue", "list", "--repo", Self.repository, "--state", "all", "--limit", "1000", "--json", "title", "--jq", ".[].title"])
        else { return false }
        if !there.contains(trouble.title) {
            guard await said(["issue", "create", "--repo", Self.repository, "--title", trouble.title, "--body", trouble.body]) != nil else { return false }
        }
        kept.set(sent + [trouble.title], forKey: Self.key)
        return true
    }

    private func said(_ arguments: [String]) async -> [String]? {
        await gh(arguments).map { String(decoding: $0, as: UTF8.self).split(separator: "\n").map(String.init) }
    }

    /// Where Homebrew and MacPorts put it: an app isn't told where else its user keeps tools.
    nonisolated static let gh: Tool = { arguments in
        let places = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/opt/local/bin/gh"]
        guard let place = places.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return nil }
        return await Task.detached(priority: .utility) { SpotifyDJ.output(of: URL(fileURLWithPath: place), arguments, within: 30) }.value
    }
}
