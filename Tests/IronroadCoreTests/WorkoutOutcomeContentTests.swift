import Foundation
import Testing

@testable import IronroadCore

@Suite("Workout outcome content")
struct WorkoutOutcomeContentTests {
    @Test("Version two celebrates actual collateral rises and never a falling awarded skill")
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
            if collateralRise {
                #expect(result.presentation.category == .levelUp)
                #expect(result.presentation.body == "Back is now level 2. 600 XP earned from Workout.")
                #expect(result.presentation.actionIdentifier == .viewLevels)
            } else {
                #expect(result.presentation.category == .workoutSummary)
                #expect(result.presentation.body == "600 XP earned from Workout. Current stats updated.")
            }
        }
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
