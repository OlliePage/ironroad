import AsyncHTTPClient
import Foundation
import HevyKit
import Hummingbird
import IronroadCore
import Logging
import ServiceLifecycle
import Testing

@testable import IronroadServer

@Suite("Workout reconciliation — the pure fold")
struct ReconciliationPassClassifyTests {
    private static let scoredAt = Date(timeIntervalSince1970: 1_000_000)

    private func updated(id: String?, updatedAt: String?) -> HevyWorkoutEvent {
        .updated(HevyWorkout(id: id, updatedAt: updatedAt))
    }

    @Test("An update after scoring is recorded as edited")
    func editedAfterScoring() {
        let updatedAt = Self.scoredAt.addingTimeInterval(40)
        let event = updated(
            id: "w1",
            updatedAt: ISO8601DateFormatter().string(from: updatedAt)
        )
        let (revisions, skipped) = ReconciliationPass.classify(
            events: [event],
            facts: ["w1": .scored(at: Self.scoredAt)]
        )
        #expect(revisions == [
            WorkoutRevision(
                workoutID: "w1",
                kind: .edited,
                hevyUpdatedAt: updatedAt,
                scoredAt: Self.scoredAt
            )
        ])
        #expect(skipped.isEmpty)
    }

    @Test("An update at or before scoring is the webhook's own update, and is skipped")
    func priorEditIsSkipped() {
        let atScoring = updated(
            id: "w1",
            updatedAt: ISO8601DateFormatter().string(from: Self.scoredAt)
        )
        let before = updated(
            id: "w2",
            updatedAt: ISO8601DateFormatter().string(from: Self.scoredAt.addingTimeInterval(-10))
        )
        let (revisions, skipped) = ReconciliationPass.classify(
            events: [atScoring, before],
            facts: [
                "w1": .scored(at: Self.scoredAt),
                "w2": .scored(at: Self.scoredAt)
            ]
        )
        #expect(revisions.isEmpty)
        #expect(skipped[ReconciliationPass.SkipReason.priorEdit] == 2)
    }

    @Test("An update whose timestamp does not parse is skipped, never treated as prior")
    func unparseableUpdatedAtIsSkipped() {
        let event = updated(id: "w1", updatedAt: "not-a-date")
        let (revisions, skipped) = ReconciliationPass.classify(
            events: [event],
            facts: ["w1": .scored(at: Self.scoredAt)]
        )
        #expect(revisions.isEmpty)
        #expect(skipped[ReconciliationPass.SkipReason.missingHevyUpdatedAt] == 1)
    }

    @Test("An update for a workout Ironroad never heard of is recorded as unscored")
    func neverHeardOfIsUnscored() {
        let event = updated(id: "w9", updatedAt: "2026-01-01T00:00:00Z")
        let (revisions, skipped) = ReconciliationPass.classify(
            events: [event],
            facts: ["w9": .unknown]
        )
        #expect(revisions == [
            WorkoutRevision(
                workoutID: "w9",
                kind: .unscored,
                hevyUpdatedAt: HevyTimestamp.parse("2026-01-01T00:00:00Z"),
                scoredAt: nil
            )
        ])
        #expect(skipped.isEmpty)
    }

    @Test("An update for a workout still claimed but not yet scored is the retry service's business")
    func inFlightUpdateIsSkipped() {
        let event = updated(id: "w7", updatedAt: "2026-01-01T00:00:00Z")
        let (revisions, skipped) = ReconciliationPass.classify(
            events: [event],
            facts: ["w7": .inFlight]
        )
        #expect(revisions.isEmpty)
        #expect(skipped[ReconciliationPass.SkipReason.inFlight] == 1)
    }

    @Test("An update whose workout carries no id is skipped")
    func missingWorkoutIDIsSkipped() {
        let event = updated(id: nil, updatedAt: "2026-01-01T00:00:00Z")
        let (revisions, skipped) = ReconciliationPass.classify(events: [event], facts: [:])
        #expect(revisions.isEmpty)
        #expect(skipped[ReconciliationPass.SkipReason.missingWorkoutID] == 1)
    }

    @Test("A deletion of a scored workout is recorded")
    func deletionOfScoredWorkoutIsRecorded() {
        let event = HevyWorkoutEvent.deleted(id: "w1", deletedAt: "2026-01-02T00:00:00Z")
        let (revisions, skipped) = ReconciliationPass.classify(
            events: [event],
            facts: ["w1": .scored(at: Self.scoredAt)]
        )
        #expect(revisions == [
            WorkoutRevision(
                workoutID: "w1",
                kind: .deleted,
                hevyUpdatedAt: HevyTimestamp.parse("2026-01-02T00:00:00Z"),
                scoredAt: Self.scoredAt
            )
        ])
        #expect(skipped.isEmpty)
    }

    @Test("A deletion of an id Ironroad never scored is skipped as an unknown deletion")
    func deletionOfUnknownIDIsSkipped() {
        let event = HevyWorkoutEvent.deleted(id: "ghost", deletedAt: nil)
        let (revisions, skipped) = ReconciliationPass.classify(
            events: [event],
            facts: ["ghost": .unknown]
        )
        #expect(revisions.isEmpty)
        #expect(skipped[ReconciliationPass.SkipReason.unknownDeletion] == 1)
    }

    @Test("A deletion of an id still claimed but not yet scored is the retry service's business, not an unknown deletion")
    func deletionOfInFlightIDIsSkippedAsInFlight() {
        let event = HevyWorkoutEvent.deleted(id: "ghost", deletedAt: nil)
        let (revisions, skipped) = ReconciliationPass.classify(
            events: [event],
            facts: ["ghost": .inFlight]
        )
        #expect(revisions.isEmpty)
        #expect(skipped[ReconciliationPass.SkipReason.inFlight] == 1)
        #expect(skipped[ReconciliationPass.SkipReason.unknownDeletion] == nil)
    }

    @Test("An unknown event type is counted and never recorded")
    func unknownEventTypeIsCountedOnly() {
        let event = HevyWorkoutEvent.unknown(type: "renamed")
        let (revisions, skipped) = ReconciliationPass.classify(events: [event], facts: [:])
        #expect(revisions.isEmpty)
        #expect(skipped[ReconciliationPass.SkipReason.unknownEventType("renamed")] == 1)
    }

    @Test("A deletion event with no fact entry at all defaults to unknown, and is skipped")
    func missingFactEntryDefaultsToUnknown() {
        let event = HevyWorkoutEvent.deleted(id: "absent", deletedAt: nil)
        let (revisions, skipped) = ReconciliationPass.classify(events: [event], facts: [:])
        #expect(revisions.isEmpty)
        #expect(skipped[ReconciliationPass.SkipReason.unknownDeletion] == 1)
    }
}

