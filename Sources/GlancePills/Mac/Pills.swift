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
    static func make(_ kind: String) throws -> any Pill {
        switch kind {
        case "timer": try TimerPill()
        case "stopwatch": try StopwatchPill()
        case "screenRecording": try RecordingPill()
        case "shortcut": try ShortcutPill()
        case "airDrop": try AirDropPill()
        case "recognition": try ShazamPill()
        default: throw Missing(name: kind)
        }
    }

    /// Clock's, and the library that says what its Live Activities are of.
    fileprivate static func clock() throws -> (app: [String: Any.Type], about: [String: Any.Type]) {
        let app = try app("ClockAngel"), library = "MobileTimerSupport"
        guard dlopen("/System/Library/PrivateFrameworks/\(library).framework/\(library)", RTLD_NOW) != nil else { throw Missing(name: library) }
        return (app, types(in: "/\(library)"))
    }
}

// MARK: - Clock's

@MainActor private final class TimerPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?, card: AnyView?
    private let types: [String: Any.Type], about: [String: Any.Type]

    init() throws { (types, about) = try Pills.clock() }

    func take(_ order: Order) throws {
        let model = try types.find("TimerModel"), all = try types.find("TimerObservableModel"), isRunning = order.stopped == nil
        let id = UUID(), left = max(order.length - order.gone, 0), due = Date.now.addingTimeInterval(left)
        // Two is stopped, three running. Stopped, Clock goes by how much its own says is left.
        let state = isRunning ? 3 : 2
        guard let blank = (NSClassFromString("MTMutableTimer") as? NSObject.Type)?.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject,
            blank.responds(to: #selector(OwnTimer.made(in:left:)))
        else { throw Missing(name: "MTMutableTimer") }
        let own = unsafeBitCast(blank, to: OwnTimer.self).made(in: state, left: left)
        own.setValue(id, forKey: "timerID")
        // What Clock calls one that nobody has named.
        let name = own.value(forKey: "displayTitle") as? String ?? ""
        let timer = try object(
            model,
            [
                "_timerState": number(field("_timerState", of: model).type, state), "_duration": order.length, "_label": Optional(name) as Any,
                "_fireDate": Optional(due) as Any, "mtTimer": own,
            ])
        let timers = try list([timer], as: field("_timers", of: all).type)
        // With nothing behind it that would reach the user's own timers.
        let clock = try object(all, ["_timers": timers, "_activeTimers": timers, "viewModel": object(about.find("TimerViewModel"))])
        let now = try object(
            about.find("TimerContext"),
            ["timerId": id.uuidString, "id": id.uuidString, "duration": order.length, "remainingTime": left, "fireDate": Optional(due) as Any, "title": name])
        let activity = try activity(of: filled(about.find("TimerActivityAttributes"), ["estimatedEndDate": due, "context": now]), now)
        let provider = try Provider(of: filled(types.find("TimerElementProvider"), [:]))
        (start, end) = try provider.pill(activity) { $0.around(timer).around(clock) }
        card = try provider.card(activity) { $0.around(clock) }
    }
}

/// One of Clock's own timers.
@objc private protocol OwnTimer {
    @objc(initWithState:duration:) func made(in state: Int, left: Double) -> NSObject
}

/// Clock's own watch tells it the time as it goes by. Here this does.
@MainActor private final class StopwatchPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?, card: AnyView?
    private let types: [String: Any.Type], about: [String: Any.Type]
    private var order = Order(), watch: AnyObject?

    init() throws {
        (types, about) = try Pills.clock()
        Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tell() } }
    }

    /// Everything on it that goes by, all of it and since the last lap. Not the first of its fields, which holds who follows
    /// them all.
    private var time: [String: Any] {
        func words(_ time: Double) -> String { Duration.seconds(time.rounded(.down)).formatted(.time(pattern: .minuteSecond)) }
        let all = order.gone, lap = all - (order.laps?.last ?? 0)
        return ["_totalTimeWithoutMs": words(all), "_currentTime": words(lap), "_currentTimeWithoutMs": words(lap), "_totalTimeInterval": all, "_currentTimeInterval": lap]
    }

    func take(_ order: Order) throws {
        self.order = order
        let model = try types.find("ObservableStopwatchModel"), state = try field("_state", of: model).type as? any Publishes.Type
        let watch = try object(
            model,
            [
                // One is stopped, two running.
                "_state": number(state?.value ?? Int.self, order.stopped == nil ? 2 : 1), "_startingDate": Date.now.addingTimeInterval(-order.gone),
                "_lap": (order.laps?.count ?? 0) + 1,
                "autoFormatter": StopwatchAutoFormatter(), "msThreshold": 3600.0,
            ].merging(time) { $1 })
        self.watch = watch
        let now = try filled(about.find("StopwatchContext"), ["id": "tour"])
        let activity = try activity(of: object(about.find("StopwatchActivityAttributes"), ["estimatedEndDate": Date.distantFuture, "context": now]), now)
        let provider = try Provider(of: filled(types.find("StopwatchElementProvider"), [:])), runs = try object(types.find("StopwatchCoordinator"))
        (start, end) = try provider.pill(activity) { $0.around(watch).around(runs) }
        // Clock's own would show the user's.
        card = try provider.card(activity, only: "StopwatchBannerView") { $0.around(watch).around(runs) }
    }

    private func tell() {
        guard let watch, order.shows == true, order.stopped == nil else { return }
        let place = Unmanaged.passUnretained(watch).toOpaque(), time = time
        for field in fields(type(of: watch)) {
            if let value = time[field.name], let publishes = field.type as? any Publishes.Type { put(published(value, as: publishes.value), at: place + field.at) }
        }
        changed(watch)
    }
}

