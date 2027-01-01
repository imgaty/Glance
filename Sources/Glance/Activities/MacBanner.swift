//
//  MacBanner.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import Combine
import SwiftUI
import SystemBannerUI

/// A banner of macOS's own, made up: it's drawn by the code that draws the ones Control Center puts under the menu
/// bar, SystemBannerUI, which does it for any app (the user, 2026-12-24: "you call the code that renders them"). How
/// it looks, comes in, answers the pointer and goes is macOS's; only what it says is Glance's, and what's changed on
/// it changes nothing on the Mac.
///
/// None of it is public: `Sources/SystemBannerUI` has its interface, read from macOS 27.3. It's linked weakly, and
/// used only where all of it is there (see `names`).
@available(macOS 27.3, *)
@MainActor
final class MacBanner {
    private let presenter = SystemBannerPresenter()
    private var kind = 0
    private var level: AnyCancellable?

    /// Nil for what macOS has in the menu bar itself.
    init?(_ activity: PreviewActivity) {
        guard MacBanners.has(activity) else { return nil }
        switch activity {
        case .focus: focus(isOn: true)
        case .device: device()
        case .charging, .lowBattery: battery(saving: false)
        default: level = LevelActivity.preview.$shown.sink { [weak self] in self?.level($0) }
        }
    }

    /// Comes in where this does.
    var view: some View {
        presenter.makeBannerView(for: kind).frame(width: MacBanners.size.width, height: MacBanners.size.height, alignment: .top)
    }

    /// Until it goes, or it's closed with its own button.
    var isShown: Bool { presenter.presentedSystemBannerContent != nil }

    func leave(gone: @escaping () -> Void) {
        level = nil
        if !presenter.dismiss(animated: true, completion: gone) { gone() }
    }

    private func show(_ content: some SystemBannerContent) {
        kind = content.kind
        _ = presenter.present(content, trigger: .userInitiated)
    }

    // MARK: What it says

    /// The sound's, with its output pictured where macOS pictures it, or the display's.
    private func level(_ shown: LevelShown) {
        guard shown.kind == .volume else {
            let content: DisplayBrightnessSystemBannerContent = .displayBrightness(
                displayName: nil, value: shown.value, range: 0...1, isEnabled: true, duration: nil, targetDisplayID: nil, onValueChanged: nil)
            return show(content)
        }
        let output = AudioOutput.shared, symbol = AudioOutput.bannerSymbol(device: output.devices.first { $0.id == output.current })
        let content: VolumeSystemBannerContent = .volume(
            value: shown.value, range: 0...1, deviceImage: symbol.map { Image(systemName: $0) }, displayName: nil, displaysDetailedInformation: true,
            duration: nil, isEnabled: true, onValueChanged: nil, onEditingChanged: nil)
        show(content)
    }

    private func device() {
        let content: SmartRoutingSystemBannerContent = .smartRouting(
            event: .connected, asset: SystemBannerAsset(symbol: Image(systemName: "airpods.pro"), symbolColor: nil, image: nil, icon: nil, video: nil),
            title: "AirPods Pro", message: MacBanners.connected,
            needsAlerting: false, batteryLevel: SystemBannerBatteryLevel(batteryLevel: 0.88, isLowBattery: false), completion: nil)
        show(content)
    }

    /// Do Not Disturb, as the Mac names it, turned off and on again with a click.
    private func focus(isOn: Bool) {
        let name = SystemNotices.words(
            "MODE_NAME_DEFAULT", table: "Localizable", of: URL(fileURLWithPath: "/System/Library/PrivateFrameworks/DoNotDisturb.framework"))
        let content: FocusModeSystemBannerContent = .focusMode(
            activity: SystemBannerFocusActivity(id: "com.apple.donotdisturb.mode.default", name: name, imageName: "moon.fill", color: .indigo), isOn: isOn
        ) { [weak self] in self?.focus(isOn: $0) }
        show(content)
    }

    private func battery(saving: Bool) {
        let content: LowBatterySystemBannerContent = .lowBattery(
            batteryLevel: SystemBannerBatteryLevel(batteryLevel: 0.2, isLowBattery: true), style: .warning(isLowPowerMode: saving), powerStateText: nil
        ) { [weak self] in self?.battery(saving: $0) }
        show(content)
    }
}

/// Where macOS has banners of its own, and where it puts them.
@MainActor
enum MacBanners {
    /// Its window, the capsule 10 points under its top in the middle, whatever it says.
    static let size = CGSize(width: 367, height: 154)

    /// None before macOS 27.3, which said these otherwise.
    static func has(_ activity: PreviewActivity) -> Bool {
        switch activity {
        case .lowBattery, .charging, .device, .focus, .level: isThere
        case .announcement, .call, .airDrop, .screenRecording, .screenSharing, .voiceMemo, .timer, .stopwatch, .alarm, .recognition, .shortcut, .control:
            false
        }
    }

