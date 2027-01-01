//
//  LevelKeyMap.swift
//  Glance
//
//  Created by Gaty on 01/01/2027.
//

import AppKit
import Carbon.HIToolbox
import Combine
import IOKit.hid
import IOKit.hidsystem
import os

/// The sound's and the brightness's keys without `Accessibility`, which taking them on their way to macOS needs (see
/// `LevelKeys`) and a new Glance doesn't have: each level then showed in macOS's banner alone, and nothing in the notch
/// (the user, 2027-01-01). The keyboards send them as F16 to F20 instead, as Apple's technical note TN2450 has keys
/// sent as others, and Glance has those as shortcuts of its own. Neither takes a permission: macOS 27.4 keeps only
/// letters, digits, signs and the keypad from being sent as another key.
///
/// The keyboards keep sending them so until they're told otherwise, even with Glance gone, and the keys would do
/// nothing then. So they're macOS's again whenever the notch has nothing to show a level in, on the lock screen, for
/// another user, and as Glance quits, and a small program beside it gives them back should it stop any other way (see
/// `KeyReturn`). Without that program, none is taken.
///
/// What another app or the user has a key sent as stays. The keyboard's light has no free key left to be sent as, so
/// its keys are macOS's.
@MainActor
final class LevelKeyMap {
    static let shared = LevelKeyMap()

    /// `log stream --predicate 'subsystem == "dev.vibe.Glance" AND category == "levelKeys"'`.
    nonisolated static let log = Logger(subsystem: "dev.vibe.Glance", category: "levelKeys")

    /// A keyboard: what its keys are sent as, and having them sent as others.
    struct Keyboard: @unchecked Sendable {
        let pairs: () -> [KeyPair]
        let send: ([KeyPair]) -> Bool
    }

    /// Everything of the Mac's it goes by, which a test makes up.
    struct Mac {
        /// Whether the keys are Glance's to take at all.
        var wants: @MainActor () -> Bool
        /// Those it can answer, asked from a queue of their own.
        var answers: @Sendable () -> Set<LevelKey.Name>
        var keyboards: @Sendable () -> [Keyboard]
        /// Whether someone gives the keys back should Glance stop.
        var guarded: @MainActor () -> Bool
        /// Hears these keys alone, as they're sent.
        var hear: @MainActor (Set<LevelKey.Name>) -> Void
    }

    private let mac: Mac
    /// The keyboards are asked and told here, one change at a time.
    private let queue = DispatchQueue(label: "dev.vibe.Glance.levelKeyMap", qos: .userInitiated)
    /// Those the keyboards send as Glance's now.
    private(set) var taken: Set<LevelKey.Name> = []
    /// Counted up at each look, so a late answer to an earlier one is let go.
    private var looks = 0
    /// Nothing's asked of the Mac until then, nor by a test that isn't about this.
    private var started: Bool
    private var arrivals: IONotificationPortRef?
    private var output: AnyCancellable?

    init(_ mac: Mac = .real, started: Bool = false) { (self.mac, self.started) = (mac, started) }

