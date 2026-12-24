//
//  TourLiquid.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import SwiftUI

/// Black that moves as a liquid does (the user, 2026-12-24: "make that window a ball and slide it into the notch
/// and like flow like liquid"): what comes close runs together, and what draws apart hangs by a neck until it
/// parts. Each part tells how far a point is from it, those are joined softly, and the outline is where that's
/// nothing.
struct Liquid {
    /// A rounded rectangle.
    struct Block {
        var rect: CGRect
        var corner: CGFloat

        func distance(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            let corner = min(corner, rect.width / 2, rect.height / 2)
            let across = abs(x - rect.midX) - rect.width / 2 + corner, down = abs(y - rect.midY) - rect.height / 2 + corner
            return hypot(max(across, 0), max(down, 0)) + min(max(across, down), 0) - corner
        }
    }

    /// A ball, or an egg, with a tail under it.
    struct Drop {
        var middle: CGPoint
        var size: CGSize
        /// The ball's, before it's squashed to that size.
        var radius: CGFloat
        /// How far under its middle the tail ends, and how round it is there.
        var tail: CGFloat
        var tip: CGFloat

        func distance(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            let wide = 2 * radius / size.width, tall = 2 * radius / size.height
            return ball(abs(x - middle.x) * wide, (y - middle.y) * tall) / max(wide, tall)
        }

        /// Two circles and the sides that touch both.
        private func ball(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            let slant = (radius - tip) / max(tail, 0.001)
            guard slant < 1 else { return hypot(x, y) - radius }
            let side = sqrt(1 - slant * slant), along = side * y - slant * x
            if along < 0 { return hypot(x, y) - radius }
            if along > side * tail { return hypot(x, y - tail) - tip }
            return side * x + slant * y - radius
        }
    }

    /// What the notch hasn't taken in yet: the end of a circle under it, no wider than that to either side.
    struct Hump {
        var bottom: CGPoint
        var radius: CGFloat
        var side: CGFloat

        func distance(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            max(hypot(x - bottom.x, y - bottom.y + radius) - radius, abs(x - bottom.x) - side)
        }
    }

    /// The card, or what it folds into, and how much of that is a drop by now.
    var block: Block?
    var hump: Hump?
    var drop: Drop?
    var isDrop: CGFloat = 0
    var notch: Block?
    /// How close two parts run together.
    var reach: CGFloat
    /// How close one runs together with the top of the screen: a drop is drawn in as by a ceiling, and a notch's
    /// sides flare out into it, by just as much as they do at rest (see `TourShape`).
    var top: CGFloat = 0

    static func join(_ one: CGFloat, _ other: CGFloat, _ reach: CGFloat) -> CGFloat {
        guard reach > 0.01 else { return min(one, other) }
        let near = max(reach - abs(one - other), 0) / reach
        return min(one, other) - near * near * reach / 4
    }

    func distance(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        var far = CGFloat.greatestFiniteMagnitude
        switch (hump?.distance(x, y) ?? block?.distance(x, y), drop?.distance(x, y)) {
        case (let whole?, let drop?): far = whole * (1 - isDrop) + drop * isDrop
        case (let one?, nil), (nil, let one?): far = one
        case (nil, nil): break
        }
        if let notch { far = Self.join(far, notch.distance(x, y), reach) }
        // A little above it, so nothing is drawn along it.
        return top > 0 ? Self.join(far, y + 0.1, top) : far
    }

    private var bounds: CGRect {
        var all = block?.rect ?? .null
        if let hump { all = all.union(CGRect(x: hump.bottom.x - hump.side, y: 0, width: hump.side * 2, height: max(hump.bottom.y, 0))) }
        if let drop {
            all = all.union(
                CGRect(
                    x: drop.middle.x - drop.size.width / 2, y: drop.middle.y - drop.size.height / 2, width: drop.size.width,
                    height: drop.size.height / 2 + max(drop.size.height / 2, drop.tail + drop.tip)))
        }
        if let notch { all = all.union(notch.rect) }
        let around = max(reach, top) * 0.65 + 2
        all = all.insetBy(dx: -around, dy: -around)
        return CGRect(x: all.minX, y: max(all.minY, 0), width: all.width, height: all.maxY - max(all.minY, 0))
    }

