import Testing

@testable import Glance

@Suite("One opening rule for every live activity")
struct HoverOpeningTests {
    private func outcome(onHover: Bool, held: Bool = false, announcement: Bool = false, extendable: Bool = false, two: Bool = false)
        -> NotchController.HoverOutcome
    {
        NotchController.hoverOutcome(onHover: onHover, buttonHeld: held, announcement: announcement, extendable: extendable, twoActivities: two)
    }

    @Test("With Click, the pointer only swells the notch, whatever shows in it")
    func click() {
        #expect(outcome(onHover: false) == .swell)
        // A device or its case, or a Focus, doesn't extend under the pointer.
        #expect(outcome(onHover: false, announcement: true, extendable: true) == .swell)
        #expect(outcome(onHover: false, announcement: true) == .swell)
        #expect(outcome(onHover: false, two: true) == .swell)
    }

    @Test("With hover, the notch opens, or an announcement with an extended view extends")
    func hover() {
        #expect(outcome(onHover: true) == .open)
        #expect(outcome(onHover: true, announcement: true, extendable: true) == .extend)
        // One without an extended view stays; the notch opens once it's over.
        #expect(outcome(onHover: true, announcement: true) == .swell)
        // Two activities wait for the pointer to stop.
        #expect(outcome(onHover: true, two: true) == .swell)
    }

    @Test("With the button held, something's being dragged: nothing opens or extends")
    func dragging() {
        #expect(outcome(onHover: true, held: true) == .swell)
        #expect(outcome(onHover: true, held: true, announcement: true, extendable: true) == .swell)
    }
}
