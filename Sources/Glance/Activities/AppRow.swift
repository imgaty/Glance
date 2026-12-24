//
//  AppRow.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import SwiftUI

/// An opened row about apps, one at a time: a symbol and the app's name beside the camera, what it's
/// doing under them, and at the other end every app's icon, as large as the recordings' buttons, which
/// turns the row to it. The screen shared opens to one, and so does App Control.
enum AppRow {
    /// One of its apps, as it's measured.
    struct Entry: Equatable {
        let name: String
        let doing: String
        /// How wide the symbol before its name is.
        let symbol: CGFloat
    }

    /// As many icons as show at once.
    static let most = 3
    /// The longest a name runs beside the camera before it's cut short.
    static let nameMost: CGFloat = 160
    /// How far past the icons, at each end, any more fade out.
    static let fade = LiveActivityView.cameraGap
    static let font = NSFont.systemFont(ofSize: NotchType.size, weight: .semibold)
    /// Between the symbol and the name.
    static let gap = NotchType.size * RecordingLook.openDotGap

    /// The icons side by side, their own margins keeping them apart.
    static func icons(_ count: Int, restingHeight h: CGFloat) -> CGFloat { TimerLayout.content(h) * CGFloat(min(max(count, 1), most)) }

    /// As wide as the camera needs for the icons on one side and, on the other, a symbol and the name
    /// beside it, for the app it's turned to and no wider, so it changes with it (the user, 2026-12-24:
    /// "make the width variable and as tight as possible"); what it's doing runs on under the camera, up
    /// to the icons. On a display without a camera nothing is in the name's way either.
    static func width(of entry: Entry?, among count: Int, camera: CGFloat, hasCamera: Bool = true, restingHeight h: CGFloat) -> CGFloat {
        let edge = TimerLayout.buttonEdge(h), gap = LiveActivityView.cameraGap, icons = icons(count, restingHeight: h)
        let name = entry.map { $0.symbol + Self.gap + min(width($0.name), nameMost) } ?? 0
        let under = edge + (entry.map { width($0.doing) } ?? 0) + gap + icons + edge
        guard hasCamera else { return max(edge + name + gap + icons + edge, under, camera + edge * 2).rounded(.up) }
        return max(camera + max(gap + icons + edge, edge + name + gap) * 2, under).rounded(.up)
    }

    private static func width(_ words: String) -> CGFloat { ceil((words as NSString).size(withAttributes: [.font: font]).width) + 1 }

    /// Where the first line stands, whichever app's it is: the two centered on the row together.
    static func baseline(_ names: [String], restingHeight h: CGFloat) -> CGFloat {
        let reach = UnderCamera.reach(names, font: font)
        return (TimerLayout.rowHeight(h) - reach - NotchType.size * RecordingLook.lines) / 2 + reach
    }

    /// Each looked up once and kept, as a row is drawn again with the rest of the notch.
    @MainActor static func icon(bundle: String) -> NSImage {
        icon(bundle) { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { NSWorkspace.shared.icon(forFile: $0.path) } }
    }
    @MainActor static func icon(path: String) -> NSImage { icon(path) { NSWorkspace.shared.icon(forFile: path) } }

    @MainActor private static func icon(_ key: String, _ look: () -> NSImage?) -> NSImage {
        if let kept = icons[key] { return kept }
        let icon = look() ?? NSWorkspace.shared.icon(for: .application)
        icons[key] = icon
        return icon
    }

    @MainActor private static var icons: [String: NSImage] = [:]
}

/// The row's words: the symbol and the name in its color, and under them what the app's doing.
struct AppRowWords<Symbol: View>: View {
    let entry: AppRow.Entry
    let color: Color
    /// Of the whole row, and the camera's.
    let width: CGFloat
    let camera: CGFloat
    let restingHeight: CGFloat
    /// How many icons are at the other end.
    let among: Int
    let baseline: CGFloat
    var revealed = true
    @ViewBuilder let symbol: Symbol
    @Environment(\.hasCamera) private var hasCamera

    var body: some View {
        let h = restingHeight, edge = TimerLayout.buttonEdge(h)
        let room = hasCamera ? (width - camera) / 2 - edge : width - edge * 2 - AppRow.icons(among, restingHeight: h)
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.name)
                .font(IslandType.title(h))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
                // The name stops short of the camera, or of the icons.
                .frame(maxWidth: max(room - entry.symbol - AppRow.gap - LiveActivityView.cameraGap, 0), alignment: .leading)
                .modifier(IslandReveal(hidden: !revealed))
                .padding(.leading, entry.symbol + AppRow.gap)
                .overlay(alignment: .leading) { symbol }
            Text(entry.doing)
                .font(IslandType.title(h))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.top, RecordingLook.lineGap)
                .modifier(IslandReveal(hidden: !revealed))
        }
        .frame(width: max(width - edge * 2 - AppRow.icons(among, restingHeight: h) - LiveActivityView.cameraGap, 0), alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .firstBaseline(baseline)
        .padding(.leading, edge)
    }
}

/// An app's icon in the row: whole while the words are for it, or else dimmed, as one to turn to.
struct AppRowIcon: View {
    let icon: NSImage
    let side: CGFloat
    let lit: Bool
    let hovered: Bool

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: side, height: side)
            .opacity(lit ? 1 : hovered ? 0.75 : 0.5)
            .animation(.easeOut(duration: 0.15), value: hovered)
            .contentShape(Rectangle())
    }
}

/// Fades the icons out at either end, where there are more than show.
struct AppRowFade: View {
    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: AppRow.fade)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: AppRow.fade)
        }
    }
}
