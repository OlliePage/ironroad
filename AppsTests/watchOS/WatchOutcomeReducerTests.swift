import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@Suite("Watch outcome reducer")
struct WatchOutcomeReducerTests {
    @Test("Each action advances exactly one compact reveal beat")
    func oneScreenPerBeat() throws {
        var reducer = WatchOutcomeReducer(outcome: try watchOrdinaryOutcome())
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
        let outcome = try watchOrdinaryOutcome()
        var reducer = WatchOutcomeReducer(outcome: outcome)
        reducer.skip()
        #expect(reducer.beat == .finalSummary)

        let reduced = WatchOutcomeReducer(outcome: outcome, reduceMotion: true)
        #expect(reduced.beat == .finalSummary)
        #expect(reduced.outcome.presentation == outcome.presentation)
    }

    @Test("A raised skill gets one static page before complete receipt facts")
    func onePagePerActualRaisedSkill() throws {
        var multi = WatchOutcomeReducer(outcome: try watchLevelOutcome())
        #expect(multi.beat == .levelTransitions)
        multi.advance()
        #expect(multi.beat == .levelTransitions)
        multi.advance()
        #expect(multi.beat == .finalSummary)

        // A schema-two collateral increase is the only actual level gain in
        // this source. Its raw workout award has no corresponding increase.
        var single = WatchOutcomeReducer(outcome: try watchCurrentStatsOutcome())
        #expect(single.beat == .levelTransitions)
        single.advance()
        #expect(single.beat == .finalSummary)
    }

    @Test("Reduce Motion keeps the static congratulations and Skip opens all facts")
    func staticLevelUpsUnderReduceMotion() throws {
        var reducer = WatchOutcomeReducer(outcome: try watchLevelOutcome(), reduceMotion: true)
        #expect(reducer.beat == .levelTransitions)
        reducer.skip()
        #expect(reducer.beat == .finalSummary)
        reducer.advance()
        #expect(reducer.beat == .finalSummary)
    }

    @Test("Haptics distinguish zero XP, an ordinary result, and a level transition")
    func hapticSelection() throws {
        #expect(WatchOutcomeReducer.haptic(for: try watchZeroOutcome()) == .none)
        #expect(WatchOutcomeReducer.haptic(for: try watchOrdinaryOutcome()) == .success)
        #expect(WatchOutcomeReducer.haptic(for: try watchLevelOutcome()) == .levelUp)
    }

    @Test("Schema two level-up haptic includes an actual collateral skill increase")
    func collateralLevelHaptic() throws {
        let outcome = try watchCurrentStatsOutcome()
        #expect(outcome.skillAwards.allSatisfy { $0.levelAfter == $0.levelBefore })
        #expect(outcome.progression?.levelIncreases.map(\.skill) == [.endurance])
        #expect(WatchOutcomeReducer.haptic(for: outcome) == .levelUp)
    }

    @Test("Raw workout XP is separate from signed and collateral current Stats")
    func rawAwardAndCurrentStatsRemainSeparate() throws {
        let outcome = try watchCurrentStatsOutcome()
        let facts = WatchProgressionFacts(item: .outcome(outcome))
        #expect(facts.workoutXP == 250)
        #expect(outcome.skillAwards.map(\.xpAwarded) == [250])
        #expect(facts.stats.map(\.skill) == [.chest, .endurance, .prayer])
        #expect(facts.stats.map(\.xpChange) == [5, 100, -100])
        #expect(facts.stats.map(\.levelChange) == [0, 1, -1])
        #expect(facts.snapshotAt == outcome.finalizedAt)
        #expect(facts.revealsWorkout)
    }

    @Test("Decreases never trigger a level-up haptic even with a positive raw award")
    func decreasingStatsAreNotALevelUp() throws {
        let outcome = try watchCurrentStatsOutcome(collateralIncrease: false)
        #expect(outcome.totalLevelAfter < outcome.totalLevelBefore)
        #expect(WatchOutcomeReducer.haptic(for: outcome) == .success)
    }

