import CoreGraphics
import Testing

@testable import Glance

@Suite("Closing the open notch on a click")
struct NotchClickOutsideTests {
    @Test("A click anywhere but the notch and the bubble beside it closes the open notch, right up to its edge")
    func clickAnywhere() {
        let notch = CGRect(x: 500, y: 900, width: 400, height: 120)
        let bubble = CGRect(x: 920, y: 990, width: 40, height: 30)
        #expect(!NotchController.closes(onClickAt: CGPoint(x: 700, y: 950), notch: notch, bubble: bubble))
        #expect(!NotchController.closes(onClickAt: CGPoint(x: 930, y: 1000), notch: notch, bubble: bubble))
        // Just past its edge, inside the margin the pointer is allowed before it has left.
        #expect(NotchController.closes(onClickAt: CGPoint(x: 700, y: 896), notch: notch, bubble: bubble))
        #expect(NotchController.closes(onClickAt: CGPoint(x: 905, y: 950), notch: notch, bubble: nil))
        // Anywhere else on the screen.
        #expect(NotchController.closes(onClickAt: CGPoint(x: 10, y: 10), notch: notch, bubble: bubble))
    }
}
