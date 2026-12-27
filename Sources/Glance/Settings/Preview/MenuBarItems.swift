//
//  MenuBarItems.swift
//  Glance
//
//  Created by Gaty on 22/12/2026.
//

import AppKit
import CoreWLAN
import IOKit.ps
import Network
import os

/// The Mac's menu bar, put together as macOS puts it together, for the pictures of it to have the
/// same icons, in the same order, as they come and go (the user, 2026-12-22: "find how macos draws the
/// one im seeing, how everytime gets in, and what menubars are on, then do the same"). Nothing of the
/// screen is captured.
///
/// The bar is MenuBarAgent's, in macOS 27. The system's icons are those Control Center's settings
/// have on, each with its place. Every other icon is a scene of the app it belongs to, which draws it:
/// MenuBarAgent logs each as it joins, with its app, and whether Menu Bar settings let it show
/// (`Creating status item …, isAllowed:`). An app's place is in its own settings, once it's been moved.
/// With Accessibility allowed, every app is asked for its own, which takes a moment where the log takes
/// seconds, and says where each is.
@MainActor
final class MenuBarItems: ObservableObject {
    static let shared = MenuBarItems()

    /// From left to right, without the clock.
    @Published private(set) var icons: [MenuBarIcon] = []
    @Published private(set) var clock = MenuBarClock()
    /// What the system's own say, read again every second while the bar's in sight.
    @Published private(set) var status = MenuBarReading()

    private var watchers = 0
    private var following: Task<Void, Never>?
    private var reader: LogFeed.Reader?
    private var joined = StatusItemLog()
    private var prepared = false
    private var places = MenuBarPlaces()
    private var pictures: [String: StatusItemPicture.Found] = [:]

    /// Reads which apps joined the bar before now, once, off the main thread.
    private func prepare() {
        guard !prepared else { return }
        prepared = true
        // From now on too: what joins or leaves meanwhile isn't missed.
        follow()
        // macOS has every icon drawn anew each time a desktop changes, so the last hour or two have nearly
        // all of them, in a second or so; the rest, and their order, come after.
        for minutes in [100, nil] {
            Task {
                var before = await Task.detached(priority: .userInitiated) { StatusItemLog.read(minutes: minutes) }.value
                before.add(joined)
                joined = before
                refresh()
            }
        }
        refresh()
    }

