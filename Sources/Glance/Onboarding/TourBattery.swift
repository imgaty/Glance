//
//  TourBattery.swift
//  Glance
//
//  Created by Gaty on 31/12/2026.
//

import SwiftUI

/// The notch saying the battery is low, as `LowBatteryView` does: how low over what a click does, and the battery at the
/// other end, which Low Power Mode comes on with. Under it, the Mac's own, large.
enum TourBattery {
    // In Trackpad settings' own points: as much black on every side of what's in it.
    private static let around: CGFloat = 8, width: CGFloat = 76
    private static let battery = CGSize(width: 27, height: 16)
    private static let thin: CGFloat = 2.5
    /// Where the pointer clicks: on the battery's end, clear of its middle.
    static let tip = CGPoint(x: 72.5, y: 17.5)

    static func notch(_ scene: TourScene) -> some View {
        let scale = TourPicture.scale
        return TourPicture.notch(open: scene.open, height: around * 2 + battery.height, width: width) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3.5 * scale) {
                    Capsule().fill(.white).frame(width: 15 * scale, height: thin * scale)
                    Capsule().fill(TourPicture.gray).frame(width: 22 * scale, height: thin * scale)
                }
                Spacer(minLength: 0)
                Image(systemName: "battery.25percent")
                    .font(.system(size: 11 * scale))
                    .foregroundStyle(.white)
                    .frame(width: battery.width * scale, height: battery.height * scale)
                    .background {
                        Capsule().fill(TourPicture.gray)
                        Capsule().fill(.blue).opacity(scene.on)
                    }
                    .scaleEffect(1 - 0.14 * scene.pressed)
            }
            .padding(around * scale)
            .frame(width: width * scale)
            .modifier(TourUnfold(open: scene.open))
        }
    }

    /// What's in it is white, or blue in Low Power Mode, as macOS has another color for that.
    static func mac(_ scene: TourScene) -> some View {
        let scale = TourPicture.scale, line = TourPicture.line, size = CGSize(width: 40 * scale, height: 19 * scale), corner = 5.5 * scale
        let around = line * 2, full = size.width - around * 2, tall = size.height - around * 2
        return HStack(spacing: 1.4 * scale) {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(.white, lineWidth: line)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: corner - around, style: .continuous)
                        .fill(Color.white.mix(with: .blue, by: scene.on))
                        .frame(width: max(full * scene.charge, 0), height: tall)
                        .padding(.leading, around)
                }
                .frame(width: size.width, height: size.height)
            UnevenRoundedRectangle(bottomTrailingRadius: 2 * scale, topTrailingRadius: 2 * scale, style: .continuous)
                .fill(.white)
                .frame(width: 2.2 * scale, height: 7 * scale)
        }
    }
}