    /// The outline, followed from one side to the next of a grid's squares, each crossed where the distance is
    /// nothing. `step` is the squares' own side: a circle as small as the notch's corners is within a tenth of a
    /// point of round.
    func path(step: CGFloat = 3) -> Path {
        let area = bounds
        guard !area.isNull, area.width > 0, area.height > 0 else { return Path() }
        // One more on every side, outside it all, for the outline to close there, as along the top of the screen.
        let columns = Int((area.width / step).rounded(.up)) + 3, rows = Int((area.height / step).rounded(.up)) + 3
        var far = [CGFloat](repeating: 1, count: columns * rows)
        for row in 1..<rows - 1 {
            for column in 1..<columns - 1 {
                far[row * columns + column] = distance(area.minX + CGFloat(column - 1) * step, area.minY + CGFloat(row - 1) * step)
            }
        }
        // By the side it leaves a square from, where it goes next: each side by the point it starts at, going
        // across first, then down.
        var next = [Int](repeating: -1, count: far.count * 2)
        for row in 0..<rows - 1 {
            for column in 0..<columns - 1 {
                let here = row * columns + column
                let inside = (far[here] < 0, far[here + 1] < 0, far[here + columns + 1] < 0, far[here + columns] < 0)
                let top = here * 2, bottom = (here + columns) * 2, left = here * 2 + 1, right = (here + 1) * 2 + 1
                switch inside {
                case (true, true, true, true), (false, false, false, false): break
                case (true, false, false, false): next[left] = top
                case (false, true, false, false): next[top] = right
                case (true, true, false, false): next[left] = right
                case (false, false, true, false): next[right] = bottom
                case (true, false, true, false): (next[left], next[right]) = (top, bottom)
                case (false, true, true, false): next[top] = bottom
                case (true, true, true, false): next[left] = bottom
                case (false, false, false, true): next[bottom] = left
                case (true, false, false, true): next[bottom] = top
                case (false, true, false, true): (next[top], next[bottom]) = (right, left)
                case (true, true, false, true): next[bottom] = right
                case (false, false, true, true): next[right] = left
                case (true, false, true, true): next[right] = top
                case (false, true, true, true): next[top] = left
                }
            }
        }
        func place(_ side: Int) -> CGPoint {
            let start = side / 2, down = side % 2 == 1, from = far[start], to = far[start + (down ? columns : 1)], along = from / (from - to)
            let column = CGFloat(start % columns - 1) + (down ? 0 : along), row = CGFloat(start / columns - 1) + (down ? along : 0)
            return CGPoint(x: area.minX + column * step, y: max(area.minY + row * step, 0))
        }
        var path = Path()
        for start in next.indices where next[start] >= 0 {
            var side = start
            path.move(to: place(side))
            while next[side] >= 0 {
                (side, next[side]) = (next[side], -1)
                path.addLine(to: place(side))
            }
            path.closeSubpath()
        }
        return path
    }
}

/// How something goes from one place to another: from rest up to speed, on at that speed, and down to rest again
/// (the user, 2026-12-24: "it should speed up, reach terminal velocity and slow down").
struct TourTrip {
    let far: CGFloat
    let speedsUp: Double
    let keeps: Double
    let slows: Double
    /// How far it goes back first, as before a jump, and how long until it's off.
    let dips: CGFloat
    private let waits: Double
    /// Points a second, on a way long enough to get to it.
    static let fastest = 2200.0

    init(far: CGFloat, fastest: Double = Self.fastest, dips: CGFloat = 0) {
        (self.far, self.dips) = (far, dips)
        waits = dips > 0 ? 0.11 : 0
        let part = min(max((far / 600).squareRoot(), 0.58), 1)
        (speedsUp, slows) = (0.18 * part, 0.2 * part)
        keeps = max(far / fastest - (speedsUp + slows) / 2, 0.04)
    }

    var takes: Double { waits + speedsUp + keeps + slows }
    private var top: Double { far / (speedsUp / 2 + keeps + slows / 2) }

    /// How far it has gone, and how fast it goes, points a second.
    func gone(at time: Double) -> CGFloat {
        let now = time - waits, back = min(max(time / (waits * 2.4 + 0.001), 0), 1)
        return way(at: now) - dips * pow(sin(.pi * back), 2)
    }
    private func way(at now: Double) -> CGFloat {
        // What a speed that eases in or out adds up to, as a share of the same time at full speed.
        func ramp(_ part: Double) -> Double { part * part * part - part * part * part * part / 2 }
        if now <= 0 { return 0 }
        if now >= takes - waits { return far }
        if now < speedsUp { return top * speedsUp * ramp(now / speedsUp) }
        if now < speedsUp + keeps { return top * (now - speedsUp / 2) }
        return far - top * slows * ramp((takes - waits - now) / slows)
    }
    func speed(at time: Double) -> CGFloat {
        let now = time - waits
        return top * TourFlight.ease(0, speedsUp, now) * (1 - TourFlight.ease(speedsUp + keeps, takes - waits, now))
    }
}

