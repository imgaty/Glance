//
//  TrayItemPicture.swift
//  Glance
//
//  Created by Gaty on 12/10/2026.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// An item's icon, as Finder shows it: a picture or a document is Quick Look's picture of what's in
/// it, with Finder's edge, corners and shadow; anything else, its icon (see `TrayThumbnails`). Copied
/// text is the page a text file of it would be, and a link, a web page's file. Several files kept
/// together are a stack.
struct TrayItemPicture: View {
    let item: TrayItem
    let tray: Tray
    let side: CGFloat
    @State private var images: [NSImage]?

    /// Drawn at once from what's already made, so nothing flickers in.
    init(item: TrayItem, tray: Tray, side: CGFloat) {
        self.item = item
        self.tray = tray
        self.side = side
        _images = State(initialValue: TrayThumbnails.cached(item))
    }

    var body: some View {
        let count = item.kind == .files ? min(max(item.names.count, 1), TrayThumbnails.most) : 1
        ZStack {
            // The first in front.
            ForEach((0..<count).reversed(), id: \.self) { index in
                let place = FileStack.place(of: index, among: count, seed: item.id)
                Image(nsImage: image(at: index)).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .scaleEffect(place.scale)
                    .rotationEffect(.degrees(place.angle))
            }
        }
        .frame(width: side, height: side)
        .task(id: item.id) {
            images = TrayThumbnails.cached(item)
            if images == nil { images = await TrayThumbnails.images(for: item, in: tray, side: 64) }
        }
    }

    private func image(at index: Int) -> NSImage {
        if let images, images.indices.contains(index) { return images[index] }
        return TrayThumbnails.icon(of: item, at: index)
    }

    // MARK: Names

    /// What the item is called, under its tile: a file's name, a text's first line, a link's site,
    /// and on a second line, where on the site it goes, so two links to one site can be told apart.
    static func title(of item: TrayItem) -> String {
        switch item.kind {
        case .files: item.title
        case .image: item.origin == .screenshot ? String(localized: "Screenshot") : String(localized: "Image")
        case .link:
            item.text.flatMap(URLComponents.init(string:)).map { link in
                let path = link.path.split(separator: "/").joined(separator: "/")
                return path.isEmpty ? item.title : item.title + "\n" + (path.removingPercentEncoding ?? path)
            } ?? item.title
        case .text:
            (item.text ?? "").split(whereSeparator: \.isNewline).first.map {
                String($0.trimmingCharacters(in: .whitespaces).prefix(48))
            } ?? String(localized: "Text")
        }
    }

    /// Where it came from and when, as a notification says: copied from an app, a screenshot, or,
    /// for a dropped file, the folder it's in.
    static func detail(of item: TrayItem, in tray: Tray) -> String {
        // As Notification Center says it: "now", "2m ago".
        let when = item.added.formatted(.relative(presentation: .named, unitsStyle: .narrow))
        let count = item.kind == .files && item.names.count > 1 ? String(localized: "\(item.names.count) Items") + " · " : ""
        return (item.keptCopy ? String(localized: "Kept") + " · " : "") + count + source(of: item, in: tray) + " · " + when
    }

    private static func source(of item: TrayItem, in tray: Tray) -> String {
        switch item.origin {
        case .copied:
            return item.app.flatMap(InstalledApps.name).map { String(localized: "Copied from \($0)") } ?? String(localized: "Copied")
        case .screenshot:
            let isMovie = item.names.first.flatMap { UTType(filenameExtension: ($0 as NSString).pathExtension) }?.conforms(to: .movie) == true
            return isMovie ? String(localized: "Screen Recording") : String(localized: "Screenshot")
        case .dropped:
            // As last looked, away from the notch (see Tray.checkFiles): never looked for here, as
            // the tray is drawn.
            return tray.folders[item.id].map { String(localized: "In \($0)") } ?? String(localized: "Dropped")
        }
    }
}

/// Files stacked as Finder stacks them on the desktop: the first three, each turned about its middle.
/// The one at the back is whole and the ones before it a little smaller, the front one straight and
/// the others turned 5 to 10 degrees, one each way.
enum FileStack {
    /// How large the file at `index` is and how far it's turned, clockwise, the front one being 0.
    /// Finder picks the angles at random; here they come from the item, so it's drawn the same each
    /// time.
    static func place(of index: Int, among count: Int, seed: UUID) -> (scale: CGFloat, angle: Double) {
        let scale = index == count - 1 ? 1 : index == 0 ? 0.85 : 0.94
        guard index > 0 else { return (scale, 0) }
        let turn = 5 + 5 * Double(index == 1 ? seed.uuid.0 : seed.uuid.1) / 255
        return (scale, index == 1 ? -turn : turn)
    }
}
