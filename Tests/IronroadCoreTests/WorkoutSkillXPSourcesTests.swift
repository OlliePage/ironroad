import Foundation
import Testing

@testable import IronroadCore

@Suite("Workout skill XP sources")
struct WorkoutSkillXPSourcesTests {
    private func exercise(_ index: Int, _ title: String, setXP: [[(Skill, Double)]], templateID: String? = nil) -> WorkoutExercisePayload {
        WorkoutExercisePayload(
            index: index, title: title, templateID: templateID,
            sets: setXP.enumerated().map { setIndex, shares in
                WorkoutSetPayload(
                    index: setIndex, type: "normal", weightKilograms: 60, repetitions: 8,
                    distanceMetres: nil, durationSeconds: nil, rpe: nil,
                    attributions: shares.map { .init(skill: $0.0, xp: $0.1) }, isScored: true, message: nil)
            })
    }

    private func receipt(
        _ id: String, title: String = "Rowing", credited: [(Skill, Double)], exerciseIndex: Int?
    ) -> ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: id, activity: .rowing, title: title, method: .performanceDistance,
            explanation: "", evidenceLabel: "Measured", speedFactor: nil,
            credited: credited.map { .init(skill: $0.0, xp: $0.1) }, sources: [], sourcesLine: "",
            revisions: [], question: nil, settled: true, finds: [], hevyExerciseIndex: exerciseIndex)
    }

    /// A detail whose workout split is the sum of its exercises, as the server enforces.
    private func detail(
        exercises: [WorkoutExercisePayload], activities: [ActivityReceiptPayload]? = nil,
        bonus: [WorkoutXPAttributionPayload]? = nil
    ) -> WorkoutDetailPayload {
        var totals: [Skill: Double] = [:]
        for exercise in exercises {
            for attribution in exercise.attributions {
                if let skill = Skill(rawValue: attribution.skill) { totals[skill, default: 0] += attribution.xp }
            }
        }
        let split = Skill.allCases.compactMap { skill in totals[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) } }
        return WorkoutDetailPayload(
            id: "w", title: "Pull day", startedAt: nil, endedAt: Date(timeIntervalSince1970: 0),
            attributions: split, exercises: exercises, detailsAvailable: true, detailMessage: nil,
            activities: activities, bonusAttributions: bonus)
    }

    private func tileFigure(_ detail: WorkoutDetailPayload, _ skill: Skill) -> Double? {
        WorkoutSkillTileFigure.figures(
            attributions: ActivityReceiptMerging.mergedAttributions(detail.attributions, activities: detail.activities),
            bonus: detail.bonusAttributions
        ).first { $0.attribution.skill == skill.rawValue }?.attribution.xp
    }

    private var pullDay: WorkoutDetailPayload {
        detail(exercises: [
            exercise(0, "Bench Press", setXP: [[(.chest, 80), (.triceps, 20)]]),
            exercise(1, "Bent Over Row", setXP: [[(.back, 50)], [(.back, 45), (.biceps, 10)], [(.back, 50)], [(.back, 50)]]),
            exercise(2, "Deadlift", setXP: [[(.back, 90), (.glutes, 40)], [(.back, 100)], [(.back, 100)]], templateID: "dl"),
            exercise(3, "Plank", setXP: [[(.core, 30)]])
        ])
    }

    @Test("Lines list the exercises that earned the skill, largest first, leaving out those with none")
    func orderedAndFiltered() {
        let sources = WorkoutSkillXPSources(detail: pullDay, skill: .back)
        #expect(sources.lines.map(\.title) == ["Deadlift", "Bent Over Row"])
        #expect(sources.lines.map(\.xp) == [290, 195])
        #expect(sources.lines.map(\.kind) == [
            .exercise(index: 2, templateID: "dl", setCount: 3), .exercise(index: 1, templateID: nil, setCount: 4)
        ])
        #expect(sources.contributingExercises == 2)
        #expect(sources.totalExercises == 4)
        #expect(sources.totalXP == 485)
    }

    @Test("A skill nothing in the workout earned has no lines")
    func nothingEarned() {
        let sources = WorkoutSkillXPSources(detail: pullDay, skill: .quads)
        #expect(sources.lines.isEmpty)
        #expect(sources.totalXP == 0)
        #expect(sources.contributingExercises == 0)
    }

    @Test("Equal XP keeps exercise order, exercises before activities before muscle memory")
    func ties() {
        let tied = detail(
            exercises: [
                exercise(0, "A", setXP: [[(.back, 100)]]), exercise(1, "B", setXP: [[(.back, 100)]]),
                exercise(2, "C", setXP: [[(.back, 100)]])
            ],
            activities: [receipt("act-1", title: "Walk", credited: [(.back, 100)], exerciseIndex: nil)],
            bonus: [.init(skill: .back, xp: 100)])
        let sources = WorkoutSkillXPSources(detail: tied, skill: .back)
        #expect(sources.lines.map(\.title) == ["A", "B", "C", "Walk", "Muscle memory"])
    }

    @Test("Muscle memory is its own line, counted once, and the cards add up to the tile")
    func bonusLine() {
        let boosted = detail(
            exercises: pullDay.exercises, bonus: [.init(skill: .back, xp: 60), .init(skill: .chest, xp: 5)])
        let sources = WorkoutSkillXPSources(detail: boosted, skill: .back)
        #expect(sources.lines.map(\.kind).last == .muscleMemory)
        #expect(sources.lines.map(\.xp) == [290, 195, 60])
        #expect(sources.totalXP == tileFigure(boosted, .back))
        #expect(sources.totalXP == 545)
        #expect(sources.contributingExercises == 2)
    }

    @Test("A bonus for a skill the workout shows no tile for is not listed")
    func bonusWithoutTile() {
        let boosted = detail(exercises: pullDay.exercises, bonus: [.init(skill: .quads, xp: 12)])
        let sources = WorkoutSkillXPSources(detail: boosted, skill: .quads)
        #expect(sources.lines.isEmpty)
        #expect(tileFigure(boosted, .quads) == nil)
    }

    @Test("A receipt matched to an exercise is folded into that exercise's line")
    func matchedReceipt() {
        let withRow = detail(
            exercises: pullDay.exercises + [exercise(4, "Rowing", setXP: [[]])],
            activities: [receipt("act-row", credited: [(.back, 40), (.conditioning, 700)], exerciseIndex: 4)])
        let back = WorkoutSkillXPSources(detail: withRow, skill: .back)
        #expect(back.lines.map(\.title) == ["Deadlift", "Bent Over Row", "Rowing"])
        #expect(back.lines.last?.xp == 40)
        #expect(back.totalXP == tileFigure(withRow, .back))
        let conditioning = WorkoutSkillXPSources(detail: withRow, skill: .conditioning)
        #expect(conditioning.lines.map(\.title) == ["Rowing"])
        #expect(conditioning.contributingExercises == 1)
        #expect(conditioning.totalExercises == 5)
        #expect(conditioning.totalXP == tileFigure(withRow, .conditioning))

        // The same exercise with sets that earn the skill, plus a matched receipt: one line, both added.
        let both = detail(
            exercises: [exercise(0, "Row", setXP: [[(.back, 100)]])],
            activities: [receipt("act", credited: [(.back, 25)], exerciseIndex: 0)])
        let line = WorkoutSkillXPSources(detail: both, skill: .back).lines
        #expect(line.count == 1)
        #expect(line[0].xp == 125)
    }

    @Test("An activity with no Hevy exercise is its own line under its own name")
    func unmatchedActivity() {
        let withWalk = detail(
            exercises: pullDay.exercises,
            activities: [receipt("act-walk", title: "Morning walk", credited: [(.back, 20)], exerciseIndex: nil)])
        let sources = WorkoutSkillXPSources(detail: withWalk, skill: .back)
        #expect(sources.lines.map(\.title) == ["Deadlift", "Bent Over Row", "Morning walk"])
        #expect(sources.lines.last?.kind == .activity(id: "act-walk"))
        #expect(sources.totalXP == tileFigure(withWalk, .back))
        #expect(sources.contributingExercises == 2)
    }

    @Test("A receipt pointing at a missing exercise, or a second receipt for one exercise, is listed rather than lost")
    func orphanedReceiptsStayCounted() {
        let odd = detail(
            exercises: [exercise(0, "Row", setXP: [[(.back, 100)]])],
            activities: [
                receipt("first", title: "First", credited: [(.back, 10)], exerciseIndex: 0),
                receipt("second", title: "Second", credited: [(.back, 20)], exerciseIndex: 0),
                receipt("gone", title: "Gone", credited: [(.back, 5)], exerciseIndex: 9)
            ])
        let sources = WorkoutSkillXPSources(detail: odd, skill: .back)
        #expect(sources.totalXP == tileFigure(odd, .back))
        #expect(sources.totalXP == 135)
        // The exercise card is what its own page shows: its sets plus the receipt the page picks.
        let page = ActivityReceiptMerging.byExerciseIndex(in: odd)[0]
        #expect(page?.activityID == "second")
        #expect(sources.lines.first { $0.kind == .exercise(index: 0, templateID: nil, setCount: 1) }?.xp == 120)
    }

    @Test("Shares are whole percentages that always sum to 100")
    func sharesSumTo100() {
        let thirds = detail(exercises: [
            exercise(0, "A", setXP: [[(.back, 100)]]), exercise(1, "B", setXP: [[(.back, 100)]]),
            exercise(2, "C", setXP: [[(.back, 100)]])
        ])
        let sources = WorkoutSkillXPSources(detail: thirds, skill: .back)
        #expect(sources.lines.map(\.sharePercent).reduce(0, +) == 100)
        #expect(sources.lines.map(\.sharePercent) == [34, 33, 33])

        let two = WorkoutSkillXPSources(detail: pullDay, skill: .back)
        #expect(two.lines.map(\.sharePercent) == [60, 40])

        let single = WorkoutSkillXPSources(detail: pullDay, skill: .core)
        #expect(single.lines.map(\.sharePercent) == [100])

        for skill in Skill.allCases {
            let shares = WorkoutSkillXPSources(detail: pullDay, skill: skill).lines.map(\.sharePercent)
            #expect(shares.isEmpty || shares.reduce(0, +) == 100)
        }
    }

    @Test("Every skill's cards add up to its tile, so a dropped or doubled source fails here")
    func totalsMatchTilesForEverySkill() {
        let full = detail(
            exercises: pullDay.exercises + [exercise(4, "Rowing", setXP: [[]])],
            activities: [
                receipt("row", credited: [(.conditioning, 700), (.back, 30)], exerciseIndex: 4),
                receipt("walk", title: "Walk", credited: [(.endurance, 62), (.back, 8)], exerciseIndex: nil)
            ],
            bonus: [.init(skill: .back, xp: 60), .init(skill: .chest, xp: 11)])
        for skill in Skill.allCases {
            let sources = WorkoutSkillXPSources(detail: full, skill: skill)
            if let tile = tileFigure(full, skill) {
                #expect(sources.totalXP == tile, "\(skill)")
                #expect(sources.lines.reduce(0) { $0 + $1.xp } == tile, "\(skill)")
            } else {
                #expect(sources.lines.isEmpty, "\(skill)")
            }
        }
    }

    @Test("At Energy x0.8 one exercise's card is the figure its own page shows, and its sets add up to it")
    func cardMatchesExercisePageAfterEnergy() {
        // Server figures are already after Energy: a Deadlift of 15,232 before is 12,186 after (x0.8).
        let sets: [[(Skill, Double)]] = [
            [(.back, (4_000 * 0.8).rounded()), (.glutes, (1_000 * 0.8).rounded())],
            [(.back, (5_532 * 0.8).rounded()), (.glutes, (700 * 0.8).rounded())],
            [(.back, (5_700 * 0.8).rounded()), (.hamstrings, (600 * 0.8).rounded())]
        ]
        let energy = detail(
            exercises: [exercise(0, "Deadlift", setXP: sets), exercise(1, "Row", setXP: [[(.back, 3_000), (.biceps, 400)]])],
            activities: [receipt("a", credited: [(.back, 15)], exerciseIndex: 0)])
        let deadlift = energy.exercises[0]
        let page = ActivityReceiptMerging.mergedAttributions(
            deadlift.attributions, activities: ActivityReceiptMerging.byExerciseIndex(in: energy)[0].map { [$0] })
        for skill in Skill.allCases {
            let card = WorkoutSkillXPSources(detail: energy, skill: skill).lines
                .first { if case .exercise(0, _, _) = $0.kind { true } else { false } }
            let figure = page.first { $0.skill == skill.rawValue }?.xp
            #expect(card?.xp == figure, "\(skill)")
            if let card {
                let setSum: Double = deadlift.sets.flatMap(\.attributions).filter { $0.skill == skill.rawValue }.map(\.xp).reduce(0, +)
                let credited: [WorkoutXPAttributionPayload] = ActivityReceiptMerging.byExerciseIndex(in: energy)[0]?.credited ?? []
                let receiptXP: Double = credited.filter { $0.skill == skill.rawValue }.map(\.xp).reduce(0, +)
                let drift: Double = abs(card.xp - receiptXP - setSum)
                #expect(drift <= Double(deadlift.sets.count), "\(skill)")
            }
        }
        #expect(WorkoutSkillXPSources(detail: energy, skill: .back).lines.first?.xp == Double(12_186 + 15))
    }

    @Test("The whole numbers on the cards add up to exactly the whole number on the tile")
    func wholeCardsAddUpToTheWholeTile() {
        // Three sources of 10.4 XP: each alone rounds to 10 (30), the tile to 31.
        let thirds = detail(exercises: [
            exercise(0, "Row", setXP: [[(.back, 10.4)]]),
            exercise(1, "Pull-up", setXP: [[(.back, 10.4)]]),
            exercise(2, "Shrug", setXP: [[(.back, 10.4)]])
        ])
        let sources = WorkoutSkillXPSources(detail: thirds, skill: .back)
        #expect(sources.displayTotalXP == 31)
        #expect(sources.lines.map(\.displayXP).reduce(0, +) == 31)
        #expect(sources.lines.map(\.displayXP) == [11, 10, 10])
        // Two halves: each alone rounds up (2), the tile 1.0 to 1.
        let halves = detail(exercises: [
            exercise(0, "Row", setXP: [[(.back, 0.5)]]),
            exercise(1, "Pull-up", setXP: [[(.back, 0.5)]])
        ])
        let half = WorkoutSkillXPSources(detail: halves, skill: .back)
        #expect(half.displayTotalXP == 1)
        #expect(half.lines.map(\.displayXP).reduce(0, +) == 1)
        // Every skill of a busy workout, bonus and activities included.
        let full = detail(
            exercises: pullDay.exercises + [exercise(4, "Rowing", setXP: [[(.back, 0.37)]])],
            activities: [receipt("walk", title: "Walk", credited: [(.back, 8.6)], exerciseIndex: nil)],
            bonus: [.init(skill: .back, xp: 60.45)])
        for skill in Skill.allCases {
            let page = WorkoutSkillXPSources(detail: full, skill: skill)
            guard let tile = tileFigure(full, skill) else { continue }
            #expect(page.displayTotalXP == Int(tile.rounded(.toNearestOrEven)), "\(skill)")
            #expect(page.lines.map(\.displayXP).reduce(0, +) == page.displayTotalXP, "\(skill)")
        }
    }

    @Test("A tile far from its exercises' sum (an unreconciled frozen workout) leaves the cards at their own figures")
    func unreconciledGapIsNotSpreadAcrossCards() {
        let rows = [
            exercise(0, "Row", setXP: [[(.back, 300)]]),
            exercise(1, "Pull-up", setXP: [[(.back, 200)]])
        ]
        let frozen = WorkoutDetailPayload(
            id: "f", title: "Frozen", startedAt: nil, endedAt: Date(timeIntervalSince1970: 0),
            attributions: [.init(skill: .back, xp: 1_000)], exercises: rows, detailsAvailable: true, detailMessage: nil)
        let page = WorkoutSkillXPSources(detail: frozen, skill: .back)
        #expect(page.lines.map(\.displayXP) == [300, 200])
        #expect(page.displayTotalXP == 500)
    }

    @Test("hasSources agrees with whether the page would list anything, for every skill")
    func hasSourcesMatchesLines() {
        let full = detail(
            exercises: pullDay.exercises,
            activities: [receipt("walk", title: "Walk", credited: [(.endurance, 62)], exerciseIndex: nil)],
            bonus: [.init(skill: .chest, xp: 11)])
        for skill in Skill.allCases {
            #expect(WorkoutSkillXPSources.hasSources(detail: full, skill: skill)
                == !WorkoutSkillXPSources(detail: full, skill: skill).lines.isEmpty, "\(skill)")
        }
    }

    /// An Apple Health recording with no Hevy workout: its receipt arrives as
    /// `activity`, not in `activities`, and there are no exercises.
    private var ownEntry: WorkoutDetailPayload {
        let ride = receipt(
            "activity-health-a", title: "Cycling",
            credited: [(.quads, 10_010.02), (.glutes, 11_904.67), (.endurance, 16_267.13)], exerciseIndex: nil)
        return WorkoutDetailPayload(
            id: ride.activityID, title: ride.title, startedAt: nil, endedAt: Date(timeIntervalSince1970: 0),
            attributions: ride.credited, exercises: [], detailsAvailable: true, detailMessage: nil,
            activity: ride, bonusAttributions: [.init(skill: .endurance, xp: 277)])
    }

    @Test("An activity with its own entry is listed on its skill pages, with its muscle memory")
    func activityWithItsOwnEntry() {
        let endurance = WorkoutSkillXPSources(detail: ownEntry, skill: .endurance)
        #expect(endurance.lines.map(\.title) == ["Cycling", "Muscle memory"])
        #expect(endurance.lines.map(\.kind) == [.activity(id: "activity-health-a"), .muscleMemory])
        #expect(endurance.lines.map(\.displayXP) == [16_267, 277])
        #expect(endurance.displayTotalXP == 16_544)
        #expect(endurance.totalXP == tileFigure(ownEntry, .endurance))
        #expect(endurance.totalExercises == 0)
        let quads = WorkoutSkillXPSources(detail: ownEntry, skill: .quads)
        #expect(quads.lines.map(\.title) == ["Cycling"])
        #expect(quads.displayTotalXP == 10_010)
    }

    @Test("Every tile of an activity with its own entry opens its skill page")
    func activityWithItsOwnEntryHasSources() {
        for skill in Skill.allCases {
            #expect(WorkoutSkillXPSources.hasSources(detail: ownEntry, skill: skill)
                == (tileFigure(ownEntry, skill) != nil), "\(skill)")
        }
    }

    /// An Apple Health award from before activities were scored: no exercises
    /// and no receipt, only what it paid.
    private func olderHealthAward(bonus: [WorkoutXPAttributionPayload]? = nil) -> WorkoutDetailPayload {
        WorkoutDetailPayload(
            id: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", title: "Mindful minutes", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 0), attributions: [.init(skill: .prayer, xp: 1_860)],
            exercises: [], detailsAvailable: false, detailMessage: nil, bonusAttributions: bonus)
    }

    @Test("An older Apple Health award is a line of its own, and its page adds up to its tile")
    func olderHealthAwardIsALineOfItsOwn() {
        let alone = WorkoutSkillXPSources(detail: olderHealthAward(), skill: .prayer)
        #expect(alone.lines.map(\.title) == ["Mindful minutes"])
        #expect(alone.lines.map(\.displayXP) == [1_860])
        #expect(alone.lines.map(\.sharePercent) == [100])
        #expect(alone.totalXP == tileFigure(olderHealthAward(), .prayer))

        let remembered = olderHealthAward(bonus: [.init(skill: .prayer, xp: 1_360)])
        let page = WorkoutSkillXPSources(detail: remembered, skill: .prayer)
        #expect(page.lines.map(\.title) == ["Mindful minutes", "Muscle memory"])
        #expect(page.lines.map(\.displayXP) == [1_860, 1_360])
        #expect(page.displayTotalXP == 3_220)
        #expect(page.totalXP == tileFigure(remembered, .prayer))
    }

    @Test("Every tile of an older Apple Health award opens its skill page")
    func everyTileOfAnOlderHealthAwardOpens() {
        for award in [olderHealthAward(), olderHealthAward(bonus: [.init(skill: .prayer, xp: 1_360)])] {
            for skill in Skill.allCases {
                #expect(WorkoutSkillXPSources.hasSources(detail: award, skill: skill)
                    == (tileFigure(award, skill) != nil), "\(skill)")
            }
        }
    }

    @Test("An exercise's own page figures are the whole numbers its cards show")
    func exerciseFiguresMatchCards() {
        let thirds = detail(exercises: [
            exercise(0, "Row", setXP: [[(.back, 10.4), (.biceps, 3.6)]]),
            exercise(1, "Pull-up", setXP: [[(.back, 10.4)]]),
            exercise(2, "Shrug", setXP: [[(.back, 10.4)]])
        ])
        let figures = WorkoutSkillXPSources.exerciseFigures(detail: thirds, exerciseIndex: 0)
        let card = WorkoutSkillXPSources(detail: thirds, skill: .back).lines.first { $0.id == "exercise-0" }
        #expect(figures.first { $0.skill == Skill.back.rawValue }?.xp == Double(card?.displayXP ?? -1))
        #expect(figures.first { $0.skill == Skill.biceps.rawValue }?.xp == 4)
        #expect(figures.count == 2)
    }
}