    /// Follows all that decides whose the keys are. Glance alone, never a test.
    func start() {
        guard NotchSwipes.isGlance, !started else { return }
        started = true
        func follow(_ center: NotificationCenter, _ names: [Notification.Name]) {
            for name in names {
                center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { LevelKeyMap.shared.update() } }
            }
        }
        follow(.default, [UserDefaults.didChangeNotification, NSApplication.didChangeScreenParametersNotification])
        // Another app that had the keys may have quit, or this user may be gone to another.
        follow(
            NSWorkspace.shared.notificationCenter,
            [
                NSWorkspace.didTerminateApplicationNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                NSWorkspace.didWakeNotification,
            ])
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LevelKeyMap.shared.giveBack() }
        }
        // Another output may take no level, or not go silent.
        output = AudioOutput.shared.$current.removeDuplicates().receive(on: DispatchQueue.main).sink { _ in
            MainActor.assumeIsolated { LevelKeyMap.shared.update() }
        }
        followKeyboards()
        update()
    }

    /// Takes the keys, or gives them back, as things are now.
    func update() {
        guard started else { return }
        looks += 1
        let look = looks, wants = mac.wants(), answers = mac.answers
        queue.async {
            let keys = wants ? answers() : []
            DispatchQueue.main.async { MainActor.assumeIsolated { if look == self.looks { self.take(keys, at: look) } } }
        }
    }

    private func take(_ keys: Set<LevelKey.Name>, at look: Int) {
        var keys = keys
        if !keys.isEmpty, !mac.guarded() {
            Self.log.error("No one would give the keys back: they stay with macOS")
            keys = []
        }
        // Heard before they're sent, and until they no longer are.
        mac.hear(taken.union(keys))
        let keyboards = mac.keyboards
        queue.async {
            let sent = Self.send(keys, from: keyboards())
            DispatchQueue.main.async { MainActor.assumeIsolated { if look == self.looks { self.sent(sent) } } }
        }
    }

    private func sent(_ keys: Set<LevelKey.Name>) {
        mac.hear(keys)
        guard keys != taken else { return }
        taken = keys
        let names = keys.map { "\($0)" }.sorted().joined(separator: ", ")
        Self.log.notice("The keyboards send Glance \(keys.isEmpty ? "no keys" : names, privacy: .public)")
    }

    /// Now, and for good: Glance is quitting.
    func giveBack() {
        guard started else { return }
        looks += 1
        let keyboards = mac.keyboards
        queue.sync { _ = Self.send([], from: keyboards()) }
        sent([])
    }

    /// Has the keyboards send these keys as Glance's, and no others of its own; those that any of them does.
    nonisolated private static func send(_ keys: Set<LevelKey.Name>, from keyboards: [Keyboard]) -> Set<LevelKey.Name> {
        keyboards.reduce(into: []) { sent, keyboard in
            let now = keyboard.pairs(), next = KeyPair.pairs(now, with: keys)
            guard now == next || keyboard.send(next) else { return log.error("A keyboard wouldn't send its keys as others") }
            sent.formUnion(KeyPair.taken(in: next))
        }
    }

    /// A keyboard connected later sends its keys as macOS has them.
    private func followKeyboards() {
        guard arrivals == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        arrivals = port
        IONotificationPortSetDispatchQueue(port, .main)
        var found: io_iterator_t = 0
        let came: IOServiceMatchingCallback = { _, iterator in
            LevelKeyMap.empty(iterator)
            // Its input service comes up just after it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { LevelKeyMap.shared.update() } }
        }
        guard IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("IOHIDEventService"), came, nil, &found) == KERN_SUCCESS
        else { return }
        Self.empty(found)
    }

    /// It tells of the next ones only once these are taken.
    nonisolated private static func empty(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }
}

/// A key a keyboard sends as another: each is its usage page in the upper half and its usage in the lower, as
/// macOS has them (TN2450).
struct KeyPair: Equatable, Sendable {
    var from: UInt64
    var to: UInt64

    /// What a key says on one keyboard or another: the consumer page's, the keyboard page's own, and those of the top row
    /// of Apple's. All that macOS 27.4's own reading of the keyboard takes for it.
    static let says: [LevelKey.Name: [UInt64]] = [
        .soundUp: [0xC_0000_00E9, 0x7_0000_0080], .soundDown: [0xC_0000_00EA, 0x7_0000_0081], .mute: [0xC_0000_00E2, 0x7_0000_007F],
        .brighter: [0xC_0000_006F, 0xFF_0000_0004, 0xFF01_0000_0020], .dimmer: [0xC_0000_0070, 0xFF_0000_0005, 0xFF01_0000_0021],
    ]

    /// The key it's sent as, F16 to F20, which hardly any keyboard has and macOS does nothing with, and that key's code.
    static let sentAs: [LevelKey.Name: (usage: UInt64, code: Int)] = [
        .soundDown: (0x7_0000_006B, kVK_F16), .soundUp: (0x7_0000_006C, kVK_F17), .mute: (0x7_0000_006D, kVK_F18), .dimmer: (0x7_0000_006E, kVK_F19),
        .brighter: (0x7_0000_006F, kVK_F20),
    ]

    private static let names: [LevelKey.Name] = [.soundUp, .soundDown, .mute, .brighter, .dimmer]

