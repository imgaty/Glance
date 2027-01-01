//
//  MacAlertTests.swift
//  Glance
//
//  Created by Gaty on 31/12/2026.
//

import AppKit
import SwiftUI
import Testing

@testable import Glance

/// What Glance draws of the Mac's banners, where macOS's own views aren't to be had: before macOS 27.3, and if they're gone.
struct GlancesOwn: TestTrait, SuiteTrait, TestScoping {
    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await MacAlerts.$areUsed.withValue(false) { try await function() }
    }
}

extension Trait where Self == GlancesOwn {
    static var glancesOwn: GlancesOwn { GlancesOwn() }
}

/// The Mac's battery, headphones and Focus in the notch, by the views macOS draws its own banners with.
@Suite("What the Mac announces, by macOS's own views", .serialized)
@MainActor
struct MacAlertTests {
    private static let charging = NotchAlert(kind: .charging, content: .battery(title: "Charging", level: BatteryLevel(percent: 64, charging: true)), spoken: "")
    private static let low = BatteryWatch.lowBattery(BatteryWatch.Reading(percent: 10, onPower: false, charging: false))
    private static let pods = DeviceWatch.alert(name: "AirPods Pro", model: .airpodsPro2, battery: 88)
    private static let podsLow = DeviceWatch.lowBattery(name: "AirPods Pro", model: .airpodsPro2, battery: 10)
    private static let caseLow = DeviceWatch.caseLowBattery(name: "AirPods Pro", model: .airpodsPro2Case, battery: 10)
    private static var focus: NotchAlert { FocusChange(name: "Do Not Disturb", symbol: "moon.fill", state: .on, stateText: "On").alert(kind: .focus) }
    private static var all: [NotchAlert] { [charging, low, pods, podsLow, caseLow, focus] }

    /// Not there before macOS 27.3, and gone if macOS changes them: Glance's own show then.
    private var isThere: Bool {
        if #available(macOS 27.3, *) { MacBanners.isThere } else { false }
    }

