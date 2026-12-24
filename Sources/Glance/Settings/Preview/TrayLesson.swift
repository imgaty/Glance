//
//  TrayLesson.swift
//  Glance
//
//  Created by Gaty on 22/12/2026.
//

import AppKit
import SwiftUI

/// What each of the tray's settings does, played in the picture while the pointer is on its row (the user,
/// 2026-12-22: "i like that when i hover a setting the preview changes, so add that to all settings").
enum TrayLesson: Hashable {
    /// Something dragged to the notch and dropped in it.
    case drop
    /// Copied, a text and then a link.
    case copies
    case screenshots
    /// What was copied, once its time is up, goes; what was dropped stays.
    case keepTime
    case dragOut
    /// A copy in this app, or the first of those listed, that doesn't join, and one in another that does.
    case ignored(String?)
    case clear
    /// Sent from the Share menu.
    case share

    /// Password managers' copies are never kept, listed or not.
    static let alwaysIgnored = "com.apple.Passwords"
}

extension NotchDemoScene {
    /// Round after round, what one of the tray's settings does. The tray is whole again once it's over.
    func play(_ lesson: TrayLesson) async {
        if lesson == .drop { return await dropInTray() }
        // The scene before this one puts back what it took out first.
        guard let tray = demoTray, await wait(0.35) else { return }
        let all = Tray.demoItems, copies = all.filter { $0.origin == .copied }, dropped = all.filter { $0.origin != .copied }
        defer {
            tip = nil
            carried = nil
            copying = false
            pressing = false
            shot = nil
            shotLeaves = false
            withAnimation(.easeOut(duration: 0.2)) { prop = nil }
            tray.picture(all)
        }
        /// What's in the tray as each round begins.
        let first =
            switch lesson {
            case .copies, .ignored: dropped
            case .share: Array(all.dropFirst())
            default: all
            }
        tray.picture(first)
        if model.trayScroll != 0 { withAnimation(.smooth(duration: 0.3)) { model.trayScroll = 0 } }
        guard await open(on: .tray) else { return }
        while !over {
            switch lesson {
            case .drop: return
            case .copies:
                var kept = dropped
                for copy in copies {
                    guard
                        await press(
                            ["⌘", "C"], in: copy.app,
                            then: {
                                kept.insert(copy, at: 0)
                                tray.picture(kept)
                            }), await wait(1.3)
                    else { return }
                }
            case .ignored(let app):
                let ignored = app ?? UserDefaults.standard.string(forKey: Preferences.trayIgnoredApps)?.split(separator: ",").first.map(String.init) ?? TrayLesson.alwaysIgnored
                guard await press(["⌘", "C"], in: ignored, refused: true, then: {}), await wait(1.5) else { return }
                if let copy = copies.first(where: { $0.app != ignored }) {
                    guard await press(["⌘", "C"], in: copy.app, then: { tray.picture([copy] + dropped) }), await wait(1.6) else { return }
                }
            case .screenshots:
                guard let taken = Self.screenshot(of: preview.top, in: tray) else { return }
                guard await press(["⇧", "⌘", "3"], then: {}), await wait(0.2) else { return }
                // As macOS shows one: its thumbnail in the corner for a while, and then the file.
                withAnimation(.easeOut(duration: 0.2)) { shot = taken.picture }
                guard await wait(1.5) else { return }
                withAnimation(.easeIn(duration: 0.3)) { shotLeaves = true }
                guard await wait(0.25) else { return }
                tray.picture([taken.item] + all)
                guard await wait(0.3) else { return }
                (shot, shotLeaves) = (nil, false)
                guard await wait(1.6) else { return }
            case .keepTime:
                guard await wait(0.4) else { return }
                withAnimation(.smooth(duration: 0.25)) { prop = DemoProp(kind: .time(ClipboardKeep.current.title)) }
                guard await wait(DemoClock.turns + 0.2) else { return }
                tray.picture(dropped)
                guard await wait(2) else { return }
            case .dragOut:
                guard let file = dropped.first else { return }
                guard await dragOut(file, of: tray), await wait(1.8) else { return }
            case .clear:
                guard await wait(0.6) else { return }
                tray.picture([])
                guard await wait(2.2) else { return }
            case .share:
                guard await showProp(DemoProp(kind: .share), then: { tray.picture(all) }), await wait(1.8) else { return }
            }
            // As it was, for the next.
            withAnimation(.easeOut(duration: 0.2)) { prop = nil }
            guard await wait(0.4) else { return }
            tray.picture(first)
            guard await wait(1) else { return }
        }
    }

