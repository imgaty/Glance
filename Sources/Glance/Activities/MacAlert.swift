//
//  MacAlert.swift
//  Glance
//
//  Created by Gaty on 31/12/2026.
//

import AVFoundation
import SwiftUI
import SystemBannerUI

/// What the Mac announces, drawn in the notch by macOS itself: the banners it has for its battery, for headphones and
/// for a Focus, each made for either side of a camera as well, and to be opened (the user, 2026-12-31: "just grab
/// apple's own code, launch it under a new background and position"). How they look and move is macOS's, and changes as
/// macOS does. Where they stand is Glance's, and what they say. Glance's own show before macOS 27.3, and for what
/// macOS has none of.
@MainActor
enum MacAlerts {
    /// Off for a test of what Glance draws itself.
    @TaskLocal static var areUsed = true

    static func draws(_ alert: NotchAlert) -> Bool {
        guard #available(macOS 27.3, *) else { return false }
        return MacAlert(alert) != nil
    }

    /// How wide each wing is for one: beside the camera, or opened for one that comes so.
    static func wing(for alert: NotchAlert, restingHeight: CGFloat, closedWidth: CGFloat) -> CGFloat? {
        guard #available(macOS 27.3, *), let mac = MacAlert(alert) else { return nil }
        return alert.tall ? mac.openWing(restingHeight: restingHeight, closedWidth: closedWidth) : mac.closedWing(restingHeight: restingHeight)
    }

    /// Opened, under the pointer or clicked.
    static func openWing(for alert: NotchAlert, restingHeight: CGFloat, closedWidth: CGFloat) -> CGFloat? {
        guard #available(macOS 27.3, *), let mac = MacAlert(alert) else { return nil }
        return mac.openWing(restingHeight: restingHeight, closedWidth: closedWidth)
    }

    static func openHeight(for alert: NotchAlert, restingHeight: CGFloat, closedWidth: CGFloat, hasCamera: Bool) -> CGFloat? {
        guard #available(macOS 27.3, *), let mac = MacAlert(alert) else { return nil }
        return mac.openTop(restingHeight: restingHeight, closedWidth: closedWidth, hasCamera: hasCamera) + mac.opened.size.height
    }
}

/// macOS's banner for one, by its parts.
@available(macOS 27.3, *)
@MainActor
struct MacAlert {
    private let content: any SystemBannerContent
    private let inks: MacInks
    private let device: Bool
    /// Only ever opened.
    private let tall: Bool

    /// Nil for what macOS has no banner for, or says less of than there is to say, and where nothing comes of it.
    init?(_ alert: NotchAlert, toggled: @escaping () -> Void = {}) {
        guard MacAlerts.areUsed, MacBanners.isThere else { return nil }
        var device = false
        // Opened, as it's measured.
        var still: (any SystemBannerContent)?
        switch alert.content {
        // Plugged in and not charging, macOS has nothing for.
        case .battery(_, let level) where level.charging:
            content = Self.battery(level.percent, .charging(isLowPowerMode: level.lowPower), toggled)
        case .lowBattery(let percent):
            content = Self.battery(percent, .warning(isLowPowerMode: LowPowerMode.shared.isOn), toggled)
        case .device(let model, let battery):
            guard let film = DeviceFilm.of(product: alert.product ?? model.product, isCase: model.isChargingCase) else { return nil }
            device = true
            func made(_ film: DeviceFilm, moves: Bool) -> SmartRoutingSystemBannerContent {
                .smartRouting(
                    event: alert.kind.runsLow ? .lowBattery : .connected,
                    asset: SystemBannerAsset(
                        symbol: Image(systemName: film.symbol), symbolColor: nil, image: nil, icon: nil, video: moves ? film.asset : nil),
                    title: alert.name ?? "", message: alert.kind.runsLow ? MacBanners.lowBattery : MacBanners.connected, needsAlerting: false,
                    batteryLevel: battery.map(Self.level), completion: nil)
            }
            content = made(film, moves: true)
            // A film is as good as solid up to its corners, which are black in it: by the symbol in its place instead.
            still = made(film, moves: false)
        case .status(let symbol, _, _, let on) where alert.kind == .focus:
            let made: FocusModeSystemBannerContent = .focusMode(
                activity: SystemBannerFocusActivity(id: symbol, name: alert.name ?? "", imageName: symbol, color: FocusChange.color(for: symbol)), isOn: on,
                toggleHandler: { _ in })
            content = made
        default: return nil
        }
        self.device = device
        tall = alert.tall
        // The same for as long as it shows, Low Power Mode turned on in it or not, so it's measured before it does.
        let content = content, opened = still ?? content
        guard let inks = MacInks.of("\(alert.kind) \(alert.content) \(alert.name ?? "")", { [Self.leading(content), Self.trailing(content), Self.expanded(opened)] })
        else { return nil }
        self.inks = inks
    }

