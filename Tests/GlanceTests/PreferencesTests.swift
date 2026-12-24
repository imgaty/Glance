//
//  PreferencesTests.swift
//  GlanceTests
//
//  Created by Gaty on 10/10/2026.
//

import Foundation
import Testing

@testable import Glance

/// The keys settings are stored under, and the values stored. Both are kept in people's defaults,
/// so changing either would lose their choices; these tests make that a deliberate decision.
@Suite("Stored settings", .serialized)
struct PreferencesTests {
    @Test(
        "Settings keys stay the same",
        arguments: [
            (Preferences.showOnExternalDisplays, "showOnDisplaysWithoutNotch"),
            (Preferences.notchHiddenDisplays, "notchHiddenDisplays"),
            (Preferences.glassDarkness, "glassDarkness"),
            (Preferences.glassBlur, "glassBlur"),
            (Preferences.musicAccentTimeline, "musicAccentTimeline"),
            (Preferences.musicLayout, "musicLayout"),
            (Preferences.musicLeftButton, "musicLeftButton"),
            (Preferences.musicRightButton, "musicRightButton"),
            (Preferences.lyrics, "lyrics"),
            (Preferences.liveActivity, "liveActivity"),
            (Preferences.musicBackground, "musicBackground"),
            (Preferences.musicAnimatedArtwork, "musicAnimatedArtwork"),
            (Preferences.musicHiddenApps, "musicHiddenApps"),
            (Preferences.musicSeenApps, "musicSeenApps"),
            (Preferences.musicShowsNewApps, "musicShowsNewApps"),
            (Preferences.musicAppBadge, "musicAppBadge"),
            (Preferences.sameLook, "sameLookEverywhere"),
            (Preferences.musicTrackPop, "musicTrackPop"),
            (Preferences.notchEnabled, "notchEnabled"),
            (Preferences.swipeToOpen, "swipeToOpen"),
            (Preferences.swipeToSkip, "swipeToSkip"),
            (Preferences.onboardingDone, "onboardingDone"),
            (Preferences.openTrigger, "openTrigger"),
            (Preferences.hoverDelay, "hoverDelay"),
            (Preferences.clickDelay, "clickDelay"),
            (Preferences.haptics, "haptics"),
            (Preferences.hideInFullScreen, "hideInFullScreen"),
            (Preferences.shortcutMusic, "shortcutMusic"),
            (Preferences.shortcutTray, "shortcutTray"),
            (Preferences.tray, "tray"),
            (Preferences.trayClipboard, "trayClipboard"),
            (Preferences.trayClipboardKeep, "trayClipboardKeep"),
            (Preferences.swipeToSwitch, "swipeToSwitch"),
            (Preferences.trayScreenshots, "trayScreenshots"),
            (Preferences.defaultsVersion, "defaultsVersion"),
        ])
    func keys(key: String, stored: String) {
        #expect(key == stored)
    }

