//
//  LevelKeyMapTests.swift
//  GlanceTests
//
//  Created by Gaty on 01/01/2027.
//

import Carbon.HIToolbox
import Foundation
import Testing
import os

@testable import Glance

/// The sound's and the brightness's keys sent to Glance as others, without `Accessibility`. No test touches this Mac's
/// own keyboards: each makes its own.
@MainActor
struct LevelKeyMapTests {
    private static let all: Set<LevelKey.Name> = [.soundUp, .soundDown, .mute, .brighter, .dimmer]
    /// Caps Lock sent as F18, as some have it for shortcuts of their own.
    private static let hyper = KeyPair(from: 0x7_0000_0039, to: 0x7_0000_006D)

    /// A Mac with one keyboard, and what was asked of it in turn.
    private final class Made: @unchecked Sendable {
        let keyboard = OSAllocatedUnfairLock(initialState: [KeyPair]())
        let said = OSAllocatedUnfairLock(initialState: [String]())
        let answers = OSAllocatedUnfairLock(initialState: LevelKeyMapTests.all)
        @MainActor var wants = true
        @MainActor var guarded = true
        @MainActor var heard: Set<LevelKey.Name> = []

        func say(_ word: String) { said.withLock { $0.append(word) } }

        @MainActor var mac: LevelKeyMap.Mac {
            LevelKeyMap.Mac(
                wants: { self.wants }, answers: { self.answers.withLock { $0 } },
                keyboards: {
                    [
                        LevelKeyMap.Keyboard {
                            self.keyboard.withLock { $0 }
                        } send: { pairs in
                            self.keyboard.withLock { $0 = pairs }
                            self.say("sent \(pairs.count)")
                            return true
                        }
                    ]
                },
                guarded: {
                    self.say("guarded")
                    return self.guarded
                },
                hear: { keys in
                    if keys != self.heard { self.say("heard \(keys.count)") }
                    self.heard = keys
                })
        }
    }

    @Test func everyKeyIsSentAsOneMacOSDoesNothingWith() {
        #expect(KeyPair.own.count == 12)
        // As hidutil writes them: the consumer page's volume up, and F17.
        #expect(KeyPair.own.contains(KeyPair(from: 0xC000000E9, to: 0x70000006C)))
        // Apple's top row's brightness.
        #expect(KeyPair.own.contains(KeyPair(from: 0xFF00000004, to: 0x70000006F)))
        let codes = Self.all.compactMap { KeyPair.sentAs[$0]?.code }
        #expect(Set(codes) == [kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20])
        // None is a letter, a digit, a sign or on the keypad, which macOS 27.4 lets no app have sent as another.
        for pair in KeyPair.own where pair.from >> 32 == 7 { #expect((0x7F...0x81).contains(pair.from & 0xFFFF)) }
    }

    @Test func whatIsSentOtherwiseAlreadyStays() {
        let taken = KeyPair.pairs([Self.hyper], with: Self.all)
        #expect(taken.first == Self.hyper)
        #expect(KeyPair.taken(in: taken) == Self.all.subtracting([.mute]), "F18 is another key already")
        // Another app has the volume's keys.
        let other = KeyPair(from: 0xC000000E9, to: 0x70000006D)
        #expect(KeyPair.taken(in: KeyPair.pairs([other], with: Self.all)) == [.soundDown, .brighter, .dimmer])
        #expect(KeyPair.pairs(KeyPair.pairs([Self.hyper], with: Self.all), with: []) == [Self.hyper], "given back, and nothing else")
        #expect(KeyPair.pairs(KeyPair.own, with: [.mute]) == KeyPair.pairs(of: .mute), "and those not wanted any more")
    }

    @Test func theyAreHeardBeforeTheyAreSentAndUntilTheyAreGivenBack() async {
        let made = Made(), map = LevelKeyMap(made.mac, started: true)
        map.update()
        #expect(await eventually { map.taken == Self.all })
        #expect(made.said.withLock { $0 } == ["guarded", "heard 5", "sent 12"])
        made.said.withLock { $0 = [] }
        made.wants = false
        map.update()
        #expect(await eventually { map.taken.isEmpty })
        #expect(made.said.withLock { $0 } == ["sent 0", "heard 0"])
        #expect(made.keyboard.withLock { $0 }.isEmpty)
    }

    /// Glance was killed and opened again, or the keys are to be macOS's from the start.
    @Test func thoseLeftBehindAreGivenBack() async {
        let made = Made(), map = LevelKeyMap(made.mac, started: true)
        made.keyboard.withLock { $0 = [Self.hyper] + KeyPair.own }
        made.wants = false
        map.update()
        #expect(await eventually { made.keyboard.withLock { $0 } == [Self.hyper] })
    }

    @Test func noneIsTakenWithNoOneToGiveThemBack() async {
        let made = Made(), map = LevelKeyMap(made.mac, started: true)
        made.guarded = false
        map.update()
        #expect(await eventually { made.said.withLock { $0 } == ["guarded"] })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(made.keyboard.withLock { $0 }.isEmpty)
        #expect(map.taken.isEmpty)
        #expect(made.heard.isEmpty)
    }

    /// An output that takes no level, or a call that rings, and they're macOS's.
    @Test func onlyThoseItCanAnswerAreTaken() async {
        let made = Made(), map = LevelKeyMap(made.mac, started: true)
        map.update()
        #expect(await eventually { map.taken == Self.all })
        made.answers.withLock { $0 = [.brighter, .dimmer] }
        map.update()
        #expect(await eventually { map.taken == [.brighter, .dimmer] })
        #expect(made.heard == [.brighter, .dimmer])
        #expect(made.keyboard.withLock { $0 } == KeyPair.pairs(of: .brighter) + KeyPair.pairs(of: .dimmer))
    }

    @Test func quittingGivesThemBackAtOnce() async {
        let made = Made(), map = LevelKeyMap(made.mac, started: true)
        map.update()
        #expect(await eventually { map.taken == Self.all })
        map.giveBack()
        #expect(made.keyboard.withLock { $0 }.isEmpty)
        #expect(map.taken.isEmpty)
    }

    /// A test isn't Glance, and never has this Mac's own keyboards send anything.
    @Test func aTestTakesNone() async {
        LevelKeyMap.shared.start()
        LevelKeyMap.shared.update()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(LevelKeyMap.shared.taken.isEmpty)
    }

    @Test func aKeyboardSaysWhatItSends() {
        let said: [[String: NSNumber]] = [["HIDKeyboardModifierMappingSrc": 30_064_771_129, "HIDKeyboardModifierMappingDst": 30_064_771_181], ["Other": 1]]
        #expect(LevelKeyMap.Keyboard.read(said as CFArray) == [Self.hyper])
        #expect(LevelKeyMap.Keyboard.read(nil).isEmpty)
    }
}
