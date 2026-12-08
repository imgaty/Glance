//
//  GeneralSubpages.swift
//  Glance
//
//  Created by Gaty on 04/12/2026.
//

import AppKit
import SwiftUI

/// As System Settings' About (macOS 27.3, measured 2026-12-04): the picture, the name in large type
/// with the version under it, over the page rather than in a group; then, in builds made from
/// source, when and from where.
struct AboutPage: View {
    var body: some View {
        Form {
            if let source = BuildInfo.sourceDirectory {
                Section {
                    LabeledContent("Built", value: BuildInfo.date ?? "")
                    LabeledContent("Source") {
                        Text(source.path(percentEncoded: false))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                } header: {
                    AboutHeader()
                }
            } else {
                Section {
                } header: {
                    AboutHeader()
                }
            }
        }
    }
}

private struct AboutHeader: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text(verbatim: "Glance")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.primary)
                .padding(.top, 12)
            Text("Version \(BuildInfo.version)")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .accessibilityElement(children: .combine)
    }
}

/// As System Settings' Software Update (macOS 27.3, measured 2026-12-04): the update, or that
/// there's none, in a group of its own; with an update, what's installed under it; then the switch
/// for automatic updates, on the page itself.
struct SoftwareUpdatePage: View {
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var flow = Updater.shared.flow
    @Environment(\.shownPage) private var shownPage

    var body: some View {
        SoftwareUpdateForm(
            status: flow.status, canLook: updater.isAvailable,
            automatic: Binding(get: { updater.updatesAutomatically }, set: { updater.updatesAutomatically = $0 }),
            check: updater.checkForUpdates, install: flow.install, cancel: flow.cancel)
            // Showing it looks again, as Software Update does; leaving sets a found update aside.
            .onChange(of: shownPage?.subpage == .softwareUpdate, initial: true) { _, shown in
                if shown { updater.look() } else { flow.setAside() }
            }
    }
}

struct SoftwareUpdateForm: View {
    let status: UpdateStatus
    /// Builds without an update key can't look, nor update by themselves.
    let canLook: Bool
    @Binding var automatic: Bool
    var check: () -> Void = {}
    var install: () -> Void = {}
    var cancel: () -> Void = {}

    var body: some View {
        Form {
            Section {
                SoftwareUpdateGroup(
                    status: status, version: BuildInfo.version, icon: NSApp.applicationIconImage,
                    canLook: canLook, check: check, install: install, cancel: cancel)
            }
            if status.showsInstalled {
                Section {
                    LabeledContent("Installed") {
                        Text(verbatim: "Glance \(BuildInfo.version)")
                    }
                }
            }
            Section {
                Toggle(String(localized: "Update automatically"), isOn: $automatic)
                    .disabled(!canLook)
            }
        }
    }
}

/// The round info button beside a value, as System Settings has them.
struct InfoButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "info.circle")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(label))
        .help(Text(label))
    }
}

/// What macOS asks before Glance's features work, each with why, in a group as System Settings
/// lists apps' permissions: each with its icon and a switch, on while it's allowed. Turning one on
/// asks for it; turning it off takes it back. Music's and Spotify's are only there with the app on
/// the Mac. Then whether Glance opens at login.
struct PermissionsSubpage: View {
    @ObservedObject private var permissions = Permissions.shared

