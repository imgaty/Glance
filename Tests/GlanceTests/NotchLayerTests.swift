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
}
