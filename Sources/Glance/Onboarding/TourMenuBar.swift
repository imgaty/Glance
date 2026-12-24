//
//  TourMenuBar.swift
//  Glance
//
//  Created by Gaty on 23/12/2026.
//

import AppKit
import SwiftUI

/// A Live Activity in the menu bar itself, for the welcome tour to show it where it would be with Menu Bar
/// picked: an item of Glance's, which macOS 27.3 puts left of every other, as far from them as its own Live
/// Activities are, and brings in and takes away as it does those.
@MainActor
final class TourMenuBar {
    private var item: NSStatusItem?

    /// Nil takes it away.
    func show(_ activity: PreviewActivity?) {
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
        guard let pill = activity.flatMap(MenuBarPill.init) else { return }
        let view = NSHostingView(rootView: pill.environment(\.activityPreview, true).environment(\.colorScheme, .dark))
        let item = NSStatusBar.system.statusItem(withLength: view.fittingSize.width)
        self.item = item
        guard let button = item.button else { return }
        // Only to be seen: nothing opens from it.
        button.isEnabled = false
        view.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(view)
        NSLayoutConstraint.activate([
            view.centerXAnchor.constraint(equalTo: button.centerXAnchor), view.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        ])
    }
}
