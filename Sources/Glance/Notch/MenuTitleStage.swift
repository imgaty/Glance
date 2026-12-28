//
//  MenuTitleStage.swift
//  Glance
//
//  Created by Gaty on 27/12/2026.
//

import AppKit

/// The app's titles in the menu bar, shown a little to the side of where macOS has them. Nothing's drawn, nor shown
/// from a picture: each time it draws the screen, WindowServer shows the menu bar's own pixels at another place, with
/// the filter Liquid Glass bends light with (see `PillBackground`). A title that changes color or dims does so here too.
///
/// A layer for each title shows it so far to its side, through a mask in the shape of its letters, and two more show
/// the menu bar's rows above and under the letters where they were. Each is only as wide as it has to be: WindowServer
/// draws one again with anything that moves over it. What's under the notch is there too, though nothing's seen of it:
/// as macOS slides to another desktop, the menu bar goes with its own, and the notch stays.
@MainActor
final class MenuTitleStage {
    let layer = CALayer()
    private var movers: [Int: Mover] = [:]
    private var fills: [Fill] = []
    /// How far right of its own place each title is shown now, or left of it if negative.
    private(set) var shifts: [CGFloat]

    /// Whether macOS has the filter.
    static let isAvailable = shifted(CGRect(x: 0, y: 0, width: 1, height: 1), by: 0) != nil

    /// For titles on their way from some places to others, or resting. Nil where macOS has no such filter.
    init?(_ picture: MenuTitlePicture, from: [CGFloat], to: [CGFloat], colors: CGColorSpace) {
        shifts = from
        layer.frame = CGRect(origin: .zero, size: picture.size)
        let titles = picture.titles, moved = titles.indices.filter { from[$0] != 0 || to[$0] != 0 }
        for index in Self.order(from: from, to: to, places: titles.map(\.place)) {
            guard let mover = Mover(titles[index], from: from[index], to: to[index], in: picture, colors: colors) else { return nil }
            movers[index] = mover
            layer.addSublayer(mover.layer)
        }
        for part in Self.parts(of: moved.map { titles[$0].box.minX...titles[$0].box.maxX }) {
            // Only the titles that are there, and those that go over it.
            let homes = moved.filter { titles[$0].box.maxX > part.lowerBound && titles[$0].box.minX < part.upperBound }
            let visitors = moved.filter { index in
                let travel = [from[index], to[index]]
                return titles[index].box.maxX + travel.max()! + Self.past(travel) > part.lowerBound
                    && titles[index].box.minX + travel.min()! - Self.past(travel) < part.upperBound
            }
            for fromAbove in [true, false] {
                guard let fill = Fill(part, homes: homes, visitors: visitors, in: picture, fromAbove: fromAbove, colors: colors) else { return nil }
                fills.append(fill)
                layer.addSublayer(fill.layer)
            }
        }
        place(from)
    }

    /// Puts each title so far to the side of its own place.
    func set(_ shifts: [CGFloat]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place(shifts)
        CATransaction.commit()
    }

    private func place(_ shifts: [CGFloat]) {
        for (index, mover) in movers {
            mover.set(shifts[index])
            fills.forEach { $0.set(shifts[index], at: index) }
        }
        self.shifts = shifts
    }

    /// Which title's shown first: each layer shows what those before it left, so one is taken from its place before
    /// another's shown there. Of those going right, the last along the menu bar first, then of those going left, the
    /// first one first.
    nonisolated static func order(from: [CGFloat], to: [CGFloat], places: [ClosedRange<CGFloat>]) -> [Int] {
        let moved = places.indices.filter { from[$0] != 0 || to[$0] != 0 }.sorted { places[$0].lowerBound < places[$1].lowerBound }
        let right = moved.filter { to[$0] > 0 || to[$0] == 0 && from[$0] > 0 }
        return right.reversed() + moved.filter { !right.contains($0) }
    }

    /// Where the titles' own places are to be filled: those next to one another together, but not across the camera.
    nonisolated static func parts(of boxes: [ClosedRange<CGFloat>]) -> [ClosedRange<CGFloat>] {
        boxes.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { parts, box in
            if let last = parts.last, box.lowerBound - last.upperBound < apart {
                parts[parts.count - 1] = last.lowerBound...max(last.upperBound, box.upperBound)
            } else {
                parts.append(box)
            }
        }
    }

    nonisolated private static let apart: CGFloat = 60

    /// How far past its end a title may go on the way, on a spring, and a little to spare.
    nonisolated private static func past(_ travel: [CGFloat]) -> CGFloat { 4 + abs(travel[1] - travel[0]) * 0.06 }

    /// One title, shown to its side. Its map says the same distance all over, and is solid only in its letters.
    @MainActor private final class Mover {
        let layer: CALayer
        private let letters = CALayer()
        private let home: CGFloat

