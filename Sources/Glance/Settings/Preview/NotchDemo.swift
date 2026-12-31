//
//  NotchDemo.swift
//  Glance
//
//  Created by Gaty on 16/10/2026.
//

import AppKit
import SwiftUI

/// A scene the notch's picture plays by itself, round after round, in Settings and the pictures of
/// Glance: what a feature does, shown rather than told. The README's GIFs are recorded from these.
enum NotchDemo: Equatable {
    /// Open on the player, turning from one layout to the other and back.
    case layouts
    /// A photo dragged up to the closed notch, which opens with its two places to drop; let go on
    /// Keep in Tray, not AirDrop, the photo joins the front of the tray, and the notch closes as the
    /// pointer leaves.
    case dropInTray
    /// Fingers on the trackpad, drawn on the notch as they'd touch it, making one gesture round
    /// after round as the real notch answers it (see `NotchGesture`).
    case gesture(NotchGesture)
    /// The pointer comes to the open player's waveform, which turns into the lyrics' symbol under it,
    /// and clicks it: the words come in beside the player, and with another click, go.
    case lyrics
    /// The pointer comes to the button at one end of the player's row and clicks it, again and again: what
    /// the control there does, on and off.
    case control(PicturedControl, ControlPlace)
    /// What one of the tray's settings does.
    case tray(TrayLesson)
    /// What one of the settings for opening the notch does.
    case opening(OpeningLesson)
    /// An app plays, or, kept out of the notch, nothing does.
    case source(String)
    /// An app that hasn't played before starts to.
    case newApp
}

/// The notch's gestures, as the Behavior page lists them under its Gestures switch, each with what
/// it does and how it's made, as Trackpad settings names its gestures.
enum NotchGesture: CaseIterable, Hashable {
    /// Two fingers across the open player.
    case songs
    /// Two fingers up the open notch.
    case close
    /// Two fingers up what the closed notch shows: it steps away for a moment.
    case putAway
    /// Three fingers across the open notch, turning its page, with the tray on.
    case tools

    var title: String {
        switch self {
        case .songs: String(localized: "Change songs")
        case .close: String(localized: "Close the notch")
        case .putAway: String(localized: "Put away a Live Activity")
        case .tools: String(localized: "Go between tools")
        }
    }

    var how: String {
        switch self {
        case .songs: String(localized: "Swipe left or right with two fingers")
        case .close: Self.towardClosed < 0 ? String(localized: "Swipe up with two fingers") : String(localized: "Swipe down with two fingers")
        case .putAway: Self.towardClosed < 0 ? String(localized: "Swipe up on it with two fingers") : String(localized: "Swipe down on it with two fingers")
        case .tools: String(localized: "Swipe left or right with three fingers, or scroll holding Shift")
        }
    }

    /// Fingers it takes, drawn side by side.
    var fingers: Int { self == .tools ? 3 : 2 }

    /// Which way they go on the trackpad, for the next song or for the tray: right and down are 1.
    @MainActor var way: CGSize {
        switch self {
        case .songs: CGSize(width: Self.towardNextSong, height: 0)
        case .tools: CGSize(width: Self.towardTray, height: 0)
        case .close, .putAway: CGSize(width: 0, height: Self.towardClosed)
        }
    }

    /// Those there are: going between tools only with the tray on.
    static func all(tray: Bool) -> [NotchGesture] { tray ? allCases : allCases.filter { $0 != .tools } }

    /// Which way fingers go across the notch for the next song, as the real notch takes them on this Mac
    /// (see `NotchController.bringsNextSong`): 1 to the right, -1 to the left. The same whichever way the
    /// notch reads.
    static var towardNextSong: CGFloat { scrollsNaturally ? 1 : -1 }

    /// Which way they go to close the notch, or to put away what it shows: 1 down, -1 up. The notch goes
    /// against what scrolls (see `NotchController.scrolled`), so with natural scrolling it goes up as the
    /// fingers go down.
    static var towardClosed: CGFloat { towardClosed(natural: scrollsNaturally) }
    nonisolated static func towardClosed(natural: Bool) -> CGFloat { natural ? 1 : -1 }

    /// Which way they go for the tray, the page to the right of the player: 1 to the right, -1 to the left.
    @MainActor static var towardTray: CGFloat {
        towardTray(natural: scrollsNaturally, rightToLeft: NotchController.readsRightToLeft)
    }

    /// Whether this Mac scrolls naturally, as Trackpad settings keep it: on unless it's turned off.
    nonisolated static var scrollsNaturally: Bool {
        UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
    }

