import Foundation
import Testing

@testable import IronroadCore

private func history(
    liftingSkills: [ClueScrollHistory.SkillHistory] = [],
    trainedRecentlySkills: Set<Skill> = [],
    sessionCount: Int = 0
) -> ClueScrollHistory {
    ClueScrollHistory(
        liftingSkills: liftingSkills,
        trainedRecentlySkills: trainedRecentlySkills,
        sessionCount: sessionCount
    )
}

private let fullHistory = history(
    liftingSkills: Skill.lifting.map {
        ClueScrollHistory.SkillHistory(skill: $0, bestSessionSetCount: 10, bestSessionVolume: 1_000)
    },
    trainedRecentlySkills: Set(Skill.lifting),
    sessionCount: 20
)

@Suite("Clue scroll rules")
struct ClueScrollRulesTests {
    @Test("The default chance is zero below zero XP and scales up to the cap")
    func chanceShape() {
        let rules = ClueScrollRules.default
        #expect(rules.chance(baseWorkoutXP: 0) == 0)
        #expect(rules.chance(baseWorkoutXP: -10) == 0)
        #expect(rules.chance(baseWorkoutXP: .nan) == 0)
        #expect(abs(rules.chance(baseWorkoutXP: 625) - 0.05) < 1e-10)
        #expect(rules.chance(baseWorkoutXP: 1_000_000) == rules.maximumChance)
    }

    @Test("validate() accepts the default and refuses a zero or negative field")
    func validation() throws {
        try ClueScrollRules.default.validate()

        var bad = ClueScrollRules.default
        bad.maximumChance = 0
        #expect(throws: ClueScrollRules.ValidationError.invalidMaximumChance) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.baseXPPerUnitChance = 0
        #expect(throws: ClueScrollRules.ValidationError.invalidBaseXPPerUnitChance) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.maximumActiveScrolls = 0
        #expect(throws: ClueScrollRules.ValidationError.invalidMaximumActiveScrolls) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.historyDays = 0
        #expect(throws: ClueScrollRules.ValidationError.invalidHistoryDays) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.untrainedDays = 0
        #expect(throws: ClueScrollRules.ValidationError.invalidUntrainedDays) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.setsRange = 0...5
        #expect(throws: ClueScrollRules.ValidationError.invalidSetsRange) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.untrainedRange = 0...4
        #expect(throws: ClueScrollRules.ValidationError.invalidUntrainedRange) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.volumeTargetMultiplier = 0
        #expect(throws: ClueScrollRules.ValidationError.invalidVolumeTargetMultiplier) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.volumeRounding = 0
        #expect(throws: ClueScrollRules.ValidationError.invalidVolumeRounding) { try bad.validate() }

        // `>= 1`, not merely `> 0` (fixer pass L9): a fractional rounding
        // below 1 kg survives the naive `> 0` check but truncates
        // `VolumeOnSkillTemplate.draw`'s `Int(rawTarget / volumeRounding)`
        // to 0 for a small enough `rawTarget`, violating `clue_scroll`'s own
        // `CHECK (target > 0)` inside the score transaction.
        bad = ClueScrollRules.default
        bad.volumeRounding = 0.5
        #expect(throws: ClueScrollRules.ValidationError.invalidVolumeRounding) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.sessionsRange = 0...4
        #expect(throws: ClueScrollRules.ValidationError.invalidSessionsRange) { try bad.validate() }

        bad = ClueScrollRules.default
        bad.rewardFragments = 0
        #expect(throws: ClueScrollRules.ValidationError.invalidRewardFragments) { try bad.validate() }
    }

    @Test("One scroll at a time, and no expiry to configure")
    func oneAtATimeAndNoClock() {
        let rules = ClueScrollRules.default
        #expect(rules.maximumActiveScrolls == 1)
    }

    @Test("validate() still refuses a cap below one")
    func validateRefusesZeroCap() {
        var rules = ClueScrollRules.default
        rules.maximumActiveScrolls = 0
        #expect(throws: (any Error).self) { try rules.validate() }
    }
}

