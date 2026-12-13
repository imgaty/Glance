//
//  StatusBar.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import Combine
import SwiftUI

/// Facts build.sh stamps into Info.plist, so a running copy knows where it came from.
enum BuildInfo {
    static var sourceDirectory: URL? {
        string("GlanceSourceDirectory").map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
    private static var date: String? { string("GlanceBuildDate") }
    /// When it was built, as the Mac writes a date: written as ISO 8601 since 2026-12-13, as
    /// it stood before that.
    static var built: String? {
        guard let date else { return nil }
        guard let parsed = try? Date(date, strategy: .iso8601) else { return date }
        return parsed.formatted(date: .long, time: .standard)
    }
    static var version: String { string("CFBundleShortVersionString") ?? "1.0" }

    private static func string(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }
}

/// The menu bar button. Clicked, it opens a menu made as Control Center's are (the Wi-Fi menu's
/// among them): "Glance" with a switch that turns the notch off on every display (to get it out of
/// the way for a while), then Check for Updates…, Settings and Quit, with Rebuild in builds made
/// from source. The icon gets a slash while the notch is off. Right-clicking the notch shows the
/// same choices as an ordinary menu.
@MainActor
final class StatusBarController: NSObject {
    /// For the notch's right-click.
    let menu = NSMenu()
    var onOpenSettings: (() -> Void)?
    var canLaunchActivity: (() -> Bool)?
    var onRecognizeMusic: (() -> Void)?
    var onOpenShortcut: ((UUID) -> Void)?
    /// A named command captured from the notch under the pointer when the menu opens.
    var putAway: (() -> (title: String, action: () -> Void)?)?
    private var offeredPutAway: (() -> Void)?

