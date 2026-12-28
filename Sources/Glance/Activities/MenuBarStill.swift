//
//  MenuBarStill.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit

/// Stills of the menu bar alone, which macOS lets any app take without Screen Recording: of the windows on
/// the screen, WindowServer gives an app that isn't allowed it this, the wallpaper and its own (`WSWindowIsDefaultScreenCapturableByConnection` in SkyLight, read 2026-12-24 on macOS 27.4).
/// They aren't told as a capture either, so no pill lights for one: 24 taken in two seconds left Control
/// Center's list as it was. One takes 1 to 3 ms.
///
/// It has all its items on nothing, so a pill is found there without Accessibility (see `bar`).
enum MenuBarStill {
    /// Whether macOS gives them: on macOS 27, whose pills these are, with the calls it takes there. To
    /// Glance alone: its tests, run by another app, leave the menu bar's pills be.
    static let isAvailable: Bool = {
        guard #available(macOS 27, *), Bundle.main.bundleIdentifier == "dev.vibe.Glance" else { return false }
        return calls != nil
    }()

    // MARK: The menu bar's pill

    /// Every display's menu bar in sight, as Accessibility would tell it (see `SharingPillCover.bars`).
    static func bars() -> [SharingPillCover.Bar] {
        BannerCover.shownWindows().filter { $0.level == menuBarLevel }.compactMap { window in
            guard let still = picture(of: window.id, in: window.frame), let pixels = Pixels(still, colors: CGColorSpace(name: CGColorSpace.sRGB)) else { return nil }
            return bar(in: pixels, at: window.frame)
        }
    }

    /// One menu bar in its still: where its status items begin, and its Audio and Video pill.
    static func bar(in pixels: Pixels, at frame: CGRect) -> SharingPillCover.Bar {
        let scale = CGFloat(pixels.width) / max(frame.width, 1)
        let all = capsules(in: pixels, scale: scale)
        let found = all.lazy.compactMap { capsule in symbols(of: capsule, scale: scale).map { (capsule, $0) } }.first
        var start = itemsStart(in: pixels, but: found?.0.columns ?? 0..<0, gap: Int(widestGap * scale))
        // Another's pill comes left of them too, though macOS may leave out an icon or two between them on a
        // display that isn't in focus (seen 2026-12-24).
        for other in all.reversed() where other != found?.0 {
            guard let first = start, other.columns.upperBound <= first, first - other.columns.upperBound <= Int(widestHole * scale) else { continue }
            start = other.columns.lowerBound
        }
        return SharingPillCover.Bar(
            frame: frame, itemsStart: start.map { frame.minX + CGFloat($0) / scale },
            pill: found.map { capsule, symbols in
                let (columns, rows) = (capsule.columns, capsule.rows)
                let place = CGRect(x: columns.lowerBound, y: rows.lowerBound, width: columns.count, height: rows.count)
                    .applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
                return SharingPillCover.Pill(frame: place.offsetBy(dx: frame.minX, dy: frame.minY), symbols: symbols)
            })
    }

    /// A pill as it's drawn: where, in pixels, and the color of what's in it, if anything is.
    struct Capsule: Equatable {
        var columns: Range<Int>
        var rows: Range<Int>
        var hue: Double?
    }

    /// How dark a pill's black is, of 255: 179 on the display in focus and 62 on the others. An app's icon
    /// on a black square of its own can't be seen through.
    private static let fill = 40...235
    /// How tall a pill is, 24 points in menu bars 30 and 33 tall, give or take.
    private static let tall: ClosedRange<CGFloat> = 20...28
    /// How wide the Audio and Video one is, 36 points round its one symbol, more with its outline as it's
    /// opened. One with words or a time beside its symbol, such as Clock's, is wider.
    private static let wide: ClosedRange<CGFloat> = 30...50
    /// Wider than any gap between two status items, with the pill's own place in it.
    private static let widestGap: CGFloat = 80
    /// And than what's left of a few that aren't drawn, before a pill.
    private static let widestHole: CGFloat = 160

    static func capsules(in pixels: Pixels, scale: CGFloat) -> [Capsule] {
        let middle = pixels.height / 2
        var found: [Capsule] = []
        var x = 0
        while x < pixels.width {
            let start = x
            while x < pixels.width, pixels.alpha(x, middle) >= fill.lowerBound { x += 1 }
            if x > start, let capsule = capsule(in: pixels, columns: start..<x, scale: scale) { found.append(capsule) }
            x += 1
        }
        return found
    }

