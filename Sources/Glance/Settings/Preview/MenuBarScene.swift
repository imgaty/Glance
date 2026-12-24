//
//  MenuBarScene.swift
//  Glance
//
//  Created by Gaty on 20/12/2026.
//

import SwiftUI

/// What macOS shows of its own in the menu bar, for a picture of a screen to have there.
struct MenuBarLife: Equatable {
    /// What has come in, beside what's playing.
    var shows: PreviewActivity?
    /// What's playing is in the menu bar too.
    var playing = false
}

/// The right end of a display's menu bar and what's under it, or its left end in a language read from
/// the right, as macOS turns the whole bar round, as large as it is there, with macOS's own Live
/// Activities in it: what shows, in place of the notch's, with Menu Bar chosen for them (the
/// user, 2026-12-20: "the ACTUAL mac live activities"). Everything here is as macOS 27.3 draws it: the
/// activities as capsules left of the status icons, measured from recordings of its menu bar, and
/// what the Mac announces in glass under them, measured from Control Center's own banners
/// (SystemBannerUI), in macOS's words.
struct MenuBarEnd: View {
    let top: ScreenTop
    let life: MenuBarLife
    @ObservedObject private var wallpapers = Wallpapers.shared
    @ObservedObject private var items = MenuBarItems.shared

    /// Between one capsule and the next, and more to the first status icon than its own room leaves.
    private static let gap: CGFloat = 16
    private static let lead: CGFloat = 8

    /// How far from the display's end all of it goes: its icons as last laid out, what's playing, and
    /// the widest of the others beside it, with a little more left of them.
    static var room: CGFloat { Laid.out.icons + lead + NowPlayingPill.width + gap + MenuBarPill.widest + 16 }

    /// How wide the icons and the clock are, up to the display's end.
    @MainActor @Observable
    fileprivate final class Laid {
        static let out = Laid()
        var icons: CGFloat = 0
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: MenuBarBanner.gap) {
            HStack(spacing: 0) {
                pills
                    .padding(.trailing, Self.lead)
                status
            }
            .frame(height: top.menuBar)
            .offset(y: MenuBarStatus.drop(on: top))
            ZStack {
                if let banner = life.shows.flatMap(MenuBarBanner.init) {
                    banner
                        .id(banner.activity)
                        .transition(.opacity)
                }
            }
            .padding(.trailing, MenuBarBanner.edge)
        }
        .fixedSize()
        .onAppear { items.watch() }
        .onDisappear { items.unwatch() }
    }

    /// The Mac's own icons and clock, as macOS puts them there (see `MenuBarItems`).
    private var status: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) { MenuBarStatus.icons(items.icons, display: life.shows == .level) }
            MenuBarStatus.clock(items.clock)
        }
        .modifier(MenuBarInk(light: wallpapers.lightTop(for: top.screen)))
        .padding(.trailing, MenuBarStatus.edge)
        .animation(.easeInOut(duration: 0.25), value: items.icons)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { Laid.out.icons = $0 }
    }

    private var pills: some View {
        HStack(spacing: Self.gap) {
            if life.playing {
                NowPlayingPill()
                    .transition(.opacity)
            }
            if let shows = life.shows, let pill = MenuBarPill(shows) {
                pill
                    .id(shows)
                    .transition(.opacity)
            }
        }
    }
}

/// The menu bar's right end, as both pictures of it draw it: every icon the Mac has there, and the
/// clock, sized and spaced as macOS 27.3 does (its own frames, read off the bar).
enum MenuBarStatus {
    /// From the clock to the display's end, where the dot for the microphone or the screen goes.
    static let edge: CGFloat = 20
    /// Beside a camera, macOS's menu bar is a point taller than the camera housing, its icons in its middle.
    static func drop(on top: ScreenTop) -> CGFloat { top.camera ? 0.5 : 0 }
    /// Half of what's between one icon and the next, and between two apps', which have more around them.
    private static let gap: CGFloat = 8, appGap: CGFloat = 9
    /// The lit capsule behind an icon whose banner shows.
    private static let lit = CGSize(width: 46, height: 24)

