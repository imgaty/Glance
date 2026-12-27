//
//  Pills.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import Combine
import Contacts
import SwiftUI
import UIKit
import os

@MainActor extension Pills {
    static func make(_ kind: String) throws -> any Pill {
        switch kind {
        case "call": try CallPill()
        case "voiceMemo": try VoiceMemoPill()
        default: throw Missing(name: kind)
        }
    }
}

/// FaceTime's, which the phone's calls have too, told of one of the calls Apple makes up for its own tests. From that its
/// own code chooses every word, sign and button.
@MainActor private final class CallPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?, card: AnyView?, menu: AnyView?
    private let mac: [String: Any.Type], notice: [String: Any.Type], core: [String: Any.Type], tests: [String: Any.Type]
    /// What the waveform on its card follows.
    private let voices: NSObject
    /// Apple's own word on what a FaceTime call can do, which its card has the buttons for, and whom it's with: it turns into a
    /// video call only with someone who has an address. Nobody has this one.
    private let provider: NSObject, address: NSObject
    private var order = Order()
    /// Apple's model of the call on the card, and whom that's with.
    private var shown: (model: AnyObject, name: String)?
    /// What "..." opens, for a call with video and for one without, each with what it hangs on.
    private var menus: [Bool: (menu: AnyView, holds: [AnyObject])] = [:]

    init() throws {
        // The app that shows it, which says how big things are.
        Home.be("/System/Library/CoreServices/MacInCallService.app")
        for library in ["FaceTimeMac", "CommunicationsUICore"] where dlopen("/System/iOSSupport/System/Library/PrivateFrameworks/\(library).framework/\(library)", RTLD_NOW) == nil {
            throw Missing(name: library)
        }
        (mac, notice) = (GlancePills.types(in: "/FaceTimeMac"), GlancePills.types(in: "/FaceTimeNotificationUI"))
        (core, tests) = (GlancePills.types(in: "/FaceTimeNotificationCore"), GlancePills.types(in: "/CommunicationsUICore"))
        // Apple's code has a call that's really going on listened to for it, and no waveform without one. This listens to
        // nobody, and is told what's heard as it would be, as often.
        let voices = try object(notice.find("AudioPowerSpectrumViewModel"), ["logger": Logger(), "participantsToken": Optional((local: 0, remote: 1)) as Any])
        guard let voices = voices as? NSObject, voices.responds(to: #selector(Listener.frequencyController(_:spectrumChanged:forParticipantWithStreamToken:))) else {
            throw Missing(name: "AudioPowerSpectrumViewModel")
        }
        self.voices = voices
        let providers = (NSClassFromString("TUCallProviderManager") as? NSObject.Type)?.perform(NSSelectorFromString("defaultProviders"))?.takeUnretainedValue() as? [NSObject]
        guard let provider = providers?.first(where: { $0.value(forKey: "isFaceTimeProvider") as? Bool == true }) else { throw Missing(name: "TUCallProviderManager") }
        (self.provider, address) = (provider, try object(named: "TUHandle", "initWithDestinationID:", "mailto:caller@example.com"))
        Timer.scheduledTimer(withTimeInterval: 1 / 15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.speak() } }
    }

    /// They speak, you speak, both, neither.
    private func speak() {
        guard order.shows == true else { return }
        let turn = Int(order.gone / 2.5) % 4, heard = Speech.pitches(at: order.gone), nothing = heard.map { _ in 0 as NSNumber }
        for (voice, speaks) in [turn == 1 || turn == 2, turn == 0 || turn == 2].enumerated() {
            unsafeBitCast(voices, to: Listener.self).frequencyController(nil, spectrumChanged: speaks ? heard : nothing, forParticipantWithStreamToken: voice)
        }
    }

    func take(_ order: Order) throws {
        self.order = order
        let caller = CNMutableContact(), name = PersonNameComponentsFormatter().personNameComponents(from: order.title)
        (caller.givenName, caller.familyName) = (name?.givenName ?? order.title, name?.familyName ?? "")
        let center = try made("FTNMockCallCenter", in: core, "$s24FaceTimeNotificationCore17FTNMockCallCenterCACycfC")
        let presenter = try made("PreviewCallConfirmationPresenter", in: notice, "$s22FaceTimeNotificationUI32PreviewCallConfirmationPresenterCACycfC")
        let call = try call(from: caller, order)
        // Should a macOS have it another way, the card is as good without it.
        let hasVideo = order.isVideo == true
        if menus[hasVideo] == nil { menus[hasVideo] = try? menu(of: model(of: call, center, presenter), hasVideo: hasVideo) }
        menu = menus[hasVideo]?.menu
        // The same call goes on: its model is told how it is now, as FaceTime does, and Apple's code changes the card.
        if let shown, shown.name == order.title { return try tell(shown.model, of: call) }
        let model = try model(of: call, center, presenter)
        shown = (model, order.title)
        let kind = try mac.find("ActivityManager"), models = try field("_viewModels", of: kind).type
        let manager = try object(
            kind,
            [
                "_state": pick(mac.find("ActivityManager.State"), "active"), "callCenter": center, "callConfirmationPresenter": presenter,
                "_viewModels": one(models, UUID(), pick(notice.find("NotificationType"), "call", holding: model)),
            ])
        // As high as there's room for.
        let room = try Pills.room("compactLeading")
        start = try view(mac.find("ActivityCompactLeadingView"), ["manager": manager, "avatarSize": room.most.height - room.margins.top - room.margins.bottom])
        end = try view(mac.find("ActivityCompactTrailingView"), ["manager": manager])
        card = try placed(mac.find("ActivityExpandedView"), ["manager": manager])
    }

    private func tell(_ model: AnyObject, of call: AnyObject) throws {
        let set = try function("$s22FaceTimeNotificationUI04CallC9ViewModelC03setE0yy0abC4Core7FTNCall_pFTj")
        _ = swift_call(set, unsafeBitCast(model, to: UnsafeRawPointer.self), nil, unsafeBitCast(call, to: UnsafeRawPointer.self), try table(call, "7FTNCall"), nil, nil)
    }

    /// One of its views, told which of three places it's in.
    private func placed(_ type: Any.Type, _ given: [String: Any]) throws -> AnyView {
        let place = try filled(notice.find("ContextValue"), ["context": pick(notice.find("ContextValue.Context"), "menuBar")]), there = kept(place)
        let set = try function("$s7SwiftUI17EnvironmentValuesV020FaceTimeNotificationB0E12contextValueAD07ContextI0Vvs")
        return AnyView(
            try view(type, given.merging(["_contextValue": surroundings(place)]) { $1 })
                .transformEnvironment(\.self) { around in withUnsafeMutablePointer(to: &around) { swift_set(set, there, $0) } })
    }

    /// What "..." opens. Apple's code makes it as that's pressed, and here a second press closes it at once: in this program
    /// there's no window for it to open from.
    private func menu(of model: AnyObject, hasVideo: Bool) throws -> (AnyView, [AnyObject]) {
        let call = unsafeBitCast(model, to: UnsafeRawPointer.self), pressed = kept(try pick(notice.find("CallAction"), "toggleMoreMenu"))
        let press = try function("$s22FaceTimeNotificationUI04CallC9ViewModelC7perform6actionyAA0E6ActionO_tFTj")
        let open = try function("$s22FaceTimeNotificationUI04CallC9ViewModelC08moreMenufG020CommunicationsUICore06FTMenufG0CSgvgTj")
        _ = swift_call(press, call, nil, pressed, nil, nil, nil)
        let opened = swift_call(open, call, nil, nil, nil, nil, nil)
        _ = swift_call(press, call, nil, pressed, nil, nil, nil)
        guard let opened else { throw Missing(name: "moreMenuViewModel") }
        let menu = Unmanaged<AnyObject>.fromOpaque(opened).takeRetainedValue()
        // What's in it hangs on macOS's record of the call. It finds none of one that's made up, so it's handed one.
        let record = try object(named: "TUProxyCall", "initWithUniqueProxyIdentifier:", "tour")
        for (name, value) in [
            ("CallStatus", 1), ("Provider", provider), ("Handle", address), ("RemoteParticipantHandles", NSSet(object: address)), ("HostedOnCurrentDevice", true),
            ("IsVideo", hasVideo),
        ] as [(String, Any)] {
            guard record.responds(to: NSSelectorFromString("set\(name):")) else { throw Missing(name: "TUProxyCall.\(name)") }
            record.setValue(value, forKey: name)
        }
        let asks = try get(menu, "provider.call") as AnyObject, place = try field("call", of: type(of: asks))
        guard "\(place.type)" == "Optional<TUCall>", let changed = try get(menu, "provider.availableAssetsSubject") as? PassthroughSubject<Void, Never> else {
            throw Missing(name: "FTMenuItemStateProvider")
        }
        (Unmanaged.passUnretained(asks).toOpaque() + place.at).assumingMemoryBound(to: Weakly.self).pointee.object = record
        changed.send()
        // Another view with each of them, or it goes on with the one it has.
        return (AnyView(try placed(notice.find("MoreMenuNavigationView"), ["viewModel": menu]).id(ObjectIdentifier(menu))), [model, record])
    }

    /// As Swift keeps an object that it doesn't hold on to.
    private struct Weakly { weak var object: NSObject? }

    private func call(from caller: CNContact, _ order: Order) throws -> AnyObject {
        let kind = try core.find("FTNMockCall"), hasVideo = order.isVideo == true
        guard let status = (try field("_status", of: kind).type as? any Publishes.Type)?.value else { throw Missing(name: "FTNMockCall._status") }
        // Voices only, or video too. With neither it's SharePlay with nobody calling, which has a sign of its own.
        let media = number(try field("avMode", of: kind).type, hasVideo ? 2 : 1)
        return try object(
            kind,
            [
                // A menu is kept for each call, and with video another one is right.
                "_uniqueProxyIdentifier": hasVideo ? "tour with video" : "tour", "_status": number(status, 1), "_contacts": [caller],
                "_suggestedDisplayName": Optional(order.title) as Any,
                "_provider": provider, "_handle": Optional(address) as Any, "_dateConnected": Optional(Date.now.addingTimeInterval(-order.gone)) as Any,
                "isHostedOnCurrentDevice": true, "avMode": media, "_isUplinkMuted": order.isMuted == true, "_isVideo": hasVideo, "_isSendingVideo": hasVideo,
            ])
    }

    private func model(of call: AnyObject, _ center: AnyObject, _ presenter: AnyObject) throws -> AnyObject {
        let type = try notice.find("CallNotificationViewModel")
        let reminder = try made("EventKitCallsReminder", in: core, "$s24FaceTimeNotificationCore21EventKitCallsReminderCACycfC")
        let facade = try made("MockCallCenterFacade", in: tests, "$s20CommunicationsUICore20MockCallCenterFacadeCACycfC")
        let features = try made("Features", in: tests, "$s20CommunicationsUICore8FeaturesC6sharedACvgZ")
        let isLocked = room(for: IsLocked.self)
        put(IsLocked { false }, at: isLocked)
        let make = try function(
            "$s22FaceTimeNotificationUI04CallC9ViewModelC4call0H6Center13callsReminder0H21ConfirmationPresenter0hI6Facade17isScreenLockedNow8featuresAC0abC4Core7FTNCall_p_AK0uI0_pAK05CallsK0_pAK0elM0_p20CommunicationsUICore0eiN0CSbycAP8FeaturesCtcfC"
        )
        let made = try new_call_model(
            make, unsafeBitCast(type, to: UnsafeRawPointer.self), Unmanaged.passRetained(call).toOpaque(), table(call, "7FTNCall"), boxed(center, "13FTNCallCenter"),
            boxed(reminder, "13CallsReminder"),
            boxed(presenter, "25CallConfirmationPresenter"), Unmanaged.passRetained(facade).toOpaque(), isLocked.assumingMemoryBound(to: UnsafeRawPointer?.self),
            Unmanaged.passRetained(features).toOpaque())
        guard let made else { throw Missing(name: "\(type)") }
        let waveform = try field("_waveformViewModel", of: type)
        put(Optional(voices as AnyObject) as Any, as: waveform.type, at: made + waveform.at)
        return Unmanaged<AnyObject>.fromOpaque(made).takeRetainedValue()
    }

    private struct IsLocked { let now: () -> Bool }

    /// By its own function for that.
    private func made(_ name: String, in types: [String: Any.Type], _ function: String) throws -> AnyObject {
        guard let made = swift_given(try self.function(function), unsafeBitCast(try types.find(name), to: UnsafeRawPointer.self)) else { throw Missing(name: name) }
        return Unmanaged<AnyObject>.fromOpaque(made).takeRetainedValue()
    }

    private func function(_ name: String) throws -> UnsafeRawPointer {
        guard let function = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { throw Missing(name: name) }
        return UnsafeRawPointer(function)
    }

    /// How an object does what one of FaceTime's protocols asks.
    private func table(_ object: AnyObject, _ name: String) throws -> UnsafeRawPointer {
        let conforms = unsafeBitCast(try function("swift_conformsToProtocol"), to: (@convention(c) (UnsafeRawPointer, UnsafeRawPointer) -> UnsafeRawPointer?).self)
        guard let table = conforms(unsafeBitCast(Swift.type(of: object) as Any.Type, to: UnsafeRawPointer.self), try function("$s24FaceTimeNotificationCore\(name)Mp")) else {
            throw Missing(name: name)
        }
        return table
    }

    /// The object as Swift hands over what may be of any type that does as the protocol asks.
    private func boxed(_ object: AnyObject, _ name: String) throws -> UnsafeRawPointer {
        let box = UnsafeMutableRawPointer.allocate(byteCount: 40, alignment: 16)
        box.initializeMemory(as: UInt8.self, repeating: 0, count: 40)
        box.storeBytes(of: Unmanaged.passRetained(object).toOpaque(), as: UnsafeMutableRawPointer.self)
        box.storeBytes(of: unsafeBitCast(Swift.type(of: object) as Any.Type, to: UnsafeRawPointer.self), toByteOffset: 24, as: UnsafeRawPointer.self)
        box.storeBytes(of: try table(object, name), toByteOffset: 32, as: UnsafeRawPointer.self)
        return UnsafeRawPointer(box)
    }
}