    /// A picture of the menu bar has come into sight.
    func watch() {
        watchers += 1
        prepare()
        guard following == nil else { return }
        following = Task { [weak self] in
            // Every app that's open is asked until some answer; from then on those with an icon, and those
            // the log says have come in.
            var askAll = Date.distantPast
            while !Task.isCancelled {
                guard let self else { return }
                if reader == nil { follow() }
                let trusted = AXIsProcessTrusted()
                let all = askAll < .now
                let apps = all ? NSWorkspace.shared.runningApplications.map(\.processIdentifier) : Array(Set(joined.shown.map(\.pid)).union(places.apps.keys))
                let (read, status) = await Task.detached(priority: .userInitiated) { (MenuBarPlaces.read(apps: trusted ? apps : []), MenuBarReading.read()) }.value
                guard !Task.isCancelled else { return }
                if !trusted { places = MenuBarPlaces() } else if !read.system.isEmpty { places = read.keeping(places) }
                if trusted, all { askAll = read.apps.isEmpty ? .now + 10 : .distantFuture }
                if status != self.status { self.status = status }
                // Glance's own icon never needs Accessibility: its window is here.
                let own = NSApp.windows.filter { $0.className == "NSStatusBarWindow" && $0.frame.width > 0 }.compactMap { MenuBarPlaces.fromEnd($0.frame.midX) }
                if !own.isEmpty, !places.system.isEmpty { (places.apps[getpid()], places.names[getpid()]) = (own.map { MenuBarPlaces.Spot(place: $0) }, Self.glance) }
                refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// One has gone; with none left, only what joins and leaves is still heard.
    func unwatch() {
        watchers = max(0, watchers - 1)
        guard watchers == 0 else { return }
        following?.cancel()
        following = nil
    }

    private func follow() {
        guard reader == nil else { return }
        reader = LogFeed.shared.read(.menuBar) { line in
            guard let entry = StatusItemLog.Entry(line) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let items = MenuBarItems.shared
                    items.joined.add(entry)
                    items.refresh()
                }
            }
        } ended: {
            MenuBarItems.shared.reader = nil
        }
    }

    private func refresh() {
        let kept = Self.settings(of: "com.apple.controlcenter")
        // Until the bar can be read, the settings say what's on.
        let system = places.system.isEmpty ? MenuBarItem.shown(in: kept, hasBattery: BatteryWatch.hasBattery) : Array(places.system.keys)
        var icons = system.map { item in
            (icon: MenuBarIcon(id: item.rawValue, kind: .system(item)), place: places.system[item] ?? (kept[MenuBarItem.position + item.rawValue] as? NSNumber)?.doubleValue ?? 0)
        } as [(icon: MenuBarIcon, place: Double?)]
        var hasOwn = false
        for app in places.apps(with: joined) where Self.isRunning(app.pid, as: app.name) {
            let seen = places.apps[app.pid] ?? []
            for turn in 0..<app.icons {
                let spot = turn < seen.count ? seen[turn] : nil
                // Its own settings have its place once it's been moved, by its number.
                let place = spot?.place ?? (Self.settings(of: app.name)[MenuBarItem.position + "Item-\(turn)"] as? NSNumber)?.doubleValue
                let id = "\(app.pid) \(turn)"
                if app.name == Self.glance {
                    hasOwn = true
                    icons.append((MenuBarIcon(id: id, kind: .glance), place))
                } else {
                    let picture = picture(of: app.name, at: NSRunningApplication(processIdentifier: app.pid)?.bundleURL)
                    icons.append((MenuBarIcon(id: id, kind: .app(app.name), picture: picture?.image, isOwn: picture?.isOwn ?? false, title: spot?.title, width: (spot?.width).map { CGFloat($0) }), place))
                }
            }
        }
        // Glance's own is always there, whatever the log kept.
        if !hasOwn { icons.append((MenuBarIcon(id: Self.glance, kind: .glance), nil)) }
        let order = MenuBarOrder.sorted(icons)
        if order != self.icons { self.icons = order }
        let clock = MenuBarClock(Self.settings(of: "com.apple.menuextra.clock"))
        if clock != self.clock { self.clock = clock }
    }

    private static let glance = "dev.vibe.Glance"

    /// Still open, and still the one the log named, whose number another may have by now.
    private static func isRunning(_ pid: pid_t, as name: String) -> Bool {
        guard kill(pid, 0) == 0 || errno == EPERM else { return false }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.map { $0 == name } ?? true
    }

    private func picture(of app: String, at url: URL?) -> StatusItemPicture.Found? {
        if let known = pictures[app] { return known }
        guard let found = StatusItemPicture.symbol(of: app) ?? url.flatMap(StatusItemPicture.find) else { return nil }
        pictures[app] = found
        return found
    }

    /// An app's settings, as they are now.
    static func settings(of app: String) -> [String: Any] {
        let domain = app as CFString
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyMultiple(nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
    }
}

/// One icon in the menu bar.
struct MenuBarIcon: Identifiable, Equatable {
    enum Kind: Equatable {
        case system(MenuBarItem)
        case glance
        case app(String)
    }

    let id: String
    let kind: Kind
    var picture: NSImage?
    /// The picture is the one the app ships for the bar, not its own icon in its place.
    var isOwn = false
    /// The words an app has there, if any.
    var title: String?
    /// How wide the app makes it, where that's known.
    var width: CGFloat?
}

/// From left to right, as macOS orders them.
enum MenuBarOrder {
    /// By how far each is from the bar's right end, the furthest first. One without a place came in
    /// left of all the rest, the newest leftmost: `icons` has them in the order they came in.
    static func sorted(_ icons: [(icon: MenuBarIcon, place: Double?)]) -> [MenuBarIcon] {
        icons.enumerated().sorted { a, b in
            switch (a.element.place, b.element.place) {
            case (let one?, let other?): one != other ? one > other : a.offset < b.offset
            case (nil, _?): true
            case (_?, nil): false
            case (nil, nil): a.offset > b.offset
            }
        }.map(\.element.icon)
    }
}

/// Where each icon is, read off the bar itself, which takes Accessibility.
struct MenuBarPlaces: Equatable, Sendable {
    /// An app's icon: how far its middle is from the bar's right end, how wide it is, and its words.
    struct Spot: Equatable, Sendable {
        var place: Double
        var width: Double?
        var title: String?
    }

    var system: [MenuBarItem: Double] = [:]
    /// An app's own, in the order it added them.
    var apps: [pid_t: [Spot]] = [:]
    var names: [pid_t: String] = [:]
    /// The apps that answered, with an icon or without.
    var asked: Set<pid_t> = []

    /// The apps with an icon, and how many each has: as an app that was asked says, and as the log has
    /// it for any other, in the order they joined.
    func apps(with log: StatusItemLog) -> [(pid: pid_t, name: String, icons: Int)] {
        var logged: [(pid: pid_t, name: String, icons: Int)] = []
        for item in log.shown {
            if let at = logged.firstIndex(where: { $0.pid == item.pid }) { logged[at].icons += 1 } else { logged.append((item.pid, item.app, 1)) }
        }
        let known = Set(logged.map(\.pid))
        return logged.compactMap { app in
            if let seen = apps[app.pid] { return (app.pid, app.name, seen.count) }
            return asked.contains(app.pid) ? nil : app
        } + apps.filter { !known.contains($0.key) }.sorted { $0.key < $1.key }.map { ($0.key, names[$0.key] ?? "", $0.value.count) }
    }

    /// With what was read before of the apps too busy to answer this time. Under a full-screen app none
    /// says it has an icon, and what all of them last said stands.
    func keeping(_ before: MenuBarPlaces) -> MenuBarPlaces {
        var all = self
        if apps.isEmpty { all.asked = [] }
        for (pid, spots) in before.apps where !all.asked.contains(pid) { (all.apps[pid], all.names[pid]) = (spots, before.names[pid]) }
        return all
    }

    /// Every app at once, as each takes its own time to answer.
    nonisolated static func read(apps: [pid_t]) -> MenuBarPlaces {
        var places = MenuBarPlaces()
        guard !apps.isEmpty, AXIsProcessTrusted() else { return places }
        let bar = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first?.processIdentifier
        for item in items(of: bar) {
            // Each of the system's is inside a view of its own.
            for element in [item] + (SystemNotices.value(item, kAXChildrenAttribute) as? [AXUIElement] ?? []) {
                guard let name = SystemNotices.value(element, kAXIdentifierAttribute) as? String, let kind = MenuBarItem(extra: name), let place = place(of: element)
                else { continue }
                places.system[kind] = place
            }
        }
        let answers = OSAllocatedUnfairLock<[pid_t: [Spot]]>(initialState: [:])
        DispatchQueue.concurrentPerform(iterations: apps.count) { at in
            guard apps[at] != getpid(), apps[at] != bar, let found = spots(of: apps[at]) else { return }
            answers.withLock { $0[apps[at]] = found }
        }
        for (pid, spots) in answers.withLock({ $0 }) {
            places.asked.insert(pid)
            guard !spots.isEmpty else { continue }
            places.apps[pid] = spots
            places.names[pid] = name(of: pid)
        }
        return places
    }

    /// Nil from an app too busy to answer.
    nonisolated private static func spots(of pid: pid_t) -> [Spot]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var value: CFTypeRef?
        let answer = AXUIElementCopyAttributeValue(app, kAXExtrasMenuBarAttribute as CFString, &value)
        guard answer != .cannotComplete else { return nil }
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return [] }
        return (SystemNotices.value(value as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []).compactMap { item in
            guard let frame = frame(of: item), let place = fromEnd(frame.midX) else { return nil }
            return Spot(place: place, width: frame.width, title: SystemNotices.value(item, kAXTitleAttribute) as? String)
        }
    }

    /// As the log has it: one of macOS's own services has no bundle to name it.
    nonisolated private static func name(of pid: pid_t) -> String {
        let app = NSRunningApplication(processIdentifier: pid)
        return app?.bundleIdentifier ?? (app?.executableURL?.lastPathComponent).map { "com.apple." + $0 } ?? ""
    }

    nonisolated private static func items(of pid: pid_t?) -> [AXUIElement] {
        guard let pid else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let bar = SystemNotices.value(app, kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        return SystemNotices.value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    nonisolated private static func place(of element: AXUIElement) -> Double? { frame(of: element).flatMap { fromEnd($0.midX) } }

    nonisolated private static func frame(of element: AXUIElement) -> CGRect? {
        guard let value = SystemNotices.value(element, "AXFrame"), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &frame), frame.width > 0 else { return nil }
        return frame
    }

    /// How far a place across the displays is from the right end of the one it's on.
    nonisolated static func fromEnd(_ x: Double) -> Double? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).map(CGDisplayBounds).first { $0.minX <= x && x < $0.maxX }.map { $0.maxX - x }
    }
}

