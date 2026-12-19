//
//  DesktopPictureTests.swift
//  Glance
//
//  Created by Gaty on 19/12/2026.
//

import AppKit
import Testing

@testable import Glance

@MainActor
struct DesktopPictureTests {
    private func picture(width: Int, height: Int) -> CGImage? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }

    @Test("The picture kept once Settings closes is small and the same shape")
    func standIn() throws {
        let large = try #require(picture(width: 2400, height: 1350))
        let small = try #require(Wallpapers.small(large))
        #expect(small.width == Wallpapers.standInWidth)
        #expect(small.height == 135)
        #expect(small.bytesPerRow * small.height < 200_000)
    }

    @Test("A picture smaller than that is kept at its size")
    func neverEnlarged() throws {
        let tiny = try #require(picture(width: 100, height: 60))
        let kept = try #require(Wallpapers.small(tiny))
        #expect(kept.width == 100)
        #expect(kept.height == 60)
    }
}