    /// Whether these columns, all inked half way down, are a pill: black that can be seen through, in the
    /// middle of the menu bar, along the whole of its top and its bottom, with round ends.
    private static func capsule(in pixels: Pixels, columns: Range<Int>, scale: CGFloat) -> Capsule? {
        let center = (columns.lowerBound + columns.upperBound) / 2, point = max(Int(scale.rounded()), 1)
        let rows = inked(center, in: pixels)
        guard tall.contains(CGFloat(rows.count) / scale), columns.count >= rows.count, abs(rows.lowerBound - (pixels.height - rows.upperBound)) <= 2 * point else { return nil }
        let black = pixels.alpha(center, rows.lowerBound + point)
        guard fill.contains(black) else { return nil }
        for x in stride(from: columns.lowerBound + rows.count / 2, through: columns.upperBound - 1 - rows.count / 2, by: point) {
            for y in [rows.lowerBound + point, rows.upperBound - 1 - point] {
                let (red, green, blue, alpha) = pixels[x, y]
                guard abs(alpha - black) <= 12, max(red, green, blue) <= 12 else { return nil }
            }
        }
        // Its round ends: a point in from them, a pill is under half as tall as it is in the middle.
        for x in [columns.lowerBound + point, columns.upperBound - 1 - point] where inked(x, in: pixels).count * 4 > rows.count * 3 { return nil }
        return Capsule(columns: columns, rows: rows, hue: hue(in: pixels, columns: columns, rows: rows))
    }

    /// The rows of a column inked without a gap round its middle one.
    private static func inked(_ x: Int, in pixels: Pixels) -> Range<Int> {
        let middle = pixels.height / 2
        var top = middle, bottom = middle
        while top > 0, pixels.alpha(x, top - 1) >= fill.lowerBound { top -= 1 }
        while bottom < pixels.height - 1, pixels.alpha(x, bottom + 1) >= fill.lowerBound { bottom += 1 }
        return top..<bottom + 1
    }

    /// The color of what's drawn in a pill, from its strongest pixels: its black takes nothing from it.
    private static func hue(in pixels: Pixels, columns: Range<Int>, rows: Range<Int>) -> Double? {
        var x = 0.0, y = 0.0, colored = 0
        for row in rows {
            for column in columns {
                let (red, green, blue, alpha) = pixels[column, row]
                let most = max(red, green, blue), least = min(red, green, blue)
                guard most * 3 >= alpha, most >= 24, (most - least) * 3 >= most else { continue }
                let angle = hue(red: Double(red), green: Double(green), blue: Double(blue)) * 2 * .pi
                x += cos(angle)
                y += sin(angle)
                colored += 1
            }
        }
        guard colored >= 8 else { return nil }
        let turned = atan2(y, x) / (2 * .pi)
        return turned < 0 ? turned + 1 : turned
    }

    static func hue(red: Double, green: Double, blue: Double) -> Double {
        let most = max(red, green, blue), range = most - min(red, green, blue)
        guard range > 0 else { return 0 }
        let sixth =
            switch most {
            case red: (green - blue) / range
            case green: (blue - red) / range + 2
            default: (red - green) / range + 4
            }
        return (sixth < 0 ? sixth + 6 : sixth) / 6
    }

    /// What the Audio and Video pill shows, by its symbol's color, macOS's own: indigo for the screen (hue
    /// 0.65, read 2026-12-24), orange for the microphone and green for the camera; nothing as it fades in
    /// or out, its symbol gone. Nil for another's: the blue of the apps that can control the Mac is 0.58.
    static func symbols(of capsule: Capsule, scale: CGFloat) -> Set<String>? {
        guard wide.contains(CGFloat(capsule.columns.count) / scale) else { return nil }
        guard let hue = capsule.hue else { return [] }
        return switch hue {
        case 0.62..<0.7: [SharingPillCover.screenSymbol]
        case 0.04..<0.13: [SharingPillCover.microphoneSymbol]
        case 0.3..<0.46: ["video.fill"]
        default: nil
        }
    }

    /// The first column of the status items: the last inked one from the right before a gap too wide to be
    /// between two of them, as the one before the app's own menus is.
    static func itemsStart(in pixels: Pixels, but pill: Range<Int>, gap: Int) -> Int? {
        var start: Int?, empty = 0
        for x in stride(from: pixels.width - 1, through: 0, by: -1) {
            if !pill.contains(x), stride(from: 0, to: pixels.height, by: 2).contains(where: { pixels.alpha(x, $0) >= 16 }) {
                start = x
                empty = 0
            } else {
                empty += 1
                if empty > gap { break }
            }
        }
        return start
    }

    // MARK: The app's titles

