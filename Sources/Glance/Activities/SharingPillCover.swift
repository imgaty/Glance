//
//  SharingPillCover.swift
//  Glance
//
//  Created by Gaty on 09/12/2026.
//

import AppKit
import CoreMedia
import ScreenCaptureKit
import os

/// macOS 27.3 shows the screen being shared as its Audio and Video pill in the menu bar, beside the
/// status items: MenuBarAgent's `av-module-pill-<UUID>` ("AV Controls"), with the symbol
/// `rectangle.inset.filled.and.person.filled` in it while the screen is captured (read by
/// Accessibility 2026-12-09, Discord sharing the screen in a call). No setting hides it: it isn't one
/// of the Live Activities Menu Bar settings lists, and the menu bar's own way to hide it needs Apple's
/// entitlement (see `MenuBarLiveActivities`). So while a display's notch shows the share, the pill on
/// that display's menu bar is covered, as `BannerCover` covers a banner: by a window of Glance's above
/// it showing, live, what's behind it. The status items are all drawn in WindowServer's "Menubar"
/// window, not in MenuBarAgent's, so the picture leaves that window out and shows the wallpaper the
/// menu bar stands on. The cover is left out of every picture of the screen, the call's included, and
/// clicks go through it, to the pill. Only while the pill shows the screen: with the microphone or the
/// camera alone it's left as it is. Without Screen Recording or Accessibility nothing is covered.
@MainActor
final class SharingPillCover {
    static let shared = SharingPillCover()

    /// `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "sharingCover"'`.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "sharingCover")
    nonisolated static let menuBarAgent = "com.apple.MenuBarAgent"
    nonisolated static let pillPrefix = "av-module-pill-"
    /// The pill's symbol while the screen is captured.
    nonisolated static let screenSymbol = "rectangle.inset.filled.and.person.filled"
    /// WindowServer's window the menu bar's items are drawn in, one a display.
    nonisolated static let menuBarWindow = "Menubar"
    /// How often the pill is looked for while it's covered, as it moves when a status item comes or goes.
    nonisolated static let every: Duration = .milliseconds(500)
    /// Once the notch no longer shows the share, its last picture stays until the pill goes, as
    /// Glance's own picturing kept it lit, but no longer than this.
    nonisolated static let lingers: Duration = .seconds(3)

    private var notches = SharingNotches()
    private var wanted: Set<CGDirectDisplayID> { notches.displays }
    private var covers: [CGDirectDisplayID: PillCover] = [:]
    private var watching: Task<Void, Never>?
    private var observing = false

    /// A display's notch shows the share, or no longer does.
    func notch(_ notch: ObjectIdentifier, on display: CGDirectDisplayID, shows: Bool) {
        observe()
        let change = notches.set(notch, on: display, shows: shows)
        for added in change.added {
            Self.log.notice("The notch on display \(added, privacy: .public) shows the share: covering its pill")
        }
        for removed in change.removed { covers[removed]?.release() }
        watch()
    }

