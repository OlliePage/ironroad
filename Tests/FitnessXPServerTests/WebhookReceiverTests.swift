import Foundation
import Testing

@testable import FitnessXPServer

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
    func markCompleted(workoutID: String) async throws { throw Unavailable() }
    func markFailed(workoutID: String, error: String) async throws { throw Unavailable() }
    func status(workoutID: String) async throws -> IngestStatus? { throw Unavailable() }
}

private struct ProcessorFailure: Error, Equatable {
    let message: String
}

private let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

private func makeService(
    ledger: any IngestLedger,
    processor: any WorkoutProcessor,
    archive: any RawBodyArchive = InMemoryRawBodyArchive(),
    runner: any BackgroundRunner = ImmediateBackgroundRunner(),
    expectedHeader: String = secret
) -> WebhookIngestService {
    WebhookIngestService(
        authenticator: WebhookAuthenticator(expectedHeader: expectedHeader),
        ledger: ledger,
        processor: processor,
        archive: archive,
        runner: runner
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
        // 503 is the one case where a Hevy retry is genuinely wanted.
        #expect(WebhookRouter.status(for: .ledgerUnavailable(reason: "x")) == .serviceUnavailable)
    }
}
