//
//  GeneralPage.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI

/// As System Settings' General (macOS 27.3, measured 2026-12-04): the page's icon, name and what's
/// in it, in a group of their own, centered; then a row for each page inside it, with its icon and a
/// chevron, that opens the page in the same place; then whether Glance opens at login.
struct GeneralPage: View {
    @ObservedObject private var updater = Updater.shared
    @Environment(\.shownPage) private var shownPage

    var body: some View {
        Form {
            Section {
                PageHeader(
                    pane: .general,
                    text: String(localized: "Manage your overall setup for Glance, such as software updates, permissions, and opening at login."))
            }
            Section {
                SubpageRow(.about) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: SubpageMetrics.icon / 0.8, height: SubpageMetrics.icon / 0.8)
                } badge: {
                    EmptyView()
                }
                SubpageRow(.softwareUpdate) {
                    SystemSettingsIcon(name: "SoftwareUpdateSettingsExtension", size: SubpageMetrics.icon)
                } badge: {
                    // A newer version waits, as macOS marks its own.
                    if updater.foundVersion != nil { CountBadge(count: 1) }
                }
            }
            Section {
                SubpageRow(.permissions) {
                    SystemSettingsIcon(name: "SecurityPrivacyExtension", size: SubpageMetrics.icon, symbol: "hand.raised.fill", color: .blue)
                } badge: {
                    EmptyView()
                }
            }
            Section {
                IconRow {
                    SystemSettingsIcon(name: "LoginItems", size: SubpageMetrics.icon, symbol: "person.badge.clock.fill", color: .gray)
                } content: {
                    LaunchAtLoginToggle()
                }
            }
        }
        // Its title goes to the window's once the header's is scrolled away.
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top < PageHeader.titleBottom
        } action: { _, inSight in
            shownPage?.headerHoldsTitle = inSight
        }
    }
}

/// General's rows, measured: 48 points tall, the icon 24, 12 from the group's edge and 12 from the
/// name.
enum SubpageMetrics {
    static let icon: CGFloat = 24
    static let spacing: CGFloat = 12
    /// Inside the row's own margins, 10 points above and below.
    static let height: CGFloat = 28
    static let leading: CGFloat = 12 - GroupMetrics.inset
}

/// A row with its icon before it, as General's are.
struct IconRow<Icon: View, Content: View>: View {
    @ViewBuilder let icon: Icon
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: SubpageMetrics.spacing) {
            icon
                .accessibilityHidden(true)
            content
        }
        .padding(.leading, SubpageMetrics.leading)
        .frame(minHeight: SubpageMetrics.height)
    }
}

/// A row that opens a page inside this one: its icon, its name, and a chevron, all of it a button.
struct SubpageRow<Badge: View>: View {
    let subpage: SettingsSubpage
    let icon: AnyView
    @ViewBuilder let badge: Badge

    init<Icon: View>(_ subpage: SettingsSubpage, @ViewBuilder icon: () -> Icon, @ViewBuilder badge: () -> Badge) {
        self.subpage = subpage
        self.icon = AnyView(icon().frame(width: SubpageMetrics.icon, height: SubpageMetrics.icon))
        self.badge = badge()
    }

    var body: some View {
        Button {
            SettingsCommands.shared.open(SettingsPlace(subpage))
        } label: {
            HStack(spacing: SubpageMetrics.spacing) {
                icon
                Text(subpage.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                badge
                Image(systemName: "chevron.forward")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.leading, SubpageMetrics.leading)
            .frame(minHeight: SubpageMetrics.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A red count, as macOS marks a page with something waiting.
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count, format: .number)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(.red, in: Capsule())
    }
}
