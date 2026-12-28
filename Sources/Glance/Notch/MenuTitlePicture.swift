//
//  MenuTitlePicture.swift
//  Glance
//
//  Created by Gaty on 27/12/2026.
//

import AppKit

/// The app's titles as they are in the menu bar, found in a still of it (see `MenuBarStill`): where each one is, and the
/// shape of its letters, which they're shown through when they're moved (see `MenuTitleStage`).
struct MenuTitlePicture: Equatable, Sendable {
    /// The menu bar's, in points.
    var size: CGSize
    var scale: CGFloat
    /// It reads from the right, the Apple menu at its right end.
    var rightToLeft: Bool
    /// As they're read, the Apple menu first.
    var titles: [Title]
    /// The rows with any letters in them, in pixels from the top.
    var rows: Range<Int>
    /// How far along there's room for titles, as they're read: up to the status items.
    var end: CGFloat

    struct Title: Equatable, Sendable {
        /// Its ink, in points from the menu bar's left end.
        var place: ClosedRange<CGFloat>
        /// The box its letters are in, with a little to spare, in points from the menu bar's bottom left corner.
        var box: CGRect
        /// The box's first row, in pixels from the menu bar's top, and its width in pixels.
        var firstRow: Int
        var width: Int
        /// How solid each pixel's shown, the top row first.
        var ink: [UInt8]

        var height: Int { width == 0 ? 0 : ink.count / width }

        /// Its letters with a pixel more all round.
        var wider: Title {
            var wide = self
            for at in ink.indices where ink[at] > 0 {
                let (x, y) = (at % width, at / width)
                for row in max(y - 1, 0)...min(y + 1, height - 1) {
                    for column in max(x - 1, 0)...min(x + 1, width - 1) { wide.ink[row * width + column] = 255 }
                }
            }
            return wide
        }

        /// A picture of the box in the display's own colors, by each pixel's row of the menu bar and its ink.
        func image(colors: CGColorSpace, _ pixel: (Int, UInt8) -> SIMD4<UInt8>) -> CGImage? {
            var bytes = [UInt8](repeating: 0, count: ink.count * 4)
            for at in ink.indices {
                let color = pixel(firstRow + at / width, ink[at])
                for part in 0..<4 { bytes[at * 4 + part] = color[part] }
            }
            return CGDataProvider(data: Data(bytes) as CFData).flatMap {
                CGImage(
                    width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colors,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil, shouldInterpolate: false,
                    intent: .defaultIntent)
            }
        }
    }

    /// Closer than this, words are of one title; further than this, they aren't titles next to each other. macOS sets
    /// titles 14 to 20 points apart.
    private static let wordGap: CGFloat = 8
    private static let widestGap: CGFloat = 30
    /// The Apple menu begins no further in than this, and nothing's ever this far in before it.
    private static let farthestStart: CGFloat = 40
    private static let empty: CGFloat = 8

