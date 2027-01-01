//
//  GlanceApp.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import OSLog
import Quartz

@main
enum GlanceApp {
    @MainActor
    static func main() {
        // A copy started only to read the permissions afresh; see Permissions.recheck().
        if CommandLine.arguments.contains(Permissions.statusArgument) {
            Permissions.printStatus()
            exit(0)
        }
        // A copy started only to take back what Glance registered with macOS; see Reset.
        if CommandLine.arguments.contains(Reset.argument) {
            Reset.unregister()
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Info.plist keeps the app out of the Dock; this covers runs from Xcode. Only the Settings
        // and onboarding windows bring in a Dock icon and menu bar.
        app.setActivationPolicy(.accessory)
        // NSApplication holds its delegate weakly.
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let nowPlaying = ActivityBench.playsMusic ? NowPlaying.demo(.tour, looksUpSong: !ActivityBench.scenes.contains(.lyrics), madeUp: ActivityBench.lyricsSong) : NowPlaying()
    private lazy var notches = NotchManager(nowPlaying: nowPlaying)
    private let settings = SettingsWindowController()
    private let onboarding = OnboardingWindowController()
    private var statusBar: StatusBarController?
    private var settingsWatch: [NSKeyValueObservation] = []
    private let trayService = TrayService()
    private var install: InstallWindowController?
    private var hasStarted = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        quitOnSignals()
        watchMainThread()
        guard let installer = Installer.needed() else { return start() }
        Task {
            // Installed already, and the downloaded copy opened again: the installed one it is.
            if installer.isThere, (try? await installer.open()) != nil { return NSApp.terminate(nil) }
            guard !UserDefaults.standard.bool(forKey: Installer.declinedKey) else { return start() }
            await Installer.quitOthers()
            let install = InstallWindowController(installer) { [self] in
                self.install = nil
                start()
            }
            self.install = install
            // Command-Q, and nothing else yet.
            let quit = NSMenuItem(), menu = NSMenu()
            quit.submenu = NSMenu()
            quit.submenu?.addItem(withTitle: String(localized: "Quit Glance"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            menu.addItem(quit)
            NSApp.mainMenu = menu
            install.show()
        }
    }

    private func start() {
        hasStarted = true
        Relaunch.launched()
        // Before anything reads a setting.
        Preferences.migrateSettings()
        MacTroubles.start()
        ActivityBench.shared.isolate()
        NSApp.mainMenu = makeMainMenu()
        nowPlaying.start()
        Updater.shared.start()
        // Read now, so they show as they are the moment they're opened.
        Permissions.shared.start()
        let statusBar = StatusBarController()
        statusBar.onOpenSettings = { [settings] in settings.show() }
        ScreenSharingWatch.shared.openSettings = { [settings] in settings.show() }
        settings.nowPlaying = nowPlaying
        // The welcome tour, on first launch, until it's been closed once.
        // ./build.sh --run (and Rebuild) asks for it with --onboarding, so each new build shows it.
        // It brings the main display's notch in itself, so that one doesn't come before it.
        let welcomes = !UserDefaults.standard.bool(forKey: Preferences.onboardingDone) || CommandLine.arguments.contains("--onboarding")
        if welcomes { notches.beginTour() }
        notches.start()
        MenuBarLiveActivities.shared.active = { [notches] in notches.showsLiveActivities }
        Tray.shared.start()
        GlanceActions.shared = notches.actions
        NSApp.servicesProvider = trayService
        NSUpdateDynamicServices()
        trayService.start()
        SystemDevices.prepare()
        Activities.shared.start()
        ActivityBench.shared.start()
        NotchSwipes.shared.onSwipe = { [notches] motion in notches.swipe(motion) }
        NotchSwipes.shared.watch()
        AccessibilityAccess.shared.watch()
        NotchSpace.staysThroughSwitches()
        Shortcuts.shared.onAction = { [notches] action in notches.perform(action) }
        Shortcuts.shared.register()
        self.statusBar = statusBar
        watchSettings()
        if welcomes { onboarding.show(at: notches) }
    }

    /// However Glance is quit (its menus, Command-Q, Activity Monitor's Quit, a script, logging out,
    /// or Terminal), the notch closes away first, as it does when it's turned off, and Glance quits
    /// once it has, and once macOS's own Live Activities it hid are back on, with the System
    /// Settings that took gone too.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Quit before it was installed, there's nothing to put back.
        guard hasStarted else { return .terminateNow }
        MusicRecognitionActivity.shared.dismiss()
        AlarmActivity.shared.stop()
        guard !closingAway else { return .terminateNow }
        if let settings = Relaunch.reopener(of: NSAppleEventManager.shared().currentAppleEvent) { Relaunch.reopen(from: settings) }
        let hider = MenuBarLiveActivities.shared
        let restoring = hider.unfinished
        hider.stop()
        let time = notches.closeAway()
        guard time > 0 || restoring else { return .terminateNow }
        closingAway = true
        hiderFinished = !restoring
        if restoring {
            Task {
                await hider.finish()
                hiderFinished = true
            }
        }
        // On the run loop, which goes on while Glance waits to quit, as the main queue may not: should
        // the switches never finish, Glance quits anyway once `finish` would have given up.
        let started = Date.now
        let reply = Timer(timeInterval: 0.05, repeats: true) { timer in
            MainActor.assumeIsolated {
                let waited = Date.now.timeIntervalSince(started)
                guard waited >= time, self.hiderFinished || waited >= time + 6 else { return }
                timer.invalidate()
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        }
        RunLoop.main.add(reply, forMode: .common)
        RunLoop.main.add(reply, forMode: .modalPanel)
        return .terminateLater
    }
    private var closingAway = false
    private var hiderFinished = true

    /// Terminal's `kill`, `pkill` and `killall`, and Control-C, ask for an ordinary quit, so the
    /// notch closes away first, and macOS's own Live Activities come back. Should Glance not have
    /// quit once those would have given up, it stops there and then, as those would have stopped it. Force Quit and `kill -9` can't be answered at all.
    private func quitOnSignals() {
        signalSources = [SIGTERM, SIGINT, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler {
                // Through the run loop: from the main queue, the main queue would be held up until
                // Glance quit, and with it what closes the notch.
                NSApplication.shared.performSelector(
                    onMainThread: #selector(NSApplication.terminate(_:)), with: nil, waitUntilDone: false, modes: [RunLoop.Mode.common.rawValue])
                DispatchQueue.global().asyncAfter(deadline: .now() + 8) { exit(0) }
            }
            source.resume()
            return source
        }
    }
    private var signalSources: [DispatchSourceSignal] = []

    /// Should the main thread stop answering for ten seconds, Glance stops itself. Frozen with a menu
    /// open, as it once was while its volume slider was dragged, it held the pointer and the keyboard,
    /// and neither Quit nor Force Quit could be reached. Never while a debugger holds it.
    private func watchMainThread() {
        let watch = MainThreadWatch()
        Thread.detachNewThread {
            while true {
                watch.ask()
                Thread.sleep(forTimeInterval: MainThreadWatch.every)
                guard watch.unanswered >= MainThreadWatch.limit, !MainThreadWatch.debugged else { continue }
                Logger(subsystem: "dev.vibe.Glance", category: "app")
                    .error("Glance stopped itself: its main thread left \(watch.unanswered, privacy: .public) questions in a row unanswered")
                kill(getpid(), SIGKILL)
            }
        }
    }

    /// Settings that rebuild the notches or reshape the player when they change.
    private func watchSettings() {
        let notches = notches
        func watch<Value>(_ key: KeyPath<UserDefaults, Value>, _ action: @escaping @MainActor () -> Void) -> NSKeyValueObservation {
            UserDefaults.standard.observe(key) { _, _ in Task { @MainActor in action() } }
        }
        settingsWatch = [
            watch(\.notchHiddenDisplays) { notches.reload(switching: true) },
            watch(\.hideInFullScreen) { notches.refreshFullScreen() },
            // Turned off and on from the menu bar: the notches close away and come back.
            watch(\.notchEnabled) { notches.reload(switching: true) },
            watch(\.musicLayout) { notches.relayout() },
            // Its shortcut comes and goes with the tray.
            watch(\.tray) { Shortcuts.shared.register() },
        ]
    }

    @objc private func goBack() { SettingsCommands.shared.go?(-1) }
    @objc private func goForward() { SettingsCommands.shared.go?(1) }
    @objc private func searchSettings() { SettingsCommands.shared.search?() }
    @objc private func showPane(_ item: NSMenuItem) {
        guard let pane = (item.representedObject as? String).flatMap(SettingsPane.init) else { return }
        SettingsCommands.shared.show?(pane)
    }
    @objc private func openHelp() {
        if let manual = URL(string: "https://github.com/imgaty/Glance/blob/main/docs/USER-MANUAL.md") { NSWorkspace.shared.open(manual) }
    }

    @objc private func openSettings() {
        settings.show()
    }

    // Quick Look, for the tray's items: Glance takes charge of the panel, and the tray gives it what
    // to show.
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = TrayQuickLook.shared
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [.applicationIcon: GlanceLogo.make(width: 64, template: false)])
    }

    /// The menu bar while Settings or the welcome tour is open: Apple's standard menus, in their
    /// order, with what those windows can use of them.
    func makeMainMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: String(localized: "About Glance"), action: #selector(showAbout), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        let services = NSMenu(title: String(localized: "Services"))
        app.addItem(withTitle: String(localized: "Services"), action: nil, keyEquivalent: "").submenu = services
        NSApp.servicesMenu = services
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Hide Glance"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: String(localized: "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: String(localized: "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Quit Glance"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // Closing a window is the File menu's, not the Window menu's.
        let file = NSMenu(title: String(localized: "File"))
        file.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Delete"), action: #selector(NSText.delete(_:)), keyEquivalent: "")
        edit.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        // Minimize and Zoom even for one window, so the keyboard reaches them with Full Keyboard
        // Access; macOS adds its own tiling items and the windows' names below.
        let window = NSMenu(title: String(localized: "Window"))
        window.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: String(localized: "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: String(localized: "Bring All to Front"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window

        // Every command in the Settings window's toolbar, and every page, from the keyboard too.
        let view = NSMenu(title: String(localized: "View"))
        view.addItem(withTitle: String(localized: "Back"), action: #selector(goBack), keyEquivalent: "[").target = self
        view.addItem(withTitle: String(localized: "Forward"), action: #selector(goForward), keyEquivalent: "]").target = self
        view.addItem(.separator())
        view.addItem(withTitle: String(localized: "Search"), action: #selector(searchSettings), keyEquivalent: "f").target = self
        view.addItem(.separator())
        for pane in SettingsPane.allCases {
            let item = view.addItem(withTitle: pane.title, action: #selector(showPane), keyEquivalent: "")
            item.target = self
            item.representedObject = pane.rawValue
        }

        let help = NSMenu(title: String(localized: "Help"))
        help.addItem(withTitle: String(localized: "Glance Help"), action: #selector(openHelp), keyEquivalent: "?").target = self
        NSApp.helpMenu = help

        let main = NSMenu()
        for menu in [app, file, edit, view, window, help] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }
}

/// The View menu works on the Settings window, while it's open.
extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let commands = SettingsCommands.shared
        switch item.action {
        case #selector(goBack): return commands.canGoBack
        case #selector(goForward): return commands.canGoForward
        case #selector(searchSettings): return commands.search != nil
        case #selector(showPane):
            item.state = commands.shown?.rawValue == item.representedObject as? String ? .on : .off
            return commands.show != nil
        default: return true
        }
    }
}

enum Preferences {
    /// Settings whose first value has changed, with what it was before, by the change that made
    /// it. Someone who had Glance already keeps what they had, chosen or not; only a new install
    /// starts with the new value.
    static let earlierDefaults: [Int: [String: Any]] = [
        1: [musicBackground: MusicBackground.tint.rawValue],
        2: [musicAccentTimeline: true, musicAppBadge: false],
        3: [openTrigger: OpenTrigger.both.rawValue],
        4: [glassDarkness: 0.0, musicAppBadge: true],
    ]
    /// The last change of first values this install has been through, so each is done once.
    static let defaultsVersion = "defaultsVersion"

    /// Writes down, for someone who had Glance before, the first value of each setting that has
    /// since changed and that they never set, so a new first value doesn't change it under them.
    /// On a new install, it writes down instead each setting the Mac has one of its own of, as the
    /// Mac has it (see `MacSettings`), read only then; from there on it's changed in Glance alone.
    /// It goes by what's stored in `domain` alone, as the values registered at launch would hide
    /// which were never set. Someone had Glance before if the welcome tour was closed once, or a
    /// display's look was kept, which every launch does; an install is new if neither was, and
    /// it has never been through a change of first values.
    static func keepEarlierDefaults(
        _ defaults: UserDefaults = .standard, domain: String? = Bundle.main.bundleIdentifier, mac: @autoclosure () -> MacSettings = .current
    ) {
        guard let domain else { return }
        let stored = defaults.persistentDomain(forName: domain) ?? [:]
        let done = stored[defaultsVersion] as? Int ?? 0
        let latest = earlierDefaults.keys.max() ?? 0
        guard done < latest else { return }
        if stored[onboardingDone] != nil || stored.keys.contains(where: { $0.hasPrefix(glassDarkness + ":") }) {
            // The earliest change says what they had, for a setting changed more than once.
            var kept: Set<String> = []
            for (_, values) in earlierDefaults.filter({ $0.key > done }).sorted(by: { $0.key < $1.key }) {
                for (key, value) in values where stored[key] == nil && kept.insert(key).inserted { defaults.set(value, forKey: key) }
            }
        } else if done == 0 {
            for (key, value) in mac().firstValues where stored[key] == nil { defaults.set(value, forKey: key) }
        }
        defaults.set(latest, forKey: defaultsVersion)
    }

    /// Every kind of Live Activity on, and macOS's own hidden while the notch shows them, once: the
    /// Live Activities page has only where they show now, so a switch left off couldn't be turned
    /// back on (the user, 2026-11-30).
    static let everyLiveActivityShown = "everyLiveActivityShown"
    static func showEveryLiveActivity(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: everyLiveActivityShown) else { return }
        for key in [liveActivity, hideMenuBarLiveActivities] + ActivitiesPage.previews.map(\.key) { defaults.set(true, forKey: key) }
        defaults.set(true, forKey: everyLiveActivityShown)
    }

    /// The removed master switch becomes an individual choice for each connected external
    /// display. Once migrated, a display's own switch is the only authority.
    static func migrateExternalDisplays(_ displays: [String], defaults: UserDefaults = .standard) {
        guard let enabled = defaults.object(forKey: showOnExternalDisplays) as? Bool else { return }
        if !enabled {
            var hidden = Set((defaults.string(forKey: notchHiddenDisplays) ?? "").split(separator: ",").map(String.init))
            hidden.formUnion(displays)
            defaults.set(hidden.sorted().joined(separator: ","), forKey: notchHiddenDisplays)
        }
        defaults.removeObject(forKey: showOnExternalDisplays)
    }

    /// What each setting is until it's changed.
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            liveActivity: true,
            musicBackground: MusicBackground.none.rawValue,
            musicAnimatedArtwork: true,
            musicShowsNewApps: true,
            musicAppBadge: false,
            glassDarkness: firstDarkness,
            musicAccentTimeline: false,
            musicTrackPop: true,
            notchEnabled: true,
            swipeToOpen: true,
            swipeToSkip: true,
            lyrics: true,
            musicLayout: PlayerLayout.top.rawValue,
            musicDJButton: true,
            openTrigger: OpenTrigger.click.rawValue,
            hoverDelay: 0.2,
            clickDelay: 0.0,
            haptics: false,
            hideInFullScreen: true,
            tray: true,
            trayClipboard: true,
            trayClipboardKeep: ClipboardKeep.eightHours.rawValue,
            trayDragOut: TrayDragOut.keep.rawValue,
            trayScreenshots: true,
            activityCharging: true,
            activityLowBattery: true,
            activityDevices: true,
            activityCalls: true,
            activityAirDrop: true,
            activityAlarms: true,
            activityRecognition: true,
            activityShortcuts: true,
            activityFocus: true,
            activityControl: true,
            activityLevels: true,
            activityClockTimers: true,
            // Off: macOS keeps its timer out of the menu bar once it's taken out, after Glance is gone.
            clockTimerHidesMenuBar: false,
            activityStopwatch: true,
            activityScreenRecording: true,
            activityScreenSharing: true,
            activityVoiceMemos: true,
            hideMenuBarLiveActivities: true,
            // The notch, as before there was a choice.
            liveActivityPlace: LiveActivityPlace.notch.rawValue,
            swipeToSwitch: true,
        ])
    }

    /// The removed master switch, read only to migrate existing display choices.
    static let showOnExternalDisplays = "showOnDisplaysWithoutNotch"
    /// External displays the notch is kept off, one by one, comma separated.
    static let notchHiddenDisplays = "notchHiddenDisplays"
    /// The open notch from completely clear glass (0) to solid black (1).
    static let glassDarkness = "glassDarkness"
    /// Solid black until it's changed (the user, 2026-12-22).
    static let firstDarkness = 1.0
    /// How much the glass blurs what's behind it, from none (0) to fully (1).
    static let glassBlur = "glassBlur"
    /// Whether the notch fades from black to glass, as Spotlight's search field does, in place of
    /// the darkness and blur.
    static let glassFades = "glassFades"
    static let musicAccentTimeline = "musicAccentTimeline"
    static let musicLayout = "musicLayout"
    /// What's on either side of the transport controls (a PlayerSlot), and whether clicking the
    /// waveform opens the lyrics.
    static let musicLeftButton = "musicLeftButton"
    static let musicRightButton = "musicRightButton"
    static let musicDJButton = "musicDJButton"
    /// Lyrics, anywhere in the app: from the waveform, a lyrics button, and their lookups.
    static let lyrics = "lyrics"
    static let liveActivity = "liveActivity"
    static let musicBackground = "musicBackground"
    static let musicAnimatedArtwork = "musicAnimatedArtwork"
    /// Apps whose music stays out of the notch and every app that has played something (both comma
    /// separated), and whether an app playing for the first time shows.
    static let musicHiddenApps = "musicHiddenApps"
    static let musicSeenApps = "musicSeenApps"
    static let musicShowsNewApps = "musicShowsNewApps"
    static let musicAppBadge = "musicAppBadge"

    /// The settings each display keeps its own of: how its notch looks.
    static let perDisplay = [glassDarkness, glassBlur, glassFades, musicBackground]

    /// No dots: key-value observing reads a dot as a path, so a change to a dotted key can go
    /// unseen by the notch.
    static func key(_ key: String, for display: String) -> String { key + ":" + display }

    /// Each external display starts hidden in full screen. An explicit choice for that
    /// display wins; only the built-in display inherits the earlier shared choice.
    static func hidesInFullScreen(_ display: String, builtIn: Bool = false, defaults: UserDefaults = .standard) -> Bool {
        if let chosen = defaults.object(forKey: key(hideInFullScreen, for: display)) as? Bool { return chosen }
        return builtIn ? defaults.object(forKey: hideInFullScreen) as? Bool ?? true : true
    }

    /// Every display shares one look instead of keeping its own.
    static let sameLook = "sameLookEverywhere"

    /// Where a display's look is kept: its own, or the shared one while every display looks the same.
    static func lookKey(_ key: String, display: String?) -> String {
        guard let display, !UserDefaults.standard.bool(forKey: sameLook) else { return key }
        return Self.key(key, for: display)
    }

    /// A display seen for the first time takes the settings shared so far.
    static func seed(_ display: String) {
        let defaults = UserDefaults.standard
        for key in perDisplay where defaults.object(forKey: Self.key(key, for: display)) == nil {
            if let shared = defaults.object(forKey: key) { defaults.set(shared, forKey: Self.key(key, for: display)) }
        }
    }
    static let musicTrackPop = "musicTrackPop"
    /// Off, there's no notch on any display until it's turned back on, from the menu bar.
    static let notchEnabled = "notchEnabled"
    /// The version of a newer release found and not yet installed (see `Updater.foundVersion`).
    static let updateFound = "updateFound"
    /// The trackpad gestures: two fingers up to close the notch, sideways to change songs. Named
    /// from when two fingers down opened it, which the Mac's own island doesn't do.
    static let swipeToOpen = "swipeToOpen"
    static let swipeToSkip = "swipeToSkip"
    static let onboardingDone = "onboardingDone"
    /// The Settings page last shown (a SettingsPane).
    static let settingsPane = "settingsPane"
    static let openTrigger = "openTrigger"
    static let hoverDelay = "hoverDelay"
    static let clickDelay = "clickDelay"
    static let haptics = "haptics"
    static let hideInFullScreen = "hideInFullScreen"
    /// The shortcuts that open the player and the tray, when they aren't the ones Glance came with:
    /// a KeyCombo, as JSON.
    static let shortcutMusic = "shortcutMusic"
    static let shortcutTray = "shortcutTray"
    /// The tray: on, keeping what's copied and screenshots, and for how long (a ClipboardKeep).
    static let tray = "tray"
    static let trayClipboard = "trayClipboard"
    static let trayClipboardKeep = "trayClipboardKeep"
    static let trayDragOut = "trayDragOut"
    static let trayScreenshots = "trayScreenshots"
    /// Apps whose copies are never kept, comma separated (see TrayApps).
    static let trayIgnoredApps = "trayIgnoredApps"
    /// What the Mac announces beside the camera (see Activities): plugged in, low on battery, a
    /// device connecting; and files coming in over AirDrop.
    static let activityCharging = "activityCharging"
    static let activityLowBattery = "activityLowBattery"
    static let activityDevices = "activityDevices"
    static let activityCalls = "activityCalls"
    static let activityAirDrop = "activityAirDrop"
    static let activityAlarms = "activityAlarms"
    static let activityRecognition = "activityRecognition"
    static let activityShortcuts = "activityShortcuts"
    static let activityFocus = "activityFocus"
    /// An app beginning to control the Mac (see `AppControl`).
    static let activityControl = "activityControl"
    /// The sound and the brightness, changed by their keys, show in place of macOS's banners for them
    /// (see `LevelActivity`).
    static let activityLevels = "activityLevels"
    /// Clock's timers show (see ClockActivity), and while one does, the menu bar's own is taken out;
    /// and Clock's stopwatch shows.
    static let activityClockTimers = "activityClockTimers"
    static let clockTimerHidesMenuBar = "clockTimerHidesMenuBar"
    /// macOS's own Live Activities turned off in Menu Bar settings (see `MenuBarLiveActivities`).
    static let hideMenuBarLiveActivities = "hideMenuBarLiveActivities"
    /// Where the activities macOS has its own menu bar pill for show: the notch or the menu bar
    /// (see `LiveActivityPlace`).
    static let liveActivityPlace = "liveActivityPlace"
    static let activityStopwatch = "activityStopwatch"
    /// The screen being recorded, and a voice memo being recorded, show (see `ScreenRecordingWatch`
    /// and `VoiceMemoWatch`).
    static let activityScreenRecording = "activityScreenRecording"
    static let activityVoiceMemos = "activityVoiceMemos"
    /// The screen shared by another app shows, in place of macOS's pill in the menu bar (see
    /// `ScreenSharingWatch` and `SharingPillCover`).
    static let activityScreenSharing = "activityScreenSharing"
    /// Three fingers sideways on the open notch, or scrolling with Shift held, switches between the
    /// player and the tray.
    static let swipeToSwitch = "swipeToSwitch"
}

/// The settings that are watched by their keys.
extension UserDefaults {
    @objc dynamic var notchHiddenDisplays: String? { string(forKey: Preferences.notchHiddenDisplays) }
    @objc dynamic var hideInFullScreen: Bool { bool(forKey: Preferences.hideInFullScreen) }
    @objc dynamic var musicLayout: String? { string(forKey: Preferences.musicLayout) }
    @objc dynamic var notchEnabled: Bool { bool(forKey: Preferences.notchEnabled) }
    @objc dynamic var tray: Bool { bool(forKey: Preferences.tray) }
}

enum OpenTrigger: String, CaseIterable, Identifiable {
    case hover, click, both

    var id: Self { self }
    var title: String {
        switch self {
        case .hover: String(localized: "Hover")
        case .click: String(localized: "Click")
        case .both: String(localized: "Hover or click")
        }
    }
}

extension NSScreen {
    /// Stays the same for a display across restarts and reconnections.
    var notchID: String {
        let number = (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return localizedName }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// A display that takes a finger: a MacBook Pro's with Touch, or an iPad's over Sidecar.
    var takesTouch: Bool {
        guard #available(macOS 27, *) else { return false }
        return touchCapabilities.contains(.multiTouch)
    }
}

/// Owns one notch per display and feeds them pointer events.
@MainActor
final class NotchManager: TourNotches {
    private let nowPlaying: NowPlaying

    init(nowPlaying: NowPlaying) {
        self.nowPlaying = nowPlaying
    }

    private var controllers: [NotchController] = []
    /// The notch a three-finger swipe is going on.
    private var swiped: NotchController?
    private var monitors: [Any] = []

    /// The displays the notches were last made for, and how each one's top is laid out.
    private var madeFor = ""
    private var fullScreenTimer: Timer?

    func start() {
        Preferences.keepEarlierDefaults()
        Preferences.showEveryLiveActivity()
        LiveActivityPlace.apply()
        Preferences.registerDefaults()
        let place = ActivityDisplay.shared
        place.focused = { NotchSpace.focusedDisplay() }
        place.inSight = { [weak self] display in self?.controllers.first { $0.screenID == display }?.hidden != true }
        reload()
        Activities.shared.holding = { [weak self] in self?.controllers.contains(where: \.holdsAlert) == true }

        // Only a change the notches would show: the Dock coming and going with Glance's windows
        // changes the screens' parameters too, and rebuilding for it would make them blink.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Self.displays != self.madeFor else { return }
                self.reload()
            }
        }

        // Entering full screen makes a new Space; apps that fill the screen without one are caught
        // by a slow check, which costs a window list every second and a half. A Space is told at
        // once, so the notch hides and comes back with full screen, and again a moment later, once
        // the windows have settled.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFullScreen() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    MainActor.assumeIsolated { self?.updateFullScreen() }
                }
            }
        }
        fullScreenTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateFullScreen() }
        }
        // Locked, every notch folds into its housing above the lock screen, and comes back once
        // unlocked (see `NotchController.locked`).
        ScreenLock.shared.changed = { [weak self] _ in self?.updateLock() }

        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] event in
                MainActor.assumeIsolated { self?.pointerMoved(event.timestamp) }
            },
            NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
                MainActor.assumeIsolated { self?.pointerMoved(event.timestamp) }
                return event
            },
            // Global monitors only see clicks meant for other apps, i.e. clicks off the notch.
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.clickedElsewhere() }
            },
            // Clicks in Glance's own windows, such as Settings, only a local monitor sees.
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.clickedInGlance(event.window) }
                return event
            },
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.pressed(event.type == .leftMouseDown) }
            },
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.pressed(event.type == .leftMouseDown) }
                return event
            },
        ].compactMap { $0 }
    }

    /// Every notch switches to the player layout chosen in Settings.
    func relayout() {
        controllers.forEach { $0.relayout() }
    }

    /// Retains the windows and their state when a display's settings change. Only a
    /// newly enabled, resized, or reconnected display needs a new controller.
    func reload(switching: Bool = false, landing: Bool = false) {
        let defaults = UserDefaults.standard
        let previous = controllers
        let enabled = defaults.bool(forKey: Preferences.notchEnabled)
        guard enabled || touring != nil else {
            previous.forEach { $0.tearDown(collapsing: switching) }
            controllers = []
            place([])
            return
        }
        Preferences.migrateExternalDisplays(NSScreen.screens.filter { !$0.isBuiltIn }.map(\.notchID), defaults: defaults)
        let hidden = Set((defaults.string(forKey: Preferences.notchHiddenDisplays) ?? "").split(separator: ",").map(String.init))
        let screens = NSScreen.screens
        // The tour's is on the main display, whatever is set for it.
        let tourDisplay = touring == nil ? nil : screens.first?.notchID
        let wanted = screens.filter { Self.isWanted(on: $0.notchID, isBuiltIn: $0.isBuiltIn, enabled: enabled, hidden: hidden, tour: tourDisplay) }
        // Before any new notch is made, so each starts with only what's its own.
        place(wanted.map(\.notchID))
        controllers = wanted.compactMap { screen in
            Preferences.seed(screen.notchID)
            let configuration = NotchController.configuration(on: screen)
            let tours = screen.notchID == tourDisplay
            if tours, touring == .coming { return nil }
            if let retained = previous.first(where: { $0.displayConfiguration == configuration && $0.touring == tours }) { return retained }
            // Its display has changed since it was made.
            if tours, readied?.displayConfiguration != configuration { unready() }
            guard
                let controller = tours && readied != nil
                    ? readied : NotchController(screen: screen, onExternal: true, nowPlaying: tours ? tourSong ?? nowPlaying : nowPlaying, touring: tours)
            else { return nil }
            // After the tour, any other comes out of where it went for it.
            tours || landing && screen == screens.first ? controller.land() : controller.show(expanding: switching || landing)
            if tours { tourLanded?(controller) }
            return controller
        }
        for old in previous where !controllers.contains(where: { $0 === old }) { old.tearDown(collapsing: switching) }
        madeFor = Self.displays
        updateFullScreen()
        updateLock()
        pointerMoved()
    }

    /// Whether a display has a notch. While the welcome tour is open only the tour's does: any other would go on showing what's
    /// really going on beside what the tour makes up (the user, 2026-12-27: "none should show besides the simulated ones").
    nonisolated static func isWanted(on display: String, isBuiltIn: Bool, enabled: Bool, hidden: Set<String>, tour: String?) -> Bool {
        tour.map { $0 == display } ?? (enabled && (isBuiltIn || !hidden.contains(display)))
    }

    // MARK: The welcome tour

    /// While the welcome tour is open, the main display's notch is the tour's: none until its card has gone
    /// up there, then one with a song of its own, so that nothing it teaches changes what the Mac plays.
    private enum Touring { case coming, there }
    private var touring: Touring?
    private var tourSong: NowPlaying?
    /// The tour's notch while the welcome still waits, out of sight.
    private var readied: NotchController?
    /// The tour's notch: another one, should the display change under it.
    var tour: NotchController? { controllers.first(where: \.touring) ?? readied }
    var tourLanded: ((NotchController) -> Void)?

    /// The main display's notch goes, or doesn't come yet as Glance opens.
    func beginTour() {
        guard touring != .coming else { return }
        touring = .coming
        tourSong = nil
        if !madeFor.isEmpty { reload(switching: true) }
    }

    func readyTour(playing song: NowPlaying) {
        guard touring == .coming, readied == nil, let screen = NSScreen.screens.first else { return }
        Preferences.seed(screen.notchID)
        readied = NotchController(screen: screen, onExternal: true, nowPlaying: song, touring: true)
        readied?.ready()
    }

    private func unready() {
        readied?.tearDown()
        readied = nil
    }

    /// The tour's own is there, where its card has just gone up to.
    func landTour(playing song: NowPlaying) {
        touring = .there
        tourSong = song
        reload()
        readied = nil
    }

    /// The main display's own is back in its place.
    func endTour() {
        guard touring != nil else { return }
        touring = nil
        tourSong = nil
        unready()
        reload(landing: true)
    }

    /// The displays with a notch, for what shows on only one of them (see `ActivityDisplay`).
    private func place(_ notches: [String]) {
        guard ActivityDisplay.shared.notches.value != notches else { return }
        ActivityDisplay.shared.notches.send(notches)
        Activities.shared.displaysChanged(to: notches)
    }

    func refreshFullScreen() { updateFullScreen() }

    /// Each notch locked or not as the screen is, a new one included, and their layer above the lock
    /// screen while it is. Unlocked, the notches come back at once, still above the lock screen as
    /// it fades out, and go back with the desktop once it's gone: lowered at once, they went under
    /// it and came back fading in with it (captured, 2026-12-10).
    private func updateLock() {
        let locked = ScreenLock.shared.isLocked
        lockScreenWait?.invalidate()
        lockScreenWait = nil
        if locked { NotchSpace.aboveLockScreen(true) }
        controllers.forEach { $0.locked = locked }
        guard !locked else { return }
        guard ScreenLock.lockScreenShowing() else { return NotchSpace.aboveLockScreen(false) }
        // Checked every frame or so; past a second and a half, it's let go.
        let since = Date()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !ScreenLock.lockScreenShowing() || Date().timeIntervalSince(since) > 1.5 else { return }
                self.lockScreenWait?.invalidate()
                self.lockScreenWait = nil
                NotchSpace.aboveLockScreen(false)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        lockScreenWait = timer
    }

    /// Waiting for the lock screen to fade out (see `updateLock`).
    private var lockScreenWait: Timer?

    /// Every notch closes away, for Glance quitting; how long that takes, none if there's no notch.
    func closeAway() -> TimeInterval {
        guard !controllers.isEmpty else { return 0 }
        controllers.forEach { $0.tearDown(collapsing: true) }
        controllers = []
        return NotchController.closeAwayTime
    }

    /// Each display, where it is, and its notch's resting place and size.
    private static var displays: String {
        NSScreen.screens.map { screen in
            let resting = NotchController.resting(on: screen)
            return "\(screen.notchID) \(screen.frame) \(resting.size) \(resting.centerX)"
        }
        .joined(separator: "; ")
    }

    /// Hides each notch while a full-screen app covers its display, if the user chose that. While
    /// macOS is still sliding into or out of the full-screen Space, the change waits for the slide
    /// to end, or the notch would fold away unseen and simply vanish; `late` stops waiting.
    private func updateFullScreen(late: Bool = false) {
        let covered = Self.fullScreenDisplays()
        var sliding: [String] = []
        for controller in controllers {
            // The tour is over a full-screen app too, its notch with it.
            let hides = !controller.touring && controller.hidesInFullScreen && covered.contains(controller.screenFrame)
            guard hides != controller.fullScreen else { continue }
            if !late, NotchSpace.isSwitching(controller.screenID) {
                // Hidden at once, unseen in the slide: waited for, the notch showed over the app as
                // the slide ended, then went (the user's recording, 2026-12-05).
                if hides, controller.hidesAtOnceInFullScreen {
                    controller.fullScreen = true
                    continue
                }
                sliding.append(controller.screenID)
                continue
            }
            controller.fullScreen = hides
        }
        let inSight = controllers.contains { !$0.fullScreen }
        let wasInSight = LevelWatch.inSight.withLock { was in
            defer { was = inSight }
            return was
        }
        if inSight != wasInSight { LevelKeyMap.shared.update() }
        guard !sliding.isEmpty, slideWait == nil else { return }
        // Checked every frame, on the run loop: a block on the main queue can be held up while the
        // slide runs. A slide takes about half a second; past a second and a half, it's let go.
        let since = Date()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let late = Date().timeIntervalSince(since) > 1.5
                guard late || !sliding.contains(where: NotchSpace.isSwitching) else { return }
                self.slideWait?.invalidate()
                self.slideWait = nil
                self.updateFullScreen(late: late)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        slideWait = timer
    }

    /// Waiting for macOS to finish sliding between Spaces (see `updateFullScreen`).
    private var slideWait: Timer?

    /// Displays showing a full-screen app: in a Space of its own, as WindowServer tells, where on a
    /// display with a camera it sits below the housing; or, for apps that fill the screen without
    /// one, with another app's window exactly the display's size. Window positions and sizes are
    /// readable without any permission.
    private static func fullScreenDisplays() -> [CGRect] {
        let spaces = NotchSpace.fullScreenDisplays()
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        let appWindows = windows.compactMap { info -> CGRect? in
            guard info[kCGWindowLayer as String] as? Int == 0, info[kCGWindowOwnerPID as String] as? Int != me,
                let bounds = info[kCGWindowBounds as String]
            else { return nil }
            return CGRect(dictionaryRepresentation: bounds as! CFDictionary)
        }
        return NSScreen.screens.filter { screen in
            if spaces.contains(screen.notchID) { return true }
            // Window bounds have their origin at the top left of the main display.
            let frame = screen.frame
            return appWindows.contains(CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height))
        }
        .map(\.frame)
    }

    func pointerMoved(_ move: TimeInterval? = nil) {
        let location = NSEvent.mouseLocation
        // However the drag ended, it has once the button is up.
        if dragging, NSEvent.pressedMouseButtons & 1 == 0 { dragging = false }
        // A drag that's just begun: what it carries is on the drag pasteboard, newly changed.
        if !dragging, NSEvent.pressedMouseButtons & 1 != 0, Tray.isOn, !Tray.shared.draggingOut {
            let board = NSPasteboard(name: .drag)
            if board.changeCount != dragChange {
                dragChange = board.changeCount
                dragging = Tray.accepts(board)
            }
        }
        for controller in controllers {
            controller.pointerMoved(to: location, move: move)
            controller.dragMoved(to: location, carrying: dragging)
        }
    }

    /// A drag from another app carrying something the tray takes, under way.
    private var dragging = false
    private var dragChange = NSPasteboard(name: .drag).changeCount

    /// The button down: whatever drag follows is new. Up: it's over.
    private func pressed(_ down: Bool) {
        guard down else {
            guard dragging else { return }
            dragging = false
            let location = NSEvent.mouseLocation
            controllers.forEach { $0.dragMoved(to: location, carrying: false) }
            return
        }
        dragChange = NSPasteboard(name: .drag).changeCount
    }

    /// A three-finger swipe, on the open notch under the pointer where it began.
    func swipe(_ motion: NotchSwipes.Motion) {
        if motion == .began {
            let location = NSEvent.mouseLocation
            swiped = controllers.first { $0.takesSwipe(at: location) }
        }
        swiped?.swipe(motion)
        if case .ended = motion { swiped = nil }
    }

    /// Whether the notch is where Live Activities show, so macOS's own can be hidden: on, on a
    /// display with a notch, with Notch chosen in Show in. Not whether one shows right now, as that
    /// changes with every pause, announcement and opening, and each change would have System
    /// Settings opened, hidden, to switch the pills back on or off.
    var showsLiveActivities: Bool {
        let defaults = UserDefaults.standard
        return !controllers.isEmpty && defaults.bool(forKey: Preferences.notchEnabled) && LiveActivityPlace.current(in: defaults) != .menuBar
    }

    /// On the display the pointer's on, or, while the tour teaches it, on the tour's own.
    func perform(_ action: Shortcuts.Action) {
        let location = NSEvent.mouseLocation
        let controller = tour ?? controllers.first { $0.screenFrame.contains(location) } ?? controllers.first
        switch action {
        case .music: controller?.toggleFromKeyboard(.player)
        case .tray: controller?.toggleFromKeyboard(.tray)
        }
    }

    /// Shortcuts' own actions, on the display the pointer's on, as the keyboard shortcuts are.
    var actions: GlanceActions {
        func open(_ page: NotchPage) throws(GlanceActionError) {
            let location = NSEvent.mouseLocation
            guard let controller = controllers.first(where: { $0.screenFrame.contains(location) }) ?? controllers.first else { throw .notchAway }
            try controller.openForShortcuts(page)
        }
        return GlanceActions(
            openPlayer: { try open(.player) }, openTray: { try open(.tray) },
            keep: { try Tray.shared.keepForShortcuts($0) })
    }

    private func clickedElsewhere() {
        let location = NSEvent.mouseLocation
        controllers.forEach { $0.clicked(outsideAt: location) }
    }

    private func clickedInGlance(_ window: NSWindow?) {
        let location = NSEvent.mouseLocation
        controllers.forEach { $0.clicked(inGlance: window, at: location) }
    }
}

