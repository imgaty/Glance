//
//  Live.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import SwiftUI
import UIKit

/// A view that goes on in this program, unseen, for another to show as it is: it only needs the number of the layer it's
/// drawn in. A window takes an app, which this isn't, so it's told how time goes by, and what it's drawn in is its own.
@MainActor final class Live {
    private static let rate = 60.0
    private let view = _UIHostingView(rootView: AnyView(EmptyView())), root = CALayer(), context: NSObject?
    private let say: (_ number: UInt32, _ size: CGSize) -> Void
    private var size = CGSize.zero, scale = 2.0
    /// When it stops going on.
    private var rests: Date?

    init(_ say: @escaping (UInt32, CGSize) -> Void) {
        self.say = say
        // UIKit counts from the top down, and the Mac from the bottom up.
        let make = NSSelectorFromString("remoteContextWithOptions:"), options: NSDictionary = ["coordinateOrigin": "topLeft"]
        context = (NSClassFromString("CAContext") as? NSObject.Type)?.perform(make, with: options)?.takeUnretainedValue() as? NSObject
        view.traitOverrides.userInterfaceStyle = .dark
        // Or it's white wherever there's nothing.
        view.layer.isOpaque = false
        root.addSublayer(view.layer)
        context?.setValue(root, forKey: "layer")
        Timer.scheduledTimer(withTimeInterval: 1 / Self.rate, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { if self.rests.map({ $0 > .now }) != false { self.draw() } }
        }
    }

    /// In place of what it shows, which goes on as far as it's the same.
    func show(_ view: some View, scale: CGFloat = 2) {
        self.scale = scale
        self.view.traitOverrides.displayScale = scale
        let view = view.fixedSize().environment(\.colorScheme, .dark).environment(\.displayScale, scale)
        self.view.rootView = AnyView(view.onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.fit($0) })
        if size == .zero { fit(Self.ready(view)) }
    }

    /// Nobody sees it: what's drawn stays, and nothing of it goes on. All of it is there within a few turns.
    func rest() { rests = .now + 0.3 }
    func goOn() { rests = nil }

    /// Lays it out, and says how large it is.
    private static func ready(_ view: some View) -> CGSize { UIHostingController(rootView: view.fixedSize()).sizeThatFits(in: CGSize(width: 1000, height: 1000)) }

    /// Where its buttons are, from its top left corner: whatever there is to press, and not what fades as it goes.
    var buttons: [CGRect] { buttons(in: view) }

    private func buttons(in view: UIView) -> [CGRect] {
        view.subviews.filter { $0.alpha > 0.99 }.flatMap { view in
            let isOne = view is UIControl || view.gestureRecognizers?.contains { $0 is UITapGestureRecognizer || $0 is UILongPressGestureRecognizer } == true
            return isOne ? [view.layer.convert(view.layer.bounds, to: self.view.layer)] : buttons(in: view)
        }
    }

    private func fit(_ size: CGSize) {
        guard size != self.size, size != .zero else { return }
        self.size = size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.frame = CGRect(origin: .zero, size: size)
        root.frame = view.frame
        CATransaction.commit()
        draw()
        CATransaction.flush()
        guard let number = context?.value(forKey: "contextId") as? NSNumber else { return }
        say(number.uint32Value, size)
    }

    private func draw() {
        view._renderForTest(interval: 1 / Self.rate)
        settle(view)
        view.layoutIfNeeded()
    }

    /// What UIKit and SwiftUI do by themselves only in a window: whatever is new is as sharp as the display, and a view
    /// that's new is laid out again once its constraints are in.
    private func settle(_ view: UIView) {
        if view.contentScaleFactor != scale {
            view.contentScaleFactor = scale
            view.setNeedsLayout()
        }
        view.layer.sublayers?.filter { !($0.delegate is UIView) }.forEach(sharpen)
        view.subviews.forEach(settle)
    }

    private func sharpen(_ layer: CALayer) {
        if layer.contentsScale != scale {
            layer.contentsScale = scale
            if layer.contents != nil { layer.setNeedsDisplay() }
        }
        layer.sublayers?.forEach(sharpen)
    }
}
