import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Logging
import Testing

@testable import IronroadServer

private let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
private let webhookPath = "/webhooks/hevy"
private let readAPIKey = "test-read-key-at-least-32-characters"
private let appWriteAPIKey = "test-write-key-at-least-32-characters"

private func benchTemplate() -> HevyExerciseTemplate {
    HevyExerciseTemplate(
        id: "t1",
        title: "Bench Press",
        type: "weight_reps",
        primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps],
        isCustom: false
    )
}

private func benchWorkout(id: String) -> HevyWorkout {
    HevyWorkout(
        id: id,
        startTime: "2026-09-01T10:00:00Z",
        exercises: [
            HevyExercise(
                title: "Bench Press",
                exerciseTemplateID: "t1",
                sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
            )
        ]
    )
}

private struct StubTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        ids.contains("t1") ? ["t1": benchTemplate()] : [:]
    }
}

/// Records only the workoutIDs it is given on the five-parameter `commit`;
/// the wider overloads come from `WorkoutScoreStore`'s protocol extension.
private actor RecordingScoreStore: WorkoutScoreStore {
    private(set) var committedWorkoutIDs: [String] = []

    func bests(forExerciseIDs ids: [String]) async throws -> [String: LiftingXP.RollingBest] {
        [:]
    }

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest]
    ) async throws {
        committedWorkoutIDs.append(workoutID)
    }
}

private struct EmptyWorkoutHistoryStore: WorkoutHistoryStore {
    func recentWorkouts(limit: Int, for user: UserID) async throws -> [WorkoutSummaryPayload] {
        []
    }

    func workout(id: String, for user: UserID) async throws -> WorkoutDetailPayload? {
        nil
    }
}

private struct EmptySkillLedgerStore: SkillLedgerStore {
    func entries(for skill: Skill, awardLimit: Int, includeDecayEvents: Bool, user: UserID) async throws -> SkillLedgerPage {
        SkillLedgerPage(entries: [], hasMore: false)
    }
}

private struct EmptyEquipmentStore: EquipmentStore {
    func state(for user: UserID) async throws -> EquipmentStatePayload {
        .empty
    }

    func update(
        slot: EquipmentSlot,
        itemID: EquipmentItemID?,
        copyID: String?,
        at date: Date,
        for user: UserID
    ) async throws -> EquipmentSlotUpdateResult {
        .itemNotOwned
    }

    func discard(copyID: String, at date: Date, for user: UserID) async throws -> EquipmentDiscardResult {
        .notFound
    }
}

private struct EmptyWorkoutEnergyDebitStore: WorkoutEnergyDebitStore {
    func debits(
        after sequence: Int64,
        limit: Int,
        for user: UserID
    ) async throws -> RecoveryEnergyWorkoutDebitPagePayload {
        RecoveryEnergyWorkoutDebitPagePayload(debits: [], nextCursor: 0, hasMore: false)
    }
}

private struct EmptyWorkoutEnergyXPStore: WorkoutEnergyXPStore {
    func pendingChallenges(
        limit: Int,
        for user: UserID
    ) async throws -> RecoveryEnergyXPChallengeListPayload {
        RecoveryEnergyXPChallengeListPayload(challenges: [])
    }

    func apply(
        _ attestation: RecoveryEnergyXPAttestationPayload,
        for user: UserID
    ) async throws -> WorkoutEnergyXPApplyResult {
        .notFound
    }
}

private struct EmptyWorkoutEnergyXPTimeoutStore: WorkoutEnergyXPTimeoutStore {
    func finalizeExpired(at instant: Date, limit: Int) async throws -> WorkoutEnergyXPTimeoutBatch {
        WorkoutEnergyXPTimeoutBatch(finalizedCount: 0, hasMore: false)
    }
}

private struct EmptySkillDecayStore: SkillDecayStore {
    func evaluate(at now: Date, for user: UserID) async throws -> SkillDecayBatch {
        SkillDecayBatch(appendedRowCount: 0, totalXPRemoved: 0)
    }