@Suite("Clue scroll templates")
struct ClueScrollTemplatesTests {
    @Test("The registry holds the plan's four templates, in table order")
    func registryOrder() {
        #expect(ClueScrollTemplates.all.map(\.id) == [
            .setsOnSkill, .untrainedSkills, .volumeOnSkill, .sessionsSinceIssue
        ])
    }

    @Test("The fourth template counts sessions since the scroll was issued")
    func fourthTemplateIsSinceIssue() {
        #expect(ClueScrollTemplateID.sessionsSinceIssue.rawValue == "sessions_since_issue")
        #expect(ClueScrollTemplateID(rawValue: "sessions_in_window") == nil)
        #expect(ClueScrollTemplateID.allCases.count == 4)
    }

    @Test("sets_on_skill is eligible only with lifting history, and draws within setsRange")
    func setsOnSkillEligibilityAndBounds() {
        let template = ClueScrollTemplates.template(for: .setsOnSkill)
        #expect(template.eligible(history: history(), rules: .default) == false)
        #expect(template.eligible(history: fullHistory, rules: .default))

        var stream = SeededStream(seed: 1, name: "test")
        for _ in 0..<50 {
            guard let params = template.draw(stream: &stream, history: fullHistory, rules: .default)
            else { continue }
            #expect(Skill.lifting.contains(params.skill!))
            #expect(ClueScrollRules.default.setsRange.contains(params.target))
        }
    }

    @Test("untrained_skills is eligible only with at least untrainedRange.lowerBound untrained skills, and caps k")
    func untrainedSkillsEligibilityAndCap() {
        let template = ClueScrollTemplates.template(for: .untrainedSkills)

        // Only one untrained lifting skill: below the range's lower bound (2).
        let almostAllTrained = history(
            trainedRecentlySkills: Set(Skill.lifting.dropFirst())
        )
        #expect(template.eligible(history: almostAllTrained, rules: .default) == false)

        // Exactly two untrained, but with some real lifting history (fixer
        // pass L6: a completely blank `liftingSkills` now makes this
        // template ineligible regardless of `trainedRecentlySkills` — see
        // the dedicated test below): eligible, and k must be exactly 2
        // (capped). `params.skills` now carries the FULL candidate set
        // (fixer pass H2), not merely `k` of them — here that happens to
        // still be exactly 2, since only 2 candidates exist at all.
        let twoUntrained = history(
            liftingSkills: Skill.lifting.map {
                ClueScrollHistory.SkillHistory(skill: $0, bestSessionSetCount: 5, bestSessionVolume: 500)
            },
            trainedRecentlySkills: Set(Skill.lifting.dropFirst(2))
        )
        #expect(template.eligible(history: twoUntrained, rules: .default))
        var stream = SeededStream(seed: 7, name: "test")
        let params = template.draw(stream: &stream, history: twoUntrained, rules: .default)
        #expect(params?.target == 2)
        #expect(params?.skills.count == 2)
        let drawnSkills = Set(params?.skills ?? [])
        let eligibleSkills = Set(Skill.lifting.prefix(2))
        #expect(drawnSkills.isSubset(of: eligibleSkills))
        #expect(params?.windowDays == Int(ClueScrollRules.default.untrainedDays))

        // Trained historically but nothing recently (distinct from a
        // brand-new account with no lifting history at all, gated out
        // below): k can reach the untrained range's upper bound.
        let allUntrainedRecently = history(
            liftingSkills: Skill.lifting.map {
                ClueScrollHistory.SkillHistory(skill: $0, bestSessionSetCount: 5, bestSessionVolume: 500)
            }
        )
        var seenUpperBound = false
        for seed in 0..<200 {
            var s = SeededStream(seed: UInt64(seed), name: "test")
            let p = template.draw(stream: &s, history: allUntrainedRecently, rules: .default)
            if p?.target == ClueScrollRules.default.untrainedRange.upperBound { seenUpperBound = true }
            #expect(ClueScrollRules.default.untrainedRange.contains(p?.target ?? 0))
        }
        #expect(seenUpperBound)
    }

    @Test("untrained_skills is ineligible for a brand-new account with no lifting history at all (fixer pass L6)")
    func untrainedSkillsIneligibleWithNoLiftingHistoryAtAll() {
        let template = ClueScrollTemplates.template(for: .untrainedSkills)
        // Plenty of "untrained" candidates by the raw count alone, but
        // `liftingSkills` is empty — nothing has ever actually been lifted —
        // so "skills you have left alone" would be meaningless.
        #expect(template.eligible(history: history(), rules: .default) == false)
        var stream = SeededStream(seed: 1, name: "test")
        #expect(template.draw(stream: &stream, history: history(), rules: .default) == nil)
    }

    @Test("untrained_skills stores the FULL candidate set in params.skills, and any target-many of them count (fixer pass H2)")
    func untrainedSkillsStoresFullCandidateSet() throws {
        let template = ClueScrollTemplates.template(for: .untrainedSkills)
        // Five untrained candidates — more than `untrainedRange.upperBound`
        // (4) — so the drawn `target` is necessarily fewer than the
        // candidate count, the exact shape that exposed the bug: before this
        // fix, `params.skills` held only `target`-many pre-chosen skills, so
        // touching any *other* untrained skill never counted, even though
        // the condition text ("reaching {k} of these skills…") promises any
        // of them do.
        let fiveUntrained = history(
            liftingSkills: Skill.lifting.map {
                ClueScrollHistory.SkillHistory(skill: $0, bestSessionSetCount: 5, bestSessionVolume: 500)
            },
            trainedRecentlySkills: Set(Skill.lifting.dropFirst(5))
        )
        var stream = SeededStream(seed: 11, name: "test")
        let params = try #require(template.draw(stream: &stream, history: fiveUntrained, rules: .default))
        #expect(params.skills.count == 5)
        #expect(Set(params.skills) == Set(Skill.lifting.prefix(5)))
        #expect(params.target < params.skills.count)

        // Touching the LAST two candidates — never the ones a fixed
        // pre-chosen subset would have picked first — still counts fully.
        let touchedLastTwo = ClueScrollSession(
            scoredSetCountBySkill: Dictionary(
                uniqueKeysWithValues: params.skills.suffix(2).map { ($0, 1) }
            ),
            volumeBySkill: [:]
        )
        #expect(template.progress(params: params, session: touchedLastTwo, sessionsInWindow: 0) == 2)
    }

    @Test("volume_on_skill is ineligible without volume history, and rounds its target up")
    func volumeOnSkillRounding() {
        let template = ClueScrollTemplates.template(for: .volumeOnSkill)
        #expect(template.eligible(history: history(), rules: .default) == false)

        let single = history(liftingSkills: [
            ClueScrollHistory.SkillHistory(skill: .chest, bestSessionSetCount: 5, bestSessionVolume: 1_000)
        ])
        #expect(template.eligible(history: single, rules: .default))
        var stream = SeededStream(seed: 3, name: "test")
        let params = template.draw(stream: &stream, history: single, rules: .default)
        // 1.10 * 1000 = 1100, already a multiple of 50.
        #expect(params?.target == 1_100)
        #expect(params?.skill == .chest)

        let oddVolume = history(liftingSkills: [
            ClueScrollHistory.SkillHistory(skill: .back, bestSessionSetCount: 5, bestSessionVolume: 933)
        ])
        var stream2 = SeededStream(seed: 3, name: "test")
        let oddParams = template.draw(stream: &stream2, history: oddVolume, rules: .default)
        // 1.10 * 933 = 1026.3 -> rounded up to the next 50 -> 1050.
        #expect(oddParams?.target == 1_050)
    }

    @Test("sessions_since_issue is always eligible and draws within sessionsRange")
    func sessionsSinceIssueAlwaysEligible() {
        let template = ClueScrollTemplates.template(for: .sessionsSinceIssue)
        #expect(template.eligible(history: history(), rules: .default))
        var stream = SeededStream(seed: 9, name: "test")
        for _ in 0..<20 {
            let params = template.draw(stream: &stream, history: history(), rules: .default)
            #expect(ClueScrollRules.default.sessionsRange.contains(params?.target ?? 0))
        }
    }

    @Test("Every generated condition string passes the banned-word scan, aside from the skill it names")
    func conditionTextPassesBannedWordScan() {
        let cases: [(ClueScrollTemplateID, ClueScrollParameters)] = [
            (.setsOnSkill, ClueScrollParameters(skill: .chest, target: 10)),
            (.untrainedSkills, ClueScrollParameters(skills: [.back, .quads], target: 2, windowDays: 30)),
            (.volumeOnSkill, ClueScrollParameters(skill: .shoulders, target: 1_100)),
            (.sessionsSinceIssue, ClueScrollParameters(target: 3))
        ]
        for (id, params) in cases {
            let template = ClueScrollTemplates.template(for: id)
            let text = template.conditionText(params: params)
            let allowedSkillWords = Set(
                (params.skill.map { [$0] } ?? params.skills).map { $0.displayName.lowercased() }
            )
            let violations = Set(FightSurfaceStyle.violations(in: text)).subtracting(allowedSkillWords)
            #expect(violations.isEmpty, "\(id): \"\(text)\" contains \(violations)")
        }
    }
}

