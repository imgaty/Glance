//
//  OpeningLesson.swift
//  Glance
//
//  Created by Gaty on 22/12/2026.
//

import AppKit
import SwiftUI

/// What each of the settings for opening the notch does, played in the picture while the pointer is on
/// its row.
enum OpeningLesson: Hashable {
    /// Resting on it or clicking it, as chosen, or one and then the other.
    case trigger
    /// How long the pointer rests on it first, and how long a click is held.
    case hoverDelay, hold
    /// The tap as it opens, given for real.
    case haptics
    /// Every gesture, one after another.
    case gestures
    case shortcut(Shortcuts.Action)
}

extension NotchDemoScene {
    /// Round after round, what one of the settings for opening the notch does, for as long as it's set to
    /// take.
    func play(_ lesson: OpeningLesson) async {
        guard await wait(0.2) else { return }
        if lesson == .gestures { return await play(NotchGesture.all(tray: UserDefaults.standard.object(forKey: Preferences.tray) as? Bool ?? true)) }
        defer {
            tip = nil
            pressing = false
            ring = 0
            waited = nil
            ripple = nil
            withAnimation(.easeOut(duration: 0.2)) { prop = nil }
            model.press(false)
            if model.state == .peek { model.settle() }
        }
        var round = 0
        while !over {
            let opening = Opening.current
            if model.state != .closed {
                model.close()
                guard await wait(0.8) else { return }
            }
            let went: Bool
            switch lesson {
            case .trigger:
                let clicks = opening.onClick && (!opening.onHover || round % 2 == 1)
                went = await open(byClick: clicks, after: clicks ? opening.clickDelay : opening.hoverDelay)
            case .hoverDelay: went = await open(byClick: false, after: opening.hoverDelay, showsWait: true)
            case .hold: went = await open(byClick: true, after: opening.clickDelay, showsWait: true)
            case .haptics:
                let clicks = opening.onClick
                went = await open(byClick: clicks, after: clicks ? opening.clickDelay : opening.hoverDelay, felt: true)
            case .gestures: return
            case .shortcut(let action): went = await open(with: action)
            }
            guard went else { return }
            round += 1
        }
    }

    /// The pointer comes to the closed notch and opens it, resting on it or with a click, waiting as long
    /// as it's set to, which a ring round the pointer counts. It leaves, and the notch closes.
    private func open(byClick: Bool, after delay: Double, showsWait: Bool = false, felt: Bool = false) async -> Bool {
        let closed = here.rect(.closed)
        let place = CGPoint(x: closed.midX, y: closed.maxY - 5 * here.scale), out = CGPoint(x: closed.midX + 34, y: now.size.height + 24)
        guard
            await glide(
                HandMove(from: out, to: place), over: 0.95,
                step: { if model.state == .closed, closed.insetBy(dx: -4, dy: -4).contains($0) { model.peek() } }),
            // On its way there already, to open by resting there.
            await wait(byClick ? 0.3 : 0)
        else { return false }
        if byClick {
            withAnimation(.easeOut(duration: 0.1)) { (pressing, ring) = (true, 1) }
            model.press(true)
        }
        if showsWait, delay > 0 {
            waited = 0
            withAnimation(.linear(duration: delay)) { waited = 1 }
        }
        guard await wait(byClick ? max(delay, 0.13) : delay) else { return false }
        func letGo() {
            withAnimation(.easeOut(duration: 0.12)) { pressing = false }
            withAnimation(.easeOut(duration: 0.3)) { ring = 0 }
            model.press(false)
        }
        // A click opens it as it's let go; one held, while it's still down.
        if byClick, delay == 0 { letGo() }
        openClosed(on: .player)
        withAnimation(.easeOut(duration: 0.25)) { waited = nil }
        if felt {
            Opening.perform(.generic)
            ripple = 0
            withAnimation(.easeOut(duration: 0.6)) { ripple = 1 }
        }
        if byClick, delay > 0 {
            guard await wait(0.2) else { return false }
            letGo()
        }
        guard await wait(1.5) else { return false }
        ripple = nil
        guard await glide(HandMove(from: place, to: out, flicks: true), over: 0.55) else { return false }
        tip = nil
        guard await wait(0.25) else { return false }
        model.close()
        return await wait(1.1)
    }

    /// Its keys, pressed, open the notch on the player or the tray; pressed again, they close it.
    private func open(with action: Shortcuts.Action) async -> Bool {
        let keys = (Shortcuts.shared.combos[action] ?? action.standard).keys, page: NotchPage = action == .tray ? .tray : .player
        guard await press(keys, then: { openClosed(on: page) }), await wait(2), await press(keys, then: { model.close() }), await wait(0.5) else { return false }
        withAnimation(.easeOut(duration: 0.2)) { prop = nil }
        return await wait(0.9)
    }

    // MARK: Apps

    /// What's playing, as this app would play it, or nothing, with the app kept out of the notch.
    func playSource(_ app: String) async {
        let song = preview.gestureSong.song
        defer { preview.gestureSong.start() }
        guard await openOnPlayer() else { return }
        song.playPictured(from: MusicApps.shows(app) ? app : nil)
        while await wait(1) {}
    }

    /// An app new to Glance starts to play: in the notch at once, or not, as chosen.
    func playNewApp() async {
        let source = preview.gestureSong, song = source.song
        defer {
            withAnimation(.easeOut(duration: 0.2)) { prop = nil }
            source.start()
        }
        guard await openOnPlayer() else { return }
        let app = MusicApps.unseen
        while !over {
            song.playPictured(from: nil)
            guard await wait(0.7) else { return }
            withAnimation(.smooth(duration: 0.25)) { prop = DemoProp(kind: .playing, app: app) }
            guard await wait(0.7) else { return }
            withAnimation(.easeOut(duration: 0.08)) { prop?.pressed = true }
            guard await wait(0.14) else { return }
            withAnimation(.easeOut(duration: 0.16)) { prop?.pressed = false }
            if MusicApps.showsNewApps {
                source.start()
                song.playPictured(from: app)
            } else {
                withAnimation(.smooth(duration: 0.2)) { prop?.refused = true }
            }
            guard await wait(2.6) else { return }
            withAnimation(.easeOut(duration: 0.2)) { prop = nil }
            guard await wait(0.4) else { return }
        }
    }
}

/// How much of a wait has passed, round the pointer, as macOS's own Pointer Control counts a rest before
/// it clicks.
struct WaitRing: View {
    let done: Double

    var body: some View {
        Circle()
            .stroke(.white.opacity(0.28), lineWidth: 3)
            .overlay {
                Circle()
                    .trim(from: 0, to: done)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .shadow(color: .black.opacity(0.35), radius: 2)
            .frame(width: 30, height: 30)
            .transition(.opacity)
    }
}

/// A tap on the trackpad, going out from the pointer.
struct TapRipple: View, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { index in
                let t = min(max(progress * 1.3 - Double(index) * 0.3, 0), 1)
                Circle()
                    .stroke(.white.opacity(0.75 * (1 - t)), lineWidth: 2)
                    .frame(width: 20 + 44 * t, height: 20 + 44 * t)
            }
        }
        .shadow(color: .black.opacity(0.3), radius: 1.5)
    }
}
