//
//  SongSoundTests.swift
//  GlanceTests
//
//  Created by Gaty on 20/12/2026.
//

import Foundation
import SwiftUI
import Testing

@testable import Glance

/// What the pictures' songs sound like, and the round they're played in.
@MainActor
@Suite("The pictures' songs")
struct SongSoundTests {
    /// Two seconds: a low note, then a high one.
    private static func samples(rate: Double = 48_000) -> [Float] {
        (0..<Int(rate * 2)).map { index in
            let time = Double(index) / rate
            return Float(sin(2 * .pi * (time < 1 ? 80 : 6_000) * time) * 0.5)
        }
    }

    @Test("Its bars are what the music's own reading gives for the same sound, block by block")
    func bars() throws {
        let samples = Self.samples()
        let sound = try #require(SongSound(samples: samples, sampleRate: 48_000))
        let reading = BinnedFFT(sampleRate: 48_000)
        #expect(sound.levels.count == samples.count / BinnedFFT.size)
        for block in 0..<sound.levels.count {
            let start = block * BinnedFFT.size
            #expect(sound.levels[block] == reading.levels(Array(samples[start..<start + BinnedFFT.size])))
        }
        #expect(sound.levels.first != sound.levels.last)
    }

    @Test("It shows the last block to have filled, and goes round to the start after the end")
    func round() throws {
        let sound = try #require(SongSound(samples: Self.samples(), sampleRate: 48_000))
        let block = 1 / BinnedFFT.readingsPerSecond
        let count = sound.levels.count
        #expect(sound.levels(at: block * 1.5) == sound.levels[0])
        #expect(sound.levels(at: block * 2.5) == sound.levels[1])
        #expect(sound.levels(at: block * (Double(count) + 1.5)) == sound.levels[0])
        #expect(sound.levels(at: 0) == sound.levels[count - 1])
        #expect(sound.reports(at: 1).count == BackdropSpectrum.ramp.count)
    }

    @Test("A file of another rate keeps the same pace, and too little sound gives none")
    func otherRates() throws {
        let sound = try #require(SongSound(samples: Self.samples(rate: 44_100), sampleRate: 44_100))
        let same = try #require(SongSound(samples: Self.samples(), sampleRate: 48_000))
        #expect(abs(sound.levels.count - same.levels.count) <= 1)
        #expect(SongSound(samples: [0, 0, 0], sampleRate: 48_000) == nil)
    }

    @Test("Until it's known what a song sounds like, its waveform moves to the made-up beat")
    func unknown() throws {
        let made = PicturedSound(sound: nil, start: 5)
        #expect(made.levels(at: 9.3) == WaveformGlyph.demoLevels(at: 9.3))
        let sound = try #require(SongSound(samples: Self.samples(), sampleRate: 48_000))
        #expect(PicturedSound(sound: sound, start: 5).levels(at: 6) == sound.levels(at: 1))
    }

    @Test("Three songs, each from its start to its end, then the next, and round to the first")
    func playlist() async throws {
        let songs = FeaturedSong.playlist
        #expect(songs.count == 3)
        #expect(Set(songs.map(\.title)).count == 3)
        // The song that plays first ends within the test.
        let player = NowPlaying.playlist(songs, words: false)
        #expect(player.title == songs[0].title)
        #expect(player.position(at: .now) < 1)
        #expect(player.duration > 60)
        player.seek(to: player.duration - 0.3)
        #expect(await eventually { player.title == songs[1].title })
        #expect(player.position(at: .now) < 1)
        player.play(listed: 2)
        #expect(player.title == songs[2].title)
        player.play(listed: 3)
        #expect(player.title == songs[0].title)
        player.play(listed: -1)
        #expect(player.title == songs[2].title)
    }
}

/// The pictures of the screen, drawn smaller than it.
@Suite("Pictures of the screen")
struct ScreenPictureTests {
    @Test("However small it's drawn, the screen's top edge falls on a whole pixel, so no line shows over the notch")
    func topEdge() {
        for display in [1.0, 2.0] {
            for edge in [8.0, 12.0] {
                for step in 0...40 {
                    let scale = ScreenScale(scale: 0.6 + Double(step) / 100, edge: edge, displayScale: display)
                    let pixels = (edge * scale.scale + scale.drop) * display
                    #expect(abs(pixels - pixels.rounded()) < 0.0001)
                    #expect(scale.drop >= 0 && scale.drop * display < 1)
                }
            }
        }
    }
}
