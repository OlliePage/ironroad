import Foundation
import IronroadCore
import Logging
import Testing

@testable import IronroadServer

// MARK: - Doubles

/// Records what it was asked to process, and can be told to fail.
private actor RecordingProcessor: WorkoutProcessor {
    private(set) var processed: [String] = []
    private let failure: (any Error)?

    init(failure: (any Error)? = nil) {
        self.failure = failure
    }

    func process(workoutID: String) async throws {
        processed.append(workoutID)
        if let failure { throw failure }
    }
}

/// A ledger that cannot be reached. Stands in for the database being down.
private struct UnavailableLedger: IngestLedger {
    struct Unavailable: Error {}

    func claim(workoutID: String, staleAfter: TimeInterval) async throws -> Bool {
        throw Unavailable()
    }
    func recoverableWorkoutIDs() async throws -> [String] { throw Unavailable() }
    func claimFailedWorkoutIDs() async throws -> [String] { throw Unavailable() }
    func markCompleted(workoutID: String) async throws { throw Unavailable() }
    func markFailed(workoutID: String, error: String) async throws { throw Unavailable() }
    func status(workoutID: String) async throws -> IngestStatus? { throw Unavailable() }
}

private struct ProcessorFailure: Error, Equatable {
    let message: String
}

private struct UnavailableArchive: RawBodyArchive {
    struct Unavailable: Error {}

    func archive(_ entry: ArchivedBody) async throws {
        throw Unavailable()
    }
}

private let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

private func makeService(
    ledger: any IngestLedger,
    processor: any WorkoutProcessor,
    archive: any RawBodyArchive = InMemoryRawBodyArchive(),
    runner: any BackgroundRunner = ImmediateBackgroundRunner(),
    expectedHeader: String = secret,
    logger: Logger = Logger(label: "ironroad.ingest")
) -> WebhookIngestService {
    WebhookIngestService(
        authenticator: WebhookAuthenticator(expectedHeader: expectedHeader),
        ledger: ledger,
        processor: processor,
        archive: archive,
        runner: runner,
        logger: logger
    )
}

