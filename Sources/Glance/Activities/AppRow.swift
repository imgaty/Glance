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
    /// One of its apps.
    struct Entry: Identifiable {
        let id: String
        let name: String
        /// What it's doing, in macOS's words.
        let doing: String
        /// Its name's color, and its symbol's before it, with how large that one's ink is.
        let color: Color
        let ink: CGSize
        let icon: NSImage
        /// Its lit icon brings it forward; a program that's no app has nothing to bring.
        var opens = true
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

    /// The icons side by side, each as large as the other activities' pictures and buttons, and as far apart as those.
    static func icons(_ count: Int, restingHeight h: CGFloat) -> CGFloat {
        let shown = CGFloat(min(max(count, 1), most))
        return TimerLayout.content(h) * shown + TimerLayout.circleGap(h) * (shown - 1)
    }

    /// As wide as the camera needs for the icons on one side and, on the other, a symbol and the name
    /// beside it, for the app it's turned to and no wider, so it changes with it (the user, 2026-12-24:
    /// "make the width variable and as tight as possible"); what it's doing runs on under the camera, up
    /// to the icons. On a display without a camera nothing is in the name's way either.
    static func width(of entry: Entry?, among count: Int, camera: CGFloat, hasCamera: Bool = true, restingHeight h: CGFloat) -> CGFloat {
        let edge = TimerLayout.buttonEdge(h), gap = LiveActivityView.cameraGap, icons = icons(count, restingHeight: h)
        let name = entry.map { $0.ink.width + Self.gap + min(width($0.name), nameMost) } ?? 0
        let under = edge + (entry.map { width($0.doing) } ?? 0) + TimerLayout.circleGap(h) + icons + edge
        guard hasCamera else { return max(edge + name + TimerLayout.circleGap(h) + icons + edge, under, camera + edge * 2).rounded(.up) }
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

/// The opened row: the words for the app it's turned to, its symbol grown out of the closed notch's own, and
/// every app's icon at the other end.
struct AppRowView<Symbol: View>: View {
    let apps: [AppRow.Entry]
    /// The one it's turned to; none, or one that has gone, the first.
    let turnedTo: String?
    /// The symbol's ink beside the camera, and how far in from the notch's end it stands there.
    let closedInk: CGSize
    let closedEdge: CGFloat
    let restingHeight: CGFloat
    let camera: CGFloat
    let width: CGFloat
    var revealed = true
    /// How wide the notch is closed, if the symbol shows beside the camera there, and grows out of that.
    var closedWidth: CGFloat?
    var closedDrop: CGFloat = 0
    /// Turns it to another app, or back to the first.
    let turn: (String?) -> Void
    /// The lit icon pressed.
    let open: (String) -> Void
    @ViewBuilder let symbol: (AppRow.Entry) -> Symbol
    @Environment(\.activityBubbleCenter) private var bubbleCenter

    var body: some View {
        ZStack {
            if let app = apps.first(where: { $0.id == turnedTo }) ?? apps.first {
                words(app)
                    // One into the other: the island's own fade would leave the row empty between them.
                    .id(app.id)
                    .transition(.opacity)
                AppRowIcons(apps: apps, shown: app.id, h: restingHeight) { chosen in
                    withAnimation(IslandMotion.resize) { turn(chosen) }
                } open: {
                    open(app.id)
                }
                .modifier(IslandReveal(hidden: !revealed))
                .padding(.trailing, TimerLayout.buttonEdge(restingHeight))
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(width: width, height: TimerLayout.rowHeight(restingHeight))
        // Opened again, it starts from the first, whose symbol the closed notch shows.
        .task(id: revealed) {
            guard !revealed, turnedTo != nil, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
            turn(nil)
        }
    }

    private func words(_ app: AppRow.Entry) -> some View {
        let h = restingHeight, edge = TimerLayout.buttonEdge(h)
        let baseline = AppRow.baseline(apps.map(\.name), restingHeight: h)
        let lineMiddle = baseline - (AppRow.font.ascender + AppRow.font.descender) / 2
        let spread = ((closedWidth ?? width) - width) / 2
        // The symbol slides out from beside the camera to before the name: down from the first line
        // to the closed notch's middle.
        let from = CGSize(
            width: bubbleCenter.map { $0 + width / 2 - edge - closedInk.width / 2 } ?? (closedEdge - edge - spread),
            height: h / 2 + closedDrop - lineMiddle)
        return AppRowWords(entry: app, width: width, camera: camera, restingHeight: h, among: apps.count, baseline: baseline, revealed: revealed) {
            symbol(app)
                .frame(width: app.ink.width, height: app.ink.height)
                .modifier(
                    GrowsOut(
                        out: revealed || closedWidth == nil && bubbleCenter == nil,
                        scale: closedInk.height / max(app.ink.height, 1), anchor: .leading, from: from)
                )
                .modifier(IslandReveal(hidden: !revealed))
        }
    }
}

/// The row's words: the symbol and the name in its color, and under them what the app's doing.
private struct AppRowWords<Symbol: View>: View {
    let entry: AppRow.Entry
    /// Of the whole row, and the camera's.
    let width: CGFloat
    let camera: CGFloat
    let restingHeight: CGFloat
    /// How many icons are at the other end.
    let among: Int
    let baseline: CGFloat
    let revealed: Bool
    @ViewBuilder let symbol: Symbol
    @Environment(\.hasCamera) private var hasCamera

    var body: some View {
        let h = restingHeight, edge = TimerLayout.buttonEdge(h)
        let icons = AppRow.icons(among, restingHeight: h) + TimerLayout.circleGap(h)
        let room = hasCamera ? (width - camera) / 2 - edge - LiveActivityView.cameraGap : width - edge * 2 - icons
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.name)
                .font(IslandType.title(h))
                .foregroundStyle(entry.color)
                .lineLimit(1)
                .truncationMode(.tail)
                // The name stops short of the camera, or of the icons.
                .frame(maxWidth: max(room - entry.ink.width - AppRow.gap, 0), alignment: .leading)
                .modifier(IslandReveal(hidden: !revealed))
                .padding(.leading, entry.ink.width + AppRow.gap)
                .overlay(alignment: .leading) { symbol }
            Text(entry.doing)
                .font(IslandType.title(h))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.top, RecordingLook.lineGap)
                .modifier(IslandReveal(hidden: !revealed))
        }
        .frame(width: max(width - edge * 2 - icons, 0), alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .firstBaseline(baseline)
        .padding(.leading, edge)
    }
}

/// Every app in the row, by its icon, side by side in the room beside the camera, as large as the
/// recordings' buttons. The one the words are for is lit; pressing another turns to it, as its name does
/// in macOS's own panel, and pressing the lit one brings its app forward, where what it's doing is
/// stopped. Their names in a row of their own under the words left the notch half empty (the user,
/// 2026-12-23: "i dislike where it is, too much wasted space"). More than three fade out at either end,
/// and the lit one goes to the middle, for those past it to be reached: two fingers on the notch are the
/// notch's own.
struct AppRowIcons: View {
    let apps: [AppRow.Entry]
    let shown: String
    let h: CGFloat
    let choose: (String) -> Void
    let open: () -> Void

    /// On the keyboard, as many as there are controls for.
    private static let order: [PlayerControl] = [.activityFirst, .activitySecond, .activityThird, .activityFourth]
    static func controls(among count: Int) -> [PlayerControl] { Array(order.prefix(count)) }

    var body: some View {
        // Half the room between them is each one's to press, at either end too.
        let gap = TimerLayout.circleGap(h)
        Group {
            if apps.count > AppRow.most {
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) { icons }
                        .scrollIndicators(.never)
                        .mask { AppRowFade() }
                        .onChange(of: shown) { withAnimation(IslandMotion.resize) { scroll.scrollTo(shown, anchor: .center) } }
                }
                .frame(width: AppRow.icons(apps.count, restingHeight: h) + gap, height: TimerLayout.content(h))
            } else {
                icons
            }
        }
        .padding(.horizontal, -gap / 2)
    }

    private var icons: some View {
        HStack(spacing: 0) {
            ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                AppRowButton(
                    app: app, h: h, lit: app.id == shown, among: apps.count > 1, control: Self.order.indices.contains(index) ? Self.order[index] : nil
                ) { app.id == shown ? open() : choose(app.id) }
            }
        }
    }
}

