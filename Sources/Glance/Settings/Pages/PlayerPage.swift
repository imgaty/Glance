//
//  PlayerPage.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI

struct PlayerPage: View {
    @EnvironmentObject private var preview: SettingsPreview
    @AppStorage(Preferences.sameLook) private var sameLook = false
    @State private var screens = NSScreen.screens
    @AppStorage(Preferences.lyrics) private var lyrics = true
    @AppStorage(Preferences.musicHiddenApps) private var hiddenApps = ""
    @AppStorage(Preferences.musicSeenApps) private var seenApps = ""
    @AppStorage(Preferences.musicShowsNewApps) private var showsNewApps = true
    @AppStorage(Preferences.musicLayout) private var layout = PlayerLayout.top
    @AppStorage(Preferences.musicAccentTimeline) private var accentTimeline = false
    @AppStorage(Preferences.musicAppBadge) private var appBadge = false
    @AppStorage(Preferences.musicAnimatedArtwork) private var animatedArtwork = true
    private var controls = ChosenControls()

    var body: some View {
        Form {
            Section {
                PageIntro(.player, String(localized: "Open the notch to see and control what's playing in almost any app, from songs and podcasts to a video in your browser."))
            }
            Section {
                CenteredRow(alignment: .top) {
                    // Level with the tops of the pictures, inside their rings.
                    Text("Layout")
                        .padding(.top, 3)
                } trailing: {
                    ThumbnailPicker(selection: $layout, options: PlayerLayout.allCases.map { ($0, $0.title) }, columns: 2, shows: { .look(.layout($0)) }) { layout in
                        NotchThumbnail(layout: layout, display: preview.display)
                    }
                }
                // Each display keeps its own background, as its own look, unless they share one.
                if screens.count > 1, !sameLook {
                    Picker("Display", selection: $preview.display) {
                        ForEach(screens, id: \.notchID) { Text($0.localizedName).tag($0.notchID) }
                    }
                    .showsInPreview(.look(.displays))
                }
                BackgroundPicker(display: preview.display, shared: sameLook, layout: layout)
                    .id(sameLook ? "shared" : preview.display)
                Toggle(isOn: $lyrics) {
                    Text("Lyrics")
                    Text("Click the waveform to see the words, lit line by line.")
                }
                .showsInPreview(.lyrics)
                Toggle("Tint progress bar", isOn: $accentTimeline)
                    .showsInPreview(.look(.tint))
            }
            Section {
                ControlRows()
            } header: {
                SectionTitle(String(localized: "Controls"), ControlRows.hint)
            } footer: {
                HStack {
                    Spacer()
                    Button("Restore Defaults") { controls.restore() }
                        .disabled(controls.areStandard)
                }
            }
            Section {
                Toggle(isOn: $animatedArtwork) {
                    Text("Animated cover")
                    Text("Plays the album cover's animated version, if it has one.")
                }
                .showsInPreview(.look(.animatedCover))
                Toggle("Show app icon on cover", isOn: $appBadge)
                    .showsInPreview(.look(.appIcon))
            }
            Section {
                // Follows the stored list, so an app that has just played appears at once.
                AppList(
                    title: String(localized: "Show audio from"), detail: String(localized: "Turn an app off to keep it out of the notch."),
                    prompt: "Choose apps to show in the notch.",
                    apps: MusicApps.listed(seen: seenApps.split(separator: ",").map(String.init)),
                    add: MusicApps.add, remove: MusicApps.forget, removable: MusicApps.removable, shows: { $0.map(PreviewChoice.source) }
                ) { app in
                    Toggle(
                        MusicApps.name(of: app),
                        isOn: Binding(
                            get: { !hiddenApps.split(separator: ",").contains(Substring(app)) },
                            set: { MusicApps.set(app, shown: $0) })
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
                Toggle(isOn: $showsNewApps) {
                    Text("Show new apps")
                    Text("Apps that start playing are added turned on.")
                }
                .showsInPreview(.newApp)
            } header: {
                SectionTitle(String(localized: "Apps"))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }
}

/// The background behind the player for one display, or the shared one: the same setting as
/// before it moved here from Notch Appearance, so a background chosen there stays.
private struct BackgroundPicker: View {
    let display: String
    let layout: PlayerLayout
    @AppStorage private var background: MusicBackground

    init(display: String, shared: Bool, layout: PlayerLayout) {
        if !shared { Preferences.seed(display) }
        self.display = display
        self.layout = layout
        _background = AppStorage(wrappedValue: .none, shared ? Preferences.musicBackground : Preferences.key(Preferences.musicBackground, for: display))
    }

    var body: some View {
        CenteredRow(alignment: .top) {
            // Level with the tops of the pictures, inside their rings.
            Text("Background")
                .padding(.top, 3)
        } trailing: {
            ThumbnailPicker(selection: $background, options: MusicBackground.allCases.map { ($0, $0.title) }, columns: 3, shows: { .look(.background($0)) }) { background in
                NotchThumbnail(layout: layout, display: display, background: background)
            }
        }
    }
}
