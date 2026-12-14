import AppKit
import Testing

@testable import Glance

/// Shortcuts' runs, all started outside Glance, as Shortcuts publishes them.
@Suite("Shortcut activity", .serialized)
@MainActor
struct ShortcutActivityTests {
    private let definition = ShortcutDefinition(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "My Shortcut")

    private final class Source: ShortcutRunning {
        var catalogReads = 0
        func catalog() async throws -> [ShortcutDefinition] {
            catalogReads += 1
            return []
        }
    }

    /// The runs Stop was asked for, by their published progress.
    private final class Stops {
        var asked: [Int] = []
    }

    private func makeActivity(
        source: Source? = nil, stops: Stops? = nil, stopDelay: Duration = .seconds(8), closeDelay: Duration = .seconds(1.8),
        isEnabled: @escaping () -> Bool = { true }
    ) -> ShortcutActivity {
        let stops = stops ?? Stops()
        return ShortcutActivity(
            source: source ?? Source(), stopDelay: stopDelay, closeDelay: closeDelay, isEnabled: isEnabled,
            cancelPublication: { stops.asked.append($0) })
    }

    /// A run of the shortcut started elsewhere, as Shortcuts publishes it.
    private func began(_ publication: Int, in activity: ShortcutActivity) throws -> UUID {
        activity.progress(.began(publication: publication, shortcut: definition.id, fraction: 0))
        return try #require(activity.runs.first { $0.elsewhere == publication }?.id)
    }

    @Test("Catalog uses the final UUID suffix and preserves punctuation in shortcut names")
    func catalogParsing() throws {
        let id = definition.id.uuidString
        let entries = try ShortcutDefinition.catalog("Name (with parentheses) (\(id))\nName (with parentheses) (\(id))\n")
        #expect(entries == [.init(id: definition.id, name: "Name (with parentheses)")])
        #expect(try ShortcutDefinition.catalog("").isEmpty)
        #expect(throws: ShortcutError.self) { try ShortcutDefinition.catalog("A name without an identifier") }
        #expect(throws: ShortcutError.self) { try ShortcutDefinition.catalog(" (\(id))") }
        #expect(throws: ShortcutError.self) { try ShortcutDefinition.catalog("Name (not-a-uuid)") }
    }

    @Test("A run done or stopped closes by itself after its check; a failure stays")
    func closesByItself() async throws {
        let activity = makeActivity(closeDelay: .milliseconds(80))
        _ = try began(1, in: activity)
        let stopped = try began(2, in: activity)
        let finished = ContinuousClock.now
        activity.progress(.ended(publication: 1, cancelled: false))
        activity.stop(stopped)
        activity.progress(.ended(publication: 2, cancelled: true))
        #expect(activity.runs.map(\.state) == [.completed, .stopped])
        try await settle { activity.runs.isEmpty }
        #expect(ContinuousClock.now - finished >= .milliseconds(80), "They closed before their check")
        #expect(!ShortcutRun.fixture(state: .failed).closesByItself)
    }

    @Test("Concurrent runs of the same shortcut are separate, each filled by its own progress")
    func publishedProgress() throws {
        let activity = makeActivity()
        let first = try began(1, in: activity)
        let second = try began(2, in: activity)
        #expect(first != second)
        activity.progress(.progressed(publication: 1, fraction: 0.25))
        activity.progress(.progressed(publication: 2, fraction: 0.5))
        #expect(activity.runs.first { $0.id == first }?.progress == 0.25)
        #expect(activity.runs.first { $0.id == second }?.progress == 0.5)
        activity.progress(.progressed(publication: 1, fraction: 0.75))
        activity.progress(.progressed(publication: 1, fraction: .nan))
        #expect(activity.runs.first { $0.id == first }?.progress == 0.75)
        // Over, a run takes no more; the other goes on.
        activity.progress(.ended(publication: 1, cancelled: false))
        activity.progress(.progressed(publication: 1, fraction: 0.1))
        #expect(activity.runs.first { $0.id == first }?.progress == 1)
        #expect(activity.runs.first { $0.id == second }?.state == .running)
    }