    /// To the left with natural scrolling, as between desktops, to the right without; the other way round
    /// where the notch reads right to left, as its pages are.
    nonisolated static func towardTray(natural: Bool, rightToLeft: Bool) -> CGFloat {
        natural != rightToLeft ? -1 : 1
    }
}

/// Plays a demo over the notch's picture: moves the notch, and draws the pointer and what it
/// carries, as macOS draws a drag. With Reduce Motion on, it plays nothing: the picture rests as
/// it is.
struct NotchDemoScene: View {
    let demo: NotchDemo
    @ObservedObject var model: NotchModel
    let size: CGSize
    let geometry: SettingsPreview.Geometry
    /// The made-up tray, which the drop takes from and gives back to; the real one, never.
    @Environment(\.tray) var demoTray
    @EnvironmentObject var preview: SettingsPreview
    /// The picture's own, which a control changes; never what the Mac plays.
    @EnvironmentObject var nowPlaying: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State var tip: CGPoint?
    @State var carried: TrayItem?
    /// Over a place that takes the drop: the pointer shows the green plus, as it does to copy.
    @State var copying = false
    /// Let go of, the photo is on its way to its place in the tray, or there.
    @State private var letGo = false
    /// What shows under the notch: keys pressed, say.
    @State var prop: DemoProp?
    /// How much of the wait to open is over, while there's one.
    @State var waited: Double?
    /// A tap felt, going out from the pointer.
    @State var ripple: Double?
    /// A screenshot's thumbnail, in the screen's corner, and on its way out of it.
    @State var shot: NSImage?
    @State var shotLeaves = false
    /// Where everything is now, for a round under way: the picture moves along the screen, and changes
    /// size, as a round goes on.
    @State var now = Whereabouts()

    final class Whereabouts {
        var size = CGSize.zero
        var geometry: SettingsPreview.Geometry?
    }

    /// Where the fingers touch, for the gestures demo, and how much they show.
    @State private var touches: [CGPoint] = []
    @State private var touching = false
    /// The pointer's button is down, and the ring round its tip that shows it.
    @State var pressing = false
    @State var ring = 0.0
    @AppStorage(Preferences.tray) private var trayOn = true
    // What the settings shown are set to: changed, the scene starts over.
    @AppStorage(Preferences.trayClipboardKeep) private var keepsFor = ClipboardKeep.eightHours
    @AppStorage(Preferences.trayDragOut) private var dragOut = TrayDragOut.keep
    @AppStorage(Preferences.trayIgnoredApps) private var ignoredApps = ""
    @AppStorage(Preferences.openTrigger) private var trigger = OpenTrigger.click
    @AppStorage(Preferences.hoverDelay) private var hoverDelay = 0.2
    @AppStorage(Preferences.clickDelay) private var clickDelay = 0.0
    @AppStorage(Preferences.musicHiddenApps) private var hiddenApps = ""
    @AppStorage(Preferences.musicShowsNewApps) private var showsNewApps = true
    @ObservedObject private var shortcuts = Shortcuts.shared

