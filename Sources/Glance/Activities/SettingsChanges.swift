//
//  SettingsChanges.swift
//  Glance
//
//  Created by Gaty on 27/12/2026.
//

import Foundation

/// Says when another app's settings change: macOS tells every app observing them, 50 ms after Clock's button
/// was pressed (measured 2026-12-19).
final class SettingsChanges: NSObject {
    private let keys: [String]
    private let defaults: UserDefaults?
    private let changed: @MainActor () -> Void

    init(of domain: String, keys: [String], _ changed: @escaping @MainActor () -> Void) {
        self.keys = keys
        defaults = UserDefaults(suiteName: domain)
        self.changed = changed
        super.init()
        for key in keys { defaults?.addObserver(self, forKeyPath: key, options: [], context: nil) }
    }

    deinit {
        for key in keys { defaults?.removeObserver(self, forKeyPath: key) }
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async { [changed] in MainActor.assumeIsolated { changed() } }
    }
}