    @Test("Corrections have immediate neutral facts and no workout XP or celebration")
    func correctionFactsAreNeutral() throws {
        let correction = try watchCorrection()
        let item = ProgressionInboxItem.correction(correction)
        let facts = WatchProgressionFacts(item: item)
        #expect(!facts.revealsWorkout)
        #expect(facts.workoutXP == nil)
        #expect(facts.stats.map(\.levelChange) == [-1, 1])
        #expect(facts.stats.map(\.xpChange) == [-100, 100])
        #expect(WatchOutcomeReducer.haptic(for: item) == .none)
        #expect(item.presentation == correction.presentation)
    }

    @Test("Native Watch Stats components render visible pixels for visual inspection")
    @MainActor
    func renderCurrentStatsAndCorrectionLayouts() throws {
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .denied), application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(), installation: NotificationInstallation(
                platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test"
        )
        let samples: [(String, ProgressionInboxItem)] = [
            ("watch-current-stats.png", .outcome(try watchCurrentStatsOutcome())),
            ("watch-correction.png", .correction(try watchCorrection()))
        ]
        for (name, item) in samples {
            let screen = WatchWorkoutOutcomeScreen(
                presentation: .canonical(.init(item: item, generation: 0, id: UUID())),
                coordinator: coordinator, onAction: { _ in }
            )
            // ImageRenderer does not draw Watch ScrollView backing views.
            // Export the actual shared Stats component and reject blank images.
            let content = screen.currentStats(WatchProgressionFacts(item: item))
            .environment(\.colorScheme, .dark)
            .frame(width: 198, height: 242)
            .background(IronroadStyle.background)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 396 && image.height == 484)
            let data = try #require(image.dataProvider?.data)
            let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
            let colours = Set(stride(from: 0, to: bytes.count - 3, by: 4).map { bytes[$0..<($0 + 4)] })
            #expect(colours.count > 20)
            let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let output = directory.appendingPathComponent(name)
            let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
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
        seenAt: seenAt,
        progression: outcome.progression
    )
}

func watchCurrentStatsOutcome(
    id: String = watchEventID(20),
    collateralIncrease: Bool = true
) throws -> WorkoutOutcomePayload {
    let rows = Skill.allCases.map { skill in
        let before: Double = skill == .chest ? 40 : (skill == .prayer ? 100 : 0)
        let after: Double = skill == .chest ? 45
            : (skill == .endurance && collateralIncrease ? 100 : 0)
        return WorkoutOutcomeSkillProgression(
            skill: skill, totalXPBefore: before, totalXPAfter: after,
            levelBefore: LevelCurve.level(forXP: Int(before)),
            levelAfter: LevelCurve.level(forXP: Int(after))
        )
    }
    let chest = rows[0]
    return try WorkoutOutcomePayload(
        schemaVersion: 2, id: id, source: .hevy,
        sourceWorkoutID: "old-bench", workoutID: "old-bench",
        workoutTitle: "Historical Bench", occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(status: .neutralUnavailable, tier: nil,
                        multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 250, totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore },
        totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter },
        skillAwards: [.init(skill: .chest, xpAwarded: 250,
                            totalXPBefore: chest.totalXPBefore, totalXPAfter: chest.totalXPAfter,
                            levelBefore: chest.levelBefore, levelAfter: chest.levelAfter)],
        reward: nil,
        presentation: .init(contentVersion: 2, category: .workoutSummary,
                            categoryIdentifier: .workoutSummary, title: "Workout scored",
                            body: "250 workout XP recorded.", iconToken: .adventureLog,
                            actionIdentifier: .viewWorkout, actionTitle: "View workout",
                            route: .workoutOutcome),
        seenAt: nil, progression: .init(asOf: Date(timeIntervalSince1970: 109), skills: rows)
    ).validated()
}

func watchCorrection(id: String = watchEventID(30)) throws -> CorrectionOutcomePayload {
    let rows: [WorkoutOutcomeSkillProgression] = [
        .init(skill: .chest, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1),
        .init(skill: .endurance, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2)
    ]
    return try CorrectionOutcomePayload(
        id: id, cause: .weighIn, sourceWorkoutID: nil,
        occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 109),
        skills: rows, presentation: CorrectionContentV1.make(cause: .weighIn, skills: rows), seenAt: nil
    ).validated()
}