    func decayedBySkill(for user: UserID) async throws -> [Skill: Double] { [:] }
}

private struct EmptyBagStore: BagStore {
    func bag(for user: UserID) async throws -> BagPayload { .empty }
    func wear(itemID: ItemID?, slot: WornSlot, levelsBySkill: [Skill: Int],
              at date: Date, for user: UserID) async throws -> BagUpdateResult { .updated(.empty) }
    func repair(_ request: GearRepairRequest, at date: Date, for user: UserID) async throws -> GearRepairResult { .repaired(.empty) }
    func pile(at date: Date, for user: UserID) async throws -> PilePayload { .empty }
    func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload { .empty }
}

private struct EmptyReconciliationStore: ReconciliationStore {
    func cursor(for user: UserID) async throws -> ReconciliationCursor? { nil }
    func scoringFacts(workoutIDs: [String], for user: UserID) async throws -> [String: ScoringFact] { [:] }
    func record(_ revisions: [WorkoutRevision], observedAt: Date, for user: UserID) async throws {}
    func advanceCursor(to since: Date, lastPassAt: Date, for user: UserID) async throws {}
    func list(for user: UserID) async throws -> ReconciliationPayload {
        ReconciliationPayload(lastPassAt: nil, since: nil, revisions: [])
    }
}

/// Reports fixed measurements, unconditionally — for pinning `/health/report`
/// behaviour that depends on what `ServerComposition.build` itself decides
/// (fixer pass M3), rather than on anything a real store would compute.
private struct FixedMonitoringStore: MonitoringStore {
    let measurements: MonitoringMeasurements
    func measure(at now: Date, for user: UserID) async throws -> MonitoringMeasurements { measurements }
}

private func emptyWorkoutEvents(since: Date, page: Int, pageSize: Int) async throws -> HevyPage<HevyWorkoutEvent> {
    HevyPage(page: page, pageCount: page, items: [])
}

private func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("server-composition-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func makeSettings(archiveDirectory: URL, energyChecksEnabled: Bool = true, energyCheckIntervalSeconds: Int = 300,
                          activityScoringEnabled: Bool = true, scoringVersion: ScoringVersion = .current) -> ServerSettings {
    ServerSettings(
        webhookSecret: webhookSecret,
        webhookPath: webhookPath,
        readAPIKey: readAPIKey,
        appWriteAPIKey: appWriteAPIKey,
        bodyMassKilograms: 80,
        failedIngestRetryInterval: .seconds(300),
        energyXPDeadlinePolicy: .default,
        energyChecksEnabled: energyChecksEnabled,
        energyCheckIntervalSeconds: energyCheckIntervalSeconds,
        archiveDirectory: archiveDirectory,
        // Task 6 (stage 5 plan): ScoringVersion.current now carries activity
        // rules, and ServerComposition.build refuses to boot that mismatched
        // against the flag (review finding 15) — matches production's own
        // fly.toml post switch-on.
        activityScoringEnabled: activityScoringEnabled,
        scoringVersion: scoringVersion
    )
}

private func makeStores(
    ingestLedger: any IngestLedger = InMemoryIngestLedger(),
    workoutScores: any WorkoutScoreStore = RecordingScoreStore(),
    energyCheckSweep: (any RecoveryEnergyCheckSweepStore)? = nil,
    monitoring: (any MonitoringStore)? = nil
) -> ServerStores {
    ServerStores(
        ingestLedger: ingestLedger,
        skillXP: InMemorySkillXPStore(),
        workoutScores: workoutScores,
        exerciseTemplates: StubTemplates(),
        workoutHistory: EmptyWorkoutHistoryStore(),
        skillLedger: EmptySkillLedgerStore(),
        equipment: EmptyEquipmentStore(),
        workoutEnergyDebits: EmptyWorkoutEnergyDebitStore(),
        workoutEnergyXP: EmptyWorkoutEnergyXPStore(),
        workoutEnergyXPTimeouts: EmptyWorkoutEnergyXPTimeoutStore(),
        energyCheckSweep: energyCheckSweep,
        monitoring: monitoring
    )
}

