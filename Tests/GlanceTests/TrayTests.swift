//
//  TrayTests.swift
//  GlanceTests
//
//  Created by Gaty on 12/10/2026.
//

import AppKit
import Foundation
import Testing

@testable import Glance

/// The tray: what it keeps of what's copied and dropped, what it never keeps, how long copies stay,
/// and that it gives back exactly what it took.
@MainActor
@Suite("Tray", .serialized)
struct TrayTests {
    /// A pasteboard of the test's own, holding what's given.
    private func pasteboard(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
        let pasteboard = NSPasteboard(name: .init("dev.vibe.Glance.tests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        fill(pasteboard)
        return pasteboard
    }

    private func tray() -> Tray {
        Tray(folder: FileManager.default.temporaryDirectory.appending(path: "GlanceTray-\(UUID().uuidString)"), pasteboard: pasteboard { _ in })
    }

    @Test("Copied text is kept as text, with its rich version")
    func text() throws {
        let board = pasteboard {
            $0.setString("Meet at eight", forType: .string)
            $0.setData(Data("{\\rtf1 Meet at eight}".utf8), forType: .rtf)
        }
        let capture = try #require(TrayCapture.make(from: board, kept: false, app: "com.apple.Notes"))
        #expect(capture.item.kind == .text)
        #expect(capture.item.text == "Meet at eight")
        #expect(capture.item.types == [NSPasteboard.PasteboardType.string.rawValue, NSPasteboard.PasteboardType.rtf.rawValue])
        #expect(capture.item.app == "com.apple.Notes")
        #expect(!capture.item.kept)
    }

    @Test("A web address on its own is a link; with words around it, text")
    func links() throws {
        let link = try #require(TrayCapture.make(from: pasteboard { $0.setString("https://www.apple.com/macos/", forType: .string) }, kept: false))
        #expect(link.item.kind == .link)
        #expect(link.item.title == "apple.com")
        let sentence = try #require(TrayCapture.make(from: pasteboard { $0.setString("see https://apple.com", forType: .string) }, kept: false))
        #expect(sentence.item.kind == .text)
        #expect(!TrayCapture.isLink("ftp://example.com"))
        #expect(!TrayCapture.isLink("apple"))
    }

    @Test("Passwords and other private copies are never kept", arguments: Array(TrayCapture.privateTypes))
    func privateCopies(type: String) {
        let board = pasteboard {
            $0.setString("hunter2", forType: .string)
            $0.setData(Data(), forType: .init(type))
        }
        #expect(TrayCapture.make(from: board, kept: false) == nil)
    }

    @Test("Nothing is kept from a password manager")
    func passwordApps() {
        let board = pasteboard { $0.setString("hunter2", forType: .string) }
        #expect(TrayCapture.make(from: board, kept: false, app: "com.apple.Passwords") == nil)
    }

    @Test("Blank text isn't kept")
    func blank() {
        #expect(TrayCapture.make(from: pasteboard { $0.setString("  \n ", forType: .string) }, kept: false) == nil)
    }

    @Test("A copied picture is kept as one, named as a screenshot is")
    func image() throws {
        let png = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
        let capture = try #require(TrayCapture.make(from: pasteboard { $0.setData(png, forType: .png) }, kept: false))
        #expect(capture.item.kind == .image)
        #expect(capture.item.files.first?.hasPrefix("Image ") == true)
        #expect(capture.item.files.first?.hasSuffix(".png") == true)
        #expect(capture.data == [png])
    }

    @Test("Copied files are kept where they are, all together")
    func files() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlanceTrayFiles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = ["One.txt", "Two.txt"].map { folder.appending(path: $0) }
        for url in urls { try Data("x".utf8).write(to: url) }
        let capture = try #require(TrayCapture.make(from: pasteboard { $0.writeObjects(urls as [NSURL]) }, kept: false))
        #expect(capture.item.kind == .files)
        #expect(capture.item.names == ["One.txt", "Two.txt"])
        #expect(capture.item.title == "2 Items")
        #expect(capture.data.isEmpty)
        let tray = tray()
        tray.add(capture)
        #expect(tray.urls(of: tray.items[0]).map(\.lastPathComponent) == ["One.txt", "Two.txt"])
    }

    @Test("Copying the same thing again brings it to the front instead of adding it twice")
    func again() throws {
        let tray = tray()
        let first = try #require(TrayCapture.make(from: pasteboard { $0.setString("one", forType: .string) }, kept: false))
        let second = try #require(TrayCapture.make(from: pasteboard { $0.setString("two", forType: .string) }, kept: false))
        let again = try #require(TrayCapture.make(from: pasteboard { $0.setString("one", forType: .string) }, kept: true))
        tray.add(first)
        tray.add(second)
        tray.add(again)
        #expect(tray.items.map(\.text) == ["one", "two"])
        #expect(tray.items[0].id == first.item.id)
        // Dropped once, it's kept, however it came the other time.
        #expect(tray.items[0].kept)
    }

    @Test("Copies go after the time chosen; what was dropped stays")
    func expiry() throws {
        let now = Date.now
        let copy = try #require(TrayCapture.make(from: pasteboard { $0.setString("copied", forType: .string) }, kept: false, now: now))
        let dropped = try #require(TrayCapture.make(from: pasteboard { $0.setString("dropped", forType: .string) }, kept: true, now: now))
        #expect(!copy.item.expired(at: now + 29 * 60, keep: .halfHour))
        #expect(copy.item.expired(at: now + 31 * 60, keep: .halfHour))
        #expect(!copy.item.expired(at: now + 7 * 3600, keep: .eightHours))
        #expect(copy.item.expired(at: now + 9 * 3600, keep: .eightHours))
        #expect(!copy.item.expired(at: now + 6 * 86400, keep: .week))
        #expect(!dropped.item.expired(at: now + 365 * 86400, keep: .halfHour))
    }

    @Test("Spotlight's choices for how long copies stay, stored by name")
    func keepChoices() {
        #expect(ClipboardKeep.allCases.map(\.title) == ["30 Minutes", "8 Hours", "7 Days"])
        #expect(ClipboardKeep.allCases.map(\.rawValue) == ["halfHour", "eightHours", "week"])
    }

    @Test("The tray is still there after a restart, and removing an item takes its copy with it once it can't come back")
    func kept() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlanceTray-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let tray = Tray(folder: folder, pasteboard: pasteboard { _ in })
        let capture = try #require(TrayCapture.make(from: pasteboard { $0.setString("kept", forType: .string) }, kept: true))
        tray.add(capture)
        let saved = tray.file(capture.item.files[0], of: capture.item)
        #expect(FileManager.default.fileExists(atPath: saved.path))
        let reopened = Tray(folder: folder, pasteboard: pasteboard { _ in })
        #expect(reopened.items == tray.items)
        reopened.remove(capture.item.id)
        #expect(reopened.items.isEmpty)
        // Kept for ⌘Z; what's left of it when the tray starts again goes.
        #expect(FileManager.default.fileExists(atPath: saved.path))
        Tray(folder: folder, pasteboard: pasteboard { _ in }).dropLeftovers()
        #expect(!FileManager.default.fileExists(atPath: saved.path))
    }

