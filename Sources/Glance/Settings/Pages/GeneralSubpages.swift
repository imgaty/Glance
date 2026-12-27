//
//  GeneralSubpages.swift
//  Glance
//
//  Created by Gaty on 04/12/2026.
//

import AppKit
import SwiftUI

/// As System Settings' About (macOS 27.3, its frames read from it on 2026-12-13): the picture at
/// 128 points, the name in large type under it and a line in small, faint type under that, over the
/// page rather than in a group. In builds made from source, a group right under it, as About's first
/// is: when it was built and where from, each a row with its value across from its name. At the
/// end, as About ends, the copyright, small and centered (the user, 2026-12-13).
struct AboutPage: View {
    var body: some View {
        Form {
            Section {
            } header: {
                AboutHeader()
            }
            if let source = BuildInfo.sourceDirectory {
                Section {
                    LabeledContent("Built", value: BuildInfo.built ?? "")
                    LabeledContent("Source") {
                        Text(verbatim: source.path(percentEncoded: false))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
            }
            Section {
            } footer: {
                AboutCopyright()
            }
        }
    }
}

/// As About's: 128 points across, 10 below the top, which in a form's first header is 12 above where
/// its header starts; the name 2 below in 26-point bold; then 2 below in 11-point tertiary, the
/// version, where About says what the Mac is; and the first group 20 below that, 9 of them the
/// form's own.
private struct AboutHeader: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .accessibilityHidden(true)
            Text(verbatim: "Glance")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.primary)
                .padding(.top, 2)
            Text("Version \(BuildInfo.version)")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, -2)
        .padding(.bottom, 1)
        .accessibilityElement(children: .combine)
    }
}

/// The copyright, small and centered at the end of the page, as About's last line is.
private struct AboutCopyright: View {
    var body: some View {
        Text(verbatim: "© 2026 Gaty")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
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
/// asks for it; turning it off takes it back.
struct PermissionsSubpage: View {
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        Form {
            Section {
                ForEach(PermissionChoice.all(permissions)) { PermissionSetting(choice: $0) }
            }
        }
        // Already read, as Glance started: read again in case, keeping what shows meanwhile.
        .onAppear { permissions.refresh() }
    }
}

/// One of the permissions, as Settings lists them, each with its switch.
@MainActor
struct PermissionChoice: Identifiable {
    enum Kind { case audio, music, spotify, captures, accessibility, screen, power }
    let kind: Kind
    let title: String
    let detail: String?
    /// What macOS says: the switch stays off until macOS has allowed it.
    let isOn: Bool
    let turnOn: () -> Void
    let turnOff: () -> Void
    let icon: AnyView
    nonisolated var id: String { title }

    var setting: Binding<Bool> { Binding(get: { isOn }, set: { $0 ? turnOn() : turnOff() }) }

    /// Music's and Spotify's are only there with the app on the Mac.
    static func all(_ permissions: Permissions, icon side: CGFloat = SubpageMetrics.icon) -> [PermissionChoice] {
        func installed(_ app: String) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil }
        var all = [
            PermissionChoice(
                kind: .audio, title: String(localized: "Audio from apps"),
                detail: String(localized: "For the waveform and the volume slider."),
                isOn: permissions.audio == .granted,
                turnOn: { permissions.allow(.audio) }, turnOff: { permissions.remove(.audio) },
                icon: AnyView(SystemSettingsIcon(name: "Sound", size: side, symbol: "waveform", color: .red)))
        ]
        if installed(PlayerScripting.music) {
            all.append(
                PermissionChoice(
                    kind: .music, title: String(localized: "Control Music"),
                    detail: String(localized: "For its controls and its songs' lyrics."),
                    isOn: permissions.musicControl == .granted,
                    turnOn: { permissions.allow(.music) }, turnOff: { permissions.remove(.music) },
                    icon: AnyView(InstalledAppIcon(bundleID: PlayerScripting.music, side: side))))
        }
        if installed(PlayerScripting.spotify) {
            all.append(
                PermissionChoice(
                    kind: .spotify, title: String(localized: "Control Spotify"),
                    detail: String(localized: "For the shuffle, repeat and volume controls."),
                    isOn: permissions.spotify == .granted,
                    turnOn: { permissions.allow(.spotify) }, turnOff: { permissions.remove(.spotify) },
                    icon: AnyView(InstalledAppIcon(bundleID: PlayerScripting.spotify, side: side))))
        }
        all += [
            PermissionChoice(
                kind: .captures, title: CaptureFolder.current.title,
                detail: String(localized: "For keeping screenshots and screen recordings in the tray."),
                isOn: permissions.captures == .granted,
                turnOn: { permissions.allow(.captures) }, turnOff: { permissions.remove(.captures) },
                icon: AnyView(InstalledAppIcon(bundleID: "com.apple.finder", side: side))),
            PermissionChoice(
                kind: .accessibility, title: String(localized: "Accessibility"),
                detail: String(localized: "For the tray, the volume keys and Live Activities' buttons."),
                isOn: permissions.accessibility == .granted,
                turnOn: { permissions.allow(.accessibility) }, turnOff: { permissions.remove(.accessibility) },
                icon: AnyView(
                    SystemSettingsIcon(name: "AccessibilitySettingsExtension", size: side, symbol: "accessibility", color: .blue))),
            PermissionChoice(
                kind: .screen, title: String(localized: "Screen Recording"),
                detail: String(localized: "For hiding macOS's own banners and indicators."),
                isOn: permissions.screen == .granted,
                turnOn: { permissions.allow(.screen) }, turnOff: { permissions.remove(.screen) },
                icon: AnyView(
                    SystemSettingsIcon(name: "com.apple.graphic-icon.screen-recording", size: side, symbol: "record.circle", color: .red))),
            PermissionChoice(
                kind: .power, title: String(localized: "Power control"),
                detail: String(localized: "For the battery button's Low Power Mode."),
                isOn: permissions.powerControl == .granted,
                turnOn: {
                    PowerModeSettings.requestAuthorization()
                    permissions.refresh()
                },
                turnOff: PowerModeSettings.removeAuthorization,
                icon: AnyView(SettingsIcon(symbol: "battery.100percent", color: .green, size: side))),
        ]
        return all
    }
}

/// An installed app's own icon, as macOS draws it, at a row's icon size.
private struct InstalledAppIcon: View {
    let bundleID: String
    let side: CGFloat

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            // An app's picture has room around its square: the square is four fifths of it.
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
                .resizable()
                .frame(width: side / 0.8, height: side / 0.8)
                .frame(width: side, height: side)
        }
    }
}

/// A permission's row: its icon, its name with why it's asked under it, and its switch.
struct PermissionSetting: View {
    let choice: PermissionChoice

    var body: some View {
        IconRow {
            choice.icon
        } content: {
            Toggle(isOn: choice.setting) {
                Text(choice.title)
                if let detail = choice.detail { Text(detail) }
            }
        }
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