    @Test("The removed external switch keeps hidden displays without overriding later choices")
    func externalDisplayMigration() {
        let name = "GlanceTests.ExternalDisplays." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: Preferences.showOnExternalDisplays)
        defaults.set("disconnected", forKey: Preferences.notchHiddenDisplays)
        Preferences.migrateExternalDisplays(["external"], defaults: defaults)
        #expect(defaults.string(forKey: Preferences.notchHiddenDisplays) == "disconnected,external")
        #expect(defaults.object(forKey: Preferences.showOnExternalDisplays) == nil)
        defaults.set("disconnected", forKey: Preferences.notchHiddenDisplays)
        Preferences.migrateExternalDisplays(["external"], defaults: defaults)
        #expect(defaults.string(forKey: Preferences.notchHiddenDisplays) == "disconnected")
    }

    @Test("Each display keeps its own look")
    func perDisplayKeys() {
        #expect(
            Preferences.perDisplay == [
                Preferences.glassDarkness, Preferences.glassBlur, Preferences.glassFades, Preferences.musicBackground,
            ])
    }

    @Test("A display's own key adds its ID after a colon, never a dot")
    func displayKey() {
        #expect(Preferences.key("glassBlur", for: "1") == "glassBlur:1")
        #expect(
            Preferences.key(Preferences.glassDarkness, for: "37D8832A-2D66-02CA-B9F7-8F30A301B230")
                == "glassDarkness:37D8832A-2D66-02CA-B9F7-8F30A301B230")
        for key in Preferences.perDisplay {
            #expect(!Preferences.key(key, for: "42").contains("."))
        }
    }

    @Test("A look's key is the display's own while displays look different")
    func lookKeyPerDisplay() {
        preservingDefaults([Preferences.sameLook]) {
            UserDefaults.standard.set(false, forKey: Preferences.sameLook)
            #expect(Preferences.lookKey(Preferences.glassBlur, display: "7") == "glassBlur:7")
        }
    }

    @Test("A look's key is the shared one while every display looks the same")
    func lookKeyShared() {
        preservingDefaults([Preferences.sameLook]) {
            UserDefaults.standard.set(true, forKey: Preferences.sameLook)
            #expect(Preferences.lookKey(Preferences.glassBlur, display: "7") == Preferences.glassBlur)
        }
    }

    @Test("Without a display, a look's key is the shared one")
    func lookKeyWithoutDisplay() {
        preservingDefaults([Preferences.sameLook]) {
            UserDefaults.standard.set(false, forKey: Preferences.sameLook)
            #expect(Preferences.lookKey(Preferences.glassBlur, display: nil) == Preferences.glassBlur)
        }
    }

    @Test("A new display starts from the shared look, keeping whatever it already has")
    func seed() {
        let display = "notch-tests-\(UUID().uuidString)"
        let ownKeys = Preferences.perDisplay.map { Preferences.key($0, for: display) }
        preservingDefaults(Preferences.perDisplay + ownKeys) {
            let defaults = UserDefaults.standard
            defaults.set(0.25, forKey: Preferences.glassBlur)
            defaults.set(0.75, forKey: Preferences.glassDarkness)
            // The display already has its own darkness: that one stays.
            defaults.set(0.5, forKey: Preferences.key(Preferences.glassDarkness, for: display))

            Preferences.seed(display)

            #expect(defaults.double(forKey: Preferences.key(Preferences.glassBlur, for: display)) == 0.25)
            #expect(defaults.double(forKey: Preferences.key(Preferences.glassDarkness, for: display)) == 0.5)
        }
    }

    // MARK: - Stored values

    @Test("Player layouts are stored by name")
    func layoutValues() {
        #expect(PlayerLayout.allCases.map(\.rawValue) == ["top", "side"])
    }

    @Test(
        "Backgrounds keep the names earlier versions stored",
        arguments: [
            (MusicBackground.tint, "artwork"),
            (.spotlight, "cover"),
            (.none, "none"),
        ])
    func backgroundValues(background: MusicBackground, stored: String) {
        #expect(background.rawValue == stored)
        #expect(MusicBackground(rawValue: stored) == background)
    }

    @Test("A display keeps its own Hide in full screen, starting from the one every display had")
    func fullScreenByDisplay() {
        let own = Preferences.key(Preferences.hideInFullScreen, for: "display")
        preservingDefaults([Preferences.hideInFullScreen, own]) {
            let defaults = UserDefaults.standard
            defaults.removeObject(forKey: own)
            defaults.set(false, forKey: Preferences.hideInFullScreen)
            #expect(!Preferences.hidesInFullScreen("display", builtIn: true))
            defaults.set(true, forKey: own)
            #expect(Preferences.hidesInFullScreen("display", builtIn: true))
            #expect(!Preferences.hidesInFullScreen("another", builtIn: true))
        }
    }

    @Test("Accent colors are stored by name")
    func accentValues() {
        #expect(
            AccentSource.allCases.map(\.rawValue) == [
                "artwork", "system", "blue", "purple", "pink", "red", "orange", "yellow", "green", "graphite",
            ])
    }

    @Test(
        "Player controls are stored by name",
        arguments: [
            (PlayerSlot.favorite, "favorite"),
            (.shuffle, "shuffle"),
            (.repeatMode, "repeat"),
            (.output, "output"),
            (.lyrics, "lyrics"),
            (.empty, "none"),
        ])
    func slotValues(slot: PlayerSlot, stored: String) {
        #expect(slot.rawValue == stored)
        #expect(PlayerSlot(rawValue: stored) == slot)
    }

    @Test("Opening triggers are stored by name")
    func triggerValues() {
        #expect(OpenTrigger.allCases.map(\.rawValue) == ["hover", "click", "both"])
    }

    // MARK: - Defaults

    @Test("Settings start as they should")
    func registeredDefaults() {
        Preferences.registerDefaults()
        let registered = UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)
        #expect(registered[Preferences.showOnExternalDisplays] == nil)
        #expect(registered[Preferences.liveActivity] as? Bool == true)
        #expect(registered[Preferences.musicBackground] as? String == MusicBackground.none.rawValue)
        #expect(registered[Preferences.musicAnimatedArtwork] as? Bool == true)
        #expect(registered[Preferences.musicShowsNewApps] as? Bool == true)
        #expect(registered[Preferences.musicAppBadge] as? Bool == false)
        #expect(registered[Preferences.glassDarkness] as? Double == 1)
        #expect(registered[Preferences.musicAccentTimeline] as? Bool == false)
        #expect(registered[Preferences.musicTrackPop] as? Bool == true)
        #expect(registered[Preferences.notchEnabled] as? Bool == true)
        #expect(registered[Preferences.swipeToOpen] as? Bool == true)
        #expect(registered[Preferences.swipeToSkip] as? Bool == true)
        #expect(registered[Preferences.lyrics] as? Bool == true)
        #expect(registered[Preferences.musicLayout] as? String == PlayerLayout.top.rawValue)
        #expect(registered[Preferences.openTrigger] as? String == OpenTrigger.click.rawValue)
        #expect(registered[Preferences.hoverDelay] as? Double == 0.2)
        #expect(registered[Preferences.clickDelay] as? Double == 0.0)
        #expect(registered[Preferences.haptics] as? Bool == false)
        #expect(registered[Preferences.hideInFullScreen] as? Bool == true)
        #expect(registered[Preferences.tray] as? Bool == true)
        #expect(registered[Preferences.trayClipboard] as? Bool == true)
        #expect(registered[Preferences.trayClipboardKeep] as? String == ClipboardKeep.eightHours.rawValue)
        #expect(registered[Preferences.swipeToSwitch] as? Bool == true)
        #expect(registered[Preferences.trayScreenshots] as? Bool == true)
    }

    @Test("Someone who had Glance keeps a first value that has since changed, once, never over their own choice; a new install takes the new one")
    func earlierDefaults() throws {
        let name = "dev.vibe.Glance.tests.earlier-defaults"
        let defaults = try #require(UserDefaults(suiteName: name))
        func stored(_ key: String) -> NSObject? { defaults.persistentDomain(forName: name)?[key] as? NSObject }
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        // Had it before, and never set these.
        let earlier = Preferences.earlierDefaults.sorted { $0.key < $1.key }.map(\.value).reduce(into: [String: Any]()) { $0.merge($1) { first, _ in first } }
        defaults.set(true, forKey: Preferences.onboardingDone)
        Preferences.keepEarlierDefaults(defaults, domain: name)
        for (key, value) in earlier {
            #expect(stored(key) == value as? NSObject, "\(key)")
        }
        // Once only: what they set afterwards stays.
        defaults.set(MusicBackground.spotlight.rawValue, forKey: Preferences.musicBackground)
        Preferences.keepEarlierDefaults(defaults, domain: name)
        #expect(stored(Preferences.musicBackground) == MusicBackground.spotlight.rawValue as NSString)

        // What someone chose is never written over.
        defaults.removePersistentDomain(forName: name)
        defaults.set(true, forKey: Preferences.onboardingDone)
        defaults.set(MusicBackground.none.rawValue, forKey: Preferences.musicBackground)
        Preferences.keepEarlierDefaults(defaults, domain: name)
        #expect(stored(Preferences.musicBackground) == MusicBackground.none.rawValue as NSString)

        // A new install writes nothing down, and takes the new first values.
        defaults.removePersistentDomain(forName: name)
        Preferences.keepEarlierDefaults(defaults, domain: name)
        for key in earlier.keys {
            #expect(stored(key) == nil, "\(key)")
        }
        #expect(stored(Preferences.defaultsVersion) == Preferences.earlierDefaults.keys.max()! as NSNumber)

        // Someone who went through an earlier change only gets the later ones.
        defaults.removePersistentDomain(forName: name)
        defaults.set(true, forKey: Preferences.onboardingDone)
        defaults.set(1, forKey: Preferences.defaultsVersion)
        Preferences.keepEarlierDefaults(defaults, domain: name)
        #expect(stored(Preferences.musicBackground) == nil)
        #expect(stored(Preferences.musicAccentTimeline) == true as NSNumber)
        #expect(stored(Preferences.musicAppBadge) == false as NSNumber)

        // From the last version, whose notch was glass with the app's icon on the cover: both stay.
        defaults.removePersistentDomain(forName: name)
        defaults.set(true, forKey: Preferences.onboardingDone)
        defaults.set(3, forKey: Preferences.defaultsVersion)
        Preferences.keepEarlierDefaults(defaults, domain: name)
        #expect(stored(Preferences.glassDarkness) == 0 as NSNumber)
        #expect(stored(Preferences.musicAppBadge) == true as NSNumber)
    }

    @Test("A new install starts haptic feedback and the animated cover as the Mac has its own, once, never over a value already there")
    func newInstallFollowsMac() throws {
        let name = "dev.vibe.Glance.tests.install-defaults"
        let defaults = try #require(UserDefaults(suiteName: name))
        func stored(_ key: String) -> NSObject? { defaults.persistentDomain(forName: name)?[key] as? NSObject }
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        // Reduce motion and haptic feedback both on.
        Preferences.keepEarlierDefaults(defaults, domain: name, mac: MacSettings(reducesMotion: true, hapticFeedback: true))
        #expect(stored(Preferences.haptics) == true as NSNumber)
        #expect(stored(Preferences.musicAnimatedArtwork) == false as NSNumber)
        #expect(stored(Preferences.defaultsVersion) == Preferences.earlierDefaults.keys.max()! as NSNumber)

        // Once only: the next launch leaves them, whatever the Mac has by then.
        Preferences.keepEarlierDefaults(defaults, domain: name, mac: MacSettings(reducesMotion: false, hapticFeedback: false))
        #expect(stored(Preferences.haptics) == true as NSNumber)
        #expect(stored(Preferences.musicAnimatedArtwork) == false as NSNumber)

        // Both off.
        defaults.removePersistentDomain(forName: name)
        Preferences.keepEarlierDefaults(defaults, domain: name, mac: MacSettings(reducesMotion: false, hapticFeedback: false))
        #expect(stored(Preferences.haptics) == false as NSNumber)
        #expect(stored(Preferences.musicAnimatedArtwork) == true as NSNumber)

        // A value there before the first launch stays.
        defaults.removePersistentDomain(forName: name)
        defaults.set(false, forKey: Preferences.haptics)
        Preferences.keepEarlierDefaults(defaults, domain: name, mac: MacSettings(reducesMotion: true, hapticFeedback: true))
        #expect(stored(Preferences.haptics) == false as NSNumber)
        #expect(stored(Preferences.musicAnimatedArtwork) == false as NSNumber)
    }

    @Test("An update keeps what it had, and doesn't read the Mac's settings")
    func updateIgnoresMac() throws {
        let name = "dev.vibe.Glance.tests.install-defaults-update"
        let defaults = try #require(UserDefaults(suiteName: name))
        func stored(_ key: String) -> NSObject? { defaults.persistentDomain(forName: name)?[key] as? NSObject }
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        var read = false
        func mac() -> MacSettings {
            read = true
            return MacSettings(reducesMotion: true, hapticFeedback: true)
        }

        // Up to date: the welcome tour closed, and every change of first values gone through.
        defaults.set(true, forKey: Preferences.onboardingDone)
        defaults.set(Preferences.earlierDefaults.keys.max()!, forKey: Preferences.defaultsVersion)
        Preferences.keepEarlierDefaults(defaults, domain: name, mac: mac())
        #expect(stored(Preferences.haptics) == nil)
        #expect(stored(Preferences.musicAnimatedArtwork) == nil)

        // From before changes of first values were kept: a display's look kept, and nothing else.
        defaults.removePersistentDomain(forName: name)
        defaults.set(0.4, forKey: Preferences.key(Preferences.glassDarkness, for: "display"))
        Preferences.keepEarlierDefaults(defaults, domain: name, mac: mac())
        #expect(stored(Preferences.haptics) == nil)
        #expect(stored(Preferences.musicAnimatedArtwork) == nil)

        // Through an earlier change of first values, with the welcome tour still open.
        defaults.removePersistentDomain(forName: name)
        defaults.set(1, forKey: Preferences.defaultsVersion)
        Preferences.keepEarlierDefaults(defaults, domain: name, mac: mac())
        #expect(stored(Preferences.haptics) == nil)
        #expect(stored(Preferences.musicAnimatedArtwork) == nil)
        #expect(!read)
    }

    @Test(
        "Haptic feedback is read as Trackpad settings keeps it, on until it's turned off",
        arguments: [
            ([:], true),
            (["ActuateDetents": 1], true),
            (["ActuateDetents": 0], false),
            (["ActuateDetents": 0, "ForceSuppressed": 1], false),
            (["ActuateDetents": 1, "ForceSuppressed": 0], true),
            (["ForceSuppressed": 1], false),
            (["ForceSuppressed": 0], true),
        ] as [([String: Int], Bool)])
    func trackpadHaptics(kept: [String: Int], on: Bool) {
        #expect(MacSettings.trackpadHaptics { kept[$0].map(NSNumber.init(value:)) } == on)
    }

    @Test("The layout falls back to the cover on top")
    func currentLayout() {
        preservingDefaults([Preferences.musicLayout]) {
            let defaults = UserDefaults.standard
            defaults.set("side", forKey: Preferences.musicLayout)
            #expect(PlayerLayout.current == .side)
            defaults.set("top", forKey: Preferences.musicLayout)
            #expect(PlayerLayout.current == .top)
            defaults.set("something else", forKey: Preferences.musicLayout)
            #expect(PlayerLayout.current == .top)
        }
    }
}

