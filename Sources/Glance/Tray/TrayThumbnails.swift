//
//  TrayThumbnails.swift
//  Glance
//
//  Created by Gaty on 12/10/2026.
//

import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Pictures of what's in the tray, as Finder draws them: a file's contents where Quick Look can
/// show them, its icon otherwise; a copied picture, shrunk; copied text, the page a text file of it
/// is. Asked for as Finder asks, in Quick Look's icon mode, they come with Finder's own edge, rounded
/// corners and shadow, placed in a square as Finder places them. Made once each and kept.
@MainActor
enum TrayThumbnails {
    private static let cache = NSCache<NSString, NSArray>()

    /// As many of a group's files as are drawn, as in Finder's stacks.
    static let most = 3

    /// Already made, for drawing at once and for dragging: an item's one picture, or one for each of
    /// a group's first files.
    static func cached(_ item: TrayItem) -> [NSImage]? {
        cache.object(forKey: item.id.uuidString as NSString) as? [NSImage]
    }

    static func images(for item: TrayItem, in tray: Tray, side: CGFloat) async -> [NSImage] {
        if let images = cached(item) { return images }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let files: [URL]
        switch item.kind {
        case .files: files = Array(tray.urls(of: item).prefix(most))
        // The picture, or the plain words, always the first of what's kept of a text.
        case .image, .text: files = item.files.prefix(1).map { tray.file($0, of: item) }
        case .link:
            let page = [fitted(webPage, side: side, scale: scale)]
            cache.setObject(page as NSArray, forKey: item.id.uuidString as NSString)
            return page
        }
        var images: [NSImage] = [], isComplete = true
        for file in files {
            // A text's words are kept without an extension that says what they are.
            if let image = await picture(of: file, as: item.kind == .text ? .utf8PlainText : nil, side: side, scale: scale) {
                images.append(image)
            } else {
                // Quick Look had no answer: the file's icon for now, asked for again next time.
                images.append(NSWorkspace.shared.icon(forFile: file.path))
                isComplete = false
            }
        }
        if isComplete, !images.isEmpty { cache.setObject(images as NSArray, forKey: item.id.uuidString as NSString) }
        return images
    }

    // MARK: Icons

    /// A link, as Finder shows one kept as a file.
    static let webPage = NSWorkspace.shared.icon(for: UTType("com.apple.web-internet-location") ?? .url)

    /// Before there's a picture: the icon of the kind of thing it is.
    static func icon(of item: TrayItem, at index: Int = 0) -> NSImage {
        switch item.kind {
        case .link: webPage
        case .text: NSWorkspace.shared.icon(for: .plainText)
        case .image: icon(named: item.files.first ?? "")
        case .files: icon(named: item.names.indices.contains(index) ? item.names[index] : "")
        }
    }

    private static func icon(named name: String) -> NSImage {
        let type = UTType(filenameExtension: (name as NSString).pathExtension)
        return type.map { $0.isDynamic ? unknown(name) : NSWorkspace.shared.icon(for: $0) } ?? unknown(name)
    }

    /// A file of no kind macOS knows: a page with a question mark, and its extension if it has one.
    private static func unknown(_ name: String) -> NSImage {
        let ext = (name as NSString).pathExtension
        return NSWorkspace.shared.icon(for: (ext.isEmpty ? nil : UTType(filenameExtension: ext, conformingTo: .item)) ?? .item)
    }

    // MARK: Making one

    /// The picture: the file's contents in a square of this side, or its icon. It's what its name says
    /// it is, unless given.
    private static func picture(of file: URL, as type: UTType? = nil, side: CGFloat, scale: CGFloat) async -> NSImage? {
        let values = try? file.resourceValues(forKeys: [.isAliasFileKey, .contentTypeKey])
        if values?.isAliasFile == true { return fitted(alias(file, side: side * 2), side: side, scale: scale) }
        // An icon someone gave the file shows instead of what's in it.
        if hasOwnIcon(file) { return fitted(NSWorkspace.shared.icon(forFile: file.path), side: side, scale: scale) }
        let request = QLThumbnailGenerator.Request(
            fileAt: file, size: CGSize(width: side, height: side), scale: scale, representationTypes: .all)
        request.iconMode = true
        if let type { request.contentType = type }
        guard let drawn = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        guard drawn.type == .icon else { return drawn.nsImage }
        let isKnown = (type ?? values?.contentType).map { $0 != .data && !$0.isDynamic } ?? true
        return fitted(isKnown ? drawn.nsImage : unknown(file.lastPathComponent), side: side, scale: scale)
    }

    /// An icon at this size, shrunk from its drawing for twice the size, as Finder shrinks it: the
    /// edges SwiftUI gives the same one, shrinking it as it draws, aren't as clean.
    private static func fitted(_ icon: NSImage, side: CGFloat, scale: CGFloat) -> NSImage {
        var large = CGRect(x: 0, y: 0, width: side * 2, height: side * 2)
        let pixels = Int((side * scale).rounded())
        guard
            let image = icon.cgImage(forProposedRect: &large, context: nil, hints: [.ctm: AffineTransform(scale: scale) as NSAffineTransform]),
            let space = image.colorSpace.flatMap({ $0.model == .rgb ? $0 : nil }) ?? CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return icon }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return context.makeImage().map { NSImage(cgImage: $0, size: CGSize(width: side, height: side)) } ?? icon
    }

    /// An alias: the icon of what it leads to, with the system's arrow in its bottom left corner, at
    /// the size and place Finder draws it. An app's, the system draws whole.
    private static func alias(_ file: URL, side: CGFloat) -> NSImage {
        let whole = NSWorkspace.shared.icon(forFile: file.path)
        guard let original = try? URL(resolvingAliasFileAt: file, options: [.withoutUI, .withoutMounting]),
            let kind = (try? original.resourceValues(forKeys: [.contentTypeKey]))?.contentType, !kind.conforms(to: .application),
            let arrow = UTType(tag: "abdg", tagClass: UTTagClass(rawValue: "com.apple.ostype"), conformingTo: nil)
        else { return whole }
        let icon = NSWorkspace.shared.icon(forFile: original.path), badge = NSWorkspace.shared.icon(for: arrow)
        return NSImage(size: CGSize(width: side, height: side), flipped: false) { square in
            icon.draw(in: square)
            // By the page's edge, on a document's narrower icon.
            badge.draw(in: CGRect(x: kind.conforms(to: .directory) ? 0 : side * 0.07, y: 0, width: side * 0.295, height: side * 0.295))
            return true
        }
    }

    /// Whether the file was given an icon of its own, as in its Get Info window: a mark in what
    /// Finder keeps of it.
    private static func hasOwnIcon(_ file: URL) -> Bool {
        var info = [UInt8](repeating: 0, count: 32)
        guard getxattr(file.path, XATTR_FINDERINFO_NAME, &info, info.count, 0, 0) == info.count else { return false }
        return info[8] & 0x04 != 0
    }
}
