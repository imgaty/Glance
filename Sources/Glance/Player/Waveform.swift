//
//  Waveform.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import Combine
import SwiftUI

/// The one waveform that flies between the closed notch and the player. In the player, pointing at
/// it turns it into the lyrics button.
struct HeroWaveform: View {
    @EnvironmentObject private var nowPlaying: NowPlaying
    private let accentSource = AccentSource.artwork
    @Environment(\.notchPaused) private var paused
    let isOpen: Bool
    let lyricsShown: Bool
    /// Only a song has lyrics; otherwise it stays a waveform, and isn't a button.
    let lyricsAvailable: Bool
    let toggleLyrics: () -> Void
    @State private var hovering = false
    @Environment(\.demoPointer) private var demoPointer

    var body: some View {
        let button = isOpen && lyricsAvailable
        // Exactly the size of its place. The button around it is like every other: the same
        // contact area centered on it, the same press.
        GeometryReader { proxy in
            let place = proxy.frame(in: .named(NotchView.bodySpace))
            let hitbox = NowPlayingView.hitbox
            let contact = CGRect(x: place.midX - hitbox / 2, y: place.midY - hitbox / 2, width: hitbox, height: hitbox)
            Button(action: toggleLyrics) {
                WaveformGlyph(
                    color: nowPlaying.accent(from: accentSource),
                    flow: nowPlaying.flow(from: accentSource),
                    isPlaying: nowPlaying.isPlaying && !paused,
                    folded: button && (hovering || contact.holds(demoPointer)), filled: lyricsShown, demo: nowPlaying.isDemo
                )
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            // It shrinks when pressed, like the others, but without the circle behind it.
            .buttonStyle(IslandPress(highlight: false))
            .keyRing(.lyrics)
            .disabled(!button)
            .help(button ? (lyricsShown ? String(localized: "Hide Lyrics") : String(localized: "Show Lyrics")) : "")
            // Only a picture of the sound, unless it shows the lyrics.
            .accessibilityLabel(lyricsShown ? String(localized: "Hide Lyrics") : String(localized: "Show Lyrics"))
            .accessibilityHidden(!button)
            .onHover { hovering = $0 }
            .notchControl(enabled: button)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}

/// Six bars that follow the music from bass, at the left, to treble, using Apple's measured
/// waveform geometry (`MediaCoreUI`'s `WaveformLayer`, measured on macOS 27.3):
/// each a dot at rest, as tall as the waveform at full, a little wider the taller it is, round at
/// the ends, each new reading eased in over 25 ms (see `nextReadingIn`). Paused, they settle over
/// 0.9 s into six dots, as Apple's paused waveform does. They show the cover itself, as Apple's do,
/// through the bars laid across all six at once (see `ArtworkFlow.bars`). Folded, it becomes Apple's lyrics symbol, the way
/// Apple swaps one symbol for another: the bars draw together into a point and are gone, and the
/// symbol springs out of it.
struct WaveformGlyph: View {
    let color: Color
    /// The colors the bars show; without them, the color alone.
    var flow: ArtworkFlow? = nil
    let isPlaying: Bool
    var folded = false
    /// The lyrics are open: the bubble is filled, as Apple's is when lyrics show.
    var filled = false
    /// The welcome tour's made-up song, which moves the bars by itself.
    var demo = false
    @Environment(\.notchOnScreen) private var onScreen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if onScreen {
            // The bars go as the rest of the glyph does, without drawing together one by one. The
            // made-up song's too, so it moves exactly as music does.
            ZStack {
                LiveBars(color: NSColor(color), flow: flow, isPlaying: isPlaying, demo: demo, reduceMotion: reduceMotion)
                    .scaleEffect(folded ? 0.2 : 1)
                    .opacity(folded ? 0 : 1)
                    .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.9), value: folded)
                GeometryReader { lyricsSymbol(in: $0.size) }
            }
            .animation(reduceMotion ? nil : (isPlaying ? Self.readingCurve : Self.settling), value: isPlaying)
        } else if reduceMotion {
            glyph(levels: Self.motionless)
        } else if demo {
            // As often as music's levels come.
            TimelineView(.animation(minimumInterval: 1.0 / Self.demoRate, paused: !isPlaying)) { context in
                glyph(levels: Self.demoLevels(at: context.date.timeIntervalSinceReferenceDate))
            }
        } else {
            HeardLevels { glyph(levels: $0) }
        }
    }

