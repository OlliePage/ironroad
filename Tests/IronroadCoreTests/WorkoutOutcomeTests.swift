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

    @Test("A result that arrives late is listed under the day of its training, as its page is")
    func listedUnderItsDay() throws {
        let outcome = fixture()
        try #require(outcome.occurredAt != outcome.finalizedAt)
        #expect(ProgressionInboxItem.outcome(outcome).listedAt == outcome.occurredAt)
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
            muscleMemoryBonusXP: 234.5, bestLevelBefore: 12
        )
        let outcome = try fixture(skillAwards: [boosted, fixture().skillAwards[1]]).validated()

        // Round-trips with the bonus intact.
        let data = try APIJSONCoding.encode(outcome)
        let decoded = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: data)
        #expect(decoded.skillAwards.first { $0.skill == .chest }?.muscleMemoryBonusXP == 234.5)
        #expect(decoded.skillAwards.first { $0.skill == .chest }?.bestLevelBefore == 12)

        // A payload written before this field existed has no such key at
        // all; it must still decode, as zero (no tag), not fail.
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var awards = try #require(json["skillAwards"] as? [[String: Any]])
        awards[0].removeValue(forKey: "muscleMemoryBonusXP")
        awards[0].removeValue(forKey: "bestLevelBefore")
        json["skillAwards"] = awards
        let stripped = try APIJSONCoding.decode(
            WorkoutOutcomePayload.self,
            from: JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        )
        #expect(stripped.skillAwards.first { $0.skill == .chest }?.muscleMemoryBonusXP == 0)
        #expect(stripped.skillAwards.first { $0.skill == .chest }?.bestLevelBefore == nil)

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

    @Test("Pet wins, the bonus weekend and a comeback leave the wire only for a reader that cannot take them")
    func outcomeExtrasCanBeOmitted() throws {
        let full = try activityReceipt()
        let wire = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(full)) as? [String: Any])
        #expect(wire["petWins"] as? [String] == ["quads"])
        #expect(wire["bonusWeekend"] != nil && wire["comeback"] != nil)
        let encoder = APIJSONCoding.makeEncoder()
        encoder.userInfo[WorkoutOutcomePayload.omitExtrasFromEncoding] = true
        #expect(try encoder.encode(full) == APIJSONCoding.encode(activityReceipt(bonusWeekend: nil, comeback: nil, petWins: [])))
    }

    @Test("The bests a receipt is judged by survive the wire, and leave it for an app that refuses them")
    func bestsCanBeOmitted() throws {
        let full = try activityReceipt(bests: [.skill(.quads): 44, .fitness: 12])
        let wire = try APIJSONCoding.encode(full)
        #expect(try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: wire) == full)
        let sent = try #require(JSONSerialization.jsonObject(with: wire) as? [String: Any])
        #expect((sent["progression"] as? [String: Any])?["bests"] as? [String: Int] == ["quads": 44, "fitness": 12])
        let encoder = APIJSONCoding.makeEncoder()
        encoder.userInfo[WorkoutOutcomePayload.omitBestsFromEncoding] = true
        #expect(try encoder.encode(full) == APIJSONCoding.encode(activityReceipt()))
        #expect(full.restoringProgressionBeforeAward().progression?.bests == full.progression?.bests)
    }

    @Test("A receipt settled after its own XP landed reads back with the levels it raised")
    func lateSettledReceiptIsRestored() throws {
        let stored = try activityReceipt()
        #expect(stored.progression?.levelIncreases.isEmpty == true)
        #expect(stored.progression?.fitnessLevelIncrease == nil)
        let restored = stored.restoringProgressionBeforeAward()

        let raised = try #require(restored.progression).levelIncreases
        #expect(raised.map(\.skill) == [.quads, .glutes, .endurance])
        #expect(raised.map(\.levelBefore) == [42, 48, 21])
        #expect(raised.map(\.levelAfter) == [44, 49, 34])
        #expect(restored.totalLevelBefore == restored.totalLevelAfter - 16)
        #expect(restored.progression?.fitnessLevelIncrease != nil)
        // Nothing else moves: wording, seen time, rewards and the fading skill
        // are all as stored.
        let truth = try activityReceipt(before: [.quads: 48_004, .glutes: 88_870, .endurance: 5_070])
        #expect(restored == truth)
        #expect(ProgressionInboxItem.outcome(stored).restoringProgressionBeforeAward() == .outcome(truth))
        #expect(restored.restoringProgressionBeforeAward() == restored)
    }

    @Test("Only a wholly flat activity receipt is restored")
    func otherReceiptsAreLeftAlone() throws {
        let receipts = try [
            fixture(),
            activityReceipt(source: .hevy),
            activityReceipt(sourceWorkoutID: "derived-ride"),
            activityReceipt(awarded: [:]),
            // One awarded skill moved, so the flat ones beside it are the truth.
            activityReceipt(before: [.quads: 48_004]),
            // An old ride whose XP had mostly faded by the time it arrived.
            activityReceipt(before: [.quads: 58_000, .glutes: 100_600, .endurance: 21_612]),
            // Nine minutes of yoga after ten days off: the skill had faded by more
            // than the yoga paid, so its total really did go down.
            activityReceipt(awarded: [.flexibility: 1_962], before: [.flexibility: 93_683], after: [.flexibility: 93_572]),
            // Totals floored at zero cannot say what stood before the award.
            activityReceipt(awarded: [.chest: 100], after: [:])
        ]
        for receipt in receipts { #expect(receipt.restoringProgressionBeforeAward() == receipt) }
    }

    @Test("A skill is listed as changed only when a whole XP or a level moved")
    func visibleProgressionChange() {
        func row(_ before: Double, _ after: Double) -> WorkoutOutcomeSkillProgression {
            .init(skill: .prayer, totalXPBefore: before, totalXPAfter: after,
                  levelBefore: LevelCurve.level(forXP: Int(before)), levelAfter: LevelCurve.level(forXP: Int(after)))
        }
        #expect(!row(500, 500).isVisibleChange)
        #expect(!row(500, 499.8).isVisibleChange)
        #expect(!row(500, 500.4).isVisibleChange)
        #expect(row(500, 499).isVisibleChange)
        // Under one XP, but it crosses the 83 XP that level 2 costs.
        #expect(row(83.2, 82.9).isVisibleChange)
    }
}