@Suite("Server composition")
struct ServerCompositionTests {
    @Test("The composed router serves liveness and the webhook path")
    func servesLivenessAndWebhook() async throws {
        let ledger = InMemoryIngestLedger()
        let scoreStore = RecordingScoreStore()
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        let composition = try await ServerComposition.build(
            stores: makeStores(ingestLedger: ledger, workoutScores: scoreStore),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )

        try await Application(router: composition.router).test(.router) { client in
            try await client.execute(uri: "/health", method: .get) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(
                uri: webhookPath,
                method: .post,
                headers: [.authorization: webhookSecret],
                body: ByteBuffer(string: #"{"workoutId":"w1"}"#)
            ) { response in
                #expect(response.status == .ok)
            }
        }

        await composition.runner.drain()
        #expect(await scoreStore.committedWorkoutIDs == ["w1"])
        if case .completed = await ledger.status(workoutID: "w1") {} else {
            Issue.record("Expected workout w1 to be marked completed")
        }
    }

    @Test("Composition recovers interrupted ingest before returning")
    func recoversInterruptedIngest() async throws {
        let ledger = InMemoryIngestLedger()
        _ = try await ledger.claim(workoutID: "w-old")
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        let composition = try await ServerComposition.build(
            stores: makeStores(ingestLedger: ledger),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )

        #expect(composition.recoveredWorkoutIDs == ["w-old"])
        await composition.runner.drain()
        if case .completed = await ledger.status(workoutID: "w-old") {} else {
            Issue.record("Expected recovered workout w-old to be marked completed")
        }
    }

    @Test(arguments: [0, 47, 300])
    func energySweepRequiresEnabledFlagAndPositiveCadence(seconds: Int) async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        for enabled in [false, true] {
            let composition = try await ServerComposition.build(
                stores: makeStores(energyCheckSweep: CompositionCheckSweep()),
                settings: makeSettings(archiveDirectory: archiveDirectory, energyChecksEnabled: enabled, energyCheckIntervalSeconds: seconds),
                fetchWorkout: { id in benchWorkout(id: id) }, currentUser: SingleOwnerUserResolver(),
                logger: Logger(label: "test.energy-check-composition"))
            #expect(composition.services.contains { $0 is RecoveryEnergyCheckService } == (enabled && seconds > 0))
        }
    }

