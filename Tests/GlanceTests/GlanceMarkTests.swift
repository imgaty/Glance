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
        let (fade, span, inset) = (GlanceMark.fade, GlanceMark.icon.panelSpan, (1024 - GlanceMark.side) / 2)
        #expect(svg.contains("y1=\"\(span.lowerBound + inset)\" x2=\"512\" y2=\"\(span.upperBound + inset)\""))
        let stops = svg.matches(of: #/offset="([\d.]+)" stop-color="#fff" stop-opacity="([\d.]+)"/#)
            .map { [Double($0.output.1), Double($0.output.2)] }
        #expect(stops == [[0, fade.top], [fade.by, fade.bottom], [1, fade.bottom]].map { $0.map(Double.init) })
    }

    @Test("The panel is darkest at its top on a dark bar and on a light one, and in a picture of either")
    @MainActor
    func fadeFollowsTheBar() throws {
        // The same picture each time, as the menu bar keeps it.
        let icon = StatusIcon.image(symbol: GlanceLogo.menuBar)
        for (look, light) in [(NSAppearance.Name.darkAqua, false), (.aqua, true), (.vibrantDark, false), (.vibrantLight, true)] {
            let appearance = try #require(NSAppearance(named: look))
            for (image, black) in [(icon, light), (GlanceLogo.onLight, true), (GlanceLogo.onDark, false)] {
                let (top, bottom) = try Self.panelEnds(of: image, in: appearance)
                // White is darkest where it's faint, black where it's solid.
                #expect(black ? top > bottom + 0.3 : bottom > top + 0.3)
            }
        }
    }

    @Test("Frame and gap are equally wide along the sides, round the corners and through the notch, in the icon and the menu bar")
    func evenLines() {
        let (side, line) = (GlanceMark.side, GlanceMark.line)
        for mark in [GlanceMark.icon, .menuBar] {
            let (framePath, panelPath) = (mark.framePath, mark.panelPath)
            let frame = framePath.boundingBoxOfPath
            #expect(isClose(frame.minX, 0, tolerance: 0.01) && isClose(frame.maxX, side, tolerance: 0.01))
            #expect(isClose(frame.minY, 0, tolerance: 0.01) && isClose(frame.maxY, side, tolerance: 0.01))
            let panel = panelPath.boundingBoxOfPath
            #expect(isClose(panel.minX, 2 * line, tolerance: 0.01) && isClose(panel.maxX, side - 2 * line, tolerance: 0.01))
            #expect(isClose(panel.maxY, side - 2 * line, tolerance: 0.01))
            // From the lower left corner toward the middle: into the frame, out of it, and into the panel.
            let edge = Self.along(0) { framePath.contains($0, using: .evenOdd) }
            let opening = Self.along(edge) { !framePath.contains($0, using: .evenOdd) }
            let panelEdge = Self.along(opening) { panelPath.contains($0) }
            #expect(isClose(opening - edge, line, tolerance: 0.2))
            #expect(isClose(panelEdge - opening, line, tolerance: 0.2))
            // Down through the notch, and through the panel's shoulder beside it, where the frame already bends down.
            let notch = Self.first(from: 0) { !framePath.contains(CGPoint(x: side / 2, y: $0), using: .evenOdd) }
            let under = Self.first(from: notch) { panelPath.contains(CGPoint(x: side / 2, y: $0)) }
            #expect(isClose(notch, line + GlanceMark.hang, tolerance: 0.2) && isClose(under - notch, line, tolerance: 0.2))
            #expect(panel.minY >= 2 * line - GlanceMark.nearer.top - 0.01 && panel.minY < 2 * line + line / 4)
        }
    }

    @Test("The gap is as wide as the frame all the way round, to a fiftieth of it, and to a tenth beside the notch")
    func evenGap() throws {
        let line = GlanceMark.line
        for mark in [GlanceMark.icon, .menuBar] {
            let frame = Self.lines(of: mark.framePath), panels = Self.lines(of: mark.panelPath)
            // The frame's two lines and the panel's one, with nothing left over from cutting them out.
            #expect(frame.count == 2 && panels.count == 1)
            // The frame's inner line starts further in than its outer one.
            let sorted = frame.sorted { ($0.map(\.x).min() ?? 0) < ($1.map(\.x).min() ?? 0) }
            let edge = try #require(sorted.first), opening = try #require(sorted.last), panel = try #require(panels.first)
            #expect(edge.count > 300 && opening.count > 300 && panel.count > 300)
            for (points, other, beside) in [(opening, panel, true), (panel, opening, true), (edge, opening, false), (opening, edge, false)] {
                /// How far the gap is from the frame's width at the worst of these points.
                func off(_ checked: (CGPoint) -> Bool) -> CGFloat {
                    points.filter(checked).map { point in
                        abs((other.map { hypot($0.x - point.x, $0.y - point.y) }.min() ?? 0) - line)
                    }.max() ?? .infinity
                }
                // At the top the frame is as thick as the notch hangs.
                #expect(!beside || off { $0.y < 4 * line } <= line / 10)
                #expect(off { $0.y >= 4 * line } <= line / 50)
            }
        }
    }

    @Test("The mark's corners reach the largest circle of Apple's icon grid")
    func onTheGrid() {
        let framePath = GlanceMark.icon.framePath
        let corner = Self.along(0) { framePath.contains($0, using: .evenOdd) }
        #expect(isClose(GlanceMark.side / 2 * 2.squareRoot() - corner, 409, tolerance: 1))
    }

    @Test("The menu bar's logo is 16 points across, a template, and its panel and notch are sharp on a Retina display")
    @MainActor
    func menuBarImage() {
        #expect(GlanceLogo.menuBar.size == NSSize(width: 16, height: 16))
        #expect(GlanceLogo.menuBar.isTemplate)
        let pixels: [(measure: CGFloat, wanted: CGFloat)] = [
            (GlanceMark.line, 2.5), (2 * GlanceMark.line, 5), (GlanceMark.hang, 3), (GlanceMark.menuBar.notch, 10),
        ]
        for (measure, wanted) in pixels {
            #expect(isClose(measure * 32 / GlanceMark.side, wanted, tolerance: 0.001))
        }
    }

    /// How far from the mark's lower left corner, straight toward its middle, `found` is first true, from `start` on.
    private static func along(_ start: CGFloat, until found: (CGPoint) -> Bool) -> CGFloat {
        let diagonal = 0.5.squareRoot()
        return first(from: start) { found(CGPoint(x: $0 * diagonal, y: GlanceMark.side - $0 * diagonal)) }
    }

    private static func first(from start: CGFloat, _ found: (CGFloat) -> Bool) -> CGFloat {
        stride(from: start, to: GlanceMark.side / 2, by: 0.05).first(where: found) ?? .infinity
    }

    /// The path's closed lines, each as points at most 4 units apart.
    private static func lines(of path: CGPath) -> [[CGPoint]] {
        var lines: [[CGPoint]] = []
        func add(_ end: CGPoint) {
            guard let start = lines.last?.last else { return }
            let steps = max(1, Int((hypot(end.x - start.x, end.y - start.y) / 4).rounded(.up)))
            for step in 1...steps {
                let share = CGFloat(step) / CGFloat(steps)
                lines[lines.count - 1].append(CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share))
            }
        }
        path.flattened(threshold: 0.02).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint: lines.append([element.pointee.points[0]])
            case .addLineToPoint: add(element.pointee.points[0])
            case .closeSubpath: if let first = lines.last?.first { add(first) }
            default: break
            }
        }
        return lines
    }

    /// How solid the panel is, 0 to 1, near its top and near its bottom, in the menu bar's logo drawn in this look.
    @MainActor
    private static func panelEnds(of image: NSImage, in look: NSAppearance) throws -> (top: CGFloat, bottom: CGFloat) {
        let (width, height) = (Int(image.size.width) * 2, Int(image.size.height) * 2)
        let drawn = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        drawn.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: drawn)
        look.performAsCurrentDrawingAppearance { image.draw(in: NSRect(origin: .zero, size: image.size)) }
        NSGraphicsContext.restoreGraphicsState()
        // The logo's in the middle of the picture, which can be larger.
        let ends = [height / 2 - 6, height / 2 + 8].map { drawn.colorAt(x: width / 2, y: $0)?.alphaComponent ?? 0 }
        return (ends[0], ends[1])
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