    var body: some View {
        let side = Shelf.icon * geometry.scale
        let _ = keepUp()
        ZStack(alignment: .topLeading) {
            if let shot {
                ScreenshotThumbnail(image: shot)
                    .offset(x: shotLeaves ? (rightToLeft ? -1 : 1) * (ScreenshotThumbnail.size.width + 20) : 0)
                    .position(
                        x: rightToLeft ? ScreenshotThumbnail.inset.width : size.width - ScreenshotThumbnail.inset.width,
                        y: size.height - ScreenshotThumbnail.inset.height)
                    .transition(.opacity)
            }
            if let prop {
                DemoPropView(prop: prop)
                    .position(x: size.width / 2, y: (geometry.rect(.open).maxY + size.height) / 2)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
            if let tip {
                if let waited { WaitRing(done: waited).position(tip) }
                if let ripple { TapRipple(progress: ripple).position(tip) }
                if let carried, let demoTray {
                    // As Finder drags a file: its picture, a little see-through, under the pointer. Let
                    // go, it goes to its place in the tray, and is the one there.
                    let place = letGo ? trayPlaces.item : CGPoint(x: tip.x - 6, y: tip.y + side / 2 - 10)
                    TrayItemPicture(item: carried, tray: demoTray, side: side)
                        .shadow(color: .black.opacity(letGo ? 0 : 0.35), radius: 4, y: 2)
                        .opacity(letGo ? 1 : 0.82)
                        .position(place)
                }
                let cursor = copying ? NSCursor.dragCopy : NSCursor.arrow
                let image = cursor.image, hot = cursor.hotSpot
                Circle()
                    .fill(.white.opacity(0.22))
                    .strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
                    .shadow(color: .black.opacity(0.25), radius: 2)
                    .frame(width: 22, height: 22)
                    .scaleEffect(0.6 + 0.4 * ring)
                    .opacity(ring)
                    .position(tip)
                Image(nsImage: image)
                    .frame(width: image.size.width, height: image.size.height)
                    .scaleEffect(pressing ? 0.9 : 1, anchor: UnitPoint(x: hot.x / image.size.width, y: hot.y / image.size.height))
                    .position(x: tip.x - hot.x + image.size.width / 2, y: tip.y - hot.y + image.size.height / 2)
            }
            // As the trackpad's own pictures show a touch: a soft, see-through fingertip.
            let finger = Self.finger(scale: geometry.scale)
            ForEach(touches.indices, id: \.self) { i in
                Circle()
                    .fill(.white.opacity(0.42))
                    .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: 1))
                    .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                    .frame(width: finger, height: finger)
                    .scaleEffect(touching ? 1 : 1.25)
                    .opacity(touching ? 1 : 0)
                    .position(touches[i])
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // From the left, as its places are told, where SwiftUI turns them round with the page.
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // Never started over as the picture moves or changes size: each start took the photo out and put
        // it back, and it flashed (the user, 2026-12-21).
        .task(id: "\(demo) \(reduceMotion) \(chosen)") {
            guard !reduceMotion else { return }
            switch demo {
            case .layouts: await switchLayouts()
            case .dropInTray: await dropInTray()
            case .gesture(let gesture): await play(gesture)
            case .lyrics: await clickWaveform()
            case .control(let control, let place): await use(control, on: place)
            case .tray(let lesson): await play(lesson)
            case .opening(let lesson): await play(lesson)
            case .source(let app): await playSource(app)
            case .newApp: await playNewApp()
            }
        }
    }

    /// What the setting shown is set to.
    private var chosen: String {
        switch demo {
        case .tray(.keepTime): keepsFor.rawValue
        case .tray(.dragOut): dragOut.rawValue
        case .tray(.ignored): ignoredApps
        case .opening(.trigger), .opening(.haptics): trigger.rawValue
        case .opening(.hoverDelay): "\(hoverDelay)"
        case .opening(.hold): "\(clickDelay)"
        case .opening(.shortcut(let action)): shortcuts.combos[action]?.symbols ?? ""
        case .source(let app): "\(hiddenApps.split(separator: ",").contains(Substring(app)))"
        case .newApp: "\(showsNewApps)"
        default: ""
        }
    }

    private func keepUp() {
        now.size = size
        now.geometry = geometry
    }

    /// Stopped, or another scene has taken its place: this one's task goes on while it fades out, and
    /// what it did meanwhile, a click or an opening, showed on the next page.
    var over: Bool { Task.isCancelled || preview.playingDemo != demo }

    /// Where things are now, rather than when the round under way began.
    var here: SettingsPreview.Geometry { now.geometry ?? geometry }

    // MARK: Layouts

    /// Every couple of seconds the other layout, reshaping the notch in place, as choosing it does.
    private func switchLayouts() async {
        while await wait(2.2) {
            withAnimation(.spring(response: 0.5, dampingFraction: 1)) { model.use(model.layout == .top ? .side : .top) }
        }
    }

    // MARK: Lyrics

    /// The waveform's middle in the open player, as `NowPlayingView` lays it out, in the picture's
    /// points: at the end of the player, whether or not the words are beside it.
    private var waveform: CGPoint {
        let s = here.scale, open = here.rect(.open)
        let body = model.metrics(for: .open).bodyWidth * s, layout = model.layout
        let inset = PlayerLayout.padding + (layout == .top ? 0 : PlayerLayout.waveformInset) + PlayerLayout.waveform.width / 2
        let x = (model.openSize.width - inset) * s
        let y =
            layout == .top
            ? layout.artwork / 2 : NowPlayingView.rows(layout, closed: model.closedSize).header + PlayerLayout.waveform.height / 2
        return CGPoint(x: rightToLeft ? open.midX + body / 2 - x : open.midX - body / 2 + x, y: open.minY + (PlayerLayout.padding + y) * s)
    }

    /// Round after round: a click on the waveform for the words, a while with them, and another click
    /// to put them away.
    private func clickWaveform() async {
        defer {
            tip = nil
            pressing = false
            ring = 0
            model.demoPointer = nil
        }
        guard await openOnPlayer(), await wait(0.4) else { return }
        while !over {
            guard await clickWaveform(showing: true), await wait(5.5), await clickWaveform(showing: false), await wait(2) else { return }
        }
    }

    /// The pointer comes up to the waveform, clicks it, stays on it as the picture moves along with the
    /// words, and leaves.
    private func clickWaveform(showing words: Bool) async -> Bool {
        func out(from place: CGPoint) -> CGPoint { CGPoint(x: place.x + (rightToLeft ? -40 : 40), y: now.size.height + 24) }
        let place = waveform
        guard await glide(HandMove(from: out(from: place), to: place), over: 1.1, step: answer), await wait(0.35) else { return false }
        withAnimation(.easeOut(duration: 0.1)) { (pressing, ring) = (true, 1) }
        guard await wait(0.14) else { return false }
        withAnimation(.easeOut(duration: 0.12)) { pressing = false }
        withAnimation(.easeOut(duration: 0.3).delay(0.05)) { ring = 0 }
        withAnimation(ToolMotion.open) { model.lyrics = words }
        // The picture says where the waveform is going once it's been laid out for it.
        await Task.yield()
        guard await wait(0.02) else { return false }
        withAnimation(ToolMotion.open) { tip = waveform }
        guard await wait(0.6) else { return false }
        let rest = waveform
        guard await glide(HandMove(from: rest, to: out(from: rest), flicks: true), over: 0.6, step: answer) else { return false }
        tip = nil
        model.demoPointer = nil
        return true
    }

    /// What's in the notch answers this pointer as it does the real one.
    private func answer(_ point: CGPoint) {
        let notch = here.rect(.open)
        let inside = notch.contains(point) ? CGPoint(x: (point.x - notch.minX) / here.scale, y: (point.y - notch.minY) / here.scale) : nil
        if model.demoPointer != inside { model.demoPointer = inside }
    }

    // MARK: Controls

    /// Where the pointer rests on the button at one end of the player's row: a little under its middle, as a
    /// hand leaves the symbol in sight.
    private func button(_ place: ControlPlace) -> CGPoint {
        let middle = here.places(of: model, rightToLeft: rightToLeft)[place]
        return CGPoint(x: middle.x + 6 * here.scale, y: middle.y + 7 * here.scale)
    }

    /// The pointer comes to the control and stays on it, clicking it now and then. What it changed is as it
    /// was once it's over.
    private func use(_ control: PicturedControl, on place: ControlPlace) async {
        let before = preview.optionsBefore ?? nowPlaying.options
        preview.optionsBefore = before
        nowPlaying.setDemoOptions(before)
        preview.picturedOutput = nil
        defer {
            tip = nil
            pressing = false
            ring = 0
            model.demoPointer = nil
            model.demoPressing = false
            // The next control's has begun from the same already.
            if case .control = preview.playingDemo, over {
            } else {
                nowPlaying.setDemoOptions(before)
                preview.optionsBefore = nil
                preview.picturedOutput = nil
                if model.lyrics { withAnimation(ToolMotion.open) { model.lyrics = false } }
            }
        }
        guard await openOnPlayer() else { return }
        let start = button(place)
        guard await glide(HandMove(from: CGPoint(x: start.x + (place == .left ? 34 : -34), y: now.size.height + 24), to: start), over: 0.9, step: answer), await wait(0.3)
        else { return }
        while !over {
            withAnimation(.easeOut(duration: 0.1)) { (pressing, ring) = (true, 1) }
            model.demoPressing = true
            guard await wait(0.16) else { return }
            withAnimation(.easeOut(duration: 0.12)) { pressing = false }
            withAnimation(.easeOut(duration: 0.3).delay(0.05)) { ring = 0 }
            model.demoPressing = false
            click(control)
            if control == .slot(.lyrics) {
                // The picture moves along with the words, or draws back, and the button with it.
                await Task.yield()
                guard await wait(0.02) else { return }
                withAnimation(ToolMotion.open) { tip = button(place) }
            }
            guard await wait(model.lyrics ? 4.5 : control == .dj ? 3 : 1.5) else { return }
        }
    }

    /// What a click on it does.
    private func click(_ control: PicturedControl) {
        var options = nowPlaying.options
        var saved = false
        switch control {
        case .slot(.favorite):
            saved = options.favorite != true
            options.favorite = saved
        case .slot(.shuffle): options.shuffle = options.shuffle != true
        case .slot(.repeatMode): options.repeatMode = (options.repeatMode ?? .off).next
        case .slot(.output):
            // From what plays now to another, and back.
            let speaker = AudioOutput.shared.speakerLevel != nil
            preview.picturedOutput = preview.picturedOutput == nil ? speaker ? ControlLook(symbol: "airpods.pro") : ControlLook(symbol: "speaker.wave.3.fill", value: 0.6) : nil
        case .slot(.lyrics):
            guard model.lyrics || nowPlaying.lyricsStore.content.hasWords else { return }
            withAnimation(ToolMotion.open) { model.lyrics.toggle() }
        case .dj:
            // Another song comes on.
            if nowPlaying === preview.gestureSong.song {
                preview.gestureSong.change(onward: preview.gestureSong.goesOnward)
            } else {
                nowPlaying.next()
            }
        case .slot(.empty): break
        }
        nowPlaying.setDemoOptions(options, saved: saved)
    }

    // MARK: Gestures

    /// A fingertip's width, on the notch's scale.
    static func finger(scale: CGFloat) -> CGFloat { max(14, 30 * scale) }

    /// Round after round, the gesture and what it does, as the real notch answers it, with a rest
    /// after it. Stopped part way, as the next row's gesture starts, the notch springs back from it.
    private func play(_ gesture: NotchGesture) async { await play([gesture]) }

    /// One after another, and again.
    func play(_ gestures: [NotchGesture]) async {
        /// The song's live activity is out of the closed notch, put away.
        var away = false
        defer {
            withAnimation(ToolMotion.release) {
                model.nudge = 0
                model.stretch = 0
                model.pageStretch = 0
            }
            if away { model.changeActivityPresentation(animation: IslandMotion.open) { model.activity = true } }
        }
        let s = here.scale
        var round = 0
        while !over, !gestures.isEmpty {
            let gesture = gestures[round % gestures.count]
            round += 1
            switch gesture {
            case .songs:
                // Across the player, the way the real notch takes them on this Mac: it leans after
                // the fingers, and part way the next song comes on, or the one before, and it springs
                // back: on through the queue, and back again (see `GestureSong`).
                guard await openOnPlayer() else { return }
                let open = here.rect(.open)
                let forward = preview.gestureSong.goesOnward
                let way = forward ? NotchGesture.towardNextSong : -NotchGesture.towardNextSong
                // It leans toward the page on the left for the next song, as the real notch does.
                let lean: CGFloat = (forward ? -14 : 14) * (NotchController.readsRightToLeft ? -1 : 1)
                var changed = false
                guard
                    await swipe(
                        gesture, from: CGPoint(x: open.midX - way * 46 * s, y: open.midY + 8 * s), by: CGSize(width: way * 92 * s, height: 0),
                        step: { t in
                            guard !changed else { return }
                            guard t < 0.6 else {
                                changed = true
                                preview.gestureSong.change(onward: forward)
                                withAnimation(NotchMotion.spring(response: 0.4, dampingFraction: 0.6)) { model.nudge = 0 }
                                return
                            }
                            withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.86)) { model.nudge = lean * Self.ease(t / 0.6) }
                        })
                else { return }
                guard await wait(1.6) else { return }

            case .close:
                // Up on the open notch: it stretches up after the fingers, then closes, and opens
                // again for the next round.
                guard await openOnPlayer() else { return }
                let open = here.rect(.open)
                guard
                    await swipe(
                        gesture, from: CGPoint(x: open.midX, y: open.midY - NotchGesture.towardClosed * 27 * s), by: CGSize(width: 0, height: NotchGesture.towardClosed * 54 * s),
                        step: { t in
                            withAnimation(NotchMotion.feedback) { model.stretch = NotchController.rubberBand(-40 * Self.ease(t)) }
                        })
                else { return }
                model.close()
                withAnimation(NotchMotion.feedback) { model.stretch = 0 }
                guard await wait(1.4) else { return }

            case .putAway:
                // Up on what the closed notch shows: it steps away for a moment, and comes back.
                if model.state != .closed {
                    model.close()
                    guard await wait(0.9) else { return }
                }
                let closed = here.rect(.closed)
                let up = NotchGesture.towardClosed < 0
                guard await swipe(gesture, from: CGPoint(x: closed.midX, y: closed.maxY + (up ? 10 : -16) * s), by: CGSize(width: 0, height: (up ? -26 : 26) * s))
                else { return }
                away = model.activity
                model.changeActivityPresentation(animation: IslandMotion.fold) { model.activity = false }
                guard await wait(1.5) else { return }
                if away { model.changeActivityPresentation(animation: IslandMotion.open) { model.activity = true } }
                away = false
                guard await wait(1.4) else { return }

            case .tools:
                // Three fingers across the open notch turn its page, and back, going the way the
                // real notch takes them on this Mac.
                guard trayOn else { return }
                guard await openOnPlayer() else { return }
                for page in [NotchPage.tray, .player] {
                    let open = here.rect(.open)
                    let way = page == .tray ? NotchGesture.towardTray : -NotchGesture.towardTray
                    guard
                        await swipe(
                            gesture, from: CGPoint(x: open.midX - way * 46 * s, y: open.midY + 8 * s), by: CGSize(width: way * 92 * s, height: 0),
                            step: { t in
                                withAnimation(ToolMotion.tracking) { model.pageStretch = abs(NotchController.pageLean(way * 80 * Self.ease(t))) }
                            })
                    else { return }
                    model.turn(to: page)
                    withAnimation(ToolMotion.release) { model.pageStretch = 0 }
                    guard await wait(1.3) else { return }
                }
            }
        }
    }

    func openOnPlayer() async -> Bool { await open(on: .player) }

    /// Open on a page, as a round starts: from closed, the notch opens on it, and from the other, its
    /// page turns, as on screen. Whether it got there before the demo ended.
    func open(on page: NotchPage) async -> Bool {
        // The words of the song that really plays, beside another one.
        if model.lyrics { withAnimation(ToolMotion.open) { model.lyrics = false } }
        if model.state == .open {
            guard model.page != page else { return await wait(0.25) }
            model.turn(to: page)
        } else {
            openClosed(on: page)
        }
        return await wait(0.9)
    }

    /// Opens the closed notch on a page it's turned to unseen.
    func openClosed(on page: NotchPage) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { model.turn(to: page, animated: false) }
        model.open()
    }

    /// The fingers come down, move together by `offset` as a hand does, and lift; partway, `step`
    /// hears how far along they are. Whether it got there before the demo ended.
    private func swipe(_ gesture: NotchGesture, from start: CGPoint, by offset: CGSize, step: (Double) -> Void = { _ in }) async -> Bool {
        let gap = Self.finger(scale: here.scale) * 1.15
        let count = gesture.fingers
        // Side by side, the middle ones a little higher, as fingertips rest.
        let places = (0..<count).map { i -> CGPoint in
            let x = (CGFloat(i) - CGFloat(count - 1) / 2) * gap
            let lift: CGFloat = count == 3 && i == 1 ? -gap * 0.2 : (count == 2 && i == 1 ? -gap * 0.1 : 0)
            return CGPoint(x: start.x + x, y: start.y + lift)
        }
        touches = places
        withAnimation(.easeOut(duration: 0.18)) { touching = true }
        guard await wait(0.3) else { return false }
        let move = HandMove(from: .zero, to: CGPoint(x: offset.width, y: offset.height), corrects: false)
        let started = Date.now
        let seconds = 0.55
        while true {
            let t = min(Date.now.timeIntervalSince(started) / seconds, 1)
            let shift = move.point(at: t)
            touches = places.map { CGPoint(x: $0.x + shift.x, y: $0.y + shift.y) }
            step(t)
            if t >= 1 { break }
            try? await Task.sleep(for: .milliseconds(16))
            if over { return false }
        }
        withAnimation(.easeIn(duration: 0.2)) { touching = false }
        return await wait(0.1)
    }

    /// Smooth at both ends.
    private static func ease(_ t: Double) -> CGFloat {
        let t = CGFloat(min(max(t, 0), 1))
        return t * t * (3 - 2 * t)
    }

    // MARK: Dropping in the tray

    /// The open notch's places, in the picture's points, as `TrayView` lays them out: Keep in Tray and
    /// where a photo covers its symbol and not its name, and the middle of the
    /// carried item's picture once it's back in the row.
    var trayPlaces: (keep: CGRect, symbol: CGPoint, item: CGPoint) {
        let s = here.scale, open = here.rect(.open)
        let body = model.metrics(for: .open).bodyWidth * s
        let inset = PlayerLayout.padding * s
        let top = open.minY + (model.closedSize.height + PlayerLayout.cameraGap) * s
        let width = (body - inset * 2 - Shelf.dropGap * s) / 2
        // From the side the row starts on.
        func from(_ x: CGFloat) -> CGFloat { rightToLeft ? open.midX + body / 2 - x : open.midX - body / 2 + x }
        let middle = from(inset + width / 2)
        let index = CGFloat(demoTray?.items.firstIndex { $0.id == carried?.id } ?? 0)
        let keep = CGRect(x: middle - width / 2, y: top, width: width, height: open.maxY - inset - top)
        return (
            keep, CGPoint(x: middle, y: keep.midY - 18 * s),
            CGPoint(x: from((Shelf.inset + Shelf.tile.width / 2 + index * (Shelf.tile.width + Shelf.spacing)) * s), y: top + Shelf.box / 2 * s))
    }

    var rightToLeft: Bool { layoutDirection == .rightToLeft }

    /// The round: up from below straight to Keep in Tray, the notch opening for the drop on the way
    /// as the pointer comes within reach of it; let go, a rest on the tray, then away, the notch
    /// closing behind.
    func dropInTray() async {
        guard let tray = demoTray, let photo = tray.items.first(where: { $0.kind == .files }) else { return }
        // Taken out while it's carried; put back however the round ends.
        var out = false
        defer {
            tip = nil
            carried = nil
            copying = false
            letGo = false
            if out { putBack(tray) }
            // Ended partway, as when another row is pointed at: no places to drop are left behind.
            model.dropping = false
            model.dropTarget = nil
        }
        // Open, as the scene before it left it: closed first, as the pointer leaving closes it. What
        // that step showed beside the camera folds away, and the picture comes to rest, before anything
        // is dragged.
        if model.state != .closed { model.close() }
        guard await wait(1) else { return }
        while !over {
            // Closed, its places to drop ready for when it opens.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                if model.state != .closed { model.state = .closed }
                if model.page != .tray { model.page = .tray }
                model.dropping = true
                model.dropTarget = nil
                tray.remove(photo.id)
                carried = photo
                letGo = false
            }
            out = true
            let side = Shelf.icon * here.scale, closed = here.rect(.closed), places = trayPlaces
            let from = CGPoint(x: now.size.width * (rightToLeft ? 0.24 : 0.76), y: now.size.height + 24)
            // The photo right over Keep in Tray's symbol, leaving its name in sight.
            let zone = CGPoint(x: places.symbol.x + 6, y: places.symbol.y - side / 2 + 10)
            // As on screen: within reach of the notch, it opens for the drop, without the pointer
            // stopping.
            let reach = NotchController.dropReach * here.scale
            var opened: Date?
            guard
                await glide(
                    HandMove(from: from, to: zone, corrects: false), over: 1.4,
                    step: { point in
                        if model.state == .closed, closed.distance(to: point) < reach {
                            model.open()
                            opened = .now
                        }
                        // Over it only once the notch has grown that far down.
                        let over = opened.map { Date.now.timeIntervalSince($0) > 0.3 } == true && places.keep.contains(point)
                        if copying != over { copying = over }
                        // Keep in Tray lights only once the photo's over it.
                        if (model.dropTarget == .keep) != copying {
                            withAnimation(.smooth(duration: 0.25)) { model.dropTarget = copying ? .keep : nil }
                        }
                    }),
                await wait(0.5)
            else { return }

            // In the tray before the places to drop give way to it, so the row comes in whole, with the
            // photo landing on its own place there rather than fading out beside itself.
            putBack(tray)
            out = false
            copying = false
            withAnimation(.smooth(duration: 0.3)) {
                letGo = true
                model.dropping = false
            }
            // The hand eases off the button, and the pointer drifts a little.
            let rest = CGPoint(x: zone.x + 3, y: zone.y + 4)
            guard await glide(HandMove(from: zone, to: rest, corrects: false), over: 0.45) else { return }
            carried = nil
            guard await wait(1.2) else { return }

            let away = CGPoint(x: now.size.width * (rightToLeft ? 0.4 : 0.6), y: now.size.height + 30)
            guard await glide(HandMove(from: rest, to: away, flicks: true), over: 0.6, at: 0.4, do: { model.close() }) else { return }
            tip = nil
            guard await wait(1) else { return }
        }
    }

    /// The photo back at the front of the tray, as a drop puts it, not chosen.
    private func putBack(_ tray: Tray) {
        tray.undoRemove()
        tray.deselect()
    }

    /// The pointer moved by hand from one place to another (see HandMove); partway, if asked,
    /// something happens. Whether it got there before the demo ended.
    func glide(
        _ move: HandMove, over seconds: Double, step: (CGPoint) -> Void = { _ in }, at moment: Double = 2,
        do action: () -> Void = {}
    ) async -> Bool {
        let start = Date.now
        var acted = false
        while true {
            let s = min(Date.now.timeIntervalSince(start) / seconds, 1)
            let point = move.point(at: s)
            tip = point
            step(point)
            if s >= moment, !acted {
                acted = true
                action()
            }
            if s >= 1 { return true }
            try? await Task.sleep(for: .milliseconds(16))
            if over { return false }
        }
    }

    func wait(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !over
    }
}

