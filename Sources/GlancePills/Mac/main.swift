//
//  main.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import AppKit

// The pills of the Mac's own apps. As "song" it draws nothing: it has macOS take the order's song for what plays (see
// `Song`).
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
follow { kind, _ in
    switch kind {
    case "song": Song()
    case "menuBar": try MenuBarPill()
    default: try Stage(Pills.make(kind))
    }
}
app.run()
