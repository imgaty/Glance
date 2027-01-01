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
        /// Where macOS shows a film, a still picture has a sign in its place, up to its corners, which are black in it.
        var hasFilm = false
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

    /// Everything that's announced, closed and, if it can be, extended.
    private var announced: [Shown] {
        var all: [Shown] = []
        for kind in NotchAlert.Kind.allCases {
            let alert = alert(kind)
            @MainActor func show(_ model: NotchModel) {
                if kind == .alarm { model.alarm = ActivityBench.alarmFixture() }
                model.alertWing = SystemActivityView.wing(for: alert, restingHeight: model.closedSize.height, closedWidth: model.closedSize.width)
                model.alert = alert
            }
            var hasFilm = false
            if case .device = alert.content { hasFilm = MacAlerts.draws(alert) }
            all.append(Shown(name: "\(kind)", tall: alert.tall, hasFilm: hasFilm, put: show))
            guard NotchController.extendedWing(for: alert, closed: CGSize(width: 184, height: 30)) != nil else { continue }
            all.append(
                Shown(name: "\(kind), extended", tall: true, hasFilm: hasFilm) { model in
                    show(model)
                    model.alertExtendedWing = NotchController.extendedWing(for: alert, closed: model.closedSize) ?? 0
                    (model.alertExtended, model.state) = (true, .peek)
                })
        }
        return all
    }

    /// Everything that goes on as well, closed and opened, the music as the player.
    private var everything: [Shown] {
        var all = announced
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
                .environment(\.drawsHousing, housing).environment(\.picturedSettings, black).environment(\.macDrawsLevel, false)
                .frame(width: size.width, height: size.height + pulled, alignment: .top).background(.black))
    }

    private func pixels(of view: some View) throws -> [UInt8] {
        // Drawn as it is: with an app's icon in it, the renderer's own picture is one of high dynamic range, which in grays is white all over.
        var pixels: [UInt8] = []
        ImageRenderer(content: view).render(rasterizationScale: 2) { size, draw in
            let (w, h) = (Int(size.width * 2), Int(size.height * 2))
            pixels = [UInt8](repeating: 0, count: w * h)
            pixels.withUnsafeMutableBytes { raw in
                let context = CGContext(
                    data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
                context?.scaleBy(x: 2, y: 2)
                context.map(draw)
            }
        }
        #expect(!pixels.isEmpty)
        return pixels
    }

    /// The user, 2026-12-27: "the gradient glass shouldn't be a gradient that is applied from 100 to 0 regardless of the height of the
    /// element, but more of a mask, if its short it'll only show black, if it's taller it might show a bit of transparency".
    @Test("Whatever's open shows as much of the glass that's set as the player does at the same height; closed, the notch is black", arguments: [true, false], [true, false])
    func glass(camera: Bool, gradient: Bool) throws {
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let size = camera ? CGSize(width: 185, height: 32) : CGSize(width: 184, height: 30)
        let look = PicturedSettings(look: LookSliders(darkness: 0, blur: 0, fades: gradient), background: MusicBackground.none)
        /// How light the notch is in each row where nothing's drawn on it, over white, seen from afar as Settings pictures it, where glass is a veil.
        func rows(_ put: @MainActor (NotchModel) -> Void) throws -> [UInt8] {
            let model = NotchModel(closedSize: size, layout: .top, hasCamera: camera)
            model.activityReducesMotion = false
            put(model)
            let pixels = try pixels(
                of: NotchView(model: model, display: "tests").environmentObject(player)
                    .environment(\.notchThumbnail, true).environment(\.picturedSettings, look).environment(\.macDrawsLevel, false)
                    .frame(width: 120, height: model.metrics.height, alignment: .top).background(.white))
            return stride(from: 0, to: pixels.count, by: 240).map { pixels[$0..<$0 + 240].min() ?? 0 }
        }
        let open = try rows { ($0.activity, $0.state) = (true, .open) }
        // Down to the glass's bright rim, all of what glass there is, and next to nothing just under the camera.
        #expect(open[open.count - 8] > (gradient ? 90 : 120) && open[Int(size.height) * 2 + 8] < 12, "\(open[open.count - 8]) and \(open[Int(size.height) * 2 + 8])")
        for shown in everything {
            let rows = try rows(shown.put), at = rows.count - 8
            #expect(shown.tall ? abs(Int(rows[at]) - Int(open[min(at, open.count - 8)])) <= 4 : rows[at] < 4, "\(shown.name): \(rows[at]), the player \(open[min(at, open.count - 8)])")
        }
    }

    @Test("Every activity, closed, extended and opened, is as it is without the notch's black over it", arguments: [true, false])
    func nothingHidden(camera: Bool) throws { try check(everything, camera: camera) }

    @Test("So is what's announced as Glance draws it, without macOS's own views", .glancesOwn, arguments: [true, false])
    func nothingHiddenOfGlances(camera: Bool) throws { try check(announced, camera: camera) }

    private func check(_ all: [Shown], camera: Bool) throws {
        let player = NowPlaying.demo(.tour, looksUpSong: false)
        let size = camera ? CGSize(width: 185, height: 32) : CGSize(width: 184, height: 30)
        for shown in all where !(camera && shown.hasFilm) {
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
                let shape = UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8).path(in: CGRect(origin: .zero, size: size))
                let behind = bare.indices.filter { bare[$0] > 24 }.map { at in
                    CGPoint(x: Double(at % (Int(size.width) * 2)) / 2 + 0.25, y: Double(at / (Int(size.width) * 2)) / 2 + 0.25)
                }.filter { shape.contains($0) }
                if camera, pulled == 0 { #expect(behind.isEmpty, "\(shown.name), behind the camera at \(behind.prefix(8))") }
            }
        }
    }
}