/// Which apps have an icon in the bar, from what MenuBarAgent logs as each joins and leaves.
struct StatusItemLog: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        let scene: String
        let app: String
        let pid: pid_t
        /// What Menu Bar settings say of it.
        var allowed = true
        /// The bar has had it draw itself, which it only has one do that shows: the input menu joins
        /// too on a Mac with one keyboard, and never shows.
        var drawn = false
    }

    enum Event: Equatable, Sendable {
        case joined(scene: String, app: String, pid: pid_t)
        case drawn(scene: String, app: String, pid: pid_t)
        /// What Menu Bar settings say of the one that joins next.
        case allowed(Bool)
        case left(scene: String)
    }

    struct Entry: Equatable, Sendable {
        let event: Event

        /// From a line of `log … --style ndjson`.
        init?(_ line: Data) {
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let message = object["eventMessage"] as? String else { return nil }
            self.init(message: message)
        }

        init?(message: String) {
            if let match = message.firstMatch(of: #/^Creating status item [0-9A-F-]+, isAllowed: (true|false)/#) {
                event = .allowed(match.1 == "true")
            } else if let match = message.firstMatch(of: Self.connected), let pid = pid_t(match.4) {
                let scene = String(match.1), app = String(match.3)
                if let variant = match.2 {
                    // The one shown while it's being moved tells nothing.
                    guard variant.contains("Snapshot") else { return nil }
                    event = .drawn(scene: scene, app: app, pid: pid)
                } else {
                    event = .joined(scene: scene, app: app, pid: pid)
                }
            } else if let match = message.firstMatch(of: #/appkit\.status-items:([0-9A-F-]{36})\] Sending scene destroy/#) {
                event = .left(scene: String(match.1))
            } else {
                return nil
            }
        }

        /// An app is `app<application.com.example.App.24.25(501)>:856`, one of macOS's own services
        /// `osservice<com.apple.Example(501)>:843`.
        nonisolated(unsafe) private static let connected =
            #/appkit\.status-items:([0-9A-F-]{36})(-Variant\[[^\]]*\])?\] Client process connected: \[[a-z]+<(?:application\.)?([A-Za-z0-9_.-]+?)(?:\.\d+\.\d+[^>(]*)?(?:\([^)]*\))?>:(\d+)\]/#
    }

    /// What MenuBarAgent says, in the words `LogFeed` looks for.
    static let predicate = """
        process == "MenuBarAgent" AND ((eventMessage CONTAINS "com.apple.appkit.status-items:" AND \
        (eventMessage CONTAINS "Client process connected" OR eventMessage CONTAINS "Sending scene destroy")) OR eventMessage BEGINSWITH "Creating status item ")
        """

    /// In the order they joined.
    private(set) var items: [Item] = []
    /// The scenes that have left, which nothing read later brings back.
    private var gone: Set<String> = []
    private var nextAllowed = true

    /// The apps in the order each first joined: one opened again gets the place it had.
    private var turns: [String] = []

    var shown: [Item] {
        let turn = Dictionary(uniqueKeysWithValues: turns.enumerated().map { ($0.element, $0.offset) })
        return items.filter { $0.allowed && $0.drawn }.enumerated()
            .sorted { (turn[$0.element.app] ?? .max, $0.offset) < (turn[$1.element.app] ?? .max, $1.offset) }.map(\.element)
    }

    mutating func add(_ entry: Entry) {
        switch entry.event {
        case .joined(let scene, let app, let pid):
            if !turns.contains(app) { turns.append(app) }
            items.removeAll { $0.scene == scene }
            items.append(Item(scene: scene, app: app, pid: pid, allowed: nextAllowed))
            nextAllowed = true
        case .drawn(let scene, let app, let pid):
            guard let at = items.firstIndex(where: { $0.scene == scene }) else {
                // It joined before the log goes back to.
                if !turns.contains(app) { turns.append(app) }
                return items.append(Item(scene: scene, app: app, pid: pid, drawn: true))
            }
            // Turned on since in Menu Bar settings, if it wasn't.
            (items[at].allowed, items[at].drawn) = (true, true)
        case .allowed(let allowed):
            nextAllowed = allowed
        case .left(let scene):
            items.removeAll { $0.scene == scene }
            gone.insert(scene)
        }
    }

    /// What came after, on top, each that was there already keeping its turn.
    mutating func add(_ later: StatusItemLog) {
        items.removeAll { later.gone.contains($0.scene) }
        gone.formUnion(later.gone)
        turns += later.turns.filter { !turns.contains($0) }
        for item in later.items {
            if let at = items.firstIndex(where: { $0.scene == item.scene }) { items[at] = item } else { items.append(item) }
        }
    }

    /// How long MenuBarAgent has run, in seconds; a day if that can't be told.
    private static var age: Double {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first?.processIdentifier else { return 86_400 }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 86_400 }
        return max(0, Date.now.timeIntervalSince1970 - Double(info.pbi_start_tvsec)) + 60
    }

    /// What was logged in the last `minutes`; without them, everything since MenuBarAgent started, a day
    /// at most, which takes a few seconds.
    static func read(minutes: Int? = nil) -> StatusItemLog {
        var log = StatusItemLog()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = ["show", "--last", "\(minutes ?? Int(min(age, 86_400) / 60) + 1)m", "--style", "ndjson", "--predicate", predicate]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return log }
        let all = output.fileHandleForReading.readDataToEndOfFile()
        for line in all.split(separator: 0x0A) { if let entry = Entry(Data(line)) { log.add(entry) } }
        return log
    }
}

