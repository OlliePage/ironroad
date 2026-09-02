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

        let chest = try #require(
            try await store.totals(for: .owner).first { $0.skill == .chest }
        )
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

        let quads = try #require(
            try await store.totals(for: .owner).first { $0.skill == .quads }
        )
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
        let back = try #require(
            try await store.totals(for: .owner).first { $0.skill == .back }
        )
        #expect(back.level == 40)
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

        let back = try #require(
            try await store.totals(for: .owner).first { $0.skill == .back }
        )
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
            let chest = try #require(
                try await store.totals(for: .owner).first { $0.skill == .chest }
            )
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
}
