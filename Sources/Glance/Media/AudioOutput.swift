//
//  AudioOutput.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import SwiftUI

/// The Mac's sound output: which device is playing, and a menu to switch to another.
@MainActor
final class AudioOutput: NSObject, ObservableObject {
    static let shared = AudioOutput()

    /// An SF Symbol for the current device, such as AirPods Pro, or for the built-in speakers a speaker.
    @Published private(set) var symbol = "speaker.wave.3.fill"
    /// How far the speaker's three waves are lit (see `waves`); nil for an output pictured as its model.
    @Published private(set) var speakerLevel: Double?
    /// The same by the Mac's own volume, as the menu bar's Sound icon is lit, for Settings' picture of it.
    @Published private(set) var macLevel = 1.0
    var menuBarSymbol: String { speakerLevel == nil ? symbol : Self.speakerSymbol(level: macLevel, muted: false) }
    /// On a call's button: what it plays on, as Apple's own calls picture it (`audioRouteGlyphFor:`, ConversationKit),
    /// or for the Mac's speakers a speaker, whatever the volume.
    var callSymbol: String { Self.callSymbol(symbol) }
    nonisolated static func callSymbol(_ symbol: String) -> String { symbol.hasPrefix("speaker.") ? "speaker.wave.3.fill" : symbol }
    @Published private(set) var devices: [Device] = []
    @Published private(set) var current = AudioDeviceID(0)
    private var appVolumeWatch: AnyCancellable?
    private var watchedOutput = AudioDeviceID(0)
    private var volumeWatches: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    private override init() {
        super.init()
        refresh()
        var address = AudioProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioProperty.system, &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        address = AudioProperty.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioProperty.system, &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        appVolumeWatch = AppVolume.shared.$level.removeDuplicates().sink { [weak self] level in
            self?.refreshSymbol(appLevel: level)
        }
    }

    func soundMenu() -> SoundOutputMenu { menu() }

    func refreshDevices() { refresh() }

    func chooseOutput(_ device: Device) { Self.use(device.id) }

    /// As the Mac's Sound menu: Sound, the playing app's volume, then every output, each in a circle,
    /// the one playing in the accent color, and AirPods with each earbud's and their case's
    /// battery, then Sound Settings. Its arrow points to the button center.
    /// `withVolume` false leaves the playing app's volume out, where it isn't what's heard, as on a
    /// call.
    /// `outputsOnly`, as a call's own: the outputs alone, with no words or settings around them.
    /// Calls and the player share their rows, glass and interaction. A call retains its temporary
    /// output choice through automatic headphone switching.
    func menu(withVolume: Bool = true, outputsOnly: Bool = false) -> SoundOutputMenu {
        refreshDevices()
        let menu = SoundOutputMenu(
            devices: devices, current: current, volume: AppVolume.shared,
            withVolume: withVolume, outputsOnly: outputsOnly,
            choose: { [weak self] device in
                if outputsOnly { self?.chooseForCall(device.id) } else { self?.chooseOutput(device) }
            }, settings: openSoundSettings)
        menu.follow(self)
        return menu
    }

    @objc fileprivate func openSoundSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    /// Each Bluetooth device as last read, by its name in lowercase.
    fileprivate static var bluetooth: [String: DeviceWatch.BluetoothInfo] = [:]

    fileprivate static func readBluetooth() async {
        bluetooth.merge(await DeviceWatch.bluetoothReport(), uniquingKeysWith: kept)
        bluetoothReads += 1
    }

    /// How many times they've been read, so a picture worked out from an earlier read is redone.
    fileprivate static var bluetoothReads = 0

    /// A device's latest report, keeping its model from an earlier one: macOS can list a pair
    /// that's just connected before it tells what model they are.
    nonisolated static func kept(_ old: DeviceWatch.BluetoothInfo, _ new: DeviceWatch.BluetoothInfo) -> DeviceWatch.BluetoothInfo {
        var info = new
        info.product = new.product ?? old.product
        info.vendor = new.vendor ?? old.vendor
        info.kind = new.kind ?? old.kind
        return info
    }

    /// While a Bluetooth output's model isn't known yet, the report is read again, as macOS lists a
    /// pair a moment after its sound goes to them, and their model sometimes later still.
    private var modelTask: Task<Void, Never>?
    nonisolated static let modelRetries: [Double] = [0, 1, 2, 3, 5, 8]

    /// On a call, the choice is kept through AirPods' automatic switching, which takes the sound
    /// back to AirPods being worn while a call plays on them, as it can't tell the choice was made
    /// by hand: the call's app takes a second or so to follow the Mac's output, and its sound left on
    /// the AirPods until then is what brings them back. Put back at most twice, for a few seconds,
    /// so it never keeps on against anything else.
    private func chooseForCall(_ id: AudioDeviceID) {
        chosen = Choice(device: id, at: .now, left: Choice.putBacks)
        Self.use(id)
    }

    struct Choice: Equatable {
        var device: AudioDeviceID
        var at: Date
        var left: Int
        static let putBacks = 2
        static let keptFor: TimeInterval = 6

        /// Whether the output's having changed to `current` is taken back to the choice.
        func putsBack(_ current: AudioDeviceID, at now: Date) -> Bool {
            current != device && left > 0 && now.timeIntervalSince(at) < Self.keptFor
        }
    }

    private var chosen: Choice?

    private static func use(_ device: AudioDeviceID) {
        var id = device
        var address = AudioProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectSetPropertyData(AudioProperty.system, &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id)
    }