    @Test("The boot check asks for activity scoring under the version the settings carry, whichever is current")
    func activityGateReadsTheSettingsVersion() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        func build(_ version: ScoringVersion, activityScoringEnabled: Bool) async throws {
            _ = try await ServerComposition.build(
                stores: makeStores(),
                settings: makeSettings(archiveDirectory: archiveDirectory, activityScoringEnabled: activityScoringEnabled, scoringVersion: version),
                fetchWorkout: { id in benchWorkout(id: id) }, currentUser: SingleOwnerUserResolver(),
                logger: Logger(label: "test.activity-gate-composition"))
        }
        // v5 is the last version with no activity rules, so it needs no flag.
        try await build(.v5, activityScoringEnabled: false)
        for version in [ScoringVersion.v7, .v8] {
            try await build(version, activityScoringEnabled: true)
            await #expect(throws: ServerCompositionError.activityScoringVersionAheadOfFlag) {
                try await build(version, activityScoringEnabled: false)
            }
        }
    }

    @Test("Composition supplies both background services")
    func suppliesBothBackgroundServices() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        let composition = try await ServerComposition.build(
            stores: makeStores(),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )

        #expect(composition.services.count == 2)
        #expect(composition.services.contains { $0 is FailedWorkoutRetryService })
        #expect(composition.services.contains { $0 is RecoveryEnergyXPTimeoutService })
    }

    /// Accepts every award, so only the diaries' part of the route is seen.
    private struct AcceptingDerivedAwardStore: DerivedAwardStore {
        func record(_ request: DerivedAwardRequest, source: DerivedAwardSource, receivedAt: Date,
                    for user: UserID) async throws -> DerivedAwardRecordResult {
            .recorded(SkillTotals(skill: request.skill, earned: request.xp, granted: 0), xp: request.xp)
        }
    }

    /// Counts reads, each taking as long as `judging` does; nothing in these
    /// tests writes a diary.
    private actor CountingDiaryStore: DiaryStore {
        private(set) var readers: [UserID] = []
        private let judging: @Sendable () async throws -> Void
        init(judging: @escaping @Sendable () async throws -> Void = {}) { self.judging = judging }

        func diaries(at date: Date, for user: UserID) async throws -> DiariesPayload {
            readers.append(user)
            try await judging()
            return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [], notices: [])
        }
        func recordOutings(_ submission: DiaryOutingSubmission, at date: Date,
                           for user: UserID) async throws -> DiaryOutingReceipt { throw DiaryStoreError.unavailable }
        func acknowledge(_ request: DiaryAcknowledgement, at date: Date,
                         for user: UserID) async throws -> DiaryAcknowledgementReceipt { throw DiaryStoreError.unavailable }
        func claimReward(diary: DiaryID, tier: DiaryTier, at date: Date,
                         for user: UserID) async throws -> DiaryRewardClaimReceipt { throw DiaryStoreError.unavailable }
        func strike(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload {
            throw DiaryStoreError.unavailable
        }
        func restore(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload {
            throw DiaryStoreError.unavailable
        }
    }

    private func makeAwardComposition(
        diaries: CountingDiaryStore, archiveDirectory: URL,
        diariesEnabled: Bool = true, diaryPushEnabled: Bool = true,
        logger: Logger = Logger(label: "test.server-composition")
    ) async throws -> ServerComposition {
        try await ServerComposition.build(
            stores: ServerStores(
                ingestLedger: InMemoryIngestLedger(),
                skillXP: InMemorySkillXPStore(),
                workoutScores: RecordingScoreStore(),
                exerciseTemplates: StubTemplates(),
                workoutHistory: EmptyWorkoutHistoryStore(),
                skillLedger: EmptySkillLedgerStore(),
                equipment: EmptyEquipmentStore(),
                workoutEnergyDebits: EmptyWorkoutEnergyDebitStore(),
                workoutEnergyXP: EmptyWorkoutEnergyXPStore(),
                workoutEnergyXPTimeouts: EmptyWorkoutEnergyXPTimeoutStore(),
                derivedAwards: AcceptingDerivedAwardStore(),
                diaries: diaries
            ),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            diariesEnabled: diariesEnabled,
            diaryPushEnabled: diaryPushEnabled,
            logger: logger
        )
    }

    /// Posts one mindful award and returns once it is answered.
    private func postMindfulAward(to composition: ServerComposition) async throws {
        try await Application(router: composition.router).test(.router) { client in
            try await client.execute(
                uri: "/awards/derived", method: .post,
                headers: [.authorization: appWriteAPIKey, .contentType: "application/json"],
                body: ByteBuffer(string: """
                    {"awardID":"derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2","source":"healthkit.mindful-minutes",\
                    "skill":"prayer","xp":1360,"occurredAt":"2026-09-05T06:39:00Z","formulaVersion":7}
                    """)
            ) { response in
                #expect(response.status == .ok)
                let receipt = try APIJSONCoding.decode(
                    DerivedAwardReceiptPayload.self, from: Data(response.body.readableBytesView))
                #expect(receipt.duplicate == false)
                #expect(receipt.skillAfter.earnedXP == 1_360)
            }
        }
    }

    @Test("A mindful award has the diaries judged as it arrives only when diaries and their push are both on",
          arguments: [(true, true), (true, false), (false, true), (false, false)])
    func mindfulAwardJudgesDiariesBehindBothFlags(diariesEnabled: Bool, diaryPushEnabled: Bool) async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        let diaries = CountingDiaryStore()
        let composition = try await makeAwardComposition(
            diaries: diaries, archiveDirectory: archiveDirectory,
            diariesEnabled: diariesEnabled, diaryPushEnabled: diaryPushEnabled)

        try await postMindfulAward(to: composition)
        await composition.runner.drain()
        #expect(await diaries.readers == (diariesEnabled && diaryPushEnabled ? [.owner] : []))
    }

    private actor Steps {
        private(set) var taken: [String] = []
        func take(_ step: String) { taken.append(step) }
    }

    @Test("A mindful award is answered without waiting for the diaries to be judged")
    func mindfulAwardDoesNotWaitForTheDiaries() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        let steps = Steps()
        let diaries = CountingDiaryStore(judging: {
            // Lasts until the award is answered. Five seconds at most, so an
            // answer that waits for this fails the test rather than hang it.
            for _ in 0..<500 {
                guard await steps.taken.isEmpty else { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            await steps.take("judged")
        })
        let composition = try await makeAwardComposition(diaries: diaries, archiveDirectory: archiveDirectory)

        try await postMindfulAward(to: composition)
        await steps.take("answered")
        await composition.runner.drain()
        let taken = await steps.taken
        #expect(taken == ["answered", "judged"])
    }

    @Test("A mindful award still answers as recorded, and the failure is logged, when judging the diaries throws")
    func diaryFailureNeverFailsTheAward() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        let logs = LogCapture()
        let diaries = CountingDiaryStore(judging: { throw DiaryStoreError.unavailable })
        let composition = try await makeAwardComposition(
            diaries: diaries, archiveDirectory: archiveDirectory, logger: logs.logger)

        try await postMindfulAward(to: composition)
        await composition.runner.drain()
        #expect(await diaries.readers == [.owner])
        #expect(logs.lines.count { $0.contains("Diary materialisation after a mindful award failed") } == 1)
    }

    @Test("A decay store adds a third background service; without one, still just the two")
    func skillDecayServiceIsOptional() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        let withDecay = try await ServerComposition.build(
            stores: ServerStores(
                ingestLedger: InMemoryIngestLedger(),
                skillXP: InMemorySkillXPStore(),
                workoutScores: RecordingScoreStore(),
                exerciseTemplates: StubTemplates(),
                workoutHistory: EmptyWorkoutHistoryStore(),
                skillLedger: EmptySkillLedgerStore(),
                equipment: EmptyEquipmentStore(),
                workoutEnergyDebits: EmptyWorkoutEnergyDebitStore(),
                workoutEnergyXP: EmptyWorkoutEnergyXPStore(),
                workoutEnergyXPTimeouts: EmptyWorkoutEnergyXPTimeoutStore(),
                skillDecay: EmptySkillDecayStore()
            ),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )
        #expect(withDecay.services.count == 3)
        #expect(withDecay.services.contains { $0 is SkillDecayService })

        let withoutDecay = try await ServerComposition.build(
            stores: makeStores(),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )
        #expect(withoutDecay.services.count == 2)
        #expect(!withoutDecay.services.contains { $0 is SkillDecayService })
    }

    @Test("Reconciliation needs a store, a fetch closure and a positive interval, all three")
    func reconciliationServiceRequiresStoreClosureAndPositiveInterval() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        func stores() -> ServerStores {
            ServerStores(
                ingestLedger: InMemoryIngestLedger(),
                skillXP: InMemorySkillXPStore(),
                workoutScores: RecordingScoreStore(),
                exerciseTemplates: StubTemplates(),
                workoutHistory: EmptyWorkoutHistoryStore(),
                skillLedger: EmptySkillLedgerStore(),
                equipment: EmptyEquipmentStore(),
                workoutEnergyDebits: EmptyWorkoutEnergyDebitStore(),
                workoutEnergyXP: EmptyWorkoutEnergyXPStore(),
                workoutEnergyXPTimeouts: EmptyWorkoutEnergyXPTimeoutStore(),
                reconciliation: EmptyReconciliationStore()
            )
        }

        // A store, a closure and a positive interval (the default settings'
        // six hours): the service is appended.
        let complete = try await ServerComposition.build(
            stores: stores(),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            fetchWorkoutEvents: emptyWorkoutEvents,
            logger: Logger(label: "test.server-composition")
        )
        #expect(complete.services.contains { $0 is WorkoutReconciliationService })

        // A store and a positive interval, but no fetch closure: absent.
        let noClosure = try await ServerComposition.build(
            stores: stores(),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )
        #expect(!noClosure.services.contains { $0 is WorkoutReconciliationService })

        // A store and a closure, but `0` — the documented disable switch —
        // for the interval: absent.
        let zeroInterval = ServerSettings(
            webhookSecret: webhookSecret,
            webhookPath: webhookPath,
            readAPIKey: readAPIKey,
            appWriteAPIKey: appWriteAPIKey,
            bodyMassKilograms: 80,
            failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default,
            archiveDirectory: archiveDirectory,
            workoutReconciliationInterval: .zero,
            activityScoringEnabled: true
        )
        let disabled = try await ServerComposition.build(
            stores: stores(),
            settings: zeroInterval,
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            fetchWorkoutEvents: emptyWorkoutEvents,
            logger: Logger(label: "test.server-composition")
        )
        #expect(!disabled.services.contains { $0 is WorkoutReconciliationService })
    }

    @Test("An invalid clueScrollRules value fails build(), proving validate() is reached (fixer pass M2+M3)")
    func invalidClueScrollRulesFailsBuild() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        var badRules = ClueScrollRules.default
        badRules.maximumChance = 0
        let settings = ServerSettings(
            webhookSecret: webhookSecret,
            webhookPath: webhookPath,
            readAPIKey: readAPIKey,
            appWriteAPIKey: appWriteAPIKey,
            bodyMassKilograms: 80,
            failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default,
            archiveDirectory: archiveDirectory,
            clueScrollRules: badRules,
            activityScoringEnabled: true
        )

        await #expect(throws: ClueScrollRules.ValidationError.invalidMaximumChance) {
            _ = try await ServerComposition.build(
                stores: makeStores(),
                settings: settings,
                fetchWorkout: { id in benchWorkout(id: id) },
                currentUser: SingleOwnerUserResolver(),
                logger: Logger(label: "test.server-composition")
            )
        }
    }

    @Test("An invalid monitoringThresholds value fails build(), proving validate() is reached (fixer pass L6)")
    func invalidMonitoringThresholdsFailsBuild() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        // warn >= critical, the same shape `invalidClueScrollRulesFailsBuild`
        // pins for `ClueScrollRules`.
        let badThresholds = MonitoringThresholds(failedIngestsWarnCount: 5, failedIngestsCriticalCount: 5)
        let settings = ServerSettings(
            webhookSecret: webhookSecret,
            webhookPath: webhookPath,
            readAPIKey: readAPIKey,
            appWriteAPIKey: appWriteAPIKey,
            bodyMassKilograms: 80,
            failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default,
            archiveDirectory: archiveDirectory,
            monitoringThresholds: badThresholds,
            activityScoringEnabled: true
        )

        await #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.failedIngests)) {
            _ = try await ServerComposition.build(
                stores: makeStores(),
                settings: settings,
                fetchWorkout: { id in benchWorkout(id: id) },
                currentUser: SingleOwnerUserResolver(),
                logger: Logger(label: "test.server-composition")
            )
        }
    }

    @Test("""
    reconciliationStale reports unconfigured when the reconciliation service itself is not built, \
    even if the monitoring store's own interval says otherwise (fixer pass M3)
    """)
    func reconciliationStaleFollowsWhetherServiceIsBuilt() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        // The store's own measurements say "configured, never passed, and
        // long overdue" — exactly what a real deployment would report if
        // `Entrypoint` always threaded the interval (and a process start far
        // in the past) into `SQLiteStoreSet` regardless of whether the
        // service ends up built. `reconciliationReferenceAt` decades ago
        // guarantees this would evaluate `critical` on its own (fixer pass
        // M3's own fallback), so this test actually exercises the
        // `reconciliationConfigured` override rather than merely happening
        // to land on `ok` regardless of it.
        let measurements = MonitoringMeasurements(
            reconciliationLastPassAt: nil,
            reconciliationIntervalSeconds: 21_600,
            reconciliationReferenceAt: Date(timeIntervalSince1970: 0)
        )
        let stores = ServerStores(
            ingestLedger: InMemoryIngestLedger(),
            skillXP: InMemorySkillXPStore(),
            workoutScores: RecordingScoreStore(),
            exerciseTemplates: StubTemplates(),
            workoutHistory: EmptyWorkoutHistoryStore(),
            skillLedger: EmptySkillLedgerStore(),
            equipment: EmptyEquipmentStore(),
            workoutEnergyDebits: EmptyWorkoutEnergyDebitStore(),
            workoutEnergyXP: EmptyWorkoutEnergyXPStore(),
            workoutEnergyXPTimeouts: EmptyWorkoutEnergyXPTimeoutStore(),
            reconciliation: EmptyReconciliationStore(),
            monitoring: FixedMonitoringStore(measurements: measurements)
        )

        // No `fetchWorkoutEvents`: `WorkoutReconciliationService` itself is
        // never built (the `noClosure` case already proven above), even
        // though a store and a positive interval are both present.
        let composition = try await ServerComposition.build(
            stores: stores,
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )
        #expect(!composition.services.contains { $0 is WorkoutReconciliationService })

        try await Application(router: composition.router).test(.router) { client in
            try await client.execute(
                uri: "/health/report", method: .get, headers: [.authorization: readAPIKey]
            ) { response in
                #expect(response.status == .ok)
                let payload = try APIJSONCoding.decode(
                    MonitoringReportPayload.self, from: Data(buffer: response.body)
                )
                let reconciliationStale = try #require(
                    payload.signals.first { $0.id == .reconciliationStale }
                )
                #expect(reconciliationStale.status == .ok)
                #expect(reconciliationStale.value == nil)
            }
        }
    }

    @Test("The heartbeat runs only with both an address and a monitoring store")
    func healthHeartbeatNeedsAnAddressAndAStore() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        let send: HealthHeartbeatService.Send = { 200 }

        for (hasAddress, hasStore) in [(false, false), (true, false), (false, true), (true, true)] {
            let composition = try await ServerComposition.build(
                stores: makeStores(
                    monitoring: hasStore ? FixedMonitoringStore(measurements: MonitoringMeasurements()) : nil
                ),
                settings: makeSettings(archiveDirectory: archiveDirectory),
                fetchWorkout: { id in benchWorkout(id: id) },
                currentUser: SingleOwnerUserResolver(),
                sendHealthHeartbeat: hasAddress ? send : nil,
                logger: Logger(label: "test.server-composition")
            )
            #expect(composition.services.count == (hasAddress && hasStore ? 3 : 2))
            #expect(composition.services.contains { $0 is HealthHeartbeatService } == (hasAddress && hasStore))
        }
    }

    @Test("The heartbeat and the report route share one warn gate: a warning both see is logged once")
    func heartbeatAndRouteShareOneWarnGate() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        let logs = LogCapture()
        let composition = try await ServerComposition.build(
            stores: makeStores(
                monitoring: FixedMonitoringStore(measurements: MonitoringMeasurements(deadLetterPushes: 1))
            ),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            now: { Date(timeIntervalSince1970: 2_000_000_000) },
            sendHealthHeartbeat: { 200 },
            logger: logs.logger
        )
        let heartbeat = try #require(composition.services.lazy.compactMap { $0 as? HealthHeartbeatService }.first)
        func warnings() -> Int { logs.lines.count { $0.contains("Monitoring report has warning signals") } }

        var failureLoggedAt: Date?
        await heartbeat.beat(failureLoggedAt: &failureLoggedAt)
        #expect(warnings() == 1)

        try await Application(router: composition.router).test(.router) { client in
            try await client.execute(
                uri: "/health/report", method: .get, headers: [.authorization: readAPIKey]
            ) { response in
                #expect(response.status == .ok)
            }
        }
        #expect(warnings() == 1)
    }

    @Test("The injected clock stamps the raw-body archive")
    func injectedClockStampsArchive() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }
        let instant = Date(timeIntervalSince1970: 1_000)

        let composition = try await ServerComposition.build(
            stores: makeStores(),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            now: { instant },
            logger: Logger(label: "test.server-composition")
        )

        try await Application(router: composition.router).test(.router) { client in
            try await client.execute(
                uri: webhookPath,
                method: .post,
                headers: [.authorization: webhookSecret],
                body: ByteBuffer(string: "not json")
            ) { response in
                #expect(response.status == .ok)
            }
        }

        let files = try FileManager.default.contentsOfDirectory(
            at: archiveDirectory,
            includingPropertiesForKeys: nil
        )
        #expect(files.count == 1)
        let fileURL = try #require(files.first)
        let data = try Data(contentsOf: fileURL)
        let json = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(json["receivedAt"] as? String == "1970-01-01T00:16:40Z")
    }

    @Test("The read key authenticates a read route but is rejected on a write route")
    func readKeyCannotAuthenticateWrites() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        let composition = try await ServerComposition.build(
            stores: makeStores(),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )

        try await Application(router: composition.router).test(.router) { client in
            // `readAPIKey` and `appWriteAPIKey` are two same-typed `String`s
            // passed positionally to `WebhookRouter.build`; transposing them
            // would compile cleanly and silently grant the read key mutation
            // rights, so this drives both an authenticated read and an
            // authenticated write through the composed router rather than
            // trusting the wiring by inspection.
            try await client.execute(
                uri: "/skills",
                method: .get,
                headers: [.authorization: readAPIKey]
            ) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(
                uri: "/equipment/slots/weapon",
                method: .put,
                headers: [.authorization: readAPIKey],
                body: ByteBuffer(string: #"{"itemID":null}"#)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }

        await composition.runner.drain()
    }

    @Test("The composition forwards the bag store, and serves 503 without one")
    func forwardsTheBagStore() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        let without = try await ServerComposition.build(
            stores: makeStores(),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )
        try await Application(router: without.router).test(.router) { client in
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: readAPIKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }

        let stores = ServerStores(
            ingestLedger: InMemoryIngestLedger(),
            skillXP: InMemorySkillXPStore(),
            workoutScores: RecordingScoreStore(),
            exerciseTemplates: StubTemplates(),
            workoutHistory: EmptyWorkoutHistoryStore(),
            skillLedger: EmptySkillLedgerStore(),
            equipment: EmptyEquipmentStore(),
            workoutEnergyDebits: EmptyWorkoutEnergyDebitStore(),
            workoutEnergyXP: EmptyWorkoutEnergyXPStore(),
            workoutEnergyXPTimeouts: EmptyWorkoutEnergyXPTimeoutStore(),
            bag: EmptyBagStore()
        )
        let with = try await ServerComposition.build(
            stores: stores,
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )
        try await Application(router: with.router).test(.router) { client in
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: readAPIKey]) { response in
                #expect(response.status == .ok)
            }
        }
    }
}

private struct CompositionCheckSweep: RecoveryEnergyCheckSweepStore {
    func reestimateOpen(at now: Date, limit: Int, cursor: RecoveryEnergyCheckCursor?) async throws -> RecoveryEnergyCheckBatch {
        .init(attemptedCount: 0, changedCount: 0, continuation: nil)
    }
}
