//
//  main.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import Foundation

// The pills of the Mac's apps that are the iPad's too. A caller's picture is Contacts' to draw, and it would have macOS ask
// whether Glance may see the user's.
guard ask_for_nothing() == 0 else { exit(1) }
follow { kind, folder in try Reel(Pills.make(kind, ahead: Reel.ahead), in: folder) }
RunLoop.main.run()