/// The picture an app has for its icon in the menu bar, from the app itself; its own icon, as Menu Bar
/// settings show it, for one that has none by itself, as when it draws it in code.
@MainActor
enum StatusItemPicture {
    /// No taller than macOS lets one be.
    static let tallest: CGFloat = 22

    struct Found {
        let image: NSImage
        /// Made for the menu bar.
        let isOwn: Bool
    }

    static func find(in app: URL) -> Found? {
        guard let bundle = Bundle(url: app) else { return nil }
        for name in names(in: bundle) {
            guard let image = bundle.image(forResource: name)?.copy() as? NSImage, image.size.width > 0, image.size.height > 0 else { continue }
            if image.size.height > tallest { image.size = CGSize(width: image.size.width * 18 / image.size.height, height: 18) }
            image.isTemplate = image.isTemplate || isPlain(image)
            return Found(image: image, isOwn: true)
        }
        guard let icon = NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false)).copy() as? NSImage else { return nil }
        icon.size = CGSize(width: 18, height: 18)
        return Found(image: icon, isOwn: false)
    }

    /// The one a service of macOS's draws, at the size and weight macOS gives a symbol there.
    static func symbol(of app: String) -> Found? {
        guard let name = system[app], let image = SystemSymbol.image(name)?.withSymbolConfiguration(.init(pointSize: 13, weight: .medium)) else { return nil }
        image.isTemplate = true
        return Found(image: image, isOwn: true)
    }

    /// macOS's own that aren't Control Center's, which draw symbols: Game Mode's is a rocket.
    private static let system = [
        "com.apple.GamePolicyAgent": "rocket.fill", "com.apple.TextInputMenuAgent": "keyboard", "com.apple.Siri": "siri", "com.apple.Spotlight": "magnifyingglass",
        "com.apple.systemuiserver": "clock.arrow.trianglehead.counterclockwise.rotate.90", "com.apple.ScriptMenuApp": "applescript",
    ]

    /// The likeliest first.
    private static func names(in bundle: Bundle) -> [String] {
        var all = Set<String>()
        if let folder = bundle.resourceURL, let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) {
            for file in files where ["png", "pdf", "tiff", "tif", "svg", "heic"].contains((file as NSString).pathExtension.lowercased()) {
                all.insert((file as NSString).deletingPathExtension.replacing(#/@[23]x$/#, with: ""))
            }
        }
        if let catalog = bundle.url(forResource: "Assets", withExtension: "car") { all.formUnion(AssetNames.all(in: catalog)) }
        return best(of: all)
    }

    nonisolated static func best(of names: Set<String>) -> [String] {
        func score(_ name: String) -> Int? {
            let plain = name.lowercased().filter { $0.isLetter }
            let kinds = ["menubaricon", "statusbaricon", "statusitemicon", "trayicon", "menubar", "statusbar", "statusitem", "statusicon", "menuicon", "menubarextra"]
            guard let kind = kinds.firstIndex(where: { plain.contains($0) }) else { return nil }
            // Another state's, or another build's.
            let other = ["dev", "beta", "debug", "active", "disabled", "off", "error", "alert", "unread", "badge", "highlight", "selected", "pressed", "paused", "update", "dark", "white"]
            let states = other.filter { plain.contains($0) }.count
            return states * 1000 + kind * 100 + (plain.contains("template") ? 0 : 10) + min(plain.count, 9)
        }
        return names.compactMap { name in score(name).map { (name, $0) } }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.0)
    }

    /// Black, white and gray only, as one that takes the bar's own color is drawn.
    private static func isPlain(_ image: NSImage) -> Bool {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        let bitmap = NSBitmapImageRep(cgImage: picture)
        let step = max(1, bitmap.pixelsWide / 24)
        for x in stride(from: 0, to: bitmap.pixelsWide, by: step) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: step) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.2 else { continue }
                if color.saturationComponent > 0.25, color.brightnessComponent > 0.2 { return false }
            }
        }
        return true
    }
}

