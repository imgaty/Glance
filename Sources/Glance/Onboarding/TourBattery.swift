//
//  TourBattery.swift
//  Glance
//
//  Created by Gaty on 31/12/2026.
//

import SwiftUI

/// The notch saying the battery is low, as `LowBatteryView` does: how low over what a click does, and the battery at
/// the other end, which is clicked and comes on.
struct TourBattery: View {
    // In Trackpad settings' own points: as much black on every side of what's in it.
    private static let around: CGFloat = 8, width: CGFloat = 74
    private static let battery = CGSize(width: 27, height: 16)
    private static let thin: CGFloat = 2.5

    var body: some View {
        // On the battery's end, clear of its middle.
        TourClick(tip: CGPoint(x: 71.5, y: 17.5), stays: 3, restsOpen: true) { scene in
            let scale = TourPicture.scale
            TourPicture.notch(open: 1, height: Self.around * 2 + Self.battery.height, width: Self.width) {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 3.5 * scale) {
                        Capsule().fill(.white).frame(width: 15 * scale, height: Self.thin * scale)
                        Capsule().fill(TourPicture.gray).frame(width: 22 * scale, height: Self.thin * scale)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "battery.25percent")
                        .font(.system(size: 11 * scale))
                        .foregroundStyle(.white)
                        .frame(width: Self.battery.width * scale, height: Self.battery.height * scale)
                        .background {
                            Capsule().fill(TourPicture.gray)
                            Capsule().fill(.blue).opacity(min(max(scene.open, 0), 1))
                        }
                        .scaleEffect(1 - 0.14 * scene.pressed)
                }
                .padding(Self.around * scale)
            }
        }
    }
}
