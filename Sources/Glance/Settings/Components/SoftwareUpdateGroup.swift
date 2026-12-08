//
//  SoftwareUpdateGroup.swift
//  Glance
//
//  Created by Gaty on 03/12/2026.
//

import AppKit
import SwiftUI

/// Glance's version and its updates, laid out as Software Update lays out macOS's (macOS 27.3,
/// measured 2026-12-03 and 12-04): the icon at 32 points, the name with the size under it, Update
/// Now and an info button, and what's new under a divider in small gray type. Its states are
/// Software Update's own views: looking, "Checking for updates…" with a spinner at the end; up to
/// date, its icon, that it's up to date and the version; a failed look, what went wrong;
/// downloading, a bar with how much has come; installing, a bar going on its own. Each state is its
/// own rows of the group, so the Form draws the divider.
struct SoftwareUpdateGroup: View {
    let status: UpdateStatus
    let version: String
    let icon: NSImage
    /// Builds without an update key can't look.
    var canLook = true
    var check: () -> Void = {}
    var install: () -> Void = {}
    var cancel: () -> Void = {}

    static let iconSize: CGFloat = 32

    var body: some View {
        switch status {
        case .checking:
            // A plain row, as Software Update's: the words, and the spinner at the end.
            LabeledContent("Checking for updates…") {
                ProgressView().controlSize(.small)
            }
        case .available(let offer):
            row {
                Text(verbatim: "Glance \(offer.version)")
                if let size = offer.size { Text(Self.bytes(size)).foregroundStyle(.secondary) }
            } trailing: {
                Button("Update Now", action: install)
                UpdateInfoButton(offer: offer, icon: icon, install: install)
            }
            notes(offer)
        case .downloading(let offer, let received, let expected):
            row {
                Text(verbatim: "Glance \(offer.version)")
                Group {
                    if expected > 0 {
                        ProgressView(value: Double(min(received, expected)), total: Double(expected))
                    } else {
                        ProgressView()
                    }
                }
                .progressViewStyle(.linear)
                .padding(.vertical, 4)
                Text(Self.downloaded(received, of: expected)).foregroundStyle(.secondary)
            } trailing: {
                Button("Cancel", action: cancel)
            }
            notes(offer)
        case .installing(let offer):
            row {
                Text(verbatim: "Glance \(offer.version)")
                ProgressView().progressViewStyle(.linear).padding(.vertical, 4)
                Text("Installing…").foregroundStyle(.secondary)
            } trailing: {
                EmptyView()
            }
            notes(offer)
        case .failed(.check):
            // Without an icon or a button, as Software Update's: opening it again looks again.
            VStack(alignment: .leading, spacing: 0) {
                Text("Unable to check for updates")
                Text("Please check your internet connection and try again.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: Self.iconSize, alignment: .leading)
        case .failed(.download):
            row {
                Text("Unable to download")
                Text("Please check your internet connection and try again.").foregroundStyle(.secondary)
            } trailing: {
                Button("Update Now", action: install)
            }
        case .upToDate where canLook:
            row(icon: SystemSettingsIcon(name: "SoftwareUpdateSettingsExtension", size: Self.iconSize)) {
                Text("Glance is up to date.")
                Text(verbatim: "Glance \(version)").foregroundStyle(.secondary)
            } trailing: {
                EmptyView()
            }
        case .idle, .upToDate:
            row {
                Text(verbatim: "Glance \(version)")
                Text("New versions come from Glance's releases on GitHub.").foregroundStyle(.secondary)
            } trailing: {
                EmptyView()
            }
        }
    }

    /// The icon 8 points from the group's edge, 2 nearer than the words below it.
    static let leading: CGFloat = -2

    /// The icon, what it's about in lines under each other, and the buttons, as Software Update's
    /// header: 6 points from the icon to the words, 8 between the buttons.
    private func row<Content: View, Trailing: View>(@ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing) -> some View {
        row(icon: Image(nsImage: icon).resizable(), content: content, trailing: trailing)
    }

    private func row<Icon: View, Content: View, Trailing: View>(
        icon: Icon, @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 6) {
            icon
                .frame(width: Self.iconSize, height: Self.iconSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { trailing() }
        }
        .padding(.leading, Self.leading)
    }

    /// What's new, in the group's second row, in small gray type, as Software Update shows it: 11
    /// points on 13, a line's room between paragraphs, and each point of a list 6 points in, its
    /// words hanging 15 in.
    @ViewBuilder private func notes(_ offer: UpdateOffer) -> some View {
        let lines = Array(offer.notes.split(separator: "\n").prefix(Self.noteLines).enumerated())
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines, id: \.offset) { index, line in
                    if line.hasPrefix("• ") {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(verbatim: "•").frame(width: 9, alignment: .leading)
                            Text(verbatim: String(line.dropFirst(2)))
                        }
                        .padding(.leading, 6)
                    } else {
                        Text(verbatim: String(line))
                            .padding(.top, index == 0 ? 0 : 13)
                    }
                }
            }
            .font(.system(size: 11))
            .lineHeight(.exact(points: 13))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What's new beyond these lines is behind the info button.
    static let noteLines = 10

    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    /// "4,1 MB of 12,3 MB", in the Mac's language and numbers, as the system writes a download.
    static func downloaded(_ received: Int64, of expected: Int64) -> String {
        guard expected > 0 else { return bytes(received) }
        let progress = Progress(totalUnitCount: expected)
        progress.kind = .file
        progress.fileOperationKind = .downloading
        progress.completedUnitCount = min(received, expected)
        return progress.localizedAdditionalDescription
    }
}

/// The info button beside Update Now: all of what's new, with Update Now at the bottom.
private struct UpdateInfoButton: View {
    let offer: UpdateOffer
    let icon: NSImage
    let install: () -> Void
    @State private var shown = false

    var body: some View {
        InfoButton(label: String(localized: "What's New")) { shown = true }
        .padding(.leading, 2)
        .sheet(isPresented: $shown) {
            UpdateNotesSheet(offer: offer, icon: icon) {
                shown = false
                install()
            } done: {
                shown = false
            }
        }
    }
}

struct UpdateNotesSheet: View {
    let offer: UpdateOffer
    let icon: NSImage
    let install: () -> Void
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(nsImage: icon).resizable().frame(width: 48, height: 48).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Glance \(offer.version)").font(.headline)
                    if let size = offer.size { Text(SoftwareUpdateGroup.bytes(size)).foregroundStyle(.secondary) }
                }
            }
            ScrollView {
                Text(offer.notes)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 240)
            HStack {
                Spacer()
                Button("Done", action: done).keyboardShortcut(.cancelAction)
                Button("Update Now", action: install).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
