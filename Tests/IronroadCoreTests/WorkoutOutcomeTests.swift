import Foundation
import Testing

@testable import IronroadCore

@Suite("Workout outcome wire contract")
struct WorkoutOutcomeTests {
    @Test("A workout inbox item rejects a digest field even when null")
    func mixedDigestEnvelopeFails() throws {
        var json = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(ProgressionInboxItem.outcome(fixture()))) as? [String: Any])
        json["decayDigest"] = NSNull()
        #expect(throws: (any Error).self) {
            try APIJSONCoding.decode(ProgressionInboxItem.self, from: JSONSerialization.data(withJSONObject: json))
        }
    }

    @Test("A workout receipt cannot masquerade as a correction")
    func correctionPresentationIsNotAWorkout() throws {
        let presentation = try CorrectionContentV1.make(cause: .rescore, skills: [
            .init(skill: .chest, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1)
        ])
        #expect(throws: WorkoutOutcomeValidationError.self) { try fixture(presentation: presentation).validated() }
    }
    @Test("Schema two keeps earned XP separate from signed current progression")
    func schemaTwoEarnedAndSignedProgression() throws {
        var json = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(fixture())) as? [String: Any])
        let skills: [[String: Any]] = Skill.allCases.map { skill in
            let before = skill == .chest ? 900.0 : 0
            let after = skill == .chest ? 400.0 : 0
            return ["skill": skill.rawValue, "totalXPBefore": before, "totalXPAfter": after,
                    "levelBefore": LevelCurve.level(forXP: Int(before)),
                    "levelAfter": LevelCurve.level(forXP: Int(after))]
        }
        json["schemaVersion"] = 2
        json["totalXP"] = 100.0
        json["totalLevelBefore"] = 14 + LevelCurve.level(forXP: 900)
        json["totalLevelAfter"] = 14 + LevelCurve.level(forXP: 400)
        json["skillAwards"] = [skills[0].merging(["xpAwarded": 100.0]) { _, new in new }]
        json["progression"] = ["asOf": json["finalizedAt"]!, "skills": skills]
        json["presentation"] = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(WorkoutOutcomePresentationPayload.summaryFixture))
        let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        let decoded = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: data)
        #expect(decoded.schemaVersion == 2)
        #expect(decoded.totalXP == 100)
        #expect(decoded.skillAwards[0].totalXPAfter - decoded.skillAwards[0].totalXPBefore == -500)
        #expect(decoded.progression?.skills.first?.xpChange == -500)
        #expect(try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: APIJSONCoding.encode(decoded)) == decoded)
        for snapshot: Any in [NSNull(), ["asOf": json["finalizedAt"]!, "skills": Array(skills.dropLast())],
                              ["asOf": "1970-01-01T00:01:40Z", "skills": skills]] {
            var invalid = json
            invalid["progression"] = snapshot
            #expect(throws: (any Error).self) {
                _ = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: JSONSerialization.data(withJSONObject: invalid))
            }
        }
        json["schemaVersion"] = 1
        #expect(throws: (any Error).self) {
            _ = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: JSONSerialization.data(withJSONObject: json))
        }
    }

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

    @Test("Only an Apple Health result a day old or more is too late to announce")
    func onlyALateHealthResultIsOldNews() {
        let end = Date(timeIntervalSince1970: 1_790_000_000)
        for (seconds, late) in [(-120.0, false), (0, false), (86_399, false), (86_400, true), (6_912_000, true)] {
            func isTooLate(_ source: WorkoutOutcomeSource) -> Bool {
                WorkoutOutcomeNotices.isTooLate(source: source, occurredAt: end, finalizedAt: end.addingTimeInterval(seconds))
            }
            #expect(isTooLate(.healthKit) == late)
            #expect(!isTooLate(.hevy))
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

    @Test("A muscle-memory bonus is additive: old payloads decode as zero, new ones round-trip")
    func muscleMemoryBonusIsAdditive() throws {
        let base = fixture().skillAwards[0]
        let boosted = WorkoutOutcomeSkillAward(
            skill: base.skill, xpAwarded: base.xpAwarded, totalXPBefore: base.totalXPBefore,
            totalXPAfter: base.totalXPAfter, levelBefore: base.levelBefore, levelAfter: base.levelAfter,
            muscleMemoryBonusXP: 234.5
        )
        let outcome = try fixture(skillAwards: [boosted, fixture().skillAwards[1]]).validated()

        // Round-trips with the bonus intact.
        let data = try APIJSONCoding.encode(outcome)
        let decoded = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: data)
        #expect(decoded.skillAwards.first { $0.skill == .chest }?.muscleMemoryBonusXP == 234.5)

        // A payload written before this field existed has no such key at
        // all; it must still decode, as zero (no tag), not fail.
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var awards = try #require(json["skillAwards"] as? [[String: Any]])
        awards[0].removeValue(forKey: "muscleMemoryBonusXP")
        json["skillAwards"] = awards
        let stripped = try APIJSONCoding.decode(
            WorkoutOutcomePayload.self,
            from: JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        )
        #expect(stripped.skillAwards.first { $0.skill == .chest }?.muscleMemoryBonusXP == 0)

        // A bonus that claims more than the skill's own awarded XP is
        // rejected: the tag can never be dishonest about how much of the
        // session's XP it accounts for.
        #expect(throws: WorkoutOutcomeValidationError.self) {
            try validateWorkoutOutcome(fixture(skillAwards: [
                WorkoutOutcomeSkillAward(
                    skill: base.skill, xpAwarded: base.xpAwarded, totalXPBefore: base.totalXPBefore,
                    totalXPAfter: base.totalXPAfter, levelBefore: base.levelBefore, levelAfter: base.levelAfter,
                    muscleMemoryBonusXP: base.xpAwarded + 0.1
                ),
                fixture().skillAwards[1]
            ]))
        }
    }

    @Test("Pet-win evidence is additive, ordered and preserved alongside the complete receipt")
    func petWinEvidenceCompatibility() throws {
        let original = try APIJSONCoding.encode(fixture())
        var json = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        #expect(json["petWins"] == nil)
        #expect(try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: original).petWins.isEmpty)
        json["petWins"] = ["chest", "back"]
        let decoded = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.petWins == [.chest, .back])
        let roundTrip = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: APIJSONCoding.encode(decoded))
        #expect(roundTrip == decoded)
        #expect(roundTrip.skillAwards == fixture().skillAwards)
        #expect(roundTrip.energyXP == fixture().energyXP)
        #expect(roundTrip.totalXP == fixture().totalXP)
        for invalid in [["back", "chest"], ["chest", "chest"], ["unknown"]] {
            json["petWins"] = invalid
            #expect(throws: (any Error).self) {
                try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: JSONSerialization.data(withJSONObject: json))
            }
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