    /// `display`: the brightness is changing, so Control Center's icon is the display's, lit.
    @MainActor @ViewBuilder static func icons(_ icons: [MenuBarIcon], display: Bool = false) -> some View {
        let apps = icons.map { if case .system = $0.kind { false } else { true } }
        ForEach(Array(icons.enumerated()), id: \.element.id) { at, icon in
            Group {
                switch icon.kind {
                case .glance:
                    Image(nsImage: GlanceLogo.menuBar).renderingMode(.template).frame(width: 18)
                case .app:
                    let title = icon.title ?? ""
                    HStack(spacing: 4) {
                        // One that shows only words, and ships no picture, has none.
                        if let picture = icon.picture, icon.isOwn || title.isEmpty {
                            Image(nsImage: picture).renderingMode(picture.isTemplate ? .template : .original)
                        }
                        if !title.isEmpty { Text(verbatim: title) }
                    }
                    // As wide as the app has it, the room on each side being in that.
                    .frame(minWidth: icon.width.map { max($0 - appGap * 2, 0) })
                case .system(let item):
                    let lights = display && item == .controlCenter
                    SystemIcon(item: item, symbol: lights ? "display" : item.symbol)
                        // Exactly, as macOS spaces them, but for a battery with its percentage.
                        .frame(width: item == .battery && MenuBarItems.shared.status.showsPercentage ? nil : item.width)
                        .background {
                            if lights {
                                Capsule().fill(.white.opacity(0.18)).frame(width: lit.width, height: lit.height)
                                    .transition(.opacity)
                            }
                        }
                }
            }
            .padding(.leading, apps[at] && at > 0 && apps[at - 1] ? appGap : gap)
            .padding(.trailing, apps[at] && at + 1 < apps.count && apps[at + 1] ? appGap : gap)
            .transition(.opacity)
        }
    }

    /// One of the system's, as Control Center draws it: its symbols, sizes and weights fitted to the
    /// icons on screen.
    struct SystemIcon: View {
        let item: MenuBarItem
        let symbol: String
        @ObservedObject private var output = AudioOutput.shared
        @ObservedObject private var items = MenuBarItems.shared

        var body: some View {
            switch item {
            case .battery:
                let status = items.status, level = Double(status.battery?.percent ?? 100) / 100
                HStack(spacing: 4) {
                    if status.showsPercentage { Text(level.formatted(.percent.precision(.fractionLength(0)))).font(.system(size: 12)) }
                    BatteryIcon(level: level, onPower: status.battery?.onPower ?? false, lowPower: status.lowPower, isLow: status.isLow)
                }
            case .sound:
                // A device's own symbol sits higher than the speaker's.
                Image(systemName: symbol, variableValue: output.speakerLevel ?? 1)
                    .font(.system(size: 14, weight: .medium))
                    .offset(y: output.speakerLevel == nil ? -0.6 : 0.5)
            case .bluetooth, .airDrop:
                SystemSymbol.glyph(symbol, size: 14, weight: .medium)
            case .wifi:
                Image(systemName: symbol, variableValue: Double(items.status.wifiBars) / 3)
                    .font(.system(size: 15, weight: .medium))
                    .offset(y: -1)
            default:
                Image(systemName: symbol).font(.system(size: 14, weight: .medium))
            }
        }
    }

    /// The battery, which isn't a symbol: put together as Control Center's own code does it, from its own
    /// pieces. A shell at half strength is filled to the whole point its level comes to, and the bolt,
    /// while the Mac is on power, has a gap its own shape cut around it.
    private struct BatteryIcon: View {
        let level: Double
        let onPower: Bool
        let lowPower: Bool
        let isLow: Bool

        private static let size = CGSize(width: 23, height: 12)
        private static let pieces = Bundle(path: "/System/Library/CoreServices/ControlCenter.app")
        private static let bolt = pieces?.image(forResource: "battery-bolt-large")
        private static let gap = pieces?.image(forResource: "battery-bolt-mask-large")
        private static let end = pieces?.image(forResource: "battery-cap")
        /// The bolt's middle is a quarter of a point right of the shell's.
        private static let lean: CGFloat = 0.25