    @Test("Concurrent runs of the same shortcut stop only the captured run")
    func exactRunCancellation() throws {
        let stops = Stops()
        let activity = makeActivity(stops: stops)
        let first = try began(1, in: activity)
        _ = try began(2, in: activity)
        activity.stop(first)
        activity.stop(first)
        #expect(stops.asked == [1])
        #expect(activity.runs.map(\.state) == [.stopping, .running])
        activity.progress(.ended(publication: 1, cancelled: true))
        #expect(activity.runs.map(\.state) == [.stopped, .running])
        activity.stop(first)
        #expect(stops.asked == [1])
    }

    @Test("Stop does not claim the run stopped before it ends, or overwrite it finishing")
    func cancellationOutcome() throws {
        let activity = makeActivity()
        let id = try began(1, in: activity)
        activity.stop(id)
        #expect(activity.shown?.run.state == .stopping)
        activity.progress(.ended(publication: 1, cancelled: false))
        #expect(activity.shown?.run.state == .completed)
    }

    @Test("A nonresponsive stop remains active and offers another scoped request")
    func delayedStop() async throws {
        let stops = Stops()
        let activity = makeActivity(stops: stops, stopDelay: .milliseconds(10))
        let id = try began(1, in: activity)
        activity.stop(id)
        // Other suites can occupy the main actor before the delayed task starts or publishes.
        // Wait for its observable result, bounded so a missing update still fails the test.
        try await settle { activity.shown?.run.state != .stopping }
        #expect(activity.shown?.run.state == .stopDelayed)
        #expect(activity.shown?.run.canStop == true)
        activity.stop(id)
        #expect(stops.asked == [1, 1])
        activity.progress(.ended(publication: 1, cancelled: true))
        #expect(activity.shown?.run.state == .stopped)
    }

    @Test("Finished and stale run actions cannot affect a newer run")
    func staleActions() throws {
        let stops = Stops()
        let activity = makeActivity(stops: stops)
        let old = try began(1, in: activity)
        activity.progress(.ended(publication: 1, cancelled: false))
        activity.dismiss(old)
        let current = try began(2, in: activity)
        activity.stop(old)
        activity.dismiss(current)
        #expect(activity.shown?.run.id == current)
        #expect(stops.asked.isEmpty)
        activity.progress(.ended(publication: 2, cancelled: false))
        activity.dismiss(current)
        #expect(activity.shown == nil)
    }

    @Test("Disabling the display preserves the exact run and never sends Stop")
    func visibilityPreference() throws {
        let stops = Stops()
        var enabled = true
        let activity = makeActivity(stops: stops, isEnabled: { enabled })
        let id = try began(1, in: activity)
        enabled = false
        activity.settingsChanged()
        #expect(activity.shown == nil)
        #expect(activity.runs.first?.id == id)
        #expect(activity.runs.first?.state == .running)
        #expect(stops.asked.isEmpty)
        enabled = true
        activity.settingsChanged()
        #expect(activity.shown?.run.id == id)
    }

    @Test("The bench cannot read Shortcuts' catalog, stop a real run, or open external apps")
    func isolatedBenchActions() {
        let source = Source()
        let stops = Stops()
        let activity = makeActivity(source: source, stops: stops)
        let first = ShortcutRun.fixture()
        let second = ShortcutRun.fixture(state: .completed, ordinal: 1)
        activity.bench([first, second])
        activity.stop(first.id)
        activity.openShortcuts()
        // A run started elsewhere meanwhile stays out of the bench.
        activity.progress(.began(publication: 1, shortcut: definition.id, fraction: 0))
        #expect(activity.runs.map(\.id) == [first.id, second.id])
        #expect(activity.runs.first?.state == .stopped)
        #expect(source.catalogReads == 0)
        #expect(stops.asked.isEmpty)
        #expect(activity.benchActions == ["stop:\(first.id.uuidString)", "openShortcuts"])
    }

    @Test("Keyboard controls match visible enabled controls in their visual order")
    func controlStates() {
        func shown(_ state: ShortcutRun.State) -> ShortcutShown { .init(run: .fixture(state: state)) }
        #expect(ShortcutRunView.controls(for: shown(.running)) == [.activityFirst, .activitySecond])
        #expect(ShortcutRunView.controls(for: shown(.stopping)) == [.activityFirst])
        #expect(ShortcutRunView.controls(for: shown(.stopDelayed)) == [.activityFirst, .activitySecond])
        #expect(ShortcutRunView.controls(for: shown(.completed)) == [.activityFirst, .activitySecond])
        #expect(ShortcutRunView.controls(for: shown(.failed)) == [.activityFirst, .activitySecond])
    }
}