    /// Square, as an icon in the menu bar is: macOS's pill around it comes out the size of the
    /// system's own icons', and the icons beside it as far away. Any wider, the pill is wider still.
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let updatesItem = NSMenuItem(title: String(localized: "Check for Updates…"), action: #selector(updatesFromMenu), keyEquivalent: "")
    private let rebuildItem = NSMenuItem(title: "Rebuild", action: #selector(rebuildFromMenu), keyEquivalent: "")
    private var canCheckWatch: AnyCancellable?
    private var updateWatch: AnyCancellable?
    private var buildProcess: Process?
    private var enabledWatch: NSKeyValueObservation?
    private var pressWatch: Any?
    private var icon: StatusIcon?
    private let panel = StatusPanel()
    private let state = StatusMenuState()

    override init() {
        super.init()
        statusItem.button?.toolTip = "Glance"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(clicked)
        if let button = statusItem.button { icon = StatusIcon(button: button, symbol: Self.notchIcon) }
        // Opened on the press, as a menu opens, and the press goes no further: held down, the button
        // would light up in a gray pill of its own.
        pressWatch = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, event.window === statusItem.button?.window else { return event }
            MainActor.assumeIsolated { self.clicked() }
            return nil
        }

        let settings = NSMenuItem(title: String(localized: "Glance Settings…"), action: #selector(settingsFromMenu), keyEquivalent: "")
        settings.target = self
        updatesItem.target = self
        rebuildItem.target = self
        let quit = NSMenuItem(title: String(localized: "Quit Glance"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.autoenablesItems = false
        menu.delegate = self
        menu.addItem(updatesItem)
        state.canRebuild = BuildInfo.sourceDirectory != nil
        if state.canRebuild {
            menu.addItem(rebuildItem)
            menu.addItem(benchItem())
        }
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(quit)
        if #available(macOS 27, *) {
            for item in menu.items { item.preferredImageVisibility = .hidden }
        }

        // It opens Settings, so it's there whenever Glance can update, busy or not.
        canCheckWatch = Updater.shared.$isAvailable.sink { [weak self] can in self?.updatesItem.isEnabled = can }
        Updater.shared.onShow = { [weak self] in self?.showUpdates() }
        // The icon in the accent color, and Update… in the menus, while a new version waits.
        updateWatch = Updater.shared.$foundVersion.sink { [weak self] version in
            self?.icon?.setTinted(version != nil)
            self?.updatesItem.title = StatusMenu.updatesTitle(waiting: version != nil)
        }
        panel.onClose = { [weak self] window in self?.statusItem.endPresenting(window) }

        // A slash across the icon while the notch is off.
        enabledWatch = UserDefaults.standard.observe(\.notchEnabled, options: [.initial]) { [weak self] defaults, _ in
            let on = defaults.notchEnabled
            Task { @MainActor in self?.icon?.setSlashed(!on) }
        }
    }

    @objc private func clicked() {
        guard let button = statusItem.button else { return }
        if panel.isShown { return panel.close() }
        state.lit = nil
        panel.show(
            below: button,
            content: StatusMenu(state: state) { [weak self] in self?.perform($0) },
            onKey: { [weak self] in self?.key($0) ?? false })
        if let window = panel.window {
            statusItem.beginPresenting(window) { [weak self] in self?.panel.close() }
        }
    }

    /// A row chosen. The switch flips and the menu stays, as Control Center's do; anything else
    /// closes it first.
    private func perform(_ action: StatusMenu.Action) {
        if action == .toggle {
            UserDefaults.standard.set(!UserDefaults.standard.notchEnabled, forKey: Preferences.notchEnabled)
            return
        }
        panel.close()
        switch action {
        case .toggle: break
        case .checkForUpdates: openUpdates()
        case .rebuild: rebuild()
        case .settings: onOpenSettings?()
        case .quit: NSApp.terminate(nil)
        }
    }

    /// The keys, as a menu takes them: the up and down arrows go from row to row, Return, Enter or
    /// Space chooses the row lit, and a letter goes to the next row starting with it. Escape is the
    /// panel's own; with no row lit, Space is the switch's, if it has the focus.
    private func key(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        let rows = StatusMenu.rows(state, canCheck: Updater.shared.isAvailable, updateWaiting: Updater.shared.foundVersion != nil)
        let next: StatusMenu.Action?
        switch event.specialKey {
        case .downArrow?: next = StatusMenu.step(rows, from: state.lit, by: 1)
        case .upArrow?: next = StatusMenu.step(rows, from: state.lit, by: -1)
        case .carriageReturn?, .enter?:
            guard let lit = state.lit else { return true }
            perform(lit)
            return true
        case nil where event.charactersIgnoringModifiers == " ":
            guard let lit = state.lit else { return false }
            perform(lit)
            return true
        case nil:
            guard let letter = event.charactersIgnoringModifiers, letter.count == 1, letter.first?.isLetter == true,
                let found = StatusMenu.typed(letter, in: rows, from: state.lit)
            else { return false }
            next = found
        default:
            return false
        }
        guard let next else { return true }
        state.lit = next
        // VoiceOver says where the keys went, as it does in a menu.
        let row = rows.first { $0.action == next }
        let words = next == .toggle ? (UserDefaults.standard.notchEnabled ? String(localized: "Glance, on") : String(localized: "Glance, off")) : row?.title ?? ""
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        return true
    }

    @objc private func updatesFromMenu() { openUpdates() }

    /// Check for Updates… opens Settings on Software Update, where Glance looks, as the Apple menu's
    /// Software Update badge opens System Settings there.
    private func openUpdates() {
        showUpdates()
        Updater.shared.checkForUpdates()
    }

    private func showUpdates() {
        SettingsPane.last = .general
        SettingsCommands.shared.open(SettingsPlace(.softwareUpdate))
        onOpenSettings?()
    }
    @objc private func recognizeMusicFromMenu() {
        guard canLaunchActivity?() == true, UserDefaults.standard.bool(forKey: Preferences.activityRecognition) else { return }
        onRecognizeMusic?()
    }
    @objc private func rebuildFromMenu() { rebuild() }

    /// Each live activity to try alone, in a build from source (see `ActivityBench`), and none.
    private func benchItem() -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: "Try a Live Activity"), action: nil, keyEquivalent: "")
        let scenes = NSMenu()
        scenes.autoenablesItems = false
        func entry(_ title: String, tries chosen: [ActivityBench.Scene], on: Bool) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: #selector(benchFromMenu), keyEquivalent: "")
            entry.target = self
            entry.representedObject = chosen.map(\.rawValue)
            entry.state = on ? .on : .off
            return entry
        }
        let first = ActivityBench.scene
        // Grouped, each group under its label.
        for (index, group) in ActivityBench.Scene.groups.enumerated() {
            if index > 0 { scenes.addItem(.separator()) }
            scenes.addItem(.sectionHeader(title: group.label))
            for scene in group.scenes { scenes.addItem(entry(scene.title, tries: [scene], on: scene == first)) }
        }
        scenes.addItem(.separator())
        // A second beside the first, the most the notch shows; chosen again, it goes.
        let second = NSMenuItem(title: String(localized: "Add a Second"), action: nil, keyEquivalent: "")
        second.isEnabled = first != nil
        if let first {
            let others = NSMenu()
            others.autoenablesItems = false
            for (index, group) in ActivityBench.Scene.groups.enumerated() {
                let choices = group.scenes.filter { ActivityBench.Scene.seconds.contains($0) && $0 != first }
                guard !choices.isEmpty else { continue }
                if index > 0, !others.items.isEmpty { others.addItem(.separator()) }
                others.addItem(.sectionHeader(title: group.label))
                for scene in choices {
                    let on = ActivityBench.scenes.contains(scene)
                    others.addItem(entry(scene.title, tries: on ? [first] : [first, scene], on: on))
                }
            }
            second.submenu = others
        }
        scenes.addItem(second)
        scenes.addItem(.separator())
        scenes.addItem(entry(String(localized: "None"), tries: [], on: first == nil))
        item.submenu = scenes
        return item
    }

