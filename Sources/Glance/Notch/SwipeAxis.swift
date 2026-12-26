//
//  SwipeAxis.swift
//  Glance
//
//  Created by Gaty on 26/12/2026.
//

import SwiftUI

/// Which way two fingers go, as AppKit tells it for what scrolls both ways: each movement by its own longer side until
/// they've come some way, then all of them by the longer side of that, until they rest. How far and how long are its own
/// (`_NSScrollingPredominantAxisFilter`, macOS 27.4).
struct SwipeAxis {
    /// In points and in seconds.
    static let settles: CGFloat = 10, rest = 0.6

    /// Since they landed, or last rested.
    private var gone = CGVector.zero
    private var last = 0.0
    private var settled: Axis?

    /// The way of all of it so far, or nil before any.
    var whole: Axis? { gone == .zero ? nil : settled ?? Self.longer(gone) }

    /// The way this movement counts. A row only goes sideways: over one, fingers that have gone further along it than up
    /// or down never leave it standing, however they started.
    mutating func read(right: CGFloat, down: CGFloat, overRow: Bool, at now: TimeInterval) -> Axis {
        if now - last >= Self.rest { self = SwipeAxis() }
        last = now
        gone = CGVector(dx: gone.dx + right, dy: gone.dy + down)
        if settled == nil, hypot(gone.dx, gone.dy) >= Self.settles { settled = Self.longer(gone) }
        if overRow, settled == .vertical { settled = Self.longer(gone) }
        return settled ?? Self.longer(CGVector(dx: right, dy: down))
    }

    private static func longer(_ way: CGVector) -> Axis { abs(way.dx) > abs(way.dy) ? .horizontal : .vertical }
}