    static func pairs(of name: LevelKey.Name) -> [KeyPair] {
        guard let to = sentAs[name]?.usage else { return [] }
        return says[name, default: []].map { KeyPair(from: $0, to: to) }
    }

    /// All of Glance's.
    static let own = names.flatMap(pairs)

    /// What a keyboard is to send with these keys Glance's and no others: what's sent otherwise already stays, and a
    /// key that is, or whose stand-in another key is sent as, isn't taken.
    static func pairs(_ now: [KeyPair], with keys: Set<LevelKey.Name>) -> [KeyPair] {
        let others = now.filter { !own.contains($0) }
        return others
            + names.filter { name in
                keys.contains(name) && !others.contains { says[name]!.contains($0.from) || $0.to == sentAs[name]!.usage }
            }.flatMap(pairs)
    }

    /// The keys that are Glance's among a keyboard's.
    static func taken(in pairs: [KeyPair]) -> Set<LevelKey.Name> { Set(names.filter { name in Self.pairs(of: name).allSatisfy(pairs.contains) }) }
}

extension LevelKeyMap.Keyboard {
    private static let map = "UserKeyMapping", from = "HIDKeyboardModifierMappingSrc", to = "HIDKeyboardModifierMappingDst"

    /// Every keyboard, and every other thing with keys for the sound, as headphones on a wire.
    @Sendable static func all() -> [Self] {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        return services.filter {
            IOHIDServiceClientConformsTo($0, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0
                || IOHIDServiceClientConformsTo($0, UInt32(kHIDPage_Consumer), UInt32(kHIDUsage_Csmr_ConsumerControl)) != 0
        }.map { service in
            // It answers nothing once the client is gone.
            Self {
                withExtendedLifetime(client) { read(IOHIDServiceClientCopyProperty(service, map as CFString)) }
            } send: { pairs in
                withExtendedLifetime(client) { IOHIDServiceClientSetProperty(service, map as CFString, pairs.map { [from: $0.from, to: $0.to] } as CFArray) }
            }
        }
    }

    static func read(_ property: CFTypeRef?) -> [KeyPair] {
        (property as? [[String: Any]] ?? []).compactMap { pair in
            guard let from = pair[from] as? NSNumber, let to = pair[to] as? NSNumber else { return nil }
            return KeyPair(from: from.uint64Value, to: to.uint64Value)
        }
    }
}

extension LevelKeyMap.Mac {
    @MainActor static let real = Self(
        wants: {
            !AccessibilityAccess.isWhole && LevelWatch.silences() && !ScreenLock.shared.isLocked
                && (CGSessionCopyCurrentDictionary() as? [String: Any])?[kCGSessionOnConsoleKey] as? Bool != false
        }, answers: { LevelChange.shared.answers() }, keyboards: LevelKeyMap.Keyboard.all,
        guarded: { KeyReturn.shared.start() }, hear: { LevelHotKeys.shared.hear($0) })
}

/// F16 to F20 as shortcuts, pressed in any app, each for the key it stands for: alone, with Shift, and with Shift and
/// Option for a quarter of a step. With Option alone it opens the level's page in System Settings, as macOS's does.
@MainActor
final class LevelHotKeys {
    static let shared = LevelHotKeys()

    /// What's held with a key.
    enum Held: UInt32, CaseIterable {
        case nothing, shift, shiftOption, option
        var modifiers: Int { [0, shiftKey, shiftKey | optionKey, optionKey][Int(rawValue)] }
    }

    nonisolated private static let signature: OSType = "GLLV".utf8.reduce(0) { $0 << 8 | OSType($1) }
    private var heard: [LevelKey.Name: [EventHotKeyRef]] = [:]
    private var handler: EventHandlerRef?
    /// A monitor's key held, pressed again at the keyboard's pace.
    private var again: Timer?

