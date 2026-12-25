//
//  Pills.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import MediaCoreUI
import MobileTimerSupport
import NowPlayingUI
import ShazamKitUI
import SwiftUI
import SwiftUIHands

/// Which moment to show, and what of, as Glance asks for it (`ApplePills`).
struct Order: Codable {
    var title = "", length = 0.0
    /// When its clock began and since when it's stopped, in seconds of `Date`'s own.
    var start = Date.now.timeIntervalSinceReferenceDate
    var stopped: Double?
    /// Files: a song's cover or a shortcut's icon, and how far up each of six bars of sound is, reading after reading.
    var picture: String?, levels: String?

    /// How long it's gone on for, `ahead` seconds from now.
    func gone(_ ahead: Double) -> Double { max((stopped ?? Date.now.timeIntervalSinceReferenceDate + ahead) - start, 0) }
}

/// What's at both ends of one of macOS's own pills, drawn by the views Apple draws it with.
@MainActor protocol Pill: AnyObject {
    var start: AnyView { get }
    var end: AnyView? { get }
    /// `start` and `end` may be others after it.
    func take(_ order: Order) throws
}

@MainActor enum Pills {
    /// Shows everything `ahead` seconds before it's due.
    static func make(_ kind: String, ahead: Double) throws -> any Pill {
        switch kind {
        case "timer": try TimerPill(ahead)
        case "stopwatch": try StopwatchPill(ahead)
        case "screenRecording": try RecordingPill()
        case "shortcut": try ShortcutPill()
        case "airDrop": try AirDropPill()
        case "recognition": try ShazamPill(ahead)
        case "playing": try MusicPill(ahead)
        default: throw Missing(name: kind)
        }
    }

    /// The types of one of Apple's apps, whose own words and drawings its views then find.
    fileprivate static func app(_ name: String, in folder: String = "/System/Library/CoreServices", kind: String = "app") throws -> [String: Any.Type] {
        let app = "\(folder)/\(name).\(kind)"
        Home.be(app)
        return types(in: try Library.load("\(app)/Contents/MacOS/\(name)"))
    }
}

// MARK: - Clock's

@MainActor private final class TimerPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?
    private let types: [String: Any.Type], all: AnyObject, ahead: Double

    init(_ ahead: Double) throws {
        types = try Pills.app("ClockAngel")
        (all, self.ahead) = (try object(types.find("TimerObservableModel")), ahead)
    }

    func take(_ order: Order) throws {
        let model = try types.find("TimerModel"), isRunning = order.stopped == nil
        let timer = try object(
            model,
            [
                // Two is stopped, three running.
                "_timerState": number(field("_timerState", of: model).type, isRunning ? 3 : 2), "_duration": order.length, "_label": Optional(order.title) as Any,
                "_fireDate": Optional(Date.now.addingTimeInterval(max(order.length - order.gone(ahead), 0))) as Any, "mtTimer": object(named: "MTMutableTimer"),
            ])
        func side(_ name: String) throws -> AnyView {
            try view(types.find(name), ["_timer": around(model), "_obstructionSize": surroundings(CGSize.zero)]).around(timer).around(all)
        }
        (start, end) = (try side("TimerCompactLeadingView"), try side("TimerCompactTrailingView"))
    }
}

/// Clock's own watch tells it the time as it goes by. Here this does.
@MainActor private final class StopwatchPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?
    private let types: [String: Any.Type], ahead: Double
    private var order = Order(), watch: AnyObject?

    init(_ ahead: Double) throws {
        (types, self.ahead) = (try Pills.app("ClockAngel"), ahead)
        Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tell() } }
    }

    /// Everything on it that goes by. Not the first of its fields, which holds who follows them all.
    private var time: [String: Any] {
        let gone = order.gone(ahead), words = Duration.seconds(gone.rounded(.down)).formatted(.time(pattern: .minuteSecond))
        return ["_totalTimeWithoutMs": words, "_currentTime": words, "_currentTimeWithoutMs": words, "_totalTimeInterval": gone, "_currentTimeInterval": gone]
    }

    func take(_ order: Order) throws {
        self.order = order
        let model = try types.find("ObservableStopwatchModel"), state = try field("_state", of: model).type as? any Publishes.Type
        let watch = try object(
            model,
            [
                // One is stopped, two running.
                "_state": number(state?.value ?? Int.self, order.stopped == nil ? 2 : 1), "_startingDate": Date.now.addingTimeInterval(-order.gone(ahead)), "_lap": 1,
                "autoFormatter": StopwatchAutoFormatter(), "msThreshold": 3600.0,
            ].merging(time) { $1 })
        self.watch = watch
        func side(_ name: String) throws -> AnyView {
            try view(types.find(name), ["_observableModel": around(model), "_obstructionSize": surroundings(CGSize.zero)]).around(watch)
        }
        (start, end) = (try side("StopwatchCompactLeadingView"), try side("StopwatchCompactTrailingView"))
    }

    private func tell() {
        guard let watch, order.stopped == nil else { return }
        let place = Unmanaged.passUnretained(watch).toOpaque(), time = time
        for field in fields(type(of: watch)) {
            if let value = time[field.name], let publishes = field.type as? any Publishes.Type { put(published(value, as: publishes.value), at: place + field.at) }
        }
        changed(watch)
    }
}

