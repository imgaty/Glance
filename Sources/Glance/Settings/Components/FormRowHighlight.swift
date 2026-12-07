//
//  FormRowHighlight.swift
//  Glance
//
//  Created by Gaty on 07/12/2026.
//

import AppKit
import SwiftUI

/// A grouped form's row picked out as Trackpad settings picks out the row whose gesture its movie
/// plays: filled edge to edge, rounded with the group at its ends, with SwiftUI's private
/// `Color.emphasizedGroupBackground`, white at 5% in Dark Mode and black at 3% in Light. Trackpad
/// settings does it with SwiftUI's private `formRowBackground`, which sets the row's
/// `FormRowBackgroundTraitKey` trait to the color, or to nothing for the other rows (read from
/// macOS 27.3). Neither is public, so the trait is found by name and the color linked weakly, each
/// checked before use: without them, the row is drawn as any other.
enum FormRowHighlight {
    static let trait = _typeByName("7SwiftUI25FormRowBackgroundTraitKeyV") as? any _ViewTraitKey.Type

    static let color: Color = {
        let all = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        if dlsym(all, "$s7SwiftUI5ColorV25emphasizedGroupBackgroundACvgZ") != nil { return Color.privateEmphasizedGroupBackground() }
        return Color(
            nsColor: NSColor(name: nil) {
                $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white.withAlphaComponent(0.05) : .black.withAlphaComponent(0.03)
            })
    }()

    /// The row with its background set: the color while it's picked out, nothing otherwise, so it
    /// stays the same view either way.
    static func row<Row: View>(_ row: Row, highlighted: Bool) -> AnyView {
        guard let trait else { return AnyView(row) }
        func set<Key: _ViewTraitKey>(_ key: Key.Type) -> AnyView {
            let style: AnyShapeStyle? = highlighted ? AnyShapeStyle(color) : nil
            guard let value = style as Any as? Key.Value else { return AnyView(row) }
            return AnyView(row._trait(key, value))
        }
        return set(trait)
    }
}

extension View {
    /// Picked out as the row being shown (see `FormRowHighlight`).
    func formRowHighlighted(_ on: Bool) -> AnyView { FormRowHighlight.row(self, highlighted: on) }
}

/// SwiftUI's own, for `FormRowHighlight`. Public only because a weak link needs it, so that a macOS
/// without it still opens Glance; `FormRowHighlight` checks it's there before calling it.
extension Color {
    @_weakLinked @_silgen_name("$s7SwiftUI5ColorV25emphasizedGroupBackgroundACvgZ")
    public static func privateEmphasizedGroupBackground() -> Color
}