    @objc private func benchFromMenu(_ entry: NSMenuItem) {
        ActivityBench.change(to: (entry.representedObject as? [String] ?? []).compactMap(ActivityBench.Scene.init(rawValue:)))
    }
    @objc private func settingsFromMenu() { onOpenSettings?() }

    // MARK: Rebuild

    /// Runs build.sh --pull --run, which brings in what's new on this branch on GitHub, then
    /// replaces this app with a fresh build and relaunches it. On success this process is killed by
    /// the script; only failures come back here, a pull that can't fast-forward among them.
    private func rebuild() {
        guard buildProcess == nil, let source = BuildInfo.sourceDirectory else { return }
        let log = source.appending(path: "build/rebuild.log")
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: log.path, contents: nil)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [source.appending(path: "build.sh").path, "--pull", "--run"]
        process.currentDirectoryURL = source
        if let output = try? FileHandle(forWritingTo: log) {
            process.standardOutput = output
            process.standardError = output
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            Task { @MainActor in self?.rebuildFinished(status: status, log: log, source: source) }
        }

        do {
            try process.run()
        } catch {
            showFailure(error.localizedDescription, log: nil)
            return
        }
        buildProcess = process
        setBuilding(true)
    }

    private func rebuildFinished(status: Int32, log: URL, source: URL) {
        buildProcess = nil
        setBuilding(false)
        guard status != 0 else { return }

        let text = ((try? String(contentsOf: log, encoding: .utf8)) ?? "")
            .replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
            .replacingOccurrences(of: source.path + "/", with: "")
        let lines = text.split(separator: "\n").map(String.init)
        var errors: [String] = []
        for line in lines where line.contains(": error:") && !errors.contains(line) {
            errors.append(line)
        }
        let summary = errors.isEmpty ? lines.suffix(12) : errors.prefix(6)
        showFailure(summary.isEmpty ? "build.sh exited with status \(status)." : summary.joined(separator: "\n"), log: log)
    }

    private func showFailure(_ message: String, log: URL?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Rebuild failed"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if log != nil { alert.addButton(withTitle: "Open Log…") }
        NSApp.activate()
        if alert.runModal() == .alertSecondButtonReturn, let log {
            NSWorkspace.shared.open(log)
        }
    }

    private func setBuilding(_ building: Bool) {
        state.rebuilding = building
        rebuildItem.title = building ? "Rebuilding…" : "Rebuild"
        rebuildItem.isEnabled = !building
        icon?.setSymbol(building ? Self.hammerIcon : Self.notchIcon)
    }

    // MARK: Icon

    /// The app icon's mark without its tile, with lines heavy enough for the menu bar.
    private static let notchIcon = GlanceLogo.menuBar
    private static let hammerIcon = symbol("hammer", "Rebuilding")

    private static func symbol(_ name: String, _ description: String) -> NSImage {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description) ?? NSImage()
        return image.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)) ?? image
    }
}

