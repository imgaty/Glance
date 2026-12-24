//
//  InstallWindowController.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import SwiftUI

/// Asks for Glance to be dragged to Applications when it's opened from anywhere else, before anything else of it is
/// there: dropped, it copies itself, opens the copy and quits.
@MainActor
final class InstallWindowController {
    /// What's done with it, stood in for by a test.
    struct Work {
        var install: @Sendable () throws -> Void
        var open: @MainActor () async throws -> Void
        var quit: @MainActor () -> Void
        var show: @MainActor (URL) -> Void

        @MainActor
        init(_ installer: Installer) {
            install = { try installer.install() }
            open = { try await installer.open() }
            quit = { NSApp.terminate(nil) }
            show = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
        }
    }

    let stage = InstallStage()
    let card = TourCardPlace()
    private(set) var panel: TourPanel?
    private let installer: Installer
    private let work: Work
    /// Where a test that films it has its window instead: behind the desktop, without the pointer or the keyboard.
    private let pictured: ((NSWindow.Level) -> NSWindow.Level)?
    /// Left where it is, Glance opens as it always does.
    private let declined: () -> Void
    private var closed = CGSize.zero
    private var monitors: [Any] = []
    private var screens: NSObjectProtocol?

    init(_ installer: Installer, work: Work? = nil, pictured: ((NSWindow.Level) -> NSWindow.Level)? = nil, declined: @escaping () -> Void) {
        self.installer = installer
        self.work = work ?? Work(installer)
        self.pictured = pictured
        self.declined = declined
    }

    private var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: In and out

    /// The notch comes in and opens, then the card comes out of it.
    func show() {
        guard let screen = NSScreen.screens.first else { return declined() }
        let panel = TourPanel(frame: .zero, content: NSView())
        panel.title = String(localized: "Install Glance")
        self.panel = panel
        let hasCamera = lay(on: screen)
        stage.vanish = hasCamera || isStill ? 0 : 1
        panel.level = pictured?(OnboardingWindowController.over) ?? OnboardingWindowController.over
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        if pictured == nil {
            AppWindows.comeForward()
            panel.makeKey()
            card.moved = { [weak self] in self?.takeClicks() }
            listen()
        }
        Task {
            if stage.vanish > 0 {
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation(NotchMotion.arrive) { stage.vanish = 0 }
                try? await Task.sleep(for: .milliseconds(200))
            }
            withAnimation(isStill ? nil : NotchMotion.arriveWide) { stage.isOpen = true }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(TourCard.motion) { card.out = true }
            say(.install)
        }
    }

    /// Over the top of the display, around where its notch is; whether that has a camera.
    @discardableResult
    private func lay(on screen: NSScreen) -> Bool {
        let resting = NotchController.resting(on: screen), size = InstallView.window
        closed = resting.size
        let view = InstallView(stage: stage, card: card, closed: resting.size, app: installer.copy) { [weak self] in self?.act($0) }
        let host = NotchHostingView(rootView: view.ignoresSafeArea())
        host.sizingOptions = []
        panel?.contentView = InstallDrops(host: host) { [weak self] in
            self?.isOver($0) == true
        } dropped: { [weak self] in
            self?.install(from: $0)
        }
        panel?.setFrame(CGRect(x: resting.centerX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height), display: true)
        return resting.camera
    }