    /// Those heard from now on. What another app has as its shortcut already is heard by both.
    func hear(_ keys: Set<LevelKey.Name>) {
        guard keys != Set(heard.keys) else { return }
        listen()
        for (name, shortcuts) in heard where !keys.contains(name) {
            shortcuts.forEach { UnregisterEventHotKey($0) }
            heard[name] = nil
        }
        for name in keys where heard[name] == nil {
            heard[name] = Held.allCases.compactMap { held in
                var shortcut: EventHotKeyRef?
                let id = EventHotKeyID(signature: Self.signature, id: UInt32(name.rawValue) << 8 | held.rawValue)
                let status = RegisterEventHotKey(
                    UInt32(KeyPair.sentAs[name]!.code), UInt32(held.modifiers), id, GetApplicationEventTarget(), 0, &shortcut)
                if status != noErr { LevelKeyMap.log.error("macOS won't have a shortcut for \(name.rawValue, privacy: .public): \(status, privacy: .public)") }
                return shortcut
            }
        }
    }

    private func listen() {
        guard handler == nil else { return }
        let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var id = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard status == noErr, id.signature == LevelHotKeys.signature, let name = LevelKey.Name(rawValue: Int(id.id >> 8)),
                    let held = Held(rawValue: id.id & 0xFF)
                else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                // The application's own target, so on the main thread.
                MainActor.assumeIsolated { LevelHotKeys.shared.took(name, held, pressed: pressed) }
                return noErr
            }, kinds.count, kinds, nil, &handler)
    }

    private func took(_ name: LevelKey.Name, _ held: Held, pressed: Bool) {
        again?.invalidate()
        again = nil
        let key = LevelKey(name, pressed: pressed, fine: held == .shiftOption, shift: held == .shift)
        guard held != .option else {
            if pressed { LevelKey.openSettings(for: key.kind) }
            return
        }
        guard pressed else { return LevelChange.shared.letGo(of: key) }
        guard key.kind == .display, let display = MonitorBrightness.shared.focused() else { return LevelChange.shared.pressed(key) }
        MonitorBrightness.shared.press(key, on: display)
        // For as long as it's held, should letting go never be heard, for twice as many steps as there are.
        var left = 2 * (key.fine ? 64 : 16)
        let timer = Timer(fire: .now + NSEvent.keyRepeatDelay, interval: NSEvent.keyRepeatInterval, repeats: true) { timer in
            left -= 1
            if left < 1 { return timer.invalidate() }
            MonitorBrightness.shared.press(key, on: display)
        }
        again = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}

/// A small program that waits for as long as Glance is open, for nothing: what it reads from ends as Glance does,
/// however that is, and it has the keyboards send no more keys as Glance's. It's the library in the app's own folder
/// that reads what's playing, in a perl of its own (see NowPlayingHelper.swift).
@MainActor
final class KeyReturn {
    static let shared = KeyReturn()

    private var program: Process?
    private var line: Pipe?
    private var began = Date.distantPast
    /// It ended as soon as it was started, and isn't started again.
    private var fails = false

    /// Whether there's one, started the first time it's asked for, and there until Glance quits.
    func start() -> Bool {
        if program?.isRunning == true { return true }
        guard !fails, let library = NowPlaying.helperLibrary else { return false }
        let program = Process(), line = Pipe()
        program.executableURL = URL(filePath: "/usr/bin/perl")
        program.arguments = ["-e", NowPlaying.loader(for: "glance_give_keys_back"), library.path]
        program.standardInput = line
        program.standardOutput = FileHandle.nullDevice
        program.standardError = FileHandle.nullDevice
        program.terminationHandler = { ended in
            // Gone by itself, with the keys still Glance's: another takes its place, or they're macOS's.
            DispatchQueue.main.async { MainActor.assumeIsolated { KeyReturn.shared.ended(ended) } }
        }
        do { try program.run() } catch { return false }
        (self.program, self.line, began) = (program, line, .now)
        // What to give back; it reads on until the line ends.
        let own = KeyPair.own.map { "\($0.from) \($0.to)" }.joined(separator: "\n")
        try? line.fileHandleForWriting.write(contentsOf: Data((own + "\n").utf8))
        return true
    }

    private func ended(_ program: Process) {
        guard self.program === program else { return }
        fails = -began.timeIntervalSinceNow < 5
        LevelKeyMap.log.error("What gives the keys back ended: \(program.terminationStatus, privacy: .public)")
        LevelKeyMap.shared.update()
    }
}
