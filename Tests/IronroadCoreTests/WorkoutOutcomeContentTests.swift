import Foundation
import Testing

@testable import IronroadCore

@Suite("Workout outcome content")
struct WorkoutOutcomeContentTests {
    @Test("A result names the level lost, alone or beside one gained, and never celebrates it")
    func currentSnapshotDrivesVersionTwoCopy() throws {
        let award = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: 600, totalXPBefore: 900, totalXPAfter: 400,
            levelBefore: LevelCurve.level(forXP: 900), levelAfter: LevelCurve.level(forXP: 400))
        for collateralRise in [true, false] {
            let progression = WorkoutOutcomeProgressionSnapshot(asOf: Date(timeIntervalSince1970: 100), skills: Skill.allCases.map { skill in
                let before = skill == .chest ? 900.0 : 0
                let after = skill == .chest ? 400.0 : (skill == .back && collateralRise ? 120 : 0)
                return .init(skill: skill, totalXPBefore: before, totalXPAfter: after,
                             levelBefore: LevelCurve.level(forXP: Int(before)), levelAfter: LevelCurve.level(forXP: Int(after)))
            })
            let result = try WorkoutOutcomePresenter.make(
                facts: .init(workoutTitle: "Workout", totalXP: 600, skillAwards: [award], reward: nil, progression: progression),
                preferences: .defaults, content: EnglishWorkoutOutcomeContentV2())
            #expect(result.presentation.contentVersion == 2)
            let fell = " Chest fell from level \(award.levelBefore) to \(award.levelAfter)."
            if collateralRise {
                #expect(result.presentation.category == .levelUp)
                #expect(result.presentation.title == "One up, one down")
                #expect(result.presentation.body == "Back is now level 2. 600 XP earned from Workout." + fell)
                #expect(result.presentation.actionIdentifier == .viewLevels)
            } else {
                #expect(result.presentation.category == .workoutSummary)
                #expect(result.presentation.body == "600 XP earned from Workout. Current stats updated." + fell)
                #expect(result.presentation.title == "\(award.levelBefore - award.levelAfter) levels lost" && result.isPushEligible)
            }
        }
    }

    @Test("Level up and gained are only for levels never held before")
    func regained() throws {
        func words(_ awards: [WorkoutOutcomeSkillAward]) throws -> [String] {
            let shown = try WorkoutOutcomePresenter.make(facts: .init(workoutTitle: "Workout", totalXP: 600, skillAwards: awards, reward: nil),
                preferences: .defaults, content: EnglishWorkoutOutcomeContentV3()).presentation
            #expect(shown.category == .levelUp && shown.actionIdentifier == .viewLevels)
            return [shown.title, shown.body]
        }
        func award(_ skill: Skill, _ before: Int, _ after: Int, best: Int?) -> WorkoutOutcomeSkillAward {
            .init(skill: skill, xpAwarded: 300, totalXPBefore: Double(LevelCurve.xp(forLevel: before)), totalXPAfter: Double(LevelCurve.xp(forLevel: after)),
                  levelBefore: before, levelAfter: after, bestLevelBefore: best)
        }
        #expect(try words([award(.chest, 68, 69, best: 72)])
            == ["Back to level 69", "Chest is back to level 69. Its best is 72. 600 XP earned from Workout."])
        #expect(try words([award(.chest, 68, 69, best: 69)])[1] == "Chest is back to level 69, its best. 600 XP earned from Workout.")
        #expect(try words([award(.chest, 68, 69, best: 68)])[0] == "Level up!")
        #expect(try words([award(.chest, 68, 69, best: nil)])[0] == "Level up!")
        #expect(try words([award(.chest, 5, 9, best: 9), award(.back, 1, 2, best: 1)])[0] == "1 level gained, 4 won back")
        #expect(try words([award(.chest, 5, 9, best: 7), award(.back, 1, 2, best: 1)])[0] == "3 levels gained, 2 won back")
        #expect(try words([award(.chest, 5, 7, best: 9), award(.back, 1, 2, best: 2)])[0] == "3 levels won back")
        // One skill alone is named by the level it reached, however many it climbed: new past its best, and otherwise back.
        #expect(try words([award(.chest, 5, 9, best: 7)]) == ["Level up!", "Chest is now level 9. 600 XP earned from Workout."])
        #expect(try words([award(.chest, 5, 7, best: 9)])
            == ["Back to level 7", "Chest is back to level 7. Its best is 9. 600 XP earned from Workout."])

        // The workout paid Back, and Chest is up because its fading was undone.
        let rows = Skill.allCases.map { skill in
            WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: 0, totalXPAfter: 0, levelBefore: skill == .chest ? 5 : 1,
                                           levelAfter: skill == .chest ? 7 : 1)
        }
        let undone = try WorkoutOutcomePresenter.make(facts: .init(workoutTitle: "Workout", totalXP: 600, skillAwards: [award(.back, 1, 1, best: nil)],
            reward: nil, progression: .init(asOf: Date(timeIntervalSince1970: 100), skills: rows, bests: [.skill(.chest): 9])),
            preferences: .defaults, content: EnglishWorkoutOutcomeContentV3()).presentation
        #expect(undone.title == "Back to level 7" && undone.body == "Chest is back to level 7. Its best is 9. 600 XP earned from Workout.")
    }

    @Test("More than two levelled skills are truncated with canonical ties")
    func truncation() throws {
        let awards: [WorkoutOutcomeSkillAward] = [
            .init(skill: .chest, xpAwarded: 300, totalXPBefore: 0, totalXPAfter: 300, levelBefore: 1, levelAfter: 4),
            .init(skill: .back, xpAwarded: 300, totalXPBefore: 0, totalXPAfter: 300, levelBefore: 1, levelAfter: 4),
            .init(skill: .triceps, xpAwarded: 100, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2)
        ]
        let result = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Workout", totalXP: 700, skillAwards: awards, reward: nil),
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        )

        #expect(result.presentation.body == "Chest 1 → 4 · Back 1 → 4 · +1 more · +700 XP.")
    }

    @Test("Plain text bounds reject controls line breaks and oversized content")
    func bounds() {
        #expect(throws: WorkoutOutcomeContentError.self) {
            try WorkoutOutcomeContent(
                title: "Bad\nTitle",
                body: "Body",
                iconToken: .adventureLog,
                actionIdentifier: .viewWorkout,
                actionTitle: "View"
            ).validated()
        }
        #expect(
            WorkoutOutcomeText.sanitizedWorkoutTitle("  Long\n workout\tname  ")
                == "Long workout name"
        )
        #expect(throws: WorkoutOutcomeContentError.self) {
            try WorkoutOutcomeContent(
                title: String(repeating: "x", count: 129),
                body: "Body",
                iconToken: .adventureLog,
                actionIdentifier: .viewWorkout,
                actionTitle: "View"
            ).validated()
        }
    }

    @Test("Several levels lost are counted, the two that fell furthest named, and nothing earned is no reason to be quiet")
    func fallsAreCounted() throws {
        let after: [Skill: Int] = [.chest: 9, .back: 7, .triceps: 9]
        let progression = WorkoutOutcomeProgressionSnapshot(asOf: Date(timeIntervalSince1970: 100), skills: Skill.allCases.map {
            let level = after[$0] ?? 10
            return .init(skill: $0, totalXPBefore: Double(LevelCurve.xp(forLevel: 10)), totalXPAfter: Double(LevelCurve.xp(forLevel: level)),
                         levelBefore: 10, levelAfter: level)
        })
        let result = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Workout", totalXP: 0, skillAwards: [], reward: nil, progression: progression),
            preferences: .defaults, content: EnglishWorkoutOutcomeContentV3())
        #expect(result.presentation.title == "5 levels lost" && result.presentation.category == .workoutSummary && result.isPushEligible)
        #expect(result.presentation.body.hasSuffix(" Back fell from level 10 to 7. Chest fell from level 10 to 9. 1 more fell."))
    }

    @Test("One up and one down has a title of its own, more have another, and a result that did not do both has neither")
    func mixedTitles() {
        func title(_ moves: [Skill: (Int, Int)]) -> String? {
            WorkoutOutcomePresenter.mixedTitle(.init(asOf: Date(timeIntervalSince1970: 100), skills: Skill.allCases.map { skill in
                let (before, after) = moves[skill] ?? (1, 1)
                return .init(skill: skill, totalXPBefore: Double(LevelCurve.xp(forLevel: before)),
                             totalXPAfter: Double(LevelCurve.xp(forLevel: after)), levelBefore: before, levelAfter: after)
            }))
        }
        #expect(title([.back: (1, 2), .chest: (3, 2)]) == "One up, one down")
        #expect(title([.back: (1, 2), .biceps: (1, 2), .chest: (3, 2)]) == "Levels up and down")
        #expect(title([.back: (1, 2), .chest: (3, 2), .shoulders: (3, 2)]) == "Levels up and down")
        #expect(title([.back: (1, 30), .chest: (3, 2)]) == "Levels up and down", "Power rose too")
        #expect(title([.back: (1, 2)]) == nil && title([.chest: (3, 2)]) == nil && WorkoutOutcomePresenter.mixedTitle(nil) == nil)
    }

    @Test("With level-up notices off, a result that lost a level and gained one says both, the loss first")
    func bothToldWithLevelNoticesOff() throws {
        let quiet = NotificationPreferenceSet(workoutSummaries: true, levelUps: false, lootReady: true,
                                              zeroXPDiagnostics: true, decayWarnings: true, bonusEvents: true)
        func shown(back: Int, chest: Int = 2, reward: WorkoutOutcomeReward? = nil) throws -> WorkoutOutcomePresentationPayload {
            let reached = [Skill.back: back, .chest: chest]
            let progression = WorkoutOutcomeProgressionSnapshot(asOf: Date(timeIntervalSince1970: 100), skills: Skill.allCases.map { skill in
                let before = skill == .chest ? 3 : 1, after = reached[skill] ?? before
                return .init(skill: skill, totalXPBefore: Double(LevelCurve.xp(forLevel: before)),
                             totalXPAfter: Double(LevelCurve.xp(forLevel: after)), levelBefore: before, levelAfter: after)
            })
            return try WorkoutOutcomePresenter.make(
                facts: .init(workoutTitle: "Workout", totalXP: 600, skillAwards: [], reward: reward, progression: progression),
                preferences: quiet, content: EnglishWorkoutOutcomeContentV3()).presentation
        }
        let earned = "600 XP earned from Workout.", updated = earned + " Current stats updated.", fell = " Chest fell from level 3 to 2."
        #expect(try shown(back: 2).title == "One down, one up")
        #expect(try shown(back: 2).body == updated + fell + " Back rose from level 1 to 2.")
        #expect(try shown(back: 30).title == "Levels down and up")
        #expect(try shown(back: 30).body == updated + fell + " Back rose from level 1 to 30. Power rose from level 1 to 4.")
        #expect(try shown(back: 1).title == "Level lost")
        #expect(try shown(back: 1).body == updated + fell)
        #expect(try shown(back: 2, chest: 3).body == updated, "A gain alone waits for those notices to be on")
        // The box's own sentence still changes once it is open.
        let boxed = try shown(back: 2, reward: .sealed(dropID: "workout"))
        #expect(boxed.body == earned + " A loot box is waiting." + fell + " Back rose from level 1 to 2.")
        #expect(boxed.withRewardOpened.body == earned + " Its loot box is open." + fell + " Back rose from level 1 to 2.")
    }

    @Test("Preference decoding requires exactly the six version-one keys")
    func exactPreferences() throws {
        let valid = #"{"workoutSummaries":true,"levelUps":true,"lootReady":true,"zeroXPDiagnostics":true,"decayWarnings":true,"bonusEvents":true}"#
        let decoded = try JSONDecoder().decode(NotificationPreferenceSet.self, from: Data(valid.utf8))
        #expect(decoded == .defaults)

        let missing = #"{"workoutSummaries":true,"levelUps":true,"lootReady":true,"zeroXPDiagnostics":true,"decayWarnings":true}"#
        let unknown = #"{"workoutSummaries":true,"levelUps":true,"lootReady":true,"zeroXPDiagnostics":true,"decayWarnings":true,"bonusEvents":true,"surprise":true}"#
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(NotificationPreferenceSet.self, from: Data(missing.utf8))
        }
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(NotificationPreferenceSet.self, from: Data(unknown.utf8))
        }
    }
}