extension StatusBarController: NSMenuDelegate {
    /// The notch's right-click menu keeps to the core: hiding what it shows, as a swipe up does, and
    /// starting what only the notch starts, Music Recognition and a shortcut. What an activity does
    /// once it shows is on the activity itself. Made afresh each time it opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items where item.tag == Self.activityItem { menu.removeItem(item) }
        var items: [NSMenuItem] = []
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            items.append(item)
        }
        let hide = putAway?()
        offeredPutAway = hide?.action
        if let hide { add(hide.title, #selector(putAwayActivity)) }
        // Each only with its switch on in Live Activities, so the menu offers nothing that can't run.
        if UserDefaults.standard.bool(forKey: Preferences.activityRecognition) {
            let recognize = NSMenuItem(title: String(localized: "Recognize Music"), action: #selector(recognizeMusicFromMenu), keyEquivalent: "")
            recognize.target = self
            recognize.isEnabled = canLaunchActivity?() == true
            items.append(recognize)
        }
        // Runs already going stay in reach even after the switch is turned off.
        if UserDefaults.standard.bool(forKey: Preferences.activityShortcuts) || ShortcutActivity.shared.hasRuns {
            let shortcuts = NSMenuItem(title: String(localized: "Run Shortcut"), action: nil, keyEquivalent: "")
            // The submenu revalidates availability only for launching a new shortcut.
            shortcuts.isEnabled = true
            shortcuts.submenu = ShortcutActivity.shared.makeRunMenu(
                canRun: { [weak self] in self?.canLaunchActivity?() == true },
                open: { [weak self] id in self?.onOpenShortcut?(id) }
            )
            items.append(shortcuts)
        }
        guard !items.isEmpty else { return }
        items.append(.separator())
        for (index, item) in items.enumerated() {
            item.tag = Self.activityItem
            menu.insertItem(item, at: index)
        }
    }

    @objc private func putAwayActivity() { offeredPutAway?() }

    /// Marks the items made for what the notch shows, to take them out before it's made again.
    private static let activityItem = 7_000
}

extension NSStatusItem {
    private static let willPresent = NSSelectorFromString("_willPresentContent:cancellationHandler:")
    private static let didPresent = NSSelectorFromString("_didPresentContent:")

    /// Lights the icon with macOS's own pill for a window that isn't a menu or a popover, which macOS
    /// only draws for what it knows the item is showing, and keeps the menu bar up meanwhile.
    /// Private AppKit hooks. `cancelled` is macOS asking for the window to go.
    func beginPresenting(_ window: NSWindow, cancelled: @escaping @MainActor () -> Void) {
        guard responds(to: Self.willPresent), responds(to: Self.didPresent) else { return }
        let handler: @convention(block) () -> Void = { MainActor.assumeIsolated { cancelled() } }
        perform(Self.willPresent, with: window, with: unsafeBitCast(handler, to: AnyObject.self))
    }

    func endPresenting(_ window: NSWindow) {
        guard responds(to: Self.didPresent) else { return }
        perform(Self.didPresent, with: window)
    }
}

/// The menu bar icon, drawn a frame at a time so macOS still colors it as it does every menu bar
/// icon: a new symbol replaces the old one by scaling in as the old one scales out, and turning the
/// notch off draws a slash across it, with a gap cut along the slash, as the Wi-Fi icon's when it's off.
@MainActor
final class StatusIcon {
    private weak var button: NSStatusBarButton?
    private var symbol: NSImage
    private var previous: NSImage?
    /// How far the change of symbol, and the slash, have come, 0 to 1.
    private var swap: CGFloat = 1
    private var slash: CGFloat = 0
    private var slashTarget: CGFloat = 0
    /// In the accent color, while a new version waits.
    private var tinted = false
    private var accentWatch: NSObjectProtocol?
    private var timer: Timer?
    /// The first time it's set, as Glance starts, it's drawn at once.
    private var started = false

    init(button: NSStatusBarButton, symbol: NSImage) {
        self.button = button
        self.symbol = symbol
        draw()
        // A new accent color chosen in System Settings, taken at once.
        accentWatch = NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { if self?.tinted == true { self?.draw() } }
        }
    }

    func setSymbol(_ image: NSImage) {
        guard image !== symbol else { return }
        previous = symbol
        symbol = image
        swap = 0
        run()
    }

    func setSlashed(_ slashed: Bool) {
        slashTarget = slashed ? 1 : 0
        if !started {
            started = true
            slash = slashTarget
            draw()
        } else {
            run()
        }
    }

    /// The icon in the accent color while a new version waits (the user, 2026-12-03: "i want the
    /// menubar icon the accent color").
    func setTinted(_ tinted: Bool) {
        guard tinted != self.tinted else { return }
        self.tinted = tinted
        draw()
    }

    /// About a quarter of a second for either, eased.
    private func run() {
        guard timer == nil else { return }
        let step: CGFloat = 1 / (60 * 0.28)
        // In the common modes, so it plays while the menu is still open, as the switch is flipped.
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.swap = min(self.swap + step, 1)
                self.slash += max(min(self.slashTarget - self.slash, step), -step)
                self.draw()
                if self.swap >= 1, self.slash == self.slashTarget {
                    self.previous = nil
                    self.timer?.invalidate()
                    self.timer = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func draw() {
        let image = Self.image(symbol: symbol, previous: previous, swap: swap, slash: slash, tint: tinted ? .controlAccentColor : nil)
        image.accessibilityDescription =
            slash > 0.5 ? String(localized: "Glance, off") : tinted ? String(localized: "Glance, update available") : "Glance"
        button?.image = image
    }

    /// The icon as far as each change has come, 0 to 1: a template, which the menu bar colors as its
    /// own icons, or painted in one color.
    static func image(symbol: NSImage, previous: NSImage? = nil, swap: CGFloat = 1, slash: CGFloat = 0, tint: NSColor? = nil) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let swapEased = Self.ease(swap), slashEased = Self.ease(slash)
        let current = symbol, old = previous
        let image = NSImage(size: size, flipped: false) { rect in
            func place(_ image: NSImage, scale: CGFloat, alpha: CGFloat) {
                let s = NSSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(
                    in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2, width: s.width, height: s.height),
                    from: .zero, operation: .sourceOver, fraction: alpha)
            }
            if let old, swapEased < 1 { place(old, scale: 1 - 0.4 * swapEased, alpha: 1 - swapEased) }
            place(current, scale: old == nil ? 1 : 0.6 + 0.4 * swapEased, alpha: old == nil ? 1 : swapEased)
            if slashEased > 0 {
                // From the top left toward the bottom right, as far as it has come.
                let start = NSPoint(x: rect.minX + 3.5, y: rect.maxY - 2.5)
                let end = NSPoint(x: rect.maxX - 3.5, y: rect.minY + 2.5)
                let tip = NSPoint(x: start.x + (end.x - start.x) * slashEased, y: start.y + (end.y - start.y) * slashEased)
                let line = NSBezierPath()
                line.move(to: start)
                line.line(to: tip)
                line.lineCapStyle = .round
                // The gap: the icon cut away on either side of the slash.
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                line.lineWidth = 4.5
                NSColor.black.setStroke()
                line.stroke()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                line.lineWidth = 1.5
                line.stroke()
            }
            if let tint {
                // Over what's drawn, and only there.
                tint.setFill()
                rect.fill(using: .sourceAtop)
            }
            return true
        }
        image.isTemplate = tint == nil
        return image
    }

    private static func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
}

