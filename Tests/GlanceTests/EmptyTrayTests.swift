//
//  EmptyTrayTests.swift
//  GlanceTests
//
//  Created by Gaty on 03/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// The empty tray's words: their lines about as long as each other, and the group in the middle of
/// the notch, never up beside the camera.
@Suite("The empty tray")
struct EmptyTrayTests {
    private func lines(_ text: String, width: CGFloat) -> Int {
        let font = NSFont.systemFont(ofSize: NotchType.size)
        let height = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        ).height
        return Int((height / (font.ascender - font.descender + font.leading)).rounded())
    }

    @Test(
        "A line that wraps takes as many lines as at the widest, as narrow as that allows",
        arguments: [
            ("Copies and screenshots show up too.", EmptyTray.lineLimit),
            ("To keep what you copy, allow Glance in Privacy & Security, under Paste from Other Apps.", EmptyTray.messageLimit),
        ])
    func balanced(text: String, limit: CGFloat) {
        let width = EmptyTray.lineWidth(text, limit: limit)
        let widest = lines(text, width: limit)
        #expect(widest > 1)
        #expect(width < limit)
        #expect(lines(text, width: width) == widest)
        // Any narrower, and it would take another line.
        #expect(lines(text, width: width - 3) > widest)
    }

    @Test("A line that fits stays on one line, as wide as it is")
    func oneLine() {
        let text = "Screenshots show up too."
        let width = EmptyTray.lineWidth(text)
        let own = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NotchType.size)]).width
        #expect(lines(text, width: width) == 1)
        #expect(width >= own)
        // Found to within half a point, with a point to spare.
        #expect(width <= own + 3)
    }

    @Test("In the middle of the notch, unless that would put it beside the camera")
    func middle() {
        #expect(MiddleBelow.top(of: 53, in: 148, below: 36) == 47.5)
        #expect(MiddleBelow.top(of: 90, in: 148, below: 36) == 36)
    }
}
