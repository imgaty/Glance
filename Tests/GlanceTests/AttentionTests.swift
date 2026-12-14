//
//  AttentionTests.swift
//  Glance
//
//  Created by Gaty on 14/12/2026.
//

import Foundation
import Testing
@testable import Glance

/// What needs the user opens the notch by itself, and a swipe up ends what's over but only puts away
/// what's still going on (the user, 2026-12-14).
@MainActor
@Suite("Needing the user")
struct AttentionTests {
    private func model() -> NotchModel {
        NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true)
    }

    @Test("No song found, the microphone off or recognition not working opens the notch; listening or a song found doesn't")
    func recognitionAsks() {
        let asking: [MusicRecognitionActivity.State] = [.noMatch, .denied, .restricted, .failure(.connection), .failure(.recognition)]
        for state in asking { #expect(NotchController.asksAttention(state), "\(state)") }
        let quiet: [MusicRecognitionActivity.State] = [.idle, .requestingPermission, .recognizing, .match(.init(title: nil, artist: nil)), .cancelled]
        for state in quiet { #expect(!NotchController.asksAttention(state), "\(state)") }
    }

    @Test("A swipe up ends a result: no song found, a shortcut that couldn't finish, a recording saved or not")
    func overEnds() {
        let model = model()
        model.recognition = .recognizing
        #expect(!NotchController.isOver(.recognition, in: model))
        model.recognition = .noMatch
        #expect(NotchController.isOver(.recognition, in: model))
        model.recognition = .match(.init(title: nil, artist: nil))
        #expect(NotchController.isOver(.recognition, in: model))
        model.shortcut = ShortcutShown(run: .fixture(state: .running))
        #expect(!NotchController.isOver(.shortcut, in: model))
        model.shortcut = ShortcutShown(run: .fixture(state: .failed))
        #expect(NotchController.isOver(.shortcut, in: model))
        model.screenRecording = .recording(since: .now)
        #expect(!NotchController.isOver(.screenRecording, in: model))
        model.screenRecording = .saving(length: 11)
        #expect(!NotchController.isOver(.screenRecording, in: model))
        model.screenRecording = .notSaved(length: 11)
        #expect(NotchController.isOver(.screenRecording, in: model))
    }

    @Test("A swipe up only puts away what's still going on: a call, AirDrop, a timer, an alarm, music")
    func goingOnStays() {
        let model = model()
        for activity: NotchModel.Activity in [.call, .airdrop, .timer, .stopwatch, .alarm, .music, .voiceMemo, .screenSharing] {
            #expect(!NotchController.isOver(activity, in: model), "\(activity)")
        }
    }

    @Test("AirPods or their case running low show as long as the Mac's low battery, and stay extended as the pointer leaves")
    func deviceLowStays() {
        let low = DeviceWatch.lowBattery(name: "AirPods Pro", model: .airpodsPro2, battery: 10)
        let lowCase = DeviceWatch.caseLowBattery(name: "AirPods Pro", model: .airpodsPro2Case, battery: 20)
        #expect(low.seconds == BatteryWatch.lowShows && lowCase.seconds == BatteryWatch.lowShows)
        let model = model()
        model.activityReducesMotion = true
        model.alert = low
        model.alertExtended = true
        model.peek()
        model.settle()
        #expect(model.alertExtended && model.state == .closed)
        // A device only connecting, extended under the pointer, goes back as it leaves.
        model.alert = DeviceWatch.alert(name: "AirPods Pro", model: .airpodsPro2, battery: 80)
        model.peek()
        model.settle()
        #expect(!model.alertExtended)
    }

    @Test("A recording's result swiped up goes at once; a recording still going doesn't")
    func recordingResultEnds() {
        let watch = ScreenRecordingWatch(
            readIndicator: { nil }, isEnabled: { true }, captureIsRunning: { true },
            access: RecordingAccess(isGranted: { true }, request: { false }),
            stopRecording: {}, findSavedFile: {}, fileIsAvailable: { _ in true }, openFile: { _ in true })
        watch.bench(.recording(since: .now))
        watch.dismissResult()
        #expect(watch.recording?.isRecording == true)
        watch.bench(.notSaved(length: 11))
        watch.dismissResult()
        #expect(watch.recording == nil)
    }
}