/// Who's told how loud each pitch of a voice is, as the call's sound comes in.
@objc private protocol Listener {
    @objc(frequencyController:spectrumChanged:forParticipantWithStreamToken:)
    func frequencyController(_ controller: AnyObject?, spectrumChanged loudness: [NSNumber], forParticipantWithStreamToken voice: Int)
}

/// Someone made up, speaking.
private enum Speech {
    /// How loud, an eighth of a second each.
    private static let heard: [Float] = [0.2, 0.35, 0.7, 0.5, 0.9, 0.6, 0.3, 0.15, 0.4, 0.8, 1, 0.65, 0.45, 0.25, 0.55, 0.85, 0.5, 0.3, 0.2, 0.12]
    /// How loud each pitch of a voice is beside the others, from the lowest: what Apple's own meter for calls gives for a
    /// spoken sentence, on average. Nothing to 1 is the 50 decibels a call's waveform shows.
    private static let pitches: [Float] = [
        0.39, 0.41, 0.44, 0.42, 0.39, 0.4, 0.5, 0.64, 0.9, 0.94, 0.65, 0.83, 0.83, 0.82, 0.74, 0.67, 0.61, 0.5, 0.48, 0.47, 0.46, 0.43, 0.39, 0.2, 0.14, 0.2, 0.06, 0, 0, 0,
    ]