/// What the menu shows that changes while it's open.
@MainActor
@Observable
final class StatusMenuState {
    var canRebuild = false
    var rebuilding = false
    /// The row lit, by the pointer or by the arrow keys: one at a time, as in a menu.
    var lit: StatusMenu.Action?
}

/// What Glance's menus share, its own in the menu bar and Sound: rows lit, and lines drawn, alike
/// (the user, 2026-11-29: "make the radius and sizes 1:1"). Plain colors, as the glass would make
/// vibrant ones fainter, measured against the Wi-Fi menu's.
enum MenuLook {
    /// A lit row's corners: the menu's 16, less the 7 it's inset by.
    static let rowRadius: CGFloat = 9
    static func highlight(dark: Bool) -> NSColor { dark ? .white.withAlphaComponent(0.1) : .black.withAlphaComponent(0.055) }
    static func line(dark: Bool) -> NSColor { dark ? .white.withAlphaComponent(0.13) : .black.withAlphaComponent(0.1) }
}

/// A line between a menu's groups, a point thick, as far in as the words.
struct MenuLine: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle().fill(Color(nsColor: MenuLook.line(dark: scheme == .dark))).frame(height: 1)
    }
}

/// The menu itself, as Control Center lays out its menus: the same padding all around, rows 22
/// points tall one after another, lit under the pointer with corners as much rounder than the
/// menu's as they're inset, and a real switch at the top. The keys work it as they do a menu (see
/// `StatusMenu.step` and `StatusMenu.typed`).
struct StatusMenu: View {
    enum Action {
        /// The switch at the top.
        case toggle
        case checkForUpdates, rebuild, settings, quit
    }