    /// The pointer takes a file from the tray and out of the picture with it, to another app; let go
    /// there, it stays in the tray, or leaves it, as chosen.
    private func dragOut(_ file: TrayItem, of tray: Tray) async -> Bool {
        carried = nil
        let place = trayPlace(of: file, in: tray)
        let hand = CGPoint(x: place.x + 8 * here.scale, y: place.y + 10 * here.scale)
        guard await glide(HandMove(from: CGPoint(x: hand.x + (rightToLeft ? -70 : 70), y: now.size.height + 24), to: hand), over: 0.9), await wait(0.2) else { return false }
        pressing = true
        tray.choose(file.id)
        guard await wait(0.22) else { return false }
        carried = file
        let away = CGPoint(x: hand.x + (rightToLeft ? -90 : 90) * here.scale, y: now.size.height + Shelf.icon * here.scale + 30)
        guard await glide(HandMove(from: hand, to: away, corrects: false), over: 1.15) else { return false }
        tip = nil
        carried = nil
        pressing = false
        tray.picture(tray.items.filter { $0.id != file.id || TrayDragOut.current == .keep })
        return true
    }

    /// The middle of an item's picture in the tray's row.
    private func trayPlace(of item: TrayItem, in tray: Tray) -> CGPoint {
        let before = carried
        carried = item
        defer { carried = before }
        return trayPlaces.item
    }

    /// Keys come up under the notch, with the app they're pressed in, if it matters which, and go down
    /// together; what they do follows. `refused`: it does nothing there.
    func press(_ keys: [String], in app: String? = nil, refused: Bool = false, then act: () -> Void) async -> Bool {
        await showProp(DemoProp(kind: .keys(keys), app: app), refused: refused, then: act)
    }

    private func showProp(_ shown: DemoProp, refused: Bool = false, then act: () -> Void) async -> Bool {
        withAnimation(.smooth(duration: 0.25)) { prop = shown }
        guard await wait(0.65) else { return false }
        withAnimation(.easeOut(duration: 0.08)) { prop?.pressed = true }
        guard await wait(0.12) else { return false }
        act()
        guard await wait(0.1) else { return false }
        withAnimation(.easeOut(duration: 0.16)) { prop?.pressed = false }
        if refused { withAnimation(.smooth(duration: 0.2)) { prop?.refused = true } }
        return true
    }

    /// The screen pictured, as a screenshot of it, and the tray's own of it: made once for each display.
    private static func screenshot(of top: ScreenTop, in tray: Tray) -> (item: TrayItem, picture: NSImage)? {
        let key = top.screen?.notchID ?? ""
        if let taken = screenshots[key] { return taken }
        let size = CGSize(width: top.size.width, height: top.size.height + top.edge)
        let screen = ScreenPicture(top: top, size: size, live: false) { ApplePage.Still() } notch: { EmptyView() }
            .offset(y: -top.edge)
            .frame(width: top.size.width, height: top.size.height, alignment: .top)
            .clipped()
        let renderer = ImageRenderer(content: screen)
        renderer.scale = 480 / max(top.size.width, 1)
        guard let image = renderer.cgImage, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return nil }
        let pasteboard = NSPasteboard(name: .init("dev.vibe.Glance.tour.screenshot"))
        pasteboard.clearContents()
        pasteboard.setData(data, forType: .png)
        defer { pasteboard.releaseGlobally() }
        guard var capture = TrayCapture.make(from: pasteboard, kept: false) else { return nil }
        capture.item.source = .screenshot
        let before = tray.items
        tray.add(capture)
        guard let item = tray.items.first, item.origin == .screenshot else { return nil }
        tray.picture(before)
        // Its picture's ready by the time it joins.
        Task { _ = await TrayThumbnails.images(for: item, in: tray, side: Shelf.icon) }
        screenshots[key] = (item, NSImage(cgImage: image, size: top.size))
        return screenshots[key]
    }

    private static var screenshots: [String: (item: TrayItem, picture: NSImage)] = [:]
}