/// The names of the pictures in an app's asset catalog, by CoreUI, which reads them for every app;
/// none where it isn't as expected.
private enum AssetNames {
    static func all(in catalog: URL) -> [String] {
        let start = NSSelectorFromString("initWithURL:error:"), names = NSSelectorFromString("allImageNames")
        guard let kind = NSClassFromString("CUICatalog") as? NSObject.Type, kind.instancesRespond(to: start), kind.instancesRespond(to: names),
            let empty = (kind as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(), let method = class_getMethodImplementation(kind, start)
        else { return [] }
        typealias Start = @convention(c) (AnyObject, Selector, NSURL, UnsafeMutablePointer<NSError?>?) -> AnyObject?
        let opened = unsafeBitCast(method, to: Start.self)(empty, start, catalog as NSURL, nil)
        return opened?.perform(names)?.takeUnretainedValue() as? [String] ?? []
    }
}

/// The menu bar's clock, as Clock settings have it.
struct MenuBarClock: Equatable {
    var weekday = true
    var date = true
    var seconds = false
    var dayPeriod = true
    var analog = false

    init() {}

    init(_ kept: [String: Any]) {
        func on(_ key: String, _ first: Bool) -> Bool { (kept[key] as? NSNumber)?.boolValue ?? first }
        weekday = on("ShowDayOfWeek", true)
        // 0 when there's room, 1 always, 2 never.
        date = (kept["ShowDate"] as? NSNumber)?.intValue != 2
        seconds = on("ShowSeconds", false)
        dayPeriod = on("ShowAMPM", true)
        analog = on("IsAnalog", false)
    }

