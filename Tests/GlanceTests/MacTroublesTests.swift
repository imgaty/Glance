//
//  MacTroublesTests.swift
//  Glance
//
//  Created by Gaty on 01/01/2027.
//

import Foundation
import Testing
import os

@testable import Glance

/// GitHub's tool is made up in all of these: nothing leaves the Mac.
@MainActor
@Suite("What can't be reached in macOS")
struct MacTroublesTests {
    private final class Hub: Sendable {
        let asked = OSAllocatedUnfairLock(initialState: [[String]]()), titles: OSAllocatedUnfairLock<[String]>
        let mayWrite: String?
        init(mayWrite: String?, titles: [String] = []) { (self.mayWrite, self.titles) = (mayWrite, OSAllocatedUnfairLock(initialState: titles)) }
        func answer(_ arguments: [String]) -> Data? {
            asked.withLock { $0.append(arguments) }
            switch arguments.prefix(2) {
            case ["issue", "list"]: return Data(titles.withLock { $0.joined(separator: "\n") }.utf8)
            case ["issue", "create"]:
                titles.withLock { $0.append(arguments[5]) }
                return Data("https://github.com/…\n".utf8)
            default: return mayWrite.map { Data(($0 + "\n").utf8) }
            }
        }
        var sent: [[String]] { asked.withLock { $0.filter { $0.prefix(2) == ["issue", "create"] } } }
    }

    private func troubles(_ hub: Hub) -> MacTroubles { MacTroubles(gh: { hub.answer($0) }, kept: UserDefaults(suiteName: "GlanceTroubles-\(UUID().uuidString)")!) }

    @Test("One is sent once, with the error and the versions, and nothing of the user's")
    func sent() async throws {
        let hub = Hub(mayWrite: "true"), sender = troubles(hub)
        let trouble = MacTrouble("The code for the timer pill", "Symbol not found: _one\nReferenced from: \(NSHomeDirectory())/Glance.app\n")
        #expect(await sender.send(trouble))
        #expect(await sender.send(trouble))
        let issue = try #require(hub.sent.first)
        #expect(hub.sent.count == 1 && issue.contains("imgaty/Glance"))
        #expect(issue[5] == "The code for the timer pill can't be reached on macOS \(MacTrouble.macOS)")
        #expect(issue[7].contains("Symbol not found: _one\nReferenced from: ~/Glance.app\n```") && issue[7].contains("Glance \(BuildInfo.version)"))
        #expect(!(issue[5] + issue[7]).contains(NSUserName()))
    }

    @Test("None is sent where there's one already, nor from a Mac that may not write to the repository", arguments: ["true", "false", nil])
    func notSent(mayWrite: String?) async {
        let trouble = MacTrouble("Music's lyrics", "gone"), hub = Hub(mayWrite: mayWrite, titles: mayWrite == "true" ? [trouble.title] : [])
        #expect(await troubles(hub).send(trouble) == (mayWrite == "true"))
        #expect(hub.sent.isEmpty)
    }

    @Test("What a helper couldn't do is told, in its words or macOS's", arguments: [("echo \"can't: no TimerPill\"; exit 1", "no TimerPill"), ("echo 'dyld[1]: Symbol not found: _two' >&2; kill -6 $$", "It quit with signal 6.\ndyld[1]: Symbol not found: _two")])
    func helper(script: String, error: String) async throws {
        guard #available(macOS 27.4, *) else { return }
        let hub = Hub(mayWrite: "true"), before = MacTroubles.shared, folder = PillsHelper.folder()
        MacTroubles.shared = troubles(hub)
        defer { MacTroubles.shared = before }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appending(path: "helper")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let helper = PillsHelper("made-up", folder: folder, program: program)
        #expect(helper != nil)
        #expect(await eventually { hub.sent.contains { $0[5].hasPrefix("The code for the made-up pill") && $0[7].contains("```text\n\(error)\n```") } })
        #expect(hub.sent.count { $0[5].contains("made-up") } == 1)
    }

    @Test("This macOS has all that the banners take")
    func banners() {
        #expect(MacBanners.missing.isEmpty)
        if #available(macOS 27.3, *) { #expect(MacBanners.isThere) } else { #expect(!MacBanners.isThere) }
    }
}
