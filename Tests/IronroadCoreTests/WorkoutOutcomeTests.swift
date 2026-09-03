import Foundation
import Testing

@testable import IronroadCore

@Suite("Workout outcome wire contract")
struct WorkoutOutcomeTests {
    @Test("A terminal outcome round-trips with canonical skill ordering")
    func roundTrip() throws {
        let outcome = try fixture().validated()
        let data = try APIJSONCoding.encode(outcome)
        let decoded = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: data)

        #expect(decoded == outcome)
        #expect(decoded.skillAwards.map(\.skill) == [.chest, .triceps])
        #expect(decoded.reward == nil)
        #expect(String(decoding: data, as: UTF8.self).contains("\"reward\":null"))
    }

    @Test("Every canonical skill is accepted once, including Forearms")
    func everySkillIsCanonical() throws {
        let awards = Skill.allCases.enumerated().map { index, skill in
            WorkoutOutcomeSkillAward(
                skill: skill,
                xpAwarded: 1,
                totalXPBefore: Double(index),
                totalXPAfter: Double(index + 1),
                levelBefore: 1,
                levelAfter: 1
            )
        }
        let outcome = fixture(
            totalXP: Double(Skill.allCases.count),
            totalLevelBefore: 15,
            totalLevelAfter: 15,
            skillAwards: awards,
            presentation: .summaryFixture
        )

        try validateWorkoutOutcome(outcome)
        #expect(awards.map(\.skill) == Skill.allCases)
        #expect(awards.contains { $0.skill == .forearms })
    }

    @Test("Malformed identifiers timestamps and pending Energy are rejected")
    func terminalShapeValidation() {
        #expect(throws: WorkoutOutcomeValidationError.self) {
            try validateWorkoutOutcome(fixture(id: "evt_NOT_HEX"))
        }
        #expect(throws: WorkoutOutcomeValidationError.self) {
            try validateWorkoutOutcome(fixture(finalizedAt: Date(timeIntervalSince1970: 99)))
        }
        #expect(throws: WorkoutOutcomeValidationError.self) {
            try validateWorkoutOutcome(fixture(energyXP: .init(
                status: .pending,
                tier: nil,
                multiplierNumerator: 1,
                multiplierDenominator: 1
            )))
        }
    }

    @Test("XP totals and transitions reconcile exactly")
    func reconciliation() {
        #expect(throws: WorkoutOutcomeValidationError.self) {
            try validateWorkoutOutcome(fixture(totalXP: 999))
        }
        #expect(throws: WorkoutOutcomeValidationError.self) {
            let bad = WorkoutOutcomeSkillAward(
                skill: .chest,
                xpAwarded: 10,
                totalXPBefore: 0,
                totalXPAfter: 9,
                levelBefore: 1,
                levelAfter: 1
            )
            try validateWorkoutOutcome(fixture(
                totalXP: 10,
                totalLevelBefore: 15,
                totalLevelAfter: 15,
                skillAwards: [bad]
            ))
        }
        #expect(throws: WorkoutOutcomeValidationError.self) {
            let duplicate = fixture().skillAwards[0]
            try validateWorkoutOutcome(fixture(
                totalXP: duplicate.xpAwarded * 2,
                totalLevelBefore: 15,
                totalLevelAfter: 21,
                skillAwards: [duplicate, duplicate]
            ))
        }
    }

    @Test("Unknown schema and source fail decoding")
    func unknownWireValues() throws {
        let valid = try APIJSONCoding.encode(fixture())
        let text = String(decoding: valid, as: UTF8.self)

        #expect(throws: (any Error).self) {
            _ = try APIJSONCoding.decode(
                WorkoutOutcomePayload.self,
                from: Data(text.replacingOccurrences(
                    of: "\"schemaVersion\":1",
                    with: "\"schemaVersion\":2"
                ).utf8)
            )
        }
        #expect(throws: (any Error).self) {
            _ = try APIJSONCoding.decode(
                WorkoutOutcomePayload.self,
                from: Data(text.replacingOccurrences(
                    of: "\"source\":\"hevy\"",
                    with: "\"source\":\"mystery\""
                ).utf8)
            )
        }
    }
}

private func fixture(
    id: String = "evt_0123456789abcdef0123456789abcdef",
    finalizedAt: Date = Date(timeIntervalSince1970: 109),
    energyXP: WorkoutOutcomeEnergyXP = .init(
        status: .applied,
        tier: .freshLegs,
        multiplierNumerator: 11,
        multiplierDenominator: 10
    ),
    totalXP: Double = 497.5621736206198,
    totalLevelBefore: Int = 15,
    totalLevelAfter: Int = 19,
    skillAwards: [WorkoutOutcomeSkillAward] = [
        .init(
            skill: .chest,
            xpAwarded: 374.10689745911264,
            totalXPBefore: 0,
            totalXPAfter: 374.10689745911264,
            levelBefore: 1,
            levelAfter: 4
        ),
        .init(
            skill: .triceps,
            xpAwarded: 123.45527616150717,
            totalXPBefore: 0,
            totalXPAfter: 123.45527616150717,
            levelBefore: 1,
            levelAfter: 2
        )
    ],
    presentation: WorkoutOutcomePresentationPayload = .benchFixture
) -> WorkoutOutcomePayload {
    WorkoutOutcomePayload(
        schemaVersion: 1,
        id: id,
        source: .hevy,
        sourceWorkoutID: "w1",
        workoutID: "w1",
        workoutTitle: "Workout",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: finalizedAt,
        energyXP: energyXP,
        totalXP: totalXP,
        totalLevelBefore: totalLevelBefore,
        totalLevelAfter: totalLevelAfter,
        skillAwards: skillAwards,
        reward: nil,
        presentation: presentation,
        seenAt: nil
    )
}

private extension WorkoutOutcomePresentationPayload {
    static let benchFixture = WorkoutOutcomePresentationPayload(
        contentVersion: 1,
        category: .levelUp,
        categoryIdentifier: .levelUp,
        title: "4 levels gained!",
        body: "Chest 1 → 4 · Triceps 1 → 2 · +497 XP.",
        iconToken: .skill(.chest),
        actionIdentifier: .viewLevels,
        actionTitle: "View levels",
        route: .workoutOutcome
    )

    static let summaryFixture = WorkoutOutcomePresentationPayload(
        contentVersion: 1,
        category: .workoutSummary,
        categoryIdentifier: .workoutSummary,
        title: "Workout scored",
        body: "+15 XP from Workout.",
        iconToken: .adventureLog,
        actionIdentifier: .viewWorkout,
        actionTitle: "View workout",
        route: .workoutOutcome
    )
}
