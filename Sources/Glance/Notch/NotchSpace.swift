//
//  NotchSpace.swift
//  Glance
//
//  Created by Gaty on 11/10/2026.
//

import AppKit

/// A layer of its own beside every Space, which swiping between desktops and full-screen apps leaves
/// in place, as it does the menu bar. A window that only joins all Spaces still slides out with the
/// old one and back in with the new. macOS only makes such a layer through WindowServer's private
/// Space calls, as other notch apps do; without them, the notch just keeps sliding.
@MainActor
enum NotchSpace {
    /// `underLock`: in a second layer, which stays under the lock screen as the notch's goes over it.
    static func add(_ window: NSWindow, underLock: Bool = false) {
        guard let calls, let space = underLock ? lowSpace : space else { return }
        let connection = calls.connection(), windows = [window.windowNumber] as CFArray
        calls.add(connection, windows, [space] as CFArray)
        // Taken out of the layer to be hidden, as in full screen, macOS put it on every desktop, where it
        // stayed: back in the layer too, it slid away with the first of them (the user, 2026-12-24).
        calls.remove(connection, windows, desktops() as CFArray)
        staysLive(window)
    }

    /// Drawn live as macOS slides between desktops. For a slide, WindowServer shows every window as a still picture of
    /// itself, taken again whenever it changes, and once that has it fall behind, it stops taking them: the window stands
    /// frozen until it has caught up, as the welcome's liquid did on its way to the notch, for 0.6 and 0.7 s ("throttled",
    /// in its own log; the user, 2026-12-26: "if i switch workspaces mid animation ... it freezes"). It leaves out the
    /// windows with this tag of its own (`kCGSNeverFlattenSurfacesDuringSwipesTagBit`, read in SkyLight on 27.4).
    private static func staysLive(_ window: NSWindow) {
        guard let calls, let setTags, window.windowNumber > 0 else { return }
        var tags = liveTag
        _ = setTags(calls.connection(), UInt32(window.windowNumber), &tags, Int32(UInt64.bitWidth))
    }

    nonisolated static let liveTag: UInt64 = 1 << 55