    /// The day, then the time a little apart from it.
    func text(at now: Date) -> String {
        var day = Date.FormatStyle.dateTime
        if weekday { day = day.weekday(.abbreviated) }
        if date { day = day.day().month(.abbreviated) }
        var time = Date.FormatStyle.dateTime.hour(dayPeriod ? .defaultDigits(amPM: .abbreviated) : .defaultDigits(amPM: .omitted)).minute()
        if seconds { time = time.second() }
        let clock = now.formatted(time)
        guard weekday || date else { return clock }
        return now.formatted(day).replacingOccurrences(of: ",", with: "") + "  " + clock
    }
}

/// What the system's own icons say, besides the sound's, which is heard as it changes.
struct MenuBarReading: Equatable {
    var wifi = "wifi"
    /// How many of its three bars are lit.
    var wifiBars = 3
    var battery: BatteryWatch.Reading?
    var showsPercentage = false
    var lowPower = false
    /// macOS warns that the battery's low.
    var isLow = false

    /// As of now; none of it takes permission.
    static func read() -> MenuBarReading {
        let interface = CWWiFiClient.shared().interface(), path = MenuBarItem.network.currentPath
        let signal = interface?.rssiValue() ?? 0
        return MenuBarReading(
            wifi: interface?.powerOn() == false ? "wifi.slash" : path.isExpensive ? "personalhotspot" : "wifi",
            wifiBars: signal == 0 && path.status != .satisfied ? 0 : bars(at: signal),
            battery: BatteryWatch.read(),
            showsPercentage: CFPreferencesCopyValue(
                "BatteryShowPercentage" as CFString, "com.apple.controlcenter" as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
                as? Bool ?? false,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, isLow: IOPSGetBatteryWarningLevel() != kIOPSLowBatteryWarningNone)
    }

    /// By the signal's strength in dBm, in Control Center's own reckoning: all three from -69 up, two down
    /// to -84. Without a signal to go by, all of them.
    static func bars(at signal: Int) -> Int {
        guard signal != 0 else { return 3 }
        let x = Double(signal) + 77.5
        return min(max(Int(((x / (2 * (x * x + 450).squareRoot()) + 0.5) * 3).rounded(.up)), 0), 3)
    }
}

/// The system's own icons, by the names Control Center's settings have for them.
enum MenuBarItem: String, CaseIterable {
    case voiceControl = "VoiceControl", accessibility = "AccessibilityShortcuts", hearing = "Hearing", recognition = "MusicRecognition", faceTime = "FaceTime"
    case timer = "Timer", nowPlaying = "NowPlaying", energy = "EnergyMode", user = "UserSwitcher", bluetooth = "Bluetooth", airDrop = "AirDrop"
    case display = "Display", keyboardBrightness = "KeyboardBrightness", screenMirroring = "ScreenMirroring", focus = "FocusModes", wifi = "WiFi"
    case sound = "Sound", battery = "Battery", timeMachine = "TimeMachine", vpn = "VPN", spotlight = "Spotlight"
    case controlCenter = "BentoBox-0", secondControlCenter = "BentoBox-1", thirdControlCenter = "BentoBox-2"

