//
//  MenuBarWindows.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import AppKit
import os

/// What draws the pieces the menu bar's parts give: macOS's own windows with all in them, and the springs they move by, as
/// `MenuBarAgent` has them, with nothing in them that leads to its real ones.
@MainActor final class MenuBarWindows {
    let agent: MenuBarAgent
    /// What's typed into macOS for the look of its menu bar, which this Mac's own has.
    let settings: Any
    /// What there is for a part to go by.
    let world: AnyObject
    fileprivate let surroundings: UnsafeMutableRawPointer
    private let springs: AnyObject, registry: AnyObject, passes: Any, timers: Any

    init(_ agent: MenuBarAgent) throws {
        self.agent = agent
        let controller = try agent.start("MenuBarAgentSettingsController", with: UserDefaults(suiteName: "dev.vibe.Glance.pills")), clock = try agent.new("SystemComponentTimeSource")
        settings = try get(controller, "_defaultSettings")
        springs = try Self.springs(agent, settings, clock)
        registry = try agent.start("ViewDisplayItemControllerRegistry")
        (passes, timers) = (try agent.new("WorkspacePassCounter"), try agent.new("WorkspaceTimerController", ["scheduler": agent.new("RunLoopWorkspaceTimerScheduler")]))
        let cache = try agent.start("MenuBarLayoutCache")
        world =
            try agent.new(
                "ComponentEnvironment",
                [
                    "timeSource": clock, "localizedStrings": agent.new("SystemComponentLocalizedStringSource"), "menuBarLayoutCache": cache,
                    "imageProvider": agent.new("SystemComponentImageProvider"), "animationStateProvider": springs,
                ]) as AnyObject
        // "MacSystemUI.SystemCAContextProvider"
        guard let layers = _typeByName("11MacSystemUI0B17CAContextProviderV"), let connection = fields(layers).first else { throw Missing(name: "SystemCAContextProvider") }
        surroundings = kept(
            try agent.new(
                "DisplayItemEnvironment",
                [
                    "sceneHostingSource": made(agent.type("WorkspaceSceneHostDisplayItemHostingSource"), unsure: true), "privacyIndicatorLayerSource": agent.new("EmptyPrivacyIndicatorProvider"),
                    "caContextProvider": made(layers, [connection.name: Screens.connection]), "menuBarLayoutCache": cache, "gestureCoordinator": agent.start("GestureCoordinator"),
                    "gestureEventHandler": agent.new("GestureEventHandler"), "accessibilityActionEventHandler": agent.new("AccessibilityActionEventHandler"),
                    "backdropLuminanceEventHandler": agent.new("BackdropLuminanceEventHandler"), "viewFrameTracker": agent.start("ViewFrameTracker"), "animatorProvider": springs,
                    "settingsController": controller, "windowServer": agent.new("SystemWindowServer", ["serverPID": getpid(), "connectionID": Screens.connection]),
                    "contextMenuDispatcherHandler": agent.new("ContextMenuDispatcherHandler"), "viewControllerRegistry": registry,
                ]))
        call(agent.springs.start)
    }

    private static func springs(_ agent: MenuBarAgent, _ settings: Any, _ clock: Any) throws -> AnyObject {
        let name = "BackgroundAnimationCoordinator", resolver = "SpringParameterResolver"
        guard let lock = try kind("lockedState", of: agent.type(name)) as? any Locks.Type else { throw Missing(name: "\(name).lockedState") }
        let displays = try kind("displays", of: lock.state)
        let all = try NSScreen.screens.map { screen in
            let display = try Screens.display(screen, agent)
            return (try get(display, "storage.id"), display)
        }
        let state = try made(
            lock.state,
            [
                "resolver": agent.new(resolver, Dictionary(uniqueKeysWithValues: fields(agent.type(resolver)).map { ($0.name, try get(settings, "animations.\($0.name)")) })),
                "caPresentationModifierRegistry": agent.new("AnimatorCAPresentationModifierRegistry"),
                "displays": made(displays, ["displays": dictionary(kind("displays", of: displays), all), "displayChangeSeed": UInt(1)]),
            ])
        return try agent.new(
            name,
            [
                "caDisplayLinkProvider": agent.new("SystemCADisplayLinkProvider"), "backgroundTransactionProvider": agent.new("SystemCABackgroundTransactionProvider"),
                "lockedState": lock.locking(state), "timeSource": clock,
            ]) as AnyObject
    }

    private func call(_ function: UnsafeRawPointer, _ told: UnsafeRawPointer? = nil) { swift_call(function, Unmanaged.passUnretained(springs).toOpaque(), nil, told, nil, nil, nil) }

