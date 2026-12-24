//
//  OpeningPage.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI

struct OpeningPage: View {
    @AppStorage(Preferences.openTrigger) private var openTrigger = OpenTrigger.click
    @AppStorage(Preferences.hoverDelay) private var hoverDelay = 0.2
    @AppStorage(Preferences.clickDelay) private var clickDelay = 0.0
    @AppStorage(Preferences.haptics) private var haptics = false
    @AppStorage(Preferences.tray) private var trayOn = true
    @EnvironmentObject private var preview: SettingsPreview

    var body: some View {
        Form {
            Section {
                Picker("Open with", selection: $openTrigger.animation(.easeInOut(duration: 0.25))) {
                    ForEach(OpenTrigger.allCases) { Text($0.title).tag($0) }
                }
                .showsInPreview(.opening(.trigger))
                if openTrigger != .click {
                    delaySlider($hoverDelay, String(localized: "Hover delay"))
                        .showsInPreview(.opening(.hoverDelay))
                }
                if openTrigger != .hover {
                    delaySlider($clickDelay, String(localized: "Click and hold"))
                        .showsInPreview(.opening(.hold))
                }
                Toggle("Haptic feedback", isOn: $haptics)
                    .showsInPreview(.opening(.haptics))
            }
            GestureRows(trayOn: trayOn)
            Section {
                ShortcutRow(action: .music)
                    .showsInPreview(.opening(.shortcut(.music)))
                ShortcutRow(action: .tray)
                    .disabled(!trayOn)
                    .showsInPreview(.opening(.shortcut(.tray)))
            }
        }
        // With the tray off, going between tools is gone, and the picture with it.
        .onChange(of: trayOn) { if !trayOn, preview.choice == .gesture(.tools) { preview.choice = nil } }
    }

    /// As System Settings' notched sliders, like Key Repeat: no wait to a second, with a notch every
    /// tenth of a second so the steps show, but only the ends and the middle named.
    private func delaySlider(_ value: Binding<Double>, _ title: String) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: 0...1, step: 0.1) {
                Text(title)
            } tick: { tick in
                switch tick {
                case ..<0.05: return SliderTick(tick) { Text("None") }
                case 0.45..<0.55: return SliderTick(tick) { Text(0.5.formatted(.number.precision(.fractionLength(1))) + " s") }
                case 0.95...: return SliderTick(tick) { Text(1.formatted() + " s") }
                default: return SliderTick(tick)
                }
            }
            .labelsHidden()
            .frame(width: 260)
        }
    }
}

/// One switch for every swipe, on the trackpad and on a display with Touch, and under it each swipe,
/// what it does and how it's made, played in the picture above while the pointer is over it, as
/// Trackpad settings shows its gestures.
struct GestureRows: View {
    let trayOn: Bool
    private var gestures = GesturesSwitch()
    @ObservedObject private var permissions = Permissions.shared

    init(trayOn: Bool) { self.trayOn = trayOn }

    var body: some View {
        let needsAccess = trayOn && permissions.accessibility != .granted
        Section {
            Toggle("Gestures", isOn: gestures.isOn)
                .showsInPreview(.opening(.gestures))
            ForEach(NotchGesture.all(tray: trayOn), id: \.self) { gesture in
                GestureRow(gesture: gesture, needsAccess: gesture == .tools && needsAccess)
                    .grayedOut(!gestures.isOn.wrappedValue)
                    .showsInPreview(.gesture(gesture))
            }
        } footer: {
            if needsAccess { GestureRow.reason }
        }
    }
}

/// One of the swipes: what it does and how it's made. macOS gives three fingers to no app without
/// Accessibility: until Glance has it, the row has the button to ask, rather than show a swipe that does
/// nothing, and the reason is under it (the user, 2026-12-22: "why do i need permission for 3 finger
/// slide?").
struct GestureRow: View {
    let gesture: NotchGesture
    var needsAccess = false

    static var reason: Text { Text("macOS uses three fingers to change desktops, so Glance needs access.") }

    var body: some View {
        LabeledContent {
            if needsAccess {
                Button("Allow Access") { Permissions.shared.allow(.accessibility) }
                    .help("Needs Accessibility")
            }
        } label: {
            Text(gesture.title)
            Text(gesture.how)
        }
    }
}

/// One switch for every swipe: on while any of them is, turning them all on or off.
struct GesturesSwitch: DynamicProperty {
    @AppStorage(Preferences.swipeToOpen) private var open = true
    @AppStorage(Preferences.swipeToSkip) private var skip = true
    @AppStorage(Preferences.swipeToSwitch) private var turn = true

    var isOn: Binding<Bool> {
        Binding(get: { open || skip || turn }, set: { (open, skip, turn) = ($0, $0, $0) })
    }
}