    /// What it says of headphones, in the Mac's language.
    static let connected = SystemNotices.words("HID_DEVICE_CONNECTED", table: "SystemBannerUI", of: framework)
    static let lowBattery = SystemNotices.words("Low Battery", table: "SystemBannerUI", of: framework)
    private static let framework = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/SystemBannerUI.framework")

    /// The icon each hangs from, as Control Center's code has it, or Control Center's own while that isn't in the
    /// menu bar.
    static func item(_ activity: PreviewActivity, in icons: [MenuBarIcon]) -> MenuBarItem {
        let item: MenuBarItem =
            switch activity {
            case .level: LevelActivity.preview.shown.kind == .volume ? .sound : .display
            case .device: .sound
            case .charging, .lowBattery: .battery
            default: .focus
            }
        return icons.contains { $0.kind == .system(item) } ? item : .controlCenter
    }

    /// From the display's end to its middle, under its icon, but no further past the end than 20 points of its
    /// window. It starts right where the menu bar ends. (Read from MenuBarAgent, 27.4.)
    static func middle(_ activity: PreviewActivity) -> CGFloat {
        max(MenuBarStatus.middle(of: item(activity, in: MenuBarItems.shared.icons)), size.width / 2 - 20)
    }

    /// Its window on a display.
    static func frame(middle: CGFloat, on screen: CGRect, menuBar: CGFloat, isMirrored: Bool) -> CGRect {
        let x = isMirrored ? screen.minX + middle : screen.maxX - middle
        return CGRect(x: (x - size.width / 2).rounded(.down), y: screen.maxY - menuBar - size.height, width: size.width, height: size.height)
    }

