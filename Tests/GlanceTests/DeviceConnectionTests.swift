import Foundation
import Testing

@testable import Glance

@MainActor
@Suite("Device connection priority")
struct DeviceConnectionTests {
    private func battery(buds: Int?, chargingCase: Int?) -> DeviceWatch.Battery {
        DeviceWatch.Battery(.init(battery: buds, product: 0x2014, vendor: 0x4c, levels: .init(left: buds, right: buds, chargingCase: chargingCase)))!
    }

    @Test("A case at or below twenty percent replaces the earbuds' connection", arguments: [0, 10, 20])
    func lowCase(percent: Int) throws {
        for buds in [Int?(88), 5, nil] {
            let alert = try #require(DeviceWatch.connection(name: "AirPods Pro", battery: battery(buds: buds, chargingCase: percent)))
            #expect(alert.kind == .caseBattery)
            guard case .device(let model, let level) = alert.content else {
                Issue.record("Expected a case")
                return
            }
            #expect(model == .airpodsPro2Case)
            #expect(level == percent)
        }
    }

    @Test("A healthy or unknown case leaves the earbud level alone")
    func earbuds() throws {
        for chargingCase in [Int?(21), 100, nil] {
            let alert = try #require(DeviceWatch.connection(name: "AirPods Pro", battery: battery(buds: 45, chargingCase: chargingCase)))
            #expect(alert.kind == .device)
            guard case .device(let model, let level) = alert.content else {
                Issue.record("Expected earbuds")
                return
            }
            #expect(model == .airpodsPro2)
            #expect(level == 45)
        }
        #expect(DeviceWatch.connection(name: "AirPods Pro", battery: battery(buds: nil, chargingCase: 80)) == nil)
    }

    @Test("A banner's level is read in any order and digits")
    func bannerLevel() {
        #expect(DeviceWatch.level(in: ["Airpods Pro", "Case Low Battery", "16%"]) == 16)
        #expect(DeviceWatch.level(in: ["%16", "Airpods Pro"]) == 16)
        #expect(DeviceWatch.level(in: ["AirPods Pro", "Connected"]) == nil)
    }

    /// The user's AirPods Pro on 2026-11-29: connected at 97%, then macOS's "Case Low Battery" at
    /// 16% twelve seconds later, which the notch never said.
    @Test("macOS's banner for a case running low is said in the notch, closed, its ring red")
    func caseLowFromBanner() throws {
        let alert = try #require(DeviceWatch.caseLow(name: "Airpods Pro", battery: battery(buds: 97, chargingCase: 16), level: 16))
        #expect(alert.kind == .caseBattery)
        #expect(alert.content == .device(model: .airpodsPro2Case, battery: 16))
        // The earbuds' level, a healthy case, or a level both share isn't a case running low.
        #expect(DeviceWatch.caseLow(name: "Airpods Pro", battery: battery(buds: 97, chargingCase: 16), level: 97) == nil)
        #expect(DeviceWatch.caseLow(name: "Airpods Pro", battery: battery(buds: 97, chargingCase: 40), level: 40) == nil)
        #expect(DeviceWatch.caseLow(name: "Airpods Pro", battery: battery(buds: 16, chargingCase: 16), level: 16) == nil)
    }
}