        var body: some View {
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    Rectangle().fill(.secondary)
                    Rectangle().fill(tint).frame(width: max((Self.size.width * min(max(level, 0), 1)).rounded(), 2))
                }
                .frame(width: Self.size.width, height: Self.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay { if onPower, let gap = Self.gap { Image(nsImage: gap).offset(x: Self.lean).blendMode(.destinationOut) } }
                .overlay { if onPower, let bolt = Self.bolt { Image(nsImage: bolt).renderingMode(.template).offset(x: Self.lean) } }
                .compositingGroup()
                if let end = Self.end { Image(nsImage: end).renderingMode(.template) }
            }
        }

        /// Yellow in Low Power Mode, and red once macOS warns that it's low.
        private var tint: AnyShapeStyle {
            lowPower ? AnyShapeStyle(.yellow) : isLow && !onPower ? AnyShapeStyle(.red) : AnyShapeStyle(.primary)
        }
    }

    /// As Clock settings have it, a little apart from the icons.
    @ViewBuilder static func clock(_ clock: MenuBarClock) -> some View {
        Group {
            if clock.analog {
                Image(systemName: "clock").font(.system(size: 14))
            } else {
                TimelineView(.periodic(from: Calendar.current.startOfDay(for: .now), by: clock.seconds ? 1 : 60)) {
                    // Every digit as wide as the next, so the icons beside it never move with the time.
                    Text(verbatim: clock.text(at: $0.date)).monospacedDigit()
                }
            }
        }
        // macOS sets its words a little above the middle.
        .offset(y: -1)
        .padding(.leading, gap)
    }
}

/// The menu bar's own color, read off macOS 27.3's: a white the desktop picture shows through a little,
/// or black on one that's light along the top, without a shadow.
struct MenuBarInk: ViewModifier {
    let light: Bool

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13))
            .lineLimit(1)
            .foregroundStyle(light ? .black.opacity(0.85) : .white.opacity(0.9))
    }
}

// MARK: - The activities

/// A Live Activity in macOS's menu bar: a capsule 24 points tall, black through which a little of
/// the desktop shows, with what it says at its ends.
private struct PillShape<Content: View>: View {
    let width: CGFloat
    @ViewBuilder let content: Content

    static var height: CGFloat { 24 }

    var body: some View {
        content
            .frame(width: width, height: Self.height)
            .background(Capsule().fill(.black.opacity(0.8)))
    }
}

/// What's playing: its cover, and the waveform in its colors.
struct NowPlayingPill: View {
    @EnvironmentObject private var nowPlaying: NowPlaying
    static let width: CGFloat = 58

    var body: some View {
        PillShape(width: Self.width) {
            HStack(spacing: 0) {
                ArtworkTile(image: nowPlaying.artwork)
                Spacer(minLength: 0)
                WaveformGlyph(
                    color: nowPlaying.accent(from: .artwork), flow: nowPlaying.flow(from: .artwork), isPlaying: nowPlaying.isPlaying,
                    demo: nowPlaying.picturedSound
                )
                .frame(width: 16, height: 14)
            }
            .padding(.leading, 7)
            .padding(.trailing, 7.2)
        }
    }

    private struct ArtworkTile: View {
        let image: NSImage?

        var body: some View {
            Group {
                if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFill() } else { Color.white.opacity(0.2) }
            }
            .frame(width: 16, height: 16)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        }
    }
}

/// The other kinds, each as macOS has it there; nil for what's announced under the menu bar instead
/// (see `MenuBarBanner`), and for what's playing, which has its own. The screen's, the microphone's
/// and Clock's are as seen in macOS's menu bar; AirDrop's, a shortcut's, music recognition's and the
/// stopwatch's are what those activities give the Dynamic Island beside the camera, which is what
/// the menu bar draws of any.
struct MenuBarPill: View {
    private let activity: PreviewActivity
    /// When it came in, for the times on it.
    @State private var start: Date

