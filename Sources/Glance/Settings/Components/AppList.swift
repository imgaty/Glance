//
//  AppList.swift
//  Glance
//
//  Created by Gaty on 04/11/2026.
//

import AppKit
import SwiftUI

/// A list of apps in a page's group, the same wherever it is: what the list is for and Add App… at
/// the top, then each app with its icon and name, its own control at the row's end, and Remove from
/// List in its menu, for an app that can be taken off.
struct AppList<Control: View>: View {
    let title: String
    let detail: String
    /// What the panel for choosing apps says.
    let prompt: String
    let apps: [String]
    let add: (String) -> Void
    let remove: (String) -> Void
    var removable: (String) -> Bool = { _ in true }
    /// What the picture at the page's top shows for an app's row, or for the list's own.
    var shows: (String?) -> PreviewChoice? = { _ in nil }
    @ViewBuilder let control: (String) -> Control

    var body: some View {
        CenteredRow {
            Text(title)
            Text(detail)
        } trailing: {
            Button("Add App…") {
                InstalledApps.choose(message: prompt) { $0.forEach(add) }
            }
        }
        .modifier(PreviewListRow(choice: shows(nil)))
        ForEach(apps, id: \.self) { app in
            CenteredRow {
                Label {
                    Text(MusicApps.name(of: app))
                } icon: {
                    AppIcon(bundleID: app)
                }
            } trailing: {
                control(app)
            }
            .modifier(PreviewListRow(choice: shows(app)))
            .contextMenu {
                if removable(app) {
                    Button("Remove from List") { remove(app) }
                }
            }
            .accessibilityActions {
                if removable(app) {
                    Button("Remove from List") { remove(app) }
                }
            }
        }
    }
}

/// A row of such a list: one that has something for the picture to show, or that doesn't.
private struct PreviewListRow: ViewModifier {
    let choice: PreviewChoice?

    func body(content: Content) -> some View {
        if let choice { content.showsInPreview(choice) } else { content }
    }
}

struct AppIcon: View {
    let bundleID: String
    @MainActor private static var icons: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let icon = Self.icon(bundleID) {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: 22, height: 22)
    }

    /// Looked up once for each app.
    private static func icon(_ app: String) -> NSImage? {
        if let icon = icons[app] { return icon }
        let icon = NSWorkspace.shared.icon(forApp: app)
        icons[app] = icon
        return icon
    }
}
