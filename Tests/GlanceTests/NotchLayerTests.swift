import AppKit
import Testing

@testable import Glance

/// The notch's window among macOS's own Spaces, asked of WindowServer.
@MainActor
struct NotchLayerTests {
    private typealias Connection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    /// The desktops a window is on; the notch's own layer isn't one.
    private func desktops(of window: NSWindow) throws -> [Int] {
        let skyLight = try #require(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY))
        let connection = unsafeBitCast(try #require(dlsym(skyLight, "SLSMainConnectionID")), to: Connection.self)
        let copySpaces = unsafeBitCast(try #require(dlsym(skyLight, "SLSCopySpacesForWindows")), to: CopySpaces.self)
        return copySpaces(connection(), 7, [window.windowNumber] as CFArray)?.takeRetainedValue() as? [Int] ?? []
    }

    @Test("Hidden for a full-screen app and shown again, it's on no desktop that could take it along")
    func comesBackOffTheDesktops() async throws {
        _ = NSApplication.shared
        let panel = NotchPanel(frame: CGRect(x: 300, y: 300, width: 40, height: 20))
        // Behind the wallpaper, out of the way.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)
        defer { panel.close() }
        for _ in 0..<2 {
            panel.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(200))
            #expect(try desktops(of: panel).isEmpty)
            panel.orderOut(nil)
            try await Task.sleep(for: .milliseconds(200))
        }
    }

    /// Glance quit as a monitor was unplugged (2026-12-31).
    @Test("A display that has just gone, with only its name left, isn't sliding")
    func goneDisplay() {
        #expect(!NotchSpace.isSwitching("A display that's gone") && !NotchSpace.isSwitching(""))
    }

    /// WindowServer froze the welcome on its way into the notch as desktops slid, for 0.6 and 0.7 s (the user, 2026-12-26).
    @Test("As desktops slide, macOS goes on drawing the notch's window and the tour's, however they change, rather than freeze them")
    func staysLiveInSlides() async throws {
        _ = NSApplication.shared
        let skyLight = try #require(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY))
        let connection = unsafeBitCast(try #require(dlsym(skyLight, "SLSMainConnectionID")), to: Connection.self)()
        typealias GetTags = @convention(c) (Int32, UInt32, UnsafeMutablePointer<UInt64>, Int32) -> Int32
        let get = unsafeBitCast(try #require(dlsym(skyLight, "SLSGetWindowTags")), to: GetTags.self)
        func isLive(_ window: NSWindow) -> Bool {
            var tags: UInt64 = 0
            return get(connection, UInt32(window.windowNumber), &tags, 64) == 0 && tags & NotchSpace.liveTag != 0
        }
        let frame = CGRect(x: 300, y: 300, width: 40, height: 20), behind = Int(CGWindowLevelForKey(.desktopWindow)) - 4
        let notch = NotchPanel(frame: frame), tour = TourPanel(frame: frame, content: NSView())
        let other = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let windows = [notch, tour, other]
        for window in windows {
            window.isReleasedWhenClosed = false
            window.level = NSWindow.Level(rawValue: behind)
            window.orderFrontRegardless()
        }
        defer { windows.forEach { $0.close() } }
        try await settle("They'd freeze") { isLive(notch) && isLive(tour) }
        #expect(!isLive(other))
        // As the welcome goes under the notch, clear, and comes back for another tour.
        tour.level = NSWindow.Level(rawValue: behind - 1)
        tour.alphaValue = 0.5
        tour.ignoresMouseEvents = true
        tour.setFrame(frame.offsetBy(dx: 10, dy: 0), display: true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(isLive(tour))
        tour.orderOut(nil)
        try await settle("It stayed") { !tour.isVisible }
        tour.orderFrontRegardless()
        try await settle("It'd freeze the second time") { isLive(tour) }
    }
}
