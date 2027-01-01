import CoreAudio
import Foundation
import SwiftUI
import Testing

@testable import Glance

/// The sound and the brightness, as macOS 27.3's banner for them shows them and as Control Center
/// logs their keys (seen 2026-12-09 and read from SystemBannerUI on 2026-12-10).
@Suite("Volume and brightness")
struct LevelActivityTests {
    @Test("Each symbol changes where SystemBannerUI changes it")
    func symbols() {
        #expect(LevelKind.volume.symbol(at: 0) == "speaker.slash")
        #expect(LevelKind.volume.symbol(at: 0.000_9) == "speaker.slash")
        #expect(LevelKind.volume.symbol(at: 0.001) == "speaker.wave.1")
        #expect(LevelKind.volume.symbol(at: 0.332) == "speaker.wave.1")
        #expect(LevelKind.volume.symbol(at: 0.333) == "speaker.wave.2")
        #expect(LevelKind.volume.symbol(at: 0.666) == "speaker.wave.2")
        #expect(LevelKind.volume.symbol(at: 0.667) == "speaker.wave.3")
        #expect(LevelKind.volume.symbol(at: 1) == "speaker.wave.3")
        #expect(LevelKind.display.symbol(at: 0.332) == "sun.min")
        #expect(LevelKind.display.symbol(at: 0.333) == "sun.max")
        #expect(LevelKind.keyboard.symbol(at: 0.332) == "light.min")
        #expect(LevelKind.keyboard.symbol(at: 0.333) == "light.max")
    }

    @Test("The sound's output shows in place of the speaker where macOS's banner pictures it, smaller")
    @MainActor func outputPicture() {
        func device(_ transport: UInt32, _ name: String = "Output") -> AudioOutput.Device {
            AudioOutput.Device(id: 0, name: name, symbol: AudioOutput.symbol(name: name, transport: transport), transport: transport)
        }
        #expect(AudioOutput.bannerSymbol(device: nil) == nil)
        #expect(AudioOutput.bannerSymbol(device: device(kAudioDeviceTransportTypeBuiltIn, "MacBook Pro Speakers")) == nil)
        #expect(AudioOutput.bannerSymbol(device: device(kAudioDeviceTransportTypeBuiltIn, "External Headphones")) == nil)
        #expect(AudioOutput.bannerSymbol(device: device(kAudioDeviceTransportTypeHDMI)) == "tv")
        #expect(AudioOutput.bannerSymbol(device: device(kAudioDeviceTransportTypeDisplayPort)) == "display")
        #expect(AudioOutput.bannerSymbol(device: device(kAudioDeviceTransportTypeUSB)) == nil)
        #expect(AudioOutput.bannerSymbol(device: device(kAudioDeviceTransportTypeBluetooth, "Someone's Headphones")) == nil)
        #expect(AudioOutput.bannerSymbol(device: device(kAudioDeviceTransportTypeAirPlay)) == nil)

        let speaker = LevelShown(kind: .volume, value: 0.5)
        #expect(speaker.symbol == "speaker.wave.2")
        #expect(speaker.symbolSize == 26)
        let airPods = speaker.changed(to: .volume, value: 0.9, showing: true, device: "airpods.pro")
        #expect(airPods.symbol == "airpods.pro")
        #expect(airPods.symbolSize == 21)
        let brightness = airPods.changed(to: .display, value: 0.9, showing: true, device: "airpods.pro")
        #expect(brightness.symbol == "sun.max")
        #expect(brightness.symbolSize == 26)
    }

    @Test("The symbol bounces only as the level it shows reaches an end")
    func bounces() {
        let half = LevelShown(kind: .volume, value: 0.5)
        #expect(half.changed(to: .volume, value: 1, showing: true).bounces == 1)
        #expect(half.changed(to: .volume, value: 0, showing: true).bounces == 1)
        #expect(half.changed(to: .volume, value: 0.5625, showing: true).bounces == 0)
        // Pressed again at the end, coming already at it, or another level taking its place: still.
        let full = LevelShown(kind: .volume, value: 1, bounces: 3)
        #expect(full.changed(to: .volume, value: 1, showing: true).bounces == 3)
        #expect(half.changed(to: .volume, value: 1, showing: false).bounces == 0)
        #expect(half.changed(to: .display, value: 1, showing: true).bounces == 0)
        #expect(half.changed(to: .volume, value: 1.4, showing: true).value == 1)
    }