    private func glyph(levels: [Float]) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            let shown = isPlaying ? levels : Self.resting
            ZStack(alignment: .topLeading) {
                paint(moving: isPlaying)
                    .mask {
                        ZStack(alignment: .topLeading) {
                            ForEach(0..<AudioLevels.bands, id: \.self) { index in
                                let rect = folded ? gathered(in: size) : Self.bar(index, level: shown[index], in: size)
                                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                                    .frame(width: rect.width, height: rect.height)
                                    .position(x: rect.midX, y: rect.midY)
                                    .opacity(folded ? 0 : 1)
                            }
                            .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.9), value: folded)
                        }
                        // Each reading eased in as the notch on screen eases it (see `LiveBarsView`):
                        // drawn as it came, the bars stepped about twelve times a second.
                        .animation(reduceMotion ? nil : (isPlaying ? Self.nextReadingCurve : Self.settling), value: shown)
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                    }
                lyricsSymbol(in: size)
            }
            .frame(width: size.width, height: size.height)
        }
        .animation(reduceMotion ? nil : (isPlaying ? Self.readingCurve : Self.settling), value: isPlaying)
    }

    /// Apple's lyrics symbol, in the waveform's colors. Its tail hangs below the bubble, so it's
    /// lowered until the bubble itself sits where the bars do, its sides on theirs. Its colors only
    /// move while it shows.
    private func lyricsSymbol(in size: CGSize) -> some View {
        paint(moving: isPlaying && folded)
            .mask {
                Image(systemName: filled ? "quote.bubble.fill" : "quote.bubble")
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: .infinity, alignment: .center)
                    .offset(y: size.height * 0.09)
            }
            .scaleEffect(folded ? 1 : 0.2)
            .blur(radius: folded ? 0 : 2)
            .opacity(folded ? 1 : 0)
            .animation(
                reduceMotion ? nil : folded
                    ? NotchMotion.spring(response: 0.36, dampingFraction: 0.6).delay(0.06)
                    : .spring(response: 0.24, dampingFraction: 0.95), value: folded)
    }

    /// The cover, blurred, across the whole waveform, or the color alone.
    @ViewBuilder private func paint(moving: Bool) -> some View {
        if let flow {
            Image(decorative: flow.bars, scale: 1)
                .resizable()
                .interpolation(.high)
        } else {
            color
        }
    }

    /// Apple's measures, as shares of the waveform's width: a bar at rest is a dot this wide, and at
    /// full height this wide; the bars' middles are evenly apart, the outer ones half a full bar in.
    static let restWidth: CGFloat = 5.0 / 48
    static let fullWidth: CGFloat = 7.0 / 60

    /// Where a bar of `level`, 0 to 1, is: as tall as its share of the waveform, a dot at least, and a
    /// little wider the taller it is.
    static func bar(_ index: Int, level: Float, in size: CGSize) -> CGRect {
        let level = CGFloat(min(max(level, 0), 1))
        let rest = size.width * restWidth, full = size.width * fullWidth
        let width = rest + (full - rest) * level
        // Native bars keep the resting dot's minimum height, even as their width grows.
        let height = max(rest, size.height * level)
        let middle = full / 2 + CGFloat(index) * (size.width - full) / CGFloat(AudioLevels.bands - 1)
        return CGRect(x: middle - width / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    /// The bars while nothing plays: six dots, as Apple's waveform paused (`WaveformState.paused`),
    /// rather than the arch it shows playing with nothing to show.
    static let resting: [Float] = Array(repeating: 0, count: AudioLevels.bands)
    /// Native playing(.motionless), used when the user reduces motion.
    static let motionless: [Float] = [0.25, 0.5, 0.75, 0.75, 0.5, 0.25]
    /// Measured for the native custom-size renderer at both 16 and 21 points.
    static let cornerRadius: CGFloat = 1
    /// Playback resuming eases the bars out of their dots over 80 ms, with Apple's ease-out. Pausing
    /// alone uses the longer settling curve into dots.
    static let readingIn = 0.08
    static let readingCurve = Animation.timingCurve(0, 0, 0.58, 1, duration: readingIn)
    /// Each new reading eases in over 25 ms, on the same curve. Apple's takes 80 ms, nearly the whole
    /// 85 ms until its next reading, so its bars reach every one. Glance's come 60 times a second (see
    /// `BinnedFFT.readingsPerSecond`), and over 80 ms each was cut short by the next: a short bass hit
    /// never reached its height, the bass bars' tallest moments standing 15 to 25% lower than Apple's
    /// on "Angel of Death". Over 25 ms they stand as tall as Apple's, bass and treble alike, to a tenth
    /// of a point at every height, modeled from the song's sound, the model checked against both
    /// waveforms recorded side by side (2026-12-14).
    static let nextReadingIn = 0.025
    static let nextReadingCurve = Animation.timingCurve(0, 0, 0.58, 1, duration: nextReadingIn)
    static let settlingIn = 0.9
    static let settling = Animation.timingCurve(0.33, 1, 0.67, 1, duration: settlingIn)
    static let settlingCurve = CAMediaTimingFunction(controlPoints: 0.33, 1, 0.67, 1)
    /// A new cover's colors come into the bars on a spring with no bounce, as the cover starts to
    /// turn: half way in 0.13 seconds, nine tenths by 0.3, all there by 0.5, as measured frame by
    /// frame in a recording of the iPhone's island (the user, 2026-12-10), four changes of song
    /// alike.
    static let newColorsResponse = 0.5

    /// The made-up song's bars, for the welcome tour and the test scenes: a made-up beat, as the
    /// analysis would hear it, a reading at a time, as often as music's come.
    static func demoLevels(at t: Double) -> [Float] {
        let reading = (t * demoRate).rounded(.down) / demoRate
        return demoHeard(at: reading).enumerated().map { band, loudness in
            BinnedFFT.height(of: (1 - BinnedFFT.tilt * Float(band)) * Float(0.3 + 0.75 * loudness))
        }
    }

    /// How many times a second the made-up song is read: as often as music is.
    static let demoRate = 48_000 / Double(BinnedFFT.hop(sampleRate: 48_000))

    /// The made-up song's beats a second: a little under two.
    private static let demoTempo = 1.8
    /// How often the made-up song hits hard: on the first of every eight beats, the only kick that
    /// takes the waveform to its full height.
    private static let demoAccent = 8.0

    /// How loud the made-up song is in each band, 0 to 1, left to right: a kick on every beat, harder
    /// every eight, a bass line on every half beat, a voice wandering through the mids, a snare on
    /// every other beat and hi-hats on every half beat, each a little harder or softer as played.
    static func demoHeard(at t: Double) -> [Double] {
        let beats = t * demoTempo
        let beat = beats.rounded(.down)
        let sinceBeat = (beats - beat) / demoTempo
        let halves = beats * 2
        let half = halves.rounded(.down)
        let sinceHalf = (halves - half) / (demoTempo * 2)
        let played = 0.75 + 0.25 * demoVariation(half)
        let hard = beat.truncatingRemainder(dividingBy: demoAccent) == 0 ? 1 : 0.8
        let kick = hard * (sinceBeat < 0.07 ? 1 : exp(-(sinceBeat - 0.07) / 0.14))
        let snare = beat.truncatingRemainder(dividingBy: 2) == 1 ? exp(-sinceBeat / 0.12) : 0
        let hat = exp(-sinceHalf / 0.06) * played
        let note = exp(-sinceHalf / 0.25) * played
        let voice = 0.55 + 0.2 * sin(t * 2 * .pi / 4.4) + 0.15 * sin(t * 2 * .pi * 2.9 + 2 * sin(t * 1.3))
        let loudness = [
            0.2 + 0.8 * kick, 0.25 + 0.55 * note, voice, 0.2 + 0.3 * voice + 0.45 * snare, 0.2 + 0.5 * snare + 0.3 * hat,
            0.15 + 0.7 * hat,
        ]
        return loudness.map { min(max($0, 0), 1) }
    }

    /// 0 to 1, the same for the same half beat, different from one to the next.
    private static func demoVariation(_ half: Double) -> Double {
        let x = sin(half * 12.9898) * 43758.5453
        return x - x.rounded(.down)
    }

    /// The made-up song's last four spectrum reports, oldest first, as `AudioLevels` holds music's for
    /// the colors behind the player (see `BackdropSpectrum`): as often as Apple's come, the kick and
    /// the bass line most of the sound, the voice and snare some, the hi-hats a little.
    static func demoReports(at t: Double) -> [SIMD4<Float>] {
        let interval = Double(BackdropSpectrum.window) / 48_000
        let newest = (t / interval).rounded(.down)
        return (0..<BackdropSpectrum.ramp.count).reversed().map { back in
            let heard = demoHeard(at: (newest - Double(back)) * interval)
            let bass = 0.55 * heard[0] + 0.3 * heard[1], middle = 0.12 * (heard[2] + heard[3]), treble = 0.02 * (heard[4] + heard[5])
            return SIMD4(Float(0.9 * bass), Float(0.9 * middle), Float(0.9 * treble), 1)
        }
    }

    /// Where the bars draw together: a dot in the middle, where the symbol springs from.
    private func gathered(in size: CGSize) -> CGRect {
        let dot = size.width * Self.restWidth
        return CGRect(x: size.width / 2 - dot / 2, y: size.height / 2 - dot / 2, width: dot, height: dot)
    }
}

/// The music's levels, for the waveform in Settings' pictures of the notch.
private struct HeardLevels<Content: View>: View {
    @ObservedObject private var audio = AudioLevels.shared
    @ViewBuilder let content: ([Float]) -> Content

    var body: some View { content(audio.levels) }
}

/// The bars in the notch on the screen, drawn by Core Animation. Through SwiftUI each reading would
/// redraw the whole notch, which took about half of a core with the notch closed. Here each reading only
/// updates six mask layers over the cover's colors, from their displayed bounds as Apple's does.
private struct LiveBars: NSViewRepresentable {
    let color: NSColor
    let flow: ArtworkFlow?
    let isPlaying: Bool
    /// The made-up song's levels rather than the music's.
    var demo = false
    var reduceMotion = false

    func makeNSView(context: Context) -> LiveBarsView { LiveBarsView() }

    func updateNSView(_ view: LiveBarsView, context: Context) {
        view.reduceMotion = reduceMotion
        view.show(color: color, colors: flow?.bars)
        view.isPlaying = isPlaying
        view.demo = demo
    }
}

final class LiveBarsView: NSView {
    private let clip = CALayer()
    private let mask = CALayer()
    private let bars = (0..<AudioLevels.bands).map { _ in CALayer() }
    private let colors = CALayer()
    /// The last cover's colors, fading out over a new one's.
    private var fading: CALayer?
    private var hearing: AnyCancellable?
    /// For the made-up song: the screen's frames, and the reading last drawn.
    private var frames: CADisplayLink?
    private var reading = -1.0
    private var levels = [Float](repeating: 0, count: AudioLevels.bands)
    private var laidOutSize = CGSize.zero

    var reduceMotion = false {
        didSet {
            guard reduceMotion != oldValue else { return }
            frames?.isPaused = reduceMotion || !isPlaying
            redraw()
        }
    }

    var isPlaying = false {
        didSet {
            frames?.isPaused = reduceMotion || !isPlaying
            guard isPlaying != oldValue else { return }
            if isPlaying {
                redraw(over: WaveformGlyph.readingIn)
            } else {
                redraw(over: WaveformGlyph.settlingIn, curve: WaveformGlyph.settlingCurve)
            }
        }
    }

    /// The made-up song's levels, made up here, rather than the music's.
    var demo = false {
        didSet {
            if demo != oldValue { listen() }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        colors.contentsGravity = .resize
        clip.mask = mask
        for bar in bars {
            bar.backgroundColor = CGColor(gray: 1, alpha: 1)
            bar.cornerCurve = .continuous
            bar.cornerRadius = WaveformGlyph.cornerRadius
            mask.addSublayer(bar)
        }
        clip.addSublayer(colors)
        layer?.addSublayer(clip)
        updateLayout()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The button around it takes the clicks.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(color: NSColor, colors picture: CGImage?) {
        let background = picture == nil ? color.cgColor : nil
        let shown = colors.contents.map { $0 as AnyObject }
        guard shown !== picture || colors.backgroundColor != background else { return }
        // What was there fades out over the new colors, as the iPhone's waveform takes a new
        // cover's; the first colors, and every change with Reduce Motion on, come at once.
        let fades = (shown != nil || colors.backgroundColor != nil) && !reduceMotion && window != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fading?.removeFromSuperlayer()
        fading = nil
        if fades {
            let last = CALayer()
            last.frame = colors.bounds
            last.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            last.contentsGravity = .resize
            last.contents = colors.contents
            last.backgroundColor = colors.backgroundColor
            last.opacity = 0
            colors.addSublayer(last)
            fading = last
            let spring = CASpringAnimation(keyPath: "opacity")
            let speed = 2 * Double.pi / WaveformGlyph.newColorsResponse
            spring.mass = 1
            spring.stiffness = speed * speed
            spring.damping = 2 * speed
            spring.fromValue = 1
            spring.toValue = 0
            spring.duration = spring.settlingDuration
            spring.speed = Float(NotchMotion.pace)
            CATransaction.setCompletionBlock { [weak self, weak last] in
                guard let last, self?.fading === last else { return }
                last.removeFromSuperlayer()
                self?.fading = nil
            }
            last.add(spring, forKey: "fade")
        }
        colors.contents = picture
        colors.backgroundColor = background
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let scale = window?.backingScaleFactor ?? 2
        mask.contentsScale = scale
        for bar in bars { bar.contentsScale = scale }
        listen()
    }

    private func listen() {
        hearing = nil
        frames?.invalidate()
        frames = nil
        guard window != nil else { return }
        if demo {
            // Read by the screen's frames, so each reading shows on the first frame due after it.
            let link = displayLink(target: self, selector: #selector(nextFrame(_:)))
            link.isPaused = reduceMotion || !isPlaying
            link.add(to: .main, forMode: .common)
            frames = link
        } else {
            hearing = AudioLevels.shared.$levels.removeDuplicates().sink { [weak self] levels in
                MainActor.assumeIsolated { self?.heard(levels) }
            }
        }
    }

    /// A reading of the music. Paused, the bars stay as they're settling into dots: the music is
    /// still heard for a moment after it pauses, and each reading had cut the settling short, the
    /// bars snapping into dots a tenth of a second in.
    func heard(_ levels: [Float]) {
        self.levels = levels
        if isPlaying && !reduceMotion { redraw(over: WaveformGlyph.nextReadingIn) }
    }

    /// The made-up song as it is when this frame shows, by the same clock as the colors behind
    /// the player, drawn only when a new reading is due, as music's are.
    @objc private func nextFrame(_ link: CADisplayLink) {
        let t = Date.now.timeIntervalSinceReferenceDate + link.targetTimestamp - CACurrentMediaTime()
        let now = (t * WaveformGlyph.demoRate).rounded(.down)
        guard now != reading else { return }
        reading = now
        levels = WaveformGlyph.demoLevels(at: t)
        redraw(over: WaveformGlyph.nextReadingIn)
    }

    override func layout() {
        super.layout()
        updateLayout()
    }

    private func updateLayout() {
        // Unrelated hosting-view layouts must not restart an in-flight reading or pause.
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clip.frame = bounds
        mask.frame = bounds
        // The whole cover across the whole waveform.
        colors.frame = bounds
        CATransaction.commit()
        redraw()
    }

    /// Native bars animate their bounds independently, retaining a continuous corner curve.
    /// Retarget from presentation geometry so an interrupted reading never jumps to its old target.
    private func redraw(over duration: Double = 0, curve: CAMediaTimingFunction = CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1)) {
        guard bounds.width > 0 else { return }
        let shown = isPlaying ? (reduceMotion ? WaveformGlyph.motionless : levels) : WaveformGlyph.resting
        let duration = reduceMotion ? 0 : duration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            let rect = WaveformGlyph.bar(index, level: shown[index], in: bounds.size)
            let targetBounds = CGRect(origin: .zero, size: rect.size)
            let targetPosition = CGPoint(x: rect.midX, y: rect.midY)
            let presented = bar.presentation() ?? bar
            if duration == 0 {
                bar.removeAllAnimations()
            }
            if bar.bounds != targetBounds {
                if duration > 0 {
                    let change = CABasicAnimation(keyPath: "bounds")
                    change.fromValue = NSValue(rect: presented.bounds)
                    change.duration = duration
                    change.timingFunction = curve
                    bar.add(change, forKey: "bounds")
                }
                bar.bounds = targetBounds
            }
            if bar.position != targetPosition {
                if duration > 0 {
                    let change = CABasicAnimation(keyPath: "position")
                    change.fromValue = NSValue(point: presented.position)
                    change.duration = duration
                    change.timingFunction = curve
                    bar.add(change, forKey: "position")
                }
                bar.position = targetPosition
            }
        }
        CATransaction.commit()
    }
}
