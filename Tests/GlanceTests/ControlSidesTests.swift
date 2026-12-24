import Foundation
import Testing

@testable import Glance

/// Where each of the player's controls is, as its pop-up in Settings and the welcome tour puts it.
@Suite("The player's two buttons")
struct ControlSidesTests {
    private let standard = ControlSides()

    @Test("The player comes with the star on the left and Sound Output on the right")
    func first() {
        #expect(standard.place(of: .favorite) == .left && standard.place(of: .output) == .right)
        for control in [PlayerSlot.shuffle, .repeatMode, .lyrics] { #expect(standard.place(of: control) == nil) }
    }

    @Test("Put on a side, a control takes the place of what was there, which goes off")
    func put() {
        var sides = standard
        sides.put(.lyrics, on: .right)
        #expect(sides == ControlSides(left: .favorite, right: .lyrics))
        #expect(sides.place(of: .output) == nil)
    }

    @Test("Put on the other side, it changes places with what's there")
    func swapped() {
        var sides = standard
        sides.put(.favorite, on: .right)
        #expect(sides == ControlSides(left: .output, right: .favorite))
    }

    @Test("Turned off, its side is left empty")
    func off() {
        var sides = standard
        sides.put(.favorite, on: nil)
        #expect(sides == ControlSides(left: .empty, right: .output))
        sides.put(.output, on: .left)
        #expect(sides == ControlSides(left: .output, right: .empty))
    }

    @Test("Where it already is, or off already, nothing changes")
    func same() {
        var sides = standard
        sides.put(.favorite, on: .left)
        sides.put(.shuffle, on: nil)
        #expect(sides == standard)
    }

    @Test("In use in a picture, a control is where it is; one that isn't in the player, on the left, but for Lyrics")
    func pictured() {
        #expect(PicturedControl.slot(.output).place(in: standard) == .right)
        #expect(PicturedControl.slot(.favorite).place(in: standard) == .left)
        #expect(PicturedControl.slot(.shuffle).place(in: standard) == .left)
        #expect(PicturedControl.slot(.lyrics).place(in: standard) == .right)
        #expect(PicturedControl.slot(.lyrics).place(in: ControlSides(left: .lyrics, right: .empty)) == .left)
        #expect(PicturedControl.dj.place(in: standard) == .left)
    }

    @Test("However they're put, no control is ever on both sides")
    func neverTwice() {
        for first in PlayerSlot.controls {
            for second in PlayerSlot.controls {
                for (one, other) in [(ControlPlace.left, ControlPlace.right), (.right, .left), (.left, .left), (.right, .right)] {
                    var sides = standard
                    sides.put(first, on: one)
                    sides.put(second, on: other)
                    #expect(sides.place(of: second) == other)
                    #expect(sides.left != sides.right || sides.left == .empty)
                }
            }
        }
    }
}