    /// All that `MacBanner` uses, optimized or not, which is all that it's linked with (`SystemBannerUI.tbd`). Weakly
    /// linked, any that a macOS doesn't have would be a crash.
    static let names = [
        "$s14CompactLeading14SystemBannerUI0cD7ContentPTl",
        "$s14SystemBannerUI010LowBatteryaB5StyleO7warningyACSb_tcACmFWC",
        "$s14SystemBannerUI010LowBatteryaB5StyleO8chargingyACSb_tcACmFWC",
        "$s14SystemBannerUI010LowBatteryaB5StyleOMa",
        "$s14SystemBannerUI010LowBatteryaB7ContentVAA0abF0AAMc",
        "$s14SystemBannerUI010LowBatteryaB7ContentVMa",
        "$s14SystemBannerUI012SmartRoutingaB7ContentV5EventO10lowBatteryyA2EmFWC",
        "$s14SystemBannerUI012SmartRoutingaB7ContentV5EventO9connectedyA2EmFWC",
        "$s14SystemBannerUI012SmartRoutingaB7ContentV5EventOMa",
        "$s14SystemBannerUI012SmartRoutingaB7ContentVAA0abF0AAMc",
        "$s14SystemBannerUI012SmartRoutingaB7ContentVMa",
        "$s14SystemBannerUI017DisplayBrightnessaB7ContentVAA0abF0AAMc",
        "$s14SystemBannerUI017DisplayBrightnessaB7ContentVMa",
        "$s14SystemBannerUI018KeyboardBrightnessaB7ContentVAA0abF0AAMc",
        "$s14SystemBannerUI018KeyboardBrightnessaB7ContentVMa",
        "$s14SystemBannerUI06VolumeaB7ContentVAA0abE0AAMc",
        "$s14SystemBannerUI06VolumeaB7ContentVMa",
        "$s14SystemBannerUI09FocusModeaB7ContentVAA0abF0AAMc",
        "$s14SystemBannerUI09FocusModeaB7ContentVMa",
        "$s14SystemBannerUI0aB12BatteryLevelV07batteryE005isLowD0ACSd_SbtcfC",
        "$s14SystemBannerUI0aB12BatteryLevelVMa",
        "$s14SystemBannerUI0aB12BatteryLevelVMn",
        "$s14SystemBannerUI0aB13FocusActivityV2id4name9imageName5colorACSS_S2S05SwiftC05ColorVtcfC",
        "$s14SystemBannerUI0aB13FocusActivityVMa",
        "$s14SystemBannerUI0aB5AssetV11SymbolColorOMa",
        "$s14SystemBannerUI0aB5AssetV11SymbolColorOMn",
        "$s14SystemBannerUI0aB5AssetV6symbol0E5Color5image4icon5videoAC05SwiftC05ImageV_AC06SymbolF0OSgAKSgSo6ISIconCSgSo7AVAssetCSgtcfC",
        "$s14SystemBannerUI0aB5AssetVMa",
        "$s14SystemBannerUI0aB7ContentMp",
        "$s14SystemBannerUI0aB7ContentP14CompactLeadingAC_05SwiftC04ViewTn",
        "$s14SystemBannerUI0aB7ContentP14compactLeading07CompactF0QzvgTj",
        "$s14SystemBannerUI0aB7ContentP15CompactTrailingAC_05SwiftC04ViewTn",
        "$s14SystemBannerUI0aB7ContentP15compactTrailing07CompactF0QzvgTj",
        "$s14SystemBannerUI0aB7ContentP4kindSivgTj",
        "$s14SystemBannerUI0aB7ContentP8ExpandedAC_05SwiftC04ViewTn",
        "$s14SystemBannerUI0aB7ContentP8expanded8ExpandedQzvgTj",
        "$s14SystemBannerUI0aB7ContentPA2A010LowBatteryabD0VRszrlE03lowF012batteryLevel5style14powerStateText13toggleHandlerAeA0abfI0V_AA0efaB5StyleO05SwiftC00M0VSgySbctFZ",
        "$s14SystemBannerUI0aB7ContentPA2A012SmartRoutingabD0VRszrlE05smartF05event5asset5title7message13needsAlerting12batteryLevel10completionA2E5EventO_AA0aB5AssetVS2SSbAA0ab7BatteryO0VSgyycSgtFZ",
        "$s14SystemBannerUI0aB7ContentPA2A017DisplayBrightnessabD0VRszrlE07displayF00G4Name5value5range9isEnabled8duration06targetE2ID14onValueChangedAESSSg_SdSNySdGSbSdSgs6UInt32VSgySd_SdtcSgtFZ",
        "$s14SystemBannerUI0aB7ContentPA2A018KeyboardBrightnessabD0VRszrlE08keyboardF05value5range9isEnabled8duration14onValueChangedAESd_SNySdGSbSdSgySd_SdtcSgtFZ",
        "$s14SystemBannerUI0aB7ContentPA2A06VolumeabD0VRszrlE6volume5value5range11deviceImage11displayName27displaysDetailedInformation8duration9isEnabled14onValueChanged0s7EditingU0AESd_SNySdG05SwiftC00J0VSgSSSgSbSdSgSbySd_SdtcSgySbcSgtFZ",
        "$s14SystemBannerUI0aB7ContentPA2A09FocusModeabD0VRszrlE05focusF08activity4isOn13toggleHandlerAeA0abE8ActivityV_SbySbctFZ",
        "$s14SystemBannerUI0aB7ContentTL",
        "$s14SystemBannerUI0aB7TriggerO13userInitiatedyA2CmFWC",
        "$s14SystemBannerUI0aB7TriggerOMa",
        "$s14SystemBannerUI0aB9PresenterC04makeB4View3forQrSi_tFQOMQ",
        "$s14SystemBannerUI0aB9PresenterC04makeB4View3forQrSi_tFTj",
        "$s14SystemBannerUI0aB9PresenterC09presentedaB7ContentAA0abF0_pSgvgTj",
        "$s14SystemBannerUI0aB9PresenterC16makeExpandedView3forQrSi_tFQOMQ",
        "$s14SystemBannerUI0aB9PresenterC16makeExpandedView3forQrSi_tFTj",
        "$s14SystemBannerUI0aB9PresenterC7dismiss8animated10completionS2b_yyctFTj",
        "$s14SystemBannerUI0aB9PresenterC7present_7triggerSbx_AA0aB7TriggerOtAA0aB7ContentRzlFTj",
        "$s14SystemBannerUI0aB9PresenterCACycfC",
        "$s14SystemBannerUI0aB9PresenterCACycfc",
        "$s14SystemBannerUI0aB9PresenterCMa",
        "$s14SystemBannerUI0aB9PresenterCMn",
        "$s15CompactTrailing14SystemBannerUI0cD7ContentPTl",
        "$s8Expanded14SystemBannerUI0bC7ContentPTl",
    ]
    /// Those this macOS doesn't have though it should; none before macOS 27.3, which has none of it.
    static let missing: [String] = {
        guard #available(macOS 27.3, *) else { return [] }
        let all = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        return names.filter { dlsym(all, $0) == nil }
    }()
    static let isThere: Bool = {
        guard #available(macOS 27.3, *) else { return false }
        return missing.isEmpty
    }()
}

/// The one a picture shows, coming and going as macOS has it, which nothing touches: against the display's end, right
/// under the menu bar.
struct MacBannerPicture: View {
    let activity: PreviewActivity?

    var body: some View {
        if #available(macOS 27.3, *) { Shown(activity: activity) }
    }

    @available(macOS 27.3, *)
    private struct Shown: View {
        let activity: PreviewActivity?
        /// With those that are still going.
        @State private var banners: [Placed] = []

        struct Placed: Identifiable {
            let banner: MacBanner
            let middle: CGFloat
            var id: ObjectIdentifier { ObjectIdentifier(banner) }
        }

        var body: some View {
            ZStack(alignment: .topTrailing) {
                ForEach(banners) { $0.banner.view.padding(.trailing, $0.middle - MacBanners.size.width / 2) }
            }
            .frame(minHeight: MacBanners.size.height, alignment: .topTrailing)
            .onChange(of: activity, initial: true) {
                for old in banners where old.banner.isShown { old.banner.leave { banners.removeAll { $0.id == old.id } } }
                if let activity, let banner = MacBanner(activity) { banners.append(Placed(banner: banner, middle: MacBanners.middle(activity))) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