    static func loudness(at time: Double) -> Float { heard[Int(max(time, 0) * 8) % heard.count] }

    /// What that meter would give, a little of it each word's own.
    static func pitches(at time: Double) -> [NSNumber] {
        // On average it's half as loud as at its loudest.
        let louder = 20 * log10(loudness(at: time) / 0.5) / 50
        return pitches.enumerated().map { NSNumber(value: $1 == 0 ? 0 : min(max($1 + louder + 0.15 * Float(sin(time * 7 + Double($0 * $0))), 0), 1)) }
    }
}

/// A dictionary of that type with just this in it.
private func one(_ type: Any.Type, _ key: Any, _ value: Any) throws -> Any {
    func one<T: ExpressibleByDictionaryLiteral>(_: T.Type) -> Any? {
        guard let key = key as? T.Key, let value = value as? T.Value else { return nil }
        return T(dictionaryLiteral: (key, value))
    }
    guard let type = type as? any ExpressibleByDictionaryLiteral.Type, let one = one(type) else { throw Missing(name: "\(type)") }
    return one
}

/// Voice Memos' own hears the microphone. Here someone made up speaks.
@MainActor private final class VoiceMemoPill: Pill {
    let start: AnyView, end: AnyView?, card: AnyView?
    private let recorder = Recorder(), clock: NSObject

