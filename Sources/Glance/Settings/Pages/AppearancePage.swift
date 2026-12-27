//
//  AppearancePage.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import Combine
import SwiftUI

/// How the notch looks: Liquid Glass from black to clear, how much it blurs what's behind it, or
/// Spotlight's black fading to glass. With more than one display, each keeps
/// its own look unless they share one; the preview above shows the display being edited. The
/// background behind the player is in Player.
struct AppearancePage: View {
    @EnvironmentObject private var preview: SettingsPreview
    @AppStorage(Preferences.sameLook) private var sameLook = false
    @State private var screens = NSScreen.screens

    var body: some View {
        Form {
            if screens.count > 1 {
                Section {
                    Toggle("Use the same appearance on all displays", isOn: Binding(get: { sameLook }, set: setSameLook))
                        .showsInPreview(.look(.sameLook))
                    if !sameLook {
                        Picker("Display", selection: $preview.display) {
                            ForEach(screens, id: \.notchID) { Text($0.localizedName).tag($0.notchID) }
                        }
                        .showsInPreview(.look(.displays))
                    }
                }
            }
            LookEditor(display: preview.display, shared: sameLook)
                .id(sameLook ? "shared" : preview.display)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
            if !screens.contains(where: { $0.notchID == preview.display }), let first = screens.first {
                preview.display = first.notchID
            }
        }
    }

    /// Going to one look, the display being edited sets it; going back to one each, every display
    /// starts from that shared look. Existing notches adopt it in place.
    private func setSameLook(_ on: Bool) {
        let defaults = UserDefaults.standard
        for key in Preferences.perDisplay {
            if on {
                if let value = defaults.object(forKey: Preferences.key(key, for: preview.display)) { defaults.set(value, forKey: key) }
            } else if let shared = defaults.object(forKey: key) {
                for screen in NSScreen.screens { defaults.set(shared, forKey: Preferences.key(key, for: screen.notchID)) }
            }
        }
        sameLook = on
    }
}

/// The Liquid Glass slider runs from black on the left to clear on the right, more glass the further
/// right it goes. The setting it changes is still the glass's darkness, from 0 for clear to 1 for
/// black, so a look chosen before reads the same.
enum GlassSlider {
    static func position(darkness: Double) -> Double { 1 - min(max(darkness, 0), 1) }
    static func darkness(position: Double) -> Double { 1 - min(max(position, 0), 1) }
}

/// Appearance's two sliders beside Gradient glass. While it's on they show its own darkness and
/// blur, and moving one turns it off, starting from the look it showed, so the other slider stays
/// where it is. Its switch never changes what they keep, so turning it off brings back the look
/// set before.
struct LookSliders: Equatable {
    var darkness: Double
    var blur: Double
    var fades: Bool
    var gradientThere = FadingGlass.glass != nil

    var gradient: Bool { fades && gradientThere }
    var shownDarkness: Double { gradient ? FadingGlass.darkness : darkness }
    var shownBlur: Double { gradient ? FadingGlass.blur : blur }

    mutating func move(darkness value: Double) {
        leaveGradient()
        darkness = value
    }

    mutating func move(blur value: Double) {
        leaveGradient()
        blur = value
    }

    private mutating func leaveGradient() {
        guard gradient else { return }
        darkness = FadingGlass.darkness
        blur = FadingGlass.blur
        fades = false
    }
}

/// The look's settings for one display, or the shared one: Gradient glass, then the sliders,
/// always there (see `LookSliders`).
private struct LookEditor: View {
    @ObservedObject private var accessibility = SystemAccessibility.shared
    @AppStorage private var darkness: Double
    @AppStorage private var blur: Double
    @AppStorage private var fades: Bool

    init(display: String, shared: Bool) {
        if !shared { Preferences.seed(display) }
        func key(_ name: String) -> String { shared ? name : Preferences.key(name, for: display) }
        _darkness = AppStorage(wrappedValue: Preferences.firstDarkness, key(Preferences.glassDarkness))
        _blur = AppStorage(wrappedValue: 0, key(Preferences.glassBlur))
        _fades = AppStorage(wrappedValue: false, key(Preferences.glassFades))
    }

