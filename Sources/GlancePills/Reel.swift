//
//  Reel.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import ImageIO
import SwiftUI

// GlancePills <kind> <folder>: films both ends of one of macOS's own menu bar pills, drawn by Apple's own code, for the
// Live Activity GlanceLive shows in the welcome tour. An ordinary app's holds no views that move or that are drawn in
// layers, and no program but Apple's own may have macOS show theirs (the user, 2026-12-25: "if they change apple's
// owns, ours still looks like theirs"). What it shows comes from Glance as a line of JSON at a time (see `Order`); with
// the last of them it's over. It says "ready" once there's something to play, and "still" right after each order, once
// there's a picture of it. Told to wait, it has everything there and films nothing, and is "ready" then. There are two of it, as Apple's code for the Mac and its code from the iPad can't be in one program: what's
// in `Mac`, and what's in `Catalyst`.

/// Which moment to show, and what of, as Glance asks for it (`ApplePills`).
struct Order: Codable, Equatable {
    var title = "", artist: String?, album: String?, length = 0.0
    /// When its clock began and since when it's stopped, in seconds of `Date`'s own.
    var start = Date.now.timeIntervalSinceReferenceDate
    var stopped: Double?
    /// Files: a song's cover, and how far up each of six bars of sound is, reading after reading.
    var picture: String?, levels: String?
    /// Nothing of it shows yet.
    var waits: Bool?

    /// How long it's gone on for, `ahead` seconds from now.
    func gone(_ ahead: Double) -> Double { max((stopped ?? Date.now.timeIntervalSinceReferenceDate + ahead) - start, 0) }
}

/// What shows what Glance asks for.
@MainActor protocol Show: AnyObject {
    func take(_ order: Order) throws
    /// Glance has nothing more to ask. How many seconds it still goes on for.
    func end() -> UInt32
}

/// What's at both ends of one of macOS's own pills, drawn by the views Apple draws it with.
@MainActor protocol Pill: AnyObject {
    var start: AnyView { get }
    var end: AnyView? { get }
    /// `start` and `end` may be others after it.
    func take(_ order: Order) throws
}

enum Pills {
    /// The types of one of Apple's apps, whose own words and drawings its views then find.
    static func app(_ name: String, in folder: String = "/System/Library/CoreServices", kind: String = "app") throws -> [String: Any.Type] {
        let app = "\(folder)/\(name).\(kind)"
        Home.be(app)
        return types(in: try Library.load("\(app)/Contents/MacOS/\(name)"))
    }

    /// Either end as it is in a pill: macOS has words stand where the menu bar's own do, with all that's beside them, and
    /// anything else in the middle.
    static func placed(_ end: AnyView) -> AnyView {
        func placed(by layout: some Layout) -> AnyView { AnyView(AnyLayout(layout) { end }) }
        return layout.map { placed(by: $0) } ?? AnyView(end.frame(height: 24))
    }

    /// macOS's own, for a pill 24 points tall whose words stand 16.5 from the top.
    private static let layout: (any Layout)? = {
        let library = "ElementRegistryClient"
        guard dlopen("/System/Library/PrivateFrameworks/\(library).framework/\(library)", RTLD_NOW) != nil else { return nil }
        let types = types(in: "/\(library)"), least = CGSize(width: 0, height: 24), most = CGSize(width: CGFloat.infinity, height: 24)
        guard let sizes = try? filled(types.find("HostedSizingContext"), ["minimumSize": least, "maximumSize": most]) else { return nil }
        return try? filled(types.find("HostedFrameLayout"), ["context": sizes, "firstTextBaselineFromTop": Optional(CGFloat(16.5)) as Any]) as? any Layout
    }()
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

@MainActor final class Reel: Show {
    /// Pictures a second, numbered since `Date` began, and how long before they're due they're taken: updates go out with
    /// all that's to be seen until the next.
    static let rate = 30.0, ahead = 1.5

    private let pill: any Pill, folder: URL
    private var films: [(side: Int, film: Film)] = [], done = 0, isReady = false, began = Date.distantFuture
    /// The last it was told, and when all of that has faded in.
    private var order: Order?, settles = Date.distantPast

    init(_ pill: any Pill, in folder: URL) throws {
        (self.pill, self.folder) = (pill, folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        RunLoop.main.add(Timer(timeInterval: 1 / 60, repeats: true) { _ in MainActor.assumeIsolated { self.shoot() } }, forMode: .common)
    }

    func take(_ order: Order) throws {
        var awaited = order
        awaited.waits = true
        if self.order != awaited {
            try pill.take(order)
            films = [pill.start, pill.end].enumerated().compactMap { n, view in view.map { (n + 1, Film(Pills.placed($0))) } }
            settles = .now + 0.6
        }
        self.order = order
        (done, began) = (0, order.waits == true ? .distantFuture : settles)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(settles.timeIntervalSinceNow, 0)) {
            MainActor.assumeIsolated {
                guard self.order == order else { return }
                order.waits == true ? self.sayReady() : self.shoot(isStill: true)
            }
        }
    }

    private func sayReady() {
        if !isReady { (isReady, _) = (true, print("ready")) }
    }

    /// What's there now, and in the numbers since the last too, if any was missed.
    private func shoot(isStill: Bool = false) {
        guard Date.now >= began || isStill else { return }
        let number = Int(((Date.now.timeIntervalSinceReferenceDate + Self.ahead) * Self.rate).rounded(.down))
        guard isStill || number > done else { return }
        for (side, film) in films {
            guard let picture = film.picture(), let file = Self.png(picture) else { continue }
            for n in isStill ? 0...0 : max(done + 1, number - Int(Self.rate))...number { try? file.write(to: place(n, side)) }
            // The last ones on the screen are long gone by then.
            if !isStill { try? FileManager.default.removeItem(at: place(number - Int(Self.rate * 6), side)) }
        }
        if isStill { return print("still") }
        done = number
        sayReady()
    }

    /// A pill of Glance's still has a moment to go.
    func end() -> UInt32 {
        began = .distantFuture
        return 3
    }

    private func place(_ number: Int, _ side: Int) -> URL { folder.appending(path: "\(number)-\(side).png") }

    private static func png(_ picture: CGImage) -> Data? {
        let file = NSMutableData()
        guard let png = CGImageDestinationCreateWithData(file, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(png, picture, nil)
        return CGImageDestinationFinalize(png) ? file as Data : nil
    }
}
