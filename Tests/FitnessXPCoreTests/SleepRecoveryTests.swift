import Foundation
import Testing

@testable import FitnessXPCore

@Suite("Sleep recovery reconciliation")
struct SleepRecoveryTests {
    @Test("Noon UTC is the stable night boundary")
    func noonUTCBoundary() {
        #expect(
            SleepRecoveryReconciler.nightBucket(
                containingSampleEndingAt: instant("2026-09-02T11:59:59Z")
            ) == 20_697
        )
        #expect(
            SleepRecoveryReconciler.nightBucket(
                containingSampleEndingAt: instant("2026-09-02T12:00:00Z")
            ) == 20_698
        )
        #expect(SleepRecoveryReconciler.eventID(forNightBucket: 20_698) == "sleep:v1:20698")
    }

    @Test("The same instant keeps its night identity in different timezones")
    func timezoneDoesNotChangeIdentity() {
        let newYork = instant("2026-09-02T06:30:00-05:00")
        let london = instant("2026-09-02T12:30:00+01:00")

        #expect(newYork == london)
        #expect(
            SleepRecoveryReconciler.nightBucket(containingSampleEndingAt: newYork)
                == SleepRecoveryReconciler.nightBucket(containingSampleEndingAt: london)
        )
    }

    @Test("Duplicate and overlapping samples are unioned before scoring")
    func overlappingSamplesAreUnioned() throws {
        let samples = [
            sample(
                "core",
                .asleep,
                "2026-09-01T22:00:00Z",
                "2026-09-02T02:00:00Z"
            ),
            sample(
                "deep",
                .asleep,
                "2026-09-02T01:00:00Z",
                "2026-09-02T06:00:00Z"
            ),
            sample(
                "duplicate",
                .asleep,
                "2026-09-01T22:00:00Z",
                "2026-09-02T02:00:00Z"
            ),
            sample(
                "awake-1",
                .awake,
                "2026-09-02T02:00:00Z",
                "2026-09-02T02:18:00Z",
                staged: false
            ),
            sample(
                "awake-2",
                .awake,
                "2026-09-02T02:10:00Z",
                "2026-09-02T02:20:00Z",
                staged: false
            )
        ]

        let night = try #require(SleepRecoveryReconciler.nights(from: samples).only)
        #expect(night.asleepSeconds == 28_800)
        #expect(night.awakeSeconds == 1_200)
        #expect(night.event.requestedDelta == 28)
        #expect(night.event.sleepDurationSeconds == 28_800)
        #expect(try night.event.validated() == night.event)
    }

    @Test("Source selection ranks automatic, staged, Apple Watch, duration, then key")
    func sourcePrecedence() throws {
        let intervalStart = "2026-09-01T23:00:00Z"
        let intervalEnd = "2026-09-02T05:00:00Z"

        let automaticBeatsManual = SleepRecoveryReconciler.nights(from: [
            sample(
                "manual",
                .asleep,
                "2026-09-01T21:00:00Z",
                "2026-09-02T06:00:00Z",
                source: "manual",
                manual: true
            ),
            sample(
                "automatic",
                .asleep,
                intervalStart,
                intervalEnd,
                source: "automatic",
                staged: false,
                watch: false
            )
        ])
        #expect(try #require(automaticBeatsManual.only).selectedSourceKey == "automatic")

        let stagedBeatsWatch = SleepRecoveryReconciler.nights(from: [
            sample(
                "staged",
                .asleep,
                intervalStart,
                intervalEnd,
                source: "staged",
                watch: false
            ),
            sample(
                "watch-unspecified",
                .asleep,
                "2026-09-01T22:00:00Z",
                "2026-09-02T06:00:00Z",
                source: "watch-unspecified",
                staged: false
            )
        ])
        #expect(try #require(stagedBeatsWatch.only).selectedSourceKey == "staged")

        let watchBreaksFidelityTie = SleepRecoveryReconciler.nights(from: [
            sample(
                "other",
                .asleep,
                intervalStart,
                intervalEnd,
                source: "other",
                watch: false
            ),
            sample(
                "watch",
                .asleep,
                intervalStart,
                intervalEnd,
                source: "watch"
            )
        ])
        #expect(try #require(watchBreaksFidelityTie.only).selectedSourceKey == "watch")

        let durationBreaksWatchTie = SleepRecoveryReconciler.nights(from: [
            sample(
                "short",
                .asleep,
                "2026-09-02T00:00:00Z",
                intervalEnd,
                source: "short"
            ),
            sample(
                "long",
                .asleep,
                intervalStart,
                intervalEnd,
                source: "long"
            )
        ])
        #expect(try #require(durationBreaksWatchTie.only).selectedSourceKey == "long")

        let lexicalKeyIsFinalTieBreak = SleepRecoveryReconciler.nights(from: [
            sample(
                "zeta",
                .asleep,
                intervalStart,
                intervalEnd,
                source: "zeta"
            ),
            sample(
                "alpha",
                .asleep,
                intervalStart,
                intervalEnd,
                source: "alpha"
            )
        ])
        #expect(try #require(lexicalKeyIsFinalTieBreak.only).selectedSourceKey == "alpha")
    }

    @Test("A manual source remains eligible when it is the only source")
    func manualOnlySleepIsEligible() throws {
        let night = try #require(SleepRecoveryReconciler.nights(from: [
            sample(
                "manual",
                .asleep,
                "2026-09-01T23:00:00Z",
                "2026-09-02T06:00:00Z",
                source: "health-manual",
                manual: true,
                staged: false,
                watch: false
            )
        ]).only)

        #expect(night.isUserEntered)
        #expect(night.selectedSourceKey == "health-manual")
        #expect(night.event.requestedDelta == 21)
    }

    @Test("Split sleep in one noon bucket aggregates without filling the gap")
    func splitSleepAggregatesWithinBucket() throws {
        let night = try #require(SleepRecoveryReconciler.nights(from: [
            sample(
                "first",
                .asleep,
                "2026-09-01T23:00:00Z",
                "2026-09-02T03:00:00Z"
            ),
            sample(
                "second",
                .asleep,
                "2026-09-02T05:00:00Z",
                "2026-09-02T09:00:00Z"
            )
        ]).only)

        #expect(night.asleepSeconds == 28_800)
        #expect(night.awakeSeconds == nil)
        #expect(night.event.requestedDelta == 24)
        #expect(night.start == instant("2026-09-01T23:00:00Z"))
        #expect(night.end == instant("2026-09-02T09:00:00Z"))
    }

    @Test("A qualifying Deep total creates a separate rounded bonus event")
    func deepSleepCreatesVisibleBonus() throws {
        let night = try #require(SleepRecoveryReconciler.nights(from: [
            sample(
                "core-1",
                .asleep,
                "2026-09-01T22:00:00Z",
                "2026-09-02T00:30:00Z",
                stage: .core
            ),
            sample(
                "deep",
                .asleep,
                "2026-09-02T00:30:00Z",
                "2026-09-02T02:00:00Z",
                stage: .deep
            ),
            sample(
                "rem",
                .asleep,
                "2026-09-02T02:00:00Z",
                "2026-09-02T05:42:00Z",
                stage: .rem
            ),
            sample(
                "awake",
                .awake,
                "2026-09-02T05:42:00Z",
                "2026-09-02T06:00:00Z",
                staged: false
            )
        ]).only)

        #expect(night.asleepSeconds == 7 * 3_600 + 42 * 60)
        #expect(try #require(night.deepSleepSeconds) == 5_400.0)
        #expect(night.event.requestedDelta == 27)
        let bonus = try #require(night.deepSleepBonusEvent)
        #expect(bonus.id == "\(night.event.id):deep-bonus")
        #expect(bonus.requestedDelta == 3)
        #expect(bonus.title == "Deep sleep bonus")
        #expect(bonus.detail == "1h 30m Deep sleep · 1.1× recovery")
        #expect(night.events == [night.event, bonus])
    }

    @Test("Deep bonus threshold is exact and user-entered stages stay neutral")
    func deepSleepEligibilityBoundaries() throws {
        let automaticBelowThreshold = try #require(
            SleepRecoveryReconciler.nights(from: [
                sample(
                    "deep",
                    .asleep,
                    "2026-09-02T00:30:00Z",
                    "2026-09-02T01:59:59Z",
                    stage: .deep
                )
            ]).only
        )
        #expect(try #require(automaticBelowThreshold.deepSleepSeconds) == 5_399.0)
        #expect(automaticBelowThreshold.deepSleepBonusEvent == nil)

        let manualAtThreshold = try #require(
            SleepRecoveryReconciler.nights(from: [
                sample(
                    "deep-manual",
                    .asleep,
                    "2026-09-02T00:30:00Z",
                    "2026-09-02T02:00:00Z",
                    manual: true,
                    watch: false,
                    stage: .deep
                )
            ]).only
        )
        #expect(try #require(manualAtThreshold.deepSleepSeconds) == 5_400.0)
        #expect(manualAtThreshold.event.requestedDelta > 0)
        #expect(manualAtThreshold.deepSleepBonusEvent == nil)
    }

    @Test("Manual Deep in a mixed source contributes base sleep but never a bonus")
    func manualDeepCannotQualifyMixedSource() throws {
        let night = try #require(SleepRecoveryReconciler.nights(from: [
            sample(
                "automatic-unspecified",
                .asleep,
                "2026-09-01T22:00:00Z",
                "2026-09-02T06:00:00Z",
                staged: false
            ),
            sample(
                "manual-deep",
                .asleep,
                "2026-09-02T00:30:00Z",
                "2026-09-02T02:00:00Z",
                manual: true,
                watch: false,
                stage: .deep
            )
        ]).only)

        #expect(!night.isUserEntered)
        #expect(night.asleepSeconds == 8 * 3_600)
        #expect(try #require(night.deepSleepSeconds) == 5_400)
        #expect(night.event.requestedDelta > 0)
        #expect(night.deepSleepBonusEvent == nil)
        #expect(night.events == [night.event])
    }

    @Test("A Deep correction removes only the stable bonus event")
    func deepSleepCorrectionRemovesBonus() throws {
        let core = sample(
            "core",
            .asleep,
            "2026-09-01T22:00:00Z",
            "2026-09-02T00:30:00Z",
            stage: .core
        )
        let deep = sample(
            "deep",
            .asleep,
            "2026-09-02T00:30:00Z",
            "2026-09-02T02:00:00Z",
            stage: .deep
        )
        let rem = sample(
            "rem",
            .asleep,
            "2026-09-02T02:00:00Z",
            "2026-09-02T06:00:00Z",
            stage: .rem
        )
        let initial = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: [:],
            additions: [core, deep, rem],
            deletedSampleIDs: []
        )
        let initialNight = try #require(initial.nights.only)
        let bonus = try #require(initialNight.deepSleepBonusEvent)

        let correctedDeep = sample(
            "deep-corrected",
            .asleep,
            "2026-09-02T00:30:00Z",
            "2026-09-02T01:59:59Z",
            stage: .deep
        )
        let corrected = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: initial.sampleIndex,
            additions: [correctedDeep],
            deletedSampleIDs: [deep.id]
        )

        #expect(corrected.nights.only?.deepSleepBonusEvent == nil)
        #expect(corrected.removedEventIDs == [bonus.id])
        #expect(corrected.upsertedEvents.count == 1)
        #expect(corrected.upsertedEvents.only?.id == initialNight.event.id)
    }

    @Test("A re-enabled full read removes stale bonuses but retains base history")
    func authoritativeReadRemovesOnlyStalePersistedBonus() throws {
        let prior = try #require(SleepRecoveryReconciler.nights(from: [
            sample(
                "prior-core",
                .asleep,
                "2026-09-01T22:00:00Z",
                "2026-09-02T00:30:00Z",
                stage: .core
            ),
            sample(
                "prior-deep",
                .asleep,
                "2026-09-02T00:30:00Z",
                "2026-09-02T02:00:00Z",
                stage: .deep
            )
        ]).only)
        let priorBonus = try #require(prior.deepSleepBonusEvent)

        // Disabling clears the raw sample index. A later nonempty unanchored
        // query is a full readable snapshot, even when it contains only a
        // different night that does not qualify for Deep.
        let refreshed = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: [:],
            additions: [
                sample(
                    "next-night-core",
                    .asleep,
                    "2026-09-02T23:00:00Z",
                    "2026-09-03T06:00:00Z",
                    stage: .core
                )
            ],
            deletedSampleIDs: [],
            persistedEvents: prior.events,
            authoritativeFullSnapshot: true
        )

        #expect(refreshed.removedEventIDs == [priorBonus.id])
        #expect(!refreshed.removedEventIDs.contains(prior.event.id))
        #expect(refreshed.upsertedEvents.count == 1)
        #expect(refreshed.nights.only?.deepSleepBonusEvent == nil)
    }

    @Test("An empty or hidden full read cannot remove persisted sleep history")
    func emptyAuthoritativeReadIsNeutral() throws {
        let prior = try #require(SleepRecoveryReconciler.nights(from: [
            sample(
                "core",
                .asleep,
                "2026-09-01T22:00:00Z",
                "2026-09-02T00:30:00Z",
                stage: .core
            ),
            sample(
                "deep",
                .asleep,
                "2026-09-02T00:30:00Z",
                "2026-09-02T02:00:00Z",
                stage: .deep
            )
        ]).only)

        let hidden = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: [:],
            additions: [],
            deletedSampleIDs: [],
            persistedEvents: prior.events,
            authoritativeFullSnapshot: true
        )

        #expect(hidden.sampleIndex.isEmpty)
        #expect(hidden.upsertedEvents.isEmpty)
        #expect(hidden.removedEventIDs.isEmpty)
    }

    @Test("Duplicate and conflicting stage intervals cannot manufacture a bonus")
    func deepSleepIsUnionedAndConflictIsRemoved() throws {
        let duplicateDeep = try #require(
            SleepRecoveryReconciler.nights(from: [
                sample(
                    "deep-1",
                    .asleep,
                    "2026-09-02T00:00:00Z",
                    "2026-09-02T01:00:00Z",
                    stage: .deep
                ),
                sample(
                    "deep-duplicate",
                    .asleep,
                    "2026-09-02T00:00:00Z",
                    "2026-09-02T01:00:00Z",
                    stage: .deep
                )
            ]).only
        )
        #expect(try #require(duplicateDeep.deepSleepSeconds) == 3_600.0)
        #expect(duplicateDeep.deepSleepBonusEvent == nil)

        let conflicting = try #require(
            SleepRecoveryReconciler.nights(from: [
                sample(
                    "deep",
                    .asleep,
                    "2026-09-02T00:00:00Z",
                    "2026-09-02T02:00:00Z",
                    stage: .deep
                ),
                sample(
                    "conflicting-core",
                    .asleep,
                    "2026-09-02T01:00:00Z",
                    "2026-09-02T02:00:00Z",
                    stage: .core
                )
            ]).only
        )
        #expect(try #require(conflicting.deepSleepSeconds) == 3_600.0)
        #expect(conflicting.deepSleepBonusEvent == nil)
    }

    @Test("Deep intervals never cross tracker-source boundaries")
    func deepSleepStaysWithSelectedSource() throws {
        let night = try #require(SleepRecoveryReconciler.nights(from: [
            sample(
                "watch-core",
                .asleep,
                "2026-09-01T22:00:00Z",
                "2026-09-02T06:00:00Z",
                source: "apple-watch",
                stage: .core
            ),
            sample(
                "other-deep",
                .asleep,
                "2026-09-02T00:00:00Z",
                "2026-09-02T02:00:00Z",
                source: "other-tracker",
                watch: false,
                stage: .deep
            )
        ]).only)

        #expect(night.selectedSourceKey == "apple-watch")
        #expect(try #require(night.deepSleepSeconds) == 0.0)
        #expect(night.deepSleepBonusEvent == nil)
    }

    @Test("Legacy and future stage descriptors decode neutrally")
    func stageCodableIsBackwardAndForwardSafe() throws {
        let legacy = Data("""
            {
              "id":"legacy","start":0,"end":1,"value":"asleep",
              "sourceKey":"watch","isUserEntered":false,
              "hasSleepStage":true,"isAppleWatchSource":true
            }
            """.utf8)
        let legacySample = try JSONDecoder().decode(
            SleepRecoverySample.self,
            from: legacy
        )
        #expect(legacySample.stage == nil)
        #expect(legacySample.isStructurallyValid)
        #expect(legacySample.requiresStageBackfill)

        let future = Data("""
            {
              "id":"future","start":0,"end":1,"value":"asleep",
              "stage":"future-stage","sourceKey":"watch",
              "isUserEntered":false,"hasSleepStage":true,
              "isAppleWatchSource":true
            }
            """.utf8)
        let futureSample = try JSONDecoder().decode(
            SleepRecoverySample.self,
            from: future
        )
        #expect(futureSample.stage == .unknown)
        #expect(futureSample.isStructurallyValid)
        #expect(!futureSample.requiresStageBackfill)
        #expect(
            SleepRecoveryReconciler.nights(from: [futureSample])
                .only?.deepSleepBonusEvent == nil
        )
    }

    @Test("An empty migration read preserves legacy sleep until exact redelivery")
    func stageBackfillWaitsForReadableFullSnapshot() throws {
        let legacy = sample(
            "legacy-deep",
            .asleep,
            "2026-09-02T00:30:00Z",
            "2026-09-02T02:00:00Z"
        )
        #expect(legacy.requiresStageBackfill)

        let hidden = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: [legacy.id: legacy],
            additions: [],
            deletedSampleIDs: [],
            authoritativeFullSnapshot: true
        )
        #expect(hidden.sampleIndex[legacy.id] == legacy)
        #expect(hidden.nights.only?.event.requestedDelta ?? 0 > 0)
        #expect(hidden.nights.only?.deepSleepBonusEvent == nil)

        let exactDeep = sample(
            legacy.id,
            .asleep,
            "2026-09-02T00:30:00Z",
            "2026-09-02T02:00:00Z",
            stage: .deep
        )
        let redelivered = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: hidden.sampleIndex,
            additions: [exactDeep],
            deletedSampleIDs: [],
            authoritativeFullSnapshot: true
        )

        #expect(redelivered.sampleIndex == [exactDeep.id: exactDeep])
        let stillRequiresBackfill = redelivered.sampleIndex.values.contains {
            $0.requiresStageBackfill
        }
        #expect(!stillRequiresBackfill)
        #expect(redelivered.nights.only?.deepSleepBonusEvent != nil)
    }

    @Test("Contradictory stage descriptors are rejected internally")
    func stageDescriptorConsistency() {
        let exactStageWithoutFidelity = sample(
            "deep-without-fidelity",
            .asleep,
            "2026-09-02T00:00:00Z",
            "2026-09-02T02:00:00Z",
            staged: false,
            stage: .deep
        )
        let stagedAwake = sample(
            "staged-awake",
            .awake,
            "2026-09-02T02:00:00Z",
            "2026-09-02T02:10:00Z",
            stage: .deep
        )
        let unknownWithoutFidelity = sample(
            "future-without-fidelity",
            .asleep,
            "2026-09-02T02:10:00Z",
            "2026-09-02T03:00:00Z",
            staged: false,
            stage: .unknown
        )

        #expect(!exactStageWithoutFidelity.isStructurallyValid)
        #expect(!stagedAwake.isStructurallyValid)
        #expect(!unknownWithoutFidelity.isStructurallyValid)
        #expect(SleepRecoveryReconciler.nights(from: [
            exactStageWithoutFidelity,
            stagedAwake,
            unknownWithoutFidelity
        ]).isEmpty)
    }

    @Test("Invalid intervals and awake-only buckets do not create recovery")
    func invalidAndAwakeOnlySamplesAreNeutral() {
        let samples = [
            sample(
                "backwards",
                .asleep,
                "2026-09-02T06:00:00Z",
                "2026-09-02T05:00:00Z"
            ),
            sample(
                "zero",
                .asleep,
                "2026-09-02T05:00:00Z",
                "2026-09-02T05:00:00Z"
            ),
            sample(
                "awake",
                .awake,
                "2026-09-02T04:00:00Z",
                "2026-09-02T04:15:00Z"
            )
        ]

        #expect(SleepRecoveryReconciler.nights(from: samples).isEmpty)
    }

    @Test("Identical anchored redelivery is idempotent")
    func redeliveryIsIdempotent() throws {
        let original = sample(
            "sample-1",
            .asleep,
            "2026-09-01T23:00:00Z",
            "2026-09-02T06:00:00Z"
        )
        let first = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: [:],
            additions: [original],
            deletedSampleIDs: []
        )
        #expect(first.upsertedEvents.count == 1)

        let redelivery = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: first.sampleIndex,
            additions: [original],
            deletedSampleIDs: []
        )
        #expect(redelivery.sampleIndex == first.sampleIndex)
        #expect(redelivery.nights == first.nights)
        #expect(redelivery.upsertedEvents.isEmpty)
        #expect(redelivery.removedEventIDs.isEmpty)
    }

    @Test("A correction replaces the same stable night event")
    func correctionReplacesNightEvent() throws {
        let original = sample(
            "sample-1",
            .asleep,
            "2026-09-02T00:00:00Z",
            "2026-09-02T06:00:00Z"
        )
        let first = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: [:],
            additions: [original],
            deletedSampleIDs: []
        )
        let originalEvent = try #require(first.upsertedEvents.only)

        let replacement = sample(
            "sample-2",
            .asleep,
            "2026-09-01T22:00:00Z",
            "2026-09-02T06:00:00Z"
        )
        let corrected = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: first.sampleIndex,
            additions: [replacement],
            deletedSampleIDs: [original.id]
        )
        let correctedEvent = try #require(corrected.upsertedEvents.only)

        #expect(correctedEvent.id == originalEvent.id)
        #expect(originalEvent.requestedDelta == 18)
        #expect(correctedEvent.requestedDelta == 24)
        #expect(corrected.removedEventIDs.isEmpty)

        let workout = RecoveryEnergyEvent(
            id: "workout:after-sleep",
            kind: .workout,
            effectiveAt: instant("2026-09-02T18:00:00Z"),
            requestedDelta: -30,
            title: "Workout",
            detail: nil,
            sleepDurationSeconds: nil
        )
        let originalLedger = try RecoveryEnergyLedger.upsertingSleepEvent(
            originalEvent,
            in: [workout]
        )
        let correctedLedger = try RecoveryEnergyLedger.upsertingSleepEvent(
            correctedEvent,
            in: originalLedger
        )
        #expect(correctedLedger.filter { $0.kind == .sleep }.count == 1)
        #expect(try RecoveryEnergyLedger.replay(correctedLedger).entries.count == 2)
    }

    @Test("Deleting part of a night revises it and deleting the rest removes it")
    func explicitDeletionReconcilesDerivedEvents() throws {
        let firstSample = sample(
            "first",
            .asleep,
            "2026-09-01T22:00:00Z",
            "2026-09-02T02:00:00Z"
        )
        let secondSample = sample(
            "second",
            .asleep,
            "2026-09-02T02:00:00Z",
            "2026-09-02T06:00:00Z"
        )
        let initial = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: [:],
            additions: [firstSample, secondSample],
            deletedSampleIDs: []
        )
        let initialEvent = try #require(initial.upsertedEvents.only)

        let shortened = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: initial.sampleIndex,
            additions: [],
            deletedSampleIDs: [secondSample.id]
        )
        let shortenedEvent = try #require(shortened.upsertedEvents.only)
        #expect(shortenedEvent.id == initialEvent.id)
        #expect(shortenedEvent.requestedDelta == 12)
        #expect(shortened.removedEventIDs.isEmpty)

        let removed = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: shortened.sampleIndex,
            additions: [],
            deletedSampleIDs: [firstSample.id]
        )
        #expect(removed.nights.isEmpty)
        #expect(removed.upsertedEvents.isEmpty)
        #expect(removed.removedEventIDs == [initialEvent.id])
    }

    private func sample(
        _ id: String,
        _ value: SleepRecoverySampleValue,
        _ start: String,
        _ end: String,
        source: String = "apple-watch",
        manual: Bool = false,
        staged: Bool = true,
        watch: Bool = true,
        stage: SleepRecoveryStage? = nil
    ) -> SleepRecoverySample {
        SleepRecoverySample(
            id: id,
            start: instant(start),
            end: instant(end),
            value: value,
            stage: stage,
            sourceKey: source,
            isUserEntered: manual,
            hasSleepStage: staged,
            isAppleWatchSource: watch
        )
    }

    private func instant(_ value: String) -> Date {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: value)!
    }
}

private extension Collection {
    var only: Element? {
        count == 1 ? first : nil
    }
}
