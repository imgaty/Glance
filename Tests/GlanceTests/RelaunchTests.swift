import AppKit
import Testing

@testable import Glance

@Suite("Quit & Reopen")
@MainActor
struct RelaunchTests {
    @Test("Only System Settings' Privacy & Security quitting Glance has it opened again")
    func whoQuits() {
        let names: [pid_t: String] = [501: Relaunch.privacySettings, 502: "com.apple.loginwindow", 503: "com.apple.systempreferences"]
        func reopener(_ id: AEEventID, from sender: pid_t?) -> pid_t? {
            let event = NSAppleEventDescriptor(
                eventClass: kCoreEventClass, eventID: id, targetDescriptor: .currentProcess(),
                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            return Relaunch.reopener(of: event, sender: { _ in sender }, named: { names[$0] })
        }
        #expect(reopener(kAEQuitApplication, from: 501) == 501)
        #expect(reopener(kAEQuitApplication, from: 502) == nil)
        #expect(reopener(kAEQuitApplication, from: 503) == nil)
        #expect(reopener(kAEQuitApplication, from: 504) == nil)
        #expect(reopener(kAEQuitApplication, from: nil) == nil)
        #expect(reopener(kAEOpenApplication, from: 501) == nil)
        // Glance's own menu, Command-Q and Terminal send none.
        #expect(Relaunch.reopener(of: nil, sender: { _ in 501 }, named: { names[$0] }) == nil)
    }

    /// Runs the script Glance leaves behind, with stand-ins for Glance quitting and for System Settings:
    /// how long each stays, whether a copy's already open, and what the script would open.
    private func reopens(quitting: Double, settings: Double, alreadyOpen: Bool = false, tenths: Int = 40) async throws -> (opened: Bool, after: TimeInterval) {
        func run(_ path: String, _ arguments: [String]) throws -> Process {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardInput = Pipe()
            try process.run()
            return process
        }
        let marker = URL.temporaryDirectory.appending(path: "reopened-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: marker) }
        let old = try run("/bin/sleep", ["\(quitting)"])
        let pane = try run("/bin/sleep", ["\(settings)"])
        // Waits for words that never come, so it's open for as long as the test needs.
        let open = alreadyOpen ? try run("/bin/cat", []) : nil
        defer {
            open?.terminate()
            pane.terminate()
        }
        let started = Date.now
        let script = try run(
            "/bin/sh",
            ["-c", Relaunch.reopening, "sh", "\(old.processIdentifier)", "\(pane.processIdentifier)", alreadyOpen ? "cat" : "never-open", "\(tenths)", "/usr/bin/touch", marker.path])
        while script.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        return (FileManager.default.fileExists(atPath: marker.path), Date.now.timeIntervalSince(started))
    }

    @Test("System Settings closed before opening it, Glance opens as soon as both have gone")
    func closedEarly() async throws {
        let (opened, after) = try await reopens(quitting: 0.3, settings: 0.8)
        #expect(opened)
        #expect(after >= 0.8 && after < 3)
    }

    @Test("Opened again by System Settings, it's left alone")
    func openedBySettings() async throws {
        #expect(try await !reopens(quitting: 0.3, settings: 30, alreadyOpen: true).opened)
    }

    @Test("System Settings left open, but not opening it in time, Glance still comes back")
    func leftOpen() async throws {
        let (opened, after) = try await reopens(quitting: 0.2, settings: 30, tenths: 5)
        #expect(opened)
        #expect(after >= 0.6)
    }
}
