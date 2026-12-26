//
//  PillBackgroundTests.swift
//  GlanceTests
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// What's shown over a pill that can't be hidden: the menu bar's own background, from beside it. The user,
/// 2026-12-24, of the pictures there were: "they are draggable, and when clicking they show".
@MainActor
@Suite("The background over a pill")
struct PillBackgroundTests {
    @Test("Every row over a pill shows the one just above it, or just under it, and the rest of the menu bar is left as it is")
    func rows() throws {
        let colors = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        for (height, scale) in [(33.0, 2.0), (30, 2), (30, 1), (24, 2)] {
            for fromAbove in [true, false] {
                let map = try #require(PillBackground.map(fromAbove: fromAbove, height: height, scale: scale, colors: colors))
                let bytes = try #require(map.dataProvider?.data as Data?)
                #expect(map.height == Int(height * scale) && map.colorSpace == colors)
                for row in 0..<map.height {
                    let place = (Double(row) + 0.5) / scale, red = bytes[row * 4], solid = bytes[row * 4 + 2]
                    // Where it isn't solid too, or macOS shows a line of the pill between the last row that is and the next.
                    let far = Double(bytes[row * 4 + 1]) / 255 * height
                    let wanted = max(fromAbove ? place - PillBackground.above : height - PillBackground.under - place, 0)
                    // All of a pill, 24 points tall in the middle, and neither of the rows shown.
                    let isOver = place > PillBackground.above + PillBackground.apart && place < height - PillBackground.under - PillBackground.apart
                    if height > 24, abs(place - height / 2) < 12 { #expect(isOver) }
                    #expect(red == 0 && solid == (isOver ? 255 : 0))
                    #expect(abs(far - wanted) < 0.1, "row \(row) of \(height) shows what's \(far) away")
                }
            }
        }
    }

    @Test("It's as tall as the menu bar, drawn by macOS, and can't be dragged away")
    func strip() throws {
        let display = CGRect(x: 1512, y: 0, width: 2304, height: 1296)
        // The pill, 24 points tall in the middle of 33, and a point round it.
        #expect(PillCover.strip(over: CGRect(x: 3000, y: 3, width: 48, height: 27), on: display) == CGRect(x: 3000, y: 0, width: 48, height: 33))
        // Where one's to come, but for the last point.
        #expect(PillCover.strip(over: CGRect(x: 3000, y: 0, width: 56, height: 32), on: display) == CGRect(x: 3000, y: 0, width: 56, height: 32))
        let layers = try #require(PillBackground.layers(size: CGSize(width: 48, height: 33), scale: 2, colors: CGColorSpaceCreateDeviceRGB()))
        #expect(layers.count == 2 && layers.allSatisfy { $0.frame == CGRect(x: 0, y: 0, width: 48, height: 33) && $0.filters?.count == 1 && $0.sublayers?.count == 1 })
        #expect(layers[0].mask == nil && layers[1].mask != nil)
        #expect(!ClickStop().mouseDownCanMoveWindow)
    }
}
