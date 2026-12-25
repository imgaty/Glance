//
//  Pills.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import Contacts
import SwiftUI
import UIKit

@MainActor extension Pills {
    /// Shows everything `ahead` seconds before it's due.
    static func make(_ kind: String, ahead: Double) throws -> any Pill {
        switch kind {
        case "call": try CallPill()
        case "voiceMemo": try VoiceMemoPill(ahead)
        default: throw Missing(name: kind)
        }
    }
}

/// FaceTime's, which the phone's calls have too, as it is while one rings.
@MainActor private final class CallPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?
    private let types: [String: Any.Type]

    init() throws {
        // The app that shows it, which says how big things are.
        Home.be("/System/Library/CoreServices/MacInCallService.app")
        let library = "FaceTimeNotificationUI"
        guard dlopen("/System/iOSSupport/System/Library/PrivateFrameworks/\(library).framework/\(library)", RTLD_NOW) != nil else { throw Missing(name: library) }
        types = GlancePills.types(in: "/\(library)")
        end = try view(types.find("CompactActivityTrailingView"), ["content": pick(types.find("CompactTrailingContent"), "incoming", ["video": false])])
    }

    func take(_ order: Order) throws {
        let caller = CNMutableContact(), name = PersonNameComponentsFormatter().personNameComponents(from: order.title)
        (caller.givenName, caller.familyName) = (name?.givenName ?? order.title, name?.familyName ?? "")
        // As round as the pill's end, 3 points in from it.
        start = try view(
            types.find("CompactActivityLeadingView"),
            ["content": pick(types.find("CompactLeadingContent"), "avatar", ["contacts": [caller as CNContact]]), "avatarSize": CGFloat(18)])
    }
}

/// Voice Memos' own hears the microphone. Here someone made up speaks.
@MainActor private final class VoiceMemoPill: Pill {
    let start: AnyView, end: AnyView?
    private let voice: Voice, ahead: Double
    private var order = Order()

    init(_ ahead: Double) throws {
        let voice = Voice()
        (self.voice, self.ahead) = (voice, ahead)
        let types = try Pills.app("VoiceMemos", in: "/System/Applications"), provider = try object(named: "RCActivityWaveformDataProvider")
        let bars = try types.find("CompactLeadingView"), clock = try types.find("CompactTrailingView")
        provider.setValue(voice, forKey: "processor")
        // With the margins it gives them in the menu bar.
        start = AnyView(Side(voice: voice) { try? view(bars, ["dataProvider": provider, "time": Optional($0) as Any]) }.padding(.horizontal, 4))
        end = AnyView(Side(voice: voice) { try? view(clock, ["time": Optional($0) as Any]) }.padding(.horizontal, 4))
        Timer.scheduledTimer(withTimeInterval: 1 / Reel.rate, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tell() } }
    }

    func take(_ order: Order) {
        self.order = order
        tell()
    }

    private func tell() { voice.gone = order.gone(ahead) }

    private struct Side: View {
        @ObservedObject var voice: Voice
        let shown: (Double) -> AnyView?

        var body: some View { shown(voice.gone) }
    }
}

/// How loud it was, as Voice Memos asks what listens for it. It makes it six times as much, less if it's mostly loud.
private final class Voice: NSObject, ObservableObject {
    @Published var gone = 0.0
    /// Someone speaking, an eighth of a second each, as Glance has them too (`TourLiveViews`).
    private static let heard: [Float] = [0.2, 0.35, 0.7, 0.5, 0.9, 0.6, 0.3, 0.15, 0.4, 0.8, 1, 0.65, 0.45, 0.25, 0.55, 0.85, 0.5, 0.3, 0.2, 0.12]

    @objc var punchInTime: Double { 0 }
    @objc var recordingStartTime: Double { 0 }
    @objc var runningAverage: Float { 0 }

    @objc(getAmplitudes:count:startTime:endTime:)
    func amplitudes(_ into: UnsafeMutablePointer<Float>, count: Int32, start: Double, end: Double) -> Bool {
        let part = Int(((start + end) / 2 * 8).rounded(.down))
        into[0] = start < gone && part >= 0 ? Self.heard[part % Self.heard.count] / 6 : 0
        return end <= gone
    }
}