    /// By what the bar calls it, `com.apple.menuextra.…`.
    init?(extra: String) {
        guard extra.hasPrefix("com.apple.menuextra.") else { return nil }
        switch extra.dropFirst("com.apple.menuextra.".count) {
        case "wifi": self = .wifi
        case "sound": self = .sound
        case "battery": self = .battery
        case "controlcenter": self = .controlCenter
        case "controlcenter-1": self = .secondControlCenter
        case "controlcenter-2": self = .thirdControlCenter
        case "bluetooth": self = .bluetooth
        case "airdrop": self = .airDrop
        case "display": self = .display
        case "keyboard-brightness": self = .keyboardBrightness
        case "screen-mirroring": self = .screenMirroring
        case "focusmode": self = .focus
        case "now-playing": self = .nowPlaying
        case "timer": self = .timer
        case "user": self = .user
        case "hearing": self = .hearing
        case "accessibility-shortcuts": self = .accessibility
        case "musicrecognition": self = .recognition
        case "faceTime": self = .faceTime
        case "voice-control": self = .voiceControl
        case "energy-mode": self = .energy
        case "TimeMachine": self = .timeMachine
        case "vpn": self = .vpn
        default: return nil
        }
    }

    /// From left to right. A Mac whose menu bar was never changed keeps nothing: macOS's own.
    static func shown(in kept: [String: Any], hasBattery: Bool) -> [MenuBarItem] {
        let known = allCases.filter { kept[visible + $0.rawValue] != nil }
        guard !known.isEmpty else { return [.battery, .wifi, .spotlight, .controlCenter].filter { $0 != .battery || hasBattery } }
        // Its place is how far it is from the right end.
        func place(_ item: MenuBarItem) -> Double { (kept[position + item.rawValue] as? NSNumber)?.doubleValue ?? 0 }
        return known.filter { (kept[visible + $0.rawValue] as? NSNumber)?.boolValue == true && ($0 != .battery || hasBattery) }
            .enumerated().sorted { (place($0.element), $1.offset) > (place($1.element), $0.offset) }.map(\.element)
    }