    private func observe() {
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SharingPillCover.shared.closeAll() }
        }
    }

    private func closeAll() {
        notches = SharingNotches()
        watching?.cancel()
        watching = nil
        for cover in covers.values { cover.close("Glance quit") }
        covers = [:]
    }

    /// Looks for the pills every half second while any display wants its covered or a cover's left.
    private func watch() {
        guard watching == nil, !wanted.isEmpty || !covers.isEmpty else { return }
        watching = Task { [weak self] in
            while !Task.isCancelled {
                let allowed = AXIsProcessTrusted() && CGPreflightScreenCaptureAccess()
                let pills = allowed ? await Task.detached(priority: .userInitiated) { Self.pills() }.value : []
                guard let self, !Task.isCancelled else { return }
                self.place(pills, allowed: allowed)
                if self.wanted.isEmpty && self.covers.isEmpty {
                    self.watching = nil
                    return
                }
                try? await Task.sleep(for: self.covers.values.contains(where: \.released) ? .milliseconds(100) : Self.every)
            }
        }
    }

    /// Each wanted display's cover over its pill, while it shows the screen.
    private func place(_ pills: [Pill], allowed: Bool) {
        for (display, cover) in covers where cover.isClosed {
            covers[display] = nil
        }
        let wanted = self.wanted
        let displays = wanted.union(covers.keys)
        for display in displays {
            let bounds = CGDisplayBounds(display)
            let pill = Self.pill(on: bounds, among: pills)
            // Wanted again while its last picture lingers: a new one, live.
            if let cover = covers[display], cover.released, wanted.contains(display) {
                cover.close("wanted again")
                covers[display] = nil
            }
            if let cover = covers[display] {
                if !allowed {
                    cover.close("no Accessibility or Screen Recording")
                } else if cover.released {
                    cover.lingered(pillShowsScreen: pill?.screen == true)
                } else if let pill, pill.screen {
                    cover.move(to: Self.covered(pill.frame, on: bounds))
                } else {
                    cover.close(pill == nil ? "the pill's gone" : "the pill no longer shows the screen")
                }
                if cover.isClosed { covers[display] = nil }
            } else if allowed, wanted.contains(display), let pill, pill.screen {
                let area = Self.covered(pill.frame, on: bounds)
                let cover = PillCover(display: display, bounds: bounds, area: area)
                covers[display] = cover
                cover.start()
                Self.log.notice("Covering the pill at \("\(area)", privacy: .public) on display \(display, privacy: .public)")
            }
        }
    }

    // MARK: Finding the pill

    /// The Audio and Video pill on one display's menu bar: where it is, with what's drawn round it
    /// as it's opened, and whether it shows the screen.
    struct Pill: Equatable {
        let frame: CGRect
        let screen: Bool
    }

    /// The one on a display, by its middle.
    nonisolated static func pill(on display: CGRect, among pills: [Pill]) -> Pill? {
        pills.first { display.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
    }

    /// What's covered: the pill and a point round it, inside its display.
    nonisolated static func covered(_ pill: CGRect, on display: CGRect) -> CGRect {
        pill.insetBy(dx: -1, dy: -1).integral.intersection(display)
    }

    /// Every display's pill, as MenuBarAgent tells Accessibility: one menu bar window a display.
    nonisolated static func pills() -> [Pill] {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgent).first else { return [] }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let windows = SystemNotices.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.flatMap { window in
            let items = SystemNotices.value(window, kAXChildrenAttribute) as? [AXUIElement] ?? []
            return items.compactMap { item -> Pill? in
                guard (SystemNotices.value(item, kAXIdentifierAttribute) as? String)?.hasPrefix(pillPrefix) == true else { return nil }
                var frame = Self.frame(of: item) ?? .null
                var screen = false
                visit(item, depth: 0) { element in
                    if let inner = Self.frame(of: element) { frame = frame.union(inner) }
                    if SystemNotices.value(element, kAXIdentifierAttribute) as? String == screenSymbol { screen = true }
                }
                return frame.isNull ? nil : Pill(frame: frame, screen: screen)
            }
        }
    }

    nonisolated private static func visit(_ element: AXUIElement, depth: Int, _ each: (AXUIElement) -> Void) {
        guard depth < 5 else { return }
        for child in SystemNotices.value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            each(child)
            visit(child, depth: depth + 1, each)
        }
    }

    nonisolated private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = SystemNotices.value(element, kAXPositionAttribute), let size = SystemNotices.value(element, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
            AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(size as! AXValue, .cgSize, &extent),
            extent.width > 0, extent.height > 0
        else { return nil }
        return CGRect(origin: point, size: extent)
    }

    /// Of ScreenCaptureKit's windows, the menu bar's own, WindowServer's, which belong to no app.
    nonisolated static func isMenuBarWindow(title: String?, app: String?) -> Bool {
        title == menuBarWindow && (app ?? "").isEmpty
    }
}

/// Each notch showing the share, and its display, by the number macOS gives it. A display's notch made
/// again says so before the one it replaces goes, so they're kept by notch: the old one going leaves
/// the display wanted.
struct SharingNotches {
    private var showing: [ObjectIdentifier: CGDirectDisplayID] = [:]

    var displays: Set<CGDirectDisplayID> { Set(showing.values) }

    /// A notch shows the share, or no longer does: the displays that came to be wanted, and those no
    /// longer wanted.
    mutating func set(_ notch: ObjectIdentifier, on display: CGDirectDisplayID, shows: Bool) -> (added: Set<CGDirectDisplayID>, removed: Set<CGDirectDisplayID>) {
        let before = displays
        if shows { showing[notch] = display } else { showing[notch] = nil }
        let after = displays
        return (after.subtracting(before), before.subtracting(after))
    }
}

/// One display's pill covered: a window over it showing its live picture.
@MainActor
private final class PillCover {
    let display: CGDirectDisplayID
    let bounds: CGRect
    private(set) var area: CGRect
    private let window: NSPanel
    private let image = CALayer()
    private let picture: PillPicture
    private(set) var released = false
    private(set) var isClosed = false
    private var releasedAt = ContinuousClock.now