    private func refresh() {
        let current = Self.defaultOutput
        if var choice = chosen {
            if choice.putsBack(current, at: .now), Self.outputs().contains(where: { $0.id == choice.device }) {
                choice.left -= 1
                chosen = choice
                Self.use(choice.device)
                return
            }
            if current != choice.device || Date.now.timeIntervalSince(choice.at) >= Choice.keptFor { chosen = nil }
        }
        devices = Self.outputs()
        self.current = current
        watchVolume(of: current)
        hardware = Self.outputLevel(of: current)
        fixedLook = nil
        refreshSymbol(appLevel: AppVolume.shared.level)
        let device = devices.first { $0.id == current }
        // Bluetooth headphones are pictured as their model once System Information has told it,
        // which can take a few seconds after they've connected.
        modelTask?.cancel()
        guard let device, DeviceWatch.isBluetooth(device.transport), device.model == nil else { return }
        modelTask = Task { [weak self] in
            for wait in Self.modelRetries {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, Self.defaultOutput == device.id else { return }
                await Self.readBluetooth()
                guard !Task.isCancelled else { return }
                if let model = Self.outputs().first(where: { $0.id == device.id })?.model {
                    self?.symbol = model.symbol
                    return
                }
            }
        }
    }

    /// Device changes rebuild the volume listeners; volume changes only redraw the symbol.
    private func watchVolume(of device: AudioDeviceID) {
        guard device != watchedOutput else { return }
        for (var address, listener) in volumeWatches {
            AudioObjectRemovePropertyListenerBlock(watchedOutput, &address, .main, listener)
        }
        volumeWatches.removeAll()
        watchedOutput = device
        guard device != 0 else { return }
        for selector in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
            for channel: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
                var address = AudioProperty.address(selector, scope: kAudioObjectPropertyScopeOutput)
                address.mElement = channel
                guard AudioObjectHasProperty(device, &address) else { continue }
                let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.hardware = Self.outputLevel(of: device)
                        self.refreshSymbol(appLevel: AppVolume.shared.level)
                    }
                }
                if AudioObjectAddPropertyListenerBlock(device, &address, .main, listener) == noErr {
                    volumeWatches.append((address, listener))
                }
            }
        }
    }

    /// The Mac's own volume for the output, as macOS last told it.
    private var hardware = (level: 1.0, muted: false)
    /// The output's own picture, nil for the laptop's speakers: worked out once for each output
    /// and each read of Bluetooth's models, as it looks up symbol images, about a millisecond.
    private var fixedLook: (id: AudioDeviceID, read: Int, symbol: String?)?

    /// Told on every move of the Sound slider, so it does next to nothing then (profiled
    /// 2026-11-30: picturing the AirPods and asking Core Audio for the Mac's volume on each move took
    /// most of what a move cost): what's published, and so the player redrawn, only when the speaker
    /// it shows changes.
    private func refreshSymbol(appLevel: Double) {
        if fixedLook?.id != current || fixedLook?.read != Self.bluetoothReads {
            fixedLook = (current, Self.bluetoothReads, Self.fixedSymbol(device: devices.first { $0.id == current }))
        }
        let shown = Self.shownLevel(appLevel: appLevel, outputLevel: hardware.level, muted: hardware.muted)
        let symbol = fixedLook?.symbol ?? Self.speakerSymbol(level: shown, muted: hardware.muted)
        let level = symbol.hasPrefix("speaker.") ? Self.waves(shown) : nil
        if symbol != self.symbol { self.symbol = symbol }
        if level != speakerLevel { speakerLevel = level }
        let mac = hardware.muted ? 0 : Self.waves(hardware.level)
        if mac != macLevel { macLevel = mac }
    }

    /// How far the menu bar's speaker is lit at a level: its three waves always show, one lit below a
    /// third, two below two thirds, then all, the rest faint. The values and where they change are
    /// Control Center's own (macOS 27.4, read from its code 2026-12-27).
    nonisolated static func waves(_ level: Double) -> Double {
        if level <= 0 { return 0 }
        if level < 0.333 { return 0.01 }
        if level < 0.667 { return 0.34 }
        return 1
    }

    /// The speaker itself, crossed out when it's silent.
    nonisolated static func speakerSymbol(level: Double, muted: Bool) -> String {
        muted || level <= 0 ? "speaker.slash.fill" : "speaker.wave.3.fill"
    }

    /// The speaker's waves say what the Sound slider beside them sets, the playing app's volume:
    /// full, it's full whatever the Mac's own volume, which the menu bar shows (the user, 2026-11-30:
    /// at full it showed two waves, the app's volume times the Mac's). A Mac muted or turned all the
    /// way down is silent all the same.
    nonisolated static func shownLevel(appLevel: Double, outputLevel: Double, muted: Bool) -> Double {
        muted || outputLevel <= 0 ? 0 : min(max(appLevel, 0), 1)
    }

    static func controlSymbol(device: Device?, appLevel: Double, outputLevel: Double, muted: Bool) -> String {
        fixedSymbol(device: device) ?? speakerSymbol(level: shownLevel(appLevel: appLevel, outputLevel: outputLevel, muted: muted), muted: muted)
    }

    /// The output's own picture, or nil for the laptop's speakers, whose waves follow the volume.
    static func fixedSymbol(device: Device?) -> String? {
        guard let device else { return nil }
        if device.transport == kAudioDeviceTransportTypeBuiltIn, device.symbol != "headphones" { return nil }
        return device.model?.symbol ?? device.symbol
    }

    /// What macOS 27.3's volume banner shows in place of the speaker, as Control Center picks it
    /// (read from its code, 2026-12-18): a model macOS knows, such as AirPods, Beats, a HomePod or an
    /// Apple display, as itself; a TV or a display as one; anything else, the Mac's own speakers,
    /// headphones, USB and other makers' Bluetooth and AirPlay, as nothing, so the speaker shows.
    static func bannerSymbol(device: Device?) -> String? {
        guard let device, device.transport != kAudioDeviceTransportTypeBuiltIn else { return nil }
        if let model = device.model { return model.symbol }
        switch device.transport {
        case kAudioDeviceTransportTypeHDMI: return "tv"
        case kAudioDeviceTransportTypeDisplayPort: return "display"
        default: return nil
        }
    }

    private static func outputLevel(of device: AudioDeviceID) -> (level: Double, muted: Bool) {
        func value<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, channel: AudioObjectPropertyElement, initial: T) -> T? {
            var address = AudioProperty.address(selector, scope: kAudioObjectPropertyScopeOutput)
            address.mElement = channel
            var result = initial
            var size = UInt32(MemoryLayout<T>.size)
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &result) == noErr else { return nil }
            return result
        }
        let main = value(kAudioDevicePropertyVolumeScalar, channel: kAudioObjectPropertyElementMain, initial: Float32(1))
        let channels = [1, 2].compactMap { value(kAudioDevicePropertyVolumeScalar, channel: $0, initial: Float32(1)) }
        let level = main.map(Double.init) ?? (channels.isEmpty ? 1 : Double(channels.reduce(0, +)) / Double(channels.count))
        let muted = value(kAudioDevicePropertyMute, channel: kAudioObjectPropertyElementMain, initial: UInt32(0)) == 1
        return (min(max(level, 0), 1), muted)
    }

    // MARK: Core Audio

    /// A place the sound can go, with its symbol, and how it's connected.
    struct Device: Equatable {
        let id: AudioDeviceID
        let name: String
        let symbol: String
        let transport: UInt32

        /// How macOS pictures this very model, once it's known: Bluetooth headphones by what System
        /// Information reports of them, anything else that names its model by that.
        @MainActor var model: DeviceSymbols? {
            if DeviceWatch.isBluetooth(transport) {
                return AudioOutput.bluetooth[name.lowercased()]?.modelSymbols
            }
            return AudioProperty.modelUID(of: id).flatMap(SystemDevices.symbols(model:))
        }

        /// As the Mac's Sound menu pictures it: the Mac itself for its own speakers, the model
        /// macOS knows it as, a display or a TV for one, otherwise what it is, outlined.
        @MainActor var pictured: String {
            let builtIn = transport == kAudioDeviceTransportTypeBuiltIn && !name.lowercased().contains("headphone")
            if builtIn { return SystemDevices.thisMac.symbol }
            if let model { return model.symbol }
            switch transport {
            case kAudioDeviceTransportTypeHDMI: return "tv"
            case kAudioDeviceTransportTypeDisplayPort: return "display"
            default: return symbol.replacingOccurrences(of: ".fill", with: "")
            }
        }
    }

    static var defaultOutput: AudioDeviceID {
        var id = AudioDeviceID(0)
        _ = AudioProperty.read(AudioProperty.system, kAudioHardwarePropertyDefaultOutputDevice, &id)
        return id
    }

    static func outputs() -> [Device] {
        AudioProperty.readArray(AudioProperty.system, kAudioHardwarePropertyDevices)
            .filter { AudioProperty.size(of: $0, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput) > 0 }
            .filter { !(AudioProperty.uid(of: $0)?.hasPrefix(AudioProperty.ownDevicePrefix) ?? false) }
            // macOS's own hidden aggregate, made while an app records and plays at once, isn't a place to play.
            .filter { !Self.isSystemAggregate(uid: AudioProperty.uid(of: $0)) }
            .filter { id in
                var alive: UInt32 = 1, eligible: UInt32 = 1, hidden: UInt32 = 0
                _ = AudioProperty.read(id, kAudioDevicePropertyDeviceIsAlive, &alive)
                _ = AudioProperty.read(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioObjectPropertyScopeOutput, &eligible)
                _ = AudioProperty.read(id, kAudioDevicePropertyIsHidden, &hidden)
                return alive != 0 && eligible != 0 && hidden == 0
            }
            .map { id in
                var name: Unmanaged<CFString>?
                var transport: UInt32 = 0
                _ = AudioProperty.read(id, kAudioObjectPropertyName, &name)
                _ = AudioProperty.read(id, kAudioDevicePropertyTransportType, &transport)
                let title = name?.takeRetainedValue() as String? ?? String(localized: "Output")
                return Device(id: id, name: title, symbol: symbol(name: title, transport: transport), transport: transport)
            }
    }

    nonisolated static func isSystemAggregate(uid: String?) -> Bool {
        uid?.hasPrefix("CADefaultDeviceAggregate") == true
    }

    /// What it is, until macOS says which model (see `Device.model`).
    static func symbol(name: String, transport: UInt32) -> String {
        if name.lowercased().contains("headphone") { return "headphones" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "speaker.wave.2.fill"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        default: return "hifispeaker.fill"
        }
    }
}