    init?(_ activity: PreviewActivity, since start: Date = .now) {
        switch activity {
        case .announcement, .charging, .lowBattery, .device, .focus, .level: return nil
        case .call, .airDrop, .screenRecording, .screenSharing, .voiceMemo, .timer, .stopwatch, .alarm, .recognition, .shortcut, .control: self.activity = activity
        }
        _start = State(initialValue: start)
    }

    /// Whether macOS has a kind in the menu bar itself.
    static func has(_ activity: PreviewActivity) -> Bool { MenuBarPill(activity) != nil }

    /// The notch's height whose drawings are a ring 14 points across.
    private static let ring = 14 / TimerLayout.ring
    private static let digits = Font.system(size: 13, weight: .medium).monospacedDigit()
    /// An alarm's, for an hour of two digits.
    static let widest: CGFloat = 76

    var body: some View {
        switch activity {
        case .screenRecording:
            PillShape(width: 46) {
                Circle().fill(Color(.sRGB, red: 1, green: 66 / 255, blue: 69 / 255)).frame(width: 11.2, height: 11.2)
            }
        case .screenSharing:
            PillShape(width: 56) { SystemSymbol.glyph(RecordingLook.shareSymbol, size: 13).foregroundStyle(RecordingLook.shareBlue) }
        case .voiceMemo:
            PillShape(width: 56) { Image(systemName: "mic.fill").font(.system(size: 13)).foregroundStyle(.orange) }
        case .call:
            PillShape(width: 46) {
                HStack(spacing: 0) {
                    CallAvatar(call: CallShown(name: "Alex Morgan", over: "Phone", app: CallAudio.phone, phase: .connected(since: start)), side: 16)
                    Spacer(minLength: 0)
                    Image(systemName: "phone.down.fill").font(.system(size: 9)).foregroundStyle(.white.opacity(0.55))
                }
                .padding(.leading, 4)
                .padding(.trailing, 6)
            }
        case .timer:
            let timer = NotchTimer.State.running(until: start + 300, total: 300)
            clock(width: 64) {
                TimerRing(state: timer, height: Self.ring)
            } time: {
                TimelineView(.periodic(from: start, by: 0.5)) { Text(NotchTimer.format(timer.left(at: $0.date))) }
            }
        case .stopwatch:
            let watch = Stopwatch.running(since: start)
            clock(width: 64) {
                StopwatchMark(watch: watch, height: Self.ring)
            } time: {
                TimelineView(.periodic(from: start, by: 0.5)) { Text(Stopwatch.format(watch.elapsed(at: $0.date))) }
            }
        case .alarm:
            let time = start.formatted(.dateTime.hour().minute())
            // A digit wider for an hour of two.
            clock(width: time.prefix { $0.isNumber }.count > 1 ? Self.widest : 68) {
                AlarmClockGlyph(height: 14, tint: TimerLayout.ink)
            } time: {
                Text(time)
            }
        case .airDrop:
            ends(width: 59) {
                AirDropSymbol.glyph(size: 13, weight: .medium).foregroundStyle(AirDropLayout.tint)
            } trailing: {
                AirDropRing(fraction: 0.35, diameter: 14, line: 2.2)
            }
        case .shortcut:
            let shown = Self.shortcut
            ends(width: 59) {
                ShortcutTile(look: shown.shownLook, side: 16, restingHeight: PillShape<EmptyView>.height)
            } trailing: {
                TaskRing(status: ShortcutRunGlyph.status(for: shown.run), diameter: 16, tint: shown.shownLook.tint)
            }
        case .recognition:
            ends(width: 59) {
                ShazamMark(listening: true, side: 14)
            } trailing: {
                ListeningWave()
            }
        case .control:
            ends(width: 46) {
                AppControlMark(size: 12, centered: false)
            } trailing: {
                Text(AppControl.example.apps.count.formatted()).font(Self.digits)
            }
        case .announcement, .charging, .lowBattery, .device, .focus, .level:
            EmptyView()
        }
    }

