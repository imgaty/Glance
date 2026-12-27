//
//  Show.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import SwiftUI

// GlancePills <kind> <folder> [<rooms>]: runs one of macOS's own menu bar pills and the card that opens from it, by Apple's
// own code, live, for the welcome tour. No program but Apple's own may have macOS show theirs, and what an ordinary app's
// Live Activity shows macOS keeps as a picture, so Glance has a menu bar item of its own show what goes on here, as it goes
// on: it's told the number of the layer it's drawn in (the user, 2026-12-25: "call what apple does so this ... is survivable
// regardless of future updates to the design or animations"). As on a real one, an app draws what's in both, in the `rooms`
// it's told of, and the menu bar's code does all the rest: that's the kind "menuBar" (see `MenuBarPill`), which says how much
// room there is. What to show comes from Glance as a line of JSON at a time; with the last of them it's over. There are two of
// it, as Apple's code for the Mac and its code from the iPad can't be in one program: what's in `Mac`, and what's in
// `Catalyst`.

/// Which moment to show, and what of, as Glance asks for it (`ApplePill`).
struct Order: Decodable {
    var title = "", artist: String?, album: String?, length = 0.0
    /// When its clock began and since when it's stopped, in seconds of `Date`'s own.
    var start = Date.now.timeIntervalSinceReferenceDate
    var stopped: Double?
    /// When each of a stopwatch's laps ended, by its own time.
    var laps: [Double]?
    /// A call's microphone is off, and its camera on.
    var isMuted: Bool?, isVideo: Bool?
    /// Files: a song's cover or a photo that's sent, some of the song itself, and how far up each of six bars of sound is,
    /// reading after reading.
    var picture: String?, sound: String?, levels: String?
    /// It's seen. Until then it's drawn, and stands still.
    var shows: Bool?

    init() {}
    init(_ line: Data) throws { self = try JSONDecoder().decode(Self.self, from: line) }

    /// How long it's gone on for.
    var gone: Double { max((stopped ?? Date.now.timeIntervalSinceReferenceDate) - start, 0) }
}

/// What shows what Glance asks for.
@MainActor protocol Show: AnyObject {
    func take(_ line: Data) throws
    /// Glance has nothing more to ask. How many seconds it still goes on for.
    func end() -> UInt32
}

/// One of macOS's own: what's at both ends of its pill, and the card that opens from it, by the code Apple draws them with.
@MainActor protocol Pill: AnyObject {
    var start: AnyView { get }
    var end: AnyView? { get }
    var card: AnyView? { get }
    /// What one of the card's buttons opens. macOS shows it in a popover, which takes a window, so that's Glance's to do.
    var menu: AnyView? { get }
    /// All of them may be others after it.
    func take(_ order: Order) throws
}

extension Pill { var menu: AnyView? { nil } }

/// How much room the menu bar has for one part of what an app draws in it, as macOS's own code for it says (see
/// `MenuBarPill`): how large it is at least and at most, how round, how far in from its sides what's in it begins, how far
/// down words stand, and how it grows.
struct Room: Codable {
    struct Margins: Codable {
        var top, leading, bottom, trailing: CGFloat
        var insets: EdgeInsets { EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing) }
    }
    struct Growth: Codable { var response, dampingRatio: Double }
    var least: CGSize, most: CGSize, corner: CGFloat, margins: Margins, baseline: CGFloat?, growth: Growth?

    /// As macOS tells an app of it.
    var metrics: [String: Any] {
        [
            "cornerRadius": corner, "layoutMargins": margins.insets, "minimumSize": least, "maximumSize": most,
            "resizeAnimation": growth.map { Spring(response: $0.response, dampingRatio: $0.dampingRatio) } ?? Spring(),
        ]
    }

    /// The view as macOS has one in there: no larger and no smaller, in the middle but for words, and with corners that go by
    /// the room's.
    @MainActor func around(_ view: AnyView) throws -> AnyView {
        let sizes = try filled(Provider.registry.find("HostedSizingContext"), ["minimumSize": least, "maximumSize": most])
        let layout = try filled(Provider.registry.find("HostedFrameLayout"), ["context": sizes, "firstTextBaselineFromTop": baseline as Any])
        guard let layout = layout as? any Layout else { throw Missing(name: "HostedFrameLayout") }
        func placed(by layout: some Layout) -> AnyView { AnyView(AnyLayout(layout) { view }.containerShape(.rect(cornerRadius: corner))) }
        return placed(by: layout)
    }
}

enum Pills {
    /// By macOS's own names for them: "compactLeading" and "compactTrailing" are the ends of a pill, and "banner" is its card.
    nonisolated(unsafe) fileprivate(set) static var rooms: [String: Room] = [:]

