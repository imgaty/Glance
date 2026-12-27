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
/// proportion of the icon tile's, and the frame and the gap are equally wide, along the sides and round them.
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

    /// How thick the frame is, how wide the gap between it and the panel, and how round the notch's lower
    /// corners are: two of a Retina display's pixels in the menu bar, as only whole ones look equally wide.
    static let line = side / 16
    /// How far the notch hangs from the frame: its lower corners, and its upper ones, half as round, as
    /// the notch Glance draws has them.
    static let hang = 1.5 * line
    /// How much nearer the panel comes to the frame beside the notch, where the gap turns so tightly that
    /// it would look wider. Any more, and the panel has ears.
    static let nearer: CGFloat = 3

    /// How wide the notch is.
    var notch: CGFloat

    /// The app icon's, and the menu bar's, 16 points across, whose notch is 10 of its 32 pixels wide.
    static let icon = GlanceMark(notch: 224)
    static let menuBar = GlanceMark(notch: 5 * line)

    /// The frame, from the mark's edge to its opening. Top down, as SVG draws, from the top left.
    var framePath: CGPath { Self.outline.subtracting(opening) }

    /// The frame's opening, the gap further in all the way round, and a little less beside the notch.
    var panelPath: CGPath {
        let inside = Self.outline.inset(by: 2 * Self.line)
        // Narrower on each side by as much as it's higher, so it only comes nearer toward the notch.
        let narrower = 1 - 2 * Self.nearer / (Self.side - 4 * Self.line)
        var up = CGAffineTransform(translationX: Self.side / 2 * (1 - narrower), y: -Self.nearer).scaledBy(x: narrower, y: 1)
        return inside.union(inside.copy(using: &up)!).subtracting(hanging(longer: Self.line, wider: Self.line - Self.nearer))
    }

    /// The panel's top and bottom, where its fade starts and ends.
    var panelSpan: ClosedRange<CGFloat> { (2 * Self.line)...(Self.side - 2 * Self.line) }

    private static var outline: CGPath {
        Path(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: radius, style: .continuous).cgPath
    }

    /// What the frame leaves open, with the notch hanging into it.
    private var opening: CGPath {
        Self.outline.inset(by: Self.line).subtracting(hanging()).inset(by: Self.line / 2).outset(by: Self.line / 2)
    }

    /// The notch, from well above the mark, so only its lower corners show, and this much longer and wider
    /// on each side, its corners rounder by as much.
    private func hanging(longer: CGFloat = 0, wider: CGFloat = 0) -> CGPath {
        let above: CGFloat = 200
        let width = notch + 2 * wider
        return Path(
            roundedRect: CGRect(
                x: (Self.side - width) / 2, y: -above, width: width, height: above + Self.line + Self.hang + longer),
            cornerRadius: Self.line + wider, style: .circular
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
    /// 16 points across, its frame and its gap 1 each.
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
