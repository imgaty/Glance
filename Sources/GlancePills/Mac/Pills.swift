//
//  Pills.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import ActivityKit
import AppKit
import MediaCoreUI
import MobileTimerSupport
import ShazamKitUI
import SwiftUI
import SwiftUIHands
import WidgetKit

@MainActor extension Pills {
    /// Shows everything `ahead` seconds before it's due.
    static func make(_ kind: String, ahead: Double) throws -> any Pill {
        switch kind {
        case "timer": try TimerPill(ahead)
        case "stopwatch": try StopwatchPill(ahead)
        case "screenRecording": try RecordingPill()
        case "shortcut": try ShortcutPill()
        case "airDrop": try AirDropPill()
        case "recognition": try ShazamPill(ahead)
        default: throw Missing(name: kind)
        }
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

/// Shortcuts' own, which draws what's on a shortcut's icon.
@objc private protocol SymbolDrawer {
    @objc(glyphImageWithIcon:size:) func symbol(of icon: AnyObject, size: CGSize) -> NSImage?
}

/// A widget's, so it's as the widget has macOS lay it out.
@MainActor private final class ShortcutPill: Pill {
    let start: AnyView, end: AnyView?

    init() throws {
        let types = try Pills.app("ShortcutLiveActivityWidgetExtension", in: "/System/Applications/Shortcuts.app/Contents/PlugIns", kind: "appex")
        func icon<Size: Hashable>(_ size: Size, _ file: URL) -> Any { [size: file] }
        guard let small = try pick(types.find("IconSize"), "small") as? any Hashable else { throw Missing(name: "IconSize") }
        let blue = try filled(types.find("IconBackgroundColor"), ["red": CGFloat(0x55) / 255, "green": CGFloat(0xDA) / 255, "blue": CGFloat(0xE1) / 255])
        let shortcut = try filled(types.find("ShortcutLiveActivityAttributes"), ["iconDataPaths": icon(small, Self.icon()), "iconBackgroundColor": optional(blue)])
        let run = try filled(types.find("ShortcutLiveActivityState"), ["progressValue": Float(0.4)])
        let sides = Mirror(reflecting: try island(of: types.find("ShortcutLiveActivityWidget"), shortcut, run))
        guard let start = sides.descendant("compactLeading") as? AnyView, let end = sides.descendant("compactTrailing") as? AnyView else { throw Missing(name: "compactLeading") }
        // The 3 points the menu bar leaves outside a widget's.
        (self.start, self.end) = (AnyView(start.widgetIdiom().padding(.leading, 3)), AnyView(end.widgetIdiom().padding(.trailing, 3)))
    }

    func take(_ order: Order) {}

    /// What Shortcuts has its widget show for a new shortcut: the symbol alone, in the view it draws icons with.
    private static func icon() throws -> URL {
        let library = "WorkflowUIServices", file = Library.folder.appending(path: "shortcut.png")
        guard dlopen("/System/Library/PrivateFrameworks/\(library).framework/\(library)", RTLD_NOW) != nil, let drawer = NSClassFromString("WFWorkflowIconDrawer") as? NSObject.Type,
            drawer.responds(to: #selector(SymbolDrawer.symbol(of:size:))),
            let symbol = unsafeBitCast(drawer as AnyObject, to: SymbolDrawer.self).symbol(of: try object(named: "WFWorkflowIcon"), size: CGSize(width: 64, height: 64)),
            let picture = symbol.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let image = (NSClassFromString("WFImage") as? NSObject.Type)?.perform(NSSelectorFromString("imageWithCGImage:"), with: picture)?.takeUnretainedValue()
        else { throw Missing(name: library) }
        let icon = try object(named: "WFImageIcon"), types = types(in: "/\(library)"), shown = try types.find("IconView")
        icon.setValue(image, forKey: "image")
        let size = try pick(types.find("IconSize"), "square", ["length": CGFloat(24), "cornerRadiusRatio": pick(types.find("IconCornerRadiusRatio"), "default")])
        let renderer = ImageRenderer(content: try view(shown, ["icon": icon, "size": size, "displayMode": pick(field("displayMode", of: shown).type, "default"), "animated": true]))
        renderer.scale = 2
        guard let drawn = renderer.cgImage, let png = NSBitmapImageRep(cgImage: drawn).representation(using: .png, properties: [:]) else { throw Missing(name: "IconView") }
        try png.write(to: file)
        return file
    }
}

/// WidgetKit's own for what a widget has macOS lay out isn't public. Any other does, as only what's in it is looked at.
private protocol Layout {}

/// What a widget has macOS draw in the menu bar, for a Live Activity of its own.
@MainActor private func island(of widget: Any.Type, _ attributes: Any, _ state: Any) throws -> DynamicIsland {
    guard let widget = widget as? any Widget.Type, let attributes = attributes as? any ActivityAttributes, let island = try island(attributes, state, body(widget)) else {
        throw Missing(name: "\(widget)")
    }
    return island
}

@MainActor private func body<W: Widget>(_: W.Type) -> Any { W().body }

@MainActor private func island<A: ActivityAttributes>(_ attributes: A, _ state: Any, _ widget: Any) throws -> DynamicIsland? {
    guard let widget = widget as? ActivityConfiguration<A>,
        let context = try filled(ActivityViewContext<A>.self, ["attributes": attributes, "state": state]) as? ActivityViewContext<A>
    else { return nil }
    let at = try field("_jindoBuilder", of: ActivityConfiguration<A>.self).at
    let lay = withUnsafePointer(to: widget) { (UnsafeRawPointer($0) + at).assumingMemoryBound(to: ((ActivityViewContext<A>) -> any Layout).self).pointee }
    return lay(context) as Any as? DynamicIsland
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

// MARK: - Music Recognition's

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

        let sizes = try filled(types.find("LiveActivityMetrics"), ["resizeAnimation": Spring(), "layoutMargins": EdgeInsets(), "maximumSize": CGSize(width: 400, height: 200)])
        let given: [String: Any] = [
            "role": try pick(field("role", of: sign).type, "compactLeading"), "state": try pick(field("state", of: sign).type, "matching"), "waveformDataSource": source,
            "_liveActivityPresentation": surroundings(try pick(types.find("LiveActivityPresentation"), "menuBar")), "_liveActivityMetrics": surroundings(sizes),
        ]
        (start, end) = (try view(sign, given), try view(types.find("WaveformAccessoryView"), given))
    }

    func take(_ order: Order) { sound.take(order) }
}