@Suite("Clue scroll generation")
struct ClueScrollGeneratorTests {
    @Test("The same seed and source ref always generate the identical scroll")
    func deterministic() {
        let first = ClueScrollGenerator.generate(
            seed: 42, sourceRef: "workout-1", history: fullHistory
        )
        let second = ClueScrollGenerator.generate(
            seed: 42, sourceRef: "workout-1", history: fullHistory
        )
        #expect(first == second)
    }

    @Test("A different source ref (a retried ingest of a different workout) can generate differently")
    func differentSourceRefCanDiffer() {
        var sawADifference = false
        for index in 0..<20 {
            let a = ClueScrollGenerator.generate(
                seed: 42, sourceRef: "workout-\(index)", history: fullHistory
            )
            let b = ClueScrollGenerator.generate(
                seed: 42, sourceRef: "workout-\(index)-b", history: fullHistory
            )
            if a != b { sawADifference = true }
        }
        #expect(sawADifference)
    }

    @Test("A blank history is never left with no scroll: sessions_since_issue is the only always-eligible template")
    func blankHistoryStillGenerates() {
        // No lifting history at all: `sets_on_skill` and `volume_on_skill`
        // are both ineligible (neither has a skill to draw), and — fixer
        // pass L6 — so is `untrained_skills` now, for a brand-new account
        // with nothing ever lifted: only `sessions_since_issue` always is. A
        // scroll is always generated, and it is always that one.
        for seed in UInt64(0)..<50 {
            let generated = ClueScrollGenerator.generate(
                seed: seed, sourceRef: "w1", history: history(sessionCount: 0)
            )
            #expect(generated?.templateID == .sessionsSinceIssue)
        }
    }

