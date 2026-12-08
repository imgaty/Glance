//
//  UpdateFlowTests.swift
//  GlanceTests
//
//  Created by Gaty on 03/12/2026.
//

import Foundation
import Testing

@testable import Glance

/// Settings' Software Update group, step by step, from what Sparkle reports: looking, found,
/// downloading, installing, and what's left when something stops or fails.
@MainActor
@Suite("Update flow")
struct UpdateFlowTests {
    private let offer = UpdateOffer(version: "0.4.0", size: 12_300_000, notes: "• Added a thing.")

    @Test("Looking, then up to date")
    func upToDate() {
        let flow = UpdateFlow()
        flow.checkStarted()
        #expect(flow.status == .checking)
        flow.notFound()
        #expect(flow.status == .upToDate)
        // Sparkle ends every check by tearing down; up to date stays.
        flow.ended()
        #expect(flow.status == .upToDate)
    }

    @Test("Found while Settings shows: Update Now downloads, unpacks and installs without asking again")
    func installs() {
        let flow = UpdateFlow()
        var choices: [UpdateChoice] = []
        flow.checkStarted()
        flow.found(offer, userInitiated: true) { choices.append($0) }
        #expect(flow.status == .available(offer))
        #expect(choices.isEmpty)
        flow.install()
        #expect(choices == [.install])
        flow.downloadStarted {}
        flow.downloadExpects(12_300_000)
        flow.downloadReceived(4_100_000)
        flow.downloadReceived(8_200_000)
        #expect(flow.status == .downloading(offer, received: 12_300_000, expected: 12_300_000))
        flow.installStarted()
        #expect(flow.status == .installing(offer))
        var ready: [UpdateChoice] = []
        flow.readyToInstall { ready.append($0) }
        #expect(ready == [.install])
        #expect(flow.status == .installing(offer))
    }

    @Test("Found by the daily check: set aside at once, and Update Now looks again and installs it")
    func foundInBackground() {
        let flow = UpdateFlow()
        var looked = 0
        flow.check = { looked += 1 }
        var first: [UpdateChoice] = []
        flow.found(offer, userInitiated: false) { first.append($0) }
        #expect(first == [.dismiss])
        #expect(flow.status == .available(offer))
        flow.ended()
        #expect(flow.status == .available(offer))
        flow.install()
        #expect(looked == 1)
        // Looking again keeps showing the download about to start, not "Checking for updates…".
        flow.checkStarted()
        #expect(flow.status == .downloading(offer, received: 0, expected: 12_300_000))
        var second: [UpdateChoice] = []
        flow.found(offer, userInitiated: true) { second.append($0) }
        #expect(second == [.install])
    }

    @Test("Leaving Settings with an update shown sets it aside, once")
    func setAside() {
        let flow = UpdateFlow()
        var choices: [UpdateChoice] = []
        flow.found(offer, userInitiated: true) { choices.append($0) }
        flow.setAside()
        flow.setAside()
        #expect(choices == [.dismiss])
        #expect(flow.status == .available(offer))
    }

    @Test("Cancelling a download goes back to the update found")
    func cancels() {
        let flow = UpdateFlow()
        var cancelled = false
        flow.found(offer, userInitiated: true) { _ in }
        flow.install()
        flow.downloadStarted { cancelled = true }
        flow.cancel()
        #expect(cancelled)
        flow.ended()
        #expect(flow.status == .available(offer))
    }

    @Test("A failed check says so; a failed download keeps the update to try again")
    func fails() {
        let flow = UpdateFlow()
        flow.checkStarted()
        flow.failed()
        #expect(flow.status == .failed(.check))

        var choices: [UpdateChoice] = []
        var looked = 0
        flow.check = { looked += 1 }
        flow.found(offer, userInitiated: true) { choices.append($0) }
        flow.install()
        flow.downloadStarted {}
        flow.failed()
        #expect(flow.status == .failed(.download(offer)))
        flow.ended()
        #expect(flow.status == .failed(.download(offer)))
        // Update Now tries again, by looking for it once more.
        flow.install()
        #expect(looked == 1)
        #expect(flow.status == .downloading(offer, received: 0, expected: 12_300_000))
    }

    @Test("A release that can only be read about isn't installed")
    func informationOnly() {
        let flow = UpdateFlow()
        let page = UpdateOffer(version: "0.4.0", size: nil, notes: "", infoURL: URL(string: "https://github.com"))
        var choices: [UpdateChoice] = []
        flow.found(page, userInitiated: true) { choices.append($0) }
        #expect(choices == [.dismiss])
        flow.install()
        #expect(flow.status == .available(page))
    }

    @Test("The release notes' HTML reads as lines, a bullet before each change")
    func notes() {
        let html = "<h3>Player</h3><ul><li>Added <code>Lyrics</code> &amp; more.</li><li>Fixed a &quot;bug&quot;.</li></ul><p>Thanks</p>"
        #expect(UpdateOffer.text(fromHTML: html) == "Player\n• Added Lyrics & more.\n• Fixed a \"bug\".\nThanks")
    }

    @Test("A download reads as the system writes one")
    func downloadText() {
        #expect(SoftwareUpdateGroup.downloaded(0, of: 0) == SoftwareUpdateGroup.bytes(0))
        let text = SoftwareUpdateGroup.downloaded(4_100_000, of: 12_300_000)
        #expect(text.contains(SoftwareUpdateGroup.bytes(4_100_000)))
        #expect(text.contains(SoftwareUpdateGroup.bytes(12_300_000)))
    }
}