/// How a hand moves a pointer, rather than how a machine would: a quick main movement along a slight
/// arc, fastest early on, that lands a little short of the place and to one side, then a small,
/// slower correction onto it. Leaving, a flick that speeds up as it goes, with no place to land.
struct HandMove {
    let from: CGPoint
    let to: CGPoint
    /// Lands short and corrects; otherwise it lands right where it's going, as a small move does.
    var corrects = true
    var flicks = false

    /// The share of the time the main movement takes; the correction takes the rest.
    static let main = 0.76

    /// Where the pointer is, a share of the way through the time.
    func point(at s: Double) -> CGPoint {
        let s = min(max(s, 0), 1)
        let dx = to.x - from.x, dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length > 0 else { return to }
        // Along the way, and across it, to its left.
        let along = CGPoint(x: dx / length, y: dy / length)
        let across = CGPoint(x: -along.y, y: along.x)
        if flicks {
            // Off the picture: a slight arc, speeding up.
            return arc(from, to, bow: 0.06 * length, across: across, at: s * s)
        }
        guard corrects else { return arc(from, to, bow: 0, across: across, at: Self.reach(s)) }
        // Short of the place by a few points, and aside by fewer.
        let short = min(0.05 * length, 9), aside = min(0.03 * length, 5)
        let landing = CGPoint(x: to.x - along.x * short + across.x * aside, y: to.y - along.y * short + across.y * aside)
        if s < Self.main {
            return arc(from, landing, bow: 0.1 * length, across: across, at: Self.reach(s / Self.main))
        }
        return arc(landing, to, bow: 0, across: across, at: Self.reach((s - Self.main) / (1 - Self.main)))
    }

