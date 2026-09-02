import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import FitnessXPServer

/// End-to-end over real HTTP, so the wiring the unit tests stub out — header
/// extraction, body collection, routing, status codes — is actually exercised.
@Suite("Webhook route")
struct WebhookRouteTests {

    private static let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let path = "/webhooks/hevy"

    private actor Recorder: WorkoutProcessor {
        private(set) var processed: [String] = []
        func process(workoutID: String) async throws { processed.append(workoutID) }
    }

    private struct UnavailableArchive: RawBodyArchive {
        struct Unavailable: Error {}
        func archive(_ entry: ArchivedBody) async throws { throw Unavailable() }
    }

    private func makeApplication(
        processor: any WorkoutProcessor,
        ledger: any IngestLedger = InMemoryIngestLedger(),
        archive: any RawBodyArchive = InMemoryRawBodyArchive()
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.secret),
            ledger: ledger,
            processor: processor,
            archive: archive,
            // Inline, so the assertion after the response sees finished work.
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: Self.path,
            xpStore: InMemorySkillXPStore(),
            readAPIKey: "test-read-key-at-least-32-characters"
        ))
    }

    @Test("A signed delivery is accepted and processed")
    func acceptsSignedDelivery() async throws {
        let processor = Recorder()
        try await makeApplication(processor: processor).test(.router) { client in
            try await client.execute(
                uri: Self.path,
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"workoutId":"w1"}"#)
            ) { response in
                #expect(response.status == .ok)
            }
        }
        #expect(await processor.processed == ["w1"])
    }

    @Test("An unsigned delivery gets 401 and is not processed")
    func rejectsUnsignedDelivery() async throws {
        let processor = Recorder()
        try await makeApplication(processor: processor).test(.router) { client in
            try await client.execute(
                uri: Self.path,
                method: .post,
                body: ByteBuffer(string: #"{"workoutId":"w1"}"#)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await processor.processed.isEmpty)
    }

    @Test("A forged authorization header gets 401")
    func rejectsForgedHeader() async throws {
        let processor = Recorder()
        try await makeApplication(processor: processor).test(.router) { client in
            try await client.execute(
                uri: Self.path,
                method: .post,
                headers: [.authorization: "Bearer wrong-value-of-the-same-sort-of-length"],
                body: ByteBuffer(string: #"{"workoutId":"w1"}"#)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await processor.processed.isEmpty)
    }

    @Test("A retry of the same workout is answered 200 but processed once")
    func retryIsIdempotentOverHTTP() async throws {
        let processor = Recorder()
        try await makeApplication(processor: processor).test(.router) { client in
            for _ in 0..<3 {
                try await client.execute(
                    uri: Self.path,
                    method: .post,
                    headers: [.authorization: Self.secret],
                    body: ByteBuffer(string: #"{"workoutId":"w1"}"#)
                ) { response in
                    #expect(response.status == .ok, "Every retry must still be acknowledged")
                }
            }
        }
        #expect(await processor.processed == ["w1"])
    }

    @Test("An unreadable body is answered 200 and archived")
    func unparseableBodyArchived() async throws {
        let processor = Recorder()
        let archive = InMemoryRawBodyArchive()
        try await makeApplication(processor: processor, archive: archive).test(.router) { client in
            try await client.execute(
                uri: Self.path,
                method: .post,
                headers: [.authorization: Self.secret],
                body: ByteBuffer(string: "not json")
            ) { response in
                #expect(response.status == .ok)
            }
        }
        #expect(await processor.processed.isEmpty)
        #expect(await archive.entries.count == 1)
    }

    @Test("An unreadable body gets 503 when it cannot be archived")
    func unparseableBodyArchiveFailure() async throws {
        let processor = Recorder()
        try await makeApplication(
            processor: processor,
            archive: UnavailableArchive()
        ).test(.router) { client in
            try await client.execute(
                uri: Self.path,
                method: .post,
                headers: [.authorization: Self.secret],
                body: ByteBuffer(string: "not json")
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
        #expect(await processor.processed.isEmpty)
    }

    @Test("An oversized body is refused before it is buffered")
    func oversizedBodyRefused() async throws {
        // The endpoint is public, so the cap is what stops an unauthenticated
        // caller making the process buffer whatever it likes.
        let processor = Recorder()
        let oversized = String(repeating: "a", count: WebhookRouter.maximumBodyBytes + 1)
        try await makeApplication(processor: processor).test(.router) { client in
            try await client.execute(
                uri: Self.path,
                method: .post,
                headers: [.authorization: Self.secret],
                body: ByteBuffer(string: oversized)
            ) { response in
                #expect(response.status == .contentTooLarge)
            }
        }
        #expect(await processor.processed.isEmpty)
    }

    @Test("The health check does not require authentication")
    func healthCheckIsOpen() async throws {
        // It reports liveness only. A health check that also pinged Hevy would
        // take the receiver out of rotation during a Hevy outage, which is the
        // opposite of what should happen.
        try await makeApplication(processor: Recorder()).test(.router) { client in
            try await client.execute(uri: "/health", method: .get) { response in
                #expect(response.status == .ok)
            }
        }
    }

    @Test("The webhook path is not served on other routes")
    func unknownRouteIs404() async throws {
        try await makeApplication(processor: Recorder()).test(.router) { client in
            try await client.execute(
                uri: "/webhooks/somethingelse",
                method: .post,
                headers: [.authorization: Self.secret],
                body: ByteBuffer(string: #"{"workoutId":"w1"}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
        }
    }
}