    @Test("Its slider dragged, it follows at once and is told, unless it can't be changed or another took its place")
    @MainActor func dragged() {
        var told: [LevelShown] = [], clicks = 0
        let level = LevelActivity(change: { told.append($0) }, soundLetGo: { clicks += 1 })
        level.set(LevelShown(kind: .display, value: 0.5, monitor: 7))
        level.drag(.display, to: 0.625)
        #expect(level.shown.value == 0.625 && told == [LevelShown(kind: .display, value: 0.625, monitor: 7)])
        level.drag(.display, to: 1.2)
        level.drag(.display, to: -0.1)
        #expect(told.map(\.value) == [0.625, 1, 0])
        level.drag(.volume, to: 0.3)
        level.set(LevelShown(kind: .keyboard, value: 0.5, takesLevel: false))
        level.drag(.keyboard, to: 0.3)
        #expect(told.count == 3 && level.shown.value == 0.5)
        // The sound's click comes as it's let go of, not as it's taken.
        level.editing(true)
        #expect(clicks == 0)
        level.editing(false)
        #expect(clicks == 1)
        level.press(true)
        #expect(level.isPressed)
        level.press(false)
        #expect(!level.isPressed)
    }

    @Test("A level is a monitor's, or can't be changed, only while it's the one that says so")
    func whose() {
        let monitor = LevelShown(kind: .display, value: 0.5).changed(to: .display, value: 0.6, showing: true, monitor: 3)
        #expect(monitor.monitor == 3 && monitor.takesLevel)
        let held = monitor.changed(to: .display, value: 0.6, showing: true, takesLevel: false)
        #expect(held.monitor == nil && !held.takesLevel)
        #expect(held.changed(to: .display, value: 0.7, showing: true).takesLevel)
    }

    @Test("Control Center's lines say which level changed, and to what as a banner starts")
    func lines() {
        let present = LevelWatch.said("Did present banner of type VolumeSystemBannerContent: true")
        #expect(present?.kind == .volume && present?.value == nil)
        let activate = LevelWatch.said("Did activate assertion for DisplayBrightnessSystemBannerContent(value: 0.5625, range: 0.0...1.0, isEnabled: true)")
        #expect(activate?.kind == .display && activate?.value == 0.5625)
        #expect(LevelWatch.said("Did present banner of type KeyboardBrightnessSystemBannerContent: true")?.kind == .keyboard)
        #expect(LevelWatch.said("Did present banner of type VolumeSystemBannerContent: false") == nil)
        #expect(LevelWatch.said("Did present banner of type FocusModeSystemBannerContent: true") == nil)
        #expect(LevelWatch.said("Did activate assertion for FocusModeSystemBannerContent(activity.name: Work, isOn: true)") == nil)
    }

    @Test("The log is asked only for the sound's and the brightness's banners")
    func predicate() {
        let predicate = NSPredicate(format: LevelWatch.predicate)
        func matches(_ process: String, _ message: String) -> Bool { predicate.evaluate(with: ["process": process, "eventMessage": message]) }
        #expect(matches("ControlCenter", "Did present banner of type VolumeSystemBannerContent: true"))
        #expect(matches("ControlCenter", "Did present banner of type DisplayBrightnessSystemBannerContent: true"))
        #expect(matches("ControlCenter", "Did activate assertion for KeyboardBrightnessSystemBannerContent(value: 1.0, range: 0.0...1.0, isEnabled: true)"))
        #expect(!matches("ControlCenter", "Did present banner of type FocusModeSystemBannerContent: true"))
        #expect(!matches("ControlCenter", "Did activate assertion for FocusModeSystemBannerContent(activity.name: Work, isOn: true)"))
        #expect(!matches("MenuBarAgent", "Did present banner of type VolumeSystemBannerContent: true"))
    }