/// Which apps' music shows in the notch.
@Suite("Music apps", .serialized)
struct MusicAppsTests {
    private let keys = [Preferences.musicHiddenApps, Preferences.musicSeenApps, Preferences.musicShowsNewApps]
    private let first = "com.example.notch-tests.First"
    private let second = "com.example.notch-tests.Second"

    /// Runs `body` with no apps seen or hidden, putting the real lists back afterwards.
    private func withEmptyLists(_ body: () -> Void) {
        preservingDefaults(keys) {
            let defaults = UserDefaults.standard
            defaults.removeObject(forKey: Preferences.musicHiddenApps)
            defaults.removeObject(forKey: Preferences.musicSeenApps)
            defaults.removeObject(forKey: Preferences.musicShowsNewApps)
            body()
        }
    }

    @Test("With nothing stored, no apps are seen or hidden")
    func empty() {
        withEmptyLists {
            #expect(MusicApps.hidden.isEmpty)
            #expect(MusicApps.seen.isEmpty)
            #expect(MusicApps.signature == "")
        }
    }

    @Test("A helper apps play through, like WebKit's GPU process, is never listed as an app")
    func helpers() {
        withEmptyLists {
            MusicApps.remember("com.apple.WebKit.GPU")
            #expect(MusicApps.seen.isEmpty)
            // One saved before helpers were told apart isn't listed either.
            UserDefaults.standard.set("\(first),com.apple.WebKit.GPU", forKey: Preferences.musicSeenApps)
            #expect(MusicApps.seen == [first])
            #expect(!MusicApps.isHelper(first))
        }
    }