    private static func battery(_ percent: Int, _ style: LowBatterySystemBannerStyle, _ toggled: @escaping () -> Void) -> LowBatterySystemBannerContent {
        .lowBattery(batteryLevel: level(percent), style: style, powerStateText: nil, toggleHandler: { _ in toggled() })
    }

    private static func level(_ percent: Int) -> SystemBannerBatteryLevel {
        SystemBannerBatteryLevel(batteryLevel: Double(percent) / 100, isLowBattery: percent <= (BatteryWatch.warnings.max() ?? 20))
    }

    // MARK: Beside the camera

    /// One side of the camera: macOS's view, how large it's drawn, and where.
    struct End {
        let view: AnyView
        /// Less than its own, for words too long for the wing.
        let width: CGFloat
        let height: CGFloat
        let scale: CGFloat
        /// From the notch's end to its own, past which its own room may go.
        let inset: CGFloat
        /// How much of the wing it needs, up to the camera.
        let wing: CGFloat
    }

    func leading(restingHeight h: CGFloat) -> End { end(Self.leading(content), inks.leading, isLeading: true, isSymbol: !isWords, in: h) }
    func trailing(restingHeight h: CGFloat) -> End { end(Self.trailing(content), inks.trailing, isLeading: false, isSymbol: device, in: h) }

    /// Its battery, in words at both ends.
    private var isWords: Bool { content is LowBatterySystemBannerContent }

    /// Its ink as far in from the notch's end as everything else's there. A symbol, or a ring, is as large as every
    /// other too; a device in its film as macOS has it, which is as large, less the room round it.
    private func end(_ view: AnyView, _ ink: MacInk, isLeading: Bool, isSymbol: Bool, in h: CGFloat) -> End {
        let icon = SystemActivityView.side(h), isFilm = device && isLeading
        let scale = isFilm ? min(1, (h - 8) / ink.size.height) : isSymbol ? icon / max(ink.box.width, ink.box.height, 1) : 1
        let edge = isWords ? LiveActivityView.textEdge(restingHeight: h) : isFilm ? (h - ink.box.height * scale) / 2 : (h - icon) / 2
        let before = (isLeading ? ink.box.minX : ink.size.width - ink.box.maxX) * scale
        let most = SystemActivityView.maxWing - edge - LiveActivityView.cameraGap, over = max(ink.box.width * scale - most, 0)
        return End(
            view: view, width: ink.size.width - over / scale, height: ink.size.height, scale: scale, inset: edge - before,
            wing: edge + ink.box.width * scale - over + LiveActivityView.cameraGap)
    }

    func closedWing(restingHeight h: CGFloat) -> CGFloat { max(leading(restingHeight: h).wing, trailing(restingHeight: h).wing) }

    // MARK: Opened

    var expanded: AnyView { Self.expanded(content) }

    var opened: MacInk { inks.opened }

    func openWing(restingHeight h: CGFloat, closedWidth: CGFloat) -> CGFloat {
        max((opened.size.width - closedWidth) / 2, tall ? 0 : closedWing(restingHeight: h))
    }

    /// How far down it starts: at the top, or as high as it goes with nothing of it under the camera.
    func openTop(restingHeight h: CGFloat, closedWidth: CGFloat, hasCamera: Bool) -> CGFloat {
        hasCamera ? opened.clears(CGSize(width: closedWidth, height: h)) : 0
    }

    private static func leading(_ content: some SystemBannerContent) -> AnyView { AnyView(content.compactLeading) }
    private static func trailing(_ content: some SystemBannerContent) -> AnyView { AnyView(content.compactTrailing) }
    private static func expanded(_ content: some SystemBannerContent) -> AnyView { AnyView(content.expanded) }
}

/// One's three views, measured once each, before the first shows: nothing is told of its size inside another's drawing.
@MainActor
struct MacInks {
    let leading: MacInk
    let trailing: MacInk
    let opened: MacInk
    private static var known: [String: MacInks] = [:]

