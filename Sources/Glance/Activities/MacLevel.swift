//
//  MacLevel.swift
//  Glance
//
//  Created by Gaty on 31/12/2026.
//

import SwiftUI
import SystemBannerUI

/// The sound's level, the display's brightness or the keyboard's in the notch, drawn by macOS itself: the banner it has
/// for each, as wide as this instead of under the menu bar, by the code that draws both. So its slider is dragged as
/// macOS's is (the user, 2026-12-31: "dont allow the slider that the banner in the menubar does, copy from it").
@available(macOS 27.3, *)
struct MacLevelView: View {
    @ObservedObject var level: LevelActivity
    /// Whether its slider is there to be dragged; not in a picture.
    let acts: Bool
    @StateObject private var mac: MacLevel
    /// Held, wherever the finger goes, until it's let go of, or taken from it.
    @GestureState private var held = false
    /// Where its slider is, in it, once it's there.
    @State private var slider: CGRect?

    /// As large as macOS makes it. None, if nothing comes of it.
    static let size: CGSize? = {
        let mac = MacLevel(LevelActivity(change: { _ in }, soundLetGo: {}), acts: false)
        let size = NSHostingView(rootView: mac.view).fittingSize
        return size.width > 1 && size.height > 1 ? size : nil
    }()

    init(level: LevelActivity, acts: Bool) {
        self.level = level
        self.acts = acts
        _mac = StateObject(wrappedValue: MacLevel(level, acts: acts))
    }

    var body: some View {
        mac.view
            // The notch turns its controls off as it opens, which macOS would draw as a level that can't be changed.
            .environment(\.isEnabled, true)
            .onChange(of: level.shown) { mac.show($1) }
            // Beside macOS's own: only the sound's says when it's let go of.
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($held) { _, held, _ in held = true })
            .onChange(of: held) { mac.press($1) }
            .onDisappear { mac.press(false) }
            // macOS's own has no name for VoiceOver, which moves it by as much as a key does.
            .accessibilityRepresentation {
                Slider(
                    value: Binding {
                        level.shown.value
                    } set: {
                        if acts { level.drag(level.shown.kind, to: $0) }
                    }, in: 0...1, step: 1.0 / 16
                ) {
                    Text(verbatim: level.shown.kind.name)
                }
                .accessibilityValue(Int((level.shown.value * 100).rounded()).formatted(.percent))
            }
            .allowsHitTesting(acts)
            .fixedSize()
            .background { MacControlFinder(found: $slider) }
            // Its slider's, and a little more round it, so a click that just misses it doesn't open the notch.
            .background(alignment: .topLeading) {
                let place = (slider ?? LevelLayout.sliderPlace).insetBy(dx: -LevelLayout.reach, dy: -LevelLayout.reach)
                Color.clear
                    .frame(width: place.width, height: place.height)
                    .notchControl(enabled: acts)
                    .offset(x: place.minX, y: place.minY)
            }
    }
}

/// Where what macOS draws takes the pointer. SwiftUI puts a view of AppKit's over each control, for the keyboard, and says
/// it nowhere else.
struct MacControlFinder: View {
    @Binding var found: CGRect?

    var body: some View {
        MacViewFinder { views, here in
            // The first to say so: under the pointer it's a little wider, and back once that's gone.
            let places = views.filter { $0.className.contains("FocusRing") }.map { here.convert($0.bounds, from: $0) }
            if let place = places.first(where: { here.bounds.contains($0) }), place != found { found = place }
        }
        // A still picture has a sign of its own in place of a view of AppKit's that shows.
        .opacity(0)
    }
}

/// Goes through the views AppKit has for what's drawn, each time they may have changed.
struct MacViewFinder: NSViewRepresentable {
    let seen: ([NSView], NSView) -> Void

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {
        view.seen = seen
        view.look()
    }

    final class Finder: NSView {
        var seen: (([NSView], NSView) -> Void)?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            look()
        }

        /// Once SwiftUI has put them there, which is after this.
        func look() {
            DispatchQueue.main.async { [weak self] in
                guard let self, var host = superview else { return }
                while !(host.className.contains("HostingView")), let next = host.superview { host = next }
                seen?(views(in: host), self)
            }
        }

        private func views(in view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + views(in: $0) } }
    }
}

/// macOS's banner for a level, as Glance shows it: what it says, and what its slider is dragged to.
@available(macOS 27.3, *)
@MainActor
private final class MacLevel: ObservableObject {
    private let presenter = SystemBannerPresenter()
    @Published private var kind = 0
    private weak var level: LevelActivity?
    private let acts: Bool
    /// What it shows, so the level its own slider told isn't told back to it.
    private var shown: LevelShown?
    private var isPressed = false

    init(_ level: LevelActivity, acts: Bool) {
        self.level = level
        self.acts = acts
        show(level.shown)
    }

    func show(_ new: LevelShown) {
        guard new != shown else { return }
        shown = new
        let which = new.kind
        let moved: (Double, Double) -> Void = { [weak self] value, _ in self?.moved(which, to: value) }
        switch which {
        case .volume:
            let content: VolumeSystemBannerContent = .volume(
                value: new.value, range: 0...1, deviceImage: new.device.map { Image(systemName: $0) }, displayName: nil, displaysDetailedInformation: false,
                duration: nil, isEnabled: new.takesLevel, onValueChanged: moved, onEditingChanged: { [weak self] in self?.edited($0) })
            present(content)
        case .display:
            let content: DisplayBrightnessSystemBannerContent = .displayBrightness(
                displayName: nil, value: new.value, range: 0...1, isEnabled: new.takesLevel, duration: nil, targetDisplayID: new.monitor, onValueChanged: moved)
            present(content)
        case .keyboard:
            let content: KeyboardBrightnessSystemBannerContent = .keyboardBrightness(
                value: new.value, range: 0...1, isEnabled: new.takesLevel, duration: nil, onValueChanged: moved)
            present(content)
        }
    }

    private func present(_ content: some SystemBannerContent) {
        if kind != content.kind { kind = content.kind }
        _ = presenter.present(content, trigger: .userInitiated)
    }

    private func moved(_ which: LevelKind, to value: Double) {
        guard acts, let level else { return }
        shown?.value = min(max(value, 0), 1)
        level.drag(which, to: value)
    }

    private func edited(_ on: Bool) { if acts { level?.editing(on) } }

    /// Its slider held, or let go of: only by the one that was, as another notch's goes from there a while after.
    func press(_ on: Bool) {
        guard acts, on != isPressed else { return }
        isPressed = on
        level?.press(on)
    }

    var view: some View { presenter.makeExpandedView(for: kind) }
}