// MARK: - Screenshot's, AirDrop's and Shortcuts'

@MainActor private final class RecordingPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?, card: AnyView?
    private let types: [String: Any.Type], provider: Provider

    init() throws {
        types = try Pills.app("screencaptureui")
        provider = try Provider(of: filled(types.find("ScreenRecordingLiveActivityScene"), [:]))
    }

    func take(_ order: Order) throws {
        let recording = try pick(types.find("ScreenRecordingActivityAttributes.ContentState.Mode"), "recording", ["startDate": Date.now.addingTimeInterval(-order.gone)])
        let now = try filled(types.find("ScreenRecordingActivityAttributes.ContentState"), ["mode": recording])
        let activity = try activity(of: filled(types.find("ScreenRecordingActivityAttributes"), [:]), now)
        (start, end) = try provider.pill(activity)
        card = try provider.card(activity)
    }
}

/// AirDrop's own begins with all the transfers there are. Here it's told of one that's made up, and nothing real is looked
/// for.
@MainActor private final class AirDropPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?, card: AnyView?
    private let types: [String: Any.Type], transfer: AnyObject, progress = Progress(totalUnitCount: 1000), provider: Provider
    private var order = Order()

    init() throws {
        types = try Pills.app("AirDropUI")
        // With the Mac locked there's neither a picture nor a button.
        let kind = try types.find("AirDropTransferSession"), lock = try pick(published("_lockState", of: kind), "unlocked")
        transfer = try object(
            kind,
            [
                "transferIdentifier": "tour", "_progress": progress, "_lockState": lock, "systemApertureIsEnabled": true, "_transferAccepted": true, "_numTotalItems": 1,
                "_transferState": pick(published("_transferState", of: kind), "created"), "_jindoLayoutMaxWidth": Pills.room("banner").most.width,
            ])
        let all = try object(
            types.find("AirDropTransferSessionsController"),
            [
                "_airDropSessionsByID": ["tour": transfer], "_bannerAirDropSession": Optional(transfer) as Any, "_combinedProgress": Optional(progress) as Any,
                "_inProgressSessionsCount": 1,
            ])
        // Made anew, it's that one.
        let make: @convention(block) (AnyObject) -> Unmanaged<AnyObject> = { _ in .passRetained(all) }
        guard let method = class_getInstanceMethod(type(of: all), #selector(NSObject.init)) else { throw Missing(name: "\(type(of: all)).init") }
        method_setImplementation(method, imp_implementationWithBlock(make))
        provider = try Provider(of: filled(types.find("AppDelegate"), ["_sessionsController": owned(all)]))
        Timer.scheduledTimer(withTimeInterval: 1 / 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.order.shows == true { self?.goOn() } }
        }
    }

    /// Something large, that's never all there.
    private func goOn() { progress.completedUnitCount = Int64(1000 * min(1 - exp(-(order.gone + 4) / 20), 0.98)) }

    func take(_ order: Order) throws {
        self.order = order
        goOn()
        // Who sends it, in AirDrop's own words, and what.
        let from = String(format: NSLocalizedString("AirDropUISubtitleFormat", comment: ""), order.title), photo = order.picture.flatMap(NSImage.init(contentsOfFile:))
        let sharing = GlancePills.types(in: "/Sharing"), kind: Any.Type = type(of: transfer), place = Unmanaged.passUnretained(transfer).toOpaque()
        let cancel = try filled(sharing.find("SFAirDrop.DeclineAction"), ["id": "tour", "buttonConfiguration": pick(sharing.find("SFAirDrop.ButtonConfiguration"), "symbol", ["systemName": "xmark"])])
        let going = try pick(published("_transferState", of: kind), "transferring", ["progress": progress, "transferDescription": from, "cancelAction": cancel])
        for (name, value) in [
            "_transferState": going, "_localizedTransferDescription": Optional(from) as Any, "_previewImage": photo as Any, "_shouldDisplayPreviewImage": photo != nil,
        ] {
            put(try GlancePills.published(value, as: published(name, of: kind)), at: place + (try field(name, of: kind).at))
        }
        changed(transfer)
        let now = try filled(types.find("AirDropActivityAttributes.ContentState"), ["totalUnitCount": 1000, "completedUnitCount": Int(progress.completedUnitCount)])
        let activity = try activity(of: filled(types.find("AirDropActivityAttributes"), ["transferIdentifier": "tour"]), now)
        (start, end) = try provider.pill(activity)
        card = try provider.card(activity)
    }
}

