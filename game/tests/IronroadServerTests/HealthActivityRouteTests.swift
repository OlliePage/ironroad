import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Testing

@testable import IronroadServer

@Suite("Health activity route")
struct HealthActivityRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_590_400) // 2026-09-05T06:40:00Z
    private static let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private static let validSubmission = HealthActivitySubmission(
        submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: .running,
        startedAt: instant.addingTimeInterval(-1_800), endedAt: instant.addingTimeInterval(-600),
        activeSeconds: 1_200, distanceMetres: 4_000, averageWatts: nil,
        method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6
    )

    private actor RecordingHealthActivityStore: HealthActivityStore {
        private(set) var calls = 0
        private(set) var records: [ActivityRecord] = []
        private(set) var recordedHere: [Bool?] = []
        var result: HealthActivityRecordResult

        init(result: HealthActivityRecordResult = .recorded(RecordingHealthActivityStore.defaultReceipt)) {
            self.result = result
        }

        func setResult(_ value: HealthActivityRecordResult) { result = value }

        func record(_ submission: HealthActivitySubmission, record: ActivityRecord, receivedAt: Date,
                    for user: UserID) async throws -> HealthActivityRecordResult {
            calls += 1
            records.append(record)
            recordedHere.append(submission.isRecordedHere)
            return result
        }

        static let defaultReceipt = HealthActivityReceiptPayload(
            submissionID: "health-\(uuid)", activityID: "activity-health-\(uuid)",
            linkState: .founding, method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message, baseXP: [], duplicate: false)
    }

    /// What the real store throws when another account founded an activity
    /// from the same Health record.
    private struct AnotherAccountsHealthActivityStore: HealthActivityStore {
        func record(_ submission: HealthActivitySubmission, record: ActivityRecord, receivedAt: Date,
                    for user: UserID) async throws -> HealthActivityRecordResult {
            throw DuplicateXPAppend(workoutID: "activity-health-" + submission.submissionID, kind: .earned)
        }
    }

    private struct NoWorkoutHealthActivityStore: HealthActivityStore {
        func record(_ submission: HealthActivitySubmission, record: ActivityRecord, receivedAt: Date,
                    for user: UserID) async throws -> HealthActivityRecordResult {
            .conflict
        }
    }

    private func makeApplication(
        healthActivities: (any HealthActivityStore)?,
        activityScoringEnabled: Bool,
        derivedAwards: (any DerivedAwardStore)? = nil,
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
            derivedAwards: derivedAwards,
            healthActivities: healthActivities,
            activityScoringEnabled: activityScoringEnabled,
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
    func routeIsUnavailableWhileTheFlagIsOff() async throws {
        let store = RecordingHealthActivityStore()
        let app = makeApplication(healthActivities: store, activityScoringEnabled: false)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { response in
                #expect(response.status == .serviceUnavailable)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "service_unavailable")
            }
        }
        #expect(await store.calls == 0)
    }

    @Test("An outing says beside its summary which plan it was, and one that says it badly is recorded all the same",
          arguments: [("a-plan", "a-plan"), ("", nil), (String(repeating: "a", count: 65), nil)] as [(String, String?)])
    func plan(header: String, kept: String?) async throws {
        let store = RecordingHealthActivityStore()
        try await makeApplication(healthActivities: store, activityScoringEnabled: true).test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json",
                                               .init(HealthActivities.planHeader)!: header],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { #expect($0.status == .ok) }
        }
        let records = await store.records
        #expect(records.count == 1 && records.first?.planID == kept)
    }

    @Test("An outing says beside its summary what time was set for it. A distance, nonsense and nothing at all are no time",
          arguments: [("600.0 s", 600), ("5000.0 m", nil), ("soon", nil), (nil, nil)] as [(String?, Double?)])
    func setTime(header: String?, kept: Double?) async throws {
        let store = RecordingHealthActivityStore()
        try await makeApplication(healthActivities: store, activityScoringEnabled: true).test(.router) { client in
            var headers: HTTPFields = [.authorization: Self.writeKey, .contentType: "application/json"]
            headers[.init(ActivityTrackSubmission.targetHeader)!] = header
            try await client.execute(uri: "/activities/health", method: .post, headers: headers,
                                     body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { #expect($0.status == .ok) }
        }
        let records = await store.records
        #expect(records.count == 1 && records.first?.plannedSeconds == kept)
    }

    @Test("Whether Ironroad recorded it is what the app says, and an older app says nothing")
    func whoRecordedIt() async throws {
        let store = RecordingHealthActivityStore()
        let app = makeApplication(healthActivities: store, activityScoringEnabled: true)
        try await app.test(.router) { client in
            for said in ["1", "0", nil] {
                var headers: HTTPFields = [.authorization: Self.writeKey, .contentType: "application/json"]
                headers[.init(HealthActivitySubmission.recordedHereHeader)!] = said
                try await client.execute(uri: "/activities/health", method: .post, headers: headers,
                                         body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { response in
                    #expect(response.status == .ok)
                }
            }
        }
        #expect(await store.recordedHere == [true, false, nil])
    }

    @Test("A valid submission is recorded")
    func validSubmissionIsRecorded() async throws {
        let store = RecordingHealthActivityStore()
        let app = makeApplication(healthActivities: store, activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: HealthActivityReceiptPayload.self)
                #expect(receipt.duplicate == false)
                #expect(receipt.activityID == "activity-health-\(Self.uuid)")
            }
        }
        #expect(await store.calls == 1)
    }

    /// The installed phone's own body: the start and end are kept to the
    /// millisecond on the way, and the active time is sent in full.
    @Test("An unpaused outing is recorded when the wire's milliseconds leave its window short")
    func unpausedOutingWithARoundedWindowIsRecorded() async throws {
        let store = RecordingHealthActivityStore()
        let app = makeApplication(healthActivities: store, activityScoringEnabled: true)
        let start = Self.instant.addingTimeInterval(-1_800 + 0.0001), end = Self.instant.addingTimeInterval(-600 + 0.0004)
        let submission = HealthActivitySubmission(
            submissionID: "health-\(Self.uuid)", workoutUUID: Self.uuid, sourceRevision: 1, activity: .walking,
            startedAt: start, endedAt: end, activeSeconds: end.timeIntervalSince(start), distanceMetres: 2_000,
            averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(submission))) { response in
                #expect(response.status == .ok)
            }
        }
        let record = try #require(await store.records.first)
        #expect(record.activeSeconds == record.elapsedSeconds)
    }

    @Test("Active time more than a second past the window is still refused")
    func activeTimeWellPastTheWindowIsRefused() async throws {
        let store = RecordingHealthActivityStore()
        let app = makeApplication(healthActivities: store, activityScoringEnabled: true)
        let submission = HealthActivitySubmission(
            submissionID: "health-\(Self.uuid)", workoutUUID: Self.uuid, sourceRevision: 1, activity: .walking,
            startedAt: Self.instant.addingTimeInterval(-1_800), endedAt: Self.instant.addingTimeInterval(-600),
            activeSeconds: 1_201.5, distanceMetres: 2_000, averageWatts: nil,
            method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(submission))) { response in
                #expect(response.status == .badRequest)
                let error = try Self.decode(response.body, as: ErrorEnvelope.self).error
                #expect(error.code == "health_activity_invalid" && error.reason == "invalid_interval")
            }
        }
        #expect(await store.calls == 0)
    }

    @Test("A retried submission is recorded as a duplicate")
    func retryIsDuplicate() async throws {
        let store = RecordingHealthActivityStore()
        var duplicateReceipt = RecordingHealthActivityStore.defaultReceipt
        duplicateReceipt = HealthActivityReceiptPayload(
            submissionID: duplicateReceipt.submissionID, activityID: duplicateReceipt.activityID,
            linkState: duplicateReceipt.linkState, method: duplicateReceipt.method,
            explanation: duplicateReceipt.explanation, baseXP: duplicateReceipt.baseXP, duplicate: true)
        await store.setResult(.duplicate(duplicateReceipt))
        let app = makeApplication(healthActivities: store, activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { response in
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: HealthActivityReceiptPayload.self)
                #expect(receipt.duplicate)
            }
        }
    }

    /// The installed iPhone app refuses a receipt that names another ID, and
    /// would send the outing again for ever.
    @Test("One outing from two devices is taken once, and each is answered under the ID it sent")
    func oneOutingFromTwoDevices() async throws {
        let app = makeApplication(healthActivities: SQLiteHealthActivityStore(database: try .inMemory(), dropRoll: { 0.999 }, pilotDropRoll: { 0.999 }),
                                  activityScoringEnabled: true)
        let first = Self.validSubmission, phone = "4d17c9e6-2b58-4f03-9a71-c0e85d6b1f94"
        @Sendable func outing(_ id: String, endsLater: Double, metres: Double) -> HealthActivitySubmission {
            HealthActivitySubmission(
                submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .running,
                startedAt: first.startedAt, endedAt: first.endedAt.addingTimeInterval(endsLater), activeSeconds: 1_200,
                distanceMetres: metres, averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        }
        try await app.test(.router) { client in
            func send(_ submission: HealthActivitySubmission) async throws -> TestResponse {
                try await client.execute(uri: "/activities/health", method: .post,
                                         headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                         body: ByteBuffer(data: try APIJSONCoding.encode(submission)))
            }
            let taken = try Self.decode(try await send(first).body, as: HealthActivityReceiptPayload.self)
            #expect(!taken.duplicate && !taken.baseXP.isEmpty)
            for repeated in [outing(phone, endsLater: 1, metres: 3_950), outing(Self.uuid, endsLater: 0, metres: 3_950)] {
                let response = try await send(repeated)
                #expect(response.status == .ok)
                let receipt = try Self.decode(response.body, as: HealthActivityReceiptPayload.self)
                #expect(receipt.duplicate && receipt.submissionID == repeated.submissionID)
                #expect(receipt.activityID == taken.activityID && receipt.baseXP == taken.baseXP)
            }
            let refused = try await send(outing(Self.uuid, endsLater: 60, metres: 4_000))
            #expect(refused.status == .conflict)
            #expect(try Self.decode(refused.body, as: ErrorEnvelope.self).error.code == "health_activity_conflict")
        }
    }

    @Test("A ride indoors is paid once by its watts, and Apple Health's copy of it changes nothing")
    func indoorRideAndItsCopy() async throws {
        let app = makeApplication(healthActivities: SQLiteHealthActivityStore(database: try .inMemory(), dropRoll: { 0.999 }, pilotDropRoll: { 0.999 }),
                                  activityScoringEnabled: true)
        let first = Self.validSubmission
        @Sendable func ride(watts: Double) -> HealthActivitySubmission {
            HealthActivitySubmission(
                submissionID: first.submissionID, workoutUUID: first.workoutUUID, sourceRevision: 1, activity: .cycling,
                startedAt: first.startedAt, endedAt: first.endedAt, activeSeconds: 1_200, distanceMetres: nil, averageWatts: watts,
                method: .performancePower, heartRateBaseXP: nil, formulaVersion: 6)
        }
        try await app.test(.router) { client in
            func send(_ submission: HealthActivitySubmission) async throws -> HealthActivityReceiptPayload {
                let response = try await client.execute(uri: "/activities/health", method: .post,
                                                        headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                                        body: ByteBuffer(data: try APIJSONCoding.encode(submission)))
                #expect(response.status == .ok)
                return try Self.decode(response.body, as: HealthActivityReceiptPayload.self)
            }
            let paid = try await send(ride(watts: 201)), copy = try await send(ride(watts: 200.8))
            #expect(!paid.duplicate && paid.method == .performancePower && !paid.baseXP.isEmpty)
            #expect(copy.duplicate && copy.activityID == paid.activityID && copy.baseXP == paid.baseXP)
        }
    }

    @Test("An outing another account has already recorded answers 409, so the app stops sending it")
    func anotherAccountsOutingIsConflict() async throws {
        let app = makeApplication(healthActivities: AnotherAccountsHealthActivityStore(), activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "health_activity_conflict")
            }
        }
    }

    @Test("Another outing under the same submission id answers 409")
    func anotherOutingUnderTheSameIDIsConflict() async throws {
        let app = makeApplication(healthActivities: NoWorkoutHealthActivityStore(), activityScoringEnabled: true)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "health_activity_conflict")
            }
        }
    }

    @Test("An unknown top-level key is refused before the store is ever reached")
    func unknownKeyIsRefused() async throws {
        let store = RecordingHealthActivityStore()
        let app = makeApplication(healthActivities: store, activityScoringEnabled: true)
        let body = """
            {"submissionID":"health-\(Self.uuid)","workoutUUID":"\(Self.uuid)","sourceRevision":1,\
            "activity":"running","startedAt":"2026-09-05T06:10:00Z","endedAt":"2026-09-05T06:30:00Z",\
            "activeSeconds":1200,"distanceMetres":4000,"averageWatts":null,"method":"performanceDistance",\
            "heartRateBaseXP":null,"formulaVersion":6,"unexpectedField":true}
            """
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: body)) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "invalid_request")
            }
        }
        #expect(await store.calls == 0)
    }

    @Test("A heart-rate figure without the heart-rate method is refused")
    func heartRateFigureWithoutHeartRateMethodIsRefused() async throws {
        let store = RecordingHealthActivityStore()
        let app = makeApplication(healthActivities: store, activityScoringEnabled: true)
        let submission = HealthActivitySubmission(
            submissionID: "health-\(Self.uuid)", workoutUUID: Self.uuid, sourceRevision: 1, activity: .tennis,
            startedAt: Self.instant.addingTimeInterval(-3_600), endedAt: Self.instant.addingTimeInterval(-600),
            activeSeconds: 3_000, distanceMetres: nil, averageWatts: nil,
            method: .performanceDistance, heartRateBaseXP: 100, formulaVersion: 6
        )
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(submission))) { response in
                #expect(response.status == .badRequest)
                let error = try Self.decode(response.body, as: ErrorEnvelope.self).error
                #expect(error.code == "health_activity_invalid")
                #expect(error.reason == "heart_rate_figure_without_heart_rate_method")
            }
        }
        #expect(await store.calls == 0)
    }

    @Test("The legacy /awards/derived route is unchanged whichever way the activity flag is set")
    func legacyDerivedRouteIsUnchanged() async throws {
        let source = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
        let legacyBody = """
            {"awardID":"derived-\(Self.uuid)",\
            "source":"\(source.id)","skill":"endurance","xp":1250.5,\
            "occurredAt":"2026-09-05T06:39:00Z","formulaVersion":1}
            """
        for flag in [false, true] {
            let derivedAwards = RecordingDerivedAwardStoreForActivityFlagTest()
            let app = makeApplication(healthActivities: nil, activityScoringEnabled: flag, derivedAwards: derivedAwards)
            try await app.test(.router) { client in
                try await client.execute(uri: "/awards/derived", method: .post,
                                         headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                         body: ByteBuffer(string: legacyBody)) { response in
                    #expect(response.status == .ok)
                }
            }
        }
    }

    private actor RecordingDerivedAwardStoreForActivityFlagTest: DerivedAwardStore {
        func record(_ request: DerivedAwardRequest, source: DerivedAwardSource, receivedAt: Date,
                    for user: UserID) async throws -> DerivedAwardRecordResult {
            .recorded(SkillTotals(skill: .endurance, earned: 1_250.5, granted: 0), xp: request.xp)
        }
    }
}