/// An AppKit slider handles clicks, drags and accessibility through the native control, with
/// a revisioned value so an asynchronous volume read cannot undo an edit.
final class VolumeMenuSlider: NSView {
    let level: VolumeSlider.Level
    private var volumeWatch: AnyCancellable?

    init(volume: AppVolume?, level: VolumeSlider.Level? = nil) {
        let inset = SoundLook.inset
        self.level = level ?? VolumeSlider.Level(volume?.level ?? 0.5) { [weak volume] in volume?.set($0) }
        super.init(frame: NSRect(x: 0, y: 0, width: SoundLook.width, height: SoundLook.sliderHeight))
        autoresizingMask = [.width]
        let host = NSHostingView(rootView: VolumeSlider(volume: volume, level: self.level).environment(\.controlActiveState, .key))
        if let volume {
            // Only for another app, which may or may not be changeable: rebuilt on every move of a
            // drag, the slider fell behind the pointer.
            volumeWatch = volume.$app.removeDuplicates().dropFirst().sink { [weak self, weak host] _ in
                Task { @MainActor in
                    guard let self else { return }
                    host?.rootView = VolumeSlider(volume: volume, level: self.level).environment(\.controlActiveState, .key)
                }
            }
        }
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            host.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            host.topAnchor.constraint(equalTo: topAnchor), host.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    struct VolumeSlider: View {
        let volume: AppVolume?
        @ObservedObject var level: Level

        /// The binding's value and a revision, so a read begun before an edit cannot undo it.
        final class Level: ObservableObject {
            @Published private(set) var value: Double
            private let moved: (Double) -> Void
            private(set) var revision = 0

            init(_ value: Double, moved: @escaping (Double) -> Void) {
                self.value = value
                self.moved = moved
            }

            func move(to value: Double) {
                guard value != self.value else { return }
                self.value = value
                revision += 1
                moved(value)
            }

            func show(_ value: Double, since revision: Int) {
                guard revision == self.revision else { return }
                self.value = value
            }
        }

        var body: some View {
            HStack(spacing: 4) {
                Image(systemName: "speaker.fill")
                    .resizable().scaledToFit()
                    .font(.system(size: 12, weight: .medium))
                    .soundInk(.speaker)
                    .frame(width: 16, height: 14)
                    .offset(x: -1.5)
                NativeSoundSlider(level: level, enabled: volume?.canChange != false)
                    .frame(height: 16)
                Image(systemName: "speaker.wave.3.fill")
                    .resizable().scaledToFit()
                    .font(.system(size: 12, weight: .medium))
                    .soundInk(.speaker)
                    // The wave symbol has half a point more internal vertical padding.
                    .frame(width: 26, height: 14.5)
                    .offset(x: 2)
            }
            .task {
                guard let volume else { return }
                let revision = level.revision
                await volume.refresh()
                level.show(volume.level, since: revision)
            }
        }
    }
}

/// One set of output items for the player and calls, presented in a glass dropdown.
/// NSMenu holds the item actions and selected states; it is never opened for tracking.
@MainActor
final class SoundOutputMenu: NSMenu, NSMenuDelegate {
    static let didOpen = Notification.Name("GlanceSoundMenuDidOpen")
    static let didClose = Notification.Name("GlanceSoundMenuDidClose")
    /// The menus open now: pressed quickly again and again, one can still be fading out as the next
    /// opens.
    private(set) static var open = 0
    let level: VolumeMenuSlider.VolumeSlider.Level
    private let volume: AppVolume?
    private let choose: (AudioOutput.Device) -> Void
    private let settings: () -> Void
    private var devices: [AudioOutput.Device] = []
    private var batteries: [String: DeviceWatch.BluetoothInfo]
    private var deviceItems: [NSMenuItem] = []
    private var deviceStart = 0
    private var outputWatch: AnyCancellable?
    private var popover: SoundPanel?
    private var focusedItem: NSMenuItem?
    private let withVolume: Bool
    private var tracking = false