    static func room(_ name: String) throws -> Room {
        guard let room = rooms[name] else { throw Missing(name: "room.\(name)") }
        return room
    }

    /// The types of one of Apple's apps, whose own words and drawings its views then find.
    static func app(_ name: String, in folder: String = "/System/Library/CoreServices", kind: String = "app") throws -> [String: Any.Type] {
        let app = "\(folder)/\(name).\(kind)"
        Home.be(app)
        return types(in: try Library.load("\(app)/Contents/MacOS/\(name)"))
    }
}

/// Both ends of a pill, its card and what opens from that, each in a layer of its own, where it goes on while it's seen. It
/// says each layer's number and size, where the card's buttons are, and what its glass is to be tinted with, and again when
/// they change.
@MainActor final class Stage: Show {
    private let pill: any Pill
    private var layers: [String: Live] = [:], buttons: [CGRect] = [], lastSeen: [CGRect] = [], tint = ""

    init(_ pill: any Pill) {
        self.pill = pill
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.find() } }
    }

    /// From left to right, each as x, y, width and height, and not while they move. Where one has taken another's place, such as
    /// Resume that of Pause, both are still there: they count as one.
    private func find() {
        let now = (layers["banner"]?.buttons ?? []).sorted { $0.minX < $1.minX }.reduce(into: [CGRect]()) { all, next in
            if !all.contains(where: { abs($0.midX - next.midX) < 4 && abs($0.midY - next.midY) < 4 }) { all.append(next) }
        }
        defer { lastSeen = now }
        guard now == lastSeen, now != buttons else { return }
        buttons = now
        print("buttons \(now.map { [$0.minX, $0.minY, $0.width, $0.height].map(Double.init) })")
    }

    /// The card, whose app may have asked macOS for a tint, as an app does.
    private func card() throws -> AnyView? {
        guard let card = pill.card else { return nil }
        let name = "BannerViewBackgroundTintPreferenceKey"
        guard let key = try Provider.registry.find(name) as? any PreferenceKey.Type else { throw Missing(name: name) }
        func heard<Key: PreferenceKey>(_: Key.Type) -> AnyView {
            AnyView(card.backgroundPreferenceValue(Key.self) { [weak self] asked in Color.clear.onChange(of: asked as? Color.Resolved, initial: true) { self?.say($1) } })
        }
        return heard(key)
    }

    private func say(_ tint: Color.Resolved?) {
        let said = tint.map { "tint \($0.red) \($0.green) \($0.blue) \($0.opacity)" } ?? ""
        guard said != self.tint else { return }
        self.tint = said
        print(said)
    }

    func take(_ line: Data) throws {
        let order = try Order(line)
        try pill.take(order)
        // A popover is as large as what's in it, so the menu bar has no room to say for that.
        for (name, view) in try [("menu", pill.menu), ("compactLeading", pill.start), ("compactTrailing", pill.end), ("banner", card())] {
            guard let view = try view.map({ try name == "menu" ? $0 : Pills.room(name).around($0) }) else { continue }
            let layer = layers[name] ?? Live { print("\(name) \($0) \($1.width) \($1.height)") }
            layers[name] = layer
            layer.show(view)
            order.shows == true ? layer.goOn() : layer.rest()
        }
    }

    func end() -> UInt32 { 0 }
}

/// For what isn't as it's taken to be in this macOS: it says what, and nothing of it is shown.
func give(up error: any Error) -> Never {
    print("can't: \(error)")
    exit(1)
}

/// Has what `make` gives show what Glance asks for, as long as Glance is there.
func follow(_ make: @MainActor (_ kind: String, _ folder: URL) throws -> any Show) {
    let arguments = CommandLine.arguments
    guard arguments.count > 2 else { exit(64) }
    setvbuf(stdout, nil, _IONBF, 0)
    let folder = URL(fileURLWithPath: arguments[2], isDirectory: true)
    do {
        if arguments.count > 3 { Pills.rooms = try JSONDecoder().decode([String: Room].self, from: Data(arguments[3].utf8)) }
        let show = try MainActor.assumeIsolated { try make(arguments[1], folder) }
        Thread.detachNewThread {
            while let line = readLine() {
                DispatchQueue.main.async { do { try MainActor.assumeIsolated { try show.take(Data(line.utf8)) } } catch { give(up: error) } }
            }
            // Glance has shut it, or is gone.
            sleep(DispatchQueue.main.sync { MainActor.assumeIsolated { show.end() } })
            try? FileManager.default.removeItem(at: folder)
            exit(0)
        }
    } catch {
        give(up: error)
    }
}
