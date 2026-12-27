//
//  Sign.swift
//  GlancePills
//
//  Created by Gaty on 27/12/2026.
//

import AppKit
import Observation
import SwiftUI

/// macOS's own sign for an app that uses the camera or the microphone, by the code of Control Center, which is the program
/// that has the real one. The menu bar has it at the end of that app's pill, in place of what the app draws there.
@MainActor final class Sign {
    /// By Control Center's names: the camera, or the microphone alone.
    enum Use: String, Decodable { case camera, mic }

    /// The layer it's drawn in, and how large it is.
    private(set) var layer: (number: UInt32, size: CGSize) = (0, .zero)
    private let types: [String: Any.Type]
    private lazy var live = Live { [weak self] in self?.layer = ($0, $1) }

    init() throws {
        types = GlancePills.types(in: try Library.load("/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"), of: "ControlCenterApp")
    }

    /// Has it say that, in the room the menu bar has for it.
    func say(_ use: Use, in room: Room) throws {
        let shown = try types.find("AudioVideoLAMinimalView"), model = try types.find("AudioVideoLAModel")
        // Nothing else that Control Center keeps is looked at.
        let now = try blank(model), given: [String: Any] = try ["_activityIcon": pick(field("_activityIcon", of: model).type, use.rawValue), "_$observationRegistrar": ObservationRegistrar()]
        for (name, value) in given { put(value, at: now + (try field(name, of: model).at)) }
        let sign = try view(shown, ["model": Unmanaged<AnyObject>.fromOpaque(now).takeUnretainedValue(), "location": pick(field("location", of: shown).type, "menuBar")])
        live.show(try room.around(sign))
    }
}
