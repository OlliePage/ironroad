import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Testing

@testable import IronroadServer

@Suite("Diary routes")
struct DiaryRouteTests {
    private static let readKey = "read-key"
    private static let writeKey = "write-key"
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
        }
        let error: Detail
    }

    @Test("An unconfigured diary service fails closed on every route")
    func unconfigured() async throws {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
            processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let app = Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhook", xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey))
        try await app.test(.router) { client in
            // Every route settles who is asking before availability, so each
            // needs its own key to reach the 503 rather than stopping at 401.
            try await client.execute(uri: "/diaries", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
            try await client.execute(uri: "/diaries/outings", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
            try await client.execute(uri: "/diaries/seen", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
            try await client.execute(uri: "/diaries/barbell/easy/claim", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
        }
    }

    @Test("A store the flag has switched off answers 503 diaries_unavailable, same as no store at all")
    func disabledStoreAnswersUnavailable() async throws {
        let store = DiaryStub()
        await store.setError(.unavailable)
        try await application(store: store).test(.router) { client in
            try await client.execute(uri: "/diaries", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
            try await client.execute(
                uri: "/diaries/outings", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validOutingsBody)
            ) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
            try await client.execute(
                uri: "/diaries/seen", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"taskIDs":[]}"#)
            ) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
            try await client.execute(
                uri: "/diaries/barbell/easy/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
        }
    }

    /// Review of PR #125, finding 14: the test above proves only that the
    /// router's own error mapping is correct for a stub told to fail — it
    /// would still pass if the entrypoint dropped `diariesEnabled:` (it is
    /// passed in two places) and every real server route answered as if the
    /// flag were on. This one builds the real chain — `IronroadDatabase` →
    /// `SQLiteStoreSet` (its `diariesEnabled` left at its default `false`,
    /// deliberately never passed here) → `SQLiteDiaryStore` → the router —
    /// and checks the same 503, so a dropped wiring argument fails here too.
    @Test("The real store composition, with diaries left at its default off, answers 503 diaries_unavailable")
    func realCompositionWithDiariesOffAnswersUnavailable() async throws {
        let database = try IronroadDatabase.inMemory()
        let storeSet = SQLiteStoreSet(
            database: database, user: .owner, energyXPDeadlinePolicy: .default,
            projectionBodyMassResolver: { _, _, _ in nil }, refreshExerciseTemplates: { [] }
        )
        try await application(store: storeSet.diaries).test(.router) { client in
            try await client.execute(uri: "/diaries", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
            try await client.execute(
                uri: "/diaries/outings", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validOutingsBody)
            ) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diaries_unavailable")
            }
        }
    }

    private actor DiaryStub: DiaryStore {
        var error: DiaryStoreError?
        var diariesPayload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [], notices: [])
        var outingReceipt = DiaryOutingReceipt(recorded: 0, duplicates: 0, conflicts: [], newlyCompleted: [])
        var acknowledgementReceipt = DiaryAcknowledgementReceipt(acknowledged: 0)
        var strikePayload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [], notices: [])
        private(set) var recordedSubmissions: [DiaryOutingSubmission] = []
        private(set) var acknowledgements: [DiaryAcknowledgement] = []
        private(set) var claims: [(diary: DiaryID, tier: DiaryTier)] = []
        private(set) var strikes: [String] = []
        private(set) var restores: [String] = []

        func setError(_ value: DiaryStoreError?) { error = value }
        func setDiariesPayload(_ value: DiariesPayload) { diariesPayload = value }
        func setOutingReceipt(_ value: DiaryOutingReceipt) { outingReceipt = value }
        func setAcknowledgementReceipt(_ value: DiaryAcknowledgementReceipt) { acknowledgementReceipt = value }
        func setStrikePayload(_ value: DiariesPayload) { strikePayload = value }

        func diaries(at date: Date, for user: UserID) async throws -> DiariesPayload {
            if let error { throw error }
            return diariesPayload
        }
        func recordOutings(
            _ submission: DiaryOutingSubmission, at date: Date, for user: UserID
        ) async throws -> DiaryOutingReceipt {
            if let error { throw error }
            recordedSubmissions.append(submission)
            return outingReceipt
        }
        func acknowledge(
            _ request: DiaryAcknowledgement, at date: Date, for user: UserID
        ) async throws -> DiaryAcknowledgementReceipt {
            if let error { throw error }
            acknowledgements.append(request)
            return acknowledgementReceipt
        }
        func claimReward(
            diary: DiaryID, tier: DiaryTier, at date: Date, for user: UserID
        ) async throws -> DiaryRewardClaimReceipt {
            if let error { throw error }
            claims.append((diary, tier))
            return DiaryRewardClaimReceipt(diary: diary, tier: tier, items: [], claimedAt: date, duplicate: false)
        }
        func strike(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload {
            if let error { throw error }
            strikes.append(taskID)
            return strikePayload
        }
        func restore(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload {
            if let error { throw error }
            restores.append(taskID)
            return strikePayload
        }
    }

    private func application(store: any DiaryStore) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
            processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhook", xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey, diaries: store, now: { Self.instant }))
    }

    private static let validOutingsBody = """
        {"outings":[{"id":"00000000-0000-4000-8000-000000000001","kind":"running",\
        "startedAt":"2026-09-05T06:00:00Z","endedAt":"2026-09-05T06:30:00Z",\
        "durationSeconds":1800}]}
        """

    @Test("Read and write credentials retain their separate scopes")
    func credentialScopes() async throws {
        let store = DiaryStub()
        try await application(store: store).test(.router) { client in
            try await client.execute(uri: "/diaries", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            // The app-write key is the wrong scope for the read route, as
            // `/events` also requires exactly the read scope.
            try await client.execute(uri: "/diaries", method: .get, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .unauthorized)
            }
            // The read key is the wrong scope for every write route.
            for uri in ["/diaries/outings", "/diaries/seen", "/diaries/barbell/easy/claim"] {
                try await client.execute(
                    uri: uri, method: .post, headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .unauthorized, "\(uri)")
                }
            }
            // No credential at all is the same refusal as the wrong one.
            for uri in ["/diaries/outings", "/diaries/seen", "/diaries/barbell/easy/claim"] {
                try await client.execute(uri: uri, method: .post) { response in
                    #expect(response.status == .unauthorized, "\(uri)")
                }
            }
        }
        #expect(await store.recordedSubmissions.isEmpty)
        #expect(await store.acknowledgements.isEmpty)
        #expect(await store.claims.isEmpty)
    }

    @Test("An oversize outings body answers 413")
    func oversizeOutingsBody() async throws {
        let store = DiaryStub()
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/outings", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(data: Data(repeating: 0x20, count: 17 * 1_024))
            ) { response in
                #expect(response.status == .contentTooLarge)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "payload_too_large")
            }
        }
        #expect(await store.recordedSubmissions.isEmpty)
    }

    @Test("An oversize seen or claim body answers 413")
    func oversizeSeenAndClaimBodiesAnswer413() async throws {
        let store = DiaryStub()
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/seen", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(data: Data(repeating: 0x20, count: WebhookRouter.maximumDiarySeenBodyBytes + 1))
            ) { response in
                #expect(response.status == .contentTooLarge)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "payload_too_large")
            }
            try await client.execute(
                uri: "/diaries/barbell/easy/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(data: Data(repeating: 0x20, count: WebhookRouter.maximumDiaryClaimBodyBytes + 1))
            ) { response in
                #expect(response.status == .contentTooLarge)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "payload_too_large")
            }
        }
        #expect(await store.acknowledgements.isEmpty)
        #expect(await store.claims.isEmpty)
    }

    @Test("A claim body of exactly the byte cap that is still not {} answers 400, not 413")
    func claimBodyAtExactLimitButNotEmptyObjectAnswers400() async throws {
        let store = DiaryStub()
        let prefix = "{\"n\":\""
        let suffix = "\"}"
        let fillerLength = WebhookRouter.maximumDiaryClaimBodyBytes - prefix.utf8.count - suffix.utf8.count
        let body = prefix + String(repeating: "x", count: fillerLength) + suffix
        #expect(body.utf8.count == WebhookRouter.maximumDiaryClaimBodyBytes)
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/barbell/easy/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: body)
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "invalid_request")
            }
        }
        #expect(await store.claims.isEmpty)
    }

    @Test("An outing with an extra key answers 400 before it reaches the store")
    func outingExtraKeyRejected() async throws {
        let store = DiaryStub()
        let raw = """
            {"outings":[{"id":"00000000-0000-4000-8000-000000000001","kind":"running",\
            "startedAt":"2026-09-05T06:00:00Z","endedAt":"2026-09-05T06:30:00Z",\
            "durationSeconds":1800,"extra":true}]}
            """
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/outings", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: raw)
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "invalid_request")
            }
        }
        #expect(await store.recordedSubmissions.isEmpty)
    }

    @Test("A store outing rejection answers 400 with its reason")
    func outingStoreInvalidReason() async throws {
        let store = DiaryStub()
        await store.setError(.invalid("invalid_id"))
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/outings", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validOutingsBody)
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diary_outing_invalid")
                #expect(envelope.error.reason == "invalid_id")
            }
        }
    }

    @Test("Malformed or empty JSON on a write route answers 400, never 503")
    func malformedBodyAnswers400() async throws {
        // Regression for the Important finding in fix round 1:
        // `JSONSerialization.jsonObject(with:)` throws its own Foundation
        // error for exactly these three shapes, none of which
        // `validateJSONShape`'s byte-level scan rejects on its own (an empty
        // body never enters its loop; "not json" has no brackets to
        // unbalance; "tru" is a plain run of bytes between a balanced brace
        // pair). Before the shared-helper fix that error was neither a
        // `DecodingError` nor a `StrictJSONError`, so it escaped every
        // route's catch clauses and answered 503 `service_unavailable`
        // instead of 400 `invalid_request`.
        let store = DiaryStub()
        try await application(store: store).test(.router) { client in
            for uri in ["/diaries/outings", "/diaries/seen"] {
                for raw in ["", "not json", #"{"outings": tru}"#] {
                    try await client.execute(
                        uri: uri, method: .post,
                        headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                        body: ByteBuffer(string: raw)
                    ) { response in
                        #expect(response.status == .badRequest, "\(uri) body=\(raw)")
                        let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                        #expect(envelope.error.code == "invalid_request", "\(uri) body=\(raw)")
                    }
                }
            }
        }
        #expect(await store.recordedSubmissions.isEmpty)
        #expect(await store.acknowledgements.isEmpty)
    }

    @Test("A malformed diary id is refused by the route and never reaches the store")
    func malformedDiaryIDAnswers404BeforeStore() async throws {
        // "Nope" fails DiaryID's shape validation (capital letter), unlike
        // "nope", which now parses as a well-shaped-but-unknown id and must
        // reach the store instead — see `unknownDiaryOrTier` below.
        let store = DiaryStub()
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/Nope/easy/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .notFound)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diary_not_found")
            }
        }
        #expect(await store.claims.isEmpty)
    }

    @Test("A well-shaped unknown diary, or an unknown tier, answers 404 from the store")
    func unknownDiaryOrTier() async throws {
        let store = DiaryStub()
        await store.setError(.notFound)
        try await application(store: store).test(.router) { client in
            // "nope" is a valid-shaped id, so the route hands it to the
            // store, which is the one that knows no such diary exists.
            try await client.execute(
                uri: "/diaries/nope/easy/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .notFound)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diary_not_found")
            }
            // A tier is still a closed enum, so an unknown one is refused at
            // the route itself, before the store's stubbed error applies.
            try await client.execute(
                uri: "/diaries/barbell/nope/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .notFound)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diary_not_found")
            }
        }
        #expect(await store.claims.isEmpty)
    }

    @Test("An incomplete tier cannot be claimed")
    func tierIncomplete() async throws {
        let store = DiaryStub()
        await store.setError(.tierIncomplete)
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/barbell/easy/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diary_tier_incomplete")
            }
        }
    }

    @Test("A claim body that is not empty or {} answers 400")
    func claimBodyMustBeEmptyOrEmptyObject() async throws {
        let store = DiaryStub()
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/barbell/easy/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"tier":"easy"}"#)
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "invalid_request")
            }
        }
        #expect(await store.claims.isEmpty)
    }

    @Test("Happy paths answer 200 with the stub's payloads")
    func happyPaths() async throws {
        let store = DiaryStub()
        await store.setDiariesPayload(
            DiariesPayload(catalogueVersion: 7, evidenceSince: Self.instant, diaries: [], notices: [])
        )
        await store.setOutingReceipt(
            DiaryOutingReceipt(recorded: 1, duplicates: 0, conflicts: [], newlyCompleted: ["barbell.easy.first"])
        )
        await store.setAcknowledgementReceipt(DiaryAcknowledgementReceipt(acknowledged: 2))

        try await application(store: store).test(.router) { client in
            try await client.execute(uri: "/diaries", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let result = try Self.decode(response.body, as: DiariesPayload.self)
                #expect(result.catalogueVersion == 7)
            }
            try await client.execute(
                uri: "/diaries/outings", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validOutingsBody)
            ) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: DiaryOutingReceipt.self)
                #expect(receipt.recorded == 1)
                #expect(receipt.newlyCompleted == ["barbell.easy.first"])
            }
            try await client.execute(
                uri: "/diaries/seen", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"taskIDs":["barbell.easy.first"]}"#)
            ) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: DiaryAcknowledgementReceipt.self)
                #expect(receipt.acknowledged == 2)
            }
            try await client.execute(
                uri: "/diaries/barbell/easy/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: DiaryRewardClaimReceipt.self)
                #expect(receipt.diary == "barbell")
                #expect(receipt.tier == .easy)
            }
            // `{}` is accepted exactly as an empty body is.
            try await client.execute(
                uri: "/diaries/dumbbell/medium/claim", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: "{}")
            ) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: DiaryRewardClaimReceipt.self)
                #expect(receipt.diary == "dumbbell")
                #expect(receipt.tier == .medium)
            }
        }
        #expect(await store.recordedSubmissions.count == 1)
        #expect(await store.acknowledgements.first?.taskIDs == ["barbell.easy.first"])
        #expect(await store.claims.map(\.diary) == ["barbell", "dumbbell"])
    }

    // MARK: - Strike and restore (Task 7)

    @Test("Strike and restore answer 200 with the store's payload, empty or {} body accepted")
    func strikeAndRestoreHappyPath() async throws {
        let store = DiaryStub()
        await store.setStrikePayload(
            DiariesPayload(catalogueVersion: 3, evidenceSince: Self.instant, diaries: [], notices: [])
        )
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/tasks/barbell.easy.lift/strike", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: DiariesPayload.self)
                #expect(payload.catalogueVersion == 3)
            }
            try await client.execute(
                uri: "/diaries/tasks/barbell.easy.lift/restore", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: "{}")
            ) { response in
                #expect(response.status == .ok)
            }
        }
        #expect(await store.strikes == ["barbell.easy.lift"])
        #expect(await store.restores == ["barbell.easy.lift"])
    }

    @Test("Strike and restore require the app-write scope, not read or notification")
    func strikeAndRestoreScopes() async throws {
        let store = DiaryStub()
        try await application(store: store).test(.router) { client in
            for uri in ["/diaries/tasks/x/strike", "/diaries/tasks/x/restore"] {
                try await client.execute(uri: uri, method: .post) { response in
                    #expect(response.status == .unauthorized, Comment(rawValue: uri))
                }
                try await client.execute(
                    uri: uri, method: .post, headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .unauthorized, Comment(rawValue: uri))
                }
            }
        }
        #expect(await store.strikes.isEmpty)
        #expect(await store.restores.isEmpty)
    }

    @Test("An unconfigured diary service answers 503 diaries_unavailable on strike and restore too")
    func strikeAndRestoreUnconfigured() async throws {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
            processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let app = Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhook", xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey))
        try await app.test(.router) { client in
            for uri in ["/diaries/tasks/x/strike", "/diaries/tasks/x/restore"] {
                try await client.execute(
                    uri: uri, method: .post, headers: [.authorization: Self.writeKey]
                ) { response in
                    #expect(response.status == .serviceUnavailable, Comment(rawValue: uri))
                    let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                    #expect(envelope.error.code == "diaries_unavailable", Comment(rawValue: uri))
                }
            }
        }
    }

    @Test("Task-not-found, not-done and not-struck answer 404 and 409 with task-specific codes")
    func strikeAndRestoreFailures() async throws {
        let store = DiaryStub()
        await store.setError(.notFound)
        try await application(store: store).test(.router) { client in
            try await client.execute(
                uri: "/diaries/tasks/unknown/strike", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .notFound)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diary_task_not_found")
                #expect(envelope.error.message == "That task does not exist.")
            }
        }

        let notDoneStore = DiaryStub()
        await notDoneStore.setError(.taskNotDone)
        try await application(store: notDoneStore).test(.router) { client in
            try await client.execute(
                uri: "/diaries/tasks/x/strike", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diary_task_not_done")
            }
        }

        let notStruckStore = DiaryStub()
        await notStruckStore.setError(.taskNotStruck)
        try await application(store: notStruckStore).test(.router) { client in
            try await client.execute(
                uri: "/diaries/tasks/x/restore", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"]
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "diary_task_not_struck")
            }
        }
    }

    @Test("An oversize or non-empty strike/restore body answers 413 or 400")
    func strikeAndRestoreBodyLimits() async throws {
        let store = DiaryStub()
        try await application(store: store).test(.router) { client in
            for uri in ["/diaries/tasks/x/strike", "/diaries/tasks/x/restore"] {
                try await client.execute(
                    uri: uri, method: .post,
                    headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                    body: ByteBuffer(data: Data(repeating: 0x20, count: WebhookRouter.maximumDiaryTaskActionBodyBytes + 1))
                ) { response in
                    #expect(response.status == .contentTooLarge, Comment(rawValue: uri))
                }
                try await client.execute(
                    uri: uri, method: .post,
                    headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                    body: ByteBuffer(string: #"{"note":"x"}"#)
                ) { response in
                    #expect(response.status == .badRequest, Comment(rawValue: uri))
                    let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                    #expect(envelope.error.code == "invalid_request", Comment(rawValue: uri))
                }
            }
        }
        #expect(await store.strikes.isEmpty)
        #expect(await store.restores.isEmpty)
    }
}