    @Test("New apps show unless that's turned off")
    func showsNewAppsDefault() {
        withEmptyLists {
            #expect(MusicApps.showsNewApps)
            UserDefaults.standard.set(false, forKey: Preferences.musicShowsNewApps)
            #expect(!MusicApps.showsNewApps)
        }
    }

    @Test("Music with no app known always shows")
    func unknownAppShows() {
        withEmptyLists {
            #expect(MusicApps.shows(nil))
        }
    }

    @Test("Hiding and showing an app")
    func hideAndShow() {
        withEmptyLists {
            MusicApps.set(first, shown: false)
            #expect(!MusicApps.shows(first))
            #expect(MusicApps.shows(second))
            #expect(MusicApps.hidden == [first])

            // Hiding it again doesn't list it twice.
            MusicApps.set(first, shown: false)
            #expect(MusicApps.hidden == [first])

            MusicApps.set(first, shown: true)
            #expect(MusicApps.shows(first))
            #expect(MusicApps.hidden.isEmpty)
        }
    }

    @Test("The lists are stored comma separated")
    func storedFormat() {
        withEmptyLists {
            MusicApps.set(first, shown: false)
            MusicApps.set(second, shown: false)
            #expect(UserDefaults.standard.string(forKey: Preferences.musicHiddenApps) == "\(first),\(second)")
        }
    }