/// An app by its icon, among those in the row.
private struct AppRowButton: View {
    let app: AppRow.Entry
    let h: CGFloat
    /// The words are for it. Dim, it's one to turn to.
    let lit: Bool
    let among: Bool
    let control: PlayerControl?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let label = lit && app.opens ? String(localized: "Open \(app.name)") : app.name
        let side = TimerLayout.content(h), around = TimerLayout.circleGap(h) / 2
        let button = Button(action: action) {
            AppRowIcon(icon: app.icon, side: side, lit: lit, hovered: hovered)
                .padding(.horizontal, around)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandPress(highlight: false, contactSize: nil))
        .onHover { hovered = $0 }
        .notchControl()
        .accessibilityLabel(label)
        .accessibilityAddTraits(among && lit ? .isSelected : [])
        .help(label)
        Group {
            if let control {
                button.keyControl(
                    control, in: RoundedRectangle(cornerRadius: side * AppRowIcon.corner + 3, style: .continuous), outset: CGSize(width: 3 - around, height: 3),
                    spoken: label, action: action)
            } else {
                button
            }
        }
        .disabled(lit && !app.opens)
    }
}

/// An app's icon in the row: whole while the words are for it, or else dimmed, as one to turn to. The
/// square itself is this large, which is four fifths of its picture (see `AppControlIcon`).
private struct AppRowIcon: View {
    let icon: NSImage
    let side: CGFloat
    let lit: Bool
    let hovered: Bool

    /// How round the square is, of its side.
    static let corner: CGFloat = 0.225

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: side / 0.8, height: side / 0.8)
            .frame(width: side, height: side)
            .opacity(lit ? 1 : hovered ? 0.75 : 0.5)
            .animation(.easeOut(duration: 0.15), value: hovered)
    }
}

/// Fades the icons out at either end, where there are more than show.
private struct AppRowFade: View {
    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: AppRow.fade)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: AppRow.fade)
        }
    }
}
