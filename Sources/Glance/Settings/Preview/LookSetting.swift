//
//  LookSetting.swift
//  Glance
//
//  Created by Gaty on 22/12/2026.
//

import AppKit
import SwiftUI

/// What a picture of the notch shows in place of what's set, for as long as it does.
struct PicturedSettings: Equatable {
    var look: LookSliders?
    var background: MusicBackground?
    var tintsProgress: Bool?
    var showsAppIcon: Bool?
    var movesCover: Bool?
}

extension EnvironmentValues {
    @Entry var picturedSettings = PicturedSettings()
}

/// A setting of how the notch or the player looks, which the picture shows as it would be while the
/// pointer is on its row: a switch turned the other way and back, a slider at its ends, a choice made.
enum LookSetting: Hashable {
    /// Each display in turn, with its own look, or the one they share.
    case displays, sameLook
    case gradient, glass, blur
    case layout(PlayerLayout), background(MusicBackground)
    case tint, appIcon, animatedCover

    /// What's set now, for the display shown.
    struct Chosen: Equatable {
        var look = LookSliders(darkness: 1, blur: 0, fades: false)
        var tints = false
        var badge = false
        var moves = true
    }

    /// How long each step stays.
    static let holds = 1.7

    /// One after another and over again: first what isn't set, so something changes as the pointer comes,
    /// and last what is.
    func steps(from chosen: Chosen) -> [PicturedSettings] {
        switch self {
        case .displays, .sameLook, .layout: [PicturedSettings()]
        case .background(let background): [PicturedSettings(background: background)]
        case .tint: [!chosen.tints, chosen.tints].map { PicturedSettings(tintsProgress: $0) }
        case .appIcon: [!chosen.badge, chosen.badge].map { PicturedSettings(showsAppIcon: $0) }
        case .animatedCover: [!chosen.moves, chosen.moves].map { PicturedSettings(movesCover: $0) }
        case .gradient:
            [!chosen.look.fades, chosen.look.fades].map { fades in
                var look = chosen.look
                look.fades = fades
                return PicturedSettings(look: look)
            }
        case .glass:
            Self.ends(of: chosen.look.shownDarkness).map { darkness in
                var look = chosen.look
                look.move(darkness: darkness)
                return PicturedSettings(look: look)
            } + [PicturedSettings(look: chosen.look)]
        case .blur:
            // There's nothing to blur through a black notch: it's clear enough to show it meanwhile.
            [0, 1].map { blur in
                var look = chosen.look
                look.move(blur: blur)
                look.darkness = min(look.darkness, Self.clear)
                return PicturedSettings(look: look)
            } + [PicturedSettings(look: chosen.look)]
        }
    }

    static let clear = 0.2

    /// A slider's two ends, the farther first, but not one it's at.
    private static func ends(of value: Double) -> [Double] {
        (value >= 0.5 ? [0, 1] : [1, 0]).filter { abs($0 - value) > 0.05 }
    }
}

/// Plays a setting of the look in the picture, for as long as it's given one.
struct LookShown: ViewModifier {
    let setting: LookSetting?
    /// An app is what's shown, so its icon is on the cover whatever's set.
    let showsApp: Bool
    @EnvironmentObject private var preview: SettingsPreview
    @AppStorage(Preferences.sameLook) private var shared = false
    @AppStorage(Preferences.musicAccentTimeline) private var tints = false
    @AppStorage(Preferences.musicAppBadge) private var badge = false
    @AppStorage(Preferences.musicAnimatedArtwork) private var moves = true
    @AppStorage private var darkness: Double
    @AppStorage private var blur: Double
    @AppStorage private var fades: Bool
    @State private var pictured = PicturedSettings()
    /// The one it showed last, to tell the pointer coming to a row from its setting being changed.
    @State private var last: LookSetting?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(setting: LookSetting?, showsApp: Bool, display: String, shared: Bool) {
        self.setting = setting
        self.showsApp = showsApp
        func key(_ name: String) -> String { shared ? name : Preferences.key(name, for: display) }
        _darkness = AppStorage(wrappedValue: Preferences.firstDarkness, key(Preferences.glassDarkness))
        _blur = AppStorage(wrappedValue: 0, key(Preferences.glassBlur))
        _fades = AppStorage(wrappedValue: false, key(Preferences.glassFades))
    }

    private var chosen: LookSetting.Chosen {
        LookSetting.Chosen(look: LookSliders(darkness: darkness, blur: blur, fades: fades), tints: tints, badge: badge, moves: moves)
    }

    func body(content: Content) -> some View {
        content
            .environment(\.picturedSettings, showsApp ? PicturedSettings(showsAppIcon: true) : pictured)
            .task(id: "\(setting.map { "\($0)" } ?? "") \(chosen) \(reduceMotion)") { await play() }
    }

    private func play() async {
        guard let setting else {
            last = nil
            preview.shownDisplay = nil
            if pictured != PicturedSettings() { pictured = PicturedSettings() }
            return
        }
        // Just changed, it's as it was changed to before anything else.
        let changed = last == setting, steps = setting.steps(from: chosen)
        last = setting
        if setting == .displays || setting == .sameLook { return await visitDisplays() }
        preview.shownDisplay = nil
        var step = changed ? steps.count - 1 : 0
        while !Task.isCancelled {
            pictured = steps[step]
            guard steps.count > 1, !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(LookSetting.holds))
            step = (step + 1) % steps.count
        }
    }

    /// The displays after the one shown, and round again.
    private func visitDisplays() async {
        pictured = PicturedSettings()
        let displays = NSScreen.screens.map(\.notchID)
        guard displays.count > 1, !reduceMotion else { return }
        var at = displays.firstIndex(of: preview.display) ?? 0
        while !Task.isCancelled {
            at = (at + 1) % displays.count
            preview.shownDisplay = displays[at] == preview.display ? nil : displays[at]
            try? await Task.sleep(for: .seconds(LookSetting.holds + 0.4))
        }
    }
}