/// What's told by a field that tells who follows it.
private func published(_ name: String, of kind: Any.Type) throws -> Any.Type {
    guard let type = try field(name, of: kind).type as? any Publishes.Type else { throw Missing(name: name) }
    return type.value
}

/// Shortcuts' own, which draws what's on a shortcut's icon.
@objc private protocol SymbolDrawer {
    @objc(glyphImageWithIcon:size:) func symbol(of icon: AnyObject, size: CGSize) -> NSImage?
}

/// A widget's, so it's as the widget has macOS lay it out.
@MainActor private final class ShortcutPill: Pill {
    private(set) var start = AnyView(EmptyView()), end: AnyView?, card: AnyView?
    private let types: [String: Any.Type], icons: Any

    init() throws {
        types = try Pills.app("ShortcutLiveActivityWidgetExtension", in: "/System/Applications/Shortcuts.app/Contents/PlugIns", kind: "appex")
        let size = try types.find("IconSize"), file = try Self.icon()
        func icons<Size: Hashable>(_: Size.Type) throws -> Any { try Dictionary(uniqueKeysWithValues: all(size).map { ($0 as! Size, file) }) }
        guard let sizes = size as? any Hashable.Type else { throw Missing(name: "IconSize") }
        self.icons = try icons(sizes)
    }

    func take(_ order: Order) throws {
        let blue = try filled(types.find("IconBackgroundColor"), ["red": CGFloat(0x55) / 255, "green": CGFloat(0xDA) / 255, "blue": CGFloat(0xE1) / 255])
        let shortcut = try filled(types.find("ShortcutLiveActivityAttributes"), ["title": order.title, "iconDataPaths": icons, "iconBackgroundColor": optional(blue)])
        let run = try filled(types.find("ShortcutLiveActivityState"), ["progressValue": Float(0.4)])
        guard let shown = try shown(by: types.find("ShortcutLiveActivityWidget"), shortcut, run) else { throw Missing(name: "ShortcutLiveActivityWidget") }
        // The room's margins, and as wide as it would be within what there is: WidgetKit does both for a widget's, where an
        // app sees to it for its own.
        start = try AnyView(shown.start.widgetIdiom().padding(Pills.room("compactLeading").margins.insets))
        end = try AnyView(shown.end.widgetIdiom().padding(Pills.room("compactTrailing").margins.insets))
        let room = try Pills.room("banner")
        card = AnyView(shown.card.widgetIdiom().frame(minWidth: room.least.width, maxWidth: room.most.width).fixedSize(horizontal: true, vertical: false))
    }