/// An Apple Health activity's receipt. With no `before` figures it is flat: its
/// totals were read after its own XP had landed. Prayer fades a fraction of an
/// XP between the two reads, as a skill past its grace period does.
private func activityReceipt(
    source: WorkoutOutcomeSource = .healthKit,
    sourceWorkoutID: String = "activity-health-ride",
    awarded: [Skill: Double] = [.quads: 10_010, .glutes: 11_905, .endurance: 16_544],
    before: [Skill: Double] = [:],
    after: [Skill: Double] = [.quads: 58_014, .glutes: 100_775, .endurance: 21_614],
    bonusWeekend: BonusWeekend? = BonusWeekend(startsAt: Date(timeIntervalSince1970: 0)),
    comeback: Comeback? = Comeback(gapStartedAt: Date(timeIntervalSince1970: -700_000)),
    petWins: [Skill] = [.quads],
    bests: [LevelUpSubject: Int] = [:]
) throws -> WorkoutOutcomePayload {
    let finalizedAt = Date(timeIntervalSince1970: 9_000)
    let totalXP = awarded.values.reduce(0, +)
    let rows = Skill.allCases.map { skill -> WorkoutOutcomeSkillProgression in
        let last = skill == .prayer ? 499.8 : after[skill] ?? 0
        let first = skill == .prayer ? 500 : before[skill] ?? last
        return .init(skill: skill, totalXPBefore: first, totalXPAfter: last,
                     levelBefore: LevelCurve.level(forXP: Int(first)), levelAfter: LevelCurve.level(forXP: Int(last)))
    }
    let awards = rows.compactMap { row -> WorkoutOutcomeSkillAward? in
        guard let xp = awarded[row.skill] else { return nil }
        return .init(skill: row.skill, xpAwarded: xp, totalXPBefore: row.totalXPBefore, totalXPAfter: row.totalXPAfter,
                     levelBefore: row.levelBefore, levelAfter: row.levelAfter,
                     muscleMemoryBonusXP: row.skill == .endurance ? 277 : 0)
    }
    return try WorkoutOutcomePayload(
        schemaVersion: 2,
        id: "evt_0123456789abcdef0123456789abcdef",
        source: source,
        sourceWorkoutID: sourceWorkoutID,
        workoutID: sourceWorkoutID,
        workoutTitle: "Cycling",
        occurredAt: Date(timeIntervalSince1970: 1_000),
        finalizedAt: finalizedAt,
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: totalXP,
        totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore },
        totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter },
        skillAwards: awards,
        reward: .sealed(dropID: sourceWorkoutID),
        presentation: .summaryFixture,
        seenAt: finalizedAt.addingTimeInterval(60),
        progression: .init(asOf: finalizedAt, skills: rows, bests: bests),
        kinetics: Kinetics.forge(xp: totalXP, bankedUnits: 3_990_000),
        bonusWeekend: bonusWeekend,
        comeback: comeback,
        petWins: petWins
    ).validated()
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
