//
//  SiriPanel.swift
//  Glance
//
//  Created by Gaty on 07/12/2026.
//

import AppKit

/// Siri's panel, as Ask Siri in a menu brings it up on macOS 27: the Siri AI app's (`com.apple.campo`,
/// with no Dock icon), or Siri's own. Siri looks at what's on the screen where it was asked, so the
/// notch it was asked from stays open under it (see `NotchController`).
@MainActor
enum SiriPanel {
    nonisolated static let apps: Set<String> = ["com.apple.campo", "com.apple.Siri"]
    /// How soon after one of the notch's menus closes Siri taking over counts as asked from it.
    nonisolated static let afterMenu: TimeInterval = 2
    /// Smaller than this, a window of Siri's is one of its marks rather than its panel.
    nonisolated static let least: CGFloat = 100

    static func isSiri(_ app: NSRunningApplication?) -> Bool {
        app?.bundleIdentifier.map(apps.contains) ?? false
    }

    /// Siri's panel on the screen, in AppKit's screen points, if it's up.
    static var frame: CGRect? {
        let siri = Set(NSWorkspace.shared.runningApplications.filter(isSiri).map(\.processIdentifier))
        guard !siri.isEmpty,
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        return frame(of: windows, owners: siri, screenTop: NSScreen.screens.first?.frame.maxY ?? 0)
    }

    /// The first window of `owners`, big enough to be the panel, turned from the window server's
    /// top-left points into AppKit's bottom-left ones, `screenTop` being the main display's top.
    nonisolated static func frame(of windows: [[String: Any]], owners: Set<pid_t>, screenTop: CGFloat) -> CGRect? {
        for window in windows {
            guard let owner = window[kCGWindowOwnerPID as String] as? pid_t, owners.contains(owner),
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds),
                rect.width >= least, rect.height >= least
            else { continue }
            return CGRect(x: rect.minX, y: screenTop - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }

    /// Whether Siri taking the keyboard, or coming to the front, is Siri asked from one of the notch's
    /// menus: with the menu still up, or closed only a moment ago.
    nonisolated static func askedFromMenu(menuUp: Bool, menuEnded: Date, now: Date = .now) -> Bool {
        menuUp || now.timeIntervalSince(menuEnded) < afterMenu
    }
}
