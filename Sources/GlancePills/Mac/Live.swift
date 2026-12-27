//
//  Live.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import AppKit
import SwiftUI

/// A view that goes on in this program, in a window nobody sees, for another to show as it is: it only needs the number of
/// the layer the window is drawn in.
@MainActor final class Live {
    private let host = Host(rootView: AnyView(EmptyView())), window: NSPanel
    private let say: (_ number: UInt32, _ size: CGSize) -> Void
    private var size = CGSize.zero

    init(_ say: @escaping (UInt32, CGSize) -> Void) {
        self.say = say
        window = NSPanel(contentRect: CGRect(x: 40, y: 40, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Behind the wallpaper.
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        (window.isOpaque, window.backgroundColor, window.hasShadow, window.ignoresMouseEvents) = (false, .clear, false, true)
        window.appearance = NSAppearance(named: .darkAqua)
        host.sizingOptions = []
        window.contentView?.addSubview(host)
        host.wantsLayer = true
        goOn()
    }

    /// In place of what it shows, which goes on as far as it's the same.
    func show(_ view: some View, scale: CGFloat = 2) {
        let view = view.fixedSize().environment(\.colorScheme, .dark).environment(\.displayScale, scale)
        goOn()
        host.rootView = AnyView(view.onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.fit($0) })
        if size == .zero { fit(Self.ready(view)) }
    }

    /// Nobody sees it: what's drawn stays, and nothing of it goes on.
    func rest() {
        window.displayIfNeeded()
        CATransaction.flush()
        host.isResting = true
        window.orderOut(nil)
    }

    func goOn() {
        host.isResting = false
        window.orderFrontRegardless()
    }

    /// Lays it out, and says how large it is.
    private static func ready(_ view: some View) -> CGSize { NSHostingController(rootView: view.fixedSize()).sizeThatFits(in: CGSize(width: 1000, height: 1000)) }

    /// Where its buttons are, from its top left corner: SwiftUI has a view of its own over each, for the keyboard.
    var buttons: [CGRect] { host.subviews.filter { "\(type(of: $0))" == "KeyViewProxy" }.map(\.frame) }

    private func fit(_ size: CGSize) {
        guard size != self.size, size != .zero else { return }
        self.size = size
        // A window is only ever whole points wide, and what's in it needn't be.
        window.setContentSize(size)
        host.frame = CGRect(origin: .zero, size: size)
        window.displayIfNeeded()
        CATransaction.flush()
        guard let number = ((host.layer?.value(forKey: "context") as? NSObject)?.value(forKey: "contextId") as? NSNumber)?.uint32Value else { return }
        say(number, size)
    }

    deinit { MainActor.assumeIsolated { window.orderOut(nil) } }

    /// SwiftUI draws whenever it's laid out, and moves on by that even where there's no window to be seen.
    private final class Host: NSHostingView<AnyView> {
        var isResting = false { didSet { if !isResting { needsLayout = true } } }
        override func layout() { if !isResting { super.layout() } }
    }
}