    init(
        devices: [AudioOutput.Device], current: AudioDeviceID, volume: AppVolume?,
        batteries: [String: DeviceWatch.BluetoothInfo]? = nil,
        withVolume: Bool = true, outputsOnly: Bool = false,
        choose: @escaping (AudioOutput.Device) -> Void, settings: @escaping () -> Void
    ) {
        self.volume = volume
        self.withVolume = withVolume && !outputsOnly
        self.choose = choose
        self.settings = settings
        self.batteries = batteries ?? AudioOutput.bluetooth
        level = .init(volume?.level ?? 0.5) { [weak volume] in volume?.set($0) }
        super.init(title: String(localized: "Sound"))
        autoenablesItems = false
        showsStateColumn = false
        minimumWidth = SoundLook.width
        delegate = self
        if !outputsOnly {
            append(
                String(localized: "Sound"),
                view: SoundMenuPiece.view(height: SoundLook.titleHeight) {
                    Text("Sound").font(.system(size: 13, weight: .semibold)).soundInk(.primary)
                        .padding(.leading, SoundLook.inset).padding(.top, SoundLook.titleTop)
                })
            if withVolume { append(String(localized: "Volume"), view: VolumeMenuSlider(volume: volume, level: level), enabled: true) }
            append("", view: SoundMenuPiece.divider(height: SoundLook.upperDivider))
            append(
                String(localized: "Output"),
                view: SoundMenuPiece.view(height: SoundLook.headingHeight) {
                    Text("Output").font(.system(size: 12, weight: .semibold)).soundInk(.heading)
                        .padding(.leading, SoundLook.inset).padding(.top, SoundLook.headingTop)
                })
        }
        deviceStart = numberOfItems
        if !outputsOnly {
            append("", view: SoundMenuPiece.divider(height: SoundLook.lowerDivider))
            let footer = append(
                String(localized: "Sound Settings…"),
                view: SoundMenuContentRow {
                    Text("Sound Settings…")
                        .font(.system(size: 13))
                        .soundInk(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, SoundLook.inset - SoundLook.highlightInset)
                        .frame(height: SoundLook.actionHeight)
                }, enabled: true
            )
            footer.target = self
            footer.action = #selector(openSettings)
        }
        refresh(devices: devices, current: current, batteries: self.batteries)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func follow(_ output: AudioOutput) {
        outputWatch = output.$devices.combineLatest(output.$current).sink { [weak self] devices, current in
            self?.refresh(devices: devices, current: current, batteries: AudioOutput.bluetooth)
        }
    }

    /// Retain the slider and its edit revision while device rows or the selected output change.
    func refresh(devices: [AudioOutput.Device], current: AudioDeviceID, batteries: [String: DeviceWatch.BluetoothInfo]) {
        let ordered = devices.filter { $0.transport == kAudioDeviceTransportTypeBuiltIn } + devices.filter { $0.transport != kAudioDeviceTransportTypeBuiltIn }
        self.devices = ordered
        self.batteries = batteries
        let existing = Dictionary(uniqueKeysWithValues: deviceItems.map { ($0.tag, $0) })
        let wanted = Set(ordered.map { Int($0.id) })
        for item in deviceItems where !wanted.contains(item.tag) {
            if focusedItem === item { highlight(nil) }
            removeItem(item)
        }
        deviceItems = ordered.enumerated().map { offset, device in
            let tag = Int(device.id)
            let item: NSMenuItem
            if let old = existing[tag] {
                item = old
            } else {
                item = NSMenuItem(title: device.name, action: #selector(selectOutput(_:)), keyEquivalent: "")
                item.target = self
                item.tag = tag
                item.view = SoundMenuContentRow { outputLabel(device, playing: device.id == current) }
                (item.view as? SoundMenuContentRow)?.item = item
            }
            let destination = deviceStart + offset
            if index(of: item) != destination {
                if item.menu === self { removeItem(item) }
                insertItem(item, at: destination)
            }
            return item
        }
        for (item, device) in zip(deviceItems, ordered) {
            item.title = device.name
            item.state = device.id == current ? .on : .off
            (item.view as? SoundMenuContentRow)?.replace { outputLabel(device, playing: device.id == current) }
        }
        update()
        popover?.reload()
    }

    private func outputLabel(_ device: AudioOutput.Device, playing: Bool) -> some View {
        SoundOutputLabel(device: device, playing: playing, levels: batteries[device.name.lowercased()]?.levels)
    }

    @discardableResult
    private func append(_ title: String, view: NSView, enabled: Bool = false) -> NSMenuItem {
        view.setFrameSize(NSSize(width: SoundLook.width, height: view.frame.height))
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = enabled
        item.view = view
        (view as? SoundMenuContentRow)?.item = item
        addItem(item)
        return item
    }

    @objc private func selectOutput(_ item: NSMenuItem) {
        guard let device = devices.first(where: { Int($0.id) == item.tag }) else { return }
        choose(device)
    }

    @objc private func openSettings() { settings() }

    @discardableResult
    func adjustVolume(by change: Double) -> Bool {
        guard withVolume, volume?.canChange != false else { return false }
        level.move(to: min(max(level.value + change, 0), 1))
        return true
    }

    func menuWillOpen(_ menu: NSMenu) {
        tracking = true
        guard volume != nil else { return }
        Task { [weak self] in
            await AudioOutput.readBluetooth()
            guard let self, self.tracking else { return }
            let current = deviceItems.first(where: { $0.state == .on }).map { AudioDeviceID($0.tag) } ?? 0
            refresh(devices: devices, current: current, batteries: AudioOutput.bluetooth)
        }
    }

    func highlight(_ item: NSMenuItem?) {
        focusedItem = item
        for candidate in items {
            (candidate.view as? SoundMenuContentRow)?.rowHighlighted = item != nil && candidate === item
        }
    }

    func activate(_ item: NSMenuItem) {
        guard item.isEnabled, item.action != nil else { return }
        let index = index(of: item)
        dismiss()
        performActionForItem(at: index)
    }

    func present(from anchor: NSView, pointer: CGPoint?, dismissed: @escaping () -> Void) {
        dismiss()
        guard let screen = SoundMenuPlacement.screen(for: pointer, fallback: anchor.window?.screen) else {
            dismissed()
            return
        }
        let popover = SoundPanel(menu: self, maximumHeight: max(40, screen.visibleFrame.height - 40))
        self.popover = popover
        // Retain the menu until dismissal, even if its SwiftUI anchor goes away.
        // SoundPanel clears this callback before calling it, breaking the temporary ownership.
        popover.onDismiss = { [self, weak popover] in panelClosed(popover, dismissed: dismissed) }
        panelOpened()
        popover.show(from: anchor, pointer: pointer)
    }

    func panelOpened() {
        menuWillOpen(self)
        Self.open += 1
        NotificationCenter.default.post(name: Self.didOpen, object: self)
    }

    /// A panel has gone: the one showing, or one still fading out as the next opened. Each is
    /// counted closed, or the notch goes on thinking Sound is open with none showing, and ignores
    /// every click until Glance quits (the user, 2026-11-29: a click no longer opened the player).
    func panelClosed(_ panel: SoundPanel?, dismissed: () -> Void) {
        Self.open = max(Self.open - 1, 0)
        NotificationCenter.default.post(name: Self.didClose, object: self)
        guard popover === panel else { return }
        popover = nil
        menuDidClose(self)
        dismissed()
    }

    func dismiss() { popover?.dismiss() }

    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch Int(event.keyCode) {
        case kVK_Escape: dismiss()
        case kVK_LeftArrow: return adjustVolume(by: -0.05)
        case kVK_RightArrow: return adjustVolume(by: 0.05)
        case kVK_UpArrow, kVK_DownArrow, kVK_Tab:
            let rows = items.filter { $0.isEnabled && $0.action != nil }
            guard !rows.isEmpty else { return false }
            let backward = Int(event.keyCode) == kVK_UpArrow || (Int(event.keyCode) == kVK_Tab && event.modifierFlags.contains(.shift))
            let old = focusedItem.flatMap { rows.firstIndex(of: $0) }
            let next = old.map { ($0 + (backward ? -1 : 1) + rows.count) % rows.count } ?? (backward ? rows.count - 1 : 0)
            highlight(rows[next])
            if let view = rows[next].view {
                view.scrollToVisible(view.bounds)
                NSAccessibility.post(element: view, notification: .focusedUIElementChanged)
            }
        case kVK_Return, kVK_Space:
            guard let focusedItem else { return false }
            activate(focusedItem)
        default: return false
        }
        return true
    }

    func menuDidClose(_ menu: NSMenu) {
        tracking = false
        outputWatch = nil
        highlight(nil)
    }
}

/// The system's own slider, drawn as in a window in front: the Sound menu never makes Glance the app
/// in use, and AppKit's slider draws its track gray in any window of an app that isn't, while this
/// keeps the accent color, as the menu bar's Sound menu does.
struct NativeSoundSlider: View {
    @ObservedObject var level: VolumeMenuSlider.VolumeSlider.Level
    let enabled: Bool

