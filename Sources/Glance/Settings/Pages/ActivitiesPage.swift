//
//  ActivitiesPage.swift
//  Glance
//
//  Created by Gaty on 16/10/2026.
//

import AppKit
import SwiftUI

/// Where all Live Activities show: the notch, the menu bar, or each where it's picked here (see
/// `LiveActivityPlace`), taking effect at once. Only `Custom` lists the kinds, each with where it
/// shows.
struct ActivitiesPage: View {
    @AppStorage(Preferences.liveActivityPlace) private var place = LiveActivityPlace.notch
    @EnvironmentObject private var preview: SettingsPreview

    /// Each kind's switch, and what the Settings picture shows of it.
    static let previews: [(key: String, shows: PreviewActivity?)] = [
        (Preferences.musicTrackPop, .announcement), (Preferences.activityCharging, .charging), (Preferences.activityLowBattery, .lowBattery),
        (Preferences.activityDevices, .device),
        (Preferences.activityCalls, .call), (Preferences.activityAirDrop, .airDrop),
        (Preferences.activityScreenRecording, .screenRecording), (Preferences.activityScreenSharing, .screenSharing), (Preferences.activityVoiceMemos, .voiceMemo),
        (Preferences.activityClockTimers, .timer), (Preferences.activityStopwatch, .stopwatch),
        (Preferences.activityAlarms, .alarm), (Preferences.activityFocus, .focus), (Preferences.activityLevels, .level), (Preferences.activityRecognition, .recognition),
        (Preferences.activityShortcuts, .shortcut), (Preferences.activityControl, .control),
    ]

    /// A kind of Live Activity as `Custom` lists it, with the switches it stands for.
    struct Kind: Identifiable {
        let name: LocalizedStringKey
        let symbol: String
        let color: Color
        var image: NSImage? = nil
        let keys: [String]
        /// It rings, so it can't be hidden: it would go on ringing with nothing there to answer or stop it.
        var rings = false
        var id: String { keys[0] }
        var places: [KindPlace] { KindPlace.allCases.filter { $0 != .hide || !rings } }

        /// What the picture shows of it, in the order of its switches.
        var shows: [PreviewActivity] { keys.compactMap { key in ActivitiesPage.previews.first { $0.key == key }?.shows } }
    }

    /// Every kind this Mac can have, in the order they're listed.
    static var kinds: [Kind] {
        var kinds = [
            Kind(name: "Now Playing", symbol: "play.fill", color: .pink, keys: [Preferences.liveActivity, Preferences.musicTrackPop]),
            Kind(name: "Calls", symbol: "phone.fill", color: .green, keys: [Preferences.activityCalls], rings: true),
        ]
        if BatteryWatch.hasBattery {
            kinds.append(Kind(name: "Battery", symbol: "battery.100percent", color: .green, keys: [Preferences.activityCharging, Preferences.activityLowBattery]))
        }
        kinds += [
            Kind(name: "Devices", symbol: "airpods", color: .gray, keys: [Preferences.activityDevices]),
            Kind(name: "AirDrop", symbol: "airdrop", color: .blue, image: AirDropSymbol.image, keys: [Preferences.activityAirDrop]),
            Kind(name: "Recordings", symbol: "record.circle", color: .red, keys: [Preferences.activityScreenRecording, Preferences.activityScreenSharing, Preferences.activityVoiceMemos]),
            Kind(name: "Clock", symbol: "timer", color: .orange, keys: [Preferences.activityClockTimers, Preferences.activityStopwatch], rings: true),
            Kind(name: "Alarms", symbol: "alarm.fill", color: .orange, keys: [Preferences.activityAlarms], rings: true),
            Kind(name: "Focus", symbol: "moon.fill", color: .indigo, keys: [Preferences.activityFocus]),
            Kind(name: "Volume and Brightness", symbol: "speaker.wave.2.fill", color: .pink, keys: [Preferences.activityLevels]),
            Kind(name: "Music Recognition", symbol: "shazam.logo.fill", color: .blue, keys: [Preferences.activityRecognition]),
            Kind(name: "Shortcuts", symbol: "square.2.layers.3d.fill", color: .indigo, keys: [Preferences.activityShortcuts]),
        ]
        if AppControl.isTold { kinds.append(Kind(name: "App Control", symbol: "cursorarrow.rays", color: .blue, keys: [Preferences.activityControl])) }
        return kinds
    }

    var body: some View {
        Form {
            Section {
                PageIntro(.activities, String(localized: "Shows what's going on beside the camera while the notch is closed."))
            }
            Section {
                Picker(selection: Binding(get: { place }, set: { LiveActivityPlace.choose($0) })) {
                    ForEach(LiveActivityPlace.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Show Live Activities in")
                }
            }
            // Each kind shows in the picture above while the pointer is over it, as Trackpad
            // settings plays the gesture of the row under the pointer.
            if place == .custom {
                Section {
                    ForEach(Self.kinds) { kind in
                        KindRow(kind: kind)
                            .showsInPreview(.activities(kind.shows))
                    }
                }
            }
        }
        // The kinds gone, what one of them chose goes too.
        .onChange(of: place) { if place != .custom, preview.choice != nil { preview.choice = nil } }
    }
}

/// Where a kind shows with `Custom` chosen, named as the choices above are, or nowhere.
private struct KindRow: View {
    let kind: ActivitiesPage.Kind
    /// Read again whenever a choice changes, as the kinds' keys aren't each an `AppStorage`.
    @State private var place = KindPlace.notch

    private var chosen: Binding<KindPlace> {
        Binding(get: { place }) { new in
            LiveActivityPlace.setCustom(new, for: kind.keys)
            place = new
        }
    }

    var body: some View {
        Picker(selection: chosen) {
            ForEach(kind.places) { Text($0.title).tag($0) }
        } label: {
            Label {
                Text(kind.name)
            } icon: {
                SettingsIcon(symbol: kind.symbol, color: kind.color, image: kind.image)
            }
        }
        .pickerStyle(.menu)
        .onAppear { place = LiveActivityPlace.custom(kind.keys) }
    }
}

extension View {
    /// Grayed out as well as disabled, words and all, as System Settings grays a row that can't be
    /// changed: SwiftUI's form leaves a disabled switch's words as they were.
    @ViewBuilder func grayedOut(_ grayed: Bool) -> some View {
        if grayed { foregroundStyle(.tertiary) } else { self }
    }
}
