//
//  Film.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import Metal
import QuartzCore
import SwiftUI

/// What a view looks like from one moment to the next, layers and all, without it being anywhere on the screen.
@MainActor final class Film {
    private static let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
    let size: CGSize, scale: CGFloat
    private let host: NSHostingView<AnyView>, window: NSPanel

    init(_ view: some View, scale: CGFloat = 2) {
        self.scale = scale
        host = NSHostingView(rootView: AnyView(view.fixedSize().environment(\.colorScheme, .dark).environment(\.displayScale, scale)))
        size = NSHostingController(rootView: host.rootView).sizeThatFits(in: CGSize(width: 1000, height: 1000))
        window = NSPanel(contentRect: CGRect(origin: CGPoint(x: 40, y: 40), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        (window.isOpaque, window.backgroundColor, window.hasShadow, window.ignoresMouseEvents) = (false, .clear, false, true)
        window.appearance = NSAppearance(named: .darkAqua)
        // A window is only ever whole points wide, and what's in it needn't be.
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView?.addSubview(host)
        host.wantsLayer = true
        window.orderFrontRegardless()
    }

    /// As it is now.
    func picture() -> CGImage? {
        let (w, h) = (Int((size.width * scale).rounded(.up)), Int((size.height * scale).rounded(.up)))
        guard w > 0, h > 0, let layer = host.layer else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        (d.usage, d.storageMode) = ([.renderTarget, .shaderRead], .shared)
        guard let texture = Self.device.makeTexture(descriptor: d), let clear = Self.queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        (pass.colorAttachments[0].texture, pass.colorAttachments[0].loadAction, pass.colorAttachments[0].clearColor) = (texture, .clear, MTLClearColorMake(0, 0, 0, 0))
        clear.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        clear.commit()
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, kCARendererMetalCommandQueue: Self.queue])
        let root = CALayer(), stage = CALayer()
        root.frame = CGRect(x: 0, y: 0, width: w, height: h)
        (stage.bounds, stage.anchorPoint) = (CGRect(origin: .zero, size: size), .zero)
        stage.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        root.addSublayer(stage)
        let parent = layer.superlayer, index = parent?.sublayers?.firstIndex(of: layer)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.addSublayer(layer)
        renderer.layer = root
        renderer.bounds = root.bounds
        CATransaction.commit()
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        let done = Self.queue.makeCommandBuffer()!
        done.commit()
        done.waitUntilCompleted()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let parent, let index { parent.insertSublayer(layer, at: UInt32(index)) } else { layer.removeFromSuperlayer() }
        CATransaction.commit()
        let row = w * 4
        var raw = [UInt8](repeating: 0, count: row * h), up = raw
        texture.getBytes(&raw, bytesPerRow: row, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        for y in 0..<h { up.replaceSubrange(y * row..<(y + 1) * row, with: raw[(h - 1 - y) * row..<(h - y) * row]) }
        return CGContext(
            data: &up, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
}
