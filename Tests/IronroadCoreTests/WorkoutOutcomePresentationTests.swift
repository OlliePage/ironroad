import Foundation
import Testing

@testable import IronroadCore

@Suite("Workout outcome presentation")
struct WorkoutOutcomePresentationTests {
    @Test("The fresh bench fixture uses one frozen multi-level presentation")
    func benchFixture() throws {
        let result = try WorkoutOutcomePresenter.make(
            facts: .init(
                workoutTitle: "Workout",
                totalXP: 497.5621736206198,
                skillAwards: [
                    .init(skill: .chest, xpAwarded: 374.10689745911264, totalXPBefore: 0, totalXPAfter: 374.10689745911264, levelBefore: 1, levelAfter: 4),
                    .init(skill: .triceps, xpAwarded: 123.45527616150717, totalXPBefore: 0, totalXPAfter: 123.45527616150717, levelBefore: 1, levelAfter: 2)
                ],
                reward: nil
            ),
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        )

        #expect(result.isPushEligible)
        #expect(result.presentation.title == "4 levels gained!")
        #expect(result.presentation.body == "Chest 1 → 4 · Triceps 1 → 2 · +497 XP.")
        #expect(result.presentation.categoryIdentifier == .levelUp)
        #expect(result.presentation.contentVersion == 1)
    }

    @Test("Summary and zero XP copy are selected deterministically")
    func summaries() throws {
        let summary = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Morning Run", totalXP: 1_234.9, skillAwards: [], reward: nil),
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        )
        #expect(summary.presentation.title == "Workout scored")
        #expect(summary.presentation.body == "+1,234 XP from Morning Run.")

        let zero = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Mystery session", totalXP: 0, skillAwards: [], reward: nil),
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        )
        #expect(zero.presentation.title == "Workout checked")
        #expect(zero.presentation.body == "No XP was awarded for Mystery session. Open the log to see why.")
    }

    @Test("Preferences control interruption without removing stored presentation")
    func preferences() throws {
        let disabled = NotificationPreferenceSet(
            workoutSummaries: false,
            levelUps: false,
            lootReady: false,
            zeroXPDiagnostics: false,
            decayWarnings: false,
            bonusEvents: false
        )
        let result = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Workout", totalXP: 12, skillAwards: [], reward: nil),
            preferences: disabled,
            content: EnglishWorkoutOutcomeContentV1()
        )
        #expect(!result.isPushEligible)
        #expect(result.presentation.title == "Workout scored")
    }

    @Test("Deep links accept only the canonical event grammar")
    func routeParsing() {
        #expect(
            WorkoutOutcomeRoute.parse(URL(string: "ironroad://outcomes/evt_0123456789abcdef0123456789abcdef")!)
                == .workoutOutcome(eventID: "evt_0123456789abcdef0123456789abcdef")
        )
        #expect(WorkoutOutcomeRoute.parse(URL(string: "https://evil.invalid/outcomes/evt_0123456789abcdef0123456789abcdef")!) == .inbox)
        #expect(WorkoutOutcomeRoute.parse(URL(string: "ironroad://skills/chest")!) == .inbox)
    }

    @Test("A replacement catalogue affects only newly presented outcomes")
    func injectedProvider() throws {
        let facts = WorkoutOutcomePresentationFacts(
            workoutTitle: "Workout",
            totalXP: 12,
            skillAwards: [],
            reward: nil
        )
        let old = try WorkoutOutcomePresenter.make(
            facts: facts,
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        ).presentation
        let new = try WorkoutOutcomePresenter.make(
            facts: facts,
            preferences: .defaults,
            content: FixtureContentProvider()
        ).presentation

        #expect(old.contentVersion == 1)
        #expect(new.contentVersion == 2)
        #expect(old.title == "Workout scored")
        #expect(new.title == "Future wording")
        #expect(try APIJSONCoding.encode(old) == APIJSONCoding.encode(old))
    }
}

private struct FixtureContentProvider: WorkoutOutcomeContentProviding {
    let contentVersion = 2

    func content(
        for key: WorkoutOutcomeContentKey,
        arguments: WorkoutOutcomeContentArguments
    ) throws -> WorkoutOutcomeContent {
        WorkoutOutcomeContent(
            title: "Future wording",
            body: "Stored for this outcome only.",
            iconToken: .adventureLog,
            actionIdentifier: .viewWorkout,
            actionTitle: "View workout"
        )
    }
}
