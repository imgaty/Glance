//
//  MenuBarStillTests.swift
//  GlanceTests
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// The menu bar's Audio and Video pill found in a still of it, with nothing allowed, and what's behind
/// it made from the wallpaper. Drawn as macOS 27.4 drew them on 2026-12-24.
@Suite("Stills of the menu bar")
struct MenuBarStillTests {
    /// macOS's own colors for them, in sRGB, as read from the screen.
    static let indigo = CGColor(red: 109 / 255, green: 124 / 255, blue: 1, alpha: 1)
    static let blue = CGColor(red: 0, green: 132 / 255, blue: 1, alpha: 1)
    static let orange = CGColor(red: 1, green: 146 / 255, blue: 48 / 255, alpha: 1)
    static let green = CGColor(red: 48 / 255, green: 209 / 255, blue: 88 / 255, alpha: 1)

    /// A menu bar 800 points wide with what `draw` puts in it.
    static func still(tall: CGFloat = 30, scale: CGFloat = 2, _ draw: (CGContext) -> Void) throws -> MenuBarStill.Pixels {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: Int(800 * scale), height: Int(tall * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: scale, y: scale)
        draw(context)
        let image = try #require(context.makeImage())
        return try #require(MenuBarStill.Pixels(image, colors: space))
    }

    /// A pill 24 points tall in the middle of the menu bar, its symbol in the middle of it; dimmed as on a
    /// display that isn't in focus.
    static func pill(_ context: CGContext, at x: CGFloat, wide: CGFloat = 36, tall: CGFloat = 30, dimmed: Bool = false, _ color: CGColor?) {
        let frame = CGRect(x: x, y: (tall - 24) / 2, width: wide, height: 24)
        context.setFillColor(CGColor(gray: 0, alpha: dimmed ? 0.243 : 0.7))
        context.addPath(CGPath(roundedRect: frame, cornerWidth: 12, cornerHeight: 12, transform: nil))
        context.fillPath()
        guard let color else { return }
        context.setFillColor(color.copy(alpha: dimmed ? 0.35 : 1) ?? color)
        context.fillEllipse(in: frame.insetBy(dx: 9, dy: 5))
    }

    /// Status items in the menu bar's text color, 18 points wide and as far apart, up to its right end.
    static func items(_ context: CGContext, from x: CGFloat, tall: CGFloat = 30, white: CGFloat = 1) {
        context.setFillColor(CGColor(gray: white, alpha: 0.85))
        for x in stride(from: x, to: 780, by: 36) { context.fillEllipse(in: CGRect(x: x, y: tall / 2 - 8, width: 18, height: 16)) }
    }

    @Test("The share's pill is found where it's drawn, in either menu bar, in focus or not, with the status items after it")
    func share() throws {
        for tall: CGFloat in [30, 33] {
            for dimmed in [false, true] {
                for scale: CGFloat in [1, 2] {
                    let pixels = try Self.still(tall: tall, scale: scale) { context in
                        // The app's menus, the share, the apps that can control the Mac, and the status items.
                        Self.items(context, from: 760, tall: tall)
                        context.fill(CGRect(x: 20, y: 9, width: 200, height: 12))
                        Self.pill(context, at: 500, tall: tall, dimmed: dimmed, Self.indigo)
                        Self.pill(context, at: 552, wide: 49, tall: tall, dimmed: dimmed, Self.blue)
                        Self.items(context, from: 618, tall: tall)
                    }
                    let frame = CGRect(x: -1512, y: 458, width: 800, height: tall)
                    let bar = MenuBarStill.bar(in: pixels, at: frame)
                    let pill = try #require(bar.pill, "\(tall) tall, dimmed \(dimmed), at \(scale)")
                    #expect(pill.symbols == [SharingPillCover.screenSymbol])
                    #expect(pill.frame.minX == -1012 && pill.frame.width == 36)
                    #expect(abs(pill.frame.midY - frame.midY) <= 0.5 && abs(pill.frame.height - 24) <= 1)
                    #expect(bar.itemsStart == -960 && bar.frame == frame)
                }
            }
        }
    }

    @Test("The status items begin with another's pill, though a few after it may not be drawn")
    func hole() throws {
        for hole: CGFloat in [16, 98, 300] {
            let pixels = try Self.still { context in
                Self.pill(context, at: 200, Self.orange)
                Self.pill(context, at: 252, wide: 49, Self.blue)
                Self.items(context, from: 301 + hole)
            }
            let bar = MenuBarStill.bar(in: pixels, at: CGRect(x: 0, y: 0, width: 800, height: 30))
            #expect(bar.pill?.symbols == [SharingPillCover.microphoneSymbol] && bar.itemsStart == (hole < 160 ? 252 : 301 + hole))
        }
    }

    @Test("What it shows is told by its symbol's color; empty, it's fading; another's pill isn't it")
    func symbols() throws {
        func symbols(wide: CGFloat = 36, _ color: CGColor?) throws -> Set<String>? {
            MenuBarStill.bar(in: try Self.still { Self.pill($0, at: 500, wide: wide, color) }, at: CGRect(x: 0, y: 0, width: 800, height: 30)).pill?.symbols
        }
        #expect(try symbols(Self.indigo) == [SharingPillCover.screenSymbol])
        #expect(try symbols(Self.orange) == [SharingPillCover.microphoneSymbol])
        #expect(try symbols(Self.green) == ["video.fill"])
        #expect(try symbols(nil) == [])
        // The apps that can control the Mac, and a timer of Clock's, its time beside its symbol.
        #expect(try symbols(wide: 49, Self.blue) == nil)
        #expect(try symbols(wide: 92, Self.orange) == nil)
        #expect(try symbols(wide: 92, nil) == nil)
    }

    @Test("An icon on a black square, a white pill or an icon alone is no pill")
    func icons() throws {
        let pixels = try Self.still { context in
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.addPath(CGPath(roundedRect: CGRect(x: 100, y: 4, width: 22, height: 22), cornerWidth: 5, cornerHeight: 5, transform: nil))
            context.addPath(CGPath(roundedRect: CGRect(x: 200, y: 3, width: 36, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil))
            context.fillPath()
            context.setFillColor(CGColor(gray: 1, alpha: 0.7))
            context.addPath(CGPath(roundedRect: CGRect(x: 300, y: 3, width: 36, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil))
            context.fillPath()
            context.setFillColor(CGColor(gray: 0, alpha: 0.7))
            context.addPath(CGPath(roundedRect: CGRect(x: 400, y: 3, width: 36, height: 24), cornerWidth: 3, cornerHeight: 3, transform: nil))
            context.fillPath()
            context.setFillColor(Self.indigo)
            context.fillEllipse(in: CGRect(x: 500, y: 7, width: 20, height: 16))
        }
        #expect(MenuBarStill.capsules(in: pixels, scale: 2).isEmpty)
        #expect(MenuBarStill.bar(in: pixels, at: CGRect(x: 0, y: 0, width: 800, height: 30)).pill == nil)
    }
}