    static let visible = "NSStatusItem VisibleCC "
    static let position = "NSStatusItem Preferred Position "

    /// As macOS draws it now.
    @MainActor var symbol: String {
        switch self {
        case .display: "sun.max.fill"
        case .keyboardBrightness: "light.max"
        case .screenMirroring: "rectangle.on.rectangle"
        case .focus: "moon.fill"
        case .wifi: MenuBarItems.shared.status.wifi
        case .sound: AudioOutput.shared.menuBarSymbol
        case .battery: "battery.100percent"
        case .spotlight: "magnifyingglass"
        case .controlCenter, .secondControlCenter, .thirdControlCenter: "switch.2"
        case .bluetooth: "bluetooth"
        case .airDrop: "airdrop"
        case .nowPlaying: "play.fill"
        case .timer: "timer"
        case .user: "person.crop.circle"
        case .hearing: "ear"
        case .accessibility: "accessibility"
        case .recognition: "shazam.logo.fill"
        case .faceTime: "video.fill"
        case .voiceControl: "mic.fill"
        case .energy: "bolt.fill"
        case .timeMachine: "clock.arrow.trianglehead.counterclockwise.rotate.90"
        case .vpn: "network.badge.shield.half.filled"
        }
    }

    /// How wide macOS makes it.
    var width: CGFloat {
        switch self {
        case .battery, .controlCenter, .secondControlCenter, .thirdControlCenter: 26
        default: 22
        }
    }

    /// An iPhone's hotspot has its own icon in Wi-Fi's place.
    static let network: NWPathMonitor = {
        let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
        monitor.start(queue: .global(qos: .utility))
        return monitor
    }()
}
