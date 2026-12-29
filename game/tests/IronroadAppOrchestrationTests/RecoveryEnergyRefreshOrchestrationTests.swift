import IronroadCore
@testable import IronroadAppOrchestration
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

/// Rules v3: a night is counted once, as a standard night while Sleep
/// recovery is off or as measured sleep while it is on, never both.
@Suite("Standard and measured nights never overlap")
struct StandardAndMeasuredNightTests {
    private let london = TimeZone(identifier: "Europe/London")!
    private let schedule = RecoveryEnergyRulesSchedule(epochs: [
        .init(schemaVersion: 3, effectiveFrom: Date(timeIntervalSince1970: 1_792_000_000))
    ])

    private func utc(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    /// 22:00 to 06:20 UTC (07:20 BST, after the standard night's 07:00).
    private func night(endingOn day: Int) -> SleepRecoverySample {
        SleepRecoverySample(id: "night-\(day)", start: utc(day - 1, 22), end: utc(day, 6, 20), value: .asleep,
                            sourceKey: "watch", isUserEntered: false, hasSleepStage: false, isAppleWatchSource: true)
    }

    @Test("Turning sleep on after three standard nights adds only tonight's measured night")
    func enablingAfterStandardNightsCountsOnlyNewNights() throws {
        // Off from 20 Oct midday to 23 Oct midday: standard nights on the 21st, 22nd and 23rd.
        var events = schedule.assumedNightEvents(timeZone: london, after: utc(20, 12), through: utc(23, 12),
                                                 sleepRecoveryEnabled: false)
        #expect(events.map(\.id) == ["sleep:assumed:2026-10-21", "sleep:assumed:2026-10-22", "sleep:assumed:2026-10-23"])
        let before = try RecoveryEnergyLedger.replay(events, schedule: schedule, startingBalance: 20).balance

        // On at 23 Oct midday. The full HealthKit read the next morning holds
        // those three nights and tonight's.
        let floor = RecoveryEnergyRefreshOrchestration.measuredSleepFloor(events: events)
        let samples = [21, 22, 23, 24].map(night(endingOn:))
        // Without the boundary all four would be added, three of them twice over.
        #expect(SleepRecoveryReconciler.reconcile(existingSamplesByID: [:], additions: samples, deletedSampleIDs: [],
            persistedEvents: events, authoritativeFullSnapshot: true).upsertedEvents.count == 4)
        let reconciliation = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: [:], additions: samples, deletedSampleIDs: [],
            persistedEvents: events, authoritativeFullSnapshot: true, countsNightsEndingAfter: floor)
        #expect(reconciliation.upsertedEvents.map(\.effectiveAt) == [utc(24, 6, 20)])
        #expect(reconciliation.removedEventIDs.isEmpty)
        for event in reconciliation.upsertedEvents {
            events = try RecoveryEnergyLedger.upsertingSleepEvent(event, in: events, schedule: schedule)
        }
        let measured = try #require(reconciliation.upsertedEvents.first)
        #expect(try RecoveryEnergyLedger.replay(events, schedule: schedule, startingBalance: 20).balance
            == min(100, before + measured.requestedDelta))

        // Every sample is still indexed, so the 20-hour freshness rule sees
        // last night, and a re-delivery changes nothing.
        #expect(reconciliation.sampleIndex.count == 4)
        #expect(RecoveryEnergyRefreshOrchestration.hasFreshSleepEvidence(
            samples: Array(reconciliation.sampleIndex.values), activationAt: utc(1, 0), workoutStartedAt: utc(24, 9)))
        let again = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: reconciliation.sampleIndex, additions: samples, deletedSampleIDs: [],
            persistedEvents: events, countsNightsEndingAfter: RecoveryEnergyRefreshOrchestration.measuredSleepFloor(events: events))
        #expect(again.upsertedEvents.isEmpty && again.removedEventIDs.isEmpty)
    }

    @Test("Turning sleep off after a measured night starts standard nights the next morning")
    func disablingAfterAMeasuredNightSkipsThatMorning() throws {
        let measured = SleepRecoveryReconciler.reconcile(existingSamplesByID: [:], additions: [night(endingOn: 23)],
                                                         deletedSampleIDs: []).upsertedEvents
        // Off at 06:40 BST, before the 07:00 standard night of the same morning.
        let from = RecoveryEnergyRefreshOrchestration.standardNightsStart(disabledAt: utc(23, 5, 40), events: measured)
        let nights = schedule.assumedNightEvents(
            timeZone: london,
            after: RecoveryEnergyRefreshOrchestration.assumedNightWatermark(
                events: measured, activationAt: utc(1, 0), standardNightsFrom: from),
            through: utc(25, 12), sleepRecoveryEnabled: false)
        #expect(nights.map(\.id) == ["sleep:assumed:2026-10-24", "sleep:assumed:2026-10-25"])
        // With no measured night it is the switch-off instant, as before.
        #expect(RecoveryEnergyRefreshOrchestration.standardNightsStart(disabledAt: utc(23, 5, 40), events: []) == utc(23, 5, 40))
    }
}

