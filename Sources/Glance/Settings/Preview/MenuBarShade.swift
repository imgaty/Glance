//
//  MenuBarShade.swift
//  Glance
//
//  Created by Gaty on 22/12/2026.
//

import CoreGraphics
import SwiftUI

/// What macOS 27.3 draws behind the menu bar for its text to read on any picture, read from SkyLight's
/// own code (a window it calls "underbelly") and checked on the screen itself, to within a level of 255:
/// the desktop picture's light parts darkened under white text, or its dark parts lightened under
/// black, by how light each point is, fading out a little below the bar.
enum MenuBarShade {
    /// How far down it goes, of the display's height, and over how much of that it fades.
    static let reach = 0.085, fade = 0.08

    /// How much of it there is at a height below the display's top, both in points.
    static func strength(at y: Double, of height: Double) -> Double {
        guard height > 0 else { return 0 }
        return UnitCurve.easeInOut.value(at: min(max((tall(on: height) - y) / (fade * height), 0), 1))
    }

    /// In whole points.
    static func tall(on height: Double) -> Double { (reach * height).rounded(.down) }

    /// What's added to each of a point's colors, all from 0 to 1, by how light the point is.
    static func change(at luminance: Double, blackText: Bool) -> Double {
        let curve = blackText ? [0.45, 0.4, 0, 0] : [1.5446, 1, 0.762864, 0.69]
        let t = min(max(luminance, 0), 1), s = 1 - t
        let value = s * s * s * curve[0] + 3 * s * s * t * curve[1] + 3 * s * t * t * curve[2] + t * t * t * curve[3]
        return blackText ? max(value, 0) : -max(1 - value, 0)
    }

    /// The top of a display's picture with the shade in it, and where it goes on the display.
    struct Band {
        var image: CGImage
        /// In points: how wide and tall, and how far its top is from the display's, in the middle across.
        let size: CGSize
        let top: CGFloat
    }

    /// `picture` fills a display of `size`, as `DesktopPicture` has it; worked out on the picture's own
    /// pixels, so the rest of it goes on from there without a seam, in the display's colors, as macOS does.
    static func band(of picture: CGImage, on size: CGSize, blackText: Bool, colors: CGColorSpace?) -> Band? {
        guard size.width > 0, size.height > 0, picture.width > 0, picture.height > 0 else { return nil }
        let scale = max(size.width / CGFloat(picture.width), size.height / CGFloat(picture.height))
        // Where the display's top is in the picture, which may go on above it.
        let above = (CGFloat(picture.height) - size.height / scale) / 2
        let first = max(Int(above.rounded(.down)), 0)
        let last = min(Int((above + tall(on: size.height) / scale).rounded(.up)), picture.height)
        guard last > first, let part = picture.cropping(to: CGRect(x: 0, y: first, width: picture.width, height: last - first)) else { return nil }
        let space = colors.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let space,
            let context = CGContext(
                data: nil, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let pixels = context.data?.bindMemory(to: UInt8.self, capacity: part.width * part.height * 4)
        else { return nil }
        context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        shade(pixels, width: part.width, height: part.height, blackText: blackText) { row in
            strength(at: (Double(first + row) + 0.5 - above) * scale, of: size.height)
        }
        guard let image = context.makeImage() else { return nil }
        return Band(image: image, size: CGSize(width: CGFloat(part.width) * scale, height: CGFloat(part.height) * scale), top: (CGFloat(first) - above) * scale)
    }

    /// Drawn into a part of a desktop picture, its pixels red, green, blue and alpha, by how much of it there
    /// is at each row.
    static func shade(_ pixels: UnsafeMutablePointer<UInt8>, width: Int, height: Int, blackText: Bool, strength: (Int) -> Double) {
        let changes = (0...255).map { change(at: Double($0) / 255, blackText: blackText) * 255 }
        for row in 0..<height {
            let much = strength(row)
            guard much > 0 else { continue }
            let line = pixels + row * width * 4
            for x in 0..<width {
                let point = line + x * 4
                let light = 0.2126 * Double(point[0]) + 0.7152 * Double(point[1]) + 0.0722 * Double(point[2])
                let change = changes[min(Int(light.rounded()), 255)] * much
                for channel in 0..<3 { point[channel] = UInt8(min(max(Double(point[channel]) + change, 0), 255).rounded()) }
            }
        }
    }
}

/// A display's desktop as large as it is there, as it looks under its menu bar.
struct DesktopUnderMenuBar: View {
    let screen: NSScreen?
    let size: CGSize
    @ObservedObject private var wallpapers = Wallpapers.shared

    var body: some View {
        DesktopPicture(screen: screen)
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .top) {
                if let shade = wallpapers.shade(for: screen) {
                    Image(decorative: shade.image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: shade.size.width, height: shade.size.height)
                        .offset(y: shade.top)
                }
            }
            .clipped()
    }
}