    @Test("Copying an item back gives exactly what was copied, and isn't kept again")
    func copyBack() throws {
        let target = pasteboard { _ in }
        let tray = Tray(folder: FileManager.default.temporaryDirectory.appending(path: "GlanceTray-\(UUID().uuidString)"), pasteboard: target)
        let rtf = Data("{\\rtf1 Hello}".utf8)
        let capture = try #require(
            TrayCapture.make(
                from: pasteboard {
                    $0.setString("Hello", forType: .string)
                    $0.setData(rtf, forType: .rtf)
                }, kept: false))
        tray.add(capture)
        tray.copy(tray.items[0])
        #expect(target.string(forType: .string) == "Hello")
        #expect(target.data(forType: .rtf) == rtf)
        #expect(tray.items.count == 1)
    }

    @Test("Clearing removes everything")
    func clear() throws {
        let tray = tray()
        for text in ["a", "b", "c"] {
            tray.add(try #require(TrayCapture.make(from: pasteboard { $0.setString(text, forType: .string) }, kept: text == "b")))
        }
        tray.clear()
        #expect(tray.items.isEmpty)
    }

    @Test("Files dropped together are each kept on their own, first at the front, until removed")
    func droppedFiles() throws {
        let folder = URL.cachesDirectory.appending(path: "dev.vibe.Glance.tests/GlanceTrayDrop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = ["A.txt", "B.txt"].map { folder.appending(path: $0) }
        for url in urls { try Data("x".utf8).write(to: url) }
        let tray = tray()
        #expect(tray.drop(pasteboard { $0.writeObjects(urls as [NSURL]) }))
        #expect(tray.items.map(\.title) == ["A.txt", "B.txt"])
        #expect(tray.items.allSatisfy { $0.kept })
        #expect(!tray.items[0].expired(at: .now + 365 * 86400, keep: .halfHour))
    }

    @Test("A file moved after it was kept is followed; one that's deleted goes")
    func movedFiles() async throws {
        let folder = URL.cachesDirectory.appending(path: "dev.vibe.Glance.tests/GlanceTrayMove-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appending(path: "Report.txt")
        try Data("x".utf8).write(to: original)
        let tray = tray()
        tray.drop(pasteboard { $0.writeObjects([original as NSURL]) })
        let moved = folder.appending(path: "Moved.txt")
        try FileManager.default.moveItem(at: original, to: moved)
        #expect(tray.urls(of: tray.items[0]).map(\.lastPathComponent) == ["Moved.txt"])
        // Looked for away from the main thread, which notes the folder it's in on the way.
        await tray.checkFiles()
        #expect(tray.folders[tray.items[0].id] == folder.lastPathComponent)
        #expect(tray.items[0].title == "Moved.txt")
        try FileManager.default.removeItem(at: moved)
        await tray.checkFiles()
        #expect(tray.items.isEmpty)
    }

    @Test("A file is called what Finder calls it: without its extension where Finder hides it")
    func shownNames() async throws {
        let folder = URL.cachesDirectory.appending(path: "dev.vibe.Glance.tests/GlanceTrayNames-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var hidden = folder.appending(path: "Screenshot.png"), app = URLResourceValues()
        let shown = folder.appending(path: "Photo.png")
        for file in [hidden, shown] { try Data("x".utf8).write(to: file) }
        app.hasHiddenExtension = true
        try hidden.setResourceValues(app)
        let tray = tray()
        tray.drop(pasteboard { $0.writeObjects([hidden, shown] as [NSURL]) })
        #expect(tray.items.map(\.title) == ["Screenshot", "Photo.png"])
        // The file's whole name is still known, and its kind with it.
        #expect(tray.items.map(\.names) == [["Screenshot.png"], ["Photo.png"]])
        // Changed in Finder since.
        app.hasHiddenExtension = false
        try hidden.setResourceValues(app)
        await tray.checkFiles()
        #expect(tray.items.map(\.title) == ["Screenshot.png", "Photo.png"])
    }

    @Test("Items kept before their shown names were still open, by their files' names")
    func olderItems() throws {
        let saved = """
            {"id":"\(UUID().uuidString)","added":0,"kind":"files","kept":true,"bookmarks":[],"names":["Old.png"],"types":[],"files":[],"fingerprint":"files:/Old.png"}
            """
        #expect(try JSONDecoder().decode(TrayItem.self, from: Data(saved.utf8)).title == "Old.png")
    }

    @Test("Each kind of item has the picture Finder gives it: a text's page, a web page's file, and one for each of a group's first three files")
    func pictures() async throws {
        let folder = URL.cachesDirectory.appending(path: "dev.vibe.Glance.tests/GlanceTrayPictures-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tray = tray()
        let text = try #require(TrayCapture.make(from: pasteboard { $0.setString("Dinner on Friday", forType: .string) }, kept: false))
        let link = try #require(TrayCapture.make(from: pasteboard { $0.setString("https://example.com", forType: .string) }, kept: false))
        let files = (0..<4).map { folder.appending(path: "Note \($0).txt") }
        for file in files { try Data("x".utf8).write(to: file) }
        let group = try #require(TrayCapture.make(from: pasteboard { $0.writeObjects(files as [NSURL]) }, kept: false))
        for capture in [text, link, group] { tray.add(capture) }
        #expect(text.item.types.first == NSPasteboard.PasteboardType.string.rawValue)
        for (capture, count) in [(text, 1), (link, 1), (group, 3)] {
            let pictures = await TrayThumbnails.images(for: capture.item, in: tray, side: 64)
            #expect(pictures.count == count)
            #expect(pictures.allSatisfy { $0.size == CGSize(width: 64, height: 64) })
            // Made once.
            #expect(TrayThumbnails.cached(capture.item) == pictures)
        }
        // The words are there: their page isn't the one a file of no known kind has.
        let unknown = folder.appending(path: "Unknown")
        try Data([0, 1, 2, 255]).write(to: unknown)
        let other = try #require(TrayCapture.make(from: pasteboard { $0.writeObjects([unknown as NSURL]) }, kept: false))
        let blank = await TrayThumbnails.images(for: other.item, in: tray, side: 64)
        #expect(blank.first?.tiffRepresentation != TrayThumbnails.cached(text.item)?.first?.tiffRepresentation)
    }

    @Test("A group is stacked as Finder stacks files: the front one straight and smallest, the others turned 5 to 10 degrees, one each way")
    func stack() {
        for _ in 0..<20 {
            let seed = UUID()
            let three = (0..<3).map { FileStack.place(of: $0, among: 3, seed: seed) }
            #expect(three.map(\.scale) == [0.85, 0.94, 1])
            #expect(three[0].angle == 0)
            #expect((-10 ... -5).contains(three[1].angle))
            #expect((5...10).contains(three[2].angle))
            let two = (0..<2).map { FileStack.place(of: $0, among: 2, seed: seed) }
            #expect(two.map(\.scale) == [0.85, 1])
        }
        let alone = FileStack.place(of: 0, among: 1, seed: UUID())
        #expect(alone.scale == 1 && alone.angle == 0)
    }

    @Test("The arrow keys choose the next item or the one before, and Shift a run, as in Finder")
    func arrowKeys() throws {
        let tray = tray()
        for text in ["d", "c", "b", "a"] {
            tray.add(try #require(TrayCapture.make(from: pasteboard { $0.setString(text, forType: .string) }, kept: false)))
        }
        let ids = tray.items.map(\.id)
        // With nothing chosen, → starts at the first and ← at the last.
        #expect(tray.move(by: 1) == ids[0])
        #expect(tray.selection == [ids[0]])
        tray.move(by: 1)
        #expect(tray.selection == [ids[1]])
        tray.move(by: 1, extending: true)
        tray.move(by: 1, extending: true)
        #expect(tray.selection == [ids[1], ids[2], ids[3]])
        // Past the last, it stays there.
        #expect(tray.move(by: 1) == ids[3])
        tray.deselect()
        #expect(tray.move(by: -1) == ids[3])
        // A click moves the keyboard there too.
        tray.choose(ids[1])
        #expect(tray.move(by: -1) == ids[0])
    }

    @Test("A file dropped from a temporary folder, as a screenshot from its thumbnail, is kept as a copy")
    func temporaryFile() throws {
        let original = FileManager.default.temporaryDirectory.appending(path: "Screenshot \(UUID().uuidString).png")
        try Data("png".utf8).write(to: original)
        let tray = tray()
        defer { try? FileManager.default.removeItem(at: tray.folder) }
        #expect(Tray.isTemporary(original))
        tray.drop(pasteboard { $0.writeObjects([original as NSURL]) })
        try FileManager.default.removeItem(at: original)
        let kept = try #require(tray.urls(of: tray.items[0]).first)
        #expect(kept.resolvingSymlinksInPath().path.hasPrefix(tray.folder.resolvingSymlinksInPath().path))
        #expect(try Data(contentsOf: kept) == Data("png".utf8))
        // Taken out, it's kept a while, for ⌘Z; cleared, it's gone.
        tray.remove(tray.items[0].id)
        #expect(FileManager.default.fileExists(atPath: kept.path))
        tray.clear()
        #expect(!FileManager.default.fileExists(atPath: kept.path))
    }

    @Test("Dropped text is kept until removed")
    func droppedText() {
        let tray = tray()
        #expect(tray.drop(pasteboard { $0.setString("A note", forType: .string) }))
        #expect(tray.items.first?.kind == .text)
        #expect(tray.items.first?.kept == true)
    }

    @Test("Each item says how it came in: copied, dropped, or a screenshot")
    func sources() throws {
        let copied = try #require(TrayCapture.make(from: pasteboard { $0.setString("a", forType: .string) }, kept: false))
        let dropped = try #require(TrayCapture.make(from: pasteboard { $0.setString("b", forType: .string) }, kept: true))
        #expect(copied.item.origin == .copied)
        #expect(dropped.item.origin == .dropped)
        // Kept before sources were recorded: told apart by whether they were kept.
        var old = copied.item
        old.source = nil
        #expect(old.origin == .copied)
        old.kept = true
        #expect(old.origin == .dropped)
    }

    @Test("⌘ adds an item to the chosen ones or takes it out; Shift chooses a run; a plain click, one")
    func choosing() throws {
        let tray = tray()
        for text in ["d", "c", "b", "a"] {
            tray.add(try #require(TrayCapture.make(from: pasteboard { $0.setString(text, forType: .string) }, kept: false)))
        }
        let ids = tray.items.map(\.id)
        tray.choose(ids[0], toggling: false, extending: false)
        tray.choose(ids[2], toggling: true, extending: false)
        #expect(tray.selection == [ids[0], ids[2]])
        tray.choose(ids[2], toggling: true, extending: false)
        #expect(tray.selection == [ids[0]])
        // Shift runs from the item last clicked, as in Finder.
        tray.choose(ids[0], toggling: false, extending: false)
        tray.choose(ids[3], toggling: false, extending: true)
        #expect(tray.selection == Set(ids))
        #expect(tray.targets(of: tray.items[1]).map(\.text) == ["a", "b", "c", "d"])
        tray.choose(ids[1], toggling: false, extending: false)
        #expect(tray.targets(of: tray.items[3]).map(\.text) == ["d"])
        tray.remove(Set([ids[1]]))
        #expect(tray.selection.isEmpty)
    }

    @Test("Several items copy together, and share as files, links and text")
    func several() throws {
        let target = pasteboard { _ in }
        let tray = Tray(folder: FileManager.default.temporaryDirectory.appending(path: "GlanceTray-\(UUID().uuidString)"), pasteboard: target)
        for text in ["https://apple.com", "Hello"] {
            tray.add(try #require(TrayCapture.make(from: pasteboard { $0.setString(text, forType: .string) }, kept: false)))
        }
        tray.copy(tray.items)
        #expect(target.pasteboardItems?.count == 2)
        let shared = tray.shareable(tray.items)
        #expect(shared.first as? String == "Hello")
        #expect((shared.last as? URL)?.host() == "apple.com")
    }

    @Test("Drags it can take: files, pictures, links and text")
    func accepts() {
        #expect(Tray.accepts(pasteboard { $0.setString("words", forType: .string) }))
        #expect(!Tray.accepts(pasteboard { $0.setData(Data([1]), forType: .init("com.example.private")) }))
    }

    @Test("What's taken out comes back with ⌘Z, where it was, chosen")
    func undo() throws {
        let tray = tray()
        for text in ["d", "c", "b", "a"] {
            tray.add(try #require(TrayCapture.make(from: pasteboard { $0.setString(text, forType: .string) }, kept: false)))
        }
        let before = tray.items.map(\.id)
        tray.remove([before[1], before[2]])
        #expect(tray.items.map(\.id) == [before[0], before[3]])
        #expect(Set(tray.undoRemove()) == [before[1], before[2]])
        #expect(tray.items.map(\.id) == before)
        #expect(tray.selection == [before[1], before[2]])
        // Nothing more to bring back.
        #expect(tray.undoRemove().isEmpty)
    }

    @Test("Copies wait while the pointer is on the tray, and join once it leaves; drops join at once")
    func holding() throws {
        let tray = tray()
        let notch = NSObject()
        tray.hold(true, for: notch)
        tray.add(try #require(TrayCapture.make(from: pasteboard { $0.setString("copied", forType: .string) }, kept: false)))
        #expect(tray.items.isEmpty)
        #expect(tray.drop(pasteboard { $0.setString("dropped", forType: .string) }))
        #expect(tray.items.map(\.text) == ["dropped"])
        tray.hold(false, for: notch)
        #expect(tray.items.map(\.text) == ["copied", "dropped"])
    }

    @Test("A link is named by its site, and on a second line, where on the site it goes")
    func linkNames() throws {
        let page = try #require(TrayCapture.make(from: pasteboard { $0.setString("https://github.com/imgaty/Glance/", forType: .string) }, kept: false))
        #expect(TrayItemPicture.title(of: page.item) == "github.com\nimgaty/Glance")
        let home = try #require(TrayCapture.make(from: pasteboard { $0.setString("https://www.apple.com/", forType: .string) }, kept: false))
        #expect(TrayItemPicture.title(of: home.item) == "apple.com")
    }

    @Test("The shelf scrolls only as far as its last tile")
    func shelf() {
        // As tall as its names need.
        #expect(!Shelf.wraps("Big Sur.jpg"))
        #expect(Shelf.wraps("Dinner on Friday at eight, booked by the window"))
        #expect(Shelf.rowHeight(wrapping: false) == Shelf.rowHeight(wrapping: true) - Shelf.secondLine)
        #expect(Shelf.width(count: 0) == 0)
        #expect(Shelf.width(count: 2) == Shelf.tile.width * 2 + Shelf.spacing + Shelf.inset * 2)
        #expect(Shelf.reach(count: 2, in: 400) == 0)
        #expect(Shelf.reach(count: 10, in: 400) == Shelf.width(count: 10) - 400)
    }
}