    static func of(_ name: String, _ views: () -> [AnyView]) -> MacInks? {
        if let found = known[name] { return found }
        let inks = views().compactMap(MacInk.init)
        guard inks.count == 3 else { return nil }
        if known.count > 100 { known = [:] }
        known[name] = MacInks(leading: inks[0], trailing: inks[1], opened: inks[2])
        return known[name]
    }
}

/// How large one of macOS's views is, and where in it its ink is, as it has room of its own round it. Measured from the
/// view itself, drawn once out of sight, so it's right whatever macOS makes of it.
@MainActor
struct MacInk {
    let size: CGSize
    /// From where reading starts, as in every view here.
    let box: CGRect
    /// How far down each column's ink starts, two to a point; past its bottom in one with none.
    private let tops: [CGFloat]
    private static let scale: CGFloat = 2

    /// How far down it has to start to keep clear of the camera, over its middle, whose lower corners are round.
    func clears(_ camera: CGSize) -> CGFloat {
        let gap = UnderCamera.clearance, half = camera.width / 2 + gap, radius = 8 + gap
        let needs = tops.indices.map { column -> CGFloat in
            // From the camera's side, inward.
            let inside = half - abs((CGFloat(column) + 0.5) / Self.scale - size.width / 2)
            guard inside > 0, tops[column].isFinite else { return 0 }
            let corner = max(radius - inside, 0)
            return camera.height + gap - (radius - (radius * radius - corner * corner).squareRoot()) - tops[column]
        }
        return max(((needs.max() ?? 0) * Self.scale).rounded(.up) / Self.scale, 0)
    }

    /// Nil if there's nothing to see.
    init?(_ view: AnyView) {
        // Opened, it first sees how long its words are, and then is as wide as they need: so it's told how wide it became.
        final class Told { var size = CGSize.zero }
        let told = Told(), room: CGFloat = 800
        let mirrored = NSApplication.shared.userInterfaceLayoutDirection == .rightToLeft
        let renderer = ImageRenderer(
            content: view
                .background { GeometryReader { place in Color.clear.onChange(of: place.size, initial: true) { told.size = place.size } } }
                .frame(width: room)
                .environment(\.colorScheme, .dark)
                .environment(\.layoutDirection, mirrored ? .rightToLeft : .leftToRight))
        renderer.scale = Self.scale
        guard let image = renderer.cgImage, told.size.width > 0,
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue), let data = context.data?.assumingMemoryBound(to: UInt8.self)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let size = told.size, across = Int((size.width * Self.scale).rounded()), before = Int(((room - size.width) / 2 * Self.scale).rounded())
        var tops = [CGFloat](repeating: .infinity, count: across), bottom = 0
        for y in 0..<image.height {
            for x in 0..<across {
                let column = before + (mirrored ? across - 1 - x : x)
                guard (0..<image.width).contains(column), data[y * image.width + column] > 40 else { continue }
                tops[x] = min(tops[x], CGFloat(y) / Self.scale)
                bottom = y + 1
            }
        }
        guard let first = tops.firstIndex(where: \.isFinite), let last = tops.lastIndex(where: \.isFinite), let top = tops.min() else { return nil }
        self.size = size
        self.tops = tops
        box = CGRect(
            x: CGFloat(first) / Self.scale, y: top, width: CGFloat(last + 1 - first) / Self.scale, height: CGFloat(bottom) / Self.scale - top)
    }
}

/// One in the notch, beside the camera or opened.
@available(macOS 27.3, *)
struct MacAlertView: View {
    let alert: NotchAlert
    let restingHeight: CGFloat
    let closedWidth: CGFloat
    let isOpen: Bool
    /// The pointer is on Low Power Mode's button, for Glance's own to show it.
    let hovered: Bool
    @ObservedObject private var lowPower = LowPowerMode.shared
    @Environment(\.hasCamera) private var hasCamera
    @Environment(\.activityPreview) private var isPicture
    /// Where macOS's button is, in its view.
    @State private var button: CGRect?

    var body: some View {
        if case .lowBattery(let percent) = alert.content, lowPower.changeFailed {
            // macOS's has no words for that.
            LowBatteryView(percent: percent, restingHeight: restingHeight, hovered: hovered)
        } else if let mac = MacAlert(alert, toggled: { lowPower.toggle() }) {
            if isOpen { opened(mac) } else { closed(mac) }
        }
    }

