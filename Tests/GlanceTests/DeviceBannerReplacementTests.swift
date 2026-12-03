import Testing

@testable import Glance

@Suite("Device banner replacement")
struct DeviceBannerReplacementTests {
    private let supported = DeviceWatch.BluetoothInfo(product: 0x2024, vendor: 0x4C, levels: .init(main: 88))
    private let unsupported = DeviceWatch.BluetoothInfo(product: 0x200F, vendor: 0x4C)
    private let otherMaker = DeviceWatch.BluetoothInfo(product: 0x2024, vendor: 0x1234)

    @Test("A slow, empty or unrelated report never brings macOS's banner back")
    func missingMatch() {
        let words = ["AirPods Pro", "88", "Connected"]
        #expect(!MenuBarBanners.leftShowing(words, connected: [:]))
        #expect(!MenuBarBanners.leftShowing(words, connected: ["Living Room": supported]))
        #expect(!MenuBarBanners.leftShowing([], connected: ["AirPods Pro": supported]))
    }

    @Test("A device the notch shows keeps macOS's banner away, by its name or its owner's")
    func positiveMatch() {
        let connected = ["Sam’s AirPods Pro": supported, "Old AirPods": unsupported]
        #expect(!MenuBarBanners.leftShowing(["AirPods Pro", "88"], connected: connected))
        #expect(!MenuBarBanners.leftShowing(["Sam’s AirPods Pro", "88"], connected: connected))
    }

    @Test("Only a device named without a maker's model keeps macOS's banner")
    func withoutModel() {
        let connected = ["Old AirPods": unsupported, "Headphones": otherMaker]
        #expect(MenuBarBanners.leftShowing(["Old AirPods", "88"], connected: connected))
        #expect(MenuBarBanners.leftShowing(["Headphones", "88"], connected: connected))
    }

    @Test("A banner naming a device the notch shows stays away, beside one it doesn't")
    func multipleNamedDevices() {
        let connected = ["AirPods Pro": supported, "Old AirPods": unsupported]
        #expect(!MenuBarBanners.leftShowing(["AirPods Pro", "Old AirPods", "88"], connected: connected))
    }

    @Test("Missing battery data or a case running low still keep macOS's banner away")
    func batteryData() {
        for levels in [DeviceWatch.Levels(), .init(chargingCase: 80), .init(main: -1), .init(chargingCase: 10), .init(left: 80, right: 74, chargingCase: 90)] {
            var info = supported
            info.levels = levels
            #expect(!MenuBarBanners.leftShowing(["AirPods Pro", "10"], connected: ["AirPods Pro": info]))
        }
    }
}
