//
//  BeatingTests.swift
//  GlanceTests
//
//  Created by Gaty on 19/12/2026.
//

import AppKit
import SwiftUI
import Testing

@testable import Glance

/// What moves by itself without keeping the Mac busy: what's drawn a few times a second, and the page
/// under Settings' picture of the notch.
@MainActor
struct BeatingTests {
    private final class Count { var draws = 0 }

    private func draws(every: TimeInterval, paused: Bool, for seconds: Double) async -> Int {
        let count = Count()
        let view = Beating(every: every, paused: paused) { _ in
            let _ = count.draws += 1
            Color.red
        }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 20, height: 20), styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: 20, height: 20))
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(0.3))
        let before = count.draws
        try? await Task.sleep(for: .seconds(seconds))
        let drawn = count.draws - before
        window.close()
        return drawn
    }

    @Test func drawsOnceABeat() async {
        // Ten a second for a second: never more, and fewer only on a busy Mac.
        let drawn = await draws(every: 0.1, paused: false, for: 1)
        #expect(drawn >= 3 && drawn <= 12)
    }

    @Test func drawsNothingPaused() async {
        #expect(await draws(every: 0.05, paused: true, for: 0.5) == 0)
    }

    /// Core Animation's round is the one `offset` describes, at every moment of it.
    @Test func thePageScrollsAsDescribed() throws {
        let travel: CGFloat = 560
        let animation = ScrollingPage.animation(travel: travel)
        let whole = ScrollingPage.round(travel: travel)
        #expect(animation.duration == whole)
        #expect(whole == 43)
        let values = try #require(animation.values as? [NSNumber]).map { CGFloat($0.doubleValue) }
        let times = try #require(animation.keyTimes).map(\.doubleValue)
        let curves = try #require(animation.timingFunctions)
        #expect(values.count == times.count && curves.count == values.count - 1)
        for step in 0..<430 {
            let time = Double(step) / 10
            let place = time / whole
            let part = max(times.lastIndex { $0 <= place } ?? 0, 0)
            let share = (place - times[part]) / (times[part + 1] - times[part])
            // Its control points a third apart, the curve's time runs evenly.
            var one: [Float] = [0, 0], two: [Float] = [0, 0]
            curves[part].getControlPoint(at: 1, values: &one)
            curves[part].getControlPoint(at: 2, values: &two)
            let eased = 3 * pow(1 - share, 2) * share * Double(one[1]) + 3 * (1 - share) * share * share * Double(two[1]) + pow(share, 3)
            let shown = values[part] + (values[part + 1] - values[part]) * CGFloat(eased)
            #expect(abs(-shown - ScrollingPage.offset(at: time, travel: travel)) < 0.01, "\(time) s")
        }
    }

    @Test func aPageThatFitsDoesNotScroll() {
        #expect(ScrollingPage.offset(at: 12, travel: 0) == 0)
    }

    /// It starts from where the page's clock is, and holds still there with Reduce Motion on.
    @Test func thePageGoesOnFromItsClock() throws {
        let context = CGContext(
            data: nil, width: 20, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        let image = try #require(context?.makeImage())
        let clock = ScrollClock()
        let page = ScrollingPage.Page(frame: CGRect(x: 0, y: 0, width: 10, height: 100))
        page.show(ScrollingPage(picture: image, scale: 2, travel: 500, clock: clock, scrolls: true))
        let layer = try #require(page.layer?.sublayers?.first)
        #expect(layer.animation(forKey: "scroll") != nil)
        #expect(layer.bounds.size == CGSize(width: 10, height: 600))
        page.show(ScrollingPage(picture: image, scale: 2, travel: 500, clock: clock, scrolls: false))
        #expect(layer.animation(forKey: "scroll") == nil)
    }
}
