//
//  Reset.swift
//  Glance
//
//  Created by Gaty on 21/12/2026.
//

import PowerControlInterface
import ServiceManagement

/// What only Glance itself can take back when `build.sh --reset`, and so Rebuild, erases all it keeps:
/// macOS lets no one else unregister an app's login item, or its power control helper. The script
/// erases the rest, and starts a copy with this argument for these two, which then quits.
@MainActor
enum Reset {
    nonisolated static let argument = "--unregister"

    static func unregister() {
        // One that was never registered says so, and there's nothing to take back.
        for service in [SMAppService.mainApp, SMAppService.daemon(plistName: PowerControlIdentity.plist)] {
            try? service.unregister()
        }
    }
}