    @Test("As large as macOS makes its own, whatever the notch; else as wide as that, and as tall as the notch twice and its row")
    @MainActor func layout() {
        if #available(macOS 27.3, *), MacBanners.has(.level), let macs = MacLevelView.size {
            #expect(macs.width > LevelLayout.slider.width && macs.height > LevelLayout.slider.height)
            for height: CGFloat in [30, 32, 34] {
                #expect(LevelLayout.height(restingHeight: height) == macs.height)
                // Under a camera the slider is clear of it, held too.
                let top = LevelLayout.top(restingHeight: height, hasCamera: true)
                #expect(LevelLayout.height(restingHeight: height, hasCamera: true) == macs.height + top && top + LevelLayout.sliderPlace.minY - 2 > height)
            }
            for width: CGFloat in [59, 185] { #expect(LevelLayout.wing(closedWidth: width) == (macs.width - width) / 2) }
        } else {
            #expect(LevelLayout.height(restingHeight: 34) == 79)
            #expect(LevelLayout.height(restingHeight: 32) == 75)
            #expect(LevelLayout.wing(closedWidth: 59) == 125)
            #expect(LevelLayout.wing(closedWidth: 185) == 62)
        }
        #expect(LevelLayout.symbolLeading + LevelLayout.symbolColumn + LevelLayout.symbolTrailing + LevelLayout.slider.width + 31 == LevelLayout.width)
    }

    @Test("Shown only with the notch and its switch on, and not at the bench")
    func shows() throws {
        let name = "LevelActivityTests.shows"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: Preferences.notchEnabled)
        defaults.set(true, forKey: Preferences.activityLevels)
        #expect(LevelWatch.shows(defaults: defaults, atBench: false))
        #expect(!LevelWatch.shows(defaults: defaults, atBench: true))
        defaults.set(false, forKey: Preferences.activityLevels)
        #expect(!LevelWatch.shows(defaults: defaults, atBench: false))
        defaults.set(true, forKey: Preferences.activityLevels)
        defaults.set(false, forKey: Preferences.notchEnabled)
        #expect(!LevelWatch.shows(defaults: defaults, atBench: false))
    }

    @Test("macOS's banner stays away while a notch in sight shows the level, and hidden, always")
    func silences() throws {
        let name = "LevelActivityTests.silences"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: Preferences.notchEnabled)
        func silences(inSight: Bool) -> Bool { LevelWatch.silences(defaults: defaults, atBench: false, inSight: inSight) }
        LiveActivityPlace.choose(.custom, in: defaults)
        #expect(silences(inSight: true) && !silences(inSight: false))
        LiveActivityPlace.setCustom(.menuBar, for: [Preferences.activityLevels], in: defaults)
        #expect(!silences(inSight: true) && !silences(inSight: false))
        LiveActivityPlace.setCustom(.hide, for: [Preferences.activityLevels], in: defaults)
        #expect(silences(inSight: true) && silences(inSight: false) && !LevelWatch.shows(defaults: defaults, atBench: false))
        #expect(!LevelWatch.silences(defaults: defaults, atBench: true, inSight: true))
        defaults.set(false, forKey: Preferences.notchEnabled)
        #expect(!silences(inSight: true))
    }

    @Test("A level shows at once in place of what shows, which ends")
    @MainActor
    func jumpsAhead() {
        let activities = Activities()
        let focus = NotchAlert(kind: .focus, content: .status(symbol: "moon.fill", tint: .indigo, text: "On"), spoken: "Do Not Disturb, On")
        let charging = NotchAlert(kind: .charging, content: .status(symbol: "bolt.fill", tint: .green, text: "Charging"), spoken: "Charging")
        activities.post(focus)
        let level = NotchAlert(kind: .level, content: .level, spoken: "Sound, 50%", seconds: LevelActivity.seconds)
        activities.level(level)
        #expect(activities.alert?.id == level.id)
        #expect(activities.waiting.isEmpty)
        // Pressed again, the same one stays.
        activities.level(NotchAlert(kind: .level, content: .level, spoken: "Sound, 56%", seconds: LevelActivity.seconds))
        #expect(activities.alert?.id == level.id)
        // What comes next ends it too.
        activities.post(charging)
        #expect(activities.alert?.id == charging.id && activities.waiting.isEmpty)
    }
}
