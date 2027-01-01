//
//  DeviceWatch.swift
//  Glance
//
//  Created by Gaty on 16/10/2026.
//

import AppKit
import CoreAudio
import UniformTypeIdentifiers

/// Devices connecting, turning in 3D beside their battery: Apple's and Beats' headphones and speakers
/// over Bluetooth with a 3D model of their maker's, as Core Audio sees them arrive, by their model and
/// battery as System Information reports them. Nothing else is announced, and macOS's own banner stays
/// for those (see `MenuBarBanners`). None of it needs a permission. What's connected as Glance starts,
/// or reconnects as the Mac wakes, isn't announced, unless macOS announces it with a banner of its own:
/// then the notch says it in the banner's place.
/// A device whose battery runs down past 20% or 10% is announced the same way, its ring red, as the
/// iPhone announces AirPods running low; macOS's own banner for it, and AirPods' notification, are
/// taken away (see `SystemNotices`). A charging case is announced apart from its earbuds, closed. If
/// it is already low when the earbuds connect, its warning takes the connection announcement's place.
@MainActor
final class DeviceWatch {
    /// Sound devices there are, by ID.
    private var outputs: Set<AudioDeviceID> = []
    /// What was announced lately, by name: one device often arrives more than one way.
    private var recent: [String: Date] = [:]
    /// Each connected device's battery as last read, by name.
    private var batteries: [String: Int] = [:]
    /// Each connected device's case's battery as last read, by name.
    private var caseBatteries: [String: Int] = [:]
    /// Running low, announced lately, by what the announcement names: a case's warning can come
    /// from its connection, from a reading and from macOS's banner, all for one drop.
    private var warned: [String: Date] = [:]
    private var batteryTimer: Timer?
    private var reading = false

