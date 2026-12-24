//
//  MicrophoneLog.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import Foundation

/// Since when an app has had the microphone, by macOS's own log: Control Center writes down every app that uses it,
/// each time that changes. A call that was going on before Glance opened has lasted that long, whatever Glance
/// itself has heard of it (the user, 2026-12-24: "doesnt the mac keep a better source of truth?").
enum MicrophoneLog {
    /// Without it for longer is another call; for less, the app went from one microphone to another.
    static let gap: TimeInterval = 10

    struct Line {
        let text: String
        let date: Date
    }

    /// Looked for further and further back, until it's found, as each hour of the log takes seconds.
    static func start(of bundle: String) -> Date? {
        var known: Date?
        for hours in [1, 8, 24] {
            guard let found = start(of: bundle, in: read(hours: hours)) else { continue }
            known = found.date
            if !found.isFirst { break }
        }
        return known
    }

    /// When the use that goes on now began, and whether the first line already had it, so it may have been earlier.
    static func start(of bundle: String, in lines: [Line]) -> (date: Date, isFirst: Bool)? {
        var began: (date: Date, isFirst: Bool)?, left: Date?
        for (index, line) in lines.enumerated() {
            if uses(bundle, line.text) {
                if began == nil || left.map({ line.date.timeIntervalSince($0) > gap }) == true { began = (line.date, index == 0) }
                left = nil
            } else if left == nil {
                left = line.date
            }
        }
        return began
    }

    /// `[mic] Discord (com.hnc.Discord)`, among the others and what else they use.
    static func uses(_ bundle: String, _ text: String) -> Bool {
        text.components(separatedBy: "[").contains { use in
            guard use.hasPrefix("mic]"), let from = use.lastIndex(of: "("), let to = use.lastIndex(of: ")"), from < to else { return false }
            return bundle.hasPrefix(use[use.index(after: from)..<to])
        }
    }

    private static func read(hours: Int) -> [Line] {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = [
            "show", "--last", "\(hours)h", "--style", "ndjson", "--predicate",
            #"process == "ControlCenter" AND eventMessage BEGINSWITH "Sorted active attributions from SystemStatus update""#,
        ]
        (process.standardOutput, process.standardError, process.qualityOfService) = (pipe, FileHandle.nullDevice, .utility)
        do { try process.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let dates = DateFormatter()
        (dates.locale, dates.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd HH:mm:ss.SSSSSSZ")
        return data.split(separator: 0x0A).compactMap { line in
            guard let said = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], let text = said["eventMessage"] as? String,
                let date = (said["timestamp"] as? String).flatMap(dates.date)
            else { return nil }
            return Line(text: text, date: date)
        }
    }
}
