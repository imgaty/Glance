//
//  Film.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import SwiftUI
import UIKit

/// What a view looks like from one moment to the next, without it being anywhere on the screen, or even in a window: that
/// takes an app, which this isn't. So it's told how time goes by.
@MainActor final class Film {
    private let view: _UIHostingView<AnyView>, size: CGSize, scale: CGFloat

    init(_ content: some View, scale: CGFloat = 2) {
        self.scale = scale
        let content = AnyView(content.fixedSize().environment(\.colorScheme, .dark).environment(\.displayScale, scale))
        size = UIHostingController(rootView: content).sizeThatFits(in: CGSize(width: 1000, height: 1000))
        view = _UIHostingView(rootView: content)
        view.frame = CGRect(origin: .zero, size: size)
        (view.traitOverrides.displayScale, view.traitOverrides.userInterfaceStyle) = (scale, .dark)
        // Or it's white wherever there's nothing.
        view.layer.isOpaque = false
        Timer.scheduledTimer(withTimeInterval: 1 / Reel.rate, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.goOn() }
        }
    }

    private func goOn() {
        view._renderForTest(interval: 1 / Reel.rate)
        view.layoutIfNeeded()
        sharpen(view)
    }

    /// UIKit does it only in a window.
    private func sharpen(_ view: UIView) {
        if view.contentScaleFactor != scale { view.contentScaleFactor = scale }
        view.subviews.forEach(sharpen)
    }

    /// As it is now.
    func picture() -> CGImage? {
        let (w, h) = (Int((size.width * scale).rounded(.up)), Int((size.height * scale).rounded(.up)))
        guard w > 0, h > 0 else { return nil }
        let page = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let page else { return nil }
        // From the top down.
        page.translateBy(x: 0, y: CGFloat(h))
        page.scaleBy(x: scale, y: -scale)
        // What has no height, such as a bar on its way out, leaves a speck here, which it doesn't on the screen.
        let flat = Self.flat(view.layer)
        flat.forEach { $0.isHidden = true }
        view.layer.render(in: page)
        flat.forEach { $0.isHidden = false }
        return page.makeImage()
    }

    private static func flat(_ layer: CALayer) -> [CALayer] {
        guard let inside = layer.sublayers else { return layer.bounds.isEmpty && !layer.isHidden ? [layer] : [] }
        return inside.flatMap(flat)
    }
}