// MARK: - Screenshot's, Shortcuts' and AirDrop's

@MainActor private final class RecordingPill: Pill {
    let start: AnyView, end: AnyView? = nil

    init() throws {
        let types = try Pills.app("screencaptureui")
        let recording = try pick(types.find("ScreenRecordingActivityAttributes.ContentState.Mode"), "recording", ["startDate": Date.now])
        start = try view(types.find("CompactLeadingView"), ["mode": recording, "isMenuBar": true, "__tipReady": state(false)])
    }

    func take(_ order: Order) {}
}

/// A widget's, so the menu bar draws it at four fifths of its size, in 12.5 points at least, 3 in from its end.
@MainActor private final class ShortcutPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?
    private let types: [String: Any.Type]
    /// A new shortcut's.
    private static let color = Color(.sRGB, red: 0.359223, green: 0.754126, blue: 0.918736)

    init() throws {
        types = try Pills.app("ShortcutLiveActivityWidgetExtension", in: "/System/Applications/Shortcuts.app/Contents/PlugIns", kind: "appex")
    }

    func take(_ order: Order) throws {
        let icon = order.picture.flatMap(NSImage.init(contentsOfFile:)), run = ordinary(try types.find("ShortcutLiveActivityState"), ["progressValue": Float(0.4)])
        func seen(_ view: AnyView, _ edge: Edge.Set, _ alignment: Alignment) -> AnyView {
            AnyView(view.widgetIdiom().scaleEffect(0.8).frame(width: 11.2, height: 11.2).frame(width: 12.5, alignment: alignment).padding(edge, 3))
        }
        // The whole tile, so with no color round it.
        start = seen(
            try view(types.find("ShortcutLiveActivityIconView"), ["icon": icon as Any, "iconWidthAndHeight": 14.0]), .leading, .leading)
        end = seen(
            try view(types.find("ShortcutLiveActivityProgressView"), ["state": run as Any, "progressWidthAndHeight": 14.0, "color": Self.color]), .trailing, .trailing)
    }
}

@MainActor private final class AirDropPill: Pill {
    let start: AnyView, end: AnyView?

    init() throws {
        let types = try Pills.app("AirDropUI"), kind = try types.find("AirDropTransferSession"), progress = Progress(totalUnitCount: 100)
        guard let states = try field("_transferState", of: kind).type as? any Publishes.Type else { throw Missing(name: "_transferState") }
        let transfer = try object(kind, ["_progress": progress, "_transferState": pick(states.value, "transferring"), "systemApertureIsEnabled": true, "_transferAccepted": true, "_numTotalItems": 1])
        let all = try object(types.find("AirDropTransferSessionsController"), ["_combinedProgress": Optional(progress) as Any, "_inProgressSessionsCount": 1])
        let given: [String: Any] = [
            "_airDropTransferSession": try followed(transfer), "_sessionsController": try followed(all), "shouldShowContactImage": false, "_expanded": State(initialValue: false),
            "__micaState": state(String?.none), "__progress": state(progress), "__thumbnailImage": state(NSImage?.none), "__isTouchingDownButton": state(false), "dimension": CGFloat(16),
        ]
        // Its own sizes and margins: these two fill what they're given.
        start = AnyView(try view(types.find("AirDropSystemApertureIcon"), given).frame(width: 18, height: 18).padding(.horizontal, 2))
        end = AnyView(try view(types.find("AirDropSystemApertureProgress"), given).frame(width: 16, height: 16).padding(.horizontal, 2))
    }

    func take(_ order: Order) {}
}

// MARK: - Music Recognition's and Now Playing's

/// A made-up sound, told reading by reading to what draws it.
@MainActor private final class Sound {
    private typealias Bars = WaveformState.SamplingMode.ValueProvider.SixBar
    /// 4,096 samples of the 48,000 a second.
    private static let every = 4096.0 / 48000
    private var levels = Data(), order = Order()