    /// Those of a menu bar in a still of all of it, `camera` where its housing is, if it has one. Nil with no titles to
    /// tell from what else is there.
    init?(_ pixels: MenuBarStill.Pixels, scale: CGFloat, camera: ClosedRange<CGFloat>?, rightToLeft: Bool = false) {
        let (width, height) = (pixels.width, pixels.height)
        guard scale > 0, width > 0, height > 0, CGFloat(width) > Self.farthestStart * scale else { return nil }
        /// A column as it's read: counted from the right where that's where it starts.
        func column(_ x: Int) -> Int { rightToLeft ? width - 1 - x : x }
        // Each pixel less what the menu bar has there with nothing on it: nothing, or a background of its own.
        var ink = [UInt8](repeating: 0, count: width * height), most = 0
        pixels.bytes.withUnsafeBufferPointer { bytes in
            let nothing = column(Int(Self.empty * scale))
            for y in 0..<height {
                let ground = (y * width + nothing) * 4
                for x in 0..<width {
                    let at = (y * width + x) * 4
                    var far = 0
                    for part in 0..<4 { far = max(far, abs(Int(bytes[at + part]) - Int(bytes[ground + part]))) }
                    ink[y * width + x] = UInt8(far)
                    most = max(most, far)
                }
            }
        }
        guard most > 24 else { return nil }
        let faint = most / 24
        var runs: [Range<Int>] = []
        for x in 0..<width where stride(from: 0, to: height, by: 1).contains(where: { Int(ink[$0 * width + column(x)]) > faint }) {
            if let run = runs.last, CGFloat(x - run.upperBound) < Self.wordGap * scale {
                runs[runs.count - 1] = run.lowerBound..<x + 1
            } else {
                runs.append(x..<x + 1)
            }
        }
        let housing = camera.map { rightToLeft ? CGFloat(width) / scale - $0.upperBound...CGFloat(width) / scale - $0.lowerBound : $0 }
        guard let first = runs.first, CGFloat(first.lowerBound) <= Self.farthestStart * scale else { return nil }
        // One after another, and on after the camera, as far from it as macOS begins there.
        var count = 1
        while count < runs.count {
            let from = CGFloat(runs[count - 1].upperBound) / scale, to = CGFloat(runs[count].lowerBound) / scale
            let crosses = housing.map { from <= $0.lowerBound && to >= $0.upperBound && abs(to - $0.upperBound - MenuTitleLayout.margin) <= 4 } ?? false
            guard to - from <= Self.widestGap || crosses else { break }
            count += 1
        }
        var end = count < runs.count ? CGFloat(runs[count].lowerBound) / scale : CGFloat(width) / scale
        // Right up to the menu bar's end, the status items are among them, with nothing to tell which they are. Before
        // the camera there are none.
        if count == runs.count, runs.count > 1, CGFloat(width - runs[count - 1].upperBound) < Self.widestGap * 2 * scale {
            guard let housing else { return nil }
            count = runs.prefix { CGFloat($0.upperBound) / scale <= housing.lowerBound }.count
            end = housing.upperBound
        }
        runs = Array(runs.prefix(count))
        guard !runs.isEmpty else { return nil }
        let inked = (0..<height).filter { y in runs.contains { $0.contains { Int(ink[y * width + column($0)]) > faint } } }
        guard let top = inked.first, let bottom = inked.last else { return nil }
        let rows = max(top - 2, 0)..<min(bottom + 3, height)
        self.init(
            size: CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale), scale: scale, rightToLeft: rightToLeft,
            titles: runs.map { run in
                let left = rightToLeft ? width - run.upperBound : run.lowerBound, right = rightToLeft ? width - run.lowerBound : run.upperBound
                let columns = max(left - 2, 0)..<min(right + 2, width)
                return Title(
                    place: CGFloat(left) / scale...CGFloat(right) / scale,
                    box: CGRect(
                        x: CGFloat(columns.lowerBound) / scale, y: CGFloat(height - rows.upperBound) / scale, width: CGFloat(columns.count) / scale,
                        height: CGFloat(rows.count) / scale),
                    firstRow: rows.lowerBound, width: columns.count,
                    // A letter's soft edge nearly whole, or it would come out thin. Of the most there is, as a menu bar
                    // on a display that isn't in use is dim.
                    ink: rows.flatMap { y in columns.map { x in UInt8(min(Int(ink[y * width + x]) * 3 * 255 / most, 255)) } })
            },
            rows: top..<bottom + 1, end: end)
    }

    init(size: CGSize, scale: CGFloat, rightToLeft: Bool, titles: [Title], rows: Range<Int>, end: CGFloat) {
        (self.size, self.scale, self.rightToLeft, self.titles, self.rows, self.end) = (size, scale, rightToLeft, titles, rows, end)
    }

    /// Whether it's of the same titles in the same places, however bright they are.
    func isSame(as other: MenuTitlePicture) -> Bool {
        guard size == other.size, scale == other.scale, rows == other.rows, titles.map(\.place) == other.titles.map(\.place) else { return false }
        return zip(titles, other.titles).allSatisfy { mine, theirs in
            guard mine.ink.count == theirs.ink.count else { return false }
            let changed = zip(mine.ink, theirs.ink).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 96 ? 1 : 0) }
            return changed * 50 <= mine.ink.count
        }
    }

    /// How far right of its own place each title goes, or left if negative, to keep clear of the closed notch. All of
    /// it from the menu bar's left end.
    func shifts(camera: ClosedRange<CGFloat>?, bare: ClosedRange<CGFloat>, notch: ClosedRange<CGFloat>) -> [CGFloat] {
        func read(_ range: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> { rightToLeft ? size.width - range.upperBound...size.width - range.lowerBound : range }
        let along = MenuTitleLayout.shifts(
            of: titles.map { read($0.place) }, camera: camera.map(read), bare: read(bare), notch: read(notch), end: end, pixel: 1 / scale)
        return rightToLeft ? along.map { -$0 } : along
    }
}
