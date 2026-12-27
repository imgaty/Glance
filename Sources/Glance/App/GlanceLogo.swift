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
/// proportion of the icon tile's, and the frame and the gap are as wide round them as along the sides.
/// Measures are in the app icon's units, 1,024 across; the icon's layers in `Resources/AppIcon.icon`
/// are this mark at `icon`, which a test checks.
struct GlanceMark {
    /// As wide as tall. Its corners reach the largest circle of Apple's icon grid, 409 from the middle.
    static let side: CGFloat = 682
    /// The icon tile's corner, 266 of its 1,024, at the mark's size.
    static let radius = side * 266 / 1024
    /// The panel's fade, top to bottom.
    static let fade: (top: CGFloat, bottom: CGFloat) = (0.6, 0.2)

    /// How thick the frame is, and how wide the gap between it and the panel.
    var frame: CGFloat
    var gap: CGFloat
    /// How wide the notch is, how far it hangs from the frame, and how round its lower corners are.
    var notch: CGSize
    var notchRadius: CGFloat
    /// How round the frame's opening is where the notch meets it. No tighter than the gap is wide, or the
    /// gap would be wider there than elsewhere.
    var fillet: CGFloat

    /// The app icon's.
    static let icon = GlanceMark(frame: 48, gap: 32, notch: CGSize(width: 224, height: 80), notchRadius: 32, fillet: 36)

    /// The menu bar's, 16 points across: every line starts and ends on a Retina display's pixel, so it's
    /// sharp, and is heavier than the icon's, as small sizes need to read.
    static let menuBar: GlanceMark = {
        let pixel = side / 32
        return GlanceMark(
            frame: 3 * pixel, gap: 2 * pixel, notch: CGSize(width: 10 * pixel, height: 4 * pixel),
            notchRadius: 1.6 * pixel, fillet: 2.25 * pixel)
    }()

    /// The frame, from the mark's edge to its opening. Top down, as SVG draws, from the top left.
    var framePath: CGPath { Self.outline.subtracting(opening) }

    /// The frame's opening, the gap further in all the way round.
    var panelPath: CGPath { opening.inset(by: gap) }

    /// The panel's top and bottom, where its fade starts and ends.
    var panelSpan: ClosedRange<CGFloat> { (frame + gap)...(Self.side - frame - gap) }

    private static var outline: CGPath {
        Path(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: radius, style: .continuous).cgPath
    }

    /// What the frame leaves open, with the notch hanging into it.
    private var opening: CGPath {
        // From well above the mark, so only the lower corners show.
        let above: CGFloat = 200
        let hanging = Path(
            roundedRect: CGRect(
                x: (Self.side - notch.width) / 2, y: -above, width: notch.width, height: frame + notch.height + above),
            cornerRadius: notchRadius, style: .continuous
        ).cgPath
        return Self.outline.inset(by: frame).subtracting(hanging).inset(by: fillet).outset(by: fillet)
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
    /// 16 points across, its frame 1.5 and its gap 1, as heavy as the symbols beside it.
    static let menuBar = make(width: 16, mark: .menuBar)

    /// Templates follow the menu bar and SwiftUI's foreground. About draws in the window's ink.
    static func make(width: CGFloat, mark: GlanceMark = .icon, faded: Bool = true, template: Bool = true) -> NSImage {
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
                if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: [0, 1]) {
                    let span = mark.panelSpan
                    context.drawLinearGradient(
                        gradient, start: CGPoint(x: 0, y: span.lowerBound), end: CGPoint(x: 0, y: span.upperBound), options: [])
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
