//
//  ControlRows.swift
//  Glance
//
//  Created by Gaty on 22/12/2026.
//

import SwiftUI

/// The controls there are for the player's two buttons, a row each, set out as System Settings' own are: a
/// round icon in the control's color while it's in the player, as Control Center's are while they're on, what
/// it does, and the side it's on. A click puts it in the player or takes it out, and carried up to the picture
/// it goes on the side it's let go on (see `ControlCarrier`); a secondary click has both sides in a menu. And
/// Spotify's DJ, on or off (the user, 2026-12-22: "more interactible but still apple-like", of rows with
/// pop-ups; and of the cards and discs before them, "ugly and not apple like"). The picture shows each in use
/// while the pointer's on its row.
struct ControlRows: View {
    private var chosen = ChosenControls()
    @EnvironmentObject private var preview: SettingsPreview

    /// How to use them, in a line.
    static var hint: String { String(localized: "Drag a control to either side of the player, or click one to add or remove it.") }

    var body: some View {
        let sides = chosen.sides
        ForEach(PlayerSlot.controls) { control in
            ControlRow(control: .slot(control), title: control.title, detail: control.summary, isOn: sides.place(of: control) != nil, place: sides.place(of: control)) {
                // With the pointer still on the row, the picture goes on showing the control only if it's there.
                let isThere = preview.carrier.toggle(control, in: sides)
                preview.choice = isThere ? .control(.slot(control)) : nil
            }
            .contextMenu {
                Picker(control.title, selection: place(of: control)) {
                    ForEach(ControlPlace.allCases) { Text($0.title).tag(Optional($0)) }
                    Divider()
                    Text("Off").tag(ControlPlace?.none)
                }
                .pickerStyle(.inline)
            }
            .accessibilityActions {
                ForEach(ControlPlace.allCases) { side in Button(side.title) { chosen.sides.put(control, on: side) } }
            }
        }
        ControlRow(
            control: .dj, title: String(localized: "Spotify DJ"), detail: String(localized: "Takes the left place while Spotify's DJ plays."), isOn: chosen.dj.wrappedValue
        ) {
            chosen.dj.wrappedValue.toggle()
            preview.choice = chosen.dj.wrappedValue ? .control(.dj) : nil
        }
    }

    private func place(of control: PlayerSlot) -> Binding<ControlPlace?> {
        Binding { chosen.sides.place(of: control) } set: { chosen.sides.put(control, on: $0) }
    }
}

/// One control's row: a button as wide as the row, whose icon answers the pointer and the press, and can be
/// carried off to the player.
private struct ControlRow: View {
    let control: PicturedControl
    let title: String
    let detail: String
    let isOn: Bool
    var place: ControlPlace?
    let press: () -> Void
    @EnvironmentObject private var preview: SettingsPreview
    @State private var hovering = false
    /// Carried since the button went down.
    @State private var carrying = false
    @GestureState private var dragging = false
    @State private var row = WindowAnchor()
    @State private var disc = WindowAnchor()

    var body: some View {
        // Carried, it leaves its place in the row dimmed.
        let away = slot != nil && preview.carrier.carried == slot
        Button {
            // Let go back on its row, what's carried goes to its place there: it isn't a click.
            if !preview.carrier.isDrawn(slot) { press() }
        } label: {
            HStack(spacing: SubpageMetrics.spacing) {
                PressedDisc(control: control, lit: isOn, hovering: hovering && !away)
                    .opacity(away ? 0.35 : 1)
                    .anchored(to: disc)
                CenteredRow {
                    Text(title)
                    Text(detail)
                } trailing: {
                    trailing
                }
            }
            .padding(.leading, SubpageMetrics.leading)
            .frame(minHeight: SubpageMetrics.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(ControlRowStyle())
        .anchored(to: row)
        .simultaneousGesture(carry, including: slot == nil ? .subviews : .all)
        .onChange(of: dragging) {
            guard !dragging else { return }
            // Over without being let go, as when the page is gone, it goes back.
            if carrying { preview.carrier.cancel() }
            carrying = false
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityValue(place?.title ?? (isOn ? String(localized: "On") : String(localized: "Off")))
        .accessibilityAddTraits([.isButton, .isToggle])
        .accessibilityAction(.default) { press() }
        .showsInPreview(.control(control), stays: false)
    }

    private var slot: PlayerSlot? { if case .slot(let slot) = control { slot } else { nil } }

    /// The side it's on, or, under the pointer, that a click adds it, as macOS's widgets have it.
    @ViewBuilder private var trailing: some View {
        if let place {
            Text(place.title)
                .foregroundStyle(.secondary)
                .transition(.opacity)
        } else if !isOn {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 17))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .green)
                .opacity(hovering ? 1 : 0)
        }
    }

    private var carry: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($dragging) { _, dragging, _ in dragging = true }
            .onChanged { drag in
                guard let slot, let frame = row.frame, let icon = disc.frame else { return }
                let pointer = CGPoint(x: frame.minX + drag.location.x, y: frame.minY + drag.location.y)
                guard !carrying else { return preview.carrier.move(to: pointer) }
                carrying = true
                preview.choice = nil
                preview.carrier.lift(slot, from: nil, at: CGPoint(x: icon.midX, y: icon.midY), to: pointer, over: row.window)
            }
            .onEnded { _ in preview.carrier.letGo() }
    }
}

