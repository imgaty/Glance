//
//  MenuTitlesTests.swift
//  GlanceTests
//
//  Created by Gaty on 27/12/2026.
//

import AppKit
import Testing

@testable import Glance

/// The app's titles in the menu bar keep clear of the closed notch, as macOS has them keep clear of its own island.
@Suite("The menu bar's titles beside the notch")
@MainActor
struct MenuTitlesTests {
    /// The camera of a 14-inch MacBook Pro.
    static let camera: ClosedRange<CGFloat> = 663.5...848.5

    /// Titles so wide, 21 points apart, from where macOS begins them; those after the camera 20 points after it.
    static func titles(_ widths: [CGFloat], after: [CGFloat] = []) -> [ClosedRange<CGFloat>] {
        func row(from start: CGFloat, _ widths: [CGFloat]) -> [ClosedRange<CGFloat>] {
            var x = start
            return widths.map { width in
                defer { x += width + 21 }
                return x...x + width
            }
        }
        return row(from: 20.5, widths) + row(from: camera.upperBound + 20, after)
    }

    /// Xcode's, whose last three before the camera come close to it.
    static let long = titles([8.5, 40, 21, 23, 30, 25, 54, 36, 48, 39.5, 55], after: [49.5, 27.5])

    static func shifts(_ titles: [ClosedRange<CGFloat>], left: CGFloat, right: CGFloat, end: CGFloat = 1240) -> [CGFloat] {
        MenuTitleLayout.shifts(of: titles, camera: camera, bare: camera, notch: camera.lowerBound - left...camera.upperBound + right, end: end)
    }

    /// Where they're shown, moved so far.
    static func shown(_ titles: [ClosedRange<CGFloat>], _ shifts: [CGFloat]) -> [ClosedRange<CGFloat>] {
        zip(titles, shifts).map { $0.lowerBound + $1...$0.upperBound + $1 }
    }

    // MARK: Where they go

    @Test("With nothing in the notch, or too few titles to reach it, they stay where macOS has them")
    func still() {
        #expect(Self.shifts(Self.long, left: 0, right: 0).allSatisfy { $0 == 0 })
        #expect(Self.shifts(Self.titles([8.5, 45, 20, 22, 28]), left: 60, right: 60).allSatisfy { $0 == 0 })
        #expect(Self.shifts([20...29], left: 200, right: 200) == [0])
        #expect(Self.shifts([], left: 200, right: 200).isEmpty)
    }

    @Test("They close up evenly to stay 20 points clear of the notch, the first in its place, and those after it go along with it")
    func closer() {
        let shifts = Self.shifts(Self.long, left: 40, right: 75), shown = Self.shown(Self.long, shifts)
        #expect(shifts[0] == 0)
        let gaps = zip(shown.prefix(11), shown.prefix(11).dropFirst()).map { $1.lowerBound - $0.upperBound }
        #expect(Set(gaps).count == 1 && gaps[0] < 21 && gaps[0] >= MenuTitleLayout.least + MenuTitleLayout.bearings)
        #expect(shown[10].upperBound <= Self.camera.lowerBound - 40 - 20)
        #expect(shown[11].lowerBound == Self.camera.upperBound + 75 + 20)
        #expect(shown[12].lowerBound > shown[11].upperBound)
    }