        init?(_ title: MenuTitlePicture.Title, from: CGFloat, to: CGFloat, in picture: MenuTitlePicture, colors: CGColorSpace) {
            // Where it is, and all the way it goes.
            let box = title.box, past = MenuTitleStage.past([from, to])
            let start = (box.minX + min(from, to, 0) - past).rounded(.down), end = (box.maxX + max(from, to, 0) + past).rounded(.up)
            let frame = CGRect(x: start, y: 0, width: end - start, height: picture.size.height)
            guard let (layer, map) = MenuTitleStage.shifted(frame, by: 0), let image = title.image(colors: colors, { _, ink in [255, 0, ink, 255] }) else { return nil }
            self.layer = layer
            map.backgroundColor = CGColor(colorSpace: colors, components: [1, 0, 0, 1])
            letters.contents = image
            letters.contentsScale = picture.scale
            letters.frame = box.offsetBy(dx: -start, dy: 0)
            home = letters.position.x
            map.addSublayer(letters)
        }

        func set(_ shift: CGFloat) {
            layer.setValue(-shift, forKeyPath: "filters.\(MenuTitleStage.filterName).inputAmount")
            letters.position.x = home + shift
        }
    }

    /// What's behind some titles where they were: the row right above all the letters, going over into the one right
    /// under them. Not where one's shown now, which may be over its own place, or its neighbor's.
    @MainActor private final class Fill {
        let layer: CALayer
        private var holes: [Int: (layer: CALayer, home: CGFloat)] = [:]

        init?(_ part: ClosedRange<CGFloat>, homes: [Int], visitors: [Int], in picture: MenuTitlePicture, fromAbove: Bool, colors: CGColorSpace) {
            let height = picture.size.height, scale = picture.scale, start = part.lowerBound
            let frame = CGRect(x: start, y: 0, width: part.upperBound - start, height: height)
            guard let (layer, map) = MenuTitleStage.shifted(frame, by: fromAbove ? height : -height) else { return nil }
            self.layer = layer
            // How far each row is from the one shown there, of the whole height.
            let clear = fromAbove ? CGFloat(picture.rows.lowerBound) - 1.5 : CGFloat(picture.rows.upperBound) + 1.5
            func far(_ row: Int) -> UInt8 {
                let distance = (CGFloat(row) + 0.5 - clear) * (fromAbove ? 1 : -1) / scale
                return UInt8((min(max(distance / height, 0), 1) * 255).rounded())
            }
            map.masksToBounds = true
            map.backgroundColor = CGColor(colorSpace: colors, components: [0, 1, 0, 1])
            for index in homes {
                // A pixel wider all round, so that nothing of their soft edges is left.
                let letters = CALayer(), title = picture.titles[index]
                letters.contents = title.wider.image(colors: colors) { row, ink in [0, far(row), ink, 255] }
                letters.contentsScale = scale
                letters.frame = title.box.offsetBy(dx: -start, dy: 0)
                map.addSublayer(letters)
            }
            for index in visitors {
                let letters = CALayer(), title = picture.titles[index]
                letters.contents = title.image(colors: colors) { row, ink in [0, UInt8(Int(far(row)) * Int(ink) / 255), 0, ink] }
                letters.contentsScale = scale
                letters.frame = title.box.offsetBy(dx: -start, dy: 0)
                map.addSublayer(letters)
                holes[index] = (letters, letters.position.x)
            }
            guard !fromAbove else { return }
            let mask = CAGradientLayer()
            mask.frame = layer.bounds
            mask.colors = [CGColor.black, CGColor.clear]
            mask.locations = [picture.rows.upperBound, picture.rows.lowerBound].map { (1 - CGFloat($0) / scale / height) as NSNumber }
            layer.mask = mask
        }

        func set(_ shift: CGFloat, at index: Int) {
            guard let hole = holes[index] else { return }
            hole.layer.position.x = hole.home + shift
        }
    }

    private static let filterName = "aside"

    /// A layer that shows what's behind it from elsewhere in it, as far off as its map says, of `amount`: to the right
    /// in red, above in green, and in blue how solid it is, in the display's own colors. The map is a plain color with
    /// pictures over it: with a stretched picture among them, macOS leaves the filter out and shows the map (found by
    /// trying it, 2026-12-27).
    private static func shifted(_ frame: CGRect, by amount: CGFloat) -> (layer: CALayer, map: CALayer)? {
        guard let backdrop = NSClassFromString("CABackdropLayer") as? CALayer.Type, let filter = NSClassFromString("CAFilter") as? NSObject.Type,
            let move = filter.perform(NSSelectorFromString("filterWithType:"), with: "displacementMap")?.takeUnretainedValue() as? NSObject
        else { return nil }
        let layer = backdrop.init(), map = CALayer()
        layer.frame = frame
        layer.setValue(true, forKey: "windowServerAware")
        layer.setValue(1, forKey: "scale")
        map.name = "map"
        map.frame = layer.bounds
        layer.addSublayer(map)
        move.setValue(filterName, forKey: "name")
        move.setValue("map", forKey: "inputSourceSublayerName")
        move.setValue(amount, forKey: "inputAmount")
        layer.filters = [move]
        return (layer, map)
    }
}