    init(display: CGDirectDisplayID, bounds: CGRect, area: CGRect) {
        self.display = display
        self.bounds = bounds
        self.area = area
        let screen = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display }
        let scale = screen?.backingScaleFactor ?? 2
        picture = PillPicture(display: display, bounds: bounds, scale: scale)
        window = NSPanel(contentRect: BannerCover.flipped(area), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        window.ignoresMouseEvents = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // Out of every picture of the screen: the call's, and its own.
        window.sharingType = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary, .transient]
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.hidesOnDeactivate = false
        let view = NSView(frame: NSRect(origin: .zero, size: area.size))
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        image.frame = view.bounds
        image.contentsGravity = .resize
        image.contentsScale = scale
        image.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        image.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
        view.layer?.addSublayer(image)
        window.contentView = view
    }

    func start() {
        let image = self.image
        picture.show = { contents in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            image.contents = contents
            CATransaction.commit()
        }
        picture.pictured = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.pictured() } }
        }
        picture.failed = { [weak self] why in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.close("not pictured: \(why)") } }
        }
        let picture = self.picture
        let area = self.area
        Task.detached(priority: .userInitiated) { await picture.start(area: area) }
    }

    private func pictured() {
        guard !isClosed, !released else { return }
        window.orderFrontRegardless()
        SharingPillCover.log.notice("Pill covered on display \(self.display, privacy: .public)")
    }

    /// The pill moved, as a status item came or went.
    func move(to area: CGRect) {
        guard !isClosed, !released, area != self.area, !area.isNull else { return }
        self.area = area
        window.setFrame(BannerCover.flipped(area), display: true)
        let picture = self.picture
        Task.detached(priority: .userInitiated) { await picture.move(to: area) }
    }

    /// The notch no longer shows the share: its last picture stays while the pill still shows the
    /// screen, as Glance's own picturing kept it lit.
    func release() {
        guard !released, !isClosed else { return }
        released = true
        releasedAt = .now
        picture.stop()
    }

    func lingered(pillShowsScreen: Bool) {
        if !pillShowsScreen {
            close("released, the pill's gone or shows something else")
        } else if ContinuousClock.now - releasedAt >= SharingPillCover.lingers {
            close("released, the pill still shows the screen")
        }
    }

    func close(_ why: String) {
        guard !isClosed else { return }
        isClosed = true
        picture.stop()
        window.orderOut(nil)
        window.close()
        SharingPillCover.log.notice("Pill uncovered on display \(self.display, privacy: .public): \(why, privacy: .public)")
    }
}

/// ScreenCaptureKit's live picture of the pill's place, without the menu bar's window: the wallpaper
/// it stands on. A still picture comes first, as it's sooner than the stream's first frame.
private final class PillPicture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let display: CGDirectDisplayID
    let bounds: CGRect
    let scale: CGFloat
    private let lock = NSLock()
    private var stream: SCStream?
    private var stopped = false
    private var pictures = 0
    /// The frame showing, held so its surface isn't reused while it shows.
    private var showing: CMSampleBuffer?
    private let queue = DispatchQueue(label: "Sharing pill cover", qos: .userInitiated)
    var show: (@Sendable (Any) -> Void)?
    var pictured: (@Sendable () -> Void)?
    var failed: (@Sendable (String) -> Void)?
    /// Slow enough to cost little, quick enough for a moving wallpaper.
    static let framesPerSecond: Int32 = 30

    init(display: CGDirectDisplayID, bounds: CGRect, scale: CGFloat) {
        self.display = display
        self.bounds = bounds
        self.scale = scale
    }

    private func configuration(for area: CGRect) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = area.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        configuration.width = Int((area.width * scale).rounded())
        configuration.height = Int((area.height * scale).rounded())
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        configuration.queueDepth = 3
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: Self.framesPerSecond)
        return configuration
    }

    func start(area: CGRect) async {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            failed?("\(error)")
            return
        }
        guard let screen = content.displays.first(where: { $0.displayID == display }) else {
            failed?("no display \(display)")
            return
        }
        let menuBars = content.windows.filter {
            SharingPillCover.isMenuBarWindow(title: $0.title, app: $0.owningApplication?.bundleIdentifier) && $0.frame.intersects(bounds)
        }
        // Without the menu bar's window to leave out, the picture would show the pill itself.
        guard !menuBars.isEmpty else {
            failed?("the menu bar's window unknown")
            return
        }
        let filter = SCContentFilter(display: screen, excludingWindows: menuBars)
        let configuration = configuration(for: area)
        if let still = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) {
            let first: Bool = lock.withLock {
                guard !stopped, pictures == 0 else { return false }
                pictures = 1
                show?(still)
                return true
            }
            if first { pictured?() }
        }
        guard lock.withLock({ !stopped }) else { return }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            guard lock.withLock({ () -> Bool in
                guard !stopped else { return false }
                self.stream = stream
                return true
            }) else { return }
            try await stream.startCapture()
            if lock.withLock({ stopped }) { try? await stream.stopCapture() }
        } catch {
            failed?("\(error)")
        }
    }

    func move(to area: CGRect) async {
        guard let stream = lock.withLock({ stopped ? nil : self.stream }) else { return }
        try? await stream.updateConfiguration(configuration(for: area))
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
            let pixels = CMSampleBufferGetImageBuffer(sampleBuffer),
            let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue()
        else { return }
        let first: Bool = lock.withLock {
            guard !stopped else { return false }
            showing = sampleBuffer
            pictures += 1
            show?(surface)
            return pictures == 1
        }
        if first { pictured?() }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        guard lock.withLock({ !stopped }) else { return }
        failed?("\(error)")
    }

    /// The stream stops; the last picture stays where it's shown.
    func stop() {
        let stream: SCStream? = lock.withLock {
            stopped = true
            return self.stream
        }
        guard let stream else { return }
        Task.detached { try? await stream.stopCapture() }
    }
}
