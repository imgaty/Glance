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

    /// A new cover is often given the address of one that has gone, which the small covers were once
    /// told apart by.
    @MainActor
    @Test("Each song has its own small cover, however many came and went before it")
    func ownCover() throws {
        func color(_ image: NSImage) throws -> Double {
            let picture = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            return try #require(NSBitmapImageRep(cgImage: picture).colorAt(x: 5, y: 5)).redComponent
        }
        var kept: [NSImage] = [], wrong = 0
        for song in 0..<100 {
            try autoreleasepool {
                let gray = Double(song % 25) / 25
                let picture = NSBitmapImageRep(cgImage: ArtworkFlowTests.solid(gray, gray, gray)).representation(using: .png, properties: [:])
                let cover = try #require(picture.flatMap(NSImage.init(data:)))
                let small = SmallCover.image(cover, side: 10, scale: 2)
                #expect(small !== cover)
                #expect(SmallCover.image(cover, side: 10, scale: 2) === small)
                if abs(try color(small) - color(cover)) > 0.01 { wrong += 1 }
                // The notch keeps the last cover as the next comes.
                kept = kept.suffix(1) + [cover]
            }
        }
        #expect(wrong == 0, "\(wrong) of 100 songs had another's cover")
    }
}