    @Test("The signature changes with the hidden apps, not their order")
    func signature() {
        withEmptyLists {
            MusicApps.set(second, shown: false)
            MusicApps.set(first, shown: false)
            let signature = MusicApps.signature
            #expect(signature == [first, second].sorted().joined(separator: ","))
            MusicApps.set(first, shown: true)
            #expect(MusicApps.signature != signature)
        }
    }

    @Test("An app playing for the first time joins the list, shown")
    func rememberShown() {
        withEmptyLists {
            MusicApps.remember(first)
            #expect(MusicApps.seen == [first])
            #expect(MusicApps.shows(first))
        }
    }

    @Test("An app playing for the first time joins hidden when new apps don't show")
    func rememberHidden() {
        withEmptyLists {
            UserDefaults.standard.set(false, forKey: Preferences.musicShowsNewApps)
            MusicApps.remember(first)
            #expect(MusicApps.seen == [first])
            #expect(!MusicApps.shows(first))
        }
    }

    @Test("An app already listed keeps its choice when it plays again")
    func rememberKnown() {
        withEmptyLists {
            MusicApps.remember(first)
            MusicApps.set(first, shown: false)
            UserDefaults.standard.set(true, forKey: Preferences.musicShowsNewApps)
            MusicApps.remember(first)
            #expect(MusicApps.seen == [first])
            #expect(!MusicApps.shows(first))
        }
    }