    var body: some View {
        Slider(value: Binding(get: { level.value }, set: { level.move(to: $0) }), in: 0...1) {
            Text("Volume")
        }
        .labelsHidden()
        .controlSize(.regular)
        .disabled(!enabled)
        .environment(\.controlActiveState, .key)
    }
}

/// A native button containing the output's rich label, lit as the menu bar's Sound menu lights a
/// row: in the system's fill, 5 points in from the menu's sides, its corners as much rounder than
/// the menu's as they're inset, so the two share their centers. AppKit owns the pressed tracking and
/// its cancellation when a drag ends outside the button.
final class SoundMenuContentRow: NSButton {
    weak var item: NSMenuItem? { didSet { isEnabled = item?.isEnabled ?? true } }
    private var hover: NSTrackingArea?
    private let host: NSHostingView<AnyView>
    private let light = SoundRowLight()
    private var content: AnyView
    private var pressed = false
    /// Lit under the pointer, or by the arrow keys.
    var rowHighlighted = false { didSet { showLight() } }

    init<Content: View>(@ViewBuilder content: () -> Content) {
        self.content = AnyView(content())
        host = NSHostingView(rootView: Self.root(self.content, width: SoundLook.width))
        super.init(frame: NSRect(x: 0, y: 0, width: SoundLook.width, height: ceil(host.fittingSize.height)))
        title = ""
        setButtonType(.momentaryChange)
        isBordered = false
        focusRingType = .none
        light.isHidden = true
        addSubview(light)
        target = self
        action = #selector(chooseOutput)
        autoresizingMask = [.width]
        addSubview(host)
        layoutHost()
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(convert(point, from: superview)) ? self : nil }