    /// A row, as the keys go through them: the switch first, then the rest in order.
    struct Row: Equatable {
        let action: Action
        let title: String
        var enabled = true
        /// A dot at its end, for a new version waiting.
        var dot = false
    }

    let state: StatusMenuState
    let perform: (Action) -> Void
    @ObservedObject private var updater = Updater.shared
    @AppStorage(Preferences.notchEnabled) private var enabled = true

    static let inset: CGFloat = 7
    static let radius: CGFloat = 16
    /// Room around the menu, in its window, for its shadow.
    static let shadowRoom: CGFloat = 40

    /// Every row, the switch's among them, with whether it can be chosen now. Rebuild is only in
    /// builds made from source, which know where it is. With a new version waiting, Check for
    /// Updates… reads Update…, with a dot.
    static func rows(_ state: StatusMenuState, canCheck: Bool, updateWaiting: Bool = false) -> [Row] {
        var rows = [
            Row(action: .toggle, title: "Glance"),
            Row(action: .checkForUpdates, title: updatesTitle(waiting: updateWaiting), enabled: canCheck, dot: updateWaiting),
        ]
        if state.canRebuild {
            rows.append(Row(action: .rebuild, title: state.rebuilding ? "Rebuilding…" : "Rebuild", enabled: !state.rebuilding))
        }
        return rows + [Row(action: .settings, title: String(localized: "Glance Settings…")), Row(action: .quit, title: String(localized: "Quit Glance"))]
    }

    static func updatesTitle(waiting: Bool) -> String {
        waiting ? String(localized: "Update…") : String(localized: "Check for Updates…")
    }

    /// Where an arrow key goes from the row lit: a row down or up, past dimmed ones, and round from
    /// one end to the other, as in a menu. With none lit, down goes to the first and up to the last.
    static func step(_ rows: [Row], from lit: Action?, by step: Int) -> Action? {
        let usable = rows.filter(\.enabled)
        guard !usable.isEmpty else { return nil }
        guard let lit, let index = usable.firstIndex(where: { $0.action == lit }) else {
            return (step > 0 ? usable.first : usable.last)?.action
        }
        return usable[((index + step) % usable.count + usable.count) % usable.count].action
    }

    /// Where typing a letter goes, as in a menu: the next row after the one lit whose name starts
    /// with it, round from the end; nowhere if none does.
    static func typed(_ letter: String, in rows: [Row], from lit: Action?) -> Action? {
        let usable = rows.filter(\.enabled)
        guard !letter.isEmpty, !usable.isEmpty else { return nil }
        let start = lit.flatMap { lit in usable.firstIndex { $0.action == lit } }.map { $0 + 1 } ?? 0
        return (0..<usable.count).map { usable[(start + $0) % usable.count] }
            .first { $0.title.lowercased().hasPrefix(letter.lowercased()) }?.action
    }