/// A night nobody recorded, once real nights are being counted.
@Suite("A standard night stands in for one that was never recorded")
struct MissingNightTests {
    private static let hour: TimeInterval = 3_600
    /// Monday 2 November 2026, 07:00 in London.
    private static let monday = Date(timeIntervalSince1970: 1_793_602_800)

    /// Whether 07:00 on `day` (0 is Monday) is owed a standard night. Every
    /// figure is in hours after Monday's 07:00.
    private func isMissing(day: Double, wokeAt ends: [Double], now: Double, since: Double = -1_000) -> Bool {
        func at(_ hours: Double) -> Date { Self.monday.addingTimeInterval(hours * Self.hour) }
        return RecoveryEnergyRefreshOrchestration.nightIsMissing(
            at: at(day * 24), realNightEnds: ends.map(at), since: at(since), now: at(now))
    }

    @Test("A Watch forgotten on Monday night costs nothing from Tuesday evening")
    func thirtySixHoursAfterTheLastRealNight() {
        #expect(!isMissing(day: 1, wokeAt: [0], now: 24.5))
        #expect(!isMissing(day: 1, wokeAt: [0], now: 35.9))
        #expect(isMissing(day: 1, wokeAt: [0], now: 36))
        #expect(isMissing(day: 2, wokeAt: [0], now: 48))
        // Monday itself was recorded.
        #expect(!isMissing(day: 0, wokeAt: [0], now: 36))
    }

    @Test("The next real night settles it, whenever the app is next opened")
    func aRealNightOnEitherSide() {
        #expect(isMissing(day: 1, wokeAt: [0, 48], now: 49))
        #expect(!isMissing(day: 2, wokeAt: [0, 48], now: 49))
        #expect(isMissing(day: 1, wokeAt: [0, 72], now: 73) && isMissing(day: 2, wokeAt: [0, 72], now: 73))
    }

    @Test("A real night that turns up late takes the place of the standard one")
    func aLateNight() {
        #expect(!isMissing(day: 1, wokeAt: [0, 23.8], now: 60))
        #expect(!isMissing(day: 1, wokeAt: [0, 28], now: 60)) // a lie-in until 11:00
        #expect(isMissing(day: 2, wokeAt: [0, 23.8], now: 60))
    }

    @Test("Nobody who sleeps every day is given an extra night", arguments: [
        [0.0, 29, 48, 77], // lie-ins
        [-12.2, 12.2, 36.1, 60.3], // sleeps by day, up at about 19:00
        [-1, 34.5, 47], // up all night, then slept the afternoon
    ])
    func sleepsEveryDay(ends: [Double]) {
        for day in 0...3 {
            #expect(!isMissing(day: Double(day), wokeAt: ends, now: ends.last! + 20), "day \(day)")
        }
    }

    @Test("With no real night left to count from, the wait starts where the ledger does")
    func noRealNightAtAll() {
        #expect(!isMissing(day: 1, wokeAt: [], now: 25, since: 0))
        #expect(isMissing(day: 1, wokeAt: [], now: 36, since: 0))
    }
}
