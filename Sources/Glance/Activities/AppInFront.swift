//
//  AppInFront.swift
//  Glance
//
//  Created by Gaty on 03/12/2026.
//

import AppKit

/// A live activity steps aside while its own app is in front, as the iPhone's does, and on a display
/// one of that app's windows covers, full screen or zoomed, even with another app in front (the user,
/// 2026-12-03: "When the app transmitting a live activity to the notch is in focus, the notch should
/// collapse that live activity, and only that one, and when it leaves focus it should return. Same if
/// that app is maximized on a monitor"). The others stay as they are. Only on the display the app's
/// window is in front on: the notch on any other keeps showing it (the user, 2026-12-04: "if i have
/// apple music on focus in monitor 1 and i am touching on it, monitor 1 shouldnt show but monitor 2
/// should keep showing"). Now Playing never steps aside, as on Apple's own Mac island (the user,
/// 2026-12-10: "remove the thing where if the app where the audio is comign from is in focus ... it
/// doesnt show on the notch. the new mac doesnt have that").
enum AppInFront {
    static let clock = "com.apple.clock"
    static let voiceMemos = "com.apple.VoiceMemos"
    static let shortcuts = "com.apple.shortcuts"
    static let faceTime = "com.apple.FaceTime"
    static let phone = "com.apple.mobilephone"

    /// Each activity going on, by the apps it shows in. Music, a call that rings, an alarm, AirDrop,
    /// a song search and a screen recording never step aside: music stays whatever app is in front,
    /// a call or an alarm wants an answer, and the rest come from no app with a window of its own.
    nonisolated static func sources(
        call: CallShown?, timer: Bool, stopwatch: Bool, voiceMemo: Bool, shortcut: Bool
    ) -> [NotchModel.Activity: Set<String>] {
        var sources: [NotchModel.Activity: Set<String>] = [:]
        if let call, !call.rings, let app = call.app, !app.isEmpty { sources[.call] = callApps(app) }
        if timer { sources[.timer] = [clock] }
        if stopwatch { sources[.stopwatch] = [clock] }
        if voiceMemo { sources[.voiceMemo] = [voiceMemos] }
        if shortcut { sources[.shortcut] = [shortcuts] }
        return sources
    }

    /// The apps a call shows in: a phone call through the iPhone in the Phone app, where macOS 27.3
    /// places it, and in FaceTime, which shows it too; a FaceTime call in FaceTime; any other in its
    /// own app, a helper's in the app it helps.
    nonisolated static func callApps(_ app: String) -> Set<String> {
        if app == CallAudio.faceTime { return [faceTime] }
        if app == CallAudio.phone || app == CallAudio.appleService || app.hasPrefix("com.apple.TelephonyUtilities") { return [phone, faceTime] }
        return [CallAudio.appBundle(of: app)]
    }

    /// The activities one of whose apps is in front, or covers this display.
    nonisolated static func hidden(sources: [NotchModel.Activity: Set<String>], frontmost: String?, covering: String?) -> Set<NotchModel.Activity> {
        Set(sources.filter { apps in [frontmost, covering].contains { $0.map(apps.value.contains) == true } }.keys)
    }

    /// A window covers a display full screen, as large as the display, or zoomed or filling it, to
    /// within a little of the room the menu bar and the Dock leave. Frames in the window server's
    /// coordinates, from the top left.
    nonisolated static func covers(_ window: CGRect, screen: CGRect, visible: CGRect) -> Bool {
        if window.insetBy(dx: -1, dy: -1).contains(screen) { return true }
        let slack: CGFloat = 16
        return window.minX <= visible.minX + slack && window.maxX >= visible.maxX - slack
            && window.minY <= visible.minY + slack && window.maxY >= visible.maxY - slack
    }

    /// The app whose window covers the display: the frontmost such window's, so one covered in turn
    /// by another app's doesn't count, nor one other apps' windows in front of it hide much of (see
    /// `showingShare`). Windows front to back.
    nonisolated static func covering(windows: [(app: String?, frame: CGRect)], screen: CGRect, visible: CGRect) -> String? {
        guard let index = windows.firstIndex(where: { covers($0.frame, screen: screen, visible: visible) }) else { return nil }
        let window = windows[index]
        let inFront = windows[..<index].filter { $0.app != window.app }.map(\.frame)
        guard shown(visible, under: inFront) >= showingShare else { return nil }
        return window.app
    }

    /// How much of the display has to show the covering window, past other apps' windows in front of
    /// it, for its app to count. A small window over it leaves it covering; on 2026-12-09 Claude's
    /// window hid half the display over a zoomed Discord and, Claude in front, the call stayed aside
    /// as if Discord were, though it had left focus (the user: the call "did not resume").
    nonisolated static let showingShare = 2.0 / 3

    /// The share of an area under none of some windows, sampled on a 48 by 27 grid.
    nonisolated static func shown(_ area: CGRect, under windows: [CGRect]) -> Double {
        let over = windows.filter { $0.intersects(area) }
        guard !over.isEmpty, area.width > 0, area.height > 0 else { return 1 }
        let columns = 48, rows = 27
        var clear = 0
        for row in 0..<rows {
            for column in 0..<columns {
                let point = CGPoint(
                    x: area.minX + (CGFloat(column) + 0.5) * area.width / CGFloat(columns),
                    y: area.minY + (CGFloat(row) + 0.5) * area.height / CGFloat(rows))
                if !over.contains(where: { $0.contains(point) }) { clear += 1 }
            }
        }
        return Double(clear) / Double(columns * rows)
    }

    /// The display the app in front is in front on: the one most of its frontmost window is on. None
    /// for an app in front without a window on screen, which then steps nothing aside. Windows front
    /// to back, displays and windows in the window server's coordinates.
    nonisolated static func display(of app: String?, windows: [(app: String?, frame: CGRect)], screens: [CGRect]) -> CGRect? {
        guard let app, let window = windows.first(where: { $0.app == app })?.frame else { return nil }
        func area(_ screen: CGRect) -> CGFloat {
            let part = screen.intersection(window)
            return part.isNull ? 0 : part.width * part.height
        }
        guard let screen = screens.max(by: { area($0) < area($1) }), area(screen) > 0 else { return nil }
        return screen
    }

    /// The ordinary windows on screen, front to back, with their apps. Their frames and owners need no
    /// permission.
    static func windows() -> [(app: String?, frame: CGRect)] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var apps: [pid_t: String?] = [:]
        return list.compactMap { window in
            guard (window[kCGWindowLayer as String] as? Int) == 0, (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds),
                let pid = window[kCGWindowOwnerPID as String] as? pid_t
            else { return nil }
            if apps[pid] == nil { apps[pid] = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier }
            return (apps[pid] ?? nil, frame)
        }
    }

    /// A display's frame and the part the menu bar and the Dock leave, in the window server's
    /// coordinates, from the top left of the main display.
    static func frames(of screen: NSScreen) -> (screen: CGRect, visible: CGRect) {
        let height = NSScreen.screens.first?.frame.height ?? screen.frame.height
        func flipped(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height) }
        return (flipped(screen.frame), flipped(screen.visibleFrame))
    }
}