/// How often in a row the main thread hasn't answered, asked from another thread. Not for how long: `DispatchTime` stands
/// still while the Mac sleeps, but not while it hibernates with its battery empty, which was taken for silence, and Glance
/// stopped itself as the Mac woke (2027-01-01).
final class MainThreadWatch: @unchecked Sendable {
    /// Ten seconds of them.
    static let every: TimeInterval = 2
    static let limit = 5
    private let lock = NSLock()
    private var asked = 0

    func ask() {
        lock.withLock { asked += 1 }
        // A native menu can run a responsive nested loop while its caller still occupies the
        // main dispatch queue. Ask the run loop itself, including menu and modal tracking.
        let main = CFRunLoopGetMain()
        let modes = [RunLoop.Mode.common.rawValue, RunLoop.Mode.eventTracking.rawValue, RunLoop.Mode.modalPanel.rawValue] as CFArray
        CFRunLoopPerformBlock(main, modes) { [self] in lock.withLock { asked = 0 } }
        CFRunLoopWakeUp(main)
    }

    var unanswered: Int { lock.withLock { asked } }

    /// Glance is being debugged, and stopped at a breakpoint is no reason to quit.
    static var debugged: Bool {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return false }
        return info.kp_proc.p_flag & P_TRACED != 0
    }
}
