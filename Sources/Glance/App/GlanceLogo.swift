//
//  GlanceLogo.swift
//  Glance
//
//  Created by Gaty on 14/11/2026.
//

import AppKit
import SwiftUI

/// Glance's mark: a square frame with a notch hanging from its top, and a panel inside it, a gap
/// from the frame all round, the notch included. Its corners are macOS's own continuous ones, in the
/// proportion of the icon tile's, and so are those of the frame's opening and of the panel, each less round
/// by as much as it's further in, so the frame and the gap are equally wide round them too.
/// Measures are in the app icon's units, 1,024 across; the icon's layers in `Resources/AppIcon.icon`
/// are this mark at `icon`, which a test checks.
struct GlanceMark {
    /// As wide as tall. Its corners reach the largest circle of Apple's icon grid, 409 from the middle.
    static let side: CGFloat = 682
    /// The icon tile's corner, 266 of its 1,024, at the mark's size.
    static let radius = side * 266 / 1024
    /// The panel's fade: how solid it is at its top and at its bottom, and how far down it's that solid.
    /// In black it runs the other way up, so the panel is darkest at its top either way.
    static let fade: (top: CGFloat, bottom: CGFloat, by: CGFloat) = (0.35, 1, 0.9)

    /// How thick the frame is, and how wide the gap between it and the panel: two and a half of a Retina
    /// display's pixels in the menu bar. The half is at the frame's inner edge, so the panel stays sharp.
    static let line = side * 5 / 64
    /// How round the notch's lower corners are. Its upper ones are half as round, as the notch Glance
    /// draws has them.
    static let corner = side / 16
    /// How far the notch hangs from the frame: its lower corners and its upper ones.
    static let hang = 1.5 * corner
    /// How much nearer the panel comes to the frame at its top, and to the notch's sides, as the gap turns
    /// so tightly between the two that it would look wider there.
    static let nearer: (top: CGFloat, sides: CGFloat) = (3.75, 6)

    /// How wide the notch is.
    var notch: CGFloat

    /// The app icon's, and the menu bar's, 16 points across, whose notch is 10 of its 32 pixels wide.
    static let icon = GlanceMark(notch: 224)
    static let menuBar = GlanceMark(notch: 5 * corner)

    /// The frame, from the mark's edge to its opening. Top down, as SVG draws, from the top left.
    var framePath: CGPath { Self.outline().subtracting(opening) }

    /// The frame's opening, the gap further in all the way round, and a little less at its top.
    var panelPath: CGPath {
        Self.outline(in: 2 * Self.line, higher: Self.nearer.top)
            .subtracting(hanging(longer: Self.line, wider: Self.line - Self.nearer.sides))
    }

    /// The panel's top and bottom, where its fade starts and ends.
    var panelSpan: ClosedRange<CGFloat> { (2 * Self.line)...(Self.side - 2 * Self.line) }

    /// The mark's edge, or the same shape this far in, its top this much higher than that.
    private static func outline(in distance: CGFloat = 0, higher: CGFloat = 0) -> CGPath {
        Path(
            roundedRect: CGRect(
                x: distance, y: distance - higher, width: side - 2 * distance, height: side - 2 * distance + higher),
            cornerRadius: radius - distance, style: .continuous
        ).cgPath
    }

    /// What the frame leaves open, with the notch hanging into it.
    private var opening: CGPath {
        Self.outline(in: Self.line).subtracting(hanging()).inset(by: Self.corner / 2).outset(by: Self.corner / 2)
    }

    /// The notch, from well above the mark, so only its lower corners show, and this much longer and wider
    /// on each side, its corners rounder by as much.
    private func hanging(longer: CGFloat = 0, wider: CGFloat = 0) -> CGPath {
        let above: CGFloat = 200
        let width = notch + 2 * wider
        return Path(
            roundedRect: CGRect(
                x: (Self.side - width) / 2, y: -above, width: width, height: above + Self.line + Self.hang + longer),
            cornerRadius: Self.corner + wider, style: .circular
        ).cgPath
    }
}

extension CGPath {
    /// The outline this far in, or out, the same all round. In and back out, it rounds what sticks out.
    fileprivate func inset(by distance: CGFloat) -> CGPath { subtracting(edge(distance)) }
    fileprivate func outset(by distance: CGFloat) -> CGPath { union(edge(distance)) }

    private func edge(_ distance: CGFloat) -> CGPath {
        copy(strokingWithWidth: distance * 2, lineCap: .round, lineJoin: .round, miterLimit: 10)
    }
}

/// The mark without the icon's tile, drawn to any size.
@MainActor
enum GlanceLogo {
    /// 16 points across, its frame and its gap 1.25 each.
    static let menuBar = make(width: 16, mark: .menuBar)
    /// The same for a picture of a menu bar, which can be light in a dark window, or dark in a light one.
    static let onLight = make(width: 16, mark: .menuBar, light: true)
    static let onDark = make(width: 16, mark: .menuBar, light: false)

    /// Templates follow the menu bar and SwiftUI's foreground. About draws in the window's ink.
    /// `light`: black, on something light. Left out, it's as what it's drawn in is, each time it's drawn.
    static func make(
        width: CGFloat, mark: GlanceMark = .icon, light: Bool? = nil, faded: Bool = true, template: Bool = true
    ) -> NSImage {
        let (framePath, panelPath) = (mark.framePath, mark.panelPath)
        let image = NSImage(size: NSSize(width: width, height: width), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            let scale = rect.width / GlanceMark.side
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: scale, y: scale)
            let ink = CGColor(gray: 0, alpha: 1)
            context.setFillColor(ink)
            context.addPath(framePath)
            context.fillPath(using: .evenOdd)
            context.addPath(panelPath)
            if faded {
                context.clip()
                let colors = [ink.copy(alpha: GlanceMark.fade.top)!, ink.copy(alpha: GlanceMark.fade.bottom)!] as CFArray
                if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: [0, GlanceMark.fade.by]) {
                    let light = light ?? (NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .aqua)
                    let (top, bottom) = (mark.panelSpan.lowerBound, mark.panelSpan.upperBound)
                    context.drawLinearGradient(
                        gradient, start: CGPoint(x: 0, y: light ? bottom : top), end: CGPoint(x: 0, y: light ? top : bottom),
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
            } else {
                context.fillPath()
            }
            context.restoreGState()
            if !template {
                NSColor.labelColor.setFill()
                rect.fill(using: .sourceIn)
            }
            return true
        }
        image.isTemplate = template
        image.accessibilityDescription = "Glance"
        return image
    }
}
