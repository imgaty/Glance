//
//  ClockText.swift
//  Glance
//
//  Created by Gaty on 04/11/2026.
//

import Foundation
import os

/// A length of time as a clock shows it, in the digits and with the separator of the Mac's language
/// and region, as the system's own are: 4:59, or 1:04:59 for an hour or more; in Saudi Arabia, ٤:٥٩.
enum ClockText {
    static func of(_ seconds: Int, paddingMinutes: Bool = false, locale: Locale = .current) -> String {
        // Each is formatted once and kept: the notch asks for the same few many times a frame, as it
        // measures and lays out a call's or a recording's time, and formatting is slow.
        let key = Key(seconds: seconds, padding: paddingMinutes, locale: locale.identifier)
        if let kept = written.withLock({ $0[key] }) { return kept }
        let pattern: Duration.TimeFormatStyle.Pattern =
            seconds >= 3600 ? .hourMinuteSecond : .minuteSecond(padMinuteToLength: paddingMinutes ? 2 : 1)
        let text = Duration.seconds(seconds).formatted(.time(pattern: pattern).locale(locale))
        written.withLock {
            if $0.count > 2000 { $0.removeAll(keepingCapacity: true) }
            $0[key] = text
        }
        return text
    }

    private struct Key: Hashable {
        let seconds: Int
        let padding: Bool
        let locale: String
    }

    private static let written = OSAllocatedUnfairLock<[Key: String]>(initialState: [:])
    private static let minuses = OSAllocatedUnfairLock<[String: String]>(initialState: [:])

    /// The time left, with the language's own minus, which also says which side of the digits it goes:
    /// their right with Arabic digits, their left with Hebrew's Latin ones. Its hyphen is drawn as the
    /// long minus sign (U+2212), as macOS's own Now Playing activity writes "−0:00".
    static func left(_ seconds: Int, locale: Locale = .current) -> String {
        let minus =
            minuses.withLock { $0[locale.identifier] }
            ?? {
                let number = NumberFormatter()
                number.locale = locale
                let minus = (number.minusSign ?? "-").replacingOccurrences(of: "-", with: minusSign)
                minuses.withLock { $0[locale.identifier] = minus }
                return minus
            }()
        return minus + of(seconds, locale: locale)
    }

    /// The long minus sign.
    static let minusSign = "\u{2212}"
}