@Suite("Workout reconciliation service")
struct WorkoutReconciliationServiceTests {
    private actor Probe {
        struct Finished: Error {}
        struct HevyFailure: Error {}
        struct StoreFailure: Error {}

        private(set) var sleepDurations: [Duration] = []
        private(set) var fetchCalls: [(since: Date, page: Int, pageSize: Int)] = []
        private(set) var cursorReads = 0
        private(set) var recordedRevisions: [[WorkoutRevision]] = []
        private(set) var advancedCursors: [(since: Date, lastPassAt: Date)] = []

        var pages: [HevyPage<HevyWorkoutEvent>] = []
        var failFetchOnCall: Int?
        var fetchFailure: Error = HevyFailure()
        var storedFacts: [String: ScoringFact] = [:]
        var storedCursor: ReconciliationCursor?
        var scoringFactsFailure: Error?
        var recordFailure: Error?
        var advanceCursorFailure: Error?
        let permittedSleeps: Int

        init(permittedSleeps: Int = 1) {
            self.permittedSleeps = permittedSleeps
        }

        func sleep(for duration: Duration) throws {
            sleepDurations.append(duration)
            if sleepDurations.count > permittedSleeps {
                throw Finished()
            }
        }

        func fetch(since: Date, page: Int, pageSize: Int) throws -> HevyPage<HevyWorkoutEvent> {
            fetchCalls.append((since, page, pageSize))
            if let failFetchOnCall, fetchCalls.count == failFetchOnCall {
                throw fetchFailure
            }
            guard page - 1 < pages.count else {
                return HevyPage(page: page, pageCount: page, items: [])
            }
            return pages[page - 1]
        }

        func cursor() -> ReconciliationCursor? {
            cursorReads += 1
            return storedCursor
        }

        func scoringFacts(_ ids: [String]) throws -> [String: ScoringFact] {
            if let scoringFactsFailure { throw scoringFactsFailure }
            return storedFacts
        }

        func record(_ revisions: [WorkoutRevision]) throws {
            if let recordFailure { throw recordFailure }
            recordedRevisions.append(revisions)
        }

        func advanceCursor(since: Date, lastPassAt: Date) throws {
            if let advanceCursorFailure { throw advanceCursorFailure }
            advancedCursors.append((since, lastPassAt))
            storedCursor = ReconciliationCursor(since: since, lastPassAt: lastPassAt)
        }

        func setPages(_ pages: [HevyPage<HevyWorkoutEvent>]) {
            self.pages = pages
        }

        func setFailFetchOnCall(_ call: Int) {
            self.failFetchOnCall = call
        }

        func setFetchFailure(_ error: Error) {
            self.fetchFailure = error
        }

        func setStoredFacts(_ facts: [String: ScoringFact]) {
            self.storedFacts = facts
        }

        func setScoringFactsFailure(_ error: Error) {
            self.scoringFactsFailure = error
        }

        func setRecordFailure(_ error: Error) {
            self.recordFailure = error
        }

        func setAdvanceCursorFailure(_ error: Error) {
            self.advanceCursorFailure = error
        }
    }