private func body(_ workoutID: String) -> Data {
    Data(#"{"workoutId":"\#(workoutID)"}"#.utf8)
}

// MARK: - Tests

@Suite("Webhook ingest service")
struct WebhookIngestServiceTests {

    @Test("A valid delivery is claimed and processed")
    func happyPath() async throws {
        let ledger = InMemoryIngestLedger()
        let processor = RecordingProcessor()
        let service = makeService(ledger: ledger, processor: processor)

        let outcome = await service.receive(authorizationHeader: secret, body: body("w1"))

        #expect(outcome == .accepted(workoutID: "w1"))
        #expect(await processor.processed == ["w1"])
        #expect(await ledger.status(workoutID: "w1") != nil)
        if case .completed = await ledger.status(workoutID: "w1") {} else {
            Issue.record("Expected the workout to be marked completed")
        }
    }

    @Test("A missing authorization header is rejected and nothing is processed")
    func missingHeader() async throws {
        let processor = RecordingProcessor()
        let service = makeService(ledger: InMemoryIngestLedger(), processor: processor)

        let outcome = await service.receive(authorizationHeader: nil, body: body("w1"))

        #expect(outcome == .rejected(.missing))
        #expect(await processor.processed.isEmpty)
        #expect(outcome.isAcknowledged == false, "Hevy must not be told this succeeded")
    }

    @Test("A wrong authorization header is rejected")
    func wrongHeader() async throws {
        let processor = RecordingProcessor()
        let service = makeService(ledger: InMemoryIngestLedger(), processor: processor)

        let outcome = await service.receive(
            authorizationHeader: "Bearer not-the-configured-secret-value-here",
            body: body("w1")
        )

        #expect(outcome == .rejected(.mismatch))
        #expect(await processor.processed.isEmpty)
    }

    @Test("Authentication is checked before the body is even parsed")
    func authenticationPrecedesParsing() async throws {
        // Ordering matters: the endpoint is public and XP is append-only, so
        // an unauthenticated caller must not be able to reach the parser, the
        // ledger, or the archive at all.
        let archive = InMemoryRawBodyArchive()
        let service = makeService(
            ledger: InMemoryIngestLedger(),
            processor: RecordingProcessor(),
            archive: archive
        )

        let outcome = await service.receive(
            authorizationHeader: nil,
            body: Data("total nonsense".utf8)
        )

        #expect(outcome == .rejected(.missing))
        #expect(await archive.entries.isEmpty,
                "An unauthenticated body must never be written to the archive")
    }

    @Test("An unparseable body is archived and acknowledged")
    func unparseableBodyIsArchived() async throws {
        // Acknowledged deliberately. Hevy would otherwise resend a shape the
        // server has already proved it cannot read; the archive is what makes
        // the session recoverable instead.
        let archive = InMemoryRawBodyArchive()
        let processor = RecordingProcessor()
        let service = makeService(
            ledger: InMemoryIngestLedger(),
            processor: processor,
            archive: archive
        )

        let outcome = await service.receive(
            authorizationHeader: secret,
            body: Data(#"{"sessionRef":"abc"}"#.utf8)
        )

        guard case .unparseable = outcome else {
            Issue.record("Expected .unparseable, got \(outcome)")
            return
        }
        #expect(outcome.isAcknowledged)
        #expect(await processor.processed.isEmpty)

        let entries = await archive.entries
        #expect(entries.count == 1)
        #expect(entries.first?.bodyText == #"{"sessionRef":"abc"}"#)
    }

    @Test("The archive never records the shared secret")
    func archiveRedactsAuthorization() async throws {
        // The archive is written to disk. The authorization header is the only
        // thing standing between a public endpoint and forged, permanent XP.
        let archive = InMemoryRawBodyArchive()
        let service = makeService(
            ledger: InMemoryIngestLedger(),
            processor: RecordingProcessor(),
            archive: archive
        )

        _ = await service.receive(
            authorizationHeader: secret,
            body: Data("not json".utf8),
            headers: [
                (name: "Authorization", value: secret),
                (name: "Content-Type", value: "application/json"),
                (name: "X-Hevy-Signature", value: "should-not-be-kept")
            ]
        )

        let headers = try #require(await archive.entries.first?.headers)
        #expect(headers == ["content-type": "application/json"])
        #expect(!headers.values.contains(where: { $0.contains("6f2a9c31") }))
    }

    @Test("An archive failure is loud and asks Hevy to retry")
    func archiveFailureAsksForRetry() async throws {
        let ledger = InMemoryIngestLedger()
        let processor = RecordingProcessor()
        let service = makeService(
            ledger: ledger,
            processor: processor,
            archive: UnavailableArchive()
        )

        let outcome = await service.receive(
            authorizationHeader: secret,
            body: Data("not json".utf8)
        )

        guard case .archiveUnavailable = outcome else {
            Issue.record("Expected .archiveUnavailable, got \(outcome)")
            return
        }
        #expect(outcome.isAcknowledged == false)
        #expect(await processor.processed.isEmpty)
        #expect(await ledger.status(workoutID: "w1") == nil)
    }

    @Test("The file archive propagates filesystem failures")
    func fileArchivePropagatesFilesystemFailure() async throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try Data("not a directory".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let archive = FileRawBodyArchive(directory: fileURL)
        do {
            try await archive.archive(ArchivedBody(
                receivedAt: Date(timeIntervalSince1970: 0),
                reason: "unparseable",
                body: Data("body".utf8),
                headers: [:]
            ))
            Issue.record("Expected a filesystem error")
        } catch {
            // Expected: a regular file cannot be used as the archive directory.
        }
    }

    @Test("A retry of a completed workout does not process it twice")
    func duplicateDeliveryIsIgnored() async throws {
        // Hevy resends when it does not see a 200 within five seconds, so this
        // is routine. Processing twice would award XP twice, and append-only
        // XP cannot be corrected afterwards.
        let ledger = InMemoryIngestLedger()
        let processor = RecordingProcessor()
        let service = makeService(ledger: ledger, processor: processor)

        let first = await service.receive(authorizationHeader: secret, body: body("w1"))
        let second = await service.receive(authorizationHeader: secret, body: body("w1"))

        #expect(first == .accepted(workoutID: "w1"))
        #expect(second == .duplicate(workoutID: "w1"))
        #expect(await processor.processed == ["w1"])
        #expect(second.isAcknowledged, "A duplicate is still a success from Hevy's side")
    }

    @Test("A failed workout is marked failed and can be retried")
    func failureIsRecordedAndReclaimable() async throws {
        let ledger = InMemoryIngestLedger()
        let processor = RecordingProcessor(failure: ProcessorFailure(message: "Hevy 503"))
        let service = makeService(ledger: ledger, processor: processor)

        let outcome = await service.receive(authorizationHeader: secret, body: body("w1"))

        // The receiver still acknowledges: the delivery was understood and
        // claimed. The failure is recorded for the loud-failure surface.
        #expect(outcome == .accepted(workoutID: "w1"))
        guard case .failed(_, let error) = await ledger.status(workoutID: "w1") else {
            Issue.record("Expected the workout to be marked failed")
            return
        }
        #expect(error.contains("Hevy 503"))

        let failures = await ledger.failures()
        #expect(failures.map(\.workoutID) == ["w1"])

        // A transient Hevy fault is exactly what should succeed on retry.
        #expect(try await ledger.claim(workoutID: "w1") == true)
    }

    @Test("An unreachable ledger is not acknowledged, so Hevy retries")
    func ledgerUnavailableAsksForRetry() async throws {
        // Without the ledger there is no idempotency guarantee, so answering
        // 200 would risk either losing the session or double-scoring it later.
        let processor = RecordingProcessor()
        let service = makeService(ledger: UnavailableLedger(), processor: processor)

        let outcome = await service.receive(authorizationHeader: secret, body: body("w1"))

        guard case .ledgerUnavailable = outcome else {
            Issue.record("Expected .ledgerUnavailable, got \(outcome)")
            return
        }
        #expect(outcome.isAcknowledged == false)
        #expect(await processor.processed.isEmpty)
    }

    @Test("Distinct workouts are all processed")
    func distinctWorkouts() async throws {
        let processor = RecordingProcessor()
        let service = makeService(ledger: InMemoryIngestLedger(), processor: processor)

        _ = await service.receive(authorizationHeader: secret, body: body("w1"))
        _ = await service.receive(authorizationHeader: secret, body: body("w2"))

        #expect(await processor.processed == ["w1", "w2"])
    }

    @Test("Startup recovery reclaims failed and in-flight work deterministically")
    func startupRecovery() async throws {
        let clock = ReceiverClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = InMemoryIngestLedger(now: { clock.value })
        _ = try await ledger.claim(workoutID: "in-flight")
        clock.value = Date(timeIntervalSince1970: 2_000)
        _ = try await ledger.claim(workoutID: "failed")
        await ledger.markFailed(workoutID: "failed", error: "Hevy 503")
        clock.value = Date(timeIntervalSince1970: 3_000)
        _ = try await ledger.claim(workoutID: "completed")
        await ledger.markCompleted(workoutID: "completed")

        let processor = RecordingProcessor()
        let service = makeService(ledger: ledger, processor: processor)

        let recovered = try await service.recoverPendingWorkouts()

        #expect(recovered == ["in-flight", "failed"])
        #expect(await processor.processed == recovered)
        if case .completed = await ledger.status(workoutID: "failed") {} else {
            Issue.record("Expected the failed workout to complete during recovery")
        }
        if case .completed = await ledger.status(workoutID: "in-flight") {} else {
            Issue.record("Expected the in-flight workout to complete during recovery")
        }
        #expect(await processor.processed.contains("completed") == false)
    }

    @Test("Periodic recovery retries failed work without reclaiming in-flight work")
    func periodicRecoveryRetriesFailedOnly() async throws {
        let clock = ReceiverClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = InMemoryIngestLedger(now: { clock.value })
        _ = try await ledger.claim(workoutID: "active")
        _ = try await ledger.claim(workoutID: "failed")
        await ledger.markFailed(workoutID: "failed", error: "Hevy 503")
        clock.value = Date(timeIntervalSince1970: 100_000)

        let processor = RecordingProcessor()
        let service = makeService(ledger: ledger, processor: processor)

        let retried = try await service.retryFailedWorkouts()

        #expect(retried == ["failed"])
        #expect(await processor.processed == ["failed"])
        if case .inFlight = await ledger.status(workoutID: "active") {} else {
            Issue.record("Periodic recovery must leave active work in flight")
        }
        if case .completed = await ledger.status(workoutID: "failed") {} else {
            Issue.record("Expected the failed workout to complete on retry")
        }
    }

    @Test("A stale list of saved lifts cannot take over an active claim or pay a completed lift again")
    func staleUnclaimedLifts() async throws {
        let clock = ReceiverClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = InMemoryIngestLedger(now: { clock.value })
        let processor = RecordingProcessor()
        let service = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: secret), ledger: ledger, processor: processor,
            archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner(),
            unclaimedLifts: { ["ironroad-active", "ironroad-done", "ironroad-new"] })
        _ = await ledger.claim(workoutID: "ironroad-active", staleAfter: 0)
        _ = await ledger.claim(workoutID: "ironroad-done", staleAfter: 0)
        await ledger.markCompleted(workoutID: "ironroad-done")
        clock.value = Date(timeIntervalSince1970: 100_000)

        _ = try await service.retryFailedWorkouts()
        _ = try await service.retryLogged()
        #expect(await processor.processed == ["ironroad-new"])
        #expect(await ledger.status(workoutID: "ironroad-active") == .inFlight(since: Date(timeIntervalSince1970: 1_000)))
    }

    @Test("A workout that waits for its player's weight is told of once, and every later try is quiet")
    func waitsForWeight() async throws {
        let logs = LogCapture(), ledger = InMemoryIngestLedger()
        let processor = RecordingProcessor(failure: WorkoutScoring.Error.bodyMassRequired)
        let service = makeService(ledger: ledger, processor: processor, logger: logs.logger)

        #expect(await service.submitLogged(workoutID: "ironroad-1") == .pending)
        #expect(try await service.retryLogged() == [])
        #expect(try await service.retryFailedWorkouts() == [])
        _ = try await service.recoverPendingWorkouts()

        #expect(await processor.processed.count == 4)
        #expect(await ledger.status(workoutID: "ironroad-1")?.waitsForWeight == true)
        #expect(logs.lines.count == 1 && logs.lines.allSatisfy { $0.hasPrefix("info: ") }, "\(logs.lines)")
    }

    @Test("Recovery repairs the ledger when the earned award already exists")
    func recoveryRepairsDuplicateAward() async throws {
        let ledger = InMemoryIngestLedger()
        _ = try await ledger.claim(workoutID: "w1")
        let processor = RecordingProcessor(
            failure: DuplicateXPAppend(workoutID: "w1", kind: .earned)
        )
        let service = makeService(ledger: ledger, processor: processor)

        #expect(try await service.recoverPendingWorkouts() == ["w1"])
        if case .completed = await ledger.status(workoutID: "w1") {} else {
            Issue.record("A matching persisted award should repair the ingest ledger")
        }
    }

    @Test("Recovery does not hide an unrelated duplicate award")
    func recoveryRejectsUnrelatedDuplicateAward() async throws {
        let ledger = InMemoryIngestLedger()
        _ = try await ledger.claim(workoutID: "w1")
        let processor = RecordingProcessor(
            failure: DuplicateXPAppend(workoutID: "other", kind: .earned)
        )
        let service = makeService(ledger: ledger, processor: processor)

        #expect(try await service.recoverPendingWorkouts() == ["w1"])
        guard case .failed(_, let error) = await ledger.status(workoutID: "w1") else {
            Issue.record("An unrelated duplicate must remain a visible failure")
            return
        }
        #expect(error.contains("other"))
    }

    @Test("Startup fails loudly when recovery state cannot be read")
    func startupRecoveryRequiresLedger() async {
        let service = makeService(
            ledger: UnavailableLedger(),
            processor: RecordingProcessor()
        )

        await #expect(throws: UnavailableLedger.Unavailable.self) {
            try await service.recoverPendingWorkouts()
        }
    }

    @Test("The production runner processes after the response and drains on shutdown")
    func detachedRunnerCompletesWork() async throws {
        // The ImmediateBackgroundRunner used elsewhere collapses the
        // asynchrony to keep assertions deterministic, which would hide a
        // broken production runner. This exercises the real one.
        let ledger = InMemoryIngestLedger()
        let processor = RecordingProcessor()
        let runner = DetachedBackgroundRunner()
        let service = makeService(ledger: ledger, processor: processor, runner: runner)

        let outcome = await service.receive(authorizationHeader: secret, body: body("w1"))
        #expect(outcome == .accepted(workoutID: "w1"))

        await runner.drain()

        #expect(await processor.processed == ["w1"])
        #expect(await runner.inFlightCount == 0)
    }
}

private final class ReceiverClock: @unchecked Sendable {
    var value: Date
    init(now: Date) { value = now }
}

@Suite("Webhook HTTP status mapping")
struct WebhookStatusTests {

    @Test("Understood deliveries acknowledge with 200")
    func acknowledged() {
        #expect(WebhookRouter.status(for: .accepted(workoutID: "w1")) == .ok)
        #expect(WebhookRouter.status(for: .duplicate(workoutID: "w1")) == .ok)
        #expect(WebhookRouter.status(for: .unparseable(reason: "x")) == .ok)
    }

    @Test("A bad secret is 401 and a broken ledger is 503")
    func notAcknowledged() {
        // 401 so a misconfigured secret is loud rather than silently accepted.
        #expect(WebhookRouter.status(for: .rejected(.missing)) == .unauthorized)
        #expect(WebhookRouter.status(for: .rejected(.mismatch)) == .unauthorized)
        #expect(WebhookRouter.status(for: .archiveUnavailable(reason: "x")) == .serviceUnavailable)
        #expect(WebhookRouter.status(for: .ledgerUnavailable(reason: "x")) == .serviceUnavailable)
    }
}