    func replace<Content: View>(@ViewBuilder content: () -> Content) {
        self.content = AnyView(content())
        host.rootView = Self.root(self.content, width: bounds.width)
        setFrameSize(NSSize(width: bounds.width, height: ceil(host.fittingSize.height)))
        isEnabled = item?.isEnabled ?? true
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged {
            host.rootView = Self.root(content, width: newSize.width)
            super.setFrameSize(NSSize(width: newSize.width, height: ceil(host.fittingSize.height)))
        }
        layoutHost()
    }

    private func layoutHost() {
        host.frame = bounds.insetBy(dx: SoundLook.highlightInset, dy: 0)
        light.frame = host.frame
    }

    private func showLight() { light.isHidden = !(rowHighlighted || pressed) || !isEnabled }

    /// Held down, it stays lit, as a menu's row does.
    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        pressed = flag
        showLight()
    }

    private static func root(_ view: AnyView, width: CGFloat) -> AnyView {
        AnyView(view.frame(width: width - SoundLook.highlightInset * 2).accessibilityHidden(true))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hover { removeTrackingArea(hover) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        hover = area
        addTrackingArea(area)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        (item?.menu as? SoundOutputMenu)?.highlight(item)
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if rowHighlighted { (item?.menu as? SoundOutputMenu)?.highlight(nil) }
    }

    override func accessibilityLabel() -> String? { item?.title }
    override func accessibilityValue() -> Any? { item?.state == .on ? String(localized: "Selected") : nil }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        return sendAction(action, to: target)
    }

    @objc private func chooseOutput() {
        guard let item, let menu = item.menu as? SoundOutputMenu, item.isEnabled else { return }
        menu.activate(item)
    }
}

/// A row's light, as Glance's menu in the menu bar lights its rows, redrawn for each appearance.
final class SoundRowLight: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = SoundLook.highlightRadius
        layer?.cornerCurve = .continuous
    }
    required init?(coder: NSCoder) { nil }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = MenuLook.highlight(dark: dark).cgColor
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

enum SoundLook {
    static let edge: CGFloat = highlightInset
    static let width: CGFloat = 308
    /// The box's corners, continuous, nested round its lit rows' as Glance's menu's are: the rows'
    /// 9 and the 7 they're inset by (the user, 2026-11-29: the box's corners must match the rows').
    static let radius: CGFloat = MenuLook.rowRadius + highlightInset
    /// Its fade as it closes, a menu's: measured on 27.3, gone in about 0.24 seconds, half of it in
    /// the first 0.07, then slower and slower. It shows all at once, as a menu does.
    static let fade: TimeInterval = 0.24
    static let fadeCurve = CAMediaTimingFunction(controlPoints: 0.15, 0.35, 0.5, 1)
    /// How far a held press moves before it chooses what it's let go on, rather than staying open.
    static let dragSlop: CGFloat = 3
    /// Spaced as Glance's own menu in the menu bar (see `StatusMenu`), which the user asked for on
    /// 2026-11-29: lit rows 7 points in from every edge, words 9 points further in.
    static let inset: CGFloat = highlightInset + 9
    static let highlightInset: CGFloat = StatusMenu.inset
    /// A lit row's corners, the same as in Glance's menu in the menu bar, whatever the box's.
    static let highlightRadius: CGFloat = MenuLook.rowRadius
    /// Sound, its words' frame so far below its row's top, the row at the panel's edge.
    static let titleHeight: CGFloat = 25
    static let titleTop: CGFloat = 6.5
    static let sliderHeight: CGFloat = 30
    /// The line under the slider, three points into its seven; the one above Sound Settings, in
    /// the middle of its eleven.
    static let upperDivider: CGFloat = 7
    static let lowerDivider: CGFloat = 11
    static let headingHeight: CGFloat = 24
    static let headingTop: CGFloat = 5.5
    static let rowHeight: CGFloat = 32
    static let circle: CGFloat = 26
    static let gap: CGFloat = 8
    static let glyph: CGFloat = 13.5
    static let batteryLift: CGFloat = -2
    static let actionHeight: CGFloat = 22
}