    /// From one point to another, bowed to one side at its middle by as much as asked.
    private func arc(_ a: CGPoint, _ b: CGPoint, bow: CGFloat, across: CGPoint, at t: Double) -> CGPoint {
        let t = CGFloat(t), u = 1 - t
        let control = CGPoint(x: (a.x + b.x) / 2 + across.x * bow, y: (a.y + b.y) / 2 + across.y * bow)
        return CGPoint(x: u * u * a.x + 2 * u * t * control.x + t * t * b.x, y: u * u * a.y + 2 * u * t * control.y + t * t * b.y)
    }

    /// How far through a reach, a share of the way through its time: quick to get going and slow to
    /// settle (minimum jerk), its speed peaking a little early, as a hand's does.
    static func reach(_ x: Double) -> Double {
        let t = pow(min(max(x, 0), 1), 0.8)
        return t * t * t * (10 - 15 * t + 6 * t * t)
    }
}

extension SettingsPreview.Geometry {
    /// The open player and the middles of the buttons at the ends of its row, as `NowPlayingView` lays them
    /// out, in the picture's points.
    @MainActor func places(of model: NotchModel, rightToLeft: Bool) -> PlayerPlaces {
        let open = rect(.open), layout = model.layout
        let body = model.metrics(for: .open).bodyWidth * scale, player = model.openSize.width
        // The words come in at the player's end, and its cover, on the side, is where it starts.
        let left = rightToLeft ? open.midX + body / 2 - player * scale : open.midX - body / 2
        let cover = layout == .top ? 0 : layout.artwork + PlayerLayout.besideArtwork
        let inset = PlayerLayout.padding + PlayerLayout.controlsInset
        let y = PlayerLayout.padding + NowPlayingView.rows(layout, closed: model.closedSize).controls + NowPlayingView.hitbox / 2
        func middle(_ x: CGFloat) -> CGPoint { CGPoint(x: left + x * scale, y: open.minY + y * scale) }
        return PlayerPlaces(
            player: CGRect(x: left, y: open.minY, width: player * scale, height: open.height),
            left: middle(inset + (rightToLeft ? 0 : cover)), right: middle(player - inset - (rightToLeft ? cover : 0)))
    }
}
