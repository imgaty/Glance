//
//  PillsHelper.swift
//  Glance
//
//  Created by Gaty on 25/12/2026.
//

import Foundation
import os

/// `GlancePills` at work, until it's stopped or Glance is gone: it's told a line of JSON at a time, and answers a line at a
/// time.
@MainActor
final class PillsHelper {
    nonisolated static let program = Bundle.main.bundleURL.appending(path: "Contents/Helpers/GlancePills")
    /// For Apple's code that's the iPad's too, which can't be in one program with the Mac's.
    nonisolated static let catalyst = Bundle.main.bundleURL.appending(path: "Contents/Helpers/GlancePillsCatalyst")

    /// One of its own for its files.
    static func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "Glance-pill-\(UUID().uuidString)", directoryHint: .isDirectory) }

    /// Every line it says, as it says it.
    var heard: (String) -> Void = { _ in }
    /// It's gone, and nobody stopped it.
    var quit: () -> Void = {}
    private(set) var isReady = false, isOver = false
    private let helper = Process(), orders = Pipe(), answers = Pipe(), troubles = Pipe()
    /// What macOS says on its way out if it can't load it: which of Apple's code it didn't find.
    private let loading = OSAllocatedUnfairLock(initialState: "")
    private let kind: String
    private var saidWhy = false
    /// A line it's still in the middle of.
    private var half = ""
    private var waiting: [UUID: (word: String, answer: CheckedContinuation<Bool, Never>)] = [:]

    /// Nil if there's no running it. `folder` is for its files, and it takes that away once it's done. `rooms` is how much
    /// room the menu bar has for what it draws, for those that draw something there (see `ApplePills`).
    init?(_ kind: String, folder: URL, program: URL = PillsHelper.program, rooms: String? = nil) {
        guard FileManager.default.isExecutableFile(atPath: program.path) else { return nil }
        self.kind = kind
        (helper.executableURL, helper.arguments) = (program, [kind, folder.path] + [rooms].compactMap { $0 })
        (helper.standardInput, helper.standardOutput, helper.standardError) = (orders, answers, troubles)
        troubles.fileHandleForReading.readabilityHandler = { [loading = self.loading] handle in
            let said = handle.availableData
            if said.isEmpty { handle.readabilityHandler = nil }
            loading.withLock { if $0.count < 4000 { $0 += String(decoding: said, as: UTF8.self) } }
        }
        answers.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let said = String(decoding: handle.availableData, as: UTF8.self)
            if said.isEmpty { handle.readabilityHandler = nil }
            // One after another, as they're said.
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.hear(said) } }
        }
        helper.terminationHandler = { [weak self] helper in
            // Ended by its user or by macOS, as when memory runs short, there's nothing wrong with it.
            let code = helper.terminationStatus, bySignal = helper.terminationReason == .uncaughtSignal
            let failed = bySignal ? [SIGILL, SIGTRAP, SIGABRT, SIGBUS, SIGSEGV].contains(code) : code != 0
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if failed, let self {
                        // What it said of it, or macOS did, may still be on its way.
                        Task {
                            try? await Task.sleep(for: .milliseconds(200))
                            self.couldNot("It quit with \(bySignal ? "signal" : "status") \(code).")
                        }
                    }
                    self?.end()
                    self?.quit()
                }
            }
        }
        // Told anything once it has quit, it would take Glance with it.
        _ = fcntl(orders.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? helper.run()) != nil else { return nil }
    }

    func tell(_ order: some Encodable) {
        guard !isOver, var line = try? JSONEncoder().encode(order) else { return }
        line.append(0x0a)
        try? orders.fileHandleForWriting.write(contentsOf: line)
    }

    /// Whether it says a line that begins so in time.
    func says(_ word: String, within time: Duration) async -> Bool {
        guard !isOver else { return false }
        let id = UUID()
        return await withCheckedContinuation { answer in
            waiting[id] = (word, answer)
            Task {
                try? await Task.sleep(for: time)
                waiting.removeValue(forKey: id)?.answer.resume(returning: false)
            }
        }
    }

    func stop() {
        helper.terminationHandler = nil
        try? orders.fileHandleForWriting.close()
        end()
    }

    private func hear(_ said: String) {
        var lines = (half + said).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        half = lines.removeLast()
        for line in lines {
            let word = line.prefix { $0 != " " }
            if word == "ready" { isReady = true }
            if word == "can't:" { couldNot(String(line.dropFirst(7))) }
            heard(line)
            for (id, one) in waiting where one.word == word { waiting.removeValue(forKey: id)?.answer.resume(returning: true) }
        }
    }

    /// What's wrong with Apple's code is told once: by the helper, or else by macOS as it couldn't load it. Only on a macOS
    /// that has these pills.
    private func couldNot(_ why: String) {
        guard #available(macOS 27.4, *), !saidWhy else { return }
        saidWhy = true
        let missing = loading.withLock { $0 }.split(separator: "\n").map(String.init).filter { line in ["Symbol not found", "Library not loaded", "Referenced from", "Expected in", "Reason", "atal error"].contains { line.contains($0) } }
        MacTroubles.tell("The code for the \(kind) pill", ([why] + missing).joined(separator: "\n"))
    }

    private func end() {
        isOver = true
        waiting.values.forEach { $0.answer.resume(returning: false) }
        waiting = [:]
    }
}
