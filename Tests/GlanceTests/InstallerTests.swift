//
//  InstallerTests.swift
//  GlanceTests
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import SwiftUI
import Testing

@testable import Glance

/// Glance opened from where it was downloaded: whether it asks to be installed, and how it goes to Applications.
/// Made-up copies, in a folder of their own.
@MainActor
@Suite("Installing Glance", .serialized)
struct InstallerTests {
    private static let id = "local.tests.installed"

    /// Downloads and Applications, in a folder that goes with them.
    private final class Mac {
        let root = FileManager.default.temporaryDirectory.appending(path: "Installer \(UUID().uuidString)", directoryHint: .isDirectory)
        var downloads: URL { root.appending(path: "Downloads", directoryHint: .isDirectory) }
        var applications: URL { root.appending(path: "Applications", directoryHint: .isDirectory) }

        init() throws {
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
        }
        deinit {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appending(path: "Applications").path)
            try? FileManager.default.removeItem(at: root)
        }

        /// An app with a helper in it, a link as frameworks have, and the mark macOS puts on a download.
        @discardableResult
        func app(_ name: String = "Glance.app", in folder: URL, id: String = InstallerTests.id, build: String = "7", source: String? = nil) throws -> URL {
            let app = folder.appending(path: name, directoryHint: .isDirectory), helpers = app.appending(path: "Contents/Helpers")
            try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
            var info = ["CFBundleIdentifier": id, "CFBundleVersion": build, "CFBundlePackageType": "APPL"]
            info["GlanceSourceDirectory"] = source
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
            try Data("helper \(build)".utf8).write(to: helpers.appending(path: "tool"))
            try FileManager.default.createSymbolicLink(atPath: helpers.appending(path: "current").path, withDestinationPath: "tool")
            for path in [app.path, helpers.appending(path: "tool").path] {
                let mark = Array("0083;676a0000;Safari;".utf8)
                #expect(setxattr(path, "com.apple.quarantine", mark, mark.count, 0, 0) == 0)
            }
            return app
        }

        func names(in folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
    }

    private func isMarked(_ url: URL) -> Bool { getxattr(url.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) >= 0 }

    // MARK: Whether to ask

    @Test("In an Applications folder, on any disk, or a folder in one, it's installed")
    func installed() {
        for path in ["/Applications/Glance.app", "/Users/me/Applications/Glance.app", "/Applications/Utilities/Glance.app", "/Volumes/Disk/Applications/Glance.app"] {
            #expect(Installer.isInstalled(URL(filePath: path)), "\(path)")
        }
        for path in ["/Users/me/Downloads/Glance.app", "/Users/me/Desktop/Glance.app", "/private/var/folders/a/T/AppTranslocation/B/d/Glance.app"] {
            #expect(!Installer.isInstalled(URL(filePath: path)), "\(path)")
        }
    }

