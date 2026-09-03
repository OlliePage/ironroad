import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Watch outcome reducer")
struct WatchOutcomeReducerTests {
    @Test("Each action advances exactly one compact reveal beat")
    func oneScreenPerBeat() throws {
        var reducer = WatchOutcomeReducer(outcome: try watchLevelOutcome())
        #expect(reducer.beat == .workoutXP)
        reducer.advance()
        #expect(reducer.beat == .skillSplit)
        reducer.advance()
        #expect(reducer.beat == .levelTransitions)
        reducer.advance()
        #expect(reducer.beat == .finalSummary)
        reducer.advance()
        #expect(reducer.beat == .finalSummary)
    }

    @Test("Skip and Reduce Motion expose the final factual state immediately")
    func skipAndReduceMotion() throws {
        let outcome = try watchLevelOutcome()
        var reducer = WatchOutcomeReducer(outcome: outcome)
        reducer.skip()
        #expect(reducer.beat == .finalSummary)

        let reduced = WatchOutcomeReducer(outcome: outcome, reduceMotion: true)
        #expect(reduced.beat == .finalSummary)
        #expect(reduced.outcome.presentation == outcome.presentation)
    }

    @Test("Haptics distinguish zero XP, an ordinary result, and a level transition")
    func hapticSelection() throws {
        #expect(WatchOutcomeReducer.haptic(for: try watchZeroOutcome()) == .none)
        #expect(WatchOutcomeReducer.haptic(for: try watchOrdinaryOutcome()) == .success)
        #expect(WatchOutcomeReducer.haptic(for: try watchLevelOutcome()) == .levelUp)
    }

    @Test("Arbitrary valid stored presentation copy passes through unchanged")
    func frozenCopyPassesThrough() throws {
        let presentation = WorkoutOutcomePresentationPayload(
            contentVersion: 91,
            category: .levelUp,
            categoryIdentifier: .levelUp,
            title: "Server words ✦ exactly",
            body: "A peculiar but valid frozen sentence; 1 → 4.",
            iconToken: .skill(.chest),
            actionIdentifier: .viewLevels,
            actionTitle: "Stored action copy",
            route: .workoutOutcome
        )
        let outcome = try watchLevelOutcome(presentation: presentation)
        let reducer = WatchOutcomeReducer(outcome: outcome)
        #expect(reducer.outcome.presentation == presentation)
        #expect(reducer.outcome.presentation.title == "Server words ✦ exactly")
        #expect(reducer.outcome.presentation.actionTitle == "Stored action copy")
    }
}

func watchEventID(_ index: Int) -> String {
    "evt_" + String(format: "%032llx", Int64(index))
}

func watchLevelOutcome(
    id: String = watchEventID(1),
    presentation: WorkoutOutcomePresentationPayload = .init(
        contentVersion: 1,
        category: .levelUp,
        categoryIdentifier: .levelUp,
        title: "4 levels gained!",
        body: "Chest 1 → 4 · Triceps 1 → 2 · +497 XP.",
        iconToken: .skill(.chest),
        actionIdentifier: .viewLevels,
        actionTitle: "View levels",
        route: .workoutOutcome
    ),
    seenAt: Date? = nil
) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "bench-1",
        workoutID: "bench-1",
        workoutTitle: "Bench Day",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(
            status: .applied,
            tier: .freshLegs,
            multiplierNumerator: 11,
            multiplierDenominator: 10
        ),
        totalXP: 497.5621736206198,
        totalLevelBefore: 15,
        totalLevelAfter: 19,
        skillAwards: [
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
        reward: nil,
        presentation: presentation,
        seenAt: seenAt
    ).validated()
}

func watchOrdinaryOutcome(id: String = watchEventID(2)) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "ordinary-1",
        workoutID: "ordinary-1",
        workoutTitle: "Ordinary Workout",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(
            status: .neutralUnavailable,
            tier: nil,
            multiplierNumerator: 1,
            multiplierDenominator: 1
        ),
        totalXP: 1,
        totalLevelBefore: 15,
        totalLevelAfter: 15,
        skillAwards: [
            .init(
                skill: .chest,
                xpAwarded: 1,
                totalXPBefore: 0,
                totalXPAfter: 1,
                levelBefore: 1,
                levelAfter: 1
            )
        ],
        reward: nil,
        presentation: .init(
            contentVersion: 1,
            category: .workoutSummary,
            categoryIdentifier: .workoutSummary,
            title: "Workout scored",
            body: "+1 XP from Ordinary Workout.",
            iconToken: .adventureLog,
            actionIdentifier: .viewWorkout,
            actionTitle: "View workout",
            route: .workoutOutcome
        ),
        seenAt: nil
    ).validated()
}

func watchZeroOutcome(id: String = watchEventID(3)) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "zero-1",
        workoutID: "zero-1",
        workoutTitle: "Recovery Session",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(
            status: .neutralUnavailable,
            tier: nil,
            multiplierNumerator: 1,
            multiplierDenominator: 1
        ),
        totalXP: 0,
        totalLevelBefore: 15,
        totalLevelAfter: 15,
        skillAwards: [],
        reward: nil,
        presentation: .init(
            contentVersion: 1,
            category: .workoutSummary,
            categoryIdentifier: .workoutSummary,
            title: "Workout scored",
            body: "No skill XP was awarded from Recovery Session.",
            iconToken: .adventureLog,
            actionIdentifier: .viewWorkout,
            actionTitle: "View workout",
            route: .workoutOutcome
        ),
        seenAt: nil
    ).validated()
}

func watchOutcomeCopy(
    _ outcome: WorkoutOutcomePayload,
    seenAt: Date?
) -> WorkoutOutcomePayload {
    WorkoutOutcomePayload(
        schemaVersion: outcome.schemaVersion,
        id: outcome.id,
        source: outcome.source,
        sourceWorkoutID: outcome.sourceWorkoutID,
        workoutID: outcome.workoutID,
        workoutTitle: outcome.workoutTitle,
        occurredAt: outcome.occurredAt,
        finalizedAt: outcome.finalizedAt,
        energyXP: outcome.energyXP,
        totalXP: outcome.totalXP,
        totalLevelBefore: outcome.totalLevelBefore,
        totalLevelAfter: outcome.totalLevelAfter,
        skillAwards: outcome.skillAwards,
        reward: outcome.reward,
        presentation: outcome.presentation,
        seenAt: seenAt
    )
}