    /// A display's menu bars, one for each of its desktops, by the desktop.
    static func menuBars(of display: CGRect, among windows: [BannerCover.Shown]) -> [UInt64: BannerCover.Shown] {
        let bars = windows.filter { isMenuBar($0, of: display) }.flatMap { bar in NotchSpace.desktops(with: bar.id).map { ($0, bar) } }
        return Dictionary(bars, uniquingKeysWith: { first, _ in first })
    }

    /// As wide as the display, at its top, and no taller than a menu bar, as WindowServer has another window at its
    /// level as tall as a display. One that's hidden is above the top.
    static func isMenuBar(_ window: BannerCover.Shown, of display: CGRect) -> Bool {
        window.level == menuBarLevel && window.frame.height < 60 && window.frame.origin == display.origin && window.frame.width == display.width
    }

    /// Those in a menu bar, `camera` where its display's housing is from its left edge.
    static func titles(in bar: BannerCover.Shown, camera: ClosedRange<CGFloat>?, rightToLeft: Bool) -> MenuTitlePicture? {
        guard let still = picture(of: bar.id, in: bar.frame), let pixels = Pixels(still, colors: still.colorSpace) else { return nil }
        return MenuTitlePicture(pixels, scale: CGFloat(pixels.width) / bar.frame.width, camera: camera, rightToLeft: rightToLeft)
    }

    // MARK: Pictures

    /// A picture's pixels, red, green, blue and alpha, the top row first.
    struct Pixels {
        let width: Int
        let height: Int
        var bytes: [UInt8]
        private let colors: CGColorSpace

        init(width: Int, height: Int, colors: CGColorSpace, bytes: [UInt8]) {
            self.width = width
            self.height = height
            self.colors = colors
            self.bytes = bytes
        }

        /// In these colors, or in sRGB's for a picture whose own can't be drawn in.
        init?(_ image: CGImage, colors: CGColorSpace?) {
            guard let space = colors.flatMap({ $0.model == .rgb ? $0 : nil }) ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer in
                guard
                    let context = CGContext(
                        data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            }
            guard drawn else { return nil }
            self.init(width: image.width, height: image.height, colors: space, bytes: bytes)
        }

        func alpha(_ x: Int, _ y: Int) -> Int { Int(bytes[(y * width + x) * 4 + 3]) }

        subscript(x: Int, y: Int) -> (red: Int, green: Int, blue: Int, alpha: Int) {
            let at = (y * width + x) * 4
            return (Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]), Int(bytes[at + 3]))
        }
    }

    private static let menuBarLevel = Int(CGWindowLevelForKey(.mainMenuWindow))

    /// Whether any app may picture a window: asked before each picture, as macOS would ask the user for
    /// Screen Recording for any other.
    private static func isFree(_ window: CGWindowID) -> Bool {
        guard let calls else { return false }
        var value = UnsafeRawPointer(bitPattern: UInt(window))
        guard let list = CFArrayCreate(nil, &value, 1, nil) else { return false }
        let most = UInt32.max
        var free = false
        // This app's own, as SkyLight asks it.
        _ = calls.isFree(audit_token_t(val: (most, most, most, most, most, most, most, most)), list, &free)
        return free
    }

    /// A part of the screen with only that window in it, on nothing.
    private static func picture(of window: CGWindowID, in area: CGRect) -> CGImage? {
        guard let calls, isFree(window) else { return nil }
        var id = window
        guard let pictures = calls.capture(calls.connection(), &id, 1, 0, area)?.takeRetainedValue(), CFArrayGetCount(pictures) > 0,
            let first = CFArrayGetValueAtIndex(pictures, 0)
        else { return nil }
        return Unmanaged<CGImage>.fromOpaque(first).takeUnretainedValue()
    }

    private struct Calls {
        typealias Connection = @convention(c) () -> Int32
        typealias Capture = @convention(c) (Int32, UnsafePointer<CGWindowID>, UInt32, UInt32, CGRect) -> Unmanaged<CFArray>?
        typealias IsFree = @convention(c) (audit_token_t, CFArray, UnsafeMutablePointer<Bool>) -> Int32

        let connection: Connection
        let capture: Capture
        let isFree: IsFree
    }

    private static let calls: Calls? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func call<T>(_ name: String, _: T.Type) -> T? { dlsym(skyLight, name).map { unsafeBitCast($0, to: T.self) } }
        guard let connection = call("SLSMainConnectionID", Calls.Connection.self),
            let capture = call("SLSHWCaptureWindowListInRect", Calls.Capture.self),
            let isFree = call("SLSWindowIDArrayIsDefaultScreenCapturableProxied", Calls.IsFree.self)
        else { return nil }
        return Calls(connection: connection, capture: capture, isFree: isFree)
    }()
}
