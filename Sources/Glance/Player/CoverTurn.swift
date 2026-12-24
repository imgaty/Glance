//
//  CoverTurn.swift
//  Glance
//
//  Created by Gaty on 11/12/2026.
//

import SwiftUI

/// A new song's cover comes in as Apple's island brings it in, on the Mac and the iPhone: the
/// last one turns over on its upright axis, as a card does, and the new one is on its back, coming
/// round the rest of the way. A song brought on (with next, or by itself as the last one ends)
/// turns one way, its right edge coming forward first; one brought back turns the other.
///
/// Apple's own, in NowPlayingUI's `FlippingArtworkView` and `AnimatableFlipRotation` (macOS 27.3
/// and iOS 27, read from their code): half a turn on one spring, mass 1.25, stiffness 300,
/// damping 25, at half speed, which sets it edge on in 0.18 seconds and flat in 0.38, past by 7% at
/// 0.53, settled by 0.8; a perspective of 0.1, so the near edge only just grows; and the face
/// changed a twentieth of the turn before it's edge on, at 81 degrees, as the change is made on the
/// next frame. The new cover comes in blurred and lit, and clears.
///
/// How it clears is from a recording of the iPhone's island (the user, 2026-12-10), the cover the
/// user asked to copy, measured frame by frame: blurred by 7.8% of its side, clearing evenly over
/// 0.55 seconds; lit white by 0.19, held 0.17 seconds, then fading evenly over 0.24. Apple's
/// code asks for a 15 point blur and a light of 0.3, both gone in 0.15 seconds on an ease out, which
/// isn't what the recording shows.
struct CoverTurn: ViewModifier, Animatable {
    /// How far it has turned, in degrees: half a turn, 180, for each new cover. Animated.
    var angle: Double
    /// Where it's turning to.
    let target: Double
    /// The face showing, counted in half turns: the new cover goes on as it turns to the next.
    let face: Int
    /// Called once the turn is far enough round for the new cover, with its face.
    let reachedEdge: @MainActor (Int) -> Void

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(
                .degrees(Self.shown(angle)), axis: (x: 0, y: 1, z: 0), anchor: .center, anchorZ: 0, perspective: Self.perspective
            )
            .onChange(of: Self.edge(angle: angle, target: target, face: face), initial: true) { _, edge in
                // Changed on the next frame, as Apple's is: just before it's edge on.
                guard let edge else { return }
                Task { @MainActor in reachedEdge(edge) }
            }
    }

    static let perspective: CGFloat = 0.1
    /// How far before edge on the new cover goes on, as a share of half a turn.
    static let swapLead = 0.05

    /// Apple's spring, at the notch's pace.
    static var spring: Animation {
        Animation.interpolatingSpring(mass: 1.25, stiffness: 300, damping: 25, initialVelocity: 0).speed(0.5).paced
    }

    /// Half a turn on, for a song brought on; back, for one brought back.
    static func step(back: Bool) -> Double { back ? 180 : -180 }

    /// The turn as it shows, within a quarter turn of flat either way: past edge on, it's the
    /// other face, coming round.
    static func shown(_ angle: Double) -> Double {
        angle - 180 * (angle / 180).rounded()
    }

    /// The face it's turning to, once it's far enough round for it, or nil.
    static func edge(angle: Double, target: Double, face: Int) -> Int? {
        let next = Int((target / 180).rounded())
        guard next != face else { return nil }
        let middle = Double(next + face) / 2 * 180
        let lead = swapLead * 180
        let reached = next < face ? angle <= middle + lead : angle >= middle - lead
        return reached ? next : nil
    }

    /// The new cover goes on blurred and lit, and both clear together, as in macOS's own Now Playing
    /// activity (FlippingArtworkView in NowPlayingUI): a 15-point blur, whatever the cover's size, and
    /// white at 30% laid on in plus lighter, cleared by one 0.15-second ease out.
    static let blur: CGFloat = 15
    static let light = 0.3
    static var unblur: Animation { .easeOut(duration: 0.15).paced }
    static var unlight: Animation { unblur }

    /// How long the last cover waits for a new song's. Players send a new song's title first and
    /// its cover a moment later, with none in between, as the iPhone's island shows the title before
    /// the cover turns; the last cover stays meanwhile, so the new one turns in when it comes.
    static let coverWait: TimeInterval = 2
}