    func start() {
        outputs = Set(AudioOutput.outputs().map(\.id))
        var address = AudioProperty.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioProperty.system, &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.devicesChanged() }
        }
        watchBatteries()
    }

    // MARK: Sound

    private func devicesChanged() {
        let now = AudioOutput.outputs()
        let arrived = now.filter { !outputs.contains($0.id) && Self.isBluetooth($0.transport) }
        outputs = Set(now.map(\.id))
        if !arrived.isEmpty { MenuBarBanners.shared.follow() }
        for device in arrived {
            Task { [weak self] in
                // Its battery, which AirPods tell a moment after they connect.
                var info = await Self.bluetooth(named: device.name)
                if info?.battery == nil || (info?.model?.chargingCase != nil && info?.levels.chargingCase == nil) {
                    try? await Task.sleep(for: .seconds(1.5))
                    info = await Self.bluetooth(named: device.name) ?? info
                }
                guard let battery = info.flatMap(Battery.init) else { return }
                await self?.announce(device.name, battery: battery)
            }
        }
    }

    static func isBluetooth(_ transport: UInt32) -> Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    // MARK: Bluetooth's own report

    /// What System Information reports of a connected Bluetooth device, by its name: its battery,
    /// the lower of two earbuds', and its model, by product ID. It asks the Bluetooth service, which
    /// needs no permission of Glance's; it takes a moment, so it's never on the main thread.
    nonisolated static func bluetooth(named name: String) async -> BluetoothInfo? {
        await bluetoothReport()[name.lowercased()]
    }

    /// Every connected device in System Information's report, by its name in lowercase.
    nonisolated static func bluetoothReport() async -> [String: BluetoothInfo] {
        await Task.detached(priority: .utility) { readBluetoothReport() }.value
    }

    /// The report, waiting for it, which takes about a tenth of a second.
    nonisolated static func readBluetoothReport() -> [String: BluetoothInfo] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return connected(in: data)
    }

    struct BluetoothInfo: Equatable, Sendable {
        var battery: Int?
        var product: Int?
        /// Who made it, as its Bluetooth company ID: only Apple's and Beats' models are macOS's to
        /// picture.
        var vendor: Int?
        /// What it is, as it tells the Mac: all there is to go by for another maker's.
        var kind: String?
        /// Each part's level, as the Sound menu shows AirPods': each earbud's and the case's, or
        /// the one battery of headphones that have one.
        var levels = Levels()

        /// Apple's or Beats', which the iPhone announces too. With no maker told, a model macOS
        /// knows is one of theirs.
        var announced: Bool {
            vendor == 0x4C || (vendor == nil && product.flatMap(SystemDevices.symbols(product:)) != nil)
        }

        /// What the notch shows it turning as. None for another maker's, or a model with no 3D model
        /// of its maker's, and so those aren't shown.
        var model: Headphones? {
            announced ? product.flatMap(Headphones.init(product:)) : nil
        }

        /// How macOS pictures this model, or for another maker's, what it is.
        var modelSymbols: DeviceSymbols? {
            let model = vendor == nil || vendor == 0x4C ? product.flatMap(SystemDevices.symbols(product:)) : nil
            return model ?? kind.flatMap { Self.kinds[$0] }.map { DeviceSymbols(symbol: $0) }
        }

        /// What System Information calls each kind of device.
        private static let kinds = [
            "Headphones": "headphones", "Headset": "headphones", "Speaker": "hifispeaker", "Portable Audio": "hifispeaker",
            "Hi-Fi Audio": "hifispeaker",
        ]
    }

    struct Levels: Equatable, Sendable {
        var left: Int?
        var right: Int?
        var chargingCase: Int?
        var main: Int?
    }

    /// Each connected device in System Information's report, by its name in lowercase.
    nonisolated static func connected(in report: Data) -> [String: BluetoothInfo] {
        guard let json = try? JSONSerialization.jsonObject(with: report) as? [String: Any],
            let controllers = json["SPBluetoothDataType"] as? [[String: Any]]
        else { return [:] }
        var found: [String: BluetoothInfo] = [:]
        for devices in controllers.compactMap({ $0["device_connected"] as? [[String: [String: Any]]] }) {
            for device in devices {
                for (name, info) in device {
                    func percent(_ key: String) -> Int? {
                        (info[key] as? String).flatMap { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) }
                    }
                    let left = percent("device_batteryLevelLeft"), right = percent("device_batteryLevelRight")
                    let main = percent("device_batteryLevelMain"), chargingCase = percent("device_batteryLevelCase")
                    let buds = [left, right].compactMap { $0 }
                    let battery = buds.min() ?? main ?? chargingCase
                    func identifier(_ key: String) -> Int? {
                        (info[key] as? String).flatMap { Int($0.replacingOccurrences(of: "0x", with: ""), radix: 16) }
                    }
                    let product = identifier("device_productID")
                    // AirPods are listed twice, the second time for their case alone: what the first
                    // told stays, the earbuds' battery and the model.
                    let earlier = found[name.lowercased()]
                    let levels = Levels(
                        left: left ?? earlier?.levels.left, right: right ?? earlier?.levels.right,
                        chargingCase: chargingCase ?? earlier?.levels.chargingCase, main: main ?? earlier?.levels.main)
                    found[name.lowercased()] = BluetoothInfo(
                        battery: buds.isEmpty ? earlier?.battery ?? battery : battery, product: product ?? earlier?.product,
                        vendor: identifier("device_vendorID") ?? earlier?.vendor,
                        kind: info["device_minorType"] as? String ?? earlier?.kind, levels: levels)
                }
            }
        }
        return found
    }

    // MARK: Running low

    /// Connected devices' batteries, read every two minutes, and the moment macOS's own banner for a
    /// device shows; the first reading only counts them.
    private func watchBatteries() {
        let timer = Timer(timeInterval: 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.readBatteries()
                // The menu bar's app, should it have started again unseen.
                MenuBarBanners.shared.follow()
            }
        }
        timer.tolerance = 20
        RunLoop.main.add(timer, forMode: .common)
        batteryTimer = timer
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) {
            [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == SystemNotices.bluetoothBanners else { return }
            MainActor.assumeIsolated { self?.readBatteries() }
        }
        // On macOS 27.3 the menu bar holds the AirPods banner in place: it's covered instead.
        BannerCover.shared.start()
        MenuBarBanners.shared.watch { [weak self] taken in
            self?.readBatteries()
            if let taken { self?.bannerTaken(taken) }
        }
        readBatteries()
    }

    /// A device's battery as read, with what it's shown as, and its case's, apart from its own.
    struct Battery: Equatable {
        var model: Headphones
        var product: Int?
        var percent: Int?
        var casePercent: Int?

        /// From System Information's report. The earbuds' own level, or the one battery's: the
        /// case's isn't theirs, even when it's all that's told.
        init?(_ info: BluetoothInfo) {
            guard let model = info.model else { return nil }
            self.model = model
            product = info.product
            percent = [info.levels.left, info.levels.right].compactMap { $0 }.min() ?? info.levels.main
            casePercent = info.levels.chargingCase
        }
    }

    private func readBatteries() {
        guard !reading else { return }
        reading = true
        // System Information takes a moment, so it's asked only while headphones are connected.
        let headphones = AudioOutput.outputs().filter { Self.isBluetooth($0.transport) }
        Task { [weak self] in
            var found: [String: Battery] = [:]
            if !headphones.isEmpty {
                let report = await Self.bluetoothReport()
                for device in headphones {
                    found[device.name] = report[device.name.lowercased()].flatMap(Battery.init)
                }
            }
            self?.batteriesRead(found)
        }
    }

    private func batteriesRead(_ found: [String: Battery]) {
        reading = false
        // Read ahead, so a banner for any of them, a case's above all, finds its clip ready.
        for battery in found.values {
            Task {
                _ = await DeviceTurn.prepare(battery.model)
                if let chargingCase = battery.model.chargingCase { _ = await DeviceTurn.prepare(chargingCase) }
            }
        }
        defer {
            // What a reading doesn't tell stays as last told, for as long as the device is connected:
            // a case tells its level only now and then.
            batteries = found.compactMapValues(\.percent).merging(batteries.filter { found[$0.key] != nil }) { new, _ in new }
            caseBatteries = found.compactMapValues(\.casePercent).merging(caseBatteries.filter { found[$0.key] != nil }) { new, _ in new }
        }
        for (name, battery) in found {
            let short = Self.shortName(name)
            if let before = batteries[name], let percent = battery.percent, Self.runsLow(from: before, to: percent) {
                announceLow(Self.lowBattery(name: short, model: battery.model, product: battery.product, battery: percent), model: battery.model)
            }
            if let chargingCase = battery.model.chargingCase, let before = caseBatteries[name], let percent = battery.casePercent,
                Self.runsLow(from: before, to: percent)
            {
                announceLow(Self.caseLowBattery(name: short, model: chargingCase, product: battery.product, battery: percent), model: chargingCase)
            }
        }
    }

    /// Down past 20% or 10%, as the Mac's own battery is announced.
    static func runsLow(from old: Int, to new: Int) -> Bool {
        BatteryWatch.warnings.contains { new <= $0 && old > $0 }
    }

    /// A device or its case running low, its clip read once before it's shown. `news` when macOS
    /// said so too, which it may just after waking.
    private func announceLow(_ alert: NotchAlert, model: Headphones, news: Bool = false) {
        guard firstWarning(alert) else { return }
        Task {
            guard await DeviceTurn.prepare(model) != nil, news || !Activities.shared.settling,
                LiveActivityPlace.silences(Preferences.activityDevices)
            else { return }
            post(alert)
            SystemNotices.hideBluetoothBanner()
            SystemNotices.closeAirPodsReminder()
        }
    }

    /// Whether this warning is the first for what it names in a minute; noted if so.
    private func firstWarning(_ alert: NotchAlert) -> Bool {
        let now = Date.now, named = alert.name ?? alert.spoken
        warned = warned.filter { now.timeIntervalSince($0.value) < 60 }
        guard warned[named] == nil else { return false }
        warned[named] = now
        return true
    }

    /// Running low: as it connects, its ring red, for as long as the Mac's own low battery shows.
    static func lowBattery(name: String, model: Headphones, product: Int? = nil, battery: Int) -> NotchAlert {
        NotchAlert(
            kind: .deviceBattery, content: .device(model: model, battery: battery),
            spoken: String(localized: "\(name) battery low, \(battery) percent"), seconds: BatteryWatch.lowShows, name: name, product: product)
    }

    /// A case running low: on its own, closed, without its earbuds, its ring red.
    static func caseLowBattery(name: String, model: Headphones, product: Int? = nil, battery: Int) -> NotchAlert {
        NotchAlert(
            kind: .caseBattery, content: .device(model: model, battery: battery),
            spoken: String(localized: "\(name) Case battery low, \(battery) percent"), seconds: BatteryWatch.lowShows,
            name: String(localized: "\(name) Case"), product: product)
    }

    // MARK: Announcing

    /// `news` when macOS announced it too, which it may as the Mac wakes, when what reconnects isn't
    /// otherwise announced.
    private func announce(_ name: String, battery: Battery, news: Bool = false) async {
        guard news || !Activities.shared.settling, LiveActivityPlace.silences(Preferences.activityDevices),
            let alert = Self.connection(name: Self.shortName(name), battery: battery),
            case .device(let model, _) = alert.content,
            await DeviceTurn.prepare(model) != nil
        else { return }
        let now = Date.now
        recent = recent.filter { now.timeIntervalSince($0.value) < 5 }
        guard recent[name] == nil else { return }
        recent[name] = now
        if alert.kind == .caseBattery {
            caseBatteries[name] = battery.casePercent
            guard firstWarning(alert) else { return }
        }
        post(alert)
        SystemNotices.hideBluetoothBanner()
    }

    /// Hidden, the notch says nothing in place of macOS's banner either.
    private func post(_ alert: NotchAlert) {
        if !LiveActivityPlace.hides(Preferences.activityDevices) { Activities.shared.post(alert) }
    }

    /// An already-low case is more useful than the earbuds' connection level, even when the
    /// earbuds' level has not arrived yet. A case above the warning level stays out of the way.
    static func connection(name: String, battery: Battery) -> NotchAlert? {
        if let chargingCase = battery.model.chargingCase, let percent = battery.casePercent,
            percent <= (BatteryWatch.warnings.max() ?? 20)
        {
            return caseLowBattery(name: name, model: chargingCase, product: battery.product, battery: percent)
        }
        guard let percent = battery.percent else { return nil }
        return alert(name: name, model: battery.model, product: battery.product, battery: percent)
    }

    /// macOS announced a device with a banner, which was taken away for the notch to say the same.
    /// A case running low is said here, whenever it comes: it's often the first the Mac hears of
    /// the case's level, so no reading has seen it fall (on macOS 27.3, 12 seconds after its
    /// earbuds connected). Just after waking, what reconnects isn't announced otherwise, so the
    /// notch says that here too; at other times it already does, as the device connects.
    private func bannerTaken(_ words: [String]) {
        let settling = Activities.shared.settling
        Task { [weak self] in
            let report = await Self.bluetoothReport()
            let said = Set(words.map { Self.shortName($0).lowercased() })
            // Named as the Mac names it, rather than in the report's lowercase.
            let devices = AudioOutput.outputs().filter { Self.isBluetooth($0.transport) }
            guard
                let device = devices.first(where: { said.contains(Self.shortName($0.name).lowercased()) && report[$0.name.lowercased()]?.model != nil }),
                let info = report[device.name.lowercased()], let battery = Battery(info)
            else { return }
            if let level = Self.level(in: words), let alert = Self.caseLow(name: Self.shortName(device.name), battery: battery, level: level),
                let chargingCase = battery.model.chargingCase
            {
                self?.caseBatteries[device.name] = level
                self?.announceLow(alert, model: chargingCase, news: true)
                return
            }
            guard settling else { return }
            await self?.announce(device.name, battery: battery, news: true)
        }
    }

    /// The level a banner shows, as "16%", in any digits.
    nonisolated static func level(in words: [String]) -> Int? {
        for word in words where !word.isEmpty && word.allSatisfy({ $0.isNumber || $0 == "%" }) {
            let digits = word.compactMap(\.wholeNumberValue)
            if !digits.isEmpty { return digits.reduce(0) { $0 * 10 + $1 } }
        }
        return nil
    }

    /// A banner for a case running low: the level it shows is the case's, at a warning or under,
    /// and not the earbuds' too, which would leave it unclear whose it is.
    static func caseLow(name: String, battery: Battery, level: Int) -> NotchAlert? {
        guard let chargingCase = battery.model.chargingCase, battery.casePercent == level, battery.percent != level,
            level <= (BatteryWatch.warnings.max() ?? 20)
        else { return nil }
        return caseLowBattery(name: name, model: chargingCase, product: battery.product, battery: level)
    }

    /// Without its owner's name, as the iPhone names AirPods: Sam's AirPods Pro as AirPods Pro.
    nonisolated static func shortName(_ name: String) -> String {
        for mark in ["\u{2019}s ", "'s "] {
            if let range = name.range(of: mark), range.upperBound < name.endIndex { return String(name[range.upperBound...]) }
        }
        return name
    }

    /// A device: turning, and its battery, as AirPods are shown.
    static func alert(name: String, model: Headphones, product: Int? = nil, battery: Int? = nil) -> NotchAlert {
        return NotchAlert(
            kind: .device, content: .device(model: model, battery: battery),
            spoken: battery.map { String(localized: "\(name) connected, \($0) percent") } ?? String(localized: "\(name) connected"), name: name,
            product: product)
    }
}
