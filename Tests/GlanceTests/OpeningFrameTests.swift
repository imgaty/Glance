//
//  OpeningFrameTests.swift
//  GlanceTests
//
//  Created by Gaty on 21/12/2026.
//

import AppKit
import SwiftUI
import Testing

@testable import Glance

/// What the notch no longer does on every frame as it opens (see `NotchPanel`, `AppBadge` and
/// `onDemoHover`), and that it looks and answers as it did.
@MainActor
@Suite("What the notch leaves out of each frame as it opens")
struct OpeningFrameTests {
    private func panel(_ view: some View, size: CGSize) -> (NSPanel, NSView) {
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        return (panel, host)
    }

    private func pixels(_ view: some View, side: CGFloat) throws -> [UInt8] {
        let (panel, host) = panel(view.frame(width: side, height: side), size: CGSize(width: side.rounded(.up), height: side.rounded(.up)))
        defer { panel.close() }
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return Array(UnsafeBufferPointer(start: try #require(rep.bitmapData), count: rep.bytesPerRow * rep.pixelsHigh))
    }

    @Test("The app's badge, drawn once, is the picture macOS draws at that size", arguments: [PlayerLayout.top, .side])
    func badgeLooksTheSame(_ layout: PlayerLayout) throws {
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Music.app")
        let side = HeroArtwork.badgeMark(on: layout.artwork)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let badge = try #require(AppBadge.image(icon, side: side, scale: scale))
        let drawn = try pixels(Image(nsImage: badge).resizable(), side: side), before = try pixels(Image(nsImage: icon).resizable(), side: side)
        try #require(drawn.count == before.count)
        #expect(before.contains { $0 > 0 })
        let most = zip(drawn, before).map { abs(Int($0) - Int($1)) }.max() ?? 255
        #expect(most <= 2, "the badge is \(most) of 255 off")
    }

    @Test("Tab's order is worked out by AppKit, when it's pressed")
    func tabOrderIsLeftToAppKit() {
        let panel = NotchPanel(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        defer { panel.close() }
        #expect(panel.autorecalculatesKeyViewLoop)
    }

    @MainActor private final class Spot: ObservableObject {
        @Published var pointer: CGPoint?
        @Published var x: CGFloat = 20
        var said: [Bool] = []
        var made = 0
    }

    private struct Moving: View {
        @ObservedObject var spot: Spot
        var body: some View {
            Lit(spot: spot).equatable()
                .frame(width: 20, height: 20).position(x: spot.x, y: 20)
                .coordinateSpace(.named(NotchView.bodySpace))
                .environment(\.demoPointer, spot.pointer)
        }
    }

    private struct Lit: View, @MainActor Equatable {
        let spot: Spot
        @Environment(\.demoPointer) private var pointer
        @State private var lit = false
        static func == (a: Self, b: Self) -> Bool { a.spot === b.spot }
        var body: some View {
            spot.made += 1
            return Color.white.opacity(lit ? 1 : 0.5).onDemoHover(pointer) {
                spot.said.append($0)
                lit = $0
            }
        }
    }

    @Test("The tour's pointer lights a button, whichever of them moves; without one, a moving button isn't made again")
    func demoPointerLightsButtons() async throws {
        let spot = Spot()
        let (panel, host) = panel(Moving(spot: spot), size: CGSize(width: 200, height: 40))
        defer { panel.close() }
        func settle() async throws {
            for _ in 0..<4 {
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(15))
            }
        }
        try await settle()
        // Its first change of any kind settles what it starts with.
        spot.x = 15
        try await settle()
        let made = spot.made
        for x in stride(from: CGFloat(20), through: 120, by: 10) {
            spot.x = x
            try await settle()
        }
        #expect(spot.made == made, "a moving button was made \(spot.made - made) times again")
        #expect(!spot.said.contains(true))
        spot.said = []
        spot.pointer = CGPoint(x: 60, y: 20)
        try await settle()
        #expect(spot.said.isEmpty)
        spot.pointer = CGPoint(x: 120, y: 20)
        try await settle()
        #expect(spot.said == [true])
        spot.x = 60
        try await settle()
        #expect(spot.said == [true, false])
        spot.x = 118
        try await settle()
        spot.pointer = nil
        try await settle()
        #expect(spot.said == [true, false, true, false])
    }
}