    private struct RecordingStore: ReconciliationStore {
        let probe: Probe

        func cursor(for user: UserID) async throws -> ReconciliationCursor? {
            await probe.cursor()
        }

        func scoringFacts(workoutIDs: [String], for user: UserID) async throws -> [String: ScoringFact] {
            try await probe.scoringFacts(workoutIDs)
        }

        func record(_ revisions: [WorkoutRevision], observedAt: Date, for user: UserID) async throws {
            try await probe.record(revisions)
        }

        func advanceCursor(to since: Date, lastPassAt: Date, for user: UserID) async throws {
            try await probe.advanceCursor(since: since, lastPassAt: lastPassAt)
        }

        func list(for user: UserID) async throws -> ReconciliationPayload {
            ReconciliationPayload(lastPassAt: nil, since: nil, revisions: [])
        }
    }

    private func makeService(
        probe: Probe,
        constants: ReconciliationConstants = .default,
        now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 2_000_000) },
        logger: Logger = Logger(label: "test.reconciliation")
    ) -> WorkoutReconciliationService {
        WorkoutReconciliationService(
            store: RecordingStore(probe: probe),
            user: .owner,
            fetchEvents: { since, page, pageSize in
                try await probe.fetch(since: since, page: page, pageSize: pageSize)
            },
            interval: .seconds(60),
            constants: constants,
            now: now,
            sleep: { try await probe.sleep(for: $0) },
            logger: logger
        )
    }

    /// A `LogHandler` a test can inspect afterwards, so a fix that changes
    /// which message is logged (or whether one is logged at all) can be
    /// pinned without a real logging backend. Thread-safe: `log` is called
    /// synchronously from whatever task is running the service.
    private final class LogRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _messages: [String] = []

        func record(_ message: String) {
            lock.lock()
            defer { lock.unlock() }
            _messages.append(message)
        }

        var messages: [String] {
            lock.lock()
            defer { lock.unlock() }
            return _messages
        }
    }

    private struct CapturingLogHandler: LogHandler {
        let recorder: LogRecorder
        var metadata: Logger.Metadata = [:]
        var logLevel: Logger.Level = .trace

        subscript(metadataKey key: String) -> Logger.Metadata.Value? {
            get { metadata[key] }
            set { metadata[key] = newValue }
        }

        func log(
            level: Logger.Level,
            message: Logger.Message,
            metadata: Logger.Metadata?,
            source: String,
            file: String,
            function: String,
            line: UInt
        ) {
            recorder.record(([message.description] + (metadata ?? [:]).map { "\($0)=\($1)" }).joined(separator: " "))
        }
    }

    private func makeCapturingLogger(_ recorder: LogRecorder) -> Logger {
        Logger(label: "test.reconciliation.capturing") { _ in CapturingLogHandler(recorder: recorder) }
    }

    @Test("A pass runs immediately at start-up, before the first sleep")
    func firstPassRunsImmediately() async {
        let probe = Probe(permittedSleeps: 1)
        let service = makeService(probe: probe)

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.cursorReads == 2)
        #expect(await probe.sleepDurations == [.seconds(60), .seconds(60)])
    }

    @Test("Paging stops once page reaches pageCount")
    func pagingStopsAtPageCount() async {
        let probe = Probe(permittedSleeps: 0)
        await probe.setPages([
            HevyPage(page: 1, pageCount: 3, items: []),
            HevyPage(page: 2, pageCount: 3, items: []),
            HevyPage(page: 3, pageCount: 3, items: [])
        ])
        let service = makeService(probe: probe)

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.fetchCalls.map(\.page) == [1, 2, 3])
    }

    @Test("Paging stops at the maximum-pages cap even when more pages remain, and the cursor is held")
    func pagingStopsAtCap() async {
        let probe = Probe(permittedSleeps: 0)
        await probe.setPages((1...5).map { HevyPage(page: $0, pageCount: 10, items: []) })
        let constants = ReconciliationConstants(maximumPagesPerPass: 3)
        let service = makeService(probe: probe, constants: constants)

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.fetchCalls.map(\.page) == [1, 2, 3])
        // H1/H2: a pass stopped by the cap must not advance the cursor at
        // all — advancing to whatever was read would skip the unread pages
        // forever, since the next pass starts from wherever the cursor
        // lands. It is held exactly where it was so the next pass re-reads
        // the same window.
        #expect(await probe.advancedCursors.isEmpty)
    }

    @Test("The page cap defaults to 200 — 2,000 events at Hevy's page size")
    func defaultPageCapIs200() {
        #expect(ReconciliationConstants.default.maximumPagesPerPass == 200)
    }

    @Test("A Hevy fetch error ends the pass without moving the cursor, and the service stays alive")
    func hevyErrorLeavesCursorAlone() async {
        let probe = Probe(permittedSleeps: 0)
        await probe.setFailFetchOnCall(1)
        let service = makeService(probe: probe)

        // The service reaches its own `sleep` seam (whose probe throws
        // `Finished`, never the Hevy failure itself) rather than rethrowing
        // the Hevy error out of `run()` — proof the fetch failure was caught
        // and logged inside the pass, not left to crash the service.
        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.advancedCursors.isEmpty)
        #expect(await probe.recordedRevisions.isEmpty)
    }

    /// The real client, because it is what reads the answer, against a
    /// stand-in for Hevy on this machine.
    @Test("An events page that cannot be read ends the pass and holds the cursor; an empty one completes it", arguments: [
        (#"{"page":1,"page_count":1,"events":[]}"#, 1),
        (#"{"page":1,"page_count":1,"events":[{"type":"updated","workout":{"id":"w","title":"private","description":7}}]}"#, 0)
    ])
    func unreadableEventsHoldTheCursor(answer: String, completedPasses: Int) async throws {
        let router = Router()
        router.get("/v1/workouts/events") { _, _ in answer }
        let (ports, listening) = AsyncStream.makeStream(of: Int.self)
        let hevy = ServiceGroup(
            services: [Application(
                router: router,
                configuration: .init(address: .hostname("127.0.0.1", port: 0)),
                onServerRunning: { listening.yield($0.localAddress?.port ?? 0) }
            )],
            logger: Logger(label: "test.hevy")
        )
        let probe = Probe(permittedSleeps: 0)
        let recorder = LogRecorder()
        let logger = makeCapturingLogger(recorder)

        try await withThrowingTaskGroup(of: Void.self) { tasks in
            tasks.addTask {
                defer { listening.finish() }
                try await hevy.run()
            }
            for await port in ports {
                let client = HevyClient(
                    apiKey: "made-up", httpClient: .shared,
                    configuration: .init(baseURL: "http://127.0.0.1:\(port)", maxAttempts: 1)
                )
                await WorkoutReconciliationService(
                    store: RecordingStore(probe: probe), user: .owner,
                    fetchEvents: { try await client.workoutEvents(since: $0, page: $1, pageSize: $2) },
                    interval: .seconds(60), logger: logger
                ).runOnePass()
                await hevy.triggerGracefulShutdown()
            }
            try await tasks.waitForAll()
        }

        #expect(await probe.advancedCursors.count == completedPasses)
        let failed = recorder.messages.filter { $0.hasPrefix("Workout reconciliation pass ended on a Hevy error") }
        #expect(failed.count == 1 - completedPasses)
        // The error says which field, and never what a player wrote.
        #expect(failed.allSatisfy { $0.contains("description") && !$0.contains("private") })
    }

    @Test("A past Hevy timestamp advances the cursor to it, minus the overlap window")
    func pastTimestampAdvancesToItself() async {
        let probe = Probe(permittedSleeps: 0)
        let latest = "2026-01-05T00:00:00Z"
        // Well after every event date below, so neither is a future
        // timestamp relative to `instant` — the ordinary case.
        let instant = Date(timeIntervalSince1970: 2_000_000_000)
        await probe.setPages([
            HevyPage(
                page: 1,
                pageCount: 1,
                items: [
                    .updated(HevyWorkout(id: "w1", updatedAt: "2026-01-01T00:00:00Z")),
                    .deleted(id: "w2", deletedAt: latest)
                ]
            )
        ])
        let constants = ReconciliationConstants(cursorOverlapSeconds: 60)
        let service = makeService(probe: probe, constants: constants, now: { instant })

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        let advanced = await probe.advancedCursors
        #expect(advanced.count == 1)
        let expected = HevyTimestamp.parse(latest)!.addingTimeInterval(-60)
        #expect(advanced[0].since == expected)
    }

    @Test("A far-future Hevy timestamp cannot jump the cursor past now — the feed's order is not assumed")
    func futureTimestampClampsToNow() async {
        let probe = Probe(permittedSleeps: 0)
        // `instant` is 1970-01-24: every event date below is, numerically,
        // "in the future" relative to it. The old max-of-timestamps rule
        // would jump the cursor to 2026; the ordering-independent rule must
        // clamp to `instant` instead.
        let instant = Date(timeIntervalSince1970: 2_000_000)
        await probe.setPages([
            HevyPage(
                page: 1,
                pageCount: 1,
                items: [
                    .updated(HevyWorkout(id: "w1", updatedAt: "2026-01-01T00:00:00Z")),
                    .deleted(id: "w2", deletedAt: "2026-01-05T00:00:00Z")
                ]
            )
        ])
        let constants = ReconciliationConstants(cursorOverlapSeconds: 60)
        let service = makeService(probe: probe, constants: constants, now: { instant })

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        let advanced = await probe.advancedCursors
        #expect(advanced.count == 1)
        #expect(advanced[0].since == instant.addingTimeInterval(-60))
    }

    @Test("An exhausted pass whose events carry no parseable timestamp advances to now")
    func unparseableTimestampsAdvanceToNow() async {
        let probe = Probe(permittedSleeps: 0)
        let instant = Date(timeIntervalSince1970: 5_000_000)
        await probe.setPages([
            HevyPage(
                page: 1,
                pageCount: 1,
                items: [.updated(HevyWorkout(id: "w1", updatedAt: "not-a-date"))]
            )
        ])
        let constants = ReconciliationConstants(cursorOverlapSeconds: 60)
        let service = makeService(probe: probe, constants: constants, now: { instant })

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        let advanced = await probe.advancedCursors
        #expect(advanced.count == 1)
        #expect(advanced[0].since == instant.addingTimeInterval(-60))
    }

    @Test("An empty pass advances the cursor to now, minus the overlap window")
    func emptyPassAdvancesToNow() async {
        let probe = Probe(permittedSleeps: 0)
        let instant = Date(timeIntervalSince1970: 5_000_000)
        let constants = ReconciliationConstants(cursorOverlapSeconds: 60)
        let service = makeService(probe: probe, constants: constants, now: { instant })

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        let advanced = await probe.advancedCursors
        #expect(advanced.count == 1)
        #expect(advanced[0].since == instant.addingTimeInterval(-60))
        #expect(advanced[0].lastPassAt == instant)
    }

    @Test("Cancellation stops the service cleanly")
    func cancellationStopsCleanly() async throws {
        let cancellationProbe = CancellationProbe()
        let store = RecordingStore(probe: Probe())
        let service = WorkoutReconciliationService(
            store: store,
            user: .owner,
            fetchEvents: { _, page, _ in HevyPage(page: page, pageCount: page, items: []) },
            interval: .seconds(300),
            now: { Date(timeIntervalSince1970: 2_000_000) },
            sleep: { duration in try await cancellationProbe.sleep(for: duration) }
        )
        let task = Task { try await service.run() }

        await cancellationProbe.waitUntilSleeping()
        task.cancel()

        do {
            try await task.value
        } catch {
            Issue.record("Cancellation should stop the service cleanly: \(error)")
        }
    }

    @Test("Cancellation during the Hevy fetch is not logged as a Hevy failure")
    func cancellationDuringFetchIsNotLoggedAsHevyFailure() async {
        let probe = Probe(permittedSleeps: 0)
        await probe.setFailFetchOnCall(1)
        await probe.setFetchFailure(CancellationError())
        let recorder = LogRecorder()
        let service = makeService(probe: probe, logger: makeCapturingLogger(recorder))

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(!recorder.messages.contains { $0.contains("ended on a Hevy error") })
    }

    @Test("Cancellation while recording is not logged as a ledger fault")
    func cancellationDuringRecordIsNotLoggedAsLedgerFault() async {
        let probe = Probe(permittedSleeps: 0)
        await probe.setPages([
            HevyPage(
                page: 1, pageCount: 1,
                items: [.updated(HevyWorkout(id: "w1", updatedAt: "2026-01-01T00:00:00Z"))]
            )
        ])
        await probe.setRecordFailure(CancellationError())
        let recorder = LogRecorder()
        let service = makeService(probe: probe, logger: makeCapturingLogger(recorder))

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(!recorder.messages.contains { $0.contains("Could not record workout reconciliation results") })
    }

    @Test("The reconciliation page size constant reaches the fetch closure")
    func pageSizeReachesFetch() async {
        let probe = Probe(permittedSleeps: 0)
        let constants = ReconciliationConstants(pageSize: 7)
        let service = makeService(probe: probe, constants: constants)

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.fetchCalls.map(\.pageSize) == [7])
    }

    @Test("The first pass, with no stored cursor, starts from now minus the initial lookback")
    func firstPassUsesInitialLookback() async {
        let probe = Probe(permittedSleeps: 0)
        let instant = Date(timeIntervalSince1970: 10_000_000)
        let constants = ReconciliationConstants(initialLookbackSeconds: 3_600)
        let service = makeService(probe: probe, constants: constants, now: { instant })

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        let calls = await probe.fetchCalls
        #expect(calls.count == 1)
        #expect(calls[0].since == instant.addingTimeInterval(-3_600))
    }

    @Test("A scoringFacts failure never stops the service and leaves the cursor untouched")
    func scoringFactsFailureLeavesCursorUntouched() async {
        let probe = Probe(permittedSleeps: 0)
        await probe.setPages([
            HevyPage(
                page: 1, pageCount: 1,
                items: [.updated(HevyWorkout(id: "w1", updatedAt: "2026-01-01T00:00:00Z"))]
            )
        ])
        await probe.setScoringFactsFailure(Probe.StoreFailure())
        let service = makeService(probe: probe)

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.advancedCursors.isEmpty)
        #expect(await probe.recordedRevisions.isEmpty)
    }

    @Test("A record failure never stops the service and leaves the cursor untouched")
    func recordFailureLeavesCursorUntouched() async {
        let probe = Probe(permittedSleeps: 0)
        await probe.setPages([
            HevyPage(
                page: 1, pageCount: 1,
                items: [.updated(HevyWorkout(id: "w1", updatedAt: "2026-01-01T00:00:00Z"))]
            )
        ])
        await probe.setRecordFailure(Probe.StoreFailure())
        let service = makeService(probe: probe)

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.advancedCursors.isEmpty)
    }

    @Test("An advanceCursor failure never stops the service and leaves the cursor untouched")
    func advanceCursorFailureLeavesCursorUntouched() async {
        let probe = Probe(permittedSleeps: 0)
        await probe.setAdvanceCursorFailure(Probe.StoreFailure())
        let service = makeService(probe: probe)

        await #expect(throws: Probe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.advancedCursors.isEmpty)
        #expect(await probe.storedCursor == nil)
    }
}

private actor CancellationProbe {
    private var didEnterSleep = false
    private var entryWaiters: [CheckedContinuation<Void, Never>] = []

    func sleep(for duration: Duration) async throws {
        didEnterSleep = true
        let waiters = entryWaiters
        entryWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
        try await Task.sleep(for: duration)
    }

    func waitUntilSleeping() async {
        guard !didEnterSleep else { return }
        await withCheckedContinuation { continuation in
            entryWaiters.append(continuation)
        }
    }
}
