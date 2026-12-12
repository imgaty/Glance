//
//  LyricsLayoutTests.swift
//  GlanceTests
//
//  Created by Gaty on 10/12/2026.
//

import SwiftUI
import Testing

@testable import Glance

/// While the lyrics are open, the player keeps its cover on top, whatever Settings says.
@MainActor
@Suite("Layout with the lyrics")
struct LyricsLayoutTests {
    private func model(_ layout: PlayerLayout) -> NotchModel {
        let model = NotchModel(closedSize: CGSize(width: 185, height: 32), layout: layout, hasCamera: true)
        model.songPlaying = true
        return model
    }

    @Test("Opening the lyrics puts the cover on top; closing them, back on the side")
    func lyricsPutTheCoverOnTop() {
        let model = model(.side)
        #expect(model.layout == .side)
        model.lyrics = true
        #expect(model.layout == .top)
        #expect(model.openSize == PlayerLayout.top.size(closed: model.closedSize))
        model.lyrics = false
        #expect(model.layout == .side)
        #expect(model.openSize == PlayerLayout.side.size(closed: model.closedSize))
    }

    @Test("A layout chosen while the lyrics are open is taken once they close")
    func chosenWhileOpen() {
        let model = model(.top)
        model.lyrics = true
        model.use(.side)
        #expect(model.layout == .top)
        #expect(model.chosenLayout == .side)
        model.lyrics = false
        #expect(model.layout == .side)
    }

    @Test("When what plays isn't a song, the lyrics fold away and the chosen layout comes back")
    func notASong() {
        let model = model(.side)
        model.lyrics = true
        model.songPlaying = false
        #expect(model.layout == .side)
        model.songPlaying = true
        #expect(model.layout == .top)
    }

    @Test("With the cover on top already, the lyrics change nothing")
    func alreadyOnTop() {
        let model = model(.top)
        let size = model.openSize
        model.lyrics = true
        #expect(model.layout == .top)
        #expect(model.openSize == size)
    }

    @Test("The cover's corner goes from the side's to the top's with its size, without a jump")
    func cornerFollowsTheCover() {
        let side = PlayerLayout.side, top = PlayerLayout.top
        var shape = ArtworkShape(small: 23, smallRadius: 5.5, large: side.artwork, largeRadius: side.artworkRadius)
        let from = shape.animatableData
        let to = ArtworkShape(small: 23, smallRadius: 5.5, large: top.artwork, largeRadius: top.artworkRadius).animatableData
        for step in 0...10 {
            let share = Double(step) / 10
            shape.animatableData = .init(from.first + (to.first - from.first) * share, from.second + (to.second - from.second) * share)
            let size = side.artwork + (top.artwork - side.artwork) * share
            let radius = side.artworkRadius + (top.artworkRadius - side.artworkRadius) * share
            let box = CGRect(x: 0, y: 0, width: size, height: size)
            #expect(shape.path(in: box) == RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: box))
        }
    }
}