    /// What Shortcuts has its widget show for a new shortcut: the symbol alone, in the view it draws icons with.
    private static func icon() throws -> URL {
        let library = "WorkflowUIServices", file = Library.folder.appending(path: "shortcut.png")
        guard dlopen("/System/Library/PrivateFrameworks/\(library).framework/\(library)", RTLD_NOW) != nil, let drawer = NSClassFromString("WFWorkflowIconDrawer") as? NSObject.Type,
            drawer.responds(to: #selector(SymbolDrawer.symbol(of:size:))),
            let symbol = unsafeBitCast(drawer as AnyObject, to: SymbolDrawer.self).symbol(of: try object(named: "WFWorkflowIcon"), size: CGSize(width: 64, height: 64)),
            let picture = symbol.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let image = (NSClassFromString("WFImage") as? NSObject.Type)?.perform(NSSelectorFromString("imageWithCGImage:"), with: picture)?.takeUnretainedValue()
        else { throw Missing(name: library) }
        let icon = try object(named: "WFImageIcon"), types = GlancePills.types(in: "/\(library)"), shown = try types.find("IconView")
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

/// A widget's functions for its pill and its card, each as it's kept. Read bare, either is taken for one of any type.
private struct LaysPill<A: ActivityAttributes> { let out: (ActivityViewContext<A>) -> any Layout }
private struct LaysCard<A: ActivityAttributes> { let out: (ActivityViewContext<A>) -> AnyView }

/// What a widget has macOS draw in the menu bar, for a Live Activity of its own.
@MainActor private func shown(by widget: Any.Type, _ attributes: Any, _ state: Any) throws -> (start: AnyView, end: AnyView, card: AnyView)? {
    guard let widget = widget as? any Widget.Type, let attributes = attributes as? any ActivityAttributes else { return nil }
    return try shown(attributes, state, body(widget))
}

@MainActor private func body<W: Widget>(_: W.Type) -> Any { W().body }

@MainActor private func shown<A: ActivityAttributes>(_ attributes: A, _ state: Any, _ widget: Any) throws -> (start: AnyView, end: AnyView, card: AnyView)? {
    typealias Context = ActivityViewContext<A>
    guard let widget = widget as? ActivityConfiguration<A>, let context = try filled(Context.self, ["attributes": attributes, "state": state]) as? Context else { return nil }
    let pill = try field("_jindoBuilder", of: ActivityConfiguration<A>.self).at, card = try field("_listItemBuilder", of: ActivityConfiguration<A>.self).at
    return withUnsafeBytes(of: widget) {
        let island = Mirror(reflecting: ($0.baseAddress! + pill).assumingMemoryBound(to: LaysPill<A>.self).pointee.out(context))
        guard let start = island.descendant("compactLeading") as? AnyView, let end = island.descendant("compactTrailing") as? AnyView else { return nil }
        return (start, end, ($0.baseAddress! + card).assumingMemoryBound(to: LaysCard<A>.self).pointee.out(context))
    }
}

// MARK: - Music Recognition's

/// A made-up sound, told reading by reading to what draws it.
@MainActor private final class Sound {
    private typealias Bars = WaveformState.SamplingMode.ValueProvider.SixBar
    /// 4,096 samples of the 48,000 a second.
    private static let every = 4096.0 / 48000
    private var levels = Data(), order = Order()

    init(_ hear: @escaping ((CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)) -> Void) {
        Timer.scheduledTimer(withTimeInterval: Self.every, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard self?.order.shows == true, let bars = self?.bars() else { return }
                hear((bars[0], bars[1], bars[2], bars[3], bars[4], bars[5]))
            }
        }
    }

    private func bars() -> [CGFloat] {
        let count = levels.count / 6
        guard order.stopped == nil, count > 0 else { return Array(repeating: 0, count: 6) }
        let first = Int(order.gone / Self.every) % count * 6
        return levels[first..<first + 6].map { CGFloat($0) / 255 }
    }

    func take(_ order: Order) {
        self.order = order
        if let levels = order.levels.flatMap({ try? Data(contentsOf: URL(fileURLWithPath: $0)) }) { self.levels = levels }
    }
}

@MainActor private final class ShazamPill: Pill {
    let start: AnyView, end: AnyView?, card: AnyView?
    private let sound: Sound

    init() throws {
        let types = try Pills.app("MusicRecognitionMac"), source = ListeningWaveformDataSource(displayStyle: .sixBars)
        // What listens for its bars has the six of them.
        let kept = UnsafeMutableRawPointer.allocate(byteCount: size(of: ListeningWaveformDataSource.self), alignment: 16)
        kept.initializeMemory(as: ListeningWaveformDataSource.self, to: source)
        let bars = (kept + (try field("processing", of: ListeningWaveformDataSource.self).at)).load(as: WaveformState.SamplingMode.ValueProvider.SixBar.self)
        sound = Sound { bars.update(to: $0) }

        let model = try object(types.find("LiveActivitySceneModel"), ["waveformDataSource": source])
        let provider = try Provider(of: filled(types.find("LiveActivityScene"), ["__model": lazily(model)]))
        let now = try filled(types.find("MusicRecognitionActivityAttributes.ContentState"), [:])
        let activity = try activity(of: filled(types.find("MusicRecognitionActivityAttributes"), [:]), now)
        // Shazam's own say what it's really at, which is nothing.
        let ends = ["ListeningAccessoryView", "WaveformAccessoryView"]
        let hears = try Dictionary(uniqueKeysWithValues: ends.map { ($0, ["state": try pick(field("state", of: types.find($0)).type, "matching")]) })
        (start, end) = try provider.pill(activity, told: hears)
        // The only app with a color of its own behind its card, solid black, which stood out from the others (the user, 2026-12-26).
        card = try provider.card(activity, only: "MatchingView", isClear: true)
    }

    func take(_ order: Order) { sound.take(order) }
}