    /// Part of the way through, as its ring says.
    private static let shortcut: ShortcutShown = {
        var run = ShortcutRun.fixture()
        run.progress = 0.4
        return ShortcutShown(run: run)
    }()

    /// What Shazam's hearing, made up: nothing is listened to.
    private struct ListeningWave: View {
        @StateObject private var levels = RecordingLevels()

        var body: some View {
            ShazamWave(levels: levels, height: 36)
                .onAppear {
                    (levels.madeUp, levels.withBands) = (true, true)
                    levels.start()
                }
                .onDisappear { levels.stop() }
        }
    }

    /// Clock's: a ring at the left end and the time, in its orange.
    private func clock(width: CGFloat, @ViewBuilder mark: () -> some View, @ViewBuilder time: () -> some View) -> some View {
        ends(width: width, mark) { time().font(Self.digits).foregroundStyle(TimerLayout.ink).fixedSize() }
    }

    private func ends(width: CGFloat, @ViewBuilder _ leading: () -> some View, @ViewBuilder trailing: () -> some View) -> some View {
        PillShape(width: width) {
            HStack(spacing: 0) {
                leading()
                Spacer(minLength: 0)
                trailing()
            }
            .padding(.leading, 8)
            .padding(.trailing, 9)
        }
    }
}

// MARK: - What the Mac announces

/// One of Control Center's banners: glass under the menu bar, at the screen's right end, with a
/// symbol, two lines of words in the middle, and a ring with a level in it; or the sound's or the
/// brightness's level.
struct MenuBarBanner: View {
    let activity: PreviewActivity

    @Environment(\.colorScheme) private var colorScheme

    /// Under the menu bar, and from the screen's right end.
    static let gap: CGFloat = 4
    static let edge: CGFloat = 10

    init?(_ activity: PreviewActivity) {
        switch activity {
        case .lowBattery, .device, .focus, .level: self.activity = activity
        case .announcement, .charging, .call, .airDrop, .screenRecording, .screenSharing, .voiceMemo, .timer, .stopwatch, .alarm, .recognition, .shortcut, .control:
            return nil
        }
    }

    var body: some View {
        content
            .foregroundStyle(.primary)
            .glassEffect(BannerGlass.glass, in: Capsule())
    }

    @ViewBuilder private var content: some View {
        switch activity {
        case .level:
            // Tall enough for the banner's own 66 points.
            LiveLevelView(restingHeight: (66 - LevelLayout.row) / 2)
                .environment(\.activityPreview, true)
                .frame(width: LevelLayout.width, height: 66)
                // Drawn in white, for the notch's black: black on the light banner.
                .modifier(Inverted(on: colorScheme == .light))
        case .device:
            lines("AirPods Pro", Self.words("HID_DEVICE_CONNECTED"), width: 235, level: 88) {
                Image(systemName: "airpods.pro").symbolRenderingMode(.hierarchical).font(.system(size: 22)).foregroundStyle(.secondary)
                    .frame(width: 28)
                    .padding(.leading, 12)
            }
        case .lowBattery:
            lines(Self.words("Low Battery"), Self.words("Plug in soon to recharge"), width: 269.5, level: 20) {
                LowBattery().padding(.leading, 14)
            }
        case .focus:
            lines(Self.focusName, Self.words("FOCUS_MODE_ON"), width: 220) {
                Image(systemName: "moon.fill").resizable().scaledToFit().frame(width: 24, height: 24)
                    .foregroundStyle(Color(.sRGB, red: 152 / 255, green: 133 / 255, blue: 1))
                    .padding(.leading, 14)
            }
        case .announcement, .charging, .call, .airDrop, .screenRecording, .screenSharing, .voiceMemo, .timer, .stopwatch, .alarm, .recognition, .shortcut, .control:
            EmptyView()
        }
    }