    @Test("Adding an app lists it, shown, even if it was hidden")
    func add() {
        withEmptyLists {
            MusicApps.set(first, shown: false)
            MusicApps.add(first)
            #expect(MusicApps.seen == [first])
            #expect(MusicApps.shows(first))
        }
    }

    @Test("Forgetting an app takes it off the list and shows it")
    func forget() {
        withEmptyLists {
            MusicApps.remember(first)
            MusicApps.remember(second)
            MusicApps.set(first, shown: false)
            MusicApps.forget(first)
            #expect(MusicApps.seen == [second])
            #expect(MusicApps.shows(first))
        }
    }

    @Test("An app that isn't installed is named from its identifier")
    func nameOfMissingApp() {
        #expect(MusicApps.name(of: "com.example.notch-tests.NotARealPlayer") == "NotARealPlayer")
        #expect(MusicApps.name(of: "NoDots") == "NoDots")
    }

    @Test("Music, which is always installed, can't be taken off the list")
    func musicNotRemovable() {
        #expect(!MusicApps.removable(PlayerScripting.music))
    }

    @Test("Any other app can be taken off the list")
    func otherRemovable() {
        #expect(MusicApps.removable(first))
    }

    @Test("Music and Spotify come first, then the other apps by name")
    func listedOrder() {
        let zed = "com.example.notch-tests.Zed"
        let alpha = "org.example.notch-tests.Alpha"
        let middle = "net.example.notch-tests.middle"
        let listed = MusicApps.listed(seen: [zed, alpha, middle])
        // Music is always installed; Spotify only shows when it is, or has played.
        #expect(listed.first == PlayerScripting.music)
        #expect(Array(listed.suffix(3)) == [alpha, middle, zed])
        #expect(listed.filter { $0 == PlayerScripting.music }.count == 1)
    }

    @Test("Spotify is listed once it has played, installed or not")
    func listedSpotifyOnce() {
        let listed = MusicApps.listed(seen: [PlayerScripting.spotify, first])
        #expect(listed.contains(PlayerScripting.spotify))
        #expect(listed.filter { $0 == PlayerScripting.spotify }.count == 1)
        #expect(listed.last == first)
    }
}

extension PreferencesTests {
    @Test("External displays start hidden in full screen, preserving their explicit choices")
    func externalFullScreen() {
        let name = "ExternalFullScreen-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: Preferences.hideInFullScreen)
        #expect(Preferences.hidesInFullScreen("external", defaults: defaults))
        #expect(!Preferences.hidesInFullScreen("built-in", builtIn: true, defaults: defaults))
        defaults.set(false, forKey: Preferences.key(Preferences.hideInFullScreen, for: "external"))
        #expect(!Preferences.hidesInFullScreen("external", defaults: defaults))
        #expect(Preferences.hidesInFullScreen("new-external", defaults: defaults))
    }
}
