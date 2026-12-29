import IronroadPersistence
import GRDB
import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Energy XP routes")
struct RecoveryEnergyXPRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingStore: WorkoutEnergyXPStore {
        let challenges: RecoveryEnergyXPChallengeListPayload
        let result: WorkoutEnergyXPApplyResult
        private var limits: [Int] = []
        private var attestations: [RecoveryEnergyXPAttestationPayload] = []

        init(
            challenges: RecoveryEnergyXPChallengeListPayload,
            result: WorkoutEnergyXPApplyResult
        ) {
            self.challenges = challenges
            self.result = result
        }

        func pendingChallenges(
            limit: Int,
            for user: UserID
        ) -> RecoveryEnergyXPChallengeListPayload {
            limits.append(limit)
            return challenges
        }

        func apply(
            _ attestation: RecoveryEnergyXPAttestationPayload,
            for user: UserID
        ) -> WorkoutEnergyXPApplyResult {
            attestations.append(attestation)
            return result
        }

        func recordedLimits() -> [Int] { limits }
        func recordedAttestations() -> [RecoveryEnergyXPAttestationPayload] {
            attestations
        }
    }

    private func makeApplication(
        store: (any WorkoutEnergyXPStore)?,
        writeKey: String? = Self.writeKey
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
            appWriteAPIKey: writeKey,
            workoutEnergyXP: store
        ))
    }

    @Test("Existing phone body checks a cached score; stale cursor is 412 and closed retries are terminal")
    func realCachedCheckRoute() async throws {
        let database = try IronroadDatabase.inMemory()
        let at = Date(timeIntervalSince1970: 20_000)
        let debit = RecoveryEnergyWorkoutDebit(workoutID: "workout-1", startedAt: at.addingTimeInterval(-600),
            occurredAt: at, title: "Route check", cost: 10, formulaVersion: 1)
        let workout = WorkoutDetailPayload(id: "workout-1", title: "Route check", startedAt: debit.startedAt,
            endedAt: at, attributions: [.init(skill: .chest, xp: 120)], exercises: [
                .init(index: 0, title: "Bench", templateID: "bench", sets: [
                    .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5, distanceMetres: nil,
                        durationSeconds: nil, rpe: nil, attributions: [.init(skill: .chest, xp: 120)], isScored: true, message: nil)
                ])], detailsAvailable: true,
            detailMessage: nil, recoveryEnergyDebit: debit)
        _ = try await SQLiteWorkoutScoreStore(database: database, now: { at }, user: .owner, pilotDropRoll: { 0.999 })
            .commit(workoutID: "workout-1", xpBySkill: [.chest: 120], kind: .earned, occurredAt: at,
                    rollingBests: [:], workout: workout, recoveryEnergyDebit: debit)
        try await database.writer.write { db in
            let input = WorkoutScoringInput(bodyMassAtIngestKilograms: 80, exercises: [
                .init(sourceExerciseIndex: 0, exerciseType: "weight_reps", sets: [.init(sourceSetIndex: 0, effectiveLoadAtIngest: 100)], modifiersBySkill: [:])
            ])
            try db.execute(sql: "INSERT INTO workout_scoring_input(user_id,workout_id,input_json) VALUES ('owner','workout-1',?)",
                arguments: [String(decoding: try JSONEncoder().encode(input), as: UTF8.self)])
        }
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { at })
        let challenge = try #require(try await store.pendingChallenges(limit: 50, for: .owner).challenges.first)
        try await makeApplication(store: store).test(.router) { client in
            for (cursor, balance, expected) in [(Int64(0), 7, HTTPResponse.Status.preconditionFailed), (1, 7, .ok), (1, 48, .ok)] {
                let evidence = RecoveryEnergyXPAttestationPayload(formulaVersion: 1, evidenceVersion: 1,
                    workoutID: "workout-1", challenge: challenge.challenge, preWorkoutBalance: balance,
                    energyRulesVersion: 1, storeInstanceID: "phone", ledgerRevision: 1, workoutCursor: cursor,
                    computedAt: at, evidenceStatus: .complete)
                try await client.execute(uri: "/energy/workouts/workout-1/xp-finalisation", method: .put,
                    headers: [.authorization: Self.writeKey, .contentType: "application/json"], body: Self.body(evidence)) { response in
                    #expect(response.status == expected)
                }
            }
        }
        let disabled = SQLiteRecoveryEnergyXPStore(database: database, checksEnabled: false, now: { at })
        #expect(try await disabled.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty)
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.first { $0.skill == .chest }?.level == 2)
        #expect(totals.first { $0.skill == .chest }?.total == 83)
    }

    @Test("Read key lists pending challenges but cannot write XP")
    func credentialSeparation() async throws {
        let store = RecordingStore(
            challenges: Self.challengeList,
            result: .applied(Self.outcome)
        )
        try await makeApplication(store: store).test(.router) { client in
            try await client.execute(
                uri: "/energy/xp-challenges",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let payload = try JSONDecoder().decode(
                    RecoveryEnergyXPChallengeListPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload == Self.challengeList)
            }

            try await client.execute(
                uri: "/energy/workouts/workout-1/xp-finalisation",
                method: .put,
                headers: [
                    .authorization: Self.readKey,
                    .contentType: "application/json"
                ],
                body: Self.body(Self.attestation)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.recordedLimits() == [50])
        #expect(await store.recordedAttestations().isEmpty)
    }

    @Test("Write key applies the bounded attestation and returns typed evidence")
    func applies() async throws {
        let store = RecordingStore(
            challenges: Self.challengeList,
            result: .applied(Self.outcome)
        )
        try await makeApplication(store: store).test(.router) { client in
            try await client.execute(
                uri: "/energy/workouts/workout-1/xp-finalisation",
                method: .put,
                headers: [
                    .authorization: Self.writeKey,
                    .contentType: "application/json"
                ],
                body: Self.body(Self.attestation)
            ) { response in
                #expect(response.status == .ok)
                let outcome = try JSONDecoder().decode(
                    RecoveryEnergyXPOutcomePayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(outcome == Self.outcome)
            }
        }
        #expect(await store.recordedAttestations() == [Self.attestation])
    }

    @Test("Unavailable evidence returns a typed pending outcome without closing the route")
    func unavailableRemainsPending() async throws {
        let store = RecordingStore(
            challenges: Self.challengeList,
            result: .pending(Self.pendingOutcome)
        )
        let unavailable = RecoveryEnergyXPAttestationPayload(
            workoutID: Self.attestation.workoutID,
            challenge: Self.attestation.challenge,
            preWorkoutBalance: nil,
            energyRulesVersion: Self.attestation.energyRulesVersion,
            storeInstanceID: Self.attestation.storeInstanceID,
            ledgerRevision: Self.attestation.ledgerRevision,
            workoutCursor: Self.attestation.workoutCursor,
            computedAt: Self.attestation.computedAt,
            evidenceStatus: .recoveryUnavailable
        )

        try await makeApplication(store: store).test(.router) { client in
            try await client.execute(
                uri: "/energy/workouts/workout-1/xp-finalisation",
                method: .put,
                headers: [
                    .authorization: Self.writeKey,
                    .contentType: "application/json"
                ],
                body: Self.body(unavailable)
            ) { response in
                #expect(response.status == .ok)
                let outcome = try JSONDecoder().decode(
                    RecoveryEnergyXPOutcomePayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(outcome == Self.pendingOutcome)
            }
        }
        #expect(await store.recordedAttestations() == [unavailable])
    }

    @Test("Path mismatch, malformed evidence, conflicts and missing rows are explicit")
    func rejectsInvalidOrConflictingWrites() async throws {
        for (result, expected): (WorkoutEnergyXPApplyResult, HTTPResponse.Status) in [
            (.conflict, .conflict),
            (.stale, .preconditionFailed),
            (.invalid, .badRequest),
            (.notFound, .notFound)
        ] {
            let store = RecordingStore(
                challenges: Self.challengeList,
                result: result
            )
            try await makeApplication(store: store).test(.router) { client in
                try await client.execute(
                    uri: "/energy/workouts/workout-1/xp-finalisation",
                    method: .put,
                    headers: [
                        .authorization: Self.writeKey,
                        .contentType: "application/json"
                    ],
                    body: Self.body(Self.attestation)
                ) { response in
                    #expect(response.status == expected)
                }
            }
        }

        let store = RecordingStore(
            challenges: Self.challengeList,
            result: .applied(Self.outcome)
        )
        try await makeApplication(store: store).test(.router) { client in
            for (uri, body) in [
                ("/energy/workouts/different/xp-finalisation", Self.body(Self.attestation)),
                ("/energy/workouts/workout-1/xp-finalisation", ByteBuffer(string: "{}"))
            ] {
                try await client.execute(
                    uri: uri,
                    method: .put,
                    headers: [
                        .authorization: Self.writeKey,
                        .contentType: "application/json"
                    ],
                    body: body
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }
        }
    }

    @Test("Missing write configuration is unavailable, never read-key mutation")
    func missingWriteConfiguration() async throws {
        let store = RecordingStore(
            challenges: Self.challengeList,
            result: .applied(Self.outcome)
        )
        try await makeApplication(store: store, writeKey: nil).test(.router) { client in
            try await client.execute(
                uri: "/energy/workouts/workout-1/xp-finalisation",
                method: .put,
                headers: [.authorization: Self.readKey],
                body: Self.body(Self.attestation)
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    private static let challengeList = RecoveryEnergyXPChallengeListPayload(
        challenges: [RecoveryEnergyXPChallengePayload(
            workoutID: "workout-1",
            challenge: "challenge-1",
            debitSequence: 4,
            requiredDebitCursor: 4,
            startedAt: Date(timeIntervalSince1970: 10_000)
        )]
    )

    private static let attestation = RecoveryEnergyXPAttestationPayload(
        workoutID: "workout-1",
        challenge: "challenge-1",
        preWorkoutBalance: 9,
        energyRulesVersion: 1,
        storeInstanceID: "store-1",
        ledgerRevision: 8,
        workoutCursor: 4,
        computedAt: Date(timeIntervalSince1970: 11_000),
        evidenceStatus: .complete
    )

    private static let outcome = RecoveryEnergyXPOutcomePayload(
        status: .applied,
        preWorkoutBalance: 9,
        tier: .exhausted,
        multiplier: .init(numerator: 1, denominator: 4),
        formulaVersion: 1,
        baseXP: 120,
        awardedXP: 30
    )

    private static let pendingOutcome = RecoveryEnergyXPOutcomePayload(
        status: .pending,
        preWorkoutBalance: nil,
        tier: nil,
        multiplier: .init(numerator: 1, denominator: 1),
        formulaVersion: 1,
        baseXP: 120,
        awardedXP: 120
    )

    private static func body<T: Encodable>(_ value: T) -> ByteBuffer {
        let data = try! JSONEncoder().encode(value)
        return ByteBuffer(data: data)
    }
}