    /// A change of its windows, and then of what moves in them. `over` are told once that has come to rest, or something newer
    /// has it move on.
    func change(_ go: (_ change: UnsafeRawPointer) throws -> Void, over: [(_ movesOn: Bool) -> Void]) throws {
        let moves = try agent.new("BackgroundAnimationUpdateTransaction") as AnyObject, told = UnsafeRawPointer(Unmanaged.passRetained(moves).toOpaque())
        let change = try agent.new(
            "WorkspaceUpdateTransaction",
            [
                "windowServerTransaction": made(agent.type("Transaction"), ["connectionID": Screens.connection], unsure: true), "backgroundAnimationTransaction": moves,
                "appMenuItemLayoutUpdateTransaction": agent.new("AppKitMenuItemUpdateTransaction"), "passCounter": passes, "backgroundAnimationCoordinator": springs, "timerController": timers,
            ])
        CATransaction.begin()
        try go(kept(change))
        for over in over {
            let name = "TrackedAnimationGroup", group = Unmanaged.passUnretained(try agent.new(name) as AnyObject).toOpaque()
            (group + (try field("completionHandler", of: agent.type(name)).at)).initializeMemory(as: Over.self, to: Over(tell: over))
            call(agent.springs.follow, group)
            swift_call(agent.springs.complete, group, nil, nil, nil, nil, nil)
        }
        if let gone = swift_call(agent.tidy, Unmanaged.passUnretained(registry).toOpaque(), nil, nil, nil, nil, nil) { Unmanaged<AnyObject>.fromOpaque(gone).release() }
        call(agent.springs.run, told)
        CATransaction.commit()
        call(agent.springs.free, told)
    }

    /// A closure in a field is signed as one of the field's own type.
    private struct Over { var tell: ((Bool) -> Void)? }
}

/// One of macOS's own windows, as its code keeps it.
@MainActor final class MenuBarWindow {
    private let windows: MenuBarWindows, keeper = UnsafeMutablePointer<AnyObject?>.allocate(capacity: 1)
    private let does: Conformance, properties: Any.Type

    init(_ item: Any, in windows: MenuBarWindows) throws {
        self.windows = windows
        keeper.initialize(to: nil)
        let agent = windows.agent, type = type(of: item)
        try agent.does("WindowDisplayItemRepresentable", type).call(0, of: kept(item), windows.surroundings, giving: keeper)
        guard let own = keeper.pointee else { throw Missing(name: "\(type).window") }
        does = try agent.does("WindowDisplayItemControlling", Swift.type(of: own))
        properties = try agent.type("WindowDisplayItemControllerProperties", of: type, asking: "WindowDisplayItemRepresentable")
    }

    func show(_ item: Any, on display: Any, space: UInt64, in change: UnsafeRawPointer) throws {
        let agent = windows.agent, spaces = try kind("spaceID", of: properties)
        let all = try made(
            properties, ["display": display, "spaceID": made(spaces, [fields(spaces)[0].name: space]), "accessibilityInfo": agent.new("AccessibilityInfo"), "displayItem": item])
        does.call(1, of: keeper, kept(all), change)
    }

    func close(in change: UnsafeRawPointer) { does.call(2, of: keeper, change) }

    var window: NSWindow? { keeper.pointee.flatMap { try? get($0, "window") as? NSWindow } }
    /// What draws what's in it.
    var content: Any? { keeper.pointee.flatMap { try? get($0, "contentViewController.storage.controller") } }
}

/// The displays, as macOS's own code goes by them.
@MainActor enum Screens {
    private static func own<T>(_ name: String, _: T.Type) -> T {
        unsafeBitCast(dlsym(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW), name), to: T.self)
    }
    static let connection = own("SLSMainConnectionID", (@convention(c) () -> UInt32).self)()

    static func number(_ screen: NSScreen) -> CGDirectDisplayID { (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID() }

    private static func name(_ screen: NSScreen) -> CFString { CFUUIDCreateString(nil, CGDisplayCreateUUIDFromDisplayID(number(screen)).takeRetainedValue()) }

    /// The one that's seen on it.
    static func space(_ screen: NSScreen) -> UInt64 { own("SLSManagedDisplayGetCurrentSpace", (@convention(c) (UInt32, CFString) -> UInt64).self)(connection, name(screen)) }

    static func display(_ screen: NSScreen, _ agent: MenuBarAgent) throws -> Any {
        let number = number(screen), frame = CGDisplayBounds(number), scale = screen.backingScaleFactor, storage = try kind("storage", of: agent.type("Display"))
        return try agent.new(
            "Display",
            [
                "storage": made(
                    storage,
                    [
                        "id": agent.new("DisplayID", ["uuidString": name(screen) as String]), "cgDisplayID": Int32(bitPattern: number), "frame": frame, "layoutFrame": frame,
                        "scale": scale, "devicePixelCounts": CGSize(width: frame.width * scale, height: frame.height * scale), "physicalSize": CGDisplayScreenSize(number),
                        "displayChangeSeed": UInt(1), "hardwareApertureStyle": pick(kind("hardwareApertureStyle", of: storage), "standard"), "isMain": CGMainDisplayID() == number,
                    ])
            ])
    }
}

/// What keeps a value for one thread at a time.
private protocol Locks {
    static var state: Any.Type { get }
    static func locking(_ state: Any) -> Any
}
extension OSAllocatedUnfairLock: Locks {
    static var state: Any.Type { State.self }
    static func locking(_ state: Any) -> Any { OSAllocatedUnfairLock<State>(uncheckedState: state as! State) }
}
