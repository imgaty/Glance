//
//  MenuTitleBar.swift
//  Glance
//
//  Created by Gaty on 27/12/2026.
//

import AppKit
import SwiftUI

/// The app's titles in one desktop's menu bar, shown aside there (see `MenuTitles`). Each desktop has a menu bar of its
/// own, with the titles of the app last in front there, and it goes along with the desktop as macOS slides to the next.
/// So what shows them aside is in that desktop too, right above its menu bar.
@MainActor
final class MenuTitleBar: NSObject {
    private let desktop: UInt64
    private let screen: NSScreen

    private(set) var picture: MenuTitlePicture?
    /// The app they're of, if it's known.
    var app: pid_t?

    /// How far to the side each title is shown, how fast it's going, and where to.
    private var shifts: [CGFloat] = []
    private var speeds: [CGFloat] = []
    private(set) var goals: [CGFloat] = []

    private var stage: MenuTitleStage?
    private var window: NSPanel?
    private var link: CADisplayLink?
    private var steppedAt: CFTimeInterval?

    init(desktop: UInt64, screen: NSScreen) {
        self.desktop = desktop
        self.screen = screen
    }

    /// Whether any of them is shown aside.
    var isShown: Bool { stage != nil }

    /// These are there now, all where macOS has them until they're set aside.
    func take(_ picture: MenuTitlePicture?, of app: pid_t?) {
        self.picture = picture
        self.app = app
        shifts = picture?.titles.map { _ in 0 } ?? []
        (speeds, goals) = (shifts, shifts)
    }

    /// Shows each so far to the side of its own place, or all back there. They slide, or are there at once. `afresh`:
    /// others were there until now.
    func set(aside places: [CGFloat]?, slides: Bool, afresh: Bool = false) {
        guard let picture else { return clear() }
        let home = picture.titles.map { _ in CGFloat(0) }, goals = places ?? home
        guard afresh || goals != self.goals || !slides && link != nil else { return }
        if goals != self.goals {
            MenuTitles.log.notice("\(goals.count, privacy: .public) titles, aside by \(goals.map { "\($0)" }.joined(separator: " "), privacy: .public)\(slides ? "" : ", at once", privacy: .public)")
        }
        self.goals = goals
        if slides, shifts != goals { return slide() }
        (shifts, speeds) = (goals, home)
        rest()
    }

    /// On the spring the notch opens its wings on, from wherever they are.
    private func slide() {
        show { MenuTitleStage($0, from: shifts, to: goals, colors: $1) }
        guard stage != nil, link == nil, let view = window?.contentView else { return }
        steppedAt = nil
        let link = view.displayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let passed = min(now - (steppedAt ?? link.timestamp), 1.0 / 20) * NotchMotion.pace
        steppedAt = now
        let spring = Spring(response: NotchMotion.response, dampingRatio: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : NotchMotion.damping)
        for index in shifts.indices { spring.update(value: &shifts[index], velocity: &speeds[index], target: goals[index], deltaTime: passed) }
        if zip(shifts, goals).allSatisfy({ abs($0 - $1) < 0.1 }), speeds.allSatisfy({ abs($0) < 4 }) {
            (shifts, speeds) = (goals, goals.map { _ in 0 })
            rest()
        } else {
            stage?.set(shifts)
        }
    }

    /// Where they stay, with only what's needed there; and nothing over them where macOS has them.
    private func rest() {
        link?.invalidate()
        link = nil
        guard shifts.contains(where: { $0 != 0 }) else { return clear() }
        show { MenuTitleStage($0, from: shifts, to: shifts, colors: $1) }
    }

    /// Nothing's over them any more.
    func clear() {
        link?.invalidate()
        link = nil
        stage = nil
        guard let window, window.isVisible else { return }
        window.orderOut(nil)
        window.contentView?.layer?.sublayers = nil
    }

    private func show(_ make: (MenuTitlePicture, CGColorSpace) -> MenuTitleStage?) {
        guard let picture, let colors = (screen.colorSpace ?? .sRGB).cgColorSpace, let stage = make(picture, colors) else { return clear() }
        let window = window ?? Self.panel()
        self.window = window
        self.stage = stage
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let frame = CGRect(x: screen.frame.minX, y: screen.frame.maxY - picture.size.height, width: picture.size.width, height: picture.size.height)
        if window.frame != frame { window.setFrame(frame, display: false) }
        window.contentView?.layer?.sublayers = [stage.layer]
        CATransaction.commit()
        guard !window.isVisible else { return }
        // Clear until it's in its own desktop, as macOS puts it in the one in sight first.
        window.alphaValue = 0
        window.orderFrontRegardless()
        NotchSpace.put(window, on: desktop)
        window.alphaValue = 1
    }

    /// Between the menu bar and the notch. It takes no clicks: they're the menu bar's.
    private static func panel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.stationary, .ignoresCycle, .fullScreenNone]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.contentView?.wantsLayer = true
        // VoiceOver reads the menu bar's own.
        panel.contentView?.setAccessibilityElement(false)
        panel.setAccessibilityElement(false)
        return panel
    }
}
