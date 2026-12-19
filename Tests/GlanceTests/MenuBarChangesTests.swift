import Foundation
import Testing

@testable import Glance

@Suite("Looking in the menu bar as it changes")
struct MenuBarChangesTests {
    /// A menu bar that changes when told, and a clock moved by hand.
    final class Bar: @unchecked Sendable {
        var now = Date(timeIntervalSinceReferenceDate: 0)
        var changed: Date? = Date(timeIntervalSinceReferenceDate: -100)
        var shows: String?
        var looks = 0

        func read(_ look: MenuBarLook<String?>, always: Bool = false) -> String? {
            look.read(always: always) {
                looks += 1
                return shows
            }
        }
        func look() -> MenuBarLook<String?> { MenuBarLook(changed: { self.changed }, now: { self.now }) { $0 != nil } }
    }

    @Test("Nothing changing, it isn't looked at again for 15 seconds")
    func quiet() {
        let bar = Bar(), look = bar.look()
        for second in 0..<15 {
            bar.now = Date(timeIntervalSinceReferenceDate: Double(second))
            #expect(bar.read(look) == nil)
        }
        #expect(bar.looks == 1)
        bar.now = Date(timeIntervalSinceReferenceDate: 15)
        _ = bar.read(look)
        #expect(bar.looks == 2)
    }

    @Test("Once it changes it's looked at until what shows has settled")
    func changes() {
        let bar = Bar(), look = bar.look()
        _ = bar.read(look)
        bar.changed = bar.now + 5
        for tenth in stride(from: 5.0, through: 12, by: 1) {
            bar.now = Date(timeIntervalSinceReferenceDate: tenth)
            // Put together a moment after the change is told of.
            if tenth == 7 { bar.shows = "alarm" }
            #expect(bar.read(look) == (tenth < 7 ? nil : "alarm"))
        }
    }

    @Test("What's there is looked at every time until it's gone")
    func followed() {
        let bar = Bar(), look = bar.look()
        bar.shows = "recording"
        for second in 0..<10 {
            bar.now = Date(timeIntervalSinceReferenceDate: Double(second))
            #expect(bar.read(look) == "recording")
        }
        #expect(bar.looks == 10)
        bar.shows = nil
        bar.now += 1
        #expect(bar.read(look) == nil)
        #expect(bar.read(look) == nil)
        #expect(bar.looks == 11)
    }

    @Test("A menu bar that can't be followed is looked at every time, and so is one asked for always")
    func everyTime() {
        let bar = Bar(), look = bar.look()
        bar.changed = nil
        for _ in 0..<3 { _ = bar.read(look) }
        #expect(bar.looks == 3)
        bar.changed = bar.now - 100
        for _ in 0..<3 { _ = bar.read(look, always: true) }
        #expect(bar.looks == 6)
    }

    @Test("A look that fails is made again")
    func failed() {
        struct Unreadable: Error {}
        let bar = Bar(), look = bar.look()
        #expect(throws: Unreadable.self) { try look.read { throw Unreadable() } }
        _ = bar.read(look)
        #expect(bar.looks == 1)
    }
}