    @Test("macOS draws all it has a banner for, and Glance the rest")
    func which() {
        guard isThere else { return }
        for alert in Self.all { #expect(MacAlerts.draws(alert), "\(alert.kind)") }
        // It has no words for a Mac plugged in and not charging.
        #expect(!MacAlerts.draws(NotchAlert(kind: .charging, content: .battery(title: "Plugged In", level: BatteryLevel(percent: 80, charging: false)), spoken: "")))
        #expect(!MacAlerts.draws(NotchAlert(kind: .timerDone, content: .timerDone(length: 300, name: "Pasta"), spoken: "")))
        #expect(!MacAlerts.draws(NotchAlert(kind: .level, content: .level, spoken: "")))
        MacAlerts.$areUsed.withValue(false) {
            for alert in Self.all { #expect(!MacAlerts.draws(alert)) }
        }
    }

    @Test("The headphones Glance knows have macOS's own film, and those it has none of stay as Glance shows them")
    func films() {
        guard isThere else { return }
        let without = Set(Headphones.allCases.filter { DeviceFilm.of(product: $0.product, isCase: $0.isChargingCase) == nil })
        #expect(without.isSubset(of: [.beatsFlex, .beatsPill, .beatsSoloBudsCase]), "No film of \(without)")
        for model in without { #expect(!MacAlerts.draws(DeviceWatch.alert(name: "Beats", model: model, battery: 50))) }
        #expect(DeviceFilm.of(product: 1, isCase: false) == nil)
        // The same one each time, or it would start over.
        #expect(DeviceFilm.of(product: 0x2014, isCase: false)?.asset === DeviceFilm.of(product: 0x2014, isCase: false)?.asset)
    }

    @Test("Beside the camera, both ends are as far in as everything else there, and clear of it", arguments: [CGFloat(30), 32, 38])
    func ends(h: CGFloat) throws {
        guard #available(macOS 27.3, *), isThere else { return }
        for alert in Self.all where !alert.tall {
            let mac = try #require(MacAlert(alert)), wing = mac.closedWing(restingHeight: h)
            #expect(MacAlerts.wing(for: alert, restingHeight: h, closedWidth: 185) == wing && wing <= SystemActivityView.maxWing)
            for end in [mac.leading(restingHeight: h), mac.trailing(restingHeight: h)] {
                #expect(end.height * end.scale <= h && end.width > 0, "\(alert.kind)")
                #expect(end.wing <= wing && end.wing > SystemActivityView.side(h) * 0.7, "\(alert.kind)")
            }
        }
        // A name of any length keeps within the widest wing.
        let long = NotchAlert(kind: .charging, content: Self.charging.content, spoken: "")
        #expect((MacAlerts.wing(for: long, restingHeight: h, closedWidth: 59) ?? 0) <= SystemActivityView.maxWing)
    }

    @Test("Opened, it's as wide as macOS makes it, from the top, or as high as it goes under the camera")
    func opened() throws {
        guard #available(macOS 27.3, *), isThere else { return }
        for alert in Self.all where alert.kind != .charging {
            let mac = try #require(MacAlert(alert)), size = mac.opened.size
            #expect(mac.openTop(restingHeight: 32, closedWidth: 185, hasCamera: false) == 0)
            let top = mac.openTop(restingHeight: 32, closedWidth: 185, hasCamera: true)
            #expect(top > 0 && top < 32, "\(alert.kind): \(top)")
            #expect(MacAlerts.openHeight(for: alert, restingHeight: 32, closedWidth: 185, hasCamera: true) == top + size.height)
            let wing = try #require(alert.tall ? MacAlerts.wing(for: alert, restingHeight: 32, closedWidth: 185) : MacAlerts.openWing(for: alert, restingHeight: 32, closedWidth: 185))
            #expect(wing == max((size.width - 185) / 2, alert.tall ? 0 : mac.closedWing(restingHeight: 32)), "\(alert.kind)")
        }
    }

    @Test("Low Power Mode's button is macOS's, and one click turns it on, another off; beside it, the notch opens")
    func button() async throws {
        guard isThere else { return }
        final class Mac {
            var isOn = false
            var asked: [Bool] = []
        }
        let mac = Mac(), real = LowPowerMode.shared
        LowPowerMode.shared = LowPowerMode(
            readMode: { mac.isOn },
            setMode: {
                mac.asked.append($0)
                mac.isOn = $0
                return true
            }, keepAlert: { _ in }, observesChanges: false)
        let notch = try await HiddenNotch.closed()
        defer {
            notch.end(.lowBattery)
            LowPowerMode.shared = real
        }
        Activities.shared.post(Self.low)
        try await settle("It shows, with its button") { notch.model.alert?.kind == .lowBattery && notch.control != nil && !notch.model.activityControlsHidden }
        try await Task.sleep(for: .milliseconds(200))
        for isOn in [true, false] {
            let button = try #require(notch.control), middle = CGPoint(x: button.midX, y: button.midY)
            notch.hover(at: middle)
            notch.send(.leftMouseDown, at: middle)
            try await Task.sleep(for: .milliseconds(100))
            #expect(mac.isOn != isOn, "Not before it's let go of")
            notch.send(.leftMouseUp, at: middle)
            try await settle { LowPowerMode.shared.isOn == isOn && !LowPowerMode.shared.isChanging }
            // Long enough for a second one to have come of the same click.
            try await Task.sleep(for: .milliseconds(300))
            #expect(mac.asked.last == isOn && mac.asked.count == (isOn ? 1 : 2))
            #expect(notch.model.state != .open && notch.model.alert?.kind == .lowBattery)
        }
        // As it's pressed by the keyboard, VoiceOver and a finger.
        #expect(notch.model.alertButtons[.lowPower] != nil)
        let button = try #require(notch.control), words = CGPoint(x: button.minX - 100, y: button.midY)
        #expect(notch.view.passesThrough?(notch.view.convert(words, from: nil)) == false)
    }
}