// MARK: - What shows beside the pointer

/// What a scene shows under the notch, besides the pointer.
struct DemoProp: Equatable {
    enum Kind: Equatable {
        /// Keys pressed together, by what's on them.
        case keys([String])
        /// How long something takes, as its setting has it.
        case time(String)
        case share, playing
    }

    let kind: Kind
    /// The app it happens in, by its icon.
    var app: String?
    var pressed = false
    /// What it asks for doesn't happen there.
    var refused = false
}

struct DemoPropView: View {
    let prop: DemoProp

    var body: some View {
        HStack(spacing: 10) {
            if let app = prop.app {
                Image(nsImage: NSWorkspace.shared.icon(forApp: app) ?? NSWorkspace.shared.icon(for: .applicationBundle))
                    .resizable()
                    .frame(width: 38, height: 38)
                    .overlay(alignment: .bottomTrailing) {
                        if prop.refused {
                            Image(systemName: "nosign")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 18, height: 18)
                                .background(.red, in: Circle())
                                .offset(x: 3, y: 2)
                                .transition(.opacity.combined(with: .scale(scale: 0.6)))
                        }
                    }
                    .id(app)
                    .transition(.opacity)
            }
            switch prop.kind {
            case .keys(let keys):
                HStack(spacing: 5) {
                    ForEach(keys, id: \.self) { Keycap(pressed: prop.pressed, width: $0.count > 1 ? CGFloat($0.count) * 9 + 22 : nil, label: Text(verbatim: $0)) }
                }
            case .share: Keycap(pressed: prop.pressed, label: Image(systemName: "square.and.arrow.up").offset(y: -1))
            case .playing: Keycap(pressed: prop.pressed, label: Image(systemName: "play.fill"))
            case .time(let words):
                HStack(spacing: 7) {
                    DemoClock()
                    Text(words)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .padding(.leading, 9)
                .padding(.trailing, 13)
                .frame(height: Keycap<Text>.side)
                .background(Keycap<Text>.black, in: Capsule())
                .overlay { Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
            }
        }
    }
}

/// A key of the Mac's own keyboard: black, with what's on it in white.
private struct Keycap<Label: View>: View {
    let pressed: Bool
    var width: CGFloat?
    let label: Label

    static var side: CGFloat { 34 }
    static var black: Color { Color(white: 0.11) }

    var body: some View {
        label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: width ?? Self.side, height: Self.side)
            .background(Self.black, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 0.5) }
            .shadow(color: .black.opacity(pressed ? 0.25 : 0.35), radius: pressed ? 1.5 : 5, y: pressed ? 0.5 : 2)
            .scaleEffect(pressed ? 0.93 : 1)
            .brightness(pressed ? 0.12 : 0)
    }
}

/// A clock whose hands go round as time goes by.
struct DemoClock: View {
    /// How long they take, in seconds.
    static let turns = 1.3
    @State private var turned = false

    var body: some View {
        ZStack {
            Circle().strokeBorder(.white, lineWidth: 1.5)
            Capsule().fill(.white).frame(width: 1.5, height: 5.5).offset(y: -2.2).rotationEffect(.degrees(turned ? 1080 : 0))
            Capsule().fill(.white).frame(width: 1.5, height: 4).offset(y: -1.5).rotationEffect(.degrees(turned ? 210 : 120))
        }
        .frame(width: 15, height: 15)
        .onAppear { withAnimation(.easeInOut(duration: Self.turns)) { turned = true } }
    }
}

/// A new screenshot, as macOS shows it in the screen's corner until it's saved.
struct ScreenshotThumbnail: View {
    let image: NSImage

    static let size = CGSize(width: 76, height: 48)
    /// Its middle, in from the corner.
    static let inset = CGSize(width: size.width / 2 + 9, height: size.height / 2 + 7)

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: Self.size.width, height: Self.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1.5) }
            .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
    }
}
