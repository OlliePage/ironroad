import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Activity answer route")
struct ActivityAnswerRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_590_400) // 2026-09-05T06:40:00Z

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private static let defaultReceipt = ActivityAnswerReceiptPayload(
        recordID: "health-a", answer: .same, activityIDs: ["activity-hevy-w-4"], duplicate: false)

    private actor RecordingActivityAnswerStore: ActivityAnswerStore {
        private(set) var calls = 0
        var result: ActivityAnswerOutcome

        init(result: ActivityAnswerOutcome = .answered(ActivityAnswerRouteTests.defaultReceipt)) {
            self.result = result
        }

        func setResult(_ value: ActivityAnswerOutcome) { result = value }

        func answer(recordID: String, _ request: ActivityAnswerRequest, answeredAt: Date,
                    for user: UserID) async throws -> ActivityAnswerOutcome {
            calls += 1
            return result
        }
    }

    private func makeApplication(
        activityAnswers: (any ActivityAnswerStore)?,
        activityScoringEnabled: Bool,
        appWriteAPIKey: String? = writeKey
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: appWriteAPIKey,
            activityScoringEnabled: activityScoringEnabled,
            activityAnswers: activityAnswers,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String
            let reason: String?
        }
        let error: Detail
    }

    @Test("The route is unavailable while ACTIVITY_SCORING_ENABLED is off, and the store is never reached")
    func answerRouteIsUnavailableWhileTheFlagIsOff() async throws {
        let store = RecordingActivityAnswerStore()
        let app = makeApplication(activityAnswers: store, activityScoringEnabled: false)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/questions/health-a/answer", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: "{\"answer\":\"same\"}")) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "service_unavailable")
            }
        }
        #expect(await store.calls == 0)
    }

    @Test("A valid answer is recorded")
    func answerIsRecorded() async throws {
        let store = RecordingActivityAnswerStore()
        let app = makeApplication(activityAnswers: store, activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/questions/health-a/answer", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: "{\"answer\":\"same\"}")) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: ActivityAnswerReceiptPayload.self)
                #expect(receipt.recordID == "health-a")
                #expect(receipt.duplicate == false)
            }
        }
        #expect(await store.calls == 1)
    }

    @Test("An unknown record answers 404")
    func unknownRecordIs404() async throws {
        let store = RecordingActivityAnswerStore(result: .notFound)
        let app = makeApplication(activityAnswers: store, activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/questions/health-unknown/answer", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: "{\"answer\":\"same\"}")) { response in
                #expect(response.status == .notFound)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "activity_question_not_found")
            }
        }
    }

    @Test("The other answer, once one already stands, answers 409")
    func secondDifferentAnswerIs409() async throws {
        let store = RecordingActivityAnswerStore(result: .conflict)
        let app = makeApplication(activityAnswers: store, activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/questions/health-a/answer", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: "{\"answer\":\"separate\"}")) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "activity_answer_conflict")
            }
        }
    }

    @Test("An unknown top-level key is refused before the store is ever reached")
    func extraKeyIsRefused() async throws {
        let store = RecordingActivityAnswerStore()
        let app = makeApplication(activityAnswers: store, activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/questions/health-a/answer", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: "{\"answer\":\"same\",\"unexpectedField\":true}")) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "invalid_request")
            }
        }
        #expect(await store.calls == 0)
    }

    @Test("A repeated answer of the same kind is recorded as a duplicate")
    func repeatedSameAnswerIsDuplicate() async throws {
        let store = RecordingActivityAnswerStore(result: .duplicate(
            ActivityAnswerReceiptPayload(recordID: "health-a", answer: .same, activityIDs: ["activity-hevy-w-4"], duplicate: true)
        ))
        let app = makeApplication(activityAnswers: store, activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/questions/health-a/answer", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: "{\"answer\":\"same\"}")) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: ActivityAnswerReceiptPayload.self)
                #expect(receipt.duplicate)
            }
        }
    }
}
