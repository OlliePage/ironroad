import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Derived award route")
struct DerivedAwardRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_590_400) // 2026-09-05T06:40:00Z

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingDerivedAwardStore: DerivedAwardStore {
        private(set) var calls: [(request: DerivedAwardRequest, source: DerivedAwardSource, user: UserID)] = []
        var result: DerivedAwardRecordResult = .recorded(
            SkillTotals(skill: .endurance, earned: 1_250, granted: 0), xp: 1_250.5
        )

        func setResult(_ value: DerivedAwardRecordResult) { result = value }

        func record(
            _ request: DerivedAwardRequest,
            source: DerivedAwardSource,
            receivedAt: Date,
            for user: UserID
        ) async throws -> DerivedAwardRecordResult {
            calls.append((request, source, user))
            return result
        }
    }

    private func makeApplication(
        derivedAwards: (any DerivedAwardStore)?,
        appWriteAPIKey: String? = writeKey,
        diaryMaterialise: (@Sendable (Date, UserID) async -> Void)? = nil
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
            derivedAwards: derivedAwards,
            diaryMaterialise: diaryMaterialise,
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

    private static let validBody = """
        {"awardID":"derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",\
        "source":"healthkit.workout.endurance","skill":"endurance","xp":1250.5,\
        "occurredAt":"2026-09-05T06:39:00Z","formulaVersion":1}
        """

    @Test("A valid award answers 200 with skillAfter reflecting the append")
    func recordedAwardReturnsSkillAfter() async throws {
        let store = RecordingDerivedAwardStore()
        await store.setResult(
            .recorded(SkillTotals(skill: .endurance, earned: 1_250.5, granted: 0), xp: 1_250.5)
        )
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validBody)
            ) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: DerivedAwardReceiptPayload.self)
                #expect(receipt.awardID == "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2")
                #expect(receipt.source == "healthkit.workout.endurance")
                #expect(receipt.skill == .endurance)
                #expect(receipt.xp == 1_250.5)
                #expect(receipt.duplicate == false)
                #expect(receipt.skillAfter.skill == "endurance")
                #expect(receipt.skillAfter.earnedXP == 1_250.5)
            }
        }
        let calls = await store.calls
        #expect(calls.count == 1)
        #expect(calls.first?.user == .owner)
        #expect(calls.first?.source.id == "healthkit.workout.endurance")
    }

    @Test("A duplicate answers 200 with duplicate: true")
    func duplicateReturnsDuplicateTrue() async throws {
        let store = RecordingDerivedAwardStore()
        await store.setResult(
            .duplicate(SkillTotals(skill: .endurance, earned: 1_250.5, granted: 0), xp: 1_250.5)
        )
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validBody)
            ) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: DerivedAwardReceiptPayload.self)
                #expect(receipt.duplicate == true)
            }
        }
    }

    @Test("A conflicting award under the same id answers 409")
    func conflictAnswers409() async throws {
        let store = RecordingDerivedAwardStore()
        await store.setResult(.conflict)
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validBody)
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "derived_award_conflict")
            }
        }
    }

    private actor ThrowingDerivedAwardStore: DerivedAwardStore {
        private let failure: Error
        init(failure: Error) { self.failure = failure }
        func record(
            _ request: DerivedAwardRequest,
            source: DerivedAwardSource,
            receivedAt: Date,
            for user: UserID
        ) async throws -> DerivedAwardRecordResult {
            throw failure
        }
    }

    @Test(
        "A cross-account award-id collision (DuplicateXPAppend from the store) answers 409 derived_award_conflict, not a retryable 503"
    )
    func duplicateXPAppendAnswers409NotRetryable503() async throws {
        let store = ThrowingDerivedAwardStore(
            failure: DuplicateXPAppend(
                workoutID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
                kind: .earned
            )
        )
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validBody)
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "derived_award_conflict")
            }
        }
    }

    private func body(
        awardID: String = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
        source: String = "healthkit.workout.endurance",
        skill: String = "endurance",
        xp: String = "1250.5",
        occurredAt: String = "2026-09-05T06:39:00Z",
        formulaVersion: String = "1"
    ) -> String {
        """
        {"awardID":"\(awardID)","source":"\(source)","skill":"\(skill)","xp":\(xp),\
        "occurredAt":"\(occurredAt)","formulaVersion":\(formulaVersion)}
        """
    }

    @Test(
        "Each invalid field answers 400 derived_award_invalid, naming the field in `reason`",
        arguments: [
            ("bad prefix awardID", "awardID", "hevy-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"),
            ("unknown source", "source", "healthkit.rowing"),
            ("skill not fed by source", "skill", "prayer"),
            ("lifting skill", "skill", "chest"),
            ("negative xp", "xp", "-1"),
            ("above-maximum xp", "xp", "100001"),
            ("six minutes in the future", "occurredAt", "2026-09-05T06:46:00Z"),
            ("zero formulaVersion", "formulaVersion", "0")
        ]
    )
    func invalidFieldAnswers400(scenario: (name: String, field: String, value: String)) async throws {
        let store = RecordingDerivedAwardStore()
        let raw: String = switch scenario.field {
        case "awardID": body(awardID: scenario.value)
        case "source": body(source: scenario.value)
        case "skill": body(skill: scenario.value)
        case "xp": body(xp: scenario.value)
        case "occurredAt": body(occurredAt: scenario.value)
        case "formulaVersion": body(formulaVersion: scenario.value)
        default: fatalError("Unhandled field \(scenario.field)")
        }
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: raw)
            ) { response in
                #expect(response.status == .badRequest, "\(scenario.name)")
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "derived_award_invalid", "\(scenario.name)")
                #expect(envelope.error.reason == scenario.field, "\(scenario.name)")
            }
        }
        let calls = await store.calls
        #expect(calls.isEmpty, "\(scenario.name) should never reach the store")
    }

    /// Counts the times the diaries were asked to judge, and for whom.
    private actor DiaryJudgeRecorder {
        private(set) var calls: [(date: Date, user: UserID)] = []
        func judge(_ date: Date, _ user: UserID) { calls.append((date, user)) }
    }

    private var mindfulBody: String {
        body(source: "healthkit.mindful-minutes", skill: "prayer", xp: "1360", formulaVersion: "7")
    }

    /// The same sitting as an app that also says when it began, how much of it
    /// counted and which day it belongs to. `fields` replaces those three.
    private func sittingBody(
        fields: String = #","startedAt":"2026-09-05T06:29:00Z","creditedMinutes":10,"localDay":"2026-09-05""#
    ) -> String {
        String(mindfulBody.dropLast()) + fields + "}"
    }

    @Test("The receipt says what was paid for a sitting, with everything else as it was sent", arguments: [
        (1_360.0, false), (680.0, false), (0.0, true), (1_360.0, true)
    ])
    func receiptSaysWhatWasPaid(xp: Double, duplicate: Bool) async throws {
        let store = RecordingDerivedAwardStore()
        let totals = SkillTotals(skill: .prayer, earned: 5_000, granted: 0)
        await store.setResult(duplicate ? .duplicate(totals, xp: xp) : .recorded(totals, xp: xp))
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: sittingBody())
            ) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: DerivedAwardReceiptPayload.self)
                #expect(receipt == DerivedAwardReceiptPayload(
                    awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: "healthkit.mindful-minutes",
                    skill: .prayer, xp: xp, occurredAt: Date(timeIntervalSince1970: 1_788_590_340), formulaVersion: 7,
                    duplicate: duplicate, skillAfter: SkillPayload(totals: totals)))
            }
        }
        let sent = try #require(await store.calls.first?.request)
        #expect(sent.startedAt == Date(timeIntervalSince1970: 1_788_589_740))
        #expect(sent.creditedMinutes == 10)
        #expect(sent.localDay == "2026-09-05")
    }

    @Test("Part of a sitting is refused, and so is a field nobody knows", arguments: [
        (#","startedAt":"2026-09-05T06:29:00Z""#, "derived_award_invalid"),
        (#","startedAt":"2026-09-05T06:29:00Z","creditedMinutes":10"#, "derived_award_invalid"),
        (#","startedAt":"2026-09-05T06:29:00Z","creditedMinutes":10,"localDay":"today""#, "derived_award_invalid"),
        (#","startedAt":"2026-09-05T06:29:00Z","creditedMinutes":10,"localDay":"2026-09-05","sleep":[]"#, "invalid_request")
    ])
    func partOfASittingIsRefused(fields: String, code: String) async throws {
        let store = RecordingDerivedAwardStore()
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: sittingBody(fields: fields))
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == code)
                #expect(envelope.error.reason == (code == "derived_award_invalid" ? "sitting" : nil))
            }
        }
        #expect(await store.calls.isEmpty)
    }

    @Test("A recorded mindful award has the diaries judged once, for its own account, as it arrives")
    func mindfulAwardJudgesTheDiaries() async throws {
        let store = RecordingDerivedAwardStore()
        await store.setResult(.recorded(SkillTotals(skill: .prayer, earned: 1_360, granted: 0), xp: 1_360))
        let diaries = DiaryJudgeRecorder()
        try await makeApplication(derivedAwards: store, diaryMaterialise: { await diaries.judge($0, $1) })
            .test(.router) { client in
                try await client.execute(
                    uri: "/awards/derived", method: .post,
                    headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                    body: ByteBuffer(string: mindfulBody)
                ) { response in
                    #expect(response.status == .ok)
                }
            }
        let calls = await diaries.calls
        #expect(calls.count == 1)
        #expect(calls.first?.user == .owner)
        // The server's own clock, never the sitting's: a notice queued for a
        // sitting sent days late would already have expired.
        #expect(calls.first?.date == Self.instant)
    }

    @Test("Any other award, and a mindful one that recorded nothing new, leaves the diaries alone")
    func otherAwardsDoNotJudgeTheDiaries() async throws {
        let prayer = SkillTotals(skill: .prayer, earned: 1_360, granted: 0)
        let scenarios: [(String, String, DerivedAwardRecordResult)] = [
            ("another source", Self.validBody, .recorded(SkillTotals(skill: .endurance, earned: 1_250.5, granted: 0), xp: 1_250.5)),
            ("a repeat", mindfulBody, .duplicate(prayer, xp: 1_360)),
            ("another device's copy", sittingBody(), .duplicate(prayer, xp: 0)),
            ("a conflict", mindfulBody, .conflict)
        ]
        for (name, body, result) in scenarios {
            let store = RecordingDerivedAwardStore()
            await store.setResult(result)
            let diaries = DiaryJudgeRecorder()
            try await makeApplication(derivedAwards: store, diaryMaterialise: { await diaries.judge($0, $1) })
                .test(.router) { client in
                    try await client.execute(
                        uri: "/awards/derived", method: .post,
                        headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                        body: ByteBuffer(string: body)
                    ) { _ in }
                }
            #expect(await store.calls.count == 1, "\(name)")
            #expect(await diaries.calls.isEmpty, "\(name)")
        }
    }

    @Test("A body over the byte cap answers 413")
    func oversizeBodyAnswers413() async throws {
        let store = RecordingDerivedAwardStore()
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(data: Data(
                    repeating: 0x20,
                    count: DerivedAwardConstants.default.maximumBodyBytes + 1
                ))
            ) { response in
                #expect(response.status == .contentTooLarge)
            }
        }
        let calls = await store.calls
        #expect(calls.isEmpty)
    }

    @Test("The read key answers 401: it is the wrong scope for a write route")
    func readKeyIsWrongScope() async throws {
        let store = RecordingDerivedAwardStore()
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.readKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validBody)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        let calls = await store.calls
        #expect(calls.isEmpty)
    }

    @Test("No credential answers 401")
    func noCredentialAnswers401() async throws {
        let store = RecordingDerivedAwardStore()
        try await makeApplication(derivedAwards: store).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: Self.validBody)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("An unconfigured write key answers 503 before authentication, never 401")
    func unconfiguredWriteKeyIs503() async throws {
        let store = RecordingDerivedAwardStore()
        try await makeApplication(derivedAwards: store, appWriteAPIKey: nil).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: Self.validBody)
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
        let calls = await store.calls
        #expect(calls.isEmpty)
    }

    @Test("A router built without the derived award store answers 503")
    func routerWithoutStoreServes503() async throws {
        try await makeApplication(derivedAwards: nil).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.validBody)
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