    @Test("Closer than 14 points they don't go: one with no room left goes after the notch, the rest after it")
    func across() {
        let shifts = Self.shifts(Self.long, left: 100, right: 130), shown = Self.shown(Self.long, shifts)
        #expect(shown[9].upperBound <= Self.camera.lowerBound - 100 - 20)
        #expect(shown[10].lowerBound == Self.camera.upperBound + 130 + 20)
        #expect(shown[11].lowerBound > shown[10].upperBound && shown[12].lowerBound > shown[11].upperBound)
        for (one, next) in zip(shown, shown.dropFirst()) { #expect(next.lowerBound - one.upperBound >= MenuTitleLayout.least) }
    }

    @Test("With no room for it before the status items, none changes sides, and none is put over them")
    func noRoom() {
        let end: CGFloat = 1120, shifts = Self.shifts(Self.long, left: 100, right: 130, end: end), shown = Self.shown(Self.long, shifts)
        #expect(shown[10].upperBound < Self.camera.lowerBound)
        #expect(shown[12].upperBound <= end - MenuTitleLayout.least)
        for (one, next) in zip(shown.prefix(11), shown.prefix(11).dropFirst()) { #expect(next.lowerBound - one.upperBound >= MenuTitleLayout.least) }
        // None already past where there's room is brought back over the notch.
        #expect(Self.shifts(Self.long, left: 100, right: 130, end: 900).suffix(2).allSatisfy { $0 == 0 })
    }

    @Test("Whatever the notch's size, no title's shown over another, nor nearer to the notch than 20 points while there's room")
    func anySize() {
        for size in stride(from: CGFloat(0), through: 240, by: 2) {
            let shown = Self.shown(Self.long, Self.shifts(Self.long, left: size, right: size))
            for (one, next) in zip(shown, shown.dropFirst()) { #expect(next.lowerBound - one.upperBound >= MenuTitleLayout.least, "\(size)") }
            #expect((shown.last?.upperBound ?? .infinity) <= 1240 - MenuTitleLayout.least, "\(size)")
            // Up to here the two last before the camera go after the notch, and there's room for both.
            guard size <= 140 else { continue }
            #expect(shown.allSatisfy { $0.upperBound <= Self.camera.lowerBound - size - 20 || $0.lowerBound >= Self.camera.upperBound + size + 20 }, "\(size)")
        }
    }

    @Test("Where there's no camera, those macOS has under the notch go after it")
    func noCamera() {
        var x: CGFloat = 20.5
        let titles = (0..<14).map { _ -> ClosedRange<CGFloat> in
            defer { x += 61 }
            return x...x + 40
        }
        let bare: ClosedRange<CGFloat> = 565...715
        func shown(_ notch: ClosedRange<CGFloat>) -> [ClosedRange<CGFloat>] {
            Self.shown(titles, MenuTitleLayout.shifts(of: titles, camera: nil, bare: bare, notch: notch, end: 1200))
        }
        let resting = shown(bare)
        #expect(resting.first { $0.lowerBound > 565 }?.lowerBound == 735)
        #expect(resting.filter { $0.upperBound < 565 } == titles.filter { $0.upperBound <= 545 })
        let playing = shown(505...775)
        #expect(playing.allSatisfy { !$0.overlaps(485.5...794.5) })
        #expect(playing.first { $0.lowerBound > 565 }?.lowerBound == 795)
    }

    // MARK: Finding them

    /// A menu bar with bars for titles, and round status items; `dim` as on a display that's not in use, on a
    /// `ground` of its own or none.
    static func still(
        _ titles: [ClosedRange<CGFloat>], width: CGFloat = 1512, items: CGFloat? = 1250, dim: Bool = false, ground: CGFloat = 0, flipped: Bool = false
    ) throws -> MenuBarStill.Pixels {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB)), scale: CGFloat = 2, tall: CGFloat = 33
        let context = try #require(
            CGContext(
                data: nil, width: Int(width * scale), height: Int(tall * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if flipped {
            context.translateBy(x: width * scale, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        context.scaleBy(x: scale, y: scale)
        if ground > 0 {
            context.setFillColor(CGColor(gray: 0, alpha: ground))
            context.fill(CGRect(x: 0, y: 0, width: width, height: tall))
        }
        context.setFillColor(CGColor(gray: 1, alpha: dim ? 0.3 : 0.9))
        for title in titles {
            // Two words of it, as in Show Reader View.
            let width = title.upperBound - title.lowerBound
            if width > 40 {
                context.fill(CGRect(x: title.lowerBound, y: 11, width: width / 2 - 2, height: 11))
                context.fill(CGRect(x: title.lowerBound + width / 2 + 2, y: 11, width: width / 2 - 2, height: 11))
            } else {
                context.fill(CGRect(x: title.lowerBound, y: 11, width: width, height: 11))
            }
        }
        if let items { for x in stride(from: items, to: width - 30, by: 38) { context.fillEllipse(in: CGRect(x: x, y: 9, width: 18, height: 15)) } }
        let image = try #require(context.makeImage())
        return try #require(MenuBarStill.Pixels(image, colors: space))
    }

    @Test("They're found in a still of the menu bar, either side of the camera, lit or dim, on nothing or on a background")
    func found() throws {
        for dim in [false, true] {
            for ground: CGFloat in [0, 0.4] {
                let picture = try #require(MenuTitlePicture(Self.still(Self.long, dim: dim, ground: ground), scale: 2, camera: Self.camera), "\(dim) \(ground)")
                #expect(picture.titles.map(\.place) == Self.long)
                #expect(picture.end == 1250)
                #expect(picture.rows == 22..<44)
                // Whole in the middle, nothing round it.
                let title = picture.titles[1], middle = title.height / 2 * title.width
                #expect(title.ink[middle + 6] == 255 && title.ink[0] == 0 && title.ink[middle] == 0)
            }
        }
    }

    @Test("What isn't one of them is left out: the status items, and a pill in the middle of nowhere")
    func leftOut() throws {
        let few = Self.titles([8.5, 45, 20])
        let picture = try #require(MenuTitlePicture(Self.still(few + [700...760], items: 1250), scale: 2, camera: Self.camera))
        #expect(picture.titles.map(\.place) == few && picture.end == 700)
        #expect(try MenuTitlePicture(Self.still([]), scale: 2, camera: Self.camera) == nil)
        #expect(try MenuTitlePicture(Self.still([], items: nil), scale: 2, camera: Self.camera) == nil)
    }

    @Test("Where they run on into the status items, only those before the camera are told, and have no room after it")
    func crowded() throws {
        let picture = try #require(MenuTitlePicture(Self.still(Self.long, items: 988), scale: 2, camera: Self.camera))
        #expect(picture.titles.count == 11 && picture.end == Self.camera.upperBound)
        #expect(try MenuTitlePicture(Self.still(Self.titles([8.5, 45, 20]), items: 140), scale: 2, camera: nil) == nil)
    }

    @Test("Read from the right, they mirror")
    func rightToLeft() throws {
        let picture = try #require(MenuTitlePicture(Self.still(Self.long, flipped: true), scale: 2, camera: Self.camera, rightToLeft: true))
        #expect(picture.titles.map(\.place) == Self.long.map { 1512 - $0.upperBound...1512 - $0.lowerBound })
        let shifts = picture.shifts(camera: Self.camera, bare: Self.camera, notch: Self.camera.lowerBound - 75...Self.camera.upperBound + 40)
        #expect(shifts == Self.shifts(Self.long, left: 40, right: 75, end: 1250).map { -$0 })
    }

    @Test("The same titles are known again on a display that isn't in use, and others aren't taken for them")
    func same() throws {
        let one = try #require(MenuTitlePicture(Self.still(Self.long), scale: 2, camera: Self.camera))
        #expect(try one.isSame(as: #require(MenuTitlePicture(Self.still(Self.long, dim: true), scale: 2, camera: Self.camera))))
        #expect(try !one.isSame(as: #require(MenuTitlePicture(Self.still(Self.titles([8.5, 45, 20])), scale: 2, camera: Self.camera))))
    }

    // MARK: Showing them

    @Test("Each is taken from its place before another's shown there")
    func order() {
        let places = Self.long, away = places.map { _ in CGFloat(0) }
        let shifts = Self.shifts(places, left: 100, right: 130)
        // Those going right first, the last of them before the rest, then those going left, the first of them first.
        #expect(MenuTitleStage.order(from: away, to: shifts, places: places) == [12, 11, 10, 1, 2, 3, 4, 5, 6, 7, 8, 9])
        #expect(MenuTitleStage.order(from: shifts, to: away, places: places) == [12, 11, 10, 1, 2, 3, 4, 5, 6, 7, 8, 9])
        #expect(MenuTitleStage.order(from: away, to: away, places: places).isEmpty)
    }

    @Test("The own places of those next to each other are filled together, but not across the camera")
    func parts() {
        #expect(MenuTitleStage.parts(of: [110...131, 50...90, 554...610, 868...918]) == [50...131, 554...610, 868...918])
        #expect(MenuTitleStage.parts(of: []).isEmpty)
    }

    @Test("Its layers are as narrow as they can be, and no title that stays has any")
    func layers() throws {
        let picture = try #require(MenuTitlePicture(Self.still(Self.long), scale: 2, camera: Self.camera))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB)), home = picture.titles.map { _ in CGFloat(0) }
        let shifts = picture.shifts(camera: Self.camera, bare: Self.camera, notch: 623.5...923.5)
        let stage = try #require(MenuTitleStage(picture, from: home, to: shifts, colors: space))
        // One each for the twelve that move, and two more each side of the camera.
        #expect(stage.layer.sublayers?.count == 16)
        let resting = try #require(MenuTitleStage(picture, from: shifts, to: shifts, colors: space)), layers = try #require(resting.layer.sublayers)
        #expect(resting.shifts == shifts && layers.count == 16)
        // Their own places are filled whole, under the notch too.
        for title in picture.titles.dropFirst() {
            #expect(layers.suffix(4).filter { $0.frame.minX <= title.place.lowerBound && $0.frame.maxX >= title.place.upperBound }.count == 2)
        }
        #expect(layers.allSatisfy { $0.frame.width < 640 })
    }

    // MARK: Desktops

    @Test("Each desktop of a display has its own, and a full-screen app has none")
    func desktops() {
        func space(_ id: Int, _ kind: Int = 0) -> [String: Any] { ["id64": NSNumber(value: id), "type": kind] }
        func display(_ id: String, _ current: [String: Any], _ spaces: [[String: Any]]) -> [String: Any] {
            ["Display Identifier": id, "Current Space": current, "Spaces": spaces]
        }
        let displays = [display("A", space(1), [space(1), space(9, 4), space(5)]), display("B", space(9, 4), [space(3), space(9, 4)])]
        #expect(NotchSpace.desktops(of: "A", among: displays) == (1, [1, 5]))
        #expect(NotchSpace.desktops(of: "B", among: displays) == (nil, [3]))
        #expect(NotchSpace.desktops(of: "C", among: displays) == (nil, []))
        // One set for all displays.
        #expect(NotchSpace.desktops(of: "C", among: [display("Main", space(3), [space(3)])]) == (3, [3]))
    }

    @Test("A menu bar is as wide as its display and at its top, unlike what else there is at its level")
    func menuBars() {
        let display = CGRect(x: -1512, y: 458, width: 1512, height: 982)
        func isMenuBar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, level: Int = 24) -> Bool {
            MenuBarStill.isMenuBar(BannerCover.Shown(id: 1, app: 1, level: level, frame: CGRect(x: x, y: y, width: width, height: height)), of: display)
        }
        #expect(isMenuBar(-1512, 458, 1512, 33))
        // Another display's, a hidden one, one as tall as the display, and the notch.
        #expect(!isMenuBar(0, 0, 2304, 30) && !isMenuBar(-1512, 396, 1512, 33) && !isMenuBar(-1512, 458, 1512, 982) && !isMenuBar(-1512, 458, 1512, 33, level: 27))
    }

    // MARK: Used

    @Test("The pointer's at the menu bar once it's there, or a moment before, by where it's going")
    func arrival() {
        let bar = CGRect(x: 0, y: 950, width: 1512, height: 40)
        #expect(MenuTitles.arrival(at: bar, CGPoint(x: 200, y: 960), from: nil, after: 0) == 200)
        #expect(MenuTitles.arrival(at: bar, CGPoint(x: 200, y: 800), from: nil, after: 0) == nil)
        // 3000 points a second straight up, 100 to go: 33 ms.
        #expect(MenuTitles.arrival(at: bar, CGPoint(x: 200, y: 850), from: CGPoint(x: 200, y: 826), after: 0.008) == 200)
        // At a slant, where it comes in.
        let slant = MenuTitles.arrival(at: bar, CGPoint(x: 200, y: 850), from: CGPoint(x: 190, y: 830), after: 0.008)
        #expect(slant.map { abs($0 - 250) < 0.01 } == true)
        // Too slow, going down, or an old move.
        #expect(MenuTitles.arrival(at: bar, CGPoint(x: 200, y: 850), from: CGPoint(x: 200, y: 848), after: 0.008) == nil)
        #expect(MenuTitles.arrival(at: bar, CGPoint(x: 200, y: 850), from: CGPoint(x: 200, y: 900), after: 0.008) == nil)
        #expect(MenuTitles.arrival(at: bar, CGPoint(x: 200, y: 850), from: CGPoint(x: 200, y: 400), after: 0.5) == nil)
    }

    @Test("A menu hanging from the display's menu bar is one of the titles' own, and one opened elsewhere isn't")
    func menus() {
        let display = CGRect(x: -1512, y: 458, width: 1512, height: 982)
        func menu(_ x: CGFloat, _ y: CGFloat, level: Int = 101) -> [BannerCover.Shown] {
            [BannerCover.Shown(id: 1, app: 1, level: level, frame: CGRect(x: x, y: y, width: 240, height: 400))]
        }
        #expect(MenuTitles.isMenuOpen(on: display, among: menu(-1460, 491)))
        #expect(!MenuTitles.isMenuOpen(on: display, among: menu(-1460, 800)))
        #expect(!MenuTitles.isMenuOpen(on: display, among: menu(200, 30)))
        #expect(!MenuTitles.isMenuOpen(on: display, among: menu(-1460, 491, level: 25)))
    }

    // MARK: What they keep clear of

    static func model() -> NotchModel { NotchModel(closedSize: CGSize(width: 185, height: 32), layout: .top, hasCamera: true) }
    static let alert = NotchAlert(kind: .lowBattery, content: .lowBattery(percent: 10), spoken: "Low battery")

    @Test("The space is the closed notch's with what's going on, and stays as it is while something's announced or open")
    func reach() {
        let model = Self.model()
        #expect(model.reach == (92.5, 92.5, 92.5))
        model.activity = true
        let playing = model.reach
        #expect(playing.leading == model.metrics(for: .closed).bodyWidth / 2 && playing.leading > 92.5)
        #expect(playing.trailing == playing.leading && playing.detached == playing.leading)
        model.pop = true
        #expect(model.wing > playing.leading - 92.5 && model.reach == playing)
        model.pop = false
        model.alert = Self.alert
        #expect(model.reach == playing)
        model.alert = nil
        model.state = .open
        #expect(model.reach == playing)
        model.state = .peek
        #expect(model.reach == playing)
        model.collapsed = true
        #expect(model.reach == (92.5, 92.5, 92.5))
    }

    @Test("Another activity beside the notch takes room of its own")
    func besideNotch() {
        let model = Self.model()
        model.activity = true
        model.timer = .running(until: .now + 300, total: 300)
        let metrics = model.metrics(for: .closed), reach = model.reach
        #expect(model.detached != nil)
        #expect(abs(reach.trailing - (metrics.bodyWidth / 2 - metrics.fold)) < 0.01)
        #expect(abs(reach.detached - reach.trailing - 32 * (1 + IslandBubble.gap)) < 0.01)
        model.alert = Self.alert
        #expect(model.detached == nil && model.reach == reach)
    }

    @Test("With the pointer up at a title that's under it, the notch draws in, but for what's announced")
    func drawnIn() {
        let model = Self.model()
        model.activity = true
        let playing = model.reach
        model.titlesInUse = true
        #expect(model.wing == 0 && model.folded && model.reach == playing)
        model.alert = Self.alert
        #expect(!model.folded)
        model.alert = nil
        model.state = .open
        #expect(!model.folded)
    }
}