    init() throws {
        let types = try Pills.app("VoiceMemos", in: "/System/Applications"), provider = try object(named: "RCActivityWaveformDataProvider")
        if let role = objc_getProtocol("RCTimeController") { class_addProtocol(Recorder.self, role) }
        provider.setValue(recorder, forKey: "processor")
        // It lets the time through as often as Voice Memos has it.
        let follower = try object(
            types.find("TimeObserverAdapter"), ["timeController": recorder, "timeIntervalGate": filled(types.find("TimeIntervalGate"), ["minimumInterval": 1.0 / 30])])
        guard let clock = follower as? NSObject, clock.responds(to: #selector(Follower.timeController(_:didChangeCurrentTime:didChangeDuration:))) else { throw Missing(name: "TimeObserverAdapter") }
        self.clock = clock
        let heard: [String: Any] = [
            "upstreamProcessor": Asked { [recorder] in recorder }, "cachedProcessor": Optional(recorder as AnyObject) as Any, "cachedProvider": Optional(provider as AnyObject) as Any,
        ]
        let scene = try filled(
            types.find("RCElementRegistryScene"),
            [
                "timeObserver": optional(follower), "waveformDataProvider": optional(object(types.find("WaveformDataProviderAdapter"), heard)),
                "platterTimeViewDelegate": object(types.find("PlatterTimeViewDelegateAdapter")), "styleProvider": object(named: "RCRecorderStyleProvider"),
            ])
        let
            activity = try GlancePills.activity(
                of: filled(types.find("RecordingActivityAttributes"), [:]), filled(types.find("RecordingActivityAttributes.ContentState"), ["isRecording": true])), all = try Provider(of: scene)
        (start, end) = try all.pill(activity)
        card = try all.card(activity)
        Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.recorder.order.shows == true { self?.tell() } }
        }
    }

    func take(_ order: Order) {
        recorder.order = order
        tell()
    }

    /// As its recorder does.
    private func tell() {
        let gone = recorder.order.gone
        unsafeBitCast(clock, to: Follower.self).timeController(recorder, didChangeCurrentTime: gone, didChangeDuration: gone)
    }
}

