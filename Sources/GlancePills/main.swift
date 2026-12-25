//
//  main.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import AppKit
import SwiftUI

// GlancePills <kind> <folder>: films both ends of one of macOS's own menu bar pills, drawn by Apple's own code, for the
// Live Activity GlanceLive shows in the welcome tour. An ordinary app's holds no views that move or that are drawn in
// layers, and no program but Apple's own may have macOS show theirs (the user, 2026-12-25: "if they change apple's
// owns, ours still looks like theirs"). What it shows comes from Glance as a line of JSON at a time (see `Order`); with
// the last of them it's over. It says "ready" once there's something to play, and "still" and which picture, right after
// each order. As "song" it films nothing: it has macOS take the order's song for what plays (see `Song`).
let arguments = CommandLine.arguments
guard arguments.count == 3 else { exit(64) }
setvbuf(stdout, nil, _IONBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

@MainActor final class Reel {
    /// Pictures a second, numbered since `Date` began, and how long before they're due they're taken: updates go out with
    /// all that's to be seen until the next.
    private static let rate = 30.0, ahead = 1.5

    private let pill: any Pill, folder: URL
    private var films: [(side: Int, film: Film)] = [], done = 0, isReady = false, began = Date.distantFuture

    init(_ kind: String, in folder: URL) throws {
        (pill, self.folder) = (try Pills.make(kind, ahead: Self.ahead), folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func take(_ order: Order) throws {
        try pill.take(order)
        // As tall as macOS's pills are.
        films = [pill.start, pill.end].enumerated().compactMap { n, view in view.map { (n + 1, Film($0.frame(height: 24))) } }
        // Once what fades in has.
        (done, began) = (0, .now + 0.6)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { MainActor.assumeIsolated { self.shoot(isStill: true) } }
    }

    /// What's there now, and in the numbers since the last too, if any was missed.
    func shoot(isStill: Bool = false) {
        guard Date.now >= began || isStill else { return }
        let number = Int(((Date.now.timeIntervalSinceReferenceDate + Self.ahead) * Self.rate).rounded(.down))
        guard isStill || number > done else { return }
        for (side, film) in films {
            guard let picture = film.picture(), let file = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else { continue }
            for n in isStill ? 0...0 : max(done + 1, number - Int(Self.rate))...number { try? file.write(to: place(n, side)) }
            // The last ones on the screen are long gone by then.
            if !isStill { try? FileManager.default.removeItem(at: place(number - Int(Self.rate * 6), side)) }
        }
        if isStill { return print("still") }
        done = number
        if !isReady { (isReady, _) = (true, print("ready")) }
    }

    func stop() { began = .distantFuture }

    private func place(_ number: Int, _ side: Int) -> URL { folder.appending(path: "\(number)-\(side).png") }
}

do {
    let isSong = arguments[1] == "song"
    let (reel, song) = try MainActor.assumeIsolated {
        (isSong ? nil : try Reel(arguments[1], in: URL(fileURLWithPath: arguments[2], isDirectory: true)), isSong ? Song() : nil)
    }
    Thread.detachNewThread {
        while let line = readLine() {
            guard let order = try? JSONDecoder().decode(Order.self, from: Data(line.utf8)) else { continue }
            DispatchQueue.main.async {
                do {
                    try MainActor.assumeIsolated {
                        try reel?.take(order)
                        song?.take(order)
                    }
                } catch {
                    print("can't: \(error)")
                    exit(1)
                }
            }
        }
        // Glance has shut it, or is gone. A pill of Glance's still has a moment to go. macOS's own has gone by then, and until
        // this quits, macOS goes on taking it for what plays, even stopped, and the play key with it.
        if let reel {
            DispatchQueue.main.async { MainActor.assumeIsolated { reel.stop() } }
            sleep(3)
        }
        try? FileManager.default.removeItem(atPath: arguments[2])
        exit(0)
    }
    if let reel { RunLoop.main.add(Timer(timeInterval: 1 / 60, repeats: true) { _ in MainActor.assumeIsolated { reel.shoot() } }, forMode: .common) }
    app.run()
} catch {
    print("can't: \(error)")
    exit(1)
}
