//
//  LevelView.swift
//  Glance
//
//  Created by Gaty on 10/12/2026.
//

import SwiftUI

/// The level as macOS 27.3 lays out its expanded banner for it, read from SystemBannerUI's own views
/// and the layers they draw (2026-12-10): 309 points wide whatever the notch, as tall as the notch,
/// then an 11-point row, then as tall again, with the symbol and the slider in the middle of it.
enum LevelLayout {
    static let width: CGFloat = 309
    static let row: CGFloat = 11
    @MainActor static func height(restingHeight h: CGFloat, hasCamera: Bool = false) -> CGFloat {
        macs.map { $0.height + top(restingHeight: h, hasCamera: hasCamera) } ?? h * 2 + row
    }
    /// How far down macOS's own starts: under a camera, as far as the glass its slider becomes while it's held needs to be
    /// clear of it, which stands that much higher than the slider.
    static func top(restingHeight h: CGFloat, hasCamera: Bool) -> CGFloat {
        hasCamera ? max(h + UnderCamera.clearance + 2 - sliderPlace.minY, 0) : 0
    }
    /// Each wing, so the notch is as wide as the banner.
    @MainActor static func wing(closedWidth: CGFloat) -> CGFloat { max(((macs?.width ?? width) - closedWidth) / 2, 0) }
    /// As large as macOS makes its own, whatever the display. None where it doesn't draw it.
    @MainActor private static let macs: CGSize? = {
        guard #available(macOS 27.3, *), MacBanners.has(.level) else { return nil }
        return MacLevelView.size
    }()

    /// The symbol's column: in from the leading end, its width, and the room after it before the
    /// slider; the symbol 26 points, regular, medium scale.
    static let symbolLeading: CGFloat = 16
    static let symbolColumn: CGFloat = 39
    static let symbolTrailing: CGFloat = 9
    static let symbolSize: CGFloat = 26
    /// An output's own picture, such as AirPods, in place of the speaker, placed as the speaker is.
    static let deviceSize: CGFloat = 21
    /// The capitals' height SwiftUI gives a 26-point symbol, by which the speaker is placed.
    static let capHeight: CGFloat = 18.5

    /// The slider, from the symbol's column to 31 points short of the trailing end, 14 tall, its track
    /// 4 tall in the middle of it; the level's leading corners 2 points round, its trailing ones only
    /// once it's full.
    static let slider = CGSize(width: 214, height: 14)
    static let sliderTrailing: CGFloat = 31
    static let sliderPlace = CGRect(origin: CGPoint(x: symbolLeading + symbolColumn + symbolTrailing, y: 32.5), size: slider)
    /// How far round it a click is the slider's to take or to leave, rather than the notch's, so one that just misses
    /// it doesn't open the notch.
    static let reach: CGFloat = 9
    static let track: CGFloat = 4
    static let fillCorner: CGFloat = 2
    /// Cut into 16 even steps by 15 gaps a point wide, each starting a step along.
    static let ticks = 16
    static let tickGap: CGFloat = 1
    /// The track's white, as SwiftUI's tertiary style resolves on the dark banner.
    static let trackOpacity = 0.247059

    /// How the level moves to a new one, as SystemBannerUI makes it: FluidSpringAnimation(response:
    /// 0.2, dampingFraction: 0.85), found in its memory (2026-12-10).
    static let motion = Animation.spring(response: 0.2, dampingFraction: 0.85)
}