    @Test("Only a downloaded copy asks: not one in Applications, one built here, or one just installed")
    func asks() throws {
        let mac = try Mac()
        func needed(_ app: URL, _ arguments: [String] = []) throws -> Installer? {
            Installer.needed(try #require(Bundle(url: app)), arguments: arguments, in: mac.applications)
        }
        let downloaded = try mac.app(in: mac.downloads)
        let installer = try #require(try needed(downloaded))
        #expect(installer.copy.standardizedFileURL == downloaded.standardizedFileURL)
        #expect(installer.place.path == mac.applications.appending(path: "Glance.app").path)
        #expect(try needed(downloaded, [Installer.argument]) == nil)
        #expect(try needed(try mac.app("Built.app", in: mac.downloads, source: "/Users/me/Glance")) == nil)
        #expect(try needed(try mac.app(in: mac.applications)) == nil)
        // Not an app: run from Xcode, or these tests.
        #expect(Installer.needed(in: mac.applications) == nil)
    }

    @Test("With this version there, or a later one, that's the one to open")
    func thereAlready() throws {
        let mac = try Mac()
        let installer = Installer(copy: try mac.app(in: mac.downloads, build: "7"), place: mac.applications.appending(path: "Glance.app"))
        #expect(!installer.isThere)
        for (build, isThere) in [("6", false), ("7", true), ("12", true)] {
            try? FileManager.default.removeItem(at: installer.place)
            try mac.app(in: mac.applications, build: build)
            #expect(installer.isThere == isThere, "\(build)")
        }
    }

    // MARK: Going there

    @Test("It's copied whole, without the mark of a download, and the downloaded one stays")
    func copies() throws {
        let mac = try Mac(), app = try mac.app(in: mac.downloads)
        let installer = Installer(copy: app, place: Installer.place(for: Self.id, in: mac.applications))
        try installer.install()
        let tool = installer.place.appending(path: "Contents/Helpers/tool"), link = installer.place.appending(path: "Contents/Helpers/current")
        #expect(try String(contentsOf: tool, encoding: .utf8) == "helper 7")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "tool")
        #expect(!isMarked(installer.place) && !isMarked(tool))
        #expect(isMarked(app))
        #expect(mac.names(in: mac.applications) == ["Glance.app"])
        #expect(installer.isThere)
    }

    @Test("It takes the place of an older one, with nothing of that left")
    func replaces() throws {
        let mac = try Mac(), old = try mac.app(in: mac.applications, build: "6")
        try Data().write(to: old.appending(path: "Contents/Helpers/gone"))
        let installer = Installer(copy: try mac.app(in: mac.downloads, build: "7"), place: Installer.place(for: Self.id, in: mac.applications))
        #expect(installer.place.path == old.path)
        try installer.install()
        #expect(mac.names(in: installer.place.appending(path: "Contents/Helpers")) == ["current", "tool"])
        #expect(!isMarked(installer.place))
        #expect(mac.names(in: mac.applications) == ["Glance.app"])
    }

    @Test("Another app called Glance is left alone, and it goes beside it")
    func besideAnother() throws {
        let mac = try Mac(), other = try mac.app(in: mac.applications, id: "com.example.glance", build: "99")
        let place = Installer.place(for: Self.id, in: mac.applications)
        #expect(place.lastPathComponent == "Glance 2.app")
        let installer = Installer(copy: try mac.app(in: mac.downloads), place: place)
        #expect(!installer.isThere)
        try installer.install()
        #expect(try String(contentsOf: other.appending(path: "Contents/Helpers/tool"), encoding: .utf8) == "helper 99")
        // Its own from then on.
        #expect(Installer.place(for: Self.id, in: mac.applications).path == place.path)
    }

    @Test("Where nothing can be written, it says so and leaves nothing behind")
    func refused() throws {
        let mac = try Mac()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: mac.applications.path)
        let installer = Installer(copy: try mac.app(in: mac.downloads), place: mac.applications.appending(path: "Glance.app"))
        #expect(throws: (any Error).self) { try installer.install() }
        #expect(mac.names(in: mac.applications).isEmpty)
    }

    // MARK: On screen

    @Test("The notch opens as large as the tray does for something dragged")
    func asLargeAsTheTray() {
        for closed in [CGSize(width: 185, height: 32), CGSize(width: 200, height: 38), CGSize(width: 180, height: 24)] {
            let model = NotchModel(closedSize: closed, layout: .top, hasCamera: true)
            model.dropping = true
            #expect(InstallView.open(from: closed) == CGSize(width: model.trayWidth, height: model.trayHeight), "\(closed)")
        }
    }

    /// What was done, in order, and the window behind the desktop.
    @MainActor
    private final class Screen {
        var done: [String] = []
        private(set) var controller: InstallWindowController!

        init(installs: Bool = true) {
            let installer = Installer(copy: URL(filePath: "/Downloads/Glance.app"), place: URL(filePath: "/Applications/Glance.app"))
            var work = InstallWindowController.Work(installer)
            work.install = { if !installs { throw CocoaError(.fileWriteNoPermission) } }
            work.open = { [weak self] in self?.done.append("open") }
            work.quit = { [weak self] in self?.done.append("quit") }
            work.show = { [weak self] in self?.done.append("show \($0.path)") }
            controller = InstallWindowController(installer, work: work) { _ in
                NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 2)
            } declined: { [weak self] in
                self?.done.append("declined")
            }
        }

        var drops: InstallDrops? { controller.panel?.contentView as? InstallDrops }
        var middle: CGFloat { InstallView.window.width / 2 }