    var body: some View {
        let rows = Self.rows(state, canCheck: updater.isAvailable, updateWaiting: updater.foundVersion != nil)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Glance")
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 24)
                Toggle("Glance", isOn: $enabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            .padding(.horizontal, 9)
            .frame(height: 36)
            // Lit only from the keys: the pointer goes to the switch itself.
            .background { StatusMenuLight(lit: state.lit == .toggle) }
            .onHover { if $0 { state.lit = nil } }
            separator
            ForEach(rows.filter { $0.action != .toggle }, id: \.action) { row in
                StatusMenuRow(row: row, state: state) { perform(row.action) }
                if row.action == .settings { separator }
            }
        }
        .padding(Self.inset)
        .frame(width: 280)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .background { shadow }
    }

    /// Wide and faint, as the Wi-Fi menu's, and only outside the menu, so none of it darkens the
    /// glass. The glass's rim, over it, draws the thin gray line the Wi-Fi menu has around it.
    /// (macOS's own window shadow is tighter, and its line blurry.)
    @ViewBuilder private var shadow: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        shape
            .fill(.black)
            .shadow(color: .black.opacity(0.07), radius: 22, y: 8)
            .mask {
                Rectangle()
                    .padding(-Self.shadowRoom)
                    .overlay { shape.blendMode(.destinationOut) }
                    .compositingGroup()
            }
    }

    private var separator: some View {
        MenuLine()
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
    }
}

private struct StatusMenuRow: View {
    let row: StatusMenu.Row
    let state: StatusMenuState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(row.title)
                    .font(.system(size: 13))
                    .foregroundStyle(row.enabled ? .primary : .tertiary)
                if row.dot {
                    Spacer(minLength: 0)
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .background { StatusMenuLight(lit: row.enabled && state.lit == row.action) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!row.enabled)
        // The pointer and the arrow keys light the same one, as in a menu.
        .onHover { inside in
            if inside, row.enabled {
                state.lit = row.action
            } else if !inside, state.lit == row.action {
                state.lit = nil
            }
        }
    }
}

/// A row's light, under the pointer or the arrow keys.
private struct StatusMenuLight: View {
    let lit: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: MenuLook.rowRadius, style: .continuous)
            .fill(Color(nsColor: MenuLook.highlight(dark: scheme == .dark)))
            .opacity(lit ? 1 : 0)
    }
}

/// The window the menu shows in: a panel under the menu bar icon, kept in front without taking the
/// focus from the app in use, and drawn as a window in front, so its switch is in the accent color
/// and its glass is whole. It goes away on a click anywhere else, on Escape, or on the icon again.
@MainActor
final class StatusPanel {
    /// With the window it was, now fading.
    var onClose: ((NSWindow) -> Void)?
    private var panel: MenuPanel?
    private var placement: (anchor: CGRect, visible: CGRect)?
    private var monitors: [Any] = []
    /// Glance's window that had the keys before the menu took them (Settings, say), given them back.
    private weak var previousKey: NSWindow?
    /// A menu that has faded while one of Glance's windows is in front, kept until another app is.
    private var lingering: MenuPanel?
    private var resignWatch: NSObjectProtocol?

    var isShown: Bool { panel?.isVisible == true }
    var window: NSWindow? { panel }

    func show(below button: NSStatusBarButton, content: some View, onKey: @escaping (NSEvent) -> Bool) {
        guard let window = button.window, let screen = window.screen else { return }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        show(anchor: icon, screen: screen, keepingClicksIn: window, content: content, onKey: onKey)
    }