/// A control's icon in its row, answering the pointer and the press.
private struct PressedDisc: View {
    let control: PicturedControl
    let lit: Bool
    let hovering: Bool
    @Environment(\.rowPressed) private var pressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ControlDisc(control: control, lit: lit)
            .scaleEffect(reduceMotion ? 1 : pressed ? 0.9 : hovering ? 1.08 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.62), value: pressed)
            .animation(.smooth(duration: 0.25), value: lit)
    }
}

private struct ControlRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.rowPressed, configuration.isPressed)
    }
}

extension EnvironmentValues {
    @Entry fileprivate var rowPressed = false
}

/// A control as Control Center draws its own: its symbol on a disc, in its color while it's on.
struct ControlDisc: View {
    let control: PicturedControl
    var lit = true
    static let size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle().fill(.primary.opacity(0.1))
            Circle().fill(color.gradient).opacity(lit ? 1 : 0)
            // The one gives way to the other, rather than turning from one color to the next.
            symbol.foregroundStyle(.primary.opacity(0.85)).opacity(lit ? 0 : 1)
            symbol.foregroundStyle(ink).opacity(lit ? 1 : 0)
        }
        .frame(width: Self.size, height: Self.size)
    }

    @ViewBuilder private var symbol: some View {
        switch control {
        case .slot(let slot): Image(systemName: slot.filledSymbol).font(.system(size: 13, weight: .semibold))
        case .dj: DJGlyph().frame(width: 16, height: 16)
        }
    }

    private var color: Color { if case .slot(let slot) = control { slot.color } else { DJLook.blue } }
    private var ink: Color { control == .dj ? DJLook.green : .white }
}

/// The player's controls as they're chosen, for what shows them to keep up with.
struct ChosenControls: DynamicProperty {
    @AppStorage(Preferences.musicLeftButton) private var left = ControlPlace.left.standard
    @AppStorage(Preferences.musicRightButton) private var right = ControlPlace.right.standard
    @AppStorage(Preferences.musicDJButton) private var showsDJ = true

    var sides: ControlSides {
        get { ControlSides(left: left, right: right) }
        nonmutating set {
            if left != newValue.left { left = newValue.left }
            if right != newValue.right { right = newValue.right }
        }
    }
    var dj: Binding<Bool> { $showsDJ }

    /// As the player comes.
    var areStandard: Bool { sides == ControlSides() && showsDJ }

    func restore() {
        sides = ControlSides()
        showsDJ = true
    }
}

/// What's on either side of the player's playback controls: one control at most on each, and each
/// control on one side at most.
struct ControlSides: Equatable {
    var left = ControlPlace.left.standard
    var right = ControlPlace.right.standard

    subscript(place: ControlPlace) -> PlayerSlot {
        get { place == .left ? left : right }
        set { if place == .left { left = newValue } else { right = newValue } }
    }

    func place(of control: PlayerSlot) -> ControlPlace? { ControlPlace.allCases.first { self[$0] == control } }

    /// Where a click puts a control, and a picture shows it in use: where it is, on an empty side, or else in
    /// place of the one that's been there longer, the side not `last` given one: the left first, but for
    /// Lyrics, which goes on the right, beside where the words come in.
    func place(for control: PlayerSlot, after last: ControlPlace?) -> ControlPlace {
        if let place = place(of: control) { return place }
        let order: [ControlPlace] = control == .lyrics ? [.right, .left] : [.left, .right]
        return order.first { self[$0] == .empty } ?? order.first { $0 != last } ?? .left
    }

    /// Puts a control on a side, or on neither. What was on that side goes off, or, for a control that
    /// comes from the other side, changes places with it.
    mutating func put(_ control: PlayerSlot, on place: ControlPlace?) {
        let from = self.place(of: control)
        guard place != from else { return }
        let displaced = place.map { self[$0] } ?? .empty
        if let from { self[from] = displaced }
        if let place { self[place] = control }
    }
}

extension ControlSides {
    /// As they're chosen.
    static var chosen: ControlSides {
        get {
            func slot(_ key: String, _ place: ControlPlace) -> PlayerSlot { UserDefaults.standard.string(forKey: key).flatMap(PlayerSlot.init) ?? place.standard }
            return ControlSides(left: slot(Preferences.musicLeftButton, .left), right: slot(Preferences.musicRightButton, .right))
        }
        set {
            UserDefaults.standard.set(newValue.left.rawValue, forKey: Preferences.musicLeftButton)
            UserDefaults.standard.set(newValue.right.rawValue, forKey: Preferences.musicRightButton)
        }
    }
}

extension ControlPlace {
    var title: String { self == .left ? String(localized: "Left") : String(localized: "Right") }
}

extension PlayerSlot {
    /// Its icon's, filled in, as System Settings' own are.
    fileprivate var filledSymbol: String {
        switch self {
        case .favorite: "star.fill"
        case .output: "speaker.wave.2.fill"
        case .lyrics: "quote.bubble.fill"
        case .shuffle, .repeatMode, .empty: symbol
        }
    }

    /// Its icon's color: Sound Output's as Sound's in System Settings.
    fileprivate var color: Color {
        switch self {
        case .favorite: .yellow
        case .shuffle: .orange
        case .repeatMode: .green
        case .output: .pink
        case .lyrics: .indigo
        case .empty: .gray
        }
    }
}
