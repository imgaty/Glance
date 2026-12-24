//
//  LogFeedTests.swift
//  GlanceTests
//
//  Created by Gaty on 21/12/2026.
//

import Foundation
import Testing

@testable import Glance

/// The one `log stream` everyone reads, and who gets which of its lines.
@Suite("Log feed", .serialized)
@MainActor
struct LogFeedTests {
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var said: [LogFeed.Topic: [String]] = [:]
        func add(_ topic: LogFeed.Topic, _ line: Data) {
            lock.withLock { said[topic, default: []].append(String(decoding: line, as: UTF8.self)) }
        }
        var topics: Set<LogFeed.Topic> { lock.withLock { Set(said.keys) } }
        func lines(_ topic: LogFeed.Topic) -> [String] { lock.withLock { said[topic] ?? [] } }
    }

    private func line(_ process: String, _ message: String) -> Data {
        try! JSONSerialization.data(withJSONObject: ["processImagePath": "/usr/libexec/" + process, "eventMessage": message, "machTimestamp": 1])
    }

    @Test(
        "Each line goes to those who read its topic, and no one else",
        arguments: [
            ("audioaccessoryd", "PostingBanner: Type Connected", [LogFeed.Topic.banners]),
            ("MenuBarAgent", "Active system banner assertions did update [x]", [.banners]),
            ("ControlCenter", "Did present banner of type VolumeSystemBannerContent: true", [.banners, .levels]),
            ("donotdisturbd", "Delivering state update: <DNDStateUpdate>", [.focus]),
            ("callservicesd", "dialRequest: <TUDialRequest>", [.calls]),
            ("liveactivitiesd", "Ending activity 1-2.34", [.calls]),
            ("ControlCenter", "Sorted active attributions from SystemStatus update: []", [.capture]),
            ("sharingd", "Receive StateMachine PreAccept START", [.airDrop]),
            ("AXVisualSupportAgent", "event=diu v=1 side=agent result=added client=4711.52", [.control]),
            // The right words from another process, and other words from the right one.
            ("Finder", "Receive StateMachine PreAccept START", []),
            ("sharingd", "Something else", []),
        ])
    func sorted(process: String, message: String, topics: [LogFeed.Topic]) {
        let sorting = LogFeed.Sorting(), heard = Heard()
        let readers = LogFeed.Topic.allCases.map { _ in NSObject() }
        for (topic, reader) in zip(LogFeed.Topic.allCases, readers) { sorting.add(ObjectIdentifier(reader), topic: topic) { heard.add(topic, $0) } }
        sorting.sort(line(process, message))
        #expect(heard.topics == Set(topics))
        // Whole, with its newline, as those who read it split lines by them.
        for topic in topics { #expect(heard.lines(topic).count == 1 && heard.lines(topic)[0].hasSuffix("}\n") && heard.lines(topic)[0].contains(message)) }
    }

    @Test("Two who read the same topic both hear it; one who stopped hears nothing; what isn't a log line is left out")
    func readersComeAndGo() {
        let sorting = LogFeed.Sorting(), first = Heard(), second = Heard()
        let one = NSObject(), two = NSObject()
        sorting.add(ObjectIdentifier(one), topic: .capture) { first.add(.capture, $0) }
        sorting.add(ObjectIdentifier(two), topic: .capture) { second.add(.capture, $0) }
        let said = line("ControlCenter", "Sorted active attributions from SystemStatus update: []")
        sorting.sort(said)
        sorting.remove(ObjectIdentifier(one))
        sorting.sort(said)
        sorting.sort(Data("Filtering the log data using \"process == …\"".utf8))
        #expect(first.lines(.capture).count == 1 && second.lines(.capture).count == 2)
    }

    /// `log` refuses a predicate it can't read and ends at once, which would leave every topic unread.
    @Test("One stream serves everyone, `log` takes what it's asked, and it ends with its last reader")
    func oneStream() async throws {
        let feed = LogFeed()
        var ended = 0
        let first = try #require(feed.read(.levels, heard: { _ in }, ended: { ended += 1 }))
        let stream = try #require(feed.stream)
        let second = try #require(feed.read(.calls, heard: { _ in }, ended: { ended += 1 }))
        #expect(feed.stream === stream)
        try await Task.sleep(for: .milliseconds(700))
        #expect(stream.isRunning && first.isReading && second.isReading && ended == 0)
        first.stop()
        #expect(feed.stream === stream && !first.isReading && second.isReading)
        second.stop()
        #expect(feed.stream == nil)
        try await eventually { !stream.isRunning }
        // Stopped, not ended by itself: no one is told to start again.
        #expect(ended == 0)
    }

    @Test("Everyone is told when the stream ends by itself, and can read again")
    func streamEnds() async throws {
        let feed = LogFeed()
        var ended = 0
        let first = try #require(feed.read(.focus, heard: { _ in }, ended: { ended += 1 }))
        _ = try #require(feed.read(.airDrop, heard: { _ in }, ended: { ended += 1 }))
        feed.stream?.terminate()
        try await eventually { ended == 2 }
        #expect(feed.stream == nil && !first.isReading)
        let again = try #require(feed.read(.focus, heard: { _ in }, ended: {}))
        #expect(feed.stream != nil)
        again.stop()
    }

    @Test("Streams left behind are told by their command line, this version's and those before")
    func leftovers() throws {
        let look = try Regex(LogFeed.leftovers)
        let command = "/usr/bin/log stream --style ndjson --predicate "
        for topic in LogFeed.Topic.allCases { #expect((command + topic.predicate).contains(look), "\(topic)") }
        #expect((command + LogFeed.Topic.allCases.map { "(\($0.predicate))" }.joined(separator: " OR ")).contains(look))
        #expect(!(command + #"process == "Finder""#).contains(look))
        #expect(!(#"/usr/bin/log show --style ndjson --predicate process == "sharingd" AND eventMessage BEGINSWITH "Receive StateMachine""#).contains(look))
    }
}