    /// The words in the middle of the banner, wider for longer ones; the symbol and the ring at its
    /// ends.
    private func lines(_ title: String, _ detail: String, width: CGFloat, level: Int? = nil, @ViewBuilder symbol: () -> some View) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 62)
        .frame(minWidth: width, minHeight: 52, maxHeight: 52)
        .overlay(alignment: .leading) { symbol() }
        .overlay(alignment: .trailing) { if let level { LevelRing(level: level).padding(.trailing, 8) } }
    }

    private static func words(_ key: String) -> String {
        SystemNotices.words(key, table: "SystemBannerUI", of: URL(fileURLWithPath: "/System/Library/PrivateFrameworks/SystemBannerUI.framework"))
    }

    /// Do Not Disturb, as the Mac names it.
    private static var focusName: String {
        SystemNotices.words("MODE_NAME_DEFAULT", table: "Localizable", of: URL(fileURLWithPath: "/System/Library/PrivateFrameworks/DoNotDisturb.framework"))
    }

    private struct Inverted: ViewModifier {
        let on: Bool

        @ViewBuilder func body(content: Content) -> some View {
            if on { content.colorInvert() } else { content }
        }
    }

    /// A low battery's red, and a fuller one's green.
    private static let red = Color(.sRGB, red: 1, green: 91 / 255, blue: 86 / 255)
    private static let green = Color(.sRGB, red: 48 / 255, green: 209 / 255, blue: 88 / 255)

    /// A battery's level as a ring round its number.
    private struct LevelRing: View {
        let level: Int
        @Environment(\.colorScheme) private var colorScheme

        var body: some View {
            let color = level <= 20 ? MenuBarBanner.red : MenuBarBanner.green
            ZStack {
                Circle().inset(by: 2).stroke(colorScheme == .dark ? Color.white.opacity(0.22) : .black.opacity(0.36), lineWidth: 4)
                Circle().inset(by: 2)
                    .trim(from: 0, to: CGFloat(level) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(level.formatted())
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 36, height: 36)
        }
    }

    /// The Mac's battery, nearly empty.
    private struct LowBattery: View {
        var body: some View {
            HStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(.black.opacity(0.3))
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(MenuBarBanner.red)
                            .frame(width: 6, height: 11)
                            .padding(.leading, 3)
                    }
                    .frame(width: 34, height: 20)
                UnevenRoundedRectangle(bottomTrailingRadius: 2, topTrailingRadius: 2, style: .continuous)
                    .fill(.black.opacity(0.3))
                    .frame(width: 3, height: 7)
            }
        }
    }
}

/// The glass MenuBarAgent puts its banners in, read from its code on macOS 27.3: SwiftUI's own
/// `_Glass.regular` that doesn't adapt to what's behind, without a shadow, over a scrim, which makes
/// it darker in Dark Mode and lighter in light. Not public, so linked weakly and used only where it's
/// there, as `FadingGlass` is; the regular glass elsewhere.
enum BannerGlass {
    static let glass = make(scrim: true)
    /// The card a pill opens to, which has none of the banner's veil.
    static let card = make(scrim: false)

    private static func make(scrim: Bool) -> Glass {
        let all = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        let parts = [
            "$s7SwiftUI6_GlassV7regularACvgZ", "$s7SwiftUI6_GlassV8adaptiveyACSbF", "$s7SwiftUI6_GlassV15excludingShadowyACSbF",
            "$s7SwiftUI6_GlassV10forceScrimyACSbF",
        ]
        guard parts.allSatisfy({ dlsym(all, $0) != nil }), FadingGlass.laidOutAsGlass else { return .regular }
        let glass = Glass.privateRegular().privateAdaptive(false).privateExcludingShadow(true)
        return scrim ? glass.privateScrim(true) : glass
    }
}

/// SwiftUI's own, for `BannerGlass`, public only because a weak link needs it.
extension Glass {
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV7regularACvgZ")
    public static func privateRegular() -> Glass
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV8adaptiveyACSbF")
    public func privateAdaptive(_ on: Bool) -> Glass
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV15excludingShadowyACSbF")
    public func privateExcludingShadow(_ on: Bool) -> Glass
    @_weakLinked @_silgen_name("$s7SwiftUI6_GlassV10forceScrimyACSbF")
    public func privateScrim(_ on: Bool) -> Glass
}