    private typealias SetTags = @convention(c) (Int32, UInt32, UnsafeMutablePointer<UInt64>, Int32) -> Int32
    private static let setTags: SetTags? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        return dlsym(skyLight, "SLSSetWindowTags").map { unsafeBitCast($0, to: SetTags.self) }
    }()

    /// Every desktop and full-screen app of every display.
    private static func desktops() -> [UInt64] {
        guard let calls, let displays = copySpaces?(calls.connection())?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return displays.flatMap { ($0["Spaces"] as? [[String: Any]] ?? []).compactMap { ($0["id64"] as? NSNumber)?.uint64Value } }
    }

    // MARK: One desktop

    /// Puts a window in one desktop alone, in sight or not, to slide along with it.
    static func put(_ window: NSWindow, on desktop: UInt64) {
        guard let calls, let moveWindows else { return }
        _ = moveWindows(calls.connection(), [window.windowNumber] as CFArray, desktop)
        staysLive(window)
    }

    /// The desktops of a display, by its identifier, but for its full-screen apps, and which of them is in sight.
    static func desktops(of display: String) -> (shown: UInt64?, all: [UInt64]) {
        guard let calls, let displays = copySpaces?(calls.connection())?.takeRetainedValue() as? [[String: Any]] else { return (nil, []) }
        return desktops(of: display, among: displays)
    }

    nonisolated static func desktops(of display: String, among displays: [[String: Any]]) -> (shown: UInt64?, all: [UInt64]) {
        // With one set of Spaces for every display, it goes by "Main".
        guard let own = [display, "Main"].lazy.compactMap({ id in displays.first { $0["Display Identifier"] as? String == id } }).first else { return (nil, []) }
        func desktop(_ space: [String: Any]) -> UInt64? {
            space["type"] as? Int == desktopKind ? (space["id64"] as? NSNumber)?.uint64Value : nil
        }
        return ((own["Current Space"] as? [String: Any]).flatMap(desktop), (own["Spaces"] as? [[String: Any]] ?? []).compactMap(desktop))
    }

    /// The desktops a window is on, whichever app it's of.
    nonisolated static func desktops(with window: CGWindowID) -> [UInt64] {
        guard let (connection, copy) = windowSpaces else { return [] }
        // Those in sight and those that aren't.
        return copy(connection(), 7, [window] as CFArray)?.takeRetainedValue() as? [UInt64] ?? []
    }

    static var placesWindows: Bool { calls != nil && copySpaces != nil && moveWindows != nil && windowSpaces != nil }

    private typealias MoveWindows = @convention(c) (Int32, CFArray, UInt64) -> Int32
    private static let moveWindows: MoveWindows? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        return dlsym(skyLight, "SLSMoveWindowsToManagedSpace").map { unsafeBitCast($0, to: MoveWindows.self) }
    }()

    private typealias CopyWindowSpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    nonisolated private static let windowSpaces: (Calls.Connection, CopyWindowSpaces)? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
            let connection = dlsym(skyLight, "SLSMainConnectionID"), let copy = dlsym(skyLight, "SLSCopySpacesForWindows")
        else { return nil }
        return (unsafeBitCast(connection, to: Calls.Connection.self), unsafeBitCast(copy, to: CopyWindowSpaces.self))
    }()

    static func remove(_ window: NSWindow, underLock: Bool = false) {
        guard let calls, let space = underLock ? lowSpace : space, window.windowNumber > 0 else { return }
        calls.remove(calls.connection(), [window.windowNumber] as CFArray, [space] as CFArray)
    }

    /// While the screen is locked, the layer goes just above the lock screen, so the notch folds
    /// into the housing in sight, rather than going under the lock screen as it comes, and swells
    /// under the pointer there; back with the desktop once unlocked (see `ScreenLock`).
    static func aboveLockScreen(_ above: Bool) {
        isAboveLockScreen = above
        setLevel()
    }

    private static var isAboveLockScreen = false
    private static var isAboveDesktops = false
    private(set) static var shownLevel = desktopLevel
    private(set) static var lowLevel = desktopLevel

    private static func setLevel() {
        guard let calls else { return }
        let level = level(aboveLockScreen: isAboveLockScreen, aboveDesktops: isAboveDesktops)
        if let space, level != shownLevel {
            shownLevel = level
            calls.setLevel(calls.connection(), space, level)
        }
        let low = Self.level(aboveLockScreen: false, aboveDesktops: isAboveDesktops)
        if let lowSpace, low != lowLevel {
            lowLevel = low
            calls.setLevel(calls.connection(), lowSpace, low)
        }
    }

    /// WindowServer's levels for Spaces: the desktop's, and the one loginwindow shows the lock screen
    /// in (`kSLSSpaceAbsoluteLevelScreenLock`, and its log: "screen lock space ... level=300"). It
    /// takes levels up to 600 and turns down anything higher, keeping what the Space had.
    nonisolated static let desktopLevel: Int32 = 0
    nonisolated static let lockScreenLevel: Int32 = 300
    /// Over every desktop of a display as macOS slides between them, however many it has, and under
    /// the lock screen.
    nonisolated static let slidingLevel: Int32 = 200

    nonisolated static func level(aboveLockScreen: Bool, aboveDesktops: Bool) -> Int32 {
        aboveLockScreen ? lockScreenLevel + 1 : aboveDesktops ? slidingLevel : desktopLevel
    }

    /// Keeps the notch where it is as macOS slides from one desktop or full-screen app to another.
    /// For the slide, the Dock lifts each of the display's Spaces to a level of its own, from the
    /// desktop's up, and the notch goes along with any that's level with its layer or over it. So its
    /// layer goes above them all, for as long as they slide: kept there, the notch would be over every
    /// menu, banner and thing being dragged.
    ///
    /// Nothing says a slide is starting but the swipe that makes it (see `NotchSwipes`), so after
    /// whatever comes with one, WindowServer is asked each frame, for a moment, whether it has.
    static func staysThroughSwitches() {
        guard !staysThrough else { return }
        staysThrough = true
        for notice in spaceNotices {
            _ = registerNotice?({ _, _, _, _, _ in Task { @MainActor in NotchSpace.mayStartSwitching() } }, notice, nil)
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { mayStartSwitching() }
            }
        }
    }

    private static var staysThrough = false
    private static var slideCheck: Timer?
    /// When to stop waiting for a slide that hasn't started.
    private static var waitsUntil = Date.distantPast
    /// A swipe between desktops has begun, so the slide is coming: above them before it starts.
    private static var expectsSlide = false
    nonisolated static let startsWithin: TimeInterval = 0.5

    static func mayStartSwitching(surely: Bool = false) {
        waitsUntil = Date.now + startsWithin
        if surely { expectsSlide = true }
        checkSlide()
        guard slideCheck == nil else { return }
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { _ in MainActor.assumeIsolated { checkSlide() } }
        RunLoop.main.add(timer, forMode: .common)
        slideCheck = timer
    }

    private static func checkSlide() {
        let waiting = Date.now < waitsUntil
        let sliding = NSScreen.screens.contains { isSwitching($0.notchID) }
        isAboveDesktops = sliding || waiting && expectsSlide
        setLevel()
        guard !sliding, !waiting else { return }
        expectsSlide = false
        slideCheck?.invalidate()
        slideCheck = nil
    }

    /// What WindowServer tells every app as Spaces and their windows change: a window put in a Space
    /// or taken out, a Space made or gone, and another one shown.
    private static let spaceNotices: [UInt32] = [1325, 1326, 1327, 1328, 1329, 1401]

    private typealias Notice = @convention(c) (UInt32, UnsafeRawPointer?, Int, UnsafeMutableRawPointer?, Int32) -> Void
    private typealias RegisterNotice = @convention(c) (Notice, UInt32, UnsafeMutableRawPointer?) -> Int32
    private static let registerNotice: RegisterNotice? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        return dlsym(skyLight, "SLSRegisterNotifyProc").map { unsafeBitCast($0, to: RegisterNotice.self) }
    }()

    /// The displays, by their identifiers (see `NSScreen.notchID`), whose Space in view is a
    /// full-screen app's, as WindowServer keeps them; none, should it not say.
    static func fullScreenDisplays() -> Set<String> {
        guard let calls, let copySpaces, let displays = copySpaces(calls.connection())?.takeRetainedValue() as? [[String: Any]]
        else { return [] }
        return Set(
            displays.compactMap { display in
                guard let current = display["Current Space"] as? [String: Any], current["type"] as? Int == fullScreenKind else {
                    return nil
                }
                // With one set of Spaces for every display, it goes by "Main": the main display's.
                let id = display["Display Identifier"] as? String
                return id == "Main" ? NSScreen.screens.first?.notchID : id
            })
    }

    /// The display in focus, by its identifier: the one whose menu bar is lit, where the window in use
    /// is and new ones open. With one set of Spaces for every display only the main one has a menu
    /// bar, so there it's the display most of the window in front is on.
    static func focusedDisplay() -> String? {
        guard NSScreen.screensHaveSeparateSpaces else { return displayOfFrontWindow() ?? NSScreen.main?.notchID }
        guard let calls, let copyFocused else { return NSScreen.main?.notchID }
        return copyFocused(calls.connection())?.takeRetainedValue() as String? ?? NSScreen.main?.notchID
    }

    /// Puts a display in focus, as a click on a window there does. Every question macOS asks comes up on the
    /// one in focus (read in AppKit on 27.4: an alert is centered on the display whose menu bar is lit), and a
    /// panel that's on every desktop leaves that wherever it was.
    static func focus(on display: String) {
        guard NSScreen.screensHaveSeparateSpaces, focusedDisplay() != display, let calls, let setFocused, let eventTime else { return }
        setFocused(calls.connection(), display as CFString, eventTime())
    }

    private static func displayOfFrontWindow() -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication?.processIdentifier,
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
            let window = windows.first(where: { $0[kCGWindowOwnerPID as String] as? Int32 == app && $0[kCGWindowLayer as String] as? Int == 0 }),
            let bounds = window[kCGWindowBounds as String], let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary)
        else { return nil }
        let screens = NSScreen.screens
        return mostCovered(by: frame, of: screens.map(\.frame)).map { screens[$0].notchID }
    }

    /// Which of the screens most of a window is on; nil if it's on none. A window's bounds have their
    /// origin at the top left of the main screen, the first.
    nonisolated static func mostCovered(by window: CGRect, of screens: [CGRect]) -> Int? {
        guard let main = screens.first else { return nil }
        let window = CGRect(x: window.minX, y: main.maxY - window.maxY, width: window.width, height: window.height)
        let covered = screens.map { screen in
            let shared = screen.intersection(window)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return covered.indices.max { covered[$0] < covered[$1] }.flatMap { covered[$0] > 0 ? $0 : nil }
    }

    /// Whether WindowServer is sliding from one Space to another on a display, by its identifier.
    /// Until it's done, nothing drawn above the Spaces in the meantime shows, so a change made then
    /// plays unseen and only its end appears.
    static func isSwitching(_ display: String) -> Bool {
        guard let calls, let isAnimating else { return false }
        let connection = calls.connection()
        // As it's unplugged, a display has no identifier any longer, only its name (see `NSScreen.notchID`), and Glance would quit
        // if it asked by that (2026-12-31): macOS takes whatever it's given for one.
        let isKnown = UUID(uuidString: display) != nil
        // With one set of Spaces for every display, WindowServer knows them all as "Main".
        return isKnown && isAnimating(connection, display as CFString) || isAnimating(connection, "Main" as CFString)
    }

    /// A desktop's Space and a full-screen app's, among WindowServer's kinds of Space.
    nonisolated private static let desktopKind = 0
    private static let fullScreenKind = 4

    private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let copySpaces: CopySpaces? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        return dlsym(skyLight, "SLSCopyManagedDisplaySpaces").map { unsafeBitCast($0, to: CopySpaces.self) }
    }()

    private typealias CopyFocused = @convention(c) (Int32) -> Unmanaged<CFString>?
    private static let copyFocused: CopyFocused? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        return dlsym(skyLight, "SLSCopyActiveMenuBarDisplayIdentifier").map { unsafeBitCast($0, to: CopyFocused.self) }
    }()

    private typealias SetFocused = @convention(c) (Int32, CFString, UInt64) -> Void
    private typealias EventTime = @convention(c) () -> UInt64
    private static let (setFocused, eventTime): (SetFocused?, EventTime?) = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return (nil, nil) }
        return (
            dlsym(skyLight, "SLSSetActiveMenuBarDisplayIdentifier").map { unsafeBitCast($0, to: SetFocused.self) },
            dlsym(skyLight, "SLSCurrentEventTimestamp").map { unsafeBitCast($0, to: EventTime.self) }
        )
    }()

    private typealias IsAnimating = @convention(c) (Int32, CFString) -> Bool
    private static let isAnimating: IsAnimating? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        return dlsym(skyLight, "SLSManagedDisplayIsAnimating").map { unsafeBitCast($0, to: IsAnimating.self) }
    }()

    private static let space = make(), lowSpace = make()

    /// Made once, shown beside every other Space, and kept for as long as Glance runs.
    private static func make() -> UInt64? {
        guard let calls else { return nil }
        let connection = calls.connection()
        // 1: a plain Space; other kinds have Finder draw the desktop icons in it.
        let space = calls.create(connection, 1, nil)
        guard space != 0 else { return nil }
        // The desktop's level: Int32.max, asked for until 2026-12-10, was turned down, which left it
        // there anyway, under the lock screen.
        calls.setLevel(connection, space, desktopLevel)
        calls.show(connection, [space] as CFArray)
        return space
    }

    private struct Calls {
        typealias Connection = @convention(c) () -> Int32
        typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
        typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Void
        typealias Show = @convention(c) (Int32, CFArray) -> Void
        typealias Windows = @convention(c) (Int32, CFArray, CFArray) -> Void

        let connection: Connection
        let create: Create
        let setLevel: SetLevel
        let show: Show
        let add: Windows
        let remove: Windows
    }

    private static let calls: Calls? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func call<T>(_ name: String, _: T.Type) -> T? {
            dlsym(skyLight, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let connection = call("SLSMainConnectionID", Calls.Connection.self),
            let create = call("SLSSpaceCreate", Calls.Create.self),
            let setLevel = call("SLSSpaceSetAbsoluteLevel", Calls.SetLevel.self),
            let show = call("SLSShowSpaces", Calls.Show.self),
            let add = call("SLSAddWindowsToSpaces", Calls.Windows.self),
            let remove = call("SLSRemoveWindowsFromSpaces", Calls.Windows.self)
        else { return nil }
        return Calls(connection: connection, create: create, setLevel: setLevel, show: show, add: add, remove: remove)
    }()
}
