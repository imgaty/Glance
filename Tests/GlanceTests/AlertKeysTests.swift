//
//  AlertKeysTests.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import Carbon.HIToolbox
import Testing

@testable import Glance

struct AlertKeysTests {
    private let call: [AlertButton] = [.decline, .accept]

    private func typed(_ key: Int, shift: Bool = false, on button: AlertButton, rightToLeft: Bool = false) -> AlertButton.KeyOutcome {
        AlertButton.typed(key: key, shift: shift, on: button, among: call, rightToLeft: rightToLeft)
    }

    @Test("Tab goes round an announcement's buttons, as the language reads")
    func tab() {
        #expect(typed(kVK_Tab, on: .decline) == .moved(.accept))
        #expect(typed(kVK_Tab, on: .accept) == .moved(.decline))
        #expect(typed(kVK_Tab, shift: true, on: .decline) == .moved(.accept))
        let three: [AlertButton] = [.again, .stop, .snooze]
        #expect(AlertButton.typed(key: kVK_Tab, shift: false, on: .stop, among: three, rightToLeft: false) == .moved(.snooze))
        #expect(AlertButton.typed(key: kVK_Tab, shift: false, on: .stop, among: three, rightToLeft: true) == .moved(.again))
    }

    @Test("The arrows go the way they point, in every language, and stop at the ends")
    func arrows() {
        for rightToLeft in [false, true] {
            #expect(typed(kVK_RightArrow, on: .decline, rightToLeft: rightToLeft) == .moved(.accept))
            #expect(typed(kVK_LeftArrow, on: .accept, rightToLeft: rightToLeft) == .moved(.decline))
            #expect(typed(kVK_RightArrow, on: .accept, rightToLeft: rightToLeft) == .none)
            #expect(typed(kVK_LeftArrow, on: .decline, rightToLeft: rightToLeft) == .none)
        }
    }

    @Test("Space and Return press, Escape leaves, and nothing else answers the call")
    func pressing() {
        #expect(typed(kVK_Space, on: .accept) == .pressed)
        #expect(typed(kVK_Return, on: .decline) == .pressed)
        #expect(typed(kVK_Escape, on: .accept) == .left)
        #expect(typed(kVK_ANSI_A, on: .accept) == .none)
    }

    @Test("A button that's gone can't be pressed")
    func gone() {
        #expect(AlertButton.typed(key: kVK_Return, shift: false, on: .again, among: call, rightToLeft: false) == .none)
        #expect(AlertButton.typed(key: kVK_Escape, shift: false, on: .again, among: [], rightToLeft: false) == .left)
    }

    @Test("The ring goes with what was announced")
    @MainActor func goesWithAlert() {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .side, hasCamera: true)
        model.focusedAlertButton = .accept
        model.alert = nil
        #expect(model.focusedAlertButton == .accept, "Nothing changed, so nothing goes")
        model.alert = NotchAlert(kind: .timerDone, content: .timerDone(length: 60, name: "Timer"), spoken: "Timer done", stays: true)
        #expect(model.focusedAlertButton == nil)
    }
}