    init(_ ahead: Double, _ hear: @escaping ((CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)) -> Void) {
        Timer.scheduledTimer(withTimeInterval: Self.every, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let bars = self?.bars(ahead) else { return }
                hear((bars[0], bars[1], bars[2], bars[3], bars[4], bars[5]))
            }
        }
    }

    private func bars(_ ahead: Double) -> [CGFloat] {
        let count = levels.count / 6
        guard order.stopped == nil, count > 0 else { return Array(repeating: 0, count: 6) }
        let first = Int(order.gone(ahead) / Self.every) % count * 6
        return levels[first..<first + 6].map { CGFloat($0) / 255 }
    }

    func take(_ order: Order) {
        self.order = order
        if let levels = order.levels.flatMap({ try? Data(contentsOf: URL(fileURLWithPath: $0)) }) { self.levels = levels }
    }
}

@MainActor private final class ShazamPill: Pill {
    let start: AnyView, end: AnyView?
    private let sound: Sound

    init(_ ahead: Double) throws {
        let types = try Pills.app("MusicRecognitionMac"), sign = try types.find("ListeningAccessoryView"), source = ListeningWaveformDataSource(displayStyle: .sixBars)
        // What listens for its bars has the six of them.
        let kept = UnsafeMutableRawPointer.allocate(byteCount: size(of: ListeningWaveformDataSource.self), alignment: 16)
        kept.initializeMemory(as: ListeningWaveformDataSource.self, to: source)
        let bars = (kept + (try field("processing", of: ListeningWaveformDataSource.self).at)).load(as: WaveformState.SamplingMode.ValueProvider.SixBar.self)
        sound = Sound(ahead) { bars.update(to: $0) }

        let sizes = ordinary(try types.find("LiveActivityMetrics"), ["resizeAnimation": Spring(), "layoutMargins": EdgeInsets(), "maximumSize": CGSize(width: 400, height: 200)])
        let given: [String: Any] = [
            "role": try pick(field("role", of: sign).type, "compactLeading"), "state": try pick(field("state", of: sign).type, "matching"), "waveformDataSource": source,
            "_liveActivityPresentation": surroundings(try pick(types.find("LiveActivityPresentation"), "menuBar")), "_liveActivityMetrics": surroundings(sizes as Any),
        ]
        (start, end) = (try view(sign, given), try view(types.find("WaveformAccessoryView"), given))
    }

    func take(_ order: Order) { sound.take(order) }
}

@MainActor private final class MusicPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?
    private let types = GlancePills.types(in: "/NowPlayingUI"), bars = WaveformState.SamplingMode.ValueProvider.SixBar(value: (0, 0, 0, 0, 0, 0)), sound: Sound
    private var wave: WaveformViewModel?, picture: String?, songs = 0

    init(_ ahead: Double) throws { sound = Sound(ahead) { [bars] in bars.update(to: $0) } }

    func take(_ order: Order) throws {
        sound.take(order)
        // Playing something of one's own is no more than what that is.
        let playing = unsafeBitCast(WaveformState.SamplingMode.custom(.init(sixBarProvider: bars)), to: WaveformState.self)
        let now = order.stopped == nil ? playing : WaveformState.paused
        if let wave, order.picture == picture { return wave.updateState(to: now) }
        (picture, songs) = (order.picture, songs + 1)
        let cover = "glance-cover-\(songs)"
        order.picture.flatMap(NSImage.init(contentsOfFile:))?.setName(cover)
        let seed = Self.seed(cover), wave = WaveformViewModel(model: .init(pid: nil, artworkSeed: seed), state: now, useArtwork: true)
        self.wave = wave
        let controller = try object(types.find("NowPlayingActivitySurfaceController")), context = NowPlayingActivityContext.default
        let art = try object(
            types.find("NowPlayingLeadingActivitySurface.ViewModel"), ["artworkViewModel": ArtworkViewModel(model: .init(seed: seed), placeholder: nil), "controller": controller])
        let moves = try object(
            types.find("NowPlayingTrailingActivitySurface.ViewModel.WaveformAnimationState"), ["isPlaying": true, "artworkSeed": Optional(seed) as Any, "_shouldAnimate": true])
        let bars = try object(
            types.find("NowPlayingTrailingActivitySurface.ViewModel"),
            [
                "waveformViewModel": wave, "controller": controller, "waveformAudioTapCoordinator": WaveformAudioTapCoordinator.shared,
                "screenState": object(types.find("ScreenState"), ["_isScreenAwake": true]), "_waveformState": moves,
            ])
        start = try view(types.find("NowPlayingLeadingActivitySurface"), ["__viewModel": state(of: art), "context": context])
        end = try view(types.find("NowPlayingTrailingActivitySurface"), ["__viewModel": state(of: bars), "context": context])
    }

    /// A picture by its name: the letters, then which of its two cases it is.
    private static func seed(_ name: String) -> MediaArtworkSeed {
        let room = UnsafeMutableRawPointer.allocate(byteCount: 24, alignment: 16)
        room.initializeMemory(as: String.self, to: name)
        (room + 16).storeBytes(of: 1, as: UInt8.self)
        return room.assumingMemoryBound(to: MediaArtworkSeed.self).pointee
    }
}
