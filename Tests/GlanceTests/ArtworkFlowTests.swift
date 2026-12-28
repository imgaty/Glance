//
//  ArtworkFlowTests.swift
//  GlanceTests
//
//  Created by Gaty on 30/10/2026.
//

import AppKit
import Combine
import Testing

@testable import Glance

/// The colors behind the player and in the waveform.
@MainActor
@Suite("Artwork flow")
struct ArtworkFlowTests {
    /// Half red, half blue, as a cover with two colors.
    static func cover() -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            NSColor.blue.setFill()
            NSRect(x: 16, y: 16, width: 32, height: 32).fill()
            return true
        }
    }

    static func brightness(of image: CGImage) -> (lowest: Double, colors: Set<UInt32>) {
        let side = image.width
        var pixels = [UInt32](repeating: 0, count: side * image.height)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: side, height: image.height, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: image.height))
        }
        let lowest =
            pixels.map { pixel in
                max(Double(pixel & 0xFF), Double(pixel >> 8 & 0xFF), Double(pixel >> 16 & 0xFF)) / 255
            }.min() ?? 0
        return (lowest, Set(pixels))
    }

    @Test("One picture has one flow, for the background and the waveform alike")
    func shared() throws {
        let image = Self.cover()
        let first = try #require(ArtworkFlow.of(image))
        #expect(first === ArtworkFlow.of(image))
    }

    /// The engine's first drawn frame of `flow`, as a wide picture asks for it.
    static func rendered(_ flow: ArtworkFlow, engine: BackdropEngine? = nil) async throws -> CGImage {
        let engine = engine ?? BackdropEngine()
        for step in 0..<150 {
            if let frame = engine.frame(for: flow, at: 100 + Double(step) / 30, aspect: 3, reduceMotion: false, frozen: false), frame !== flow.bars {
                return frame
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw NSError(domain: "Backdrop render", code: 1)
    }

    @Test("A soft first frame is immediate and the rendered background arrives asynchronously")
    func firstFrame() async throws {
        let flow = try #require(ArtworkFlow.of(Self.cover()))
        let engine = BackdropEngine()
        var ready = false
        let subscription = engine.objectWillChange.sink { ready = true }
        defer { subscription.cancel() }
        let frame = try #require(engine.frame(for: flow, at: 100, aspect: 3, reduceMotion: false, frozen: true))
        #expect(frame === flow.bars)
        // A paused view makes one request, then waits for notification rather than polling.
        for _ in 0..<150 {
            if ready { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(ready)
        let rendered = try #require(engine.frame(for: flow, at: 100, aspect: 3, reduceMotion: false, frozen: true))
        #expect(rendered !== flow.bars)
        #expect(rendered.width == ArtworkBackdrop.side)
        #expect(Self.brightness(of: frame).colors.count > 100)
        #expect(Self.brightness(of: flow.bars).lowest >= 0.25)
    }

    static func solid(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
        let context = CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        return context.makeImage()!
    }

    @Test("A cover's brightness is Apple's: each pixel's, averaged, so red reads brighter than blue")
    func brightness() {
        #expect(abs(ArtworkFlow.barsBrightness(of: Self.solid(0.5, 0.5, 0.5)) - 0.5) < 0.01)
        #expect(abs(ArtworkFlow.barsBrightness(of: Self.solid(1, 0, 0)) - 0.299.squareRoot()) < 0.01)
        #expect(abs(ArtworkFlow.barsBrightness(of: Self.solid(0, 0, 1)) - 0.114.squareRoot()) < 0.01)
        #expect(ArtworkFlow.barsDarkness(0.6) == 0 && ArtworkFlow.barsDarkness(0.9) == 0)
        #expect(ArtworkFlow.barsDarkness(0) == 1 && abs(ArtworkFlow.barsDarkness(0.3) - 0.5) < 0.001)
    }

    @Test("Fine detail in a large cover counts toward brightness, whichever pixels come first")
    func largeCoverBrightness() async throws {
        try await Task.detached {
            let side = 2048
            for phase in 0...1 {
                var pixels = [UInt8](repeating: 255, count: side * side * 4)
                for y in 0..<side {
                    for x in 0..<side {
                        let value: UInt8 = (x + y + phase).isMultiple(of: 2) ? 0 : 255
                        let offset = (y * side + x) * 4
                        pixels[offset] = value
                        pixels[offset + 1] = value
                        pixels[offset + 2] = value
                    }
                }
                let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
                let image = try #require(
                    CGImage(
                        width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
                #expect(abs(ArtworkFlow.barsBrightness(of: image) - 0.5) < 0.001)
            }
        }.value
    }

    @Test("A dark cover's bars are washed with white, so they read on black")
    func darkCoverBars() throws {
        let dark = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(srgbRed: 0.1, green: 0.05, blue: 0.16, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let flow = try #require(ArtworkFlow.of(dark))
        let levels = Self.channels(of: flow.bars).map { max($0.r, $0.g, $0.b) }
        #expect(levels.reduce(0, +) / Double(levels.count) >= 0.4)
    }

    @Test("The made-up song's bars come a reading at a time, as often as music's, the bass rising on each beat and falling away")
    func demoBarsEase() {
        let rate = WaveformGlyph.demoRate
        #expect(rate == BinnedFFT.readingsPerSecond)
        // One reading holds until the next is due.
        #expect(WaveformGlyph.demoLevels(at: 1000.001) == WaveformGlyph.demoLevels(at: 1000.015))
        var bass: [Float] = []
        for i in 1...Int(rate * 4) {
            let levels = WaveformGlyph.demoLevels(at: 1000 + Double(i) / rate)
            #expect(levels.count == AudioLevels.bands)
            bass.append(levels[0])
        }
        #expect((bass.max() ?? 0) > 0.6)
        #expect((bass.max() ?? 0) - (bass.min() ?? 1) > 0.3)
        // Every bar moves, none pinned at the top or a dot.
        let spread = (0..<AudioLevels.bands).map { bar in
            (0..<Int(rate * 4)).map { WaveformGlyph.demoLevels(at: 2000 + Double($0) / rate)[bar] }
        }
        for bar in spread { #expect((bar.max() ?? 0) - (bar.min() ?? 0) > 0.1 && (bar.max() ?? 1) <= 1 && (bar.min() ?? 0) > 0) }
    }

    @Test("The made-up song's spectrum comes as often as Apple's, its bass rising on each beat")
    func demoReports() {
        let interval = Double(BackdropSpectrum.window) / 48_000
        let reports = WaveformGlyph.demoReports(at: 3000)
        #expect(reports.count == 4)
        // One report holds until the next is due; the newest is last.
        #expect(WaveformGlyph.demoReports(at: 3000 + interval * 0.01) == WaveformGlyph.demoReports(at: 3000 + interval * 0.02))
        #expect(WaveformGlyph.demoReports(at: 3000 + interval * 1.5).dropLast() == WaveformGlyph.demoReports(at: 3000 + interval * 0.5).dropFirst())
        var bass: [Float] = []
        for i in 0..<Int(4 / interval) {
            let newest = WaveformGlyph.demoReports(at: 4000 + Double(i) * interval).last!
            #expect(newest.w == 1 && newest.x > newest.y && newest.y > newest.z)
            bass.append(newest.x)
        }
        #expect((bass.max() ?? 0) - (bass.min() ?? 1) > 0.3)
    }

    /// White with a black ball in the middle, the harshest a cover gets.
    static func ball() -> NSImage {
        NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 38, dy: 38)).fill()
            return true
        }
    }

    static func channels(of image: CGImage) -> [(r: Double, g: Double, b: Double)] {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return stride(from: 0, to: pixels.count, by: 4).map { (Double(pixels[$0]) / 255, Double(pixels[$0 + 1]) / 255, Double(pixels[$0 + 2]) / 255) }
    }

    @Test("A hard cover makes a soft waveform: its dark part still shows, and no hard edge across it")
    func softBars() throws {
        let flow = try #require(ArtworkFlow.of(Self.ball()))
        let bars = flow.bars
        let levels = Self.channels(of: bars).map(\.r)
        #expect((levels.min() ?? 0) >= 0.23)
        // The cover itself shows: lighter at the sides than in its dark middle, and dimmed, as Apple's
        // waveform dims a bright cover's bars: its middle bars measured 163 of 255, its outer 186.
        let row = bars.height / 2
        #expect(levels[row * bars.width] > levels[row * bars.width + bars.width / 2] + 0.08)
        #expect((levels.max() ?? 1) < 0.8)
        for y in 0..<bars.height {
            for x in 1..<bars.width {
                #expect(abs(levels[y * bars.width + x] - levels[y * bars.width + x - 1]) < 0.04)
            }
        }
    }

    @Test("Behind the player white comes out Apple Music's 139 gray, and a red stays red")
    func backgroundEven() async throws {
        func solid(_ color: NSColor) -> NSImage {
            NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
                color.setFill()
                rect.fill()
                return true
            }
        }
        let white = Self.channels(of: try await Self.rendered(#require(ArtworkFlow.of(solid(.white)))))
        let red = Self.channels(of: try await Self.rendered(#require(ArtworkFlow.of(solid(NSColor(srgbRed: 0.8, green: 0.1, blue: 0.15, alpha: 1))))))
        // Apple's renderer, run on this Mac, drew a white cover at 139 of 255.
        #expect(abs(white[white.count / 2 + 100].g * 255 - 139) < 2.5)
        #expect(abs(white[white.count / 2 + 100].g - NotchView.colorsBrightest) < 0.01)
        #expect((red.map(\.r).max() ?? 0) > 0.45)
        #expect((red.map(\.g).max() ?? 1) < 0.15)
    }

    @Test("A light cover is told from a dark one, for what's drawn over its colors")
    func light() throws {
        #expect(try #require(ArtworkFlow.of(Self.ball())).isLight)
        #expect(try !#require(ArtworkFlow.of(Self.cover())).isLight)
    }

    @Test("A cover's palette is its own colors, the strongest first, and none for black and white")
    func palette() throws {
        let colors = ArtworkPalette.colors(of: Self.cover())
        #expect(colors.count == 2)
        #expect(colors[0].redComponent > 0.9)
        #expect(colors[1].blueComponent > 0.9)
        #expect(ArtworkPalette.colors(of: Self.ball()).isEmpty)
    }

    @Test("A many-colored cover's color is one it has, not all of them mixed")
    func manyColors() throws {
        let stripes = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            let colors: [(NSColor, CGFloat)] = [(.red, 34), (.green, 15), (.blue, 15)]
            var x: CGFloat = 0
            for (color, width) in colors {
                color.setFill()
                NSRect(x: x, y: 0, width: width, height: rect.height).fill()
                x += width
            }
            return true
        }
        let first = try #require(ArtworkPalette.colors(of: stripes).first)
        #expect(first.redComponent > 0.9 && first.greenComponent < 0.2 && first.blueComponent < 0.2)
    }

    @Test("The waveform takes the cover's strongest color, as the progress bar does")
    func barsTakeThePalette() throws {
        let red = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(srgbRed: 0.85, green: 0.1, blue: 0.15, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let bars = Self.channels(of: try #require(ArtworkFlow.of(red)).bars)
        for pixel in bars { #expect(pixel.r > pixel.g && pixel.r > pixel.b) }
    }

    @Test("A moment later than the last is drawn away from the main thread, and shows when it's ready")
    func moves() async throws {
        let flow = try #require(ArtworkFlow.of(Self.cover()))
        let engine = BackdropEngine()
        let first = try await Self.rendered(flow, engine: engine)
        let time = engine.motion.time
        var later = first
        for step in 0..<100 where later === first {
            later = try #require(engine.frame(for: flow, at: 200 + Double(step) / 30, aspect: 3, reduceMotion: false, frozen: false))
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(later !== first)
        #expect(engine.motion.time > time)
    }

    @Test("Asked for in another shape, as the notch turns to the tray, the colors showing stand in until that's drawn, first time or not")
    func anotherShape() async throws {
        let flow = try #require(ArtworkFlow.of(Self.cover()))
        let engine = BackdropEngine()
        var told = 0
        let subscription = engine.objectWillChange.sink { told += 1 }
        defer { subscription.cancel() }
        func ask(_ aspect: Double, at time: Double, frozen: Bool) throws -> CGImage {
            try #require(engine.frame(for: flow, at: time, aspect: aspect, reduceMotion: false, frozen: frozen))
        }
        var time = 100.0
        for visit in 0..<2 {
            // The player for a while, its colors moving on.
            var player = flow.bars
            for _ in 0..<40 {
                time += 1.0 / 30
                player = try ask(3, at: time, frozen: false)
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(player !== flow.bars)
            // The tray, where they're held still as they fade.
            let turned = try ask(2, at: time, frozen: true)
            #expect(turned !== flow.bars && turned.width / turned.height == player.width / player.height, "visit \(visit)")
            let before = told
            for _ in 0..<100 where told == before { try await Task.sleep(for: .milliseconds(20)) }
            #expect(told == before + 1)
            #expect(try ask(2, at: time, frozen: true) !== turned)
        }
    }

    @Test("A new cover fades in over the last as the colors keep moving, rather than starting over")
    func newCoverFades() async throws {
        let engine = BackdropEngine()
        let red = try #require(ArtworkFlow.of(Self.cover()))
        _ = try await Self.rendered(red, engine: engine)
        let time = engine.motion.time
        let ball = try #require(ArtworkFlow.of(Self.ball()))
        _ = engine.frame(for: ball, at: 300, aspect: 3, reduceMotion: false, frozen: false)
        #expect(engine.motion.fade == 0)
        #expect(engine.motion.time >= time)
        for step in 1...30 { _ = engine.frame(for: ball, at: 300 + Double(step) / 30, aspect: 3, reduceMotion: false, frozen: false) }
        #expect(engine.motion.fade == 1)
    }
}

/// The bars in the notch on screen, as they move. These views never enter a window or tap audio.
@Suite("Live bars")
@MainActor
struct LiveBarsTests {
    private func layers(_ view: LiveBarsView) throws -> [CALayer] {
        let bars = try #require(view.layer?.sublayers?.first?.mask?.sublayers)
        #expect(bars.count == 6)
        return bars
    }

    @Test("Native fixed readings use independent continuous-corner layers")
    func nativeGeometry() throws {
        let view = LiveBarsView(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        view.isPlaying = true
        view.heard([0.15, 0.45, 0.8, 1, 0.6, 0.3])
        let measuredWidths = [1.6966667, 1.7566667, 1.8266667, 1.8666667, 1.7866667, 1.7266667]
        let measuredHeights = [2.4, 7.2, 12.8, 16, 9.6, 4.8]
        for (index, bar) in try layers(view).enumerated() {
            #expect(abs(bar.bounds.width - measuredWidths[index]) < 0.000001)
            #expect(abs(bar.bounds.height - measuredHeights[index]) < 0.000001)
            #expect(bar.cornerCurve == .continuous)
            #expect(bar.cornerRadius == 1)
            #expect(bar.position.y == 8)
            let reading = try #require(bar.animation(forKey: "bounds") as? CABasicAnimation)
            #expect(reading.duration == 0.08)
            var point = [Float](repeating: 0, count: 2)
            reading.timingFunction?.getControlPoint(at: 2, values: &point)
            #expect(abs(point[0] - 0.58) < 0.000001 && point[1] == 1)
        }
    }

    @Test("A low native reading retains the resting dot height at 16 and 21 points")
    func minimumHeight() throws {
        for side in [CGFloat(16), CGFloat(21)] {
            let view = LiveBarsView(frame: NSRect(x: 0, y: 0, width: side, height: side))
            view.isPlaying = true
            view.heard(Array(repeating: 0.1, count: 6))
            for bar in try layers(view) {
                #expect(abs(bar.bounds.height - side * 5 / 48) < 0.000001)
                #expect(bar.bounds.width > bar.bounds.height)
                #expect(bar.cornerRadius == 1)
            }
        }
    }

    @Test("Paused, the bars settle into dots over 0.9 s, and trailing audio does not cut it short")
    func settling() throws {
        let bars = LiveBarsView(frame: NSRect(x: 0, y: 0, width: 21, height: 22))
        bars.isPlaying = true
        bars.heard([0.9, 0.7, 0.6, 0.5, 0.4, 0.3])
        bars.isPlaying = false
        let first = try #require(try layers(bars).first)
        let settling = try #require(first.animation(forKey: "bounds") as? CABasicAnimation)
        #expect(settling.duration == WaveformGlyph.settlingIn)
        var point = [Float](repeating: 0, count: 2)
        settling.timingFunction?.getControlPoint(at: 1, values: &point)
        #expect(abs(point[0] - 0.33) < 0.000001 && point[1] == 1)
        // Audio can continue arriving after the media state has paused.
        bars.heard([0.5, 0.4, 0.3, 0.2, 0.1, 0.1])
        bars.heard([0.1, 0.1, 0, 0, 0, 0])
        bars.layout()
        let after = try #require(first.animation(forKey: "bounds") as? CABasicAnimation)
        #expect(after.duration == WaveformGlyph.settlingIn)
        #expect((after.fromValue as? NSValue)?.rectValue == (settling.fromValue as? NSValue)?.rectValue)
        bars.isPlaying = true
        let resuming = try #require(first.animation(forKey: "bounds") as? CABasicAnimation)
        #expect(resuming.duration == WaveformGlyph.readingIn)
        resuming.timingFunction?.getControlPoint(at: 2, values: &point)
        #expect(abs(point[0] - 0.58) < 0.000001 && point[1] == 1)
        bars.heard([0.8, 0.6, 0.5, 0.4, 0.3, 0.2])
        let reading = try #require(first.animation(forKey: "bounds") as? CABasicAnimation)
        #expect(reading.duration == WaveformGlyph.readingIn)
    }

    @Test("Identical readings leave each in-flight animation intact")
    func repeatedReading() throws {
        let view = LiveBarsView(frame: NSRect(x: 0, y: 0, width: 21, height: 21))
        view.isPlaying = true
        let reading: [Float] = [0.1, 0.9, 0.2, 0.8, 0.3, 0.7]
        view.heard(reading)
        let bars = try layers(view)
        let origins = bars.map { ($0.animation(forKey: "bounds") as? CABasicAnimation)?.fromValue as? NSValue }
        view.heard(reading)
        view.layout()
        for (index, bar) in bars.enumerated() {
            let animation = try #require(bar.animation(forKey: "bounds") as? CABasicAnimation)
            #expect((animation.fromValue as? NSValue)?.rectValue == origins[index]?.rectValue)
        }
    }

    @Test("Reduce Motion holds the native arch while playing and dots while paused")
    func reducedMotion() throws {
        let view = LiveBarsView(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        view.isPlaying = true
        view.heard(Array(repeating: 0.9, count: 6))
        view.reduceMotion = true
        view.heard([0.1, 1, 0.2, 0.9, 0.3, 0.8])
        let arch: [CGFloat] = [4, 8, 12, 12, 8, 4]
        for (index, bar) in try layers(view).enumerated() {
            #expect(bar.bounds.height == arch[index])
            #expect(bar.animationKeys()?.isEmpty != false)
        }
        view.isPlaying = false
        for bar in try layers(view) {
            #expect(abs(bar.bounds.height - 5.0 / 3) < 0.000001)
            #expect(bar.animationKeys()?.isEmpty != false)
        }
        view.reduceMotion = false
        view.isPlaying = true
        let resumed = try layers(view)
        #expect(abs(resumed[1].bounds.height - 16) < 0.000001)
    }
}