    private var look: LookSliders { LookSliders(darkness: darkness, blur: blur, fades: fades) }

    /// A capsule of glass, or, on macOS 26, which has no symbol for that, one with nothing in it.
    private static let clearGlass = SystemSymbol.exists("capsule.on.rectangle.liquid.glass") ? "capsule.on.rectangle.liquid.glass" : "capsule.on.rectangle"

    var body: some View {
        Section {
            if FadingGlass.glass != nil {
                Toggle(isOn: $fades.animation(Self.switching)) {
                    Text("Gradient glass")
                    Text("Black at the top, turning to glass toward the bottom, like Spotlight.")
                }
                .showsInPreview(.look(.gradient))
            }
            // More glass to the right; what's kept is still how dark it is.
            LookSlider(
                value: GlassSlider.position(darkness: look.shownDarkness),
                set: { position in adjust { $0.move(darkness: GlassSlider.darkness(position: position)) } },
                title: String(localized: "Liquid Glass"), low: "capsule.on.rectangle.fill", lowName: String(localized: "Black"),
                high: Self.clearGlass, highName: String(localized: "Clear"), shows: .look(.glass)
            )
            // Gradient glass turned on or off, the knobs ease to its look or back with the notch;
            // dragged, they follow the pointer.
            .animation(Self.switching, value: fades)
            LookSlider(
                value: look.shownBlur, set: { amount in adjust { $0.move(blur: amount) } },
                title: String(localized: "Blur"), low: "circle.fill", lowName: String(localized: "None"), high: "circle.fill",
                highName: String(localized: "Full"), highBlur: 2, shows: .look(.blur)
            )
            .animation(Self.switching, value: fades)
        } footer: {
            if accessibility.reducesTransparency {
                Text("The notch is opaque while Reduce transparency is on in Accessibility settings.")
            } else if accessibility.increasesContrast {
                Text("The notch is opaque while Increase contrast is on in Accessibility settings.")
            }
        }
        .disabled(accessibility.opaque)
    }

    /// Gradient glass turned on or off, by its switch or by moving a slider, as long as the notch
    /// takes to ease from one look to the other, the sliders easing with it.
    static let switching = Animation.easeInOut(duration: 0.45)

    /// A slider moved while Gradient glass is on turns its switch off, moving as it does when clicked.
    private func adjust(_ change: (inout LookSliders) -> Void) {
        var changed = look
        change(&changed)
        darkness = changed.darkness
        blur = changed.blur
        if changed.fades != fades { withAnimation(Self.switching) { fades = changed.fades } }
    }
}

/// As System Settings shows its Liquid Glass slider: a symbol at each end. The symbols get the
/// same room on every slider, so the sliders are as long as each other and line up. Its value set
/// with an animation, as when Gradient glass is turned on or off, the knob eases there rather than
/// jumping: SwiftUI hands it each step on the way.
private struct LookSlider: View, Animatable {
    var value: Double
    let set: (Double) -> Void
    let title: String
    let low: String
    let lowName: String
    let high: String
    let highName: String
    var highBlur: CGFloat = 0
    let shows: PreviewChoice
    @EnvironmentObject private var preview: SettingsPreview

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let binding = Binding(get: { value }, set: set)
        Slider(value: binding, in: 0...1) {
            Text(title)
        } minimumValueLabel: {
            Image(systemName: low).symbolVariant(.none).font(.system(size: 11)).blur(radius: 0).frame(width: 24).foregroundStyle(.secondary).help(lowName)
        } maximumValueLabel: {
            Image(systemName: high).symbolVariant(.none).font(.system(size: 11)).blur(radius: highBlur).frame(width: 24).foregroundStyle(.secondary).help(highName)
        } onEditingChanged: { moves in
            // Moved, the picture follows it.
            if moves, preview.choice == shows { preview.choice = nil }
        }
        .showsInPreview(shows)
        // Keep the native adjustable control as the row's accessibility representation.
        // Decorative endpoint symbols otherwise flatten this slider in a grouped form.
        .accessibilityRepresentation {
            Slider(value: binding, in: 0...1) { Text(title) }
        }
    }
}
