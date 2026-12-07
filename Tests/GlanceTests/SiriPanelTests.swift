import CoreGraphics
import Foundation
import Testing

@testable import Glance

@Suite("Siri asked from the notch's menus")
struct SiriPanelTests {
    private func window(owner: pid_t, _ rect: CGRect) -> [String: Any] {
        [kCGWindowOwnerPID as String: owner, kCGWindowBounds as String: rect.dictionaryRepresentation]
    }

    @Test("Siri's panel is its first window big enough, turned to AppKit's points")
    func panel() throws {
        let windows = [
            window(owner: 7, CGRect(x: 0, y: 0, width: 400, height: 400)),
            // Siri's small mark, then its panel, as the Siri AI app keeps them.
            window(owner: 743, CGRect(x: 0, y: 482, width: 54, height: 54)),
            window(owner: 743, CGRect(x: 647, y: 47, width: 420, height: 650)),
        ]
        let frame = try #require(SiriPanel.frame(of: windows, owners: [743], screenTop: 982))
        #expect(frame == CGRect(x: 647, y: 982 - 47 - 650, width: 420, height: 650))
        #expect(SiriPanel.frame(of: windows, owners: [99], screenTop: 982) == nil)
    }

    @Test("Siri counts as asked from a menu while it's up, or a moment after it closed")
    func asked() {
        let now = Date.now
        #expect(SiriPanel.askedFromMenu(menuUp: true, menuEnded: .distantPast, now: now))
        #expect(SiriPanel.askedFromMenu(menuUp: false, menuEnded: now.addingTimeInterval(-1), now: now))
        #expect(!SiriPanel.askedFromMenu(menuUp: false, menuEnded: now.addingTimeInterval(-3), now: now))
        #expect(!SiriPanel.askedFromMenu(menuUp: false, menuEnded: .distantPast, now: now))
    }
}
