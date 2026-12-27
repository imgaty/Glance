import AppKit
import SwiftUI
import Testing

@testable import Glance

/// The closed notch is drawn in black over what an activity shows, so what comes and goes with it passes
/// under. Once it's there, none of it may be hidden: App Control extended on a display without a camera had
/// the top of its name and icons under that black (the user, 2026-12-27: "this shouldnt happen in any live
/// activity").
@MainActor
@Suite("Nothing an activity shows is hidden by the notch itself", .serialized)
struct HousingTests {
    private struct Shown {
        let name: String
        /// Taller than the closed notch: extended, opened, or tall by itself.
        let tall: Bool
        let put: @MainActor (NotchModel) -> Void
    }

    private func call(_ phase: CallShown.Phase) -> CallShown {
        CallShown(name: "Alex Morgan", over: "Phone", app: CallAudio.phone, phase: phase, canEnd: true)
    }

    private func alert(_ kind: NotchAlert.Kind) -> NotchAlert {
        switch kind {
        case .charging: NotchAlert(kind: kind, content: .battery(title: "Charging", level: BatteryLevel(percent: 64, charging: true)), spoken: "")
        case .lowBattery: BatteryWatch.lowBattery(BatteryWatch.Reading(percent: 20, onPower: false, charging: false))
        case .device: DeviceWatch.alert(name: "AirPods Pro", model: .airpodsPro2, battery: 88)
        case .deviceBattery, .caseBattery: DeviceWatch.lowBattery(name: "AirPods Pro", model: .airpodsPro2, battery: 10)
        case .timerDone: NotchAlert(kind: kind, content: .timerDone(length: 300, name: "Pasta"), spoken: "")
        case .incomingCall: NotchAlert(kind: kind, content: .incomingCall(call(.ringing)), spoken: "")
        case .focus: ActivityBench.focus()
        case .alarm: NotchAlert(kind: kind, content: .alarm(title: ActivityBench.alarmFixture().alarm.title), spoken: "", stays: true)
        case .level: NotchAlert(kind: kind, content: .level, spoken: "")
        case .control: AppControl.example.alert
        }
    }

    private func put(_ activity: NotchModel.Activity, in model: NotchModel) {
        let start = Date.now - 95, h = model.closedSize.height
        switch activity {
        case .call: model.call = call(.connected(since: start))
        case .screenRecording: model.screenRecording = .recording(since: start)
        case .screenSharing: model.screenSharing = ActivityBench.sharingTwoFixture
        case .voiceMemo: model.voiceMemo = .paused(length: 20)
        case .music: model.activity = true
        case .airdrop: model.airdrop = ActivityTurns.airDrop
        case .timer:
            let timer = NotchTimer.State.running(until: start + 395, total: 400)
            model.timerWing = SystemActivityView.wing(for: .timer(timer), restingHeight: h)
            model.timer = timer
        case .stopwatch:
            let stopwatch = Stopwatch.running(since: start)
            model.timerWing = SystemActivityView.wing(for: .stopwatch(stopwatch), restingHeight: h)
            model.stopwatch = stopwatch
        case .recognition:
            model.recognitionIdentity = UUID()
            model.recognition = .recognizing
        case .alarm: model.alarm = ActivityBench.alarmFixture()
        case .shortcut: model.shortcut = ActivityTurns.shortcut
        case .control: model.control = AppControl.example
        }
    }

    /// Everything that's announced, closed and, if it can be, extended; everything that goes on, closed and
    /// opened, the music as the player.
    private var everything: [Shown] {
        var all: [Shown] = []
        for kind in NotchAlert.Kind.allCases {
            let alert = alert(kind)
            @MainActor func show(_ model: NotchModel) {
                if kind == .alarm { model.alarm = ActivityBench.alarmFixture() }
                model.alertWing = SystemActivityView.wing(for: alert, restingHeight: model.closedSize.height, closedWidth: model.closedSize.width)
                model.alert = alert
            }
            all.append(Shown(name: "\(kind)", tall: alert.tall, put: show))
            guard NotchController.extendedWing(for: alert, closed: CGSize(width: 184, height: 30)) != nil else { continue }
            all.append(
                Shown(name: "\(kind), extended", tall: true) { model in
                    show(model)
                    model.alertExtendedWing = NotchController.extendedWing(for: alert, closed: model.closedSize) ?? 0
                    (model.alertExtended, model.state) = (true, .peek)
                })
        }
        for activity in NotchModel.Activity.allCases {
            all.append(Shown(name: "\(activity)", tall: false) { put(activity, in: $0) })
            all.append(
                Shown(name: "\(activity), opened", tall: true) { model in
                    put(activity, in: model)
                    (model.expanded, model.state) = (activity == .music ? nil : activity, .open)
                })
        }
        return all
    }