    @Test("The reward is one of the three fragment sets, quantity rewardFragments")
    func rewardShape() throws {
        let generated = ClueScrollGenerator.generate(seed: 5, sourceRef: "w1", history: fullHistory)
        let itemID = try #require(generated?.rewardItemID)
        #expect(FragmentSets.all.map(\.itemID).contains(itemID))
        #expect(generated?.rewardQuantity == ClueScrollRules.default.rewardFragments)
    }
}

@Suite("Clue scroll judge")
struct ClueScrollJudgeTests {
    private func record(
        templateID: ClueScrollTemplateID,
        params: ClueScrollParameters,
        target: Int
    ) -> ClueScrollRecord {
        ClueScrollRecord(
            id: 1, source: .session, sourceRef: "w1", templateID: templateID, params: params,
            conditionText: "", target: target, issuedAt: Date(timeIntervalSince1970: 0),
            completedAt: nil,
            completedWorkoutID: nil, rewardItemID: FragmentSets.ironFrame.itemID, rewardQuantity: 2
        )
    }

    @Test("sets_on_skill progress is the session's scored-set count for that skill")
    func setsOnSkill() {
        let scroll = record(templateID: .setsOnSkill, params: ClueScrollParameters(skill: .chest, target: 10), target: 10)
        let session = ClueScrollSession(
            scoredSetCountBySkill: [.chest: 7, .back: 20], volumeBySkill: [:]
        )
        #expect(ClueScrollJudge.evaluate(scroll: scroll, session: session, sessionsInWindow: 0) == 7)
    }