/// Semantic system colors follow appearance, contrast and the user's accent choice.
enum SoundInk {
    case primary, secondary, heading, symbol, speaker, fill
    var color: Color {
        switch self {
        case .primary: .primary
        case .secondary, .heading, .symbol: .secondary
        // The slider's speakers, lighter than the headings, as the menu bar's Sound menu draws them.
        case .speaker: Color(nsColor: .secondaryLabelColor)
        // The system's fill, as a lit row's: the menu bar's Sound menu fills its circles alike.
        case .fill: Color(nsColor: .systemFill)
        }
    }
}

private struct SoundInkStyle: ViewModifier {
    let ink: SoundInk
    func body(content: Content) -> some View { content.foregroundStyle(ink.color) }
}

extension View {
    func soundInk(_ ink: SoundInk) -> some View { modifier(SoundInkStyle(ink: ink)) }
}

/// A part of the Sound menu that only shows: a heading, or the line between two parts.
private enum SoundMenuPiece {
    @MainActor static func view<Content: View>(height: CGFloat, @ViewBuilder content: () -> Content) -> NSView {
        let host = NSHostingView(
            rootView: content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).accessibilityHidden(true))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: SoundLook.width, height: height)
        host.autoresizingMask = [.width]
        return host
    }

    /// The line a point tall, in the middle of `height`, as far in as the headings.
    @MainActor static func divider(height: CGFloat, inset: CGFloat = SoundLook.inset) -> NSView {
        view(height: height) {
            MenuLine()
                .padding(.horizontal, inset).padding(.top, (height - 1) / 2)
        }
    }
}

