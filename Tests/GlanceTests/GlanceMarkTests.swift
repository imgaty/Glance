//
//  GlanceMarkTests.swift
//  GlanceTests
//
//  Created by Gaty on 16/11/2026.
//

import AppKit
import Testing

@testable import Glance

/// The logo drawn in the app is the app icon's mark, and stays drawable at the menu bar's size.
@Suite("Glance mark")
struct GlanceMarkTests {
    private static let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/AppIcon.icon/Assets")

    @Test("The app icon's frame and panel are the mark at the icon's measures", arguments: ["screen", "panel"])
    @MainActor
    func iconLayersMatch(layer: String) throws {
        // The panel's fade aside: only the shapes are compared.
        let svg = try String(contentsOf: Self.assets.appendingPathComponent("\(layer).svg"), encoding: .utf8)
            .replacingOccurrences(of: "url(#p)", with: "#fff")
        let icon = try #require(NSImage(data: Data(svg.utf8)))
        let drawn = Self.coverage { context in
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            icon.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
            NSGraphicsContext.current = nil
        }
        let mark = GlanceMark.icon
        let built = Self.coverage { context in
            context.translateBy(x: 0, y: 1024)
            context.scaleBy(x: 1, y: -1)
            context.translateBy(x: (1024 - GlanceMark.side) / 2, y: (1024 - GlanceMark.side) / 2)
            context.addPath(layer == "screen" ? mark.framePath : mark.panelPath)
            context.fillPath(using: layer == "screen" ? .evenOdd : .winding)
        }
        let differing = zip(drawn, built).filter { ($0 > 127) != ($1 > 127) }.count
        #expect(drawn.filter { $0 > 127 }.count > 10_000)
        #expect(differing <= 20)
    }

    @Test("The icon's panel fades as the logo's does")
    func iconFade() throws {
        let svg = try String(contentsOf: Self.assets.appendingPathComponent("panel.svg"), encoding: .utf8)
        #expect(svg.contains("stop-opacity=\"\(GlanceMark.fade.top)\""))
        #expect(svg.contains("stop-opacity=\"\(GlanceMark.fade.bottom)\""))
    }

    @Test("Frame and gap keep their widths along the sides and round the corners, in the icon and the menu bar")
    func evenLines() {
        let side = GlanceMark.side
        for mark in [GlanceMark.icon, .menuBar] {
            let (framePath, panelPath, inset) = (mark.framePath, mark.panelPath, mark.frame + mark.gap)
            let frame = framePath.boundingBoxOfPath
            #expect(isClose(frame.minX, 0, tolerance: 0.01) && isClose(frame.maxX, side, tolerance: 0.01))
            #expect(isClose(frame.minY, 0, tolerance: 0.01) && isClose(frame.maxY, side, tolerance: 0.01))
            let panel = panelPath.boundingBoxOfPath
            #expect(isClose(panel.minX, inset, tolerance: 0.01) && isClose(panel.maxX, side - inset, tolerance: 0.01))
            #expect(isClose(panel.maxY, side - inset, tolerance: 0.01))
            // From the lower left corner toward the middle: into the frame, out of it, and into the panel.
            let edge = Self.along(0) { framePath.contains($0, using: .evenOdd) }
            let opening = Self.along(edge) { !framePath.contains($0, using: .evenOdd) }
            let panelEdge = Self.along(opening) { panelPath.contains($0) }
            #expect(isClose(opening - edge, mark.frame, tolerance: 0.2))
            #expect(isClose(panelEdge - opening, mark.gap, tolerance: 0.2))
            // Down through the notch, and through the panel's shoulder beside it, where the frame already bends down.
            let notch = Self.first(from: 0) { !framePath.contains(CGPoint(x: side / 2, y: $0), using: .evenOdd) }
            let under = Self.first(from: notch) { panelPath.contains(CGPoint(x: side / 2, y: $0)) }
            #expect(isClose(notch, mark.frame + mark.notch.height, tolerance: 0.2) && isClose(under - notch, mark.gap, tolerance: 0.2))
            #expect(panel.minY >= inset && panel.minY < inset + mark.gap / 4)
        }
    }

    @Test("The mark's corners reach the largest circle of Apple's icon grid")
    func onTheGrid() {
        let framePath = GlanceMark.icon.framePath
        let corner = Self.along(0) { framePath.contains($0, using: .evenOdd) }
        #expect(isClose(GlanceMark.side / 2 * 2.squareRoot() - corner, 409, tolerance: 1))
    }

    @Test("The menu bar's logo is 16 points across, a template, and sharp on a Retina display")
    @MainActor
    func menuBarImage() {
        #expect(GlanceLogo.menuBar.size == NSSize(width: 16, height: 16))
        #expect(GlanceLogo.menuBar.isTemplate)
        let mark = GlanceMark.menuBar
        for measure in [mark.frame, mark.gap, mark.notch.width, mark.notch.height] {
            let pixels = measure * 32 / GlanceMark.side
            #expect(isClose(pixels, pixels.rounded(), tolerance: 0.001))
        }
        #expect(isClose(mark.frame * 16 / GlanceMark.side, 1.5) && isClose(mark.gap * 16 / GlanceMark.side, 1))
    }

    /// How far from the mark's lower left corner, straight toward its middle, `found` is first true, from `start` on.
    private static func along(_ start: CGFloat, until found: (CGPoint) -> Bool) -> CGFloat {
        let diagonal = 0.5.squareRoot()
        return first(from: start) { found(CGPoint(x: $0 * diagonal, y: GlanceMark.side - $0 * diagonal)) }
    }

    private static func first(from start: CGFloat, _ found: (CGFloat) -> Bool) -> CGFloat {
        stride(from: start, to: GlanceMark.side / 2, by: 0.05).first(where: found) ?? .infinity
    }

    /// Each pixel's alpha, 0 to 255, of what `draw` fills on a 1,024 square.
    private static func coverage(_ draw: (CGContext) -> Void) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: 1024 * 1024 * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 1024 * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            draw(context)
        }
        return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
    }
}