/// A card's way into the notch: it folds into a ball, goes up as a drop, and as it touches the notch, or the top of
/// the screen where there's none, it spreads, its bottom going on as fast as it came (the user, 2026-12-24: "when
/// collapsing the ball into the notch shape, make it smoother"). All of it told by the time since it left.
struct TourFlight {
    let card: CGRect
    let corner: CGFloat
    /// The notch at rest, and its middle from the leading edge.
    let notch: CGSize
    let center: CGFloat
    /// There to be flown into, or made of what comes, against the top of the screen.
    let isThere: Bool
    /// The ball it folds into.
    let radius: CGFloat
    let trip: TourTrip
    /// When it touches, and how far down its middle is then.
    let touch: Double
    private let level: CGFloat
    /// How it spreads from there, from 0 to 1, and how fast it does at first, a second.
    private let spring: Spring
    private let speed: Double

    /// How much longer it's shown to take than it's told in, and a card on its way out of the notch too (the user,
    /// 2026-12-24: "a TINY BIT too fast").
    static let pace = 1.15
    /// It leaves while it still folds.
    private static let leaves = 0.03
    static let reach: CGFloat = 46
    /// From touching until it's still.
    private static let settles = 0.75

    init(card: CGRect, corner: CGFloat, notch: CGSize, center: CGFloat, isThere: Bool) {
        (self.card, self.corner, self.notch, self.center, self.isThere) = (card, corner, notch, center, isThere)
        radius = min(40, card.height / 2.6)
        level = (isThere ? notch.height : 0) + radius * 0.86
        // It would go on a little further, so it has some of its speed left to spread with. From close by, it dips
        // first, as before a jump.
        let there = card.midY - level
        trip = TourTrip(far: there + (isThere ? 44 : 40), dips: there < 300 ? 16 : 0)
        var (before, after) = (0.0, trip.takes)
        for _ in 0..<18 {
            let middle = (before + after) / 2
            if trip.gone(at: middle) < there { before = middle } else { after = middle }
        }
        touch = Self.leaves + after
        let bottom = level + radius
        spring = isThere ? Spring(response: 0.34, dampingRatio: 0.42) : Spring(response: 0.4, dampingRatio: 0.66)
        speed = trip.speed(at: after) / (isThere ? bottom - notch.height : bottom * log(bottom / notch.height))
    }

    /// How far it has spread, a while after it touched.
    private func spread(after time: Double) -> Double { time > 0 ? spring.value(target: 1.0, initialVelocity: speed, time: time) : 0 }

    /// When it's as large as the notch at rest, which can take over from it, or most of it is in the one there.
    var lands: Double {
        let all = isThere ? 0.8 : 1
        return touch + (stride(from: 0, to: Self.settles, by: 0.005).first { spread(after: $0) >= all } ?? Self.settles)
    }
    var ends: Double { touch + Self.settles }

