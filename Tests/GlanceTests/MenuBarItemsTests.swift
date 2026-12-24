import AppKit
import Testing

@testable import Glance

/// The pictured menu bar, put together from what macOS says is in the real one.
struct MenuBarItemsTests {
    private static let planet = "6ADFCEC1-C458-46DC-94E4-8A4B9D6306F1"
    private static let hidden = "3638CA03-2DA0-47F2-BD9F-951E2892272C"
    private static let input = "0F462C93-AFBC-4A89-A0BA-BCF15BA18C4E"

    private func log(_ messages: [String]) -> StatusItemLog {
        var log = StatusItemLog()
        for message in messages { if let entry = StatusItemLog.Entry(message: message) { log.add(entry) } }
        return log
    }

    private func created(allowed: Bool) -> String { "Creating status item 0845F176-AC3B-44AE-981E-237B8667934A, isAllowed: \(allowed)" }
    private func connected(_ scene: String, _ process: String, variant: String = "") -> String {
        "[(FBSceneManager):com.apple.appkit.status-items:\(scene)\(variant.isEmpty ? "" : "-Variant[\(variant)]")] Client process connected: [\(process)]"
    }
    private func left(_ scene: String) -> String { "[0x786aea5080:com.apple.appkit.status-items:\(scene)] Sending scene destroy." }
    private let app = "app<application.com.example.planet.24594527.24594541(501)>:856"

    @Test func `An app's icon is there from when it joins and shows until it leaves`() {
        let joined = [created(allowed: true), connected(Self.planet, app), connected(Self.planet, app, variant: "ActiveSnapshot-5-1")]
        #expect(log(joined).shown.map(\.app) == ["com.example.planet"])
        #expect(log(joined).shown.map(\.pid) == [856])
        // A picture of it for one display going isn't the icon going.
        #expect(log(joined + [left(Self.planet + "-Variant[ActiveSnapshot-5-1]")]).shown.count == 1)
        #expect(log(joined + [left(Self.planet)]).shown.isEmpty)
    }

    @Test func `One turned off in Menu Bar settings isn't there until it's turned on`() {
        let off = [created(allowed: false), connected(Self.hidden, app), connected(Self.hidden, app, variant: "Presentation")]
        #expect(log(off).shown.isEmpty)
        #expect(log(off + [connected(Self.hidden, app, variant: "InactiveSnapshot-6-2")]).shown.count == 1)
    }

    @Test func `macOS's own services are read too, and one that never shows isn't there`() {
        let service = "osservice<com.apple.TextInputMenuAgent(501)>:843"
        let quiet = [created(allowed: true), connected(Self.input, service)]
        #expect(log(quiet).items.map(\.app) == ["com.apple.TextInputMenuAgent"])
        #expect(log(quiet).shown.isEmpty)
        #expect(log(quiet + [connected(Self.input, service, variant: "ActiveSnapshot-1-1")]).shown.count == 1)
    }

    @Test func `An app opened by another one, or with several icons, is read as it is`() {
        let opened = "app<application.com.hnc.Discord.24336475.24338505.4EB62B29-DF38-4341-9062-A245F90B3C3E(501)>:2859"
        let both = [Self.planet, Self.hidden].flatMap { [created(allowed: true), connected($0, opened), connected($0, opened, variant: "ActiveSnapshot-1-1")] }
        #expect(log(both).shown.map(\.app) == ["com.hnc.Discord", "com.hnc.Discord"])
    }

    @Test func `What's read later never brings back an icon that left, nor moves one that stayed`() {
        let first = created(allowed: true), now = "-Variant[ActiveSnapshot-1-1]"
        func shows(_ scene: String) -> [String] { [first, connected(scene, app), "[(FBSceneManager):com.apple.appkit.status-items:\(scene)\(now)] Client process connected: [\(app)]"] }
        var before = log(shows(Self.planet) + shows(Self.hidden) + shows(Self.input))
        before.add(log(shows(Self.planet) + shows(Self.hidden) + [left(Self.hidden)]))
        #expect(before.shown.map(\.scene) == [Self.planet, Self.input])
    }

