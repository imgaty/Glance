//
//  TrayPage.swift
//  Glance
//
//  Created by Gaty on 12/10/2026.
//

import AppKit
import SwiftUI

/// The tray's settings, as Spotlight's for its clipboard history: whether copies, screenshots and
/// screen recordings are kept, for how long, apps whose copies never are, and a way to clear it all.
struct TrayPage: View {
    @AppStorage(Preferences.tray) private var trayOn = true
    @AppStorage(Preferences.trayClipboard) private var keepsCopies = true
    @AppStorage(Preferences.trayClipboardKeep) private var keep = ClipboardKeep.eightHours
    @AppStorage(Preferences.trayDragOut) private var dragOut = TrayDragOut.keep
    @AppStorage(Preferences.trayScreenshots) private var keepsScreenshots = true
    @AppStorage(Preferences.trayIgnoredApps) private var ignoredApps = ""
    @ObservedObject private var tray = Tray.shared
    @ObservedObject private var permissions = Permissions.shared
    @State private var confirmingClear = false
    /// Glance Tray is on in the Share menu, as last looked.
    @State private var shareOn = true

    var body: some View {
        Form {
            Section {
                PageIntro(.tray, String(localized: "Keeps files you drop on the notch, what you copy, and your screenshots and screen recordings.")) {
                    Toggle("Tray", isOn: $trayOn)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .showsInPreview(.tray(.drop))
            }
            Section {
                Toggle(isOn: $keepsCopies) {
                    Text("Keep what you copy")
                    Text("Skips copies marked private and copies from known password managers.")
                }
                .showsInPreview(.tray(.copies))
                Toggle("Keep screenshots and screen recordings", isOn: $keepsScreenshots)
                    .showsInPreview(.tray(.screenshots))
                    .onChange(of: keepsScreenshots) { if keepsScreenshots, permissions.captures != .granted { permissions.allow(.captures) } }
                if keepsScreenshots, permissions.captures != .granted {
                    CenteredRow {
                        Text("Glance can't see your screenshots")
                        Text(CaptureFolder.current.title)
                    } trailing: {
                        Button("Allow Access") { permissions.allow(.captures) }
                    }
                }
                Picker("Keep them for", selection: $keep) {
                    ForEach(ClipboardKeep.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!keepsCopies && !keepsScreenshots)
                .showsInPreview(.tray(.keepTime))
                Picker("When dragged out", selection: $dragOut) {
                    ForEach(TrayDragOut.allCases) { Text($0.title).tag($0) }
                }
                .showsInPreview(.tray(.dragOut))
                if keepsCopies, tray.pasteBlocked {
                    CenteredRow {
                        Text("Glance can't see what you copy")
                        Text("Allow it in Privacy & Security, under Paste from Other Apps.")
                    } trailing: {
                        Button("Open Privacy & Security…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!)
                        }
                    }
                }
            }
            .disabled(!trayOn)
            Section {
                // Follows the stored list, so an app added shows at once; by name, as the player's list is.
                AppList(
                    title: String(localized: "Never keep copies from"), detail: String(localized: "What you copy in these apps doesn't join the tray."),
                    prompt: "Choose apps whose copies the tray never keeps.",
                    apps: ignored, add: TrayApps.add, remove: TrayApps.remove, shows: { .tray(.ignored($0)) }
                ) { app in
                    Button("Remove") { TrayApps.remove(app) }
                        .accessibilityLabel("Remove \(MusicApps.name(of: app))")
                }
            } header: {
                SectionTitle(String(localized: "Apps"))
            }
            .disabled(!trayOn || !keepsCopies)
            if !shareOn {
                Section {
                    CenteredRow {
                        Text("Add from the Share menu")
                        Text("Turn on Glance Tray, under Extensions in Sharing, to share pictures, links and files to the tray.")
                    } trailing: {
                        Button("Open Login Items & Extensions…") { NSWorkspace.shared.open(TrayService.extensionsSettings) }
                    }
                    .showsInPreview(.tray(.share))
                }
                .disabled(!trayOn)
            }
            Section {
                CenteredRow {
                    Text("Clear tray")
                    Text("Removes everything in it. Files stay where they are.")
                } trailing: {
                    // Destructive, and red as its button in the alert: in a form, macOS draws the role
                    // alone like any other button. Its own key: the catalog's "Clear" is the glass's.
                    Button(String(localized: "Clear (tray)", defaultValue: "Clear", comment: "Empties the tray, after asking"), role: .destructive) {
                        confirmingClear = true
                    }
                        .foregroundStyle(.red)
                        .disabled(tray.items.isEmpty)
                }
                .showsInPreview(.tray(.clear))
            }
        }
        // Looked at again on coming back from System Settings.
        .task { shareOn = await TrayService.shareIsOn() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { shareOn = await TrayService.shareIsOn() }
        }
        .confirmationDialog("Clear the tray?", isPresented: $confirmingClear) {
            Button("Clear Tray", role: .destructive) { tray.clear() }
        } message: {
            Text("Everything in the tray is removed. Files stay where they are.")
        }
    }

    private var ignored: [String] {
        ignoredApps.split(separator: ",").map(String.init)
            .sorted { MusicApps.name(of: $0).localizedStandardCompare(MusicApps.name(of: $1)) == .orderedAscending }
    }
}