    func liquid(at now: Double) -> Liquid {
        let since = now - touch, spread = spread(after: since), gone = trip.gone(at: now - Self.leaves)
        // Taller than it's wide at first, then wider, and still before it arrives.
        let wide = 1 - Spring(response: 0.27, dampingRatio: 0.6).value(target: 1.0, time: max(now, 0))
        let tall = 1 - Spring(response: 0.29, dampingRatio: 0.58).value(target: 1.0, time: max(now - 0.02, 0))
        let size = CGSize(width: Self.between(card.width, 2 * radius, wide), height: Self.between(card.height, 2 * radius, tall))
        let middle = CGPoint(x: card.midX + (center - card.midX) * min(max(gone / max(card.midY - level, 1), 0), 1), y: card.midY - gone)
        let begins = Self.ease(0.01, 0.1, now)
        var liquid = Liquid(reach: Self.reach * begins * (1 - Self.ease(0.4, 1, spread)))
        liquid.isDrop = Self.ease(0.08, 0.2, now) * (1 - Self.ease(-0.04, 0.07, since))
        if liquid.isDrop > 0 {
            // Longer the faster it goes.
            let pull = min(trip.speed(at: now - Self.leaves) / 2400, 1) * Self.ease(Self.leaves, Self.leaves + 0.1, now)
            liquid.drop = Liquid.Drop(
                middle: middle, size: CGSize(width: size.width * (1 - 0.1 * pull), height: size.height * (1 + 0.04 * pull)), radius: radius,
                tail: radius * 1.9 * pull, tip: radius * (1 - 0.62 * pull))
        }
        liquid.top = NotchCorners.restingFlare
        if isThere { liquid.notch = TourPour.notch(notch, center: center, corner: TourShape.restingCorner) }
        if since <= 0 {
            if !isThere { liquid.top = 41 * begins }
            let round = min(max(wide * 1.3 - 0.15, 0), 1)
            liquid.block = Liquid.Block(
                rect: CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height),
                corner: corner * round + min(size.width, size.height) / 2 * (1 - round))
        } else if isThere {
            takeIn(spread, since, into: &liquid)
        } else {
            flatten(spread, into: &liquid)
        }
        return liquid
    }

    /// Taken in by the notch that's there: a hump under it that gets wider and lower, comes out again a little, less
    /// each time, as a drop does that falls into water, and the notch swells as it is.
    private func takeIn(_ spread: Double, _ since: Double, into liquid: inout Liquid) {
        let height = max((level + radius - notch.height) * abs(1 - spread), 0.02), first = level - notch.height
        let half = (radius * radius - first * first).squareRoot() * max(1 - spread, 0) + 74 * min(spread, 1)
        liquid.hump = Liquid.Hump(
            bottom: CGPoint(x: center, y: notch.height + height), radius: (half * half + height * height) / (2 * height),
            side: notch.width / 2 - TourShape.restingCorner)
        let swell = 0.3 * Self.ease(0, 0.08, since) * exp(-since * 7) * cos(since * 14)
        let swollen = CGSize(width: notch.width * (1 + 0.35 * swell), height: notch.height * (1 + swell))
        liquid.notch = TourPour.notch(swollen, center: center, corner: TourShape.restingCorner)
    }

    /// Against the top of the screen it gets wider and flatter, as much of it all along, until it's the notch.
    private func flatten(_ spread: Double, into liquid: inout Liquid) {
        let width = Self.between(notch.width, 2 * radius, spread), bottom = Self.between(notch.height, level + radius, spread)
        let up = Self.ease(0, 0.7, spread), top = (level - radius) * (1 - up) - 90 * up, square = Self.ease(0.45, 1.02, spread)
        liquid.block = Liquid.Block(
            rect: CGRect(x: center - width / 2, y: top, width: width, height: bottom - top), corner: radius * (1 - square) + TourShape.restingCorner * square)
        let still = Self.ease(0, 1, spread)
        liquid.top = 41 * (1 - still) + NotchCorners.restingFlare * still
    }

    /// From one size to another in proportion, so a bounce past the second squashes it and never leaves nothing.
    static func between(_ from: CGFloat, _ to: CGFloat, _ left: Double) -> CGFloat { to * pow(from / to, left) }

    static func ease(_ from: Double, _ to: Double, _ now: Double) -> Double {
        let gone = min(max((now - from) / (to - from), 0), 1)
        return gone * gone * (3 - 2 * gone)
    }
}

/// A card's way out of the notch: a drop swells under it, falls, hangs by a neck, comes off, and as it slows it
/// spreads into the card.
struct TourPour {
    let card: CGRect
    let corner: CGFloat
    let notch: CGSize
    let center: CGFloat

    private var radius: CGFloat { min(36, card.height / 2.2) }
    /// Its middle at first, all in the notch.
    private var start: CGFloat { notch.height - radius * 0.9 }
    private var trip: TourTrip { TourTrip(far: card.midY - start) }
    /// When it spreads, when it's off the notch and all there is, and when it's still.
    private var spreads: Double { trip.speedsUp + trip.keeps }
    var parts: Double { spreads + 0.16 }
    var ends: Double { spreads + 0.75 }