        func opened() async throws {
            _ = NSApplication.shared
            controller.show()
            try await settle("The card is out") { controller.card.out && controller.card.frame.height > 0 && controller.stage.folder.width > 0 }
        }
    }

    @Test("Dragged onto the open notch, it's installed, opened from there, and this copy quits")
    func dropped() async throws {
        let screen = Screen()
        try await screen.opened()
        let stage = screen.controller.stage, drops = try #require(screen.drops)
        let icon = TourPhotoView(file: URL(filePath: "/Downloads/Glance.app"), picture: nil, isIcon: true) {}
        // On its card it's nowhere yet; on the notch, the place lights up; and off it, it's dark again.
        let card = Drag(icon, at: CGPoint(x: screen.middle, y: screen.controller.card.frame.midY), in: drops)
        let notch = Drag(icon, at: CGPoint(x: screen.middle, y: 90), in: drops)
        #expect(drops.draggingEntered(card) == [] && !stage.lit)
        #expect(drops.draggingUpdated(notch) == .copy && stage.lit)
        #expect(drops.draggingUpdated(card) == [] && !stage.lit)
        #expect(!drops.performDragOperation(card) && screen.done.isEmpty)
        _ = drops.draggingUpdated(notch)
        #expect(drops.performDragOperation(notch))
        #expect(stage.isTaken && stage.lit && stage.letGo != nil)
        // It goes on from where its picture was, held by its middle.
        let start = try #require(stage.letGo)
        #expect(abs(start.x - screen.middle) < 0.5 && abs(start.y - 90) < 0.5)
        try await settle("The check is there") { stage.isDone }
        // Not twice.
        #expect(!drops.performDragOperation(notch))
        try await settle("It quits") { screen.done.contains("quit") }
        #expect(screen.done == ["open", "quit"])
        #expect(screen.controller.panel == nil)
    }

    @Test("Another app's file isn't taken")
    func onlyItsOwn() async throws {
        let screen = Screen()
        try await screen.opened()
        let drops = try #require(screen.drops), file = Drag(nil, at: CGPoint(x: screen.middle, y: 90), in: drops)
        #expect(drops.draggingEntered(file) == [] && !screen.controller.stage.lit)
        #expect(!drops.performDragOperation(file))
        #expect(screen.done.isEmpty)
        screen.controller.panel?.orderOut(nil)
    }

    @Test("Should it not get there, it's asked for again, with the way to do it in the Finder")
    func fails() async throws {
        let screen = Screen(installs: false)
        try await screen.opened()
        let stage = screen.controller.stage
        screen.controller.install(from: .zero)
        try await settle("It says so") { stage.hasFailed }
        #expect(!stage.isTaken && !stage.isDone && !stage.lit && stage.letGo == nil)
        #expect(screen.done.isEmpty)
        screen.controller.leaveToFinder()
        try await settle("It quits") { screen.done.contains("quit") }
        #expect(screen.done == ["show /Downloads/Glance.app", "quit"])
    }

    @Test("Not Now leaves it where it is, and Glance goes on opening")
    func declined() async throws {
        let screen = Screen()
        try await screen.opened()
        screen.controller.decline()
        // Neither twice, nor installed on its way out.
        screen.controller.decline()
        screen.controller.install(from: .zero)
        try await settle("It's gone") { !screen.done.isEmpty }
        #expect(screen.done == ["declined"])
        #expect(screen.controller.panel == nil)
    }

    @Test("Return installs it and Escape is Not Now")
    func keys() async throws {
        for (key, code, end) in [("\r", UInt16(36), ["open", "quit"]), ("\u{1B}", 53, ["declined"])] {
            let screen = Screen()
            try await screen.opened()
            let panel = try #require(screen.controller.panel)
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)
                panel.sendEvent(try #require(event))
            }
            try await settle("It's done") { screen.done.last == end.last }
            #expect(screen.done == end)
        }
    }

    @Test("Its words and buttons fit beside the icon")
    func fits() {
        for words in [TourWords.install, .notInstalled] {
            #expect(TourText.height(of: words, width: InstallView.width - InstallView.side - TourCard.room * 3) <= InstallView.side - 24)
        }
    }
}

/// Something dragged, as AppKit tells a view of it: Glance's icon, or, with no source, a file from another app.
final class Drag: NSObject, NSDraggingInfo {
    private let source: Any?
    let draggingLocation: NSPoint
    let draggingDestinationWindow: NSWindow?

    /// `point` in the view's own points, from its top.
    @MainActor
    init(_ source: Any?, at point: CGPoint, in view: NSView) {
        self.source = source
        draggingLocation = view.convert(point, to: nil)
        draggingDestinationWindow = view.window
    }

    var draggingSource: Any? { source }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImage: NSImage? { nil }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggingPasteboard: NSPasteboard { NSPasteboard(name: .init("dev.vibe.Glance.tests.install")) }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    func resetSpringLoading() {}
}
