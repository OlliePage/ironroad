import IronroadCore
import Foundation
import Testing

@testable import IronroadServer

private let storeTestDate = Date(timeIntervalSince1970: 1_700_000_000)

@Suite("In-memory stores")
struct StoresTests {

    @Test("Rolling bests round-trip by exercise ID")
    func rollingBestsRoundTrip() async throws {
        let store = InMemoryRollingBestStore()
        let best = LiftingXP.RollingBest(
            peak: 120,
            referenceValue: 118,
            lastObservation: storeTestDate
        )

        try await store.save(["bench": best], for: .owner)
        let loaded = try await store.bests(
            forExerciseIDs: ["bench", "squat"],
            for: .owner
        )

        #expect(loaded["bench"] == best)
        #expect(loaded["squat"] == nil)
    }

    @Test("XP totals accumulate across appends")
    func totalsAccumulate() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: storeTestDate,
            for: .owner
        )
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: storeTestDate,
            for: .owner
        )

        let totals = try await store.totals(for: .owner)
        let chest: SkillTotals = try #require(totals.first { $0.skill == .chest })
        #expect(chest.earned == 1_500)
        #expect(chest.total == 1_500)
    }

    @Test("Earned and granted are tracked separately but level on the sum")
    func earnedAndGranted() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.quads: 1_000],
            kind: .earned,
            occurredAt: storeTestDate,
            for: .owner
        )
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.quads: 200],
            kind: .granted,
            occurredAt: storeTestDate,
            for: .owner
        )

        let totals = try await store.totals(for: .owner)
        let quads: SkillTotals = try #require(totals.first { $0.skill == .quads })
        #expect(quads.earned == 1_000)
        #expect(quads.granted == 200)
        #expect(quads.total == 1_200)
    }

    @Test("Level is derived from total XP")
    func levelDerived() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.back: Double(LevelCurve.xp(forLevel: 40))],
            kind: .earned,
            occurredAt: storeTestDate,
            for: .owner
        )
        let totals = try await store.totals(for: .owner)
        let back: SkillTotals = try #require(totals.first { $0.skill == .back })
        #expect(back.level == 40)
    }

    @Test("A decayed skill reports a lower level and its peak")
    func decayedSkillReportsLowerLevelAndPeak() {
        let totals = SkillTotals(
            skill: .chest,
            earned: Double(LevelCurve.xp(forLevel: 50)),
            granted: 0,
            decayed: Double(
                LevelCurve.xp(forLevel: 50) - LevelCurve.xp(forLevel: 45)
            )
        )
        #expect(totals.peakLevel == 50)
        #expect(totals.level == 45)
        #expect(totals.level < totals.peakLevel)
        #expect(totals.total == Double(LevelCurve.xp(forLevel: 45)))

        // Zero decay (the default) leaves peak and level identical, exactly
        // the pre-Atrophy behaviour.
        let undecayed = SkillTotals(skill: .back, earned: 1_000, granted: 0)
        #expect(undecayed.decayed == 0)
        #expect(undecayed.peakLevel == undecayed.level)
    }

    @Test("The muscle-memory bonus counts towards the total but never towards the peak")
    func muscleMemoryCountsTowardsTotalNotPeak() {
        let lost = Double(LevelCurve.xp(forLevel: 50) - LevelCurve.xp(forLevel: 45))
        let regaining = SkillTotals(
            skill: .chest,
            earned: Double(LevelCurve.xp(forLevel: 50)) + 1_000,
            granted: 0,
            decayed: lost,
            muscleMemory: 1_000
        )
        // 1,000 base XP earned below the level once held paid 1,000 more.
        #expect(regaining.total == Double(LevelCurve.xp(forLevel: 45)) + 2_000)
        #expect(regaining.peakLevel == 50)
        #expect(regaining.level < regaining.peakLevel)

        // The default is zero, exactly the pre-muscle-memory behaviour.
        let plain = SkillTotals(skill: .back, earned: 1_000, granted: 0)
        #expect(plain.muscleMemory == 0)
        #expect(plain.total == 1_000)
    }

    @Test("Every skill appears in totals, including untrained ones at level 1")
    func allSkillsPresent() async throws {
        let totals = try await InMemorySkillXPStore().totals(for: .owner)
        #expect(totals.count == Skill.allCases.count)
        #expect(totals.map(\.skill) == Skill.allCases)
        #expect(totals.allSatisfy { $0.level == 1 })
    }

    @Test("Appending the same workout and kind twice is rejected")
    func duplicateAppendRejected() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeTestDate,
            for: .owner
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: storeTestDate,
            for: .owner
            )
        }
    }

    @Test("A disjoint skill list cannot evade workout-kind duplicate protection")
    func disjointDuplicateRejected() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeTestDate,
            for: .owner
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.back: 999],
                kind: .earned,
                occurredAt: storeTestDate,
            for: .owner
            )
        }

        let totals = try await store.totals(for: .owner)
        let back: SkillTotals = try #require(totals.first { $0.skill == .back })
        #expect(back.earned == 0)
    }

    @Test("Non-finite and negative XP are rejected before recording the award")
    func invalidXPRejected() async throws {
        let invalidValues = [-1.0, Double.nan, Double.infinity, -Double.infinity]

        for (index, invalid) in invalidValues.enumerated() {
            let store = InMemorySkillXPStore()
            await #expect(throws: InvalidXPAppend.self) {
                try await store.append(
                    workoutID: "invalid-\(index)",
                    xpBySkill: [.chest: invalid],
                    kind: .earned,
                    occurredAt: storeTestDate,
            for: .owner
                )
            }

            // A rejected value must not consume the workout-kind sentinel.
            try await store.append(
                workoutID: "invalid-\(index)",
                xpBySkill: [.chest: 10],
                kind: .earned,
                occurredAt: storeTestDate,
            for: .owner
            )
            let totals = try await store.totals(for: .owner)
            let chest: SkillTotals = try #require(totals.first { $0.skill == .chest })
            #expect(chest.earned == 10)
        }
    }

    @Test("Zero XP is valid and still records the workout-kind sentinel")
    func zeroXPRecordsAward() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 0],
            kind: .earned,
            occurredAt: storeTestDate,
            for: .owner
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.back: 10],
                kind: .earned,
                occurredAt: storeTestDate,
            for: .owner
            )
        }
    }

    @Test("Outcome reads and seen acknowledgement are monotonic")
    func outcomeStoreContract() async throws {
        let outcome = try storeOutcomeFixture().validated()
        let store = InMemoryWorkoutOutcomeStore(outcomes: [outcome])

        let page = try await store.unseen(limit: 20, for: .owner)
        #expect(page.outcomes == [outcome])
        #expect(page.unseenCount == 1)

        let first = try #require(try await store.markSeen(
            eventID: outcome.id,
            at: Date(timeIntervalSince1970: 120),
            for: .owner
        ))
        let retry = try #require(try await store.markSeen(
            eventID: outcome.id,
            at: Date(timeIntervalSince1970: 130),
            for: .owner
        ))
        #expect(first.seenAt == Date(timeIntervalSince1970: 120))
        #expect(retry.seenAt == first.seenAt)
        #expect(try await store.unseen(limit: 20, for: .owner).outcomes.isEmpty)
    }

    @Test("Preference replacement uses a revision compare-and-swap")
    func notificationPreferenceCAS() async throws {
        let store = InMemoryNotificationPreferenceStore()
        let disabled = NotificationPreferenceSet(
            workoutSummaries: false,
            levelUps: false,
            lootReady: false,
            zeroXPDiagnostics: false,
            decayWarnings: false,
            bonusEvents: false
        )

        let updated = try await store.replace(
            disabled,
            expectedRevision: 1,
            at: storeTestDate,
            for: .owner
        )
        #expect(updated == .updated(.init(revision: 2, preferences: disabled)))
        let stale = try await store.replace(
            .defaults,
            expectedRevision: 1,
            at: storeTestDate,
            for: .owner
        )
        #expect(stale == .conflict(current: .init(revision: 2, preferences: disabled)))
    }

    @Test("Push registrations are revisioned and never describe their token")
    func registrationContract() async throws {
        let store = InMemoryDevicePushRegistrationStore()
        let token = try PushToken(hexadecimal: "aabbccdd")
        let created = try await store.register(
            installationID: "01234567-89ab-cdef-0123-456789abcdef",
            platform: .ios,
            environment: .sandbox,
            token: token,
            expectedRevision: nil,
            appVersion: "0.1.0",
            at: storeTestDate,
            for: .owner
        )
        guard case .updated(let registration) = created else {
            Issue.record("Expected registration creation")
            return
        }
        #expect(registration.topic == "uk.co.ollie.ironroad")
        #expect(registration.revision == 1)
        #expect(!String(describing: registration).contains("aabbccdd"))

        let conflict = try await store.register(
            installationID: registration.installationID,
            platform: .ios,
            environment: .sandbox,
            token: token,
            expectedRevision: nil,
            appVersion: "0.1.0",
            at: storeTestDate,
            for: .owner
        )
        #expect(conflict == .conflict(current: registration))
    }

    @Test("ConfiguredBodyMass reports the configured figure as a current reading")
    func configuredBodyMassReportsTheConfiguredFigure() async throws {
        let provider = ConfiguredBodyMass(kilograms: { _ in 82 })
        let reading = try await provider.bodyMass(on: storeTestDate, for: .owner)
        #expect(reading?.kilograms == 82)
        #expect(reading?.measuredAt == nil)
        #expect(reading?.source == .configured)
    }

    @Test(
        "ConfiguredBodyMass reports no body mass rather than a fabricated reading when misconfigured",
        arguments: [Double.nan, .infinity, -.infinity, 0, -5] as [Double]
    )
    func configuredBodyMassRejectsNonFiniteOrNonPositiveFigures(value: Double) async throws {
        let provider = ConfiguredBodyMass(kilograms: { _ in value })
        let reading = try await provider.bodyMass(on: storeTestDate, for: .owner)
        #expect(reading == nil)
    }

    @Test("UnknownBodyMass reports no body mass known for any date")
    func unknownBodyMassReportsNothing() async throws {
        let provider = UnknownBodyMass()
        let reading = try await provider.bodyMass(on: storeTestDate, for: .owner)
        #expect(reading == nil)
    }
}

private func storeOutcomeFixture() -> WorkoutOutcomePayload {
    let award = WorkoutOutcomeSkillAward(
        skill: .chest,
        xpAwarded: 100,
        totalXPBefore: 0,
        totalXPAfter: 100,
        levelBefore: 1,
        levelAfter: 2
    )
    return WorkoutOutcomePayload(
        id: "evt_0123456789abcdef0123456789abcdef",
        source: .hevy,
        sourceWorkoutID: "w1",
        workoutID: "w1",
        workoutTitle: "Workout",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 110),
        energyXP: .init(
            status: .applied,
            tier: .normal,
            multiplierNumerator: 1,
            multiplierDenominator: 1
        ),
        totalXP: 100,
        totalLevelBefore: 15,
        totalLevelAfter: 16,
        skillAwards: [award],
        reward: nil,
        presentation: .init(
            contentVersion: 1,
            category: .levelUp,
            categoryIdentifier: .levelUp,
            title: "Level up!",
            body: "Chest is now level 2. +100 XP from Workout.",
            iconToken: .skill(.chest),
            actionIdentifier: .viewLevels,
            actionTitle: "View levels",
            route: .workoutOutcome
        ),
        seenAt: nil
    )
}