private struct SoundOutputLabel: View {
    let device: AudioOutput.Device
    let playing: Bool
    let levels: DeviceWatch.Levels?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: SoundLook.gap) {
            ZStack {
                if playing {
                    Circle().fill(Color(nsColor: .controlAccentColor))
                } else {
                    Circle().soundInk(.fill)
                }
                picture
            }
            .frame(width: SoundLook.circle, height: SoundLook.circle)
            // The batteries a little way up under the name, as the Mac sets the two lines.
            VStack(alignment: .leading, spacing: levels == nil ? 0 : SoundLook.batteryLift) {
                Text(device.name).font(.system(size: 13)).soundInk(.primary).fixedSize(horizontal: false, vertical: true)
                if let levels {
                    SoundBatteryLabel(levels: levels, symbols: device.model, dark: colorScheme == .dark)
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, SoundLook.inset - SoundLook.highlightInset)
        // As tall as the Mac's rows; taller only for a name that wraps.
        .frame(minHeight: SoundLook.rowHeight)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var picture: some View {
        let image = Image(systemName: device.pictured)
            .font(.system(size: SoundLook.glyph, weight: .regular))
            .symbolRenderingMode(.hierarchical)
        if playing { image.foregroundStyle(.white) } else { image.soundInk(.symbol) }
    }
}

private struct SoundBatteryLabel: NSViewRepresentable {
    let levels: DeviceWatch.Levels
    let symbols: DeviceSymbols?
    let dark: Bool

    func makeNSView(context: Context) -> NSTextField { NSTextField(labelWithString: "") }
    func updateNSView(_ view: NSTextField, context: Context) {
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            view.attributedStringValue = SoundBatteryText.text(levels, symbols: symbols)
        }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? { nsView.intrinsicContentSize }
}

private enum SoundMenu {
    static let batteryGray = NSColor.secondaryLabelColor
}

private enum SoundBatteryText {
    /// Each earbud's level and the case's, in the shapes macOS gives this model, the earbuds as one
    /// pair when they're level, or the one battery's, each after its symbol.
    fileprivate static func text(_ levels: DeviceWatch.Levels, symbols: DeviceSymbols?) -> NSAttributedString {
        let parts: [(String, Int?)] =
            if let left = levels.left, left == levels.right {
                [(symbols?.symbol ?? "airpods", left), (symbols?.chargingCase ?? "airpods.chargingcase.fill", levels.chargingCase)]
            } else if levels.left != nil || levels.right != nil {
                [
                    (symbols?.left ?? "airpod.left", levels.left), (symbols?.right ?? "airpod.right", levels.right),
                    (symbols?.chargingCase ?? "airpods.chargingcase.fill", levels.chargingCase),
                ]
            } else {
                [(Self.batterySymbol(levels.main ?? 0), levels.main)]
            }
        let text = NSMutableAttributedString()
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        for (symbol, level) in parts {
            guard let level else { continue }
            if text.length > 0 { text.append(NSAttributedString(string: "  ", attributes: [.font: font, .kern: 0.5])) }
            // Each earbud and the case with its tip or lid a lighter shade, as the Mac draws them.
            let size: CGFloat = symbol.contains("chargingcase") ? 10.5 : 11
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(
                    NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(.init(hierarchicalColor: SoundMenu.batteryGray)))
            {
                let attachment = NSTextAttachment()
                attachment.image = image
                text.append(NSAttributedString(attachment: attachment))
                // As far from its level as the Mac's.
                text.append(NSAttributedString(string: " ", attributes: [.font: font, .kern: 0.5]))
            }
            text.append(NSAttributedString(string: level.formatted(.percent), attributes: [.font: font]))
        }
        text.addAttribute(.foregroundColor, value: SoundMenu.batteryGray, range: NSRange(location: 0, length: text.length))
        return text
    }

    private static func batterySymbol(_ level: Int) -> String {
        switch level {
        case 88...: "battery.100percent"
        case 63...: "battery.75percent"
        case 38...: "battery.50percent"
        case 13...: "battery.25percent"
        default: "battery.0percent"
        }
    }
}

/// Reading Core Audio's properties, for the sound output, the waveform's tap and the app volume.
enum AudioProperty {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    /// The start of the identifier of each device Glance makes for itself: the private devices its
    /// audio taps run through, for the waveform and the volume slider. macOS shows them to no other
    /// app, but does to Glance, which leaves them out of the outputs it lists.
    static let ownDevicePrefix = "dev.vibe.Glance."

    static func uid(of device: AudioObjectID) -> String? {
        var uid: Unmanaged<CFString>?
        guard read(device, kAudioDevicePropertyDeviceUID, &uid) else { return nil }
        return uid?.takeRetainedValue() as String?
    }

    /// The model a device says it is, for those that say.
    static func modelUID(of device: AudioObjectID) -> String? {
        var uid: Unmanaged<CFString>?
        guard read(device, kAudioDevicePropertyModelUID, &uid) else { return nil }
        return uid?.takeRetainedValue() as String?
    }

    static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func read<T: BitwiseCopyable>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        _ value: inout T
    ) -> Bool {
        var address = address(selector, scope: scope)
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }

    static func readArray(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> [AudioObjectID] {
        var address = address(selector, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return objects
    }

    /// How long after a device is handed sound it's heard, in seconds: what it says it takes, its
    /// stream's, its margin and its buffer. A moment on the Mac's speakers; on AirPods, a sixth of
    /// a second or so.
    static func outputLatency(of device: AudioObjectID) -> TimeInterval {
        let output = kAudioObjectPropertyScopeOutput
        var latency: UInt32 = 0, safety: UInt32 = 0, buffer: UInt32 = 0, stream: UInt32 = 0, rate: Float64 = 0
        guard read(device, kAudioDevicePropertyNominalSampleRate, &rate), rate > 0 else { return 0 }
        _ = read(device, kAudioDevicePropertyLatency, scope: output, &latency)
        _ = read(device, kAudioDevicePropertySafetyOffset, scope: output, &safety)
        _ = read(device, kAudioDevicePropertyBufferFrameSize, scope: output, &buffer)
        var address = address(kAudioDevicePropertyStreams, scope: output)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var first = AudioObjectID(0)
        if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &first) == noErr, first != 0 {
            _ = read(first, kAudioStreamPropertyLatency, &stream)
        }
        return Double(latency + safety + buffer + stream) / rate
    }

    /// The property's size in bytes, 0 if it has none.
    static func size(of object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> UInt32 {
        var address = address(selector, scope: scope)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size)
        return size
    }

    /// Every audio process an app is responsible for: browsers play through helper processes, so
    /// the process Now Playing names is matched by who is responsible for it, too.
    static func processes(of pid: pid_t) -> [AudioObjectID] {
        let owner = responsible(for: pid)
        let matches = readArray(system, kAudioHardwarePropertyProcessObjectList).filter { object in
            var processPID: pid_t = -1
            guard read(object, kAudioProcessPropertyPID, &processPID), processPID > 0 else { return false }
            return processPID == pid || responsible(for: processPID) == owner
        }
        if !matches.isEmpty { return matches }
        var pid = pid
        var object = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        let status = AudioObjectGetPropertyData(system, &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != 0 ? [object] : []
    }

    /// Whether any of these audio processes is recording: from a microphone, most likely, as an app
    /// on a call does.
    static func recording(_ processes: [AudioObjectID]) -> Bool {
        processes.contains { process in
            var running: UInt32 = 0
            return read(process, kAudioProcessPropertyIsRunningInput, &running) && running != 0
        }
    }

    /// Turns off a device's first `count` streams in one direction for one IO of Glance's, so that
    /// IO neither reads nor plays through them, and the device runs them for no one new.
    static func leaveOff(
        _ scope: AudioObjectPropertyScope, first count: Int = .max, of device: AudioObjectID, for ioProc: AudioDeviceIOProcID
    ) {
        guard count > 0 else { return }
        var address = address(kAudioDevicePropertyIOProcStreamUsage, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return }
        // An AudioHardwareIOProcStreamUsage: the IO, how many streams, and an on or off for each.
        let usage = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 8)
        defer { usage.deallocate() }
        usage.storeBytes(of: unsafeBitCast(ioProc, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, usage) == noErr else { return }
        let streams = Int(usage.load(fromByteOffset: 8, as: UInt32.self))
        for stream in 0..<min(count, streams) {
            usage.storeBytes(of: UInt32(0), toByteOffset: 12 + stream * 4, as: UInt32.self)
        }
        AudioObjectSetPropertyData(device, &address, 0, nil, size, usage)
    }

    /// The app answerable for a process (Safari for its WebKit helpers), from libSystem.
    static func responsible(for pid: pid_t) -> pid_t {
        typealias Responsible = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return pid }
        let owner = unsafeBitCast(symbol, to: Responsible.self)(pid)
        return owner > 0 ? owner : pid
    }
}