    /// How light each pixel is where the closed notch is, over black, the notch itself all black.
    private func light(_ shown: Shown, size: CGSize, camera: Bool, pulled: CGFloat, housing: Bool, player: NowPlaying) throws -> [UInt8] {
        let model = NotchModel(closedSize: size, layout: .top, hasCamera: camera)
        model.activityReducesMotion = false
        shown.put(model)
        model.stretch = pulled
        let black = PicturedSettings(look: LookSliders(darkness: 1, blur: 0, fades: false), background: MusicBackground.none)
        return try pixels(
            of: NotchView(model: model, display: "tests").environmentObject(player)
                .environment(\.drawsHousing, housing).environment(\.picturedSettings, black)
                .frame(width: size.width, height: size.height + pulled, alignment: .top).background(.black))
    }

    private func pixels(of view: some View) throws -> [UInt8] {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.cgImage), w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h)
        try pixels.withUnsafeMutableBytes { raw in
            let context = try #require(
                CGContext(
                    data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return pixels
    }

    /// The user, 2026-12-27: "the notch even on live activities should follow the normal background set on the settings".
    @Test("Every activity taller than the notch shows the glass that's set down to its bottom edge, as the player does; closed, the notch is black", arguments: [true, false])
    func glass(camera: Bool) throws {
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let size = camera ? CGSize(width: 185, height: 32) : CGSize(width: 184, height: 30)
        /// The lightest just inside the notch's bottom edge, over white, seen from afar as Settings pictures it, where clear glass is a veil.
        func bottom(_ put: @MainActor (NotchModel) -> Void) throws -> UInt8 {
            let model = NotchModel(closedSize: size, layout: .top, hasCamera: camera)
            model.activityReducesMotion = false
            put(model)
            let clear = PicturedSettings(look: LookSliders(darkness: 0, blur: 0, fades: false), background: MusicBackground.none)
            let pixels = try pixels(
                of: NotchView(model: model, display: "tests").environmentObject(player)
                    .environment(\.notchThumbnail, true).environment(\.picturedSettings, clear)
                    .frame(width: 120, height: model.metrics.height, alignment: .top).background(.white))
            // Above the glass's bright rim, and below what an activity shows.
            return pixels.suffix(240 * 8).prefix(240 * 2).max() ?? 0
        }
        let open = try bottom { ($0.activity, $0.state) = (true, .open) }
        #expect(open > 120)
        for shown in everything {
            let light = try bottom(shown.put)
            #expect(shown.tall ? light >= open - 16 : light < 24, "\(shown.name): \(light), the player \(open)")
        }
    }

    @Test("Every activity, closed, extended and opened, is as it is without the notch's black over it", arguments: [true, false])
    func nothingHidden(camera: Bool) throws {
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let size = camera ? CGSize(width: 185, height: 32) : CGSize(width: 184, height: 30)
        for shown in everything {
            for pulled in shown.tall ? [CGFloat(0), 16] : [0] {
                func light(housing: Bool) throws -> [UInt8] {
                    try self.light(shown, size: size, camera: camera, pulled: pulled, housing: housing, player: player)
                }
                let bare = try light(housing: false), covered = try light(housing: true)
                var hidden = bare.indices.filter { Int(bare[$0]) > Int(covered[$0]) + 24 }
                // What moves by itself is lit elsewhere a moment later.
                if !hidden.isEmpty {
                    let after = try light(housing: false)
                    hidden = hidden.filter { Int(after[$0]) > Int(covered[$0]) + 24 }
                }
                #expect(hidden.isEmpty, "\(shown.name)\(pulled > 0 ? ", pulled down" : "")")
                // Nor is any of it behind the camera.
                if camera, pulled == 0 { #expect(!bare.contains { $0 > 24 }, "\(shown.name), behind the camera") }
            }
        }
    }
}