    private func closed(_ mac: MacAlert) -> some View {
        let (leading, trailing) = (mac.leading(restingHeight: restingHeight), mac.trailing(restingHeight: restingHeight))
        return ZStack {
            end(leading).padding(.leading, leading.inset).frame(maxWidth: .infinity, alignment: .leading)
            end(trailing).padding(.trailing, trailing.inset).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .background { DeviceFilmClearing() }
    }

    private func end(_ end: MacAlert.End) -> some View {
        end.view
            .frame(width: end.width, height: end.height)
            .scaleEffect(end.scale)
            .frame(width: end.width * end.scale, height: end.height * end.scale)
    }

    private func opened(_ mac: MacAlert) -> some View {
        let acts = alert.kind == .lowBattery && !isPicture
        return mac.expanded
            .frame(width: closedWidth + 2 * mac.openWing(restingHeight: restingHeight, closedWidth: closedWidth), height: mac.opened.size.height)
            .environment(\.isEnabled, true)
            .accessibilityHidden(true)
            .allowsHitTesting(acts)
            .background { MacControlFinder(found: $button) }
            .background { DeviceFilmClearing() }
            // Its button takes its own clicks, and the keyboard and VoiceOver press it here.
            .background {
                if alert.kind == .lowBattery, let button {
                    Color.clear
                        .frame(width: button.width, height: button.height)
                        .reportsFrame(.lowPower, fills: false)
                        .notchControl(enabled: acts)
                        .spokenButton(lowPower.isOn ? String(localized: "Turn off Low Power Mode") : String(localized: "Turn on Low Power Mode")) {
                            lowPower.toggle()
                        }
                        .offset(x: button.minX, y: button.minY)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            .padding(.top, mac.openTop(restingHeight: restingHeight, closedWidth: closedWidth, hasCamera: hasCamera))
            .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// macOS's own films of Apple's and Beats' headphones and of their cases, each turning, which its banners show: one for
/// every model and color, by the model's Bluetooth product ID, so one newer than Glance has its own as well.
@MainActor
struct DeviceFilm {
    /// The same each time, or macOS would start it over.
    let asset: AVURLAsset
    let symbol: String
    private static var known: [String: DeviceFilm] = [:]

    static func of(product: Int, isCase: Bool) -> DeviceFilm? {
        let name = "\(product) \(isCase)"
        if let film = known[name] { return film }
        guard let url = url(product: product, isCase: isCase) else { return nil }
        let symbols = SystemDevices.symbols(product: product)
        let film = DeviceFilm(asset: AVURLAsset(url: url), symbol: (isCase ? symbols?.chargingCase : nil) ?? symbols?.symbol ?? "headphones")
        known[name] = film
        return film
    }

    private static let named = NSSelectorFromString("bluetoothProductIDToVideoAsset:withColor:isCase:")
    private static let helper: NSObject.Type? = {
        dlopen("/System/Library/PrivateFrameworks/AudioAccessoryServices.framework/AudioAccessoryServices", RTLD_LAZY)
        return (NSClassFromString("AAAssetHelper") as? NSObject.Type).flatMap { $0.responds(to: named) ? $0 : nil }
    }()

    static func url(product: Int, isCase: Bool) -> URL? {
        guard let helper, let product = UInt16(exactly: product) else { return nil }
        typealias Ask = @convention(c) (AnyClass, Selector, UInt16, UInt8, ObjCBool) -> Unmanaged<AnyObject>?
        let ask = unsafeBitCast(helper.method(for: named), to: Ask.self)
        let url = ask(helper, named, product, 0, ObjCBool(isCase))?.takeUnretainedValue() as? URL
        return url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }
}

/// Those films are on black, which shows as a box where the notch lets through what's behind it. So their black is made
/// clear, in the player that shows them, and nothing else is changed.
private struct DeviceFilmClearing: View {
    var body: some View {
        MacViewFinder { views, _ in
            guard let filter = Self.filter else { return }
            for player in views where player.className == "AVPlayerView" && player.layer?.filters?.isEmpty != false { player.layer?.filters = [filter] }
        }
        .opacity(0)
    }

    /// As clear as it's dark, from a quarter as bright as white.
    private static let filter: NSObject? = {
        guard let type = NSClassFromString("CAFilter") as? NSObject.Type,
            let filter = type.perform(NSSelectorFromString("filterWithType:"), with: "colorMatrix")?.takeUnretainedValue() as? NSObject
        else { return nil }
        var matrix: [Float] = [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 1.2, 2.4, 0.4, 0, 0]
        filter.setValue(NSValue(bytes: &matrix, objCType: "{CAColorMatrix=ffffffffffffffffffff}"), forKey: "inputColorMatrix")
        return filter
    }()
}