    private func installed(_ app: String) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil }

    var body: some View {
        Form {
            Section {
                PermissionSetting(
                    title: String(localized: "Audio from apps"),
                    detail: String(localized: "For the waveform and the volume slider. Nothing is recorded or leaves your Mac."),
                    isOn: permissions.audio == .granted,
                    turnOn: { permissions.allow(.audio) }, turnOff: { permissions.remove(.audio) }
                ) {
                    SystemSettingsIcon(name: "Sound", size: SubpageMetrics.icon, symbol: "waveform", color: .red)
                }
                if installed(PlayerScripting.music) {
                    PermissionSetting(
                        title: String(localized: "Control Music"),
                        detail: String(localized: "For the shuffle, repeat, favorite and volume controls."),
                        isOn: permissions.musicControl == .granted,
                        turnOn: { permissions.allow(.music) }, turnOff: { permissions.remove(.music) }
                    ) {
                        InstalledAppIcon(bundleID: PlayerScripting.music)
                    }
                }
                if installed(PlayerScripting.spotify) {
                    PermissionSetting(
                        title: String(localized: "Control Spotify"),
                        detail: String(localized: "For the shuffle, repeat and volume controls. Repeating one song also takes Accessibility."),
                        isOn: permissions.spotify == .granted,
                        turnOn: { permissions.allow(.spotify) }, turnOff: { permissions.remove(.spotify) }
                    ) {
                        InstalledAppIcon(bundleID: PlayerScripting.spotify)
                    }
                }
                PermissionSetting(
                    title: String(localized: "Accessibility"),
                    detail: String(
                        localized: "To paste from the tray, swipe to it, press Clock's and AirDrop's buttons, find the tab a song plays in, and hide macOS's own banners and timer."),
                    isOn: permissions.accessibility == .granted,
                    turnOn: { permissions.allow(.accessibility) }, turnOff: { permissions.remove(.accessibility) }
                ) {
                    SystemSettingsIcon(name: "AccessibilitySettingsExtension", size: SubpageMetrics.icon, symbol: "accessibility", color: .blue)
                }
                PermissionSetting(
                    title: String(localized: "Power control"),
                    detail: String(localized: "One-time approval for the battery button. Changes only Low Power Mode."),
                    isOn: permissions.powerControl == .granted,
                    turnOn: {
                        PowerModeSettings.requestAuthorization()
                        permissions.refresh()
                    },
                    turnOff: PowerModeSettings.removeAuthorization
                ) {
                    SettingsIcon(symbol: "battery.100percent", color: .green, size: SubpageMetrics.icon)
                }
            }
            Section {
                HStack(spacing: SubpageMetrics.spacing) {
                    SystemSettingsIcon(name: "LoginItems", size: SubpageMetrics.icon, symbol: "person.badge.clock.fill", color: .gray)
                    LaunchAtLoginToggle()
                }
                .padding(.leading, SubpageMetrics.leading)
                .frame(minHeight: SubpageMetrics.height)
            }
        }
        // Already read, as Glance started: read again in case, keeping what shows meanwhile.
        .onAppear { permissions.refresh() }
    }
}

/// An installed app's own icon, as macOS draws it, at a row's icon size.
private struct InstalledAppIcon: View {
    let bundleID: String

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            // An app's picture has room around its square: the square is four fifths of it.
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
                .resizable()
                .frame(width: SubpageMetrics.icon / 0.8, height: SubpageMetrics.icon / 0.8)
                .frame(width: SubpageMetrics.icon, height: SubpageMetrics.icon)
        }
    }
}

/// A permission's row: its icon, its name with why it's asked under it, and its switch. The switch
/// shows what macOS says, so it stays off until macOS has allowed it.
private struct PermissionSetting<Icon: View>: View {
    let title: String
    let detail: String
    let isOn: Bool
    let turnOn: () -> Void
    let turnOff: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: SubpageMetrics.spacing) {
            icon
                .accessibilityHidden(true)
            Toggle(isOn: Binding(get: { isOn }, set: { $0 ? turnOn() : turnOff() })) {
                Text(title)
                Text(detail)
            }
        }
        .padding(.leading, SubpageMetrics.leading)
        .frame(minHeight: SubpageMetrics.height)
    }
}

extension UpdateStatus {
    /// What's installed has a row of its own under the group, as Software Update shows macOS's,
    /// except when the group already says it: up to date, or in a build that can't look.
    var showsInstalled: Bool {
        switch self {
        case .checking, .available, .downloading, .installing, .failed: true
        case .idle, .upToDate: false
        }
    }

    /// The update this is about, once one's found.
    var offer: UpdateOffer? {
        switch self {
        case .available(let offer), .downloading(let offer, _, _), .installing(let offer), .failed(.download(let offer)): offer
        case .idle, .checking, .upToDate, .failed(.check): nil
        }
    }
}
