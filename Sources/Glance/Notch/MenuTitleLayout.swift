//
//  MenuTitleLayout.swift
//  Glance
//
//  Created by Gaty on 27/12/2026.
//

import Foundation

/// Where the menu bar's titles go as the closed notch takes up more of it than the camera does: where macOS puts them
/// round an island of its own (read in MenuBarAgent, macOS 27.4, 2026-12-27).
///
/// It sets them one after another, 20 points apart, and one that would come within 20 points of the island goes after
/// it, with all that follow. As the island grows, they first close up, every gap by as much, down to 14 points, so
/// that the last one before it stays clear of it.
///
/// Every place is along the menu bar as it's read, in points from its start.
enum MenuTitleLayout {
    /// What macOS keeps clear either side of its island, and between two titles.
    static let margin: CGFloat = 20
    /// The least it leaves between two.
    static let least: CGFloat = 14
    /// How much further apart two titles' ink is than the titles are: the space their own first and last letters have.
    static let bearings: CGFloat = 1

    /// How far along each title goes from its own place, or back if negative.
    /// - Parameters:
    ///   - titles: Each one's ink, the Apple menu's first.
    ///   - camera: Its housing, which macOS sets the titles round already, or nil where there's none.
    ///   - bare: The closed notch with nothing in it.
    ///   - notch: The closed notch as it is, the detached activity with it.
    ///   - end: How far there's room for titles: up to the status items.
    static func shifts(
        of titles: [ClosedRange<CGFloat>], camera: ClosedRange<CGFloat>?, bare: ClosedRange<CGFloat>, notch: ClosedRange<CGFloat>, end: CGFloat,
        pixel: CGFloat = 0.5
    ) -> [CGFloat] {
        guard let last = titles.last, titles.count > 1 else { return titles.map { _ in 0 } }
        let near = notch.lowerBound - margin, far = notch.upperBound + margin
        // Where there's no camera, macOS has them all in one row, under the notch.
        let before = titles.prefix { $0.upperBound <= camera?.lowerBound ?? bare.lowerBound - margin }.count
        let gaps = zip(titles, titles.dropFirst()).map { $1.lowerBound - $0.upperBound }

        /// Each in its turn, every gap closer by so much.
        func places(closer: CGFloat) -> [CGFloat] {
            var starts: [CGFloat] = []
            for (index, title) in titles.enumerated() {
                let width = title.upperBound - title.lowerBound
                var start = title.lowerBound
                if index > 0 {
                    // Across the camera, as far apart as any two.
                    let gap = camera != nil && index == before ? margin + bearings : gaps[index - 1]
                    start = starts[index - 1] + titles[index - 1].upperBound - titles[index - 1].lowerBound + gap - closer
                }
                // One that macOS has after the camera never goes before it.
                if start < far, start + width > near || camera != nil && index >= before { start = far }
                starts.append(start)
            }
            return starts
        }
        func fits(_ starts: [CGFloat]) -> Bool { (starts.last ?? 0) + last.upperBound - last.lowerBound <= end - least }

        let apart = gaps.prefix(max(before - 1, 0)).sorted()
        let room = apart.isEmpty ? 0 : max(((apart[apart.count / 2] - bearings - least) / pixel).rounded(.down) * pixel, 0)
        var closer: CGFloat = 0
        if before > 1 {
            let over = min(titles[before - 1].upperBound - near, (camera ?? bare).lowerBound - notch.lowerBound)
            closer = min((max(over, 0) / CGFloat(before - 1) / pixel).rounded(.up) * pixel, room)
        }
        var starts = places(closer: closer)
        if !fits(starts) { starts = places(closer: room) }
        if !fits(starts) {
            // No room after it for all that would be there, so none changes sides. Those before it close up as far as
            // they need to, and those after it go along as far as they can.
            starts = titles.map(\.lowerBound)
            for index in 0..<before { starts[index] -= closer * CGFloat(index) }
            if camera != nil, before < titles.count {
                let along = min(far, end - least - (last.upperBound - titles[before].lowerBound)) - titles[before].lowerBound
                for index in before..<titles.count { starts[index] += max(along, 0) }
            }
        }
        return zip(starts, titles).map { start, title in ((start - title.lowerBound) / pixel).rounded() * pixel }
    }
}
