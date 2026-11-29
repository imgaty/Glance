import AppKit
import Testing

@testable import Glance

@Suite("The small cover beside the camera")
struct SmallCoverTests {
    private func picture(width: Int, height: Int) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: height))
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        image.addRepresentation(rep)
        return image
    }

    @Test("The closed cover is shrunk once to a little more than the pixels it fills, its shape kept")
    func smallCover() throws {
        #expect(SmallCover.pixels(side: 20, scale: 2) == 50)
        let square = try #require(SmallCover.shrink(picture(width: 600, height: 600), to: 50))
        let squarePixels = try #require(square.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(squarePixels.width == 50 && squarePixels.height == 50)
        let wide = try #require(SmallCover.shrink(picture(width: 600, height: 300), to: 50))
        let widePixels = try #require(wide.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(widePixels.width == 100 && widePixels.height == 50)
        // One no bigger already is drawn as it is.
        #expect(SmallCover.shrink(picture(width: 40, height: 40), to: 50) == nil)
    }
}
