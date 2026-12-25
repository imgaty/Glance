//
//  main.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import AppKit

// The pills of the Mac's own apps. As "song" it films nothing: it has macOS take the order's song for what plays (see
// `Song`).
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
follow { kind, folder in
    if kind == "song" { Song() } else { try Reel(Pills.make(kind, ahead: Reel.ahead), in: folder) }
}
app.run()
