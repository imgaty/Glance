//
//  PillsHelper.swift
//  Glance
//
//  Created by Gaty on 25/12/2026.
//

import Foundation

/// `GlancePills` at work, until it's stopped or Glance is gone: it's told a line of JSON at a time, and answers a word at a
/// time.
@MainActor
final class PillsHelper {
    nonisolated static let program = Bundle.main.bundleURL.appending(path: "Contents/Helpers/GlancePills")
    /// For Apple's code that's the iPad's too, which can't be in one program with the Mac's.
    nonisolated static let catalyst = Bundle.main.bundleURL.appending(path: "Contents/Helpers/GlancePillsCatalyst")

    /// Everything it says, as it says it.
    var heard: (String) -> Void = { _ in }
    private(set) var isReady = false, isOver = false
    private let helper = Process(), orders = Pipe(), answers = Pipe()
    private var waiting: [UUID: (word: String, answer: CheckedContinuation<Bool, Never>)] = [:]

    /// Nil if there's no running it. `folder` is for its files, and it takes that away once it's done.
    init?(_ kind: String, folder: URL, program: URL = PillsHelper.program) {
        guard FileManager.default.isExecutableFile(atPath: program.path) else { return nil }
        (helper.executableURL, helper.arguments) = (program, [kind, folder.path])
        (helper.standardInput, helper.standardOutput, helper.standardError) = (orders, answers, FileHandle.nullDevice)
        answers.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let said = String(decoding: handle.availableData, as: UTF8.self)
            if said.isEmpty { handle.readabilityHandler = nil }
            Task { @MainActor in self?.hear(said) }
        }
        helper.terminationHandler = { [weak self] _ in Task { @MainActor in self?.end() } }
        // Told anything once it has quit, it would take Glance with it.
        _ = fcntl(orders.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? helper.run()) != nil else { return nil }
    }

    func tell(_ order: some Encodable) {
        guard !isOver, var line = try? JSONEncoder().encode(order) else { return }
        line.append(0x0a)
        try? orders.fileHandleForWriting.write(contentsOf: line)
    }

    /// Whether it says so in time.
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
        for word in said.split(separator: "\n").map(String.init) {
            if word == "ready" { isReady = true }
            for (id, one) in waiting where one.word == word { waiting.removeValue(forKey: id)?.answer.resume(returning: true) }
            heard(word)
        }
    }

    private func end() {
        isOver = true
        waiting.values.forEach { $0.answer.resume(returning: false) }
        waiting = [:]
    }
}