/// The sound, the display's brightness or the keyboard's, as macOS 27.3's banner draws it: the
/// symbol for the level, swapped at once as it passes a step, or the sound's output where macOS
/// pictures it, bouncing as the level reaches an end;
/// the track cut into sixteen steps, white up to the level, which springs to each new one.
struct LevelView: View {
    let shown: LevelShown
    let restingHeight: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: shown.symbol)
                .symbolVariant(.fill)
                .font(.system(size: shown.symbolSize, weight: .regular))
                .imageScale(.medium)
                .foregroundStyle(.white)
                .contentTransition(.identity)
                .symbolEffect(.bounce.byLayer, value: shown.bounces)
                .alignmentGuide(.levelCapCenter) { $0[.firstTextBaseline] - LevelLayout.capHeight * shown.symbolSize / LevelLayout.symbolSize / 2 }
                .frame(width: LevelLayout.symbolColumn, alignment: shown.kind.alignment)
                .frame(maxHeight: .infinity)
                .offset(y: -shown.kind.lift)
                .padding(.leading, LevelLayout.symbolLeading)
                .padding(.trailing, LevelLayout.symbolTrailing)
            LevelSlider(value: shown.value)
            Spacer(minLength: 0)
        }
        .frame(width: LevelLayout.width, height: LevelLayout.height(restingHeight: restingHeight))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown.kind.name)
        .accessibilityValue(Int((shown.value * 100).rounded()).formatted(.percent))
    }
}

extension VerticalAlignment {
    /// The middle of a symbol's capitals, for a symbol that says where they are; the middle, for
    /// the rest.
    private enum LevelCapCenter: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] }
    }
    static let levelCapCenter = VerticalAlignment(LevelCapCenter.self)
}

/// The level as it changes (see `LevelActivity`); in the picture in Settings, the made-up one. macOS draws it and has its
/// slider dragged (see `MacLevelView`); Glance draws it only before macOS 27.3, which had no such banner.
struct LiveLevelView: View {
    @Environment(\.activityPreview) private var preview
    @Environment(\.macDrawsLevel) private var isMacs
    @Environment(\.hasCamera) private var hasCamera
    let restingHeight: CGFloat

    var body: some View {
        let level = preview ? LevelActivity.preview : .shared
        if #available(macOS 27.3, *), isMacs, MacBanners.has(.level) {
            MacLevelView(level: level, acts: !preview)
                .padding(.top, LevelLayout.top(restingHeight: restingHeight, hasCamera: hasCamera))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            Followed(level: level, restingHeight: restingHeight)
        }
    }

    private struct Followed: View {
        @ObservedObject var level: LevelActivity
        let restingHeight: CGFloat

        var body: some View { LevelView(shown: level.shown, restingHeight: restingHeight) }
    }
}

extension EnvironmentValues {
    /// Off where the notch is drawn into a picture, which takes no slider of macOS's: Glance draws the level there.
    @Entry var macDrawsLevel = true
}

/// The banner's slider, which only shows here: the track, the level over it, both cut into steps.
struct LevelSlider: View {
    let value: Double

    var body: some View {
        let full = value >= 1
        let corner = LevelLayout.fillCorner
        ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(.white.opacity(LevelLayout.trackOpacity))
            UnevenRoundedRectangle(
                topLeadingRadius: corner, bottomLeadingRadius: corner, bottomTrailingRadius: full ? corner : 0, topTrailingRadius: full ? corner : 0,
                style: .continuous
            )
            .fill(.white)
            .frame(width: LevelLayout.slider.width * min(max(value, 0), 1))
        }
        .frame(width: LevelLayout.slider.width, height: LevelLayout.track)
        .frame(height: LevelLayout.slider.height)
        .mask(LevelTicks().fill(style: FillStyle(eoFill: true)).flipsForRightToLeftLayoutDirection(true))
        .animation(LevelLayout.motion, value: value)
    }
}

/// The slider's mask, as SystemBannerUI's TickedTrackMask draws it: the whole slider, less a gap a
/// point wide at each step, filled even-odd.
struct LevelTicks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        let step = rect.width / CGFloat(LevelLayout.ticks)
        for tick in 1..<LevelLayout.ticks {
            path.addRect(CGRect(x: rect.minX + step * CGFloat(tick), y: rect.minY, width: LevelLayout.tickGap, height: rect.height))
        }
        return path
    }
}