    @Test func `An app opened again has the place it had, not the newest's`() {
        func shows(_ scene: String, _ name: String, _ pid: Int) -> [String] {
            let process = "app<application.\(name).24.25(501)>:\(pid)"
            return [created(allowed: true), connected(scene, process), connected(scene, process, variant: "ActiveSnapshot-1-1")]
        }
        let first = shows(Self.planet, "com.example.first", 10), other = shows(Self.hidden, "com.example.other", 20)
        let again = [left(Self.planet)] + shows(Self.input, "com.example.first", 30)
        #expect(log(first + other + again).shown.map(\.pid) == [30, 20])
        // The same with what came before read afterwards.
        var before = log(first + other)
        before.add(log(other + again))
        #expect(before.shown.map(\.pid) == [30, 20])
    }

    @Test func `An app that was asked has the icons it says, and any other those in the log`() {
        func shows(_ scene: String, _ name: String, _ pid: Int) -> [String] {
            let process = "app<application.\(name).24.25(501)>:\(pid)"
            return [created(allowed: true), connected(scene, process), connected(scene, process, variant: "ActiveSnapshot-1-1")]
        }
        let joined = log(shows(Self.planet, "com.example.planet", 10) + shows(Self.hidden, "com.example.quit", 20) + shows(Self.input, "com.example.busy", 30))
        // Without Accessibility, all of it is the log's.
        #expect(MenuBarPlaces().apps(with: joined).map(\.pid) == [10, 20, 30])
        var places = MenuBarPlaces()
        places.apps = [10: [.init(place: 90), .init(place: 60)], 40: [.init(place: 200)]]
        places.names = [10: "com.example.planet", 40: "com.apple.Rocket"]
        places.asked = [10, 20, 40]
        let apps = places.apps(with: joined)
        #expect(apps.map(\.name) == ["com.example.planet", "com.example.busy", "com.apple.Rocket"])
        #expect(apps.map(\.icons) == [2, 1, 1])
        // One too busy to answer the next time keeps what it said.
        var next = MenuBarPlaces()
        next.apps = [10: [.init(place: 90)]]
        next.asked = [10]
        #expect(next.keeping(places).apps.mapValues(\.count) == [10: 1, 40: 1])
        // Under a full-screen app none has one, so what they last said stands, and the log for the rest.
        var covered = MenuBarPlaces()
        covered.asked = [10, 20, 30, 40]
        #expect(covered.keeping(places).apps == places.apps)
        #expect(covered.keeping(MenuBarPlaces()).apps(with: joined).map(\.pid) == [10, 20, 30])
    }

    @Test func `Wi-Fi's bars go by the signal as Control Center reckons them`() {
        #expect([-40, -69, -70, -78, -84, -85, -95].map(MenuBarReading.bars) == [3, 3, 2, 2, 2, 1, 1])
        // No signal to go by.
        #expect(MenuBarReading.bars(at: 0) == 3)
    }

    @Test func `The shade behind the bar darkens what's light under white text, and fades out below`() {
        #expect(MenuBarShade.tall(on: 1296) == 110 && MenuBarShade.tall(on: 982) == 83)
        #expect(MenuBarShade.strength(at: 0, of: 982) == 1 && MenuBarShade.strength(at: 83, of: 982) == 0)
        #expect(abs(MenuBarShade.strength(at: 83 - 0.04 * 982, of: 982) - 0.5) < 0.01)
        #expect(MenuBarShade.change(at: 0, blackText: false) == 0)
        #expect(abs(MenuBarShade.change(at: 1, blackText: false) + 0.31) < 0.001)
        #expect(MenuBarShade.change(at: 0, blackText: true) == 0.45 && MenuBarShade.change(at: 1, blackText: true) == 0)
    }

