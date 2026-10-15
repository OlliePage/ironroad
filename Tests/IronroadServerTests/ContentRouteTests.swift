import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Content publish route")
struct ContentRouteTests {
    private static let readKey = "read-key"
    private static let writeKey = "write-key"
    private static let publishKey = "publish-key"
    private static let instant = Date(timeIntervalSince1970: 1_788_590_400) // 2026-09-05T06:40:00Z

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String
            let reason: String?
            let problems: [String]?
        }
        let error: Detail
    }

    /// One diary, one `log_lift` task, one reward — the smallest document
    /// the checker accepts, mirroring `SQLiteContentStoreTests`' own
    /// `document()` helper (no real task id, diary or movement, per the
    /// plan's Global Constraints).
    private static func documentJSON(taskID: String = "gen.easy.a", rewardItem: String = "lamp_lesser") -> String {
        """
        {"schemaVersion":1,\
        "diaries":[{"id":"gen","position":1,"name":"Generic","motto":"Keep moving forward.","icon":"barbell"}],\
        "movements":[{"id":"press","types":"weight_reps","allOf":"press","anyTitle":false}],\
        "tasks":[{"id":"\(taskID)","diaryID":"gen","tier":"easy","position":1,\
        "text":"Log a working set of the press.","checkKind":"log_lift","movement":"press"}],\
        "rewards":[{"diaryID":"gen","tier":"easy","itemID":"\(rewardItem)","quantity":1}]}
        """
    }

    private actor ContentStoreStub: ContentStore {
        var error: Error?
        var receipt = ContentPublishReceipt(version: 1, diaries: 1, tasks: 1, added: ["gen.easy.a"], changed: [], removed: [])
        private(set) var published: [ContentDocument] = []

        func setError(_ value: Error?) { error = value }
        func setReceipt(_ value: ContentPublishReceipt) { receipt = value }

        func publish(_ document: ContentDocument, at date: Date) async throws -> ContentPublishReceipt {
            if let error { throw error }
            published.append(document)
            return receipt
        }
    }

    private func application(
        content: (any ContentStore)?, contentPublishAPIKey: String? = ContentRouteTests.publishKey,
        diaries: (any DiaryStore)? = nil
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
            processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhook", xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey, contentPublishAPIKey: contentPublishAPIKey, diaries: diaries,
            content: content, now: { Self.instant }))
    }

    /// The bare minimum `DiaryStore` for a test that only cares whether a
    /// credential is accepted, never what the store answers.
    private actor AlwaysAvailableDiaryStub: DiaryStore {
        func diaries(at date: Date, for user: UserID) async throws -> DiariesPayload {
            DiariesPayload(catalogueVersion: 0, evidenceSince: nil, diaries: [], notices: [])
        }
        func recordOutings(_ submission: DiaryOutingSubmission, at date: Date, for user: UserID) async throws -> DiaryOutingReceipt {
            DiaryOutingReceipt(recorded: 0, duplicates: 0, conflicts: [], newlyCompleted: [])
        }
        func acknowledge(_ request: DiaryAcknowledgement, at date: Date, for user: UserID) async throws -> DiaryAcknowledgementReceipt {
            DiaryAcknowledgementReceipt(acknowledged: 0)
        }
        func claimReward(diary: DiaryID, tier: DiaryTier, at date: Date, for user: UserID) async throws -> DiaryRewardClaimReceipt {
            DiaryRewardClaimReceipt(diary: diary, tier: tier, items: [], claimedAt: date, duplicate: false)
        }
        func strike(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload {
            DiariesPayload(catalogueVersion: 0, evidenceSince: nil, diaries: [], notices: [])
        }
        func restore(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload {
            DiariesPayload(catalogueVersion: 0, evidenceSince: nil, diaries: [], notices: [])
        }
    }

    @Test("A valid publish answers 200 with the store's receipt")
    func validPublishAnswers200() async throws {
        let store = ContentStoreStub()
        try await application(content: store).test(.router) { client in
            try await client.execute(
                uri: "/content", method: .post,
                headers: [.authorization: Self.publishKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.documentJSON())
            ) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: ContentPublishReceipt.self)
                #expect(receipt.version == 1)
                #expect(receipt.added == ["gen.easy.a"])
            }
        }
        #expect(await store.published.count == 1)
        #expect(await store.published.first?.tasks.first?.id == "gen.easy.a")
    }

    @Test("The body the real publish encoding produces for a document with attribution and items is accepted")
    func publishEncodingIsAccepted() async throws {
        var document = try APIJSONCoding.decode(ContentDocument.self, from: Data(Self.documentJSON().utf8))
        document.items = [ItemRow(id: "ale", position: 10, name: "Ale", kind: "food", sellPrice: 7, assetName: "ale")]
        document.attribution = [ExerciseAttributionRow(
            templateID: "T1", title: "Bench", movementKey: "bench-press", basis: "direct", confidence: "high")]
        let body = try document.publishJSON()

        let store = ContentStoreStub()
        try await application(content: store).test(.router) { client in
            try await client.execute(
                uri: "/content", method: .post,
                headers: [.authorization: Self.publishKey, .contentType: "application/json"],
                body: ByteBuffer(data: body)
            ) { response in
                #expect(response.status == .ok)
            }
        }
        #expect(await store.published.first?.tasks.first?.id == "gen.easy.a")
    }

    @Test("The read and app-write keys are the wrong scope for /content, as is no key at all")
    func wrongScopesAnswer401() async throws {
        let store = ContentStoreStub()
        try await application(content: store).test(.router) { client in
            for key in [Self.readKey, Self.writeKey] {
                try await client.execute(
                    uri: "/content", method: .post,
                    headers: [.authorization: key, .contentType: "application/json"],
                    body: ByteBuffer(string: Self.documentJSON())
                ) { response in
                    #expect(response.status == .unauthorized, Comment(rawValue: key))
                }
            }
            try await client.execute(
                uri: "/content", method: .post,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: Self.documentJSON())
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.published.isEmpty)
    }

    @Test("The publishing key gets 401 on the diary write routes")
    func publishKeyIsWrongScopeForDiaryRoutes() async throws {
        try await application(content: ContentStoreStub(), diaries: AlwaysAvailableDiaryStub()).test(.router) { client in
            try await client.execute(
                uri: "/diaries/tasks/x/strike", method: .post,
                headers: [.authorization: Self.publishKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("No publishing key configured answers 503 content_publishing_unavailable, key withheld")
    func noKeyConfiguredAnswers503() async throws {
        let store = ContentStoreStub()
        try await application(content: store, contentPublishAPIKey: nil).test(.router) { client in
            try await client.execute(
                uri: "/content", method: .post,
                headers: [.authorization: Self.publishKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.documentJSON())
            ) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "content_publishing_unavailable")
            }
        }
        #expect(await store.published.isEmpty)
    }

    @Test("No content store wired answers 503 content_publishing_unavailable even with a key configured")
    func noStoreWiredAnswers503() async throws {
        try await application(content: nil).test(.router) { client in
            try await client.execute(
                uri: "/content", method: .post,
                headers: [.authorization: Self.publishKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.documentJSON())
            ) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "content_publishing_unavailable")
            }
        }
    }

    @Test("An invalid document answers 400 content_invalid with the checker's problems")
    func invalidDocumentAnswers400WithProblems() async throws {
        let store = ContentStoreStub()
        await store.setError(ContentStoreError.invalid([
            ContentProblem(table: "diary_reward", row: "gen.easy.lamp_lesser", message: "item does not exist")
        ]))
        try await application(content: store).test(.router) { client in
            try await client.execute(
                uri: "/content", method: .post,
                headers: [.authorization: Self.publishKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.documentJSON())
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "content_invalid")
                #expect(envelope.error.problems == ["diary_reward gen.easy.lamp_lesser: item does not exist"])
            }
        }
    }

    @Test("A body that is not a content document answers 400 invalid_request, never touching the store")
    func malformedBodyAnswers400() async throws {
        let store = ContentStoreStub()
        try await application(content: store).test(.router) { client in
            for raw in ["", "not json", #"{"schemaVersion":1}"#, #"{"diaries":[],"movements":[],"tasks":[],"rewards":[],"schemaVersion":"one"}"#] {
                try await client.execute(
                    uri: "/content", method: .post,
                    headers: [.authorization: Self.publishKey, .contentType: "application/json"],
                    body: ByteBuffer(string: raw)
                ) { response in
                    #expect(response.status == .badRequest, Comment(rawValue: raw))
                    let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                    #expect(envelope.error.code == "invalid_request", Comment(rawValue: raw))
                }
            }
        }
        #expect(await store.published.isEmpty)
    }

    @Test("An oversize publish body answers 413")
    func oversizeBodyAnswers413() async throws {
        let store = ContentStoreStub()
        try await application(content: store).test(.router) { client in
            try await client.execute(
                uri: "/content", method: .post,
                headers: [.authorization: Self.publishKey, .contentType: "application/json"],
                body: ByteBuffer(data: Data(repeating: 0x20, count: WebhookRouter.maximumContentPublishBodyBytes + 1))
            ) { response in
                #expect(response.status == .contentTooLarge)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "payload_too_large")
            }
        }
        #expect(await store.published.isEmpty)
    }
}
