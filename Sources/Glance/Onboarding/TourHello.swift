//
//  TourHello.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import SwiftUI

/// Where the welcome is: on its way in, there, or gone up to be the notch.
@MainActor
final class TourHelloPlace: ObservableObject {
    enum Phase { case coming, here, gone }
    @Published var phase = Phase.coming
    /// As tall as its words make it.
    @Published fileprivate var height: CGFloat = 340
    /// The notch at rest, and its middle from the display's leading edge.
    let resting: CGSize
    let center: CGFloat
    /// There's a camera in it, so it's there already.
    let hasCamera: Bool
    let screen: CGSize

    init(resting: CGSize, center: CGFloat, hasCamera: Bool, screen: CGSize) {
        (self.resting, self.center, self.hasCamera, self.screen) = (resting, center, hasCamera, screen)
    }

    /// It's on it.
    @Published fileprivate(set) var run: TourRun?
    private var made: (height: CGFloat, ends: Double, frames: TourFrames)?

    /// When the lessons' card comes out of its splash, which that draws from there on, by the flight's own time.
    var handsOver: Double { flight.takesOver + TourFlight.pours }

    /// Works out its way up before it's asked to leave: to the lessons, or all of it, with nothing after.
    func prepare(whole: Bool = false) async -> TourFrames {
        let flight = flight, ends = whole ? flight.ends : handsOver, height = height
        if let made, made.height == height, made.ends == ends { return made.frames }
        let frames = await Task.detached(priority: .userInitiated) {
            TourFrames(lasts: ends * TourFlight.pace + (whole ? 0 : 1.0 / 60), goes: !whole) { TourFlightShape(flight: flight, time: $0 / TourFlight.pace).path(in: .zero) }
        }.value
        made = (height, ends, frames)
        return frames
    }

    /// Off, at a moment on the display's clock; still, with Reduce Motion on.
    func leaves(_ frames: TourFrames?, at begins: Double) {
        run = frames.map { TourRun(frames: $0, begins: begins) }
        phase = .gone
    }

    /// Its way up from there.
    var flight: TourFlight {
        let card = CGRect(x: (screen.width - TourHello.width) / 2, y: (screen.height - height) / 2, width: TourHello.width, height: height)
        return TourFlight(card: card, corner: TourHello.corner, notch: resting, center: center, isThere: hasCamera)
    }
}

/// The welcome, in the middle of the main display: a black card that folds into a ball, goes up to the top of
/// the screen and flows into the notch, or becomes it, so where Glance lives is the first thing it shows.
struct TourHello: View {
    @ObservedObject var place: TourHelloPlace
    let start: () -> Void
    let skip: () -> Void
    /// Since it left.
    @State private var time = 0.0
    @ObservedObject private var accessibility = SystemAccessibility.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 380
    fileprivate static let corner: CGFloat = 44
    /// Until its words are out of sight, which go with it no further.
    private static let folds = 0.12

    var body: some View {
        let phase = place.phase, screen = place.screen, flight = place.flight
        let flies = phase == .gone && !reduceMotion, waits = phase == .coming && !reduceMotion
        ZStack {
            TourDim(dark: phase == .here ? 0.42 : 0, takes: phase == .here ? 0.35 : 0.5)
            ZStack {
                // The open notch's own, gone as the card folds.
                CastShadow(
                    shape: RoundedRectangle(cornerRadius: Self.corner, style: .continuous), dark: phase == .here ? OpenShadow.opacity : 0,
                    blurs: !accessibility.opaque, stands: true
                )
                .frame(width: flight.card.width, height: flight.card.height)
                .scaleEffect(flies ? flight.radius * 2 / flight.card.width : 1)
                .animation(.easeOut(duration: phase == .here ? 0.25 : 0.12), value: phase)
                // Once it's gone there's nothing left of it, or it's the notch.
                TourBlack(still: TourFlightLeft(flight: flight, isGone: flies), run: place.run)
                    .opacity(phase == .coming || (phase == .gone && reduceMotion) ? 0 : 1)
                    .animation(.easeOut(duration: 0.25), value: phase)
                words
                    .frame(width: Self.width)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        place.height = $0
                    }
                    .modifier(TourFold(shape: TourFlightShape(flight: flight, time: time)))
                    .opacity(phase == .here ? 1 : 0)
                    .animation(phase == .here ? .easeOut(duration: 0.3).delay(0.05) : .easeIn(duration: 0.1), value: phase)
            }
            .frame(width: screen.width, height: screen.height)
            // In with a little bounce.
            .scaleEffect(waits ? 0.88 : 1)
            .animation(.spring(response: 0.42, dampingFraction: 0.6), value: waits)
        }
        .frame(width: screen.width, height: screen.height)
        .onChange(of: flies) { if flies { withAnimation(.linear(duration: Self.folds * TourFlight.pace)) { time = Self.folds } } }
        .environment(\.colorScheme, .dark)
        .environment(\.controlActiveState, .key)
        .ignoresSafeArea()
    }

    private var words: some View {
        VStack(spacing: 0) {
            TourIcon(size: 77)
            Text("Welcome to Glance")
                .font(.system(size: 26, weight: .bold))
                .padding(.top, 22)
            Text("It lives in the notch, at the top of your screen.")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.62))
                .padding(.top, 6)
            Button(action: start) { Text("Continue").frame(minWidth: 120) }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 27)
            Button("Skip", action: skip)
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.62))
                .keyboardShortcut(.cancelAction)
                .padding(.top, 14)
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        // As far from what's drawn to the top and the bottom as the longest line is from the sides.
        .padding(.horizontal, 32)
        .padding(.vertical, 36)
        .allowsHitTesting(place.phase == .here)
    }
}

/// The welcome's card before it leaves, and after: the notch at rest where it ends in that.
private struct TourFlightLeft: Shape {
    let flight: TourFlight
    let isGone: Bool

    func path(in _: CGRect) -> Path { TourFlightShape(flight: flight, time: isGone ? flight.ends : 0).path(in: .zero) }
}
