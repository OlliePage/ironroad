import FitnessXPCore
@testable import FitnessXPAppOrchestration
import Foundation
import Testing

@Suite("Recovery Energy refresh orchestration")
struct RecoveryEnergyRefreshOrchestrationTests {
    @Test("A stable missing app-write key leaves XP pending without a refresh loop")
    func stableMissingWriteKeyDoesNotQueue() {
        var orchestration = RecoveryEnergyRefreshOrchestration()
        let identity = RecoveryEnergyRefreshOrchestration.Identity(
            scope: "https://fitness.example",
            configurationVersion: 7
        )
        var passes = 0

        repeat {
            passes += 1
            orchestration.beginPass()
            let disposition = orchestration.xpConfigurationDisposition(
                refreshIdentity: identity,
                activeScope: identity.scope,
                currentScope: identity.scope,
                currentConfigurationVersion: identity.configurationVersion,
                hasReadConfiguration: true,
                hasWriteConfiguration: false,
                readAndWriteURLsMatch: false
            )
            #expect(disposition == .leavePending)
        } while orchestration.refreshQueued && passes < 3

        #expect(passes == 1)
        #expect(!orchestration.refreshQueued)
        #expect(orchestration.queuedReason == nil)
    }

    @Test("Only scope or configuration drift restarts XP finalization")
    func realIdentityDriftQueues() {
        let identity = RecoveryEnergyRefreshOrchestration.Identity(
            scope: "https://fitness.example",
            configurationVersion: 7
        )
        var configurationDrift = RecoveryEnergyRefreshOrchestration()
        configurationDrift.beginPass()
        #expect(configurationDrift.xpConfigurationDisposition(
            refreshIdentity: identity,
            activeScope: identity.scope,
            currentScope: identity.scope,
            currentConfigurationVersion: 8,
            hasReadConfiguration: true,
            hasWriteConfiguration: false,
            readAndWriteURLsMatch: false
        ) == .restartForDrift)
        #expect(configurationDrift.refreshQueued)
        #expect(configurationDrift.queuedReason == .configurationDrift)

        var scopeDrift = RecoveryEnergyRefreshOrchestration()
        scopeDrift.beginPass()
        #expect(scopeDrift.xpConfigurationDisposition(
            refreshIdentity: identity,
            activeScope: "https://other.example",
            currentScope: identity.scope,
            currentConfigurationVersion: 7,
            hasReadConfiguration: true,
            hasWriteConfiguration: true,
            readAndWriteURLsMatch: true
        ) == .restartForDrift)
        #expect(scopeDrift.refreshQueued)
        #expect(scopeDrift.queuedReason == .scopeDrift)

        var stableMismatch = RecoveryEnergyRefreshOrchestration()
        stableMismatch.beginPass()
        #expect(stableMismatch.xpConfigurationDisposition(
            refreshIdentity: identity,
            activeScope: identity.scope,
            currentScope: identity.scope,
            currentConfigurationVersion: 7,
            hasReadConfiguration: true,
            hasWriteConfiguration: true,
            readAndWriteURLsMatch: false
        ) == .leavePending)
        #expect(!stableMismatch.refreshQueued)
    }

    @Test("Both persisted sleep setting transitions request a full refresh")
    func sleepEnableAndDisableQueueFullRefresh() {
        var orchestration = RecoveryEnergyRefreshOrchestration()
        orchestration.beginPass()
        let enabledRefresh = orchestration.queueFullRefreshAfterPersistedSleepChange(
            from: false,
            to: true
        )
        #expect(enabledRefresh)
        #expect(orchestration.refreshQueued)
        #expect(orchestration.queuedReason == .sleepSettingChanged)

        orchestration.beginPass()
        let disabledRefresh = orchestration.queueFullRefreshAfterPersistedSleepChange(
            from: true,
            to: false
        )
        #expect(disabledRefresh)
        #expect(orchestration.refreshQueued)
        #expect(orchestration.queuedReason == .sleepSettingChanged)

        orchestration.beginPass()
        let unchangedRefresh = orchestration.queueFullRefreshAfterPersistedSleepChange(
            from: false,
            to: false
        )
        #expect(!unchangedRefresh)
        #expect(!orchestration.refreshQueued)
    }

    @Test("A cursor that advances past a challenge causes a challenge re-fetch")
    func challengeCursorRaceDisposition() {
        #expect(RecoveryEnergyRefreshOrchestration.challengeCursorDisposition(
            localCursor: 11,
            requiredCursor: 12
        ) == .drainWorkoutDebits)
        #expect(RecoveryEnergyRefreshOrchestration.challengeCursorDisposition(
            localCursor: 12,
            requiredCursor: 12
        ) == .finalize)
        #expect(RecoveryEnergyRefreshOrchestration.challengeCursorDisposition(
            localCursor: 13,
            requiredCursor: 12
        ) == .refetchChallenges)
    }

    @Test("A continuously moving challenge feed has a deterministic cap")
    func movingChallengeFeedIsBounded() {
        var budget = RecoveryEnergyXPChallengePageBudget()
        for _ in 0..<RecoveryEnergyXPChallengePageBudget.defaultMaximumAttempts {
            let admitted = budget.beginAttempt()
            #expect(admitted)
        }
        let overflowAdmitted = budget.beginAttempt()
        #expect(!overflowAdmitted)
        #expect(
            budget.attempts
                == RecoveryEnergyXPChallengePageBudget.defaultMaximumAttempts
        )
    }

    @Test("Awake-only HealthKit output is not usable recovery evidence")
    func awakeOnlySleepEvidenceRemainsIncomplete() {
        let activation = Date(timeIntervalSince1970: 10_000)
        let awake = sample(
            id: "awake",
            start: activation.addingTimeInterval(60),
            end: activation.addingTimeInterval(30 * 60),
            value: .awake
        )
        #expect(!RecoveryEnergyRefreshOrchestration.hasUsableSleepEvidence(
            samples: [awake],
            activationAt: activation
        ))
        #expect(RecoveryEnergyRefreshOrchestration
            .authoritativeSleepReadDisposition(
                authoritativeEvidencePending: true,
                hasUsableAsleepCoverage: false
            ) == .retryUnanchored)

        let aggregate = sample(
            id: "aggregate",
            start: activation.addingTimeInterval(60),
            end: activation.addingTimeInterval(7 * 60 * 60),
            value: .asleep
        )
        #expect(RecoveryEnergyRefreshOrchestration.hasUsableSleepEvidence(
            samples: [awake, aggregate],
            activationAt: activation
        ))
        #expect(RecoveryEnergyRefreshOrchestration
            .authoritativeSleepReadDisposition(
                authoritativeEvidencePending: true,
                hasUsableAsleepCoverage: true
            ) == .acceptCursor)

        let oldSleep = sample(
            id: "old",
            start: activation.addingTimeInterval(-7 * 60 * 60),
            end: activation.addingTimeInterval(-60),
            value: .asleep
        )
        #expect(!RecoveryEnergyRefreshOrchestration.hasUsableSleepEvidence(
            samples: [oldSleep],
            activationAt: activation
        ))
    }

    @Test("Sleep evidence is fresh through exactly 20 hours, never beyond it")
    func perWorkoutSleepFreshnessBoundary() {
        let workoutStart = Date(timeIntervalSince1970: 500_000)
        let activation = workoutStart.addingTimeInterval(-48 * 60 * 60)
        let exactEnd = workoutStart.addingTimeInterval(
            -RecoveryEnergyRefreshOrchestration.sleepEvidenceMaximumAge
        )
        let exactBoundaryNight = sample(
            id: "exact-boundary",
            start: exactEnd.addingTimeInterval(-7 * 60 * 60),
            end: exactEnd,
            value: .asleep
        )
        #expect(RecoveryEnergyRefreshOrchestration.hasFreshSleepEvidence(
            samples: [exactBoundaryNight],
            activationAt: activation,
            workoutStartedAt: workoutStart
        ))

        let staleEnd = exactEnd.addingTimeInterval(-1)
        let staleNight = sample(
            id: "stale",
            start: staleEnd.addingTimeInterval(-7 * 60 * 60),
            end: staleEnd,
            value: .asleep
        )
        #expect(!RecoveryEnergyRefreshOrchestration.hasFreshSleepEvidence(
            samples: [staleNight],
            activationAt: activation,
            workoutStartedAt: workoutStart
        ))

        let futureEndingNight = sample(
            id: "future-ending",
            start: workoutStart.addingTimeInterval(-7 * 60 * 60),
            end: workoutStart.addingTimeInterval(1),
            value: .asleep
        )
        #expect(!RecoveryEnergyRefreshOrchestration.hasFreshSleepEvidence(
            samples: [futureEndingNight],
            activationAt: activation,
            workoutStartedAt: workoutStart
        ))
    }

    @Test("A canonical night still in progress at workout start is incomplete")
    func awakeTailAfterWorkoutKeepsCanonicalNightIncomplete() {
        let day: TimeInterval = 24 * 60 * 60
        let workoutStart = Date(timeIntervalSince1970: 10 * day + 10 * 60 * 60)
        let activation = workoutStart.addingTimeInterval(-48 * 60 * 60)
        let asleep = sample(
            id: "asleep-before-workout",
            start: Date(timeIntervalSince1970: 10 * day + 60 * 60),
            end: Date(timeIntervalSince1970: 10 * day + 8 * 60 * 60),
            value: .asleep
        )
        let awakeTail = sample(
            id: "awake-after-workout",
            start: asleep.end,
            end: workoutStart.addingTimeInterval(60 * 60),
            value: .awake
        )

        let canonicalNight = SleepRecoveryReconciler.nights(
            from: [asleep, awakeTail]
        ).first
        #expect((canonicalNight?.end ?? .distantPast) > workoutStart)
        #expect(!RecoveryEnergyRefreshOrchestration.hasFreshSleepEvidence(
            samples: [asleep, awakeTail],
            activationAt: activation,
            workoutStartedAt: workoutStart
        ))
    }

    @Test("Empty revoked reads and recent awake samples cannot refresh old sleep")
    func revokedOrAwakeOnlyReadRemainsIncomplete() {
        let workoutStart = Date(timeIntervalSince1970: 800_000)
        let activation = workoutStart.addingTimeInterval(-72 * 60 * 60)
        #expect(!RecoveryEnergyRefreshOrchestration.hasFreshSleepEvidence(
            samples: [],
            activationAt: activation,
            workoutStartedAt: workoutStart
        ))
        #expect(RecoveryEnergyRefreshOrchestration
            .authoritativeSleepReadDisposition(
                authoritativeEvidencePending: true,
                hasUsableAsleepCoverage: false
            ) == .retryUnanchored)

        let staleEnd = workoutStart.addingTimeInterval(-21 * 60 * 60)
        let staleNight = sample(
            id: "stale-night",
            start: staleEnd.addingTimeInterval(-7 * 60 * 60),
            end: staleEnd,
            value: .asleep
        )
        let recentAwake = sample(
            id: "recent-awake",
            start: workoutStart.addingTimeInterval(-2 * 60 * 60),
            end: workoutStart.addingTimeInterval(-60 * 60),
            value: .awake
        )
        #expect(!RecoveryEnergyRefreshOrchestration.hasFreshSleepEvidence(
            samples: [staleNight, recentAwake],
            activationAt: activation,
            workoutStartedAt: workoutStart
        ))
    }

    @Test("Opting out makes sleep neutral and authoritative for XP evidence")
    func optedOutSleepDoesNotGateXP() {
        let workoutStart = Date(timeIntervalSince1970: 900_000)
        #expect(RecoveryEnergyRefreshOrchestration.hasCompleteSleepEvidence(
            sleepRecoveryEnabled: false,
            lastRefreshFailed: true,
            stageBackfillPending: true,
            authoritativeReadPending: true,
            samples: [],
            activationAt: workoutStart.addingTimeInterval(-24 * 60 * 60),
            workoutStartedAt: workoutStart
        ))
        #expect(!RecoveryEnergyRefreshOrchestration.hasCompleteSleepEvidence(
            sleepRecoveryEnabled: true,
            lastRefreshFailed: false,
            stageBackfillPending: false,
            authoritativeReadPending: true,
            samples: [],
            activationAt: workoutStart.addingTimeInterval(-24 * 60 * 60),
            workoutStartedAt: workoutStart
        ))
    }

    @Test("Passive evidence is complete through start and rejects future clock skew")
    func passiveEvidenceCompleteness() {
        let activation = Date(timeIntervalSince1970: 20_000)
        let materializedThrough = activation.addingTimeInterval(7 * 60 * 60)
        let ordinaryStart = activation.addingTimeInterval(6.5 * 60 * 60)

        #expect(RecoveryEnergyRefreshOrchestration.hasCompletePassiveEvidence(
            activationAt: activation,
            lastMaterializedIntervalIndex: 1,
            workoutStartedAt: ordinaryStart,
            materializedThrough: materializedThrough
        ))
        #expect(!RecoveryEnergyRefreshOrchestration.hasCompletePassiveEvidence(
            activationAt: activation,
            lastMaterializedIntervalIndex: 0,
            workoutStartedAt: ordinaryStart,
            materializedThrough: materializedThrough
        ))

        // This is before the next nine-hour passive boundary, so the explicit
        // clock watermark (rather than interval arithmetic alone) rejects it.
        let futureStart = materializedThrough.addingTimeInterval(30 * 60)
        #expect(!RecoveryEnergyRefreshOrchestration.hasCompletePassiveEvidence(
            activationAt: activation,
            lastMaterializedIntervalIndex: 1,
            workoutStartedAt: futureStart,
            materializedThrough: materializedThrough
        ))
    }

    @Test("Durable XP requests preserve their exact sorted-key body")
    func durableXPRequestPreservesExactBody() throws {
        let request = try RecoveryEnergyXPOutboxRequest(
            attestation: attestation(workoutID: "workout-a")
        )
        let body = try #require(String(data: request.body, encoding: .utf8))
        let orderedKeys = [
            "challenge", "computedAt", "energyRulesVersion",
            "evidenceStatus", "evidenceVersion", "formulaVersion",
            "ledgerRevision", "preWorkoutBalance", "schemaVersion",
            "storeInstanceID", "workoutCursor", "workoutID"
        ]
        let positions = try orderedKeys.map { key in
            try #require(body.range(of: "\"\(key)\"")?.lowerBound)
        }
        #expect(positions == positions.sorted())

        let stored = try JSONEncoder().encode(request)
        let reloaded = try JSONDecoder().decode(
            RecoveryEnergyXPOutboxRequest.self,
            from: stored
        )
        #expect(reloaded.body == request.body)
        #expect(reloaded.attestation == request.attestation)
        #expect(!reloaded.requiresPersistenceMigration)
    }

    @Test("A legacy typed-only outbox value migrates to one durable body")
    func legacyTypedOutboxMigration() throws {
        let legacyAttestation = attestation(workoutID: "legacy")
        let legacyEncoder = JSONEncoder()
        legacyEncoder.outputFormatting = [.sortedKeys]
        let legacyValue = try legacyEncoder.encode(legacyAttestation)

        let migrated = try JSONDecoder().decode(
            RecoveryEnergyXPOutboxRequest.self,
            from: legacyValue
        )
        #expect(migrated.requiresPersistenceMigration)
        #expect(migrated.body == legacyValue)

        let persisted = try migrated.persisted()
        #expect(!persisted.requiresPersistenceMigration)
        let wrappedValue = try JSONEncoder().encode(persisted)
        let reloaded = try JSONDecoder().decode(
            RecoveryEnergyXPOutboxRequest.self,
            from: wrappedValue
        )
        #expect(!reloaded.requiresPersistenceMigration)
        #expect(reloaded.body == legacyValue)
    }

    @Test("Challenge refresh cannot overwrite an existing durable request")
    func durableRequestUsesInsertIfAbsent() throws {
        let original = try RecoveryEnergyXPOutboxRequest(
            attestation: attestation(
                workoutID: "same-workout",
                challenge: "original"
            )
        )
        let refreshed = try RecoveryEnergyXPOutboxRequest(
            attestation: attestation(
                workoutID: "same-workout",
                challenge: "refreshed"
            )
        )
        var outbox = ["same-workout": original]
        let inserted = RecoveryEnergyXPOutboxPolicy.insertIfAbsent(
            refreshed,
            workoutID: "same-workout",
            into: &outbox
        )
        #expect(!inserted)
        #expect(outbox["same-workout"]?.body == original.body)
        #expect(outbox["same-workout"]?.body != refreshed.body)
    }

    @Test("Only an authoritative empty challenge set retires the durable queue")
    func authoritativeEmptyChallengeSetClearsOutbox() throws {
        let first = try RecoveryEnergyXPOutboxRequest(
            attestation: attestation(
                workoutID: "workout-a",
                challenge: "challenge-a",
                computedAt: Date(timeIntervalSince1970: 1)
            )
        )
        let second = try RecoveryEnergyXPOutboxRequest(
            attestation: attestation(
                workoutID: "workout-b",
                challenge: "challenge-b",
                computedAt: Date(timeIntervalSince1970: 2)
            )
        )
        var outbox = ["workout-a": first, "workout-b": second]

        let clearedForCappedNonemptyPage = RecoveryEnergyXPOutboxPolicy
            .clearAfterAuthoritativeEmptyChallengeSet(
                challengeWorkoutIDs: ["workout-a"],
                outbox: &outbox
            )
        #expect(!clearedForCappedNonemptyPage)
        #expect(outbox == ["workout-a": first, "workout-b": second])

        let clearedForEmptyPage = RecoveryEnergyXPOutboxPolicy
            .clearAfterAuthoritativeEmptyChallengeSet(
                challengeWorkoutIDs: [],
                outbox: &outbox
            )
        #expect(clearedForEmptyPage)
        #expect(outbox.isEmpty)
    }

    @Test("The bounded retry plan includes later requests in stable order")
    func boundedOutboxRetryPlanHasNoHeadOfLineLimit() throws {
        let late = try RecoveryEnergyXPOutboxRequest(attestation: attestation(
            workoutID: "late",
            computedAt: Date(timeIntervalSince1970: 30)
        ))
        let firstB = try RecoveryEnergyXPOutboxRequest(attestation: attestation(
            workoutID: "b",
            computedAt: Date(timeIntervalSince1970: 10)
        ))
        let firstA = try RecoveryEnergyXPOutboxRequest(attestation: attestation(
            workoutID: "a",
            computedAt: Date(timeIntervalSince1970: 10)
        ))
        let plan = RecoveryEnergyXPOutboxPolicy.orderedWorkoutIDs(
            in: ["late": late, "b": firstB, "a": firstA],
            limit: 3
        )
        #expect(plan == ["a", "b", "late"])
        #expect(RecoveryEnergyXPOutboxPolicy.orderedWorkoutIDs(
            in: ["late": late, "b": firstB, "a": firstA],
            limit: 2
        ) == ["a", "b"])
    }

    @Test("An authoritative challenge disappearance emits one history refresh")
    func challengeDisappearanceRefreshesHistory() {
        var observed = RecoveryEnergyRefreshOrchestration()
        let initialNonemptyChanged = observed.observeXPChallengeWorkoutIDs(["workout-a"])
        let disappeared = observed.observeXPChallengeWorkoutIDs([])
        let remainedEmpty = observed.observeXPChallengeWorkoutIDs([])
        #expect(!initialNonemptyChanged)
        #expect(disappeared)
        #expect(!remainedEmpty)

        var initiallyEmpty = RecoveryEnergyRefreshOrchestration()
        let initialEmpty = initiallyEmpty.observeXPChallengeWorkoutIDs([])
        let repeatedEmpty = initiallyEmpty.observeXPChallengeWorkoutIDs([])
        #expect(initialEmpty)
        #expect(!repeatedEmpty)
    }

    private func sample(
        id: String,
        start: Date,
        end: Date,
        value: SleepRecoverySampleValue
    ) -> SleepRecoverySample {
        SleepRecoverySample(
            id: id,
            start: start,
            end: end,
            value: value,
            sourceKey: "com.example.sleep",
            isUserEntered: false,
            hasSleepStage: false,
            isAppleWatchSource: false
        )
    }

    private func attestation(
        workoutID: String,
        challenge: String = "challenge",
        computedAt: Date = Date(timeIntervalSince1970: 20)
    ) -> RecoveryEnergyXPAttestationPayload {
        RecoveryEnergyXPAttestationPayload(
            workoutID: workoutID,
            challenge: challenge,
            preWorkoutBalance: 83,
            energyRulesVersion: RecoveryEnergyRules.default.schemaVersion,
            storeInstanceID: "store-instance",
            ledgerRevision: 4,
            workoutCursor: 9,
            computedAt: computedAt,
            evidenceStatus: .complete
        )
    }
}
