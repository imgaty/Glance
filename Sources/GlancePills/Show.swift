//
//  Show.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import SwiftUI

// GlancePills <kind> <folder>: runs one of macOS's own menu bar pills and the card that opens from it, by Apple's own code,
// live, for the welcome tour. No program but Apple's own may have macOS show theirs, and what an ordinary app's Live
// Activity shows macOS keeps as a picture, so Glance has a menu bar item of its own show what goes on here, as it goes on:
// it's told the number of the layer it's drawn in (the user, 2026-12-25: "call what apple does so this ... is survivable
// regardless of future updates to the design or animations"). What it shows comes from Glance as a line of JSON at a time
// (see `Order`); with the last of them it's over. There are two of it, as Apple's code for the Mac and its code from the
// iPad can't be in one program: what's in `Mac`, and what's in `Catalyst`.

/// Which moment to show, and what of, as Glance asks for it (`ApplePills`).
struct Order: Decodable {
    var title = "", artist: String?, album: String?, length = 0.0
    /// When its clock began and since when it's stopped, in seconds of `Date`'s own.
    var start = Date.now.timeIntervalSinceReferenceDate
    var stopped: Double?
    /// Files: a song's cover or a photo that's sent, and how far up each of six bars of sound is, reading after reading.
    var picture: String?, levels: String?
    /// It's to be seen, and its card there to be opened, not only be ready.
    var shows: Bool?

    /// How long it's gone on for.
    var gone: Double { max((stopped ?? Date.now.timeIntervalSinceReferenceDate) - start, 0) }
}

/// What shows what Glance asks for.
@MainActor protocol Show: AnyObject {
    func take(_ order: Order) throws
    /// Glance has nothing more to ask. How many seconds it still goes on for.
    func end() -> UInt32
}

/// One of macOS's own: what's at both ends of its pill, and the card that opens from it, by the code Apple draws them with.
@MainActor protocol Pill: AnyObject {
    var start: AnyView { get }
    var end: AnyView? { get }
    var card: AnyView? { get }
    /// All three may be others after it.
    func take(_ order: Order) throws
}

enum Pills {
    /// The room macOS gives a pill and its card, which only the menu bar's own program knows (`MenuBarAgentSettings` on
    /// macOS 27.4): how high a pill is, what's round and between its ends, and how wide either is at most and both are at
    /// least.
    static let height = 24.0, margin = 3.0, widest = 112.0, least = 40.0
    static let card = (width: 260.0...408, height: 60.0, corner: 24.0, margin: 5.0)
    /// How black macOS has a pill, by the same program's code: what's under the menu bar shows through.
    static let black = 0.7

    /// The types of one of Apple's apps, whose own words and drawings its views then find.
    static func app(_ name: String, in folder: String = "/System/Library/CoreServices", kind: String = "app") throws -> [String: Any.Type] {
        let app = "\(folder)/\(name).\(kind)"
        Home.be(app)
        return types(in: try Library.load("\(app)/Contents/MacOS/\(name)"))
    }

    /// All of it, on macOS's black.
    @MainActor static func whole(_ pill: any Pill) -> some View {
        Ends {
            placed(pill.start)
            pill.end.map(placed)
        }
        .padding(.horizontal, margin)
        .background(.black.opacity(black), in: .capsule)
    }

    /// Either end as it is in a pill: macOS has words stand where the menu bar's own do, with all that's beside them, and
    /// anything else in the middle.
    private static func placed(_ end: AnyView) -> AnyView {
        func placed(by layout: some Layout) -> AnyView { AnyView(AnyLayout(layout) { end }) }
        return layout.map { placed(by: $0) } ?? AnyView(end.frame(height: height))
    }

    /// macOS's own, for words that stand 16.5 from the top.
    private static let layout: (any Layout)? = {
        let least = CGSize(width: 0, height: height), most = CGSize(width: CGFloat.infinity, height: height)
        return MainActor.assumeIsolated {
            guard let sizes = try? filled(Provider.registry.find("HostedSizingContext"), ["minimumSize": least, "maximumSize": most]) else { return nil }
            return try? filled(Provider.registry.find("HostedFrameLayout"), ["context": sizes, "firstTextBaselineFromTop": Optional(CGFloat(16.5)) as Any]) as? any Layout
        }
    }()
}

/// Side by side in the middle, an end with nothing in it taking no room, nor any beside it. With nothing in either there's
/// no pill.
private struct Ends: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = sizes(subviews)
        return CGSize(width: sizes.width > 0 ? max(sizes.width, Pills.least) : 0, height: Pills.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(subviews)
        var x = bounds.midX - sizes.width / 2
        for (view, size) in zip(subviews, sizes.ends) {
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(size))
            if size.width > 0 { x += size.width + Pills.margin }
        }
    }

    private func sizes(_ subviews: Subviews) -> (ends: [CGSize], width: CGFloat) {
        let ends = subviews.map { $0.sizeThatFits(.unspecified) }, there = ends.map(\.width).filter { $0 > 0 }
        return (ends, there.reduce(0, +) + Pills.margin * Double(max(there.count - 1, 0)))
    }
}

/// A pill and its card, each going on in a layer of its own once it's to be seen. It says the layer's number and size, and
/// where the card's buttons are, and again when they change.
@MainActor final class Stage: Show {
    private let pill: any Pill
    private var layers: [String: Live] = [:], buttons: [CGRect] = []

    init(_ pill: any Pill) {
        self.pill = pill
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.find() } }
    }

    /// From left to right, each as x, y, width and height.
    private func find() {
        let now = (layers["card"]?.buttons ?? []).sorted { $0.minX < $1.minX }
        guard now != buttons else { return }
        buttons = now
        print("buttons \(now.map { [$0.minX, $0.minY, $0.width, $0.height].map(Double.init) })")
    }

    func take(_ order: Order) throws {
        try pill.take(order)
        show(Pills.whole(pill), as: "pill", order)
        if let card = pill.card { show(card.frame(minWidth: Pills.card.width.lowerBound, minHeight: Pills.card.height), as: "card", order) }
    }

    private func show(_ view: some View, as name: String, _ order: Order) {
        guard order.shows == true else {
            // Laid out once, it has all it takes.
            Live.ready(view)
            return
        }
        // Nothing but its margins is no pill.
        let layer = layers[name] ?? Live { if $1.width > Pills.least { print("\(name) \($0) \($1.width) \($1.height)") } }
        layers[name] = layer
        layer.show(view)
    }

    func end() -> UInt32 { 0 }
}

/// Has what `make` gives show what Glance asks for, as long as Glance is there.
func follow(_ make: @MainActor (_ kind: String, _ folder: URL) throws -> any Show) {
    let arguments = CommandLine.arguments
    guard arguments.count == 3 else { exit(64) }
    setvbuf(stdout, nil, _IONBF, 0)
    let folder = URL(fileURLWithPath: arguments[2], isDirectory: true)
    @Sendable func give(up error: any Error) -> Never {
        print("can't: \(error)")
        exit(1)
    }
    do {
        let show = try MainActor.assumeIsolated { try make(arguments[1], folder) }
        Thread.detachNewThread {
            while let line = readLine() {
                guard let order = try? JSONDecoder().decode(Order.self, from: Data(line.utf8)) else { continue }
                DispatchQueue.main.async { do { try MainActor.assumeIsolated { try show.take(order) } } catch { give(up: error) } }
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