    @Test("untrained_skills progress counts only the scroll's own drawn skills")
    func untrainedSkills() {
        let params = ClueScrollParameters(skills: [.back, .quads, .core], target: 3)
        let scroll = record(templateID: .untrainedSkills, params: params, target: 3)
        let session = ClueScrollSession(
            scoredSetCountBySkill: [.back: 1, .core: 1, .chest: 5], volumeBySkill: [:]
        )
        #expect(ClueScrollJudge.evaluate(scroll: scroll, session: session, sessionsInWindow: 0) == 2)
    }

    @Test("volume_on_skill progress is the session's volume for that skill, floored")
    func volumeOnSkill() {
        let scroll = record(templateID: .volumeOnSkill, params: ClueScrollParameters(skill: .back, target: 1_000), target: 1_000)
        let session = ClueScrollSession(scoredSetCountBySkill: [:], volumeBySkill: [.back: 999.9])
        #expect(ClueScrollJudge.evaluate(scroll: scroll, session: session, sessionsInWindow: 0) == 999)
    }

    @Test("sessions_since_issue progress is whatever the caller counted")
    func sessionsSinceIssue() {
        let scroll = record(templateID: .sessionsSinceIssue, params: ClueScrollParameters(target: 3), target: 3)
        let session = ClueScrollSession(scoredSetCountBySkill: [:], volumeBySkill: [:])
        #expect(ClueScrollJudge.evaluate(scroll: scroll, session: session, sessionsInWindow: 2) == 2)
        #expect(ClueScrollJudge.evaluate(scroll: scroll, session: session, sessionsInWindow: 3) == 3)
    }

    @Test("Completion is progress >= target, decided by the caller")
    func completionBoundary() {
        let scroll = record(templateID: .setsOnSkill, params: ClueScrollParameters(skill: .chest, target: 10), target: 10)
        let short = ClueScrollSession(scoredSetCountBySkill: [.chest: 9], volumeBySkill: [:])
        let exact = ClueScrollSession(scoredSetCountBySkill: [.chest: 10], volumeBySkill: [:])
        #expect(ClueScrollJudge.evaluate(scroll: scroll, session: short, sessionsInWindow: 0) < scroll.target)
        #expect(ClueScrollJudge.evaluate(scroll: scroll, session: exact, sessionsInWindow: 0) >= scroll.target)
    }
}

@Suite("Clue scroll session facts")
struct ClueScrollSessionTests {
    @Test("Facts come only from scored sets, and a two-skill attribution counts fully for each")
    func fromWorkout() {
        let workout = WorkoutDetailPayload(
            id: "w1", title: "Workout", startedAt: nil, endedAt: Date(timeIntervalSince1970: 0),
            attributions: [], exercises: [
                WorkoutExercisePayload(
                    index: 0, title: "Bench", templateID: "t1",
                    sets: [
                        WorkoutSetPayload(
                            index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
                            distanceMetres: nil, durationSeconds: nil, rpe: nil,
                            attributions: [
                                WorkoutXPAttributionPayload(skill: .chest, xp: 10),
                                WorkoutXPAttributionPayload(skill: .triceps, xp: 5)
                            ],
                            isScored: true, message: nil
                        ),
                        WorkoutSetPayload(
                            index: 1, type: "unknown", weightKilograms: 999, repetitions: 999,
                            distanceMetres: nil, durationSeconds: nil, rpe: nil,
                            attributions: [], isScored: false, message: "not scored"
                        )
                    ]
                )
            ],
            detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: nil
        )

        let session = ClueScrollSession.from(workout: workout)
        #expect(session.scoredSetCountBySkill == [.chest: 1, .triceps: 1])
        #expect(session.volumeBySkill == [.chest: 500, .triceps: 500])
        #expect(session.skillsTouched == [.chest, .triceps])
    }
}
