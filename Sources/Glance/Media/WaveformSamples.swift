//
//  WaveformSamples.swift
//  Glance
//
//  Created by Gaty on 14/11/2026.
//

import CoreAudio
import Foundation

/// One complete, previously unread window. Its time comes from the audio clock, not the analysis
/// timer, so callback size and scheduling jitter do not change which samples belong together.
struct AudioSampleWindow {
    let samples: [Float]
    let completedAt: TimeInterval
    let generation: UInt

    /// How long after a window completes its sound is heard: the output's latency, less the `age` in
    /// samples of the middle of what the window function covers.
    static func outputDelay(latency: TimeInterval, sampleRate: Double, age: Int = BinnedFFT.size - BinnedFFT.windowLength / 2) -> TimeInterval {
        latency.isFinite ? max(latency - Double(age) / sampleRate, 0) : 0
    }
}

/// A bounded, single-producer ring. The audio callback never waits or allocates; analysis copies
/// a completed window under the lock and transforms it afterward. A window starts every `hop`
/// samples, so windows overlap when `hop` is less than the window. Beat detection reads the latest
/// samples independently, without consuming waveform windows.
///
/// The windows are of the first channel alone, as Apple's waveform hears it: its audio queue asks the
/// stereo tap for one channel, and gets the left (measured with a tone in one channel at a time on
/// macOS 27.3: the right alone leaves its bars at rest, both out of phase show as the left alone).
/// The latest samples are all the channels' average.
final class SampleRing: @unchecked Sendable {
    private let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
    private let samples: UnsafeMutablePointer<Float>
    /// The first channel's samples, for the windows.
    private let left: UnsafeMutablePointer<Float>
    private let capacity: Int
    private let windowSize: Int
    /// Samples from one window's start to the next's.
    private let hop: Int
    private let sampleRate: Double
    private var completedTimes: [TimeInterval]
    private var written = 0
    private var consumed = 0
    private var generation: UInt = 0
    private var expectedSampleTime: Double?
    // Only the audio producer accesses this flag, including when it cannot acquire the lock.
    private var interrupted = false

    /// `hop` defaults to the window, one window after the other.
    init(capacity: Int, sampleRate: Double, windowSize: Int = BinnedFFT.size, hop: Int? = nil) {
        let hop = hop ?? windowSize
        precondition(windowSize > 0 && hop > 0 && capacity >= windowSize)
        precondition(sampleRate.isFinite && sampleRate > 0)
        self.capacity = capacity
        self.windowSize = windowSize
        self.hop = hop
        self.sampleRate = sampleRate
        samples = .allocate(capacity: capacity)
        samples.initialize(repeating: 0, count: capacity)
        left = .allocate(capacity: capacity)
        left.initialize(repeating: 0, count: capacity)
        // One for every window the ring can still hold whole, and more.
        completedTimes = Array(repeating: 0, count: capacity / hop + 2)
        lock.initialize(to: os_unfair_lock())
    }