    /// The same native glass panel from a control in the notch, with no popover arrow.
    func show(at point: CGPoint, content: some View) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
        show(anchor: CGRect(origin: point, size: .zero), screen: screen, keepingClicksIn: nil, content: content, onKey: { _ in false })
    }

    static func origin(for menu: CGSize, anchor: CGRect, visible: CGRect) -> CGPoint {
        let preferredX = anchor.minX + menu.width <= visible.maxX ? anchor.minX : anchor.maxX - menu.width
        return CGPoint(
            x: min(max(preferredX, visible.minX), max(visible.minX, visible.maxX - menu.width)),
            y: max(visible.minY, min(anchor.minY - 6 - menu.height, visible.maxY - menu.height)))
    }

    private func show(anchor: CGRect, screen: NSScreen, keepingClicksIn anchorWindow: NSWindow?, content: some View, onKey: @escaping (NSEvent) -> Bool) {
        close()
        letLingeringGo()
        previousKey = NSApp.keyWindow
        let room = StatusMenu.shadowRoom
        let host = NotchHostingView(rootView: AnyView(content.fixedSize().padding(room)))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let menu = CGSize(width: size.width - room * 2, height: size.height - room * 2)
        let panel = MenuPanel(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The menu draws its own shadow.
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.contentView = host
        panel.onCancel = { [weak self] in self?.close() }
        panel.onKey = onKey
        // Under the icon, as menus open from the menu bar: its left edge under the icon's left edge,
        // or, if it wouldn't fit on the screen that way, its right edge under the icon's right edge.
        let origin = Self.origin(for: menu, anchor: anchor, visible: screen.visibleFrame)
        panel.setFrameOrigin(NSPoint(x: origin.x - room, y: origin.y - room))
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
        placement = (anchor, screen.visibleFrame)
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                MainActor.assumeIsolated {
                    // A click in the menu is the menu's; on the icon, the icon closes it.
                    guard let self, event.window !== self.panel, event.window !== anchorWindow else { return }
                    self.close()
                }
                return event
            },
        ].compactMap { $0 }
    }

    /// A disclosure in Sound changes the menu's height while keeping its anchor fixed.
    func resize(contentHeight: CGFloat) {
        guard let panel, let placement, contentHeight.isFinite, contentHeight > 0 else { return }
        let room = StatusMenu.shadowRoom
        let size = CGSize(width: panel.frame.width, height: contentHeight + room * 2)
        guard abs(size.height - panel.frame.height) > 0.5 else { return }
        let content = CGSize(width: size.width - room * 2, height: contentHeight)
        let origin = Self.origin(for: content, anchor: placement.anchor, visible: placement.visible)
        panel.setFrame(CGRect(x: origin.x - room, y: origin.y - room, width: size.width, height: size.height), display: true)
        panel.contentView?.setFrameSize(size)
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard let panel else { return }
        self.panel = nil
        let previous = previousKey
        // Fading, it lets clicks through to what's under it.
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                // With one of Glance's windows in front, as Settings chosen in the menu, the menu stays,
                // unseen, until another app is in use: the menu never made Glance the app in use, and
                // taking it away now, macOS would hand the front back to the app that was, leaving
                // the window behind it, drawn gray.
                if NSApp.isActive, let key = NSApp.keyWindow, key !== panel, !(key is NSPanel) {
                    self.linger(panel)
                    return
                }
                panel.orderOut(nil)
                // Still the app in use, with nothing else in front: the keys go back where they were.
                if NSApp.isActive, NSApp.keyWindow == nil || NSApp.keyWindow === panel, let previous, previous.isVisible {
                    previous.makeKey()
                }
            }
        }
        onClose?(panel)
    }
}

extension StatusPanel {
    /// Kept on the screen, unseen, until Glance is no longer the app in use; never taking the keys
    /// meanwhile, as when the window in front closes.
    private func linger(_ panel: MenuPanel) {
        letLingeringGo()
        panel.lingers = true
        lingering = panel
        resignWatch = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.letLingeringGo() }
        }
    }

    private func letLingeringGo() {
        if let resignWatch { NotificationCenter.default.removeObserver(resignWatch) }
        resignWatch = nil
        lingering?.orderOut(nil)
        lingering = nil
    }
}

/// Takes the focus for the keys, without making Glance the app in use, and looks like a window in
/// front.
private final class MenuPanel: NSPanel {
    var onCancel: (() -> Void)?
    /// A key pressed, before anything in the menu sees it: whether the menu took it.
    var onKey: ((NSEvent) -> Bool)?
    /// Gone from sight, kept only until another app is in use (see `StatusPanel.linger`).
    var lingers = false

    override var canBecomeKey: Bool { !lingers }
    override func cancelOperation(_ sender: Any?) { onCancel?() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
    }

    /// Private AppKit hooks: drawn as a window in front, so the switch has its color and the glass
    /// isn't the flat look of a window behind.
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
}