    @Test func `The picture under the bar is shaded at its top and goes on as it was below`() throws {
        let colors = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: colors, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.8, green: 0.8, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        let picture = try #require(context.makeImage())
        // A display wider than the picture is, so its top and bottom go past the display's.
        let band = try #require(MenuBarShade.band(of: picture, on: CGSize(width: 800, height: 500), blackText: false, colors: colors))
        #expect(band.size.width == 800 && band.top <= 0 && band.top + band.size.height >= MenuBarShade.tall(on: 500))
        let bitmap = NSBitmapImageRep(cgImage: band.image)
        func light(_ y: Int) throws -> Double { try #require(bitmap.colorAt(x: 200, y: y)).redComponent }
        let top = 0.8 + MenuBarShade.change(at: 0.8, blackText: false)
        #expect(try abs(light(1) - top) < 0.01)
        #expect(try abs(light(band.image.height - 1) - 0.8) < 0.01)
    }

    @Test func `The icons go by their places, and new ones come in on the left`() {
        func icon(_ name: String, _ place: Double?) -> (icon: MenuBarIcon, place: Double?) { (MenuBarIcon(id: name, kind: .app(name)), place) }
        let order = MenuBarOrder.sorted([icon("battery", 200), icon("wifi", 280), icon("older", nil), icon("newer", nil), icon("moved", 240)])
        #expect(order.map(\.id) == ["newer", "older", "wifi", "moved", "battery"])
        // As many as there are.
        #expect(MenuBarOrder.sorted((0..<30).map { icon("\($0)", Double($0)) }).count == 30)
    }

    @Test func `The system's icons are those that are on, in their order`() {
        let kept: [String: Any] = [
            "NSStatusItem VisibleCC WiFi": 1, "NSStatusItem Preferred Position WiFi": 348, "NSStatusItem VisibleCC Sound": 1,
            "NSStatusItem Preferred Position Sound": 310, "NSStatusItem VisibleCC Battery": 1, "NSStatusItem Preferred Position Battery": 268,
            "NSStatusItem VisibleCC BentoBox-0": 1, "NSStatusItem Preferred Position BentoBox-0": 140, "NSStatusItem VisibleCC Spotlight": 0,
        ]
        #expect(MenuBarItem.shown(in: kept, hasBattery: true) == [.wifi, .sound, .battery, .controlCenter])
        #expect(MenuBarItem.shown(in: kept, hasBattery: false) == [.wifi, .sound, .controlCenter])
        // Never changed, nothing is kept.
        #expect(MenuBarItem.shown(in: [:], hasBattery: true) == [.battery, .wifi, .spotlight, .controlCenter])
    }

    @Test @MainActor func `Every system icon has a symbol macOS can draw`() {
        for item in MenuBarItem.allCases {
            #expect(NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil) != nil || SystemSymbol.image(item.symbol) != nil, "\(item)")
        }
    }

    @Test func `An app's own menu bar picture is picked, not another state's`() {
        #expect(StatusItemPicture.best(of: ["AppIcon", "MenuBarIcon", "Logo"]) == ["MenuBarIcon"])
        #expect(StatusItemPicture.best(of: ["TrayIconTemplate", "TrayIconTemplate-Dark", "electron"]).first == "TrayIconTemplate")
        #expect(StatusItemPicture.best(of: ["menuBarIconTemplateDisabled", "menuBarIconTemplate"]).first == "menuBarIconTemplate")
        #expect(StatusItemPicture.best(of: ["AppIcon", "Background"]).isEmpty)
    }

    @Test func `The clock says what Clock settings have it say`() {
        #expect(MenuBarClock(["ShowDate": 2, "ShowDayOfWeek": 0]).text(at: .now).contains(" ".appending(" ")) == false)
        #expect(MenuBarClock(["IsAnalog": true]).analog)
        #expect(!MenuBarClock([:]).seconds)
        #expect(MenuBarClock(["ShowDate": 0]).date)
    }
}
