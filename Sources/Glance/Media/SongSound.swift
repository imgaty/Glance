//
//  SongSound.swift
//  Glance
//
//  Created by Gaty on 20/12/2026.
//

import AVFoundation
import simd

/// What a song sounds like to the waveform and to the colors behind the player, reading by reading,
/// worked out once from its sound by what reads the music as it plays (see `BinnedFFT` and
/// `BackdropSpectrum`): for the pictures' songs, which play without a sound. Apple's catalog gives
/// half a minute of any song, which goes round under the rest of it.
struct SongSound: Codable, Equatable, Sendable {
    /// The bars, bass to treble, `BinnedFFT.readingsPerSecond` times a second.
    let levels: [[Float]]
    /// The spectrum, a report every `BackdropSpectrum.window` samples.
    let reports: [SIMD4<Float>]

    /// How many samples a second each block is counted in, whatever the file's own rate: what the
    /// bars' pace is given for.
    private static let rate = 48_000.0

    /// From the left channel alone, as the music is heard. Nil with less than one block of it.
    init?(samples: [Float], sampleRate: Double) {
        let bars = BinnedFFT(sampleRate: sampleRate)
        guard let spectrum = BackdropSpectrumAnalyzer(), sampleRate > 0 else { return nil }
        /// Each window of `size` samples, one after another, as far apart in time as at 48 kHz.
        func windows(_ size: Int) -> [[Float]] {
            let apart = Double(size) / Self.rate * sampleRate
            let count = samples.count < size ? 0 : Int(Double(samples.count - size) / apart) + 1
            return (0..<count).map { index in
                let start = Int(Double(index) * apart)
                return Array(samples[start..<start + size])
            }
        }
        levels = windows(BinnedFFT.size).map(bars.levels)
        reports = windows(BackdropSpectrum.window).map { spectrum.report($0, sampleRate: sampleRate) }
        guard !levels.isEmpty, !reports.isEmpty else { return nil }
    }

    /// Read from a sound file, off the main thread. Nil if it can't be read.
    static func heard(in file: URL) async -> SongSound? {
        await Task.detached(priority: .utility) {
            guard let sound = try? AVAudioFile(forReading: file),
                let buffer = AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: AVAudioFrameCount(sound.length)),
                (try? sound.read(into: buffer)) != nil, let left = buffer.floatChannelData?[0]
            else { return nil }
            return SongSound(samples: Array(UnsafeBufferPointer(start: left, count: Int(buffer.frameLength))), sampleRate: sound.processingFormat.sampleRate)
        }.value
    }

    /// The bars `time` seconds into the song: the last block that had filled by then.
    func levels(at time: Double) -> [Float] {
        levels[Self.place(Int((time * BinnedFFT.readingsPerSecond).rounded(.down)) - 1, of: levels.count)]
    }

    /// The last four spectrum reports by then, oldest first, as `AudioLevels` holds the music's.
    func reports(at time: Double) -> [SIMD4<Float>] {
        let newest = Int((time * Self.rate / Double(BackdropSpectrum.window)).rounded(.down)) - 1
        return (0..<BackdropSpectrum.ramp.count).reversed().map { reports[Self.place(newest - $0, of: reports.count)] }
    }

    /// Round from the end to the start, and back.
    private static func place(_ index: Int, of count: Int) -> Int { (index % count + count) % count }
}

/// What a picture's own player sounds like: its song's sound, from where it is in it, or until that's
/// known, and for the made-up song, a made-up beat (see `WaveformGlyph.demoLevels`).
struct PicturedSound: Equatable {
    var sound: SongSound?
    /// When the song started, by the clock the bars are drawn by.
    var start = 0.0
    /// It plays unheard: its bars stand still as macOS's do then, rather than as they do paused.
    var isSilent = false

    func levels(at time: Double) -> [Float] {
        isSilent ? WaveformGlyph.motionless : sound?.levels(at: time - start) ?? WaveformGlyph.demoLevels(at: time)
    }

    func reports(at time: Double) -> [SIMD4<Float>] {
        isSilent
            ? Array(repeating: .zero, count: BackdropSpectrum.ramp.count) : sound?.reports(at: time - start) ?? WaveformGlyph.demoReports(at: time)
    }

    /// The same sound by which it is, rather than by every reading of it.
    static func == (a: PicturedSound, b: PicturedSound) -> Bool {
        a.start == b.start && a.isSilent == b.isSilent && a.sound?.levels.count == b.sound?.levels.count
            && a.sound?.levels.first == b.sound?.levels.first
    }
}