    func liquid(at now: Double) -> Liquid {
        let trip = trip, middle = start + trip.gone(at: now)
        let ball = radius * Spring(response: 0.24, dampingRatio: 0.9).value(target: 1.0, time: max(now, 0))
        let wide = Spring(response: 0.38, dampingRatio: 0.6).value(target: 1.0, time: max(now - spreads, 0))
        let tall = Spring(response: 0.35, dampingRatio: 0.58).value(target: 1.0, time: max(now - spreads - 0.02, 0))
        let round = 1 - min(max(wide, 0), 1)
        // Longer the faster it falls, until it spreads.
        let pull = min(trip.speed(at: now) / 1200, 1) * round
        let size = CGSize(
            width: max((2 * ball + (card.width - 2 * radius) * wide) * (1 - 0.14 * pull), 1),
            height: max((2 * ball + (card.height - 2 * radius) * tall) * (1 + 0.24 * pull), 1))
        let x = center + (card.midX - center) * (1 - round)
        var liquid = Liquid(
            reach: TourFlight.reach * TourFlight.ease(0, 0.06, now) * (1 - TourFlight.ease(spreads * 0.8, parts, now)), top: NotchCorners.restingFlare)
        liquid.block = Liquid.Block(
            rect: CGRect(x: x - size.width / 2, y: middle - size.height / 2, width: size.width, height: size.height),
            corner: min(size.width, size.height) / 2 * round + corner * (1 - round))
        if now < parts {
            liquid.notch = Self.notch(notch, center: center, corner: TourShape.restingCorner)
        }
        return liquid
    }

    /// The notch, its top far past the screen's.
    static func notch(_ size: CGSize, center: CGFloat, corner: CGFloat) -> Liquid.Block {
        Liquid.Block(rect: CGRect(x: center - size.width / 2, y: -90, width: size.width, height: size.height + 90), corner: corner)
    }
}

/// A card that folds or spreads: where it is once it's still, and where by now, unless it's still.
protocol TourMovingCard: Shape {
    var card: CGRect { get }
    var moved: CGRect? { get }
}

/// A moving card's words, as large as it is by then and where it is, so its sides cut nothing off.
struct TourFold<Moving: TourMovingCard>: GeometryEffect {
    var shape: Moving

    var animatableData: Moving.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let card = shape.card
        // Until its words are measured there's no card to follow.
        guard card.height > 0, let moved = shape.moved else { return ProjectionTransform() }
        let scale = min(moved.width / card.width, moved.height / card.height)
        return ProjectionTransform(
            CGAffineTransform(
                a: scale, b: 0, c: 0, d: scale, tx: size.width / 2 * (1 - scale) + moved.midX - card.midX,
                ty: size.height / 2 * (1 - scale) + moved.midY - card.midY))
    }
}

/// The welcome's card on its way to be the notch, `time` since it left.
struct TourFlightShape: TourMovingCard {
    let flight: TourFlight
    var time: Double

    var card: CGRect { flight.card }
    var moved: CGRect? { time > 0 ? flight.liquid(at: time).block?.rect : nil }

    var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    func path(in _: CGRect) -> Path {
        if time <= 0 { return TourShape(rect: flight.card, corner: flight.corner).path(in: .zero) }
        if time >= flight.ends { return TourShape.resting(flight.notch, x: flight.center).path(in: .zero) }
        return flight.liquid(at: time).path()
    }
}

/// A card that comes out of the notch and goes back into it: at whole numbers it's still, in the notch at even
/// ones and out of it at odd ones, and between them it's on its way.
struct TourPourShape: TourMovingCard {
    var card: CGRect
    let corner: CGFloat
    let notch: CGSize
    let center: CGFloat
    var turn: Double
    /// Only what the card itself is, for its shadow and its words.
    var alone = false

    var animatableData: AnimatablePair<CGRect.AnimatableData, Double> {
        get { AnimatablePair(card.animatableData, turn) }
        set { (card.animatableData, turn) = (newValue.first, newValue.second) }
    }

    static func isOut(_ turn: Double) -> Bool { Int(turn.rounded(.down)) % 2 != 0 }

    /// What it's made of by now, and whether it's all there is, with the notch apart; none while it's still.
    private var liquid: (Liquid, isAlone: Bool)? {
        let part = turn - turn.rounded(.down)
        guard part > 0 else { return nil }
        if Self.isOut(turn) {
            let flight = TourFlight(card: card, corner: corner, notch: notch, center: center, isThere: true)
            return (flight.liquid(at: part * flight.ends), false)
        }
        let pour = TourPour(card: card, corner: corner, notch: notch, center: center)
        return (pour.liquid(at: part * pour.ends), part * pour.ends >= pour.parts)
    }

    var moved: CGRect? { liquid?.0.block?.rect }

    func path(in _: CGRect) -> Path {
        guard let (liquid, isAlone) = liquid else {
            return (Self.isOut(turn) ? TourShape(rect: card, corner: corner) : .resting(notch, x: center)).path(in: .zero)
        }
        if alone || isAlone {
            // Off the notch it's a card like any other, but for its size.
            let block = liquid.block ?? Liquid.Block(rect: .zero, corner: 0)
            return TourShape(rect: block.rect, corner: block.corner).path(in: .zero)
        }
        return liquid.path()
    }
}