    /// The card goes back into the notch, which closes, and goes back up on a display without a camera.
    private func leave() async {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let screens { NotificationCenter.default.removeObserver(screens) }
        withAnimation(TourCard.motion) { card.out = false }
        try? await Task.sleep(for: .milliseconds(220))
        withAnimation(NotchMotion.fold) { stage.isOpen = false }
        try? await Task.sleep(for: .milliseconds(300))
        if !isStill, NSScreen.screens.first.map(NotchController.resting)?.camera != true {
            withAnimation(.easeIn(duration: 0.24)) { stage.vanish = 1 }
            try? await Task.sleep(for: .milliseconds(260))
        }
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: Installed, or not

    private func act(_ act: InstallView.Act) {
        switch act {
        case .dragged: takeClicks()
        case .install: install(from: CGPoint(x: stage.icon.midX, y: stage.icon.midY))
        case .decline: decline()
        case .showInFinder: leaveToFinder()
        }
    }

    /// Dropped with the icon's middle at `point`.
    func install(from point: CGPoint) {
        guard !stage.isTaken, card.out else { return }
        Opening.tap()
        stage.isTaken = true
        stage.hasFailed = false
        if !isStill { stage.letGo = point }
        withAnimation(.smooth(duration: 0.25)) { stage.lit = true }
        let copying = Task.detached(priority: .userInitiated) { [work] in try work.install() }
        Task {
            try? await Task.sleep(for: .seconds(InstallFlight.time))
            let result = await copying.result
            withAnimation(.smooth(duration: 0.25)) { stage.lit = false }
            guard case .success = result else { return fail() }
            stage.isDone = true
            // Long enough for the check to be seen.
            try? await Task.sleep(for: .seconds(1.1))
            // The copy takes a moment to open: it comes up as this one goes.
            async let opening: Void = work.open()
            await leave()
            do { try await opening } catch { work.show(installer.place) }
            work.quit()
        }
    }

    private func fail() {
        stage.failures += 1
        stage.letGo = nil
        stage.hasFailed = true
        stage.isTaken = false
        say(.notInstalled)
    }

    /// Dragged to Applications there, it's opened from there: this copy is done.
    func leaveToFinder() {
        guard !stage.isTaken else { return }
        stage.isTaken = true
        Task {
            await leave()
            work.show(Installer.origin(of: installer.copy))
            work.quit()
        }
    }

    func decline() {
        guard !stage.isTaken else { return }
        stage.isTaken = true
        if pictured == nil { UserDefaults.standard.set(true, forKey: Installer.declinedKey) }
        Task {
            await leave()
            declined()
        }
    }

    // MARK: The pointer

    /// Whether the icon, dragged, is over the open notch: all of it takes it.
    func isOver(_ point: CGPoint?) -> Bool {
        let isOver = !stage.isTaken && card.out && point.map(notch.contains) == true
        if stage.lit != isOver, !stage.isTaken {
            if isOver { Opening.tap(.alignment) }
            withAnimation(.smooth(duration: 0.25)) { stage.lit = isOver }
        }
        return isOver
    }

    /// The open notch, in the window's points, from its top.
    private var notch: CGRect {
        let size = InstallView.open(from: closed)
        return CGRect(x: (InstallView.window.width - size.width) / 2, y: 0, width: size.width, height: size.height)
    }

    /// Its window is larger than what's in it: what's under the rest has the clicks made there. A drag is the
    /// window's it began in, all the way.
    private func takeClicks() {
        guard let panel, pictured == nil, NSEvent.pressedMouseButtons == 0 else { return }
        let pointer = NSEvent.mouseLocation, point = CGPoint(x: pointer.x - panel.frame.minX, y: panel.frame.maxY - pointer.y)
        let isOn = notch.contains(point) || card.frame.contains(point)
        if panel.ignoresMouseEvents == isOn { panel.ignoresMouseEvents = !isOn }
    }

    private func listen() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in MainActor.assumeIsolated { self?.takeClicks() } },
            NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
                MainActor.assumeIsolated { self?.takeClicks() }
                return event
            },
        ].compactMap { $0 }
        screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = NSScreen.screens.first.map { self?.lay(on: $0) } }
        }
    }

    /// Read out by VoiceOver.
    private func say(_ words: TourWords) {
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: "\(words.title). \(words.text)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

/// Takes Glance's own icon, dragged from its card, and nothing else.
final class InstallDrops: NSView {
    /// Whether the icon would be taken where it is, or nowhere.
    private let over: (CGPoint?) -> Bool
    private let dropped: (CGPoint) -> Void

    init(host: NSView, over: @escaping (CGPoint?) -> Bool, dropped: @escaping (CGPoint) -> Void) {
        self.over = over
        self.dropped = dropped
        super.init(frame: host.frame)
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource is TourPhotoView else { return [] }
        return over(convert(sender.draggingLocation, from: nil)) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { _ = over(nil) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard draggingUpdated(sender) == .copy, let icon = sender.draggingSource as? TourPhotoView else { return false }
        // It goes on from where it's let go, whichever part of it the pointer had.
        let pointer = sender.draggingLocation
        dropped(convert(CGPoint(x: pointer.x + icon.grip.width, y: pointer.y + icon.grip.height), from: nil))
        return true
    }
}
