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
}

/// The welcome, in the middle of the main display: a black card that shrinks up to the top of the screen
/// and becomes the notch, so where Glance lives is the first thing it shows.
struct TourHello: View {
    @ObservedObject var place: TourHelloPlace
    /// The notch at rest, and its middle from the display's leading edge.
    let resting: CGSize
    let center: CGFloat
    let screen: CGSize
    let start: () -> Void
    let skip: () -> Void
    @State private var height: CGFloat = 340
    @ObservedObject private var accessibility = SystemAccessibility.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 380
    private static let corner: CGFloat = 44
    /// How long the way up takes to look done, and the spring it's on.
    static let flight = 0.5
    static let spring = Animation.spring(response: 0.55, dampingFraction: 0.86)

    var body: some View {
        let phase = place.phase
        let card = CGRect(x: (screen.width - Self.width) / 2, y: (screen.height - height) / 2, width: Self.width, height: height)
        let flies = phase == .gone && !reduceMotion
        let shape = flies ? .resting(resting, x: center) : TourShape(rect: card, corner: Self.corner)
        ZStack {
            Color.black.opacity(phase == .here ? 0.42 : 0)
                .animation(.easeInOut(duration: phase == .here ? 0.35 : 0.5), value: phase)
            // The open notch's own, gone as the card goes up.
            CastShadow(
                shape: RoundedRectangle(cornerRadius: Self.corner, style: .continuous), dark: phase == .here ? OpenShadow.opacity : 0,
                blurs: !accessibility.opaque, stands: true
            )
            .frame(width: Self.width, height: height)
            .animation(.easeOut(duration: phase == .here ? 0.25 : 0.12), value: phase)
            shape
                .fill(.black)
                .opacity(phase == .coming || (phase == .gone && reduceMotion) ? 0 : 1)
                .animation(Self.spring, value: flies)
                .animation(.easeOut(duration: 0.25), value: phase == .here)
            words
                .frame(width: Self.width)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    height = $0
                }
                .opacity(phase == .here ? 1 : 0)
                .animation(phase == .here ? .easeOut(duration: 0.3).delay(0.05) : .easeIn(duration: 0.12), value: phase)
                // Up along with the card, and never past its edges.
                .scaleEffect(flies ? resting.width / Self.width : 1)
                .position(x: flies ? center : screen.width / 2, y: flies ? resting.height / 2 : screen.height / 2)
                .frame(width: screen.width, height: screen.height)
                .clipShape(shape)
                .animation(Self.spring, value: flies)
        }
        .frame(width: screen.width, height: screen.height)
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