/// Who follows a recorder's time, as that tells it.
@objc private protocol Follower {
    @objc(timeController:didChangeCurrentTime:didChangeDuration:)
    func timeController(_ recorder: AnyObject, didChangeCurrentTime time: Double, didChangeDuration length: Double)
}

/// A function that's kept in a field: put there by itself, it would be one of any type, which takes another way in.
private struct Asked { let what: () -> AnyObject? }

/// What records, as Voice Memos' own does: how far it is, and how loud it was, as what listens for it asks. It makes it six
/// times as much, less if it's mostly loud.
private final class Recorder: NSObject {
    var order = Order()

    @objc var punchInTime: Double { 0 }
    @objc var recordingStartTime: Double { 0 }
    @objc var runningAverage: Float { 0 }
    @objc var currentTime: Double { order.gone }
    @objc var currentDuration: Double { order.gone }
    @objc var currentRate: Float { 1 }
    /// It records.
    @objc var timeControllerState: Int { 2 }
    @objc func addTimeObserver(_ observer: AnyObject) {}
    @objc func removeTimeObserver(_ observer: AnyObject) {}

    @objc(getAmplitudes:count:startTime:endTime:)
    func amplitudes(_ into: UnsafeMutablePointer<Float>, count: Int32, start: Double, end: Double) -> Bool {
        let gone = order.gone, middle = (start + end) / 2
        into[0] = start < gone && middle >= 0 ? Speech.loudness(at: middle) / 6 : 0
        return end <= gone
    }
}
