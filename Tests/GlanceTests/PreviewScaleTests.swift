import Foundation
import Testing

@testable import Glance

@MainActor
@Suite("How large the notch is in the pictures of it")
struct PreviewScaleTests {
    private let closed = CGSize(width: 185, height: 32)

    @Test("In every picture the player is as large as on the screen, and its wider layout fits")
    func scale() {
        #expect(NotchPreview.scale(on: .top, closed: closed) == 1)
        for layout in PlayerLayout.allCases {
            let scale = NotchPreview.scale(on: layout, closed: closed)
            #expect((layout.size(closed: closed).width + PlayerLayout.cornerRadius * 2) * scale <= NotchPreview.size.width)
        }
    }

    @Test("Settings' picture shows no less than the least")
    func size() {
        #expect(PreviewHeader.width >= NotchPreview.size.width)
    }

    @Test("The notch and what's at the menu bar's end are a picture apart: never in sight at once, and no further", arguments: [200.0, 440, 555, 560, 900])
    func apart(_ room: Double) {
        for width in [NotchPreview.size.width, PreviewHeader.width] {
            for shown in PlayerLayout.allCases.map({ width / NotchPreview.scale(on: $0, closed: closed) }) {
                let span = ScreenSpan(shown: shown, room: room)
                let asFarBack: CGFloat = max(shown, min(CGFloat(room), ScreenSpan.mostMenuBar))
                let shownOnRight = span.end - span.cut
                // Where the picture of the notch ends, the menu bar's begins, and all there is to see is in it.
                #expect(abs(shownOnRight - span.menuBarShown - shown / 2) < 0.001)
                #expect(span.end - room >= shown / 2 - 0.001)
                // Drawn back only as far as its icons need, and never so far that they're too small.
                #expect(span.menuBarShown == asFarBack)
                #expect((span.cut > 0) == (room > span.menuBarShown))
            }
        }
    }
}