    deinit {
        samples.deinitialize(count: capacity)
        samples.deallocate()
        left.deinitialize(count: capacity)
        left.deallocate()
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    var readyWindowCount: Int {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return max(completedCount - firstUnread, 0)
    }

    /// Windows `0..<completedCount` have all their samples written. Under the lock.
    private var completedCount: Int { written >= windowSize ? (written - windowSize) / hop + 1 : 0 }

    /// The first window not yet read none of whose samples have been overwritten. Under the lock.
    private var firstUnread: Int {
        let oldest = max(written - capacity, 0)
        return max(consumed, (oldest + hop - 1) / hop)
    }

    /// True when at least one complete window is ready. Null-data streams are disabled by Core
    /// Audio and do not count toward the mono average. A dropped buffer breaks the partial window.
    func write(_ buffers: UnsafeMutableAudioBufferListPointer, timestamp: AudioTimeStamp) -> Bool {
        var frames = Int.max
        var channels = 0
        for buffer in buffers where buffer.mData != nil && buffer.mNumberChannels > 0 {
            let count = Int(buffer.mNumberChannels)
            channels += count
            frames = min(frames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * count))
        }
        guard channels > 0, frames > 0, os_unfair_lock_trylock(lock) else {
            interrupted = true
            return false
        }
        defer { os_unfair_lock_unlock(lock) }
        let sampleTime = timestamp.mFlags.contains(.sampleTimeValid) && timestamp.mSampleTime.isFinite ? timestamp.mSampleTime : nil
        let gap = sampleTime.flatMap { current in expectedSampleTime.map { abs(current - $0) > 0.5 } } ?? false
        if interrupted || gap {
            // Discard pending history as well as the partial block; never splice across a gap.
            written = 0
            consumed = 0
            generation &+= 1
            interrupted = false
        }
        expectedSampleTime = sampleTime.map { $0 + Double(frames) }
        let scalar = timestamp.mFlags.contains(.rateScalarValid) && timestamp.mRateScalar.isFinite && timestamp.mRateScalar > 0 ? timestamp.mRateScalar : 1
        let step = scalar / sampleRate
        let firstTime: Double
        if timestamp.mFlags.contains(.hostTimeValid) {
            firstTime = Double(AudioConvertHostTimeToNanos(timestamp.mHostTime)) / 1_000_000_000
        } else {
            firstTime = Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000 - Double(frames) * step
        }
        let previous = completedCount
        let first = buffers.first { $0.mData != nil && $0.mNumberChannels > 0 }!
        let firstStride = Int(first.mNumberChannels)
        let firstData = first.mData!.assumingMemoryBound(to: Float.self)
        for frame in 0..<frames {
            var mono: Float = 0
            for buffer in buffers where buffer.mData != nil && buffer.mNumberChannels > 0 {
                let stride = Int(buffer.mNumberChannels)
                let data = buffer.mData!.assumingMemoryBound(to: Float.self)
                for channel in 0..<stride { mono += data[frame * stride + channel] }
            }
            samples[written % capacity] = mono / Float(channels)
            left[written % capacity] = firstData[frame * firstStride]
            written += 1
            if written >= windowSize, (written - windowSize).isMultiple(of: hop) {
                completedTimes[(written - windowSize) / hop % completedTimes.count] = firstTime + Double(frame + 1) * step
            }
        }
        return completedCount > previous
    }

    /// Takes the next complete window exactly once. If the consumer fell behind the bounded ring,
    /// only overwritten windows are skipped; a partially overwritten window is never read.
    func nextWindow() -> AudioSampleWindow? {
        // Allocate outside the lock so the audio thread is held off only for the copy.
        var copied = [Float](repeating: 0, count: windowSize)
        os_unfair_lock_lock(lock)
        consumed = firstUnread
        guard consumed < completedCount else {
            os_unfair_lock_unlock(lock)
            return nil
        }
        let start = consumed * hop % capacity
        let first = min(windowSize, capacity - start)
        copied.withUnsafeMutableBufferPointer {
            $0.baseAddress!.update(from: left + start, count: first)
            if first < windowSize { ($0.baseAddress! + first).update(from: left, count: windowSize - first) }
        }
        let time = completedTimes[consumed % completedTimes.count]
        let generation = generation
        consumed += 1
        os_unfair_lock_unlock(lock)
        return AudioSampleWindow(samples: copied, completedAt: time, generation: generation)
    }

    func latest(_ count: Int) -> [Float]? {
        precondition(count > 0 && count <= capacity)
        var copied = [Float](repeating: 0, count: count)
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        guard written >= count else { return nil }
        let start = (written - count) % capacity
        let first = min(count, capacity - start)
        copied.withUnsafeMutableBufferPointer {
            $0.baseAddress!.update(from: samples + start, count: first)
            if first < count { ($0.baseAddress! + first).update(from: samples, count: count - first) }
        }
        return copied
    }
}

/// Delayed waveform delivery has its own wake-up. Updating the output delay moves every remaining
/// deadline together; consumed readings never return, including after a route becomes faster.
struct WaveformDelivery {
    /// More than ten seconds at 25 readings a second, while bounding a broken driver's future
    /// timestamps.
    static let capacity = 256
    var delay: TimeInterval = 0
    private var generation: UInt?
    private var waiting: [(time: TimeInterval, reading: AudioReading)] = []

    var nextDeadline: TimeInterval? { waiting.first.map { $0.time + delay } }

    mutating func append(_ reading: AudioReading, at time: TimeInterval, generation: UInt) {
        if self.generation != generation {
            waiting.removeAll(keepingCapacity: true)
            self.generation = generation
        }
        guard time.isFinite else { return }
        waiting.append((time, reading))
        if waiting.count > Self.capacity { waiting.removeFirst(waiting.count - Self.capacity) }
    }

    mutating func takeDue(at time: TimeInterval) -> AudioReading? {
        var due: AudioReading?
        while let first = waiting.first, first.time + delay <= time { due = waiting.removeFirst().reading }
        return due
    }
}
