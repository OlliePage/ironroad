import Foundation
import Testing
@testable import IronroadCore

@Suite struct PersonalBestTests {
    let templates = [LiftTemplate(id: "BB", title: "Bench Press (Barbell)", type: "weight_reps", skill: .chest),
        LiftTemplate(id: "BW", title: "Push Up", type: "bodyweight_reps", skill: .chest),
        LiftTemplate(id: "AS", title: "Chest Dip (Assisted)", type: "bodyweight_assisted_reps", skill: .chest),
        LiftTemplate(id: "TM", title: "Plank", type: "duration", skill: .core)]
    let complete = LiftHistoryStatusPayload(state: .complete, workoutsCounted: 10, countedFrom: nil)
    func set(_ id: String, day: Double, kg: Double, reps: Double = 1, type: String = "normal", template: String = "BB", index: Int = 0) -> LiftObservation {
        .init(workoutID: id, endedAt: Date(timeIntervalSince1970: day * 86400), exerciseIndex: 0, setIndex: index,
            templateID: template, exerciseTitle: "Lift", setType: type, weightKilograms: kg, repetitions: reps)
    }
    @Test func baselineTiesLongRestAndWorkingSetMaximum() throws {
        let observations = [set("baseline", day: 1, kg: 80), set("new", day: 2, kg: 82.5, index: 1),
            set("new", day: 2, kg: 200, type: "warmup"), set("new", day: 2, kg: 81, index: 2),
            set("tie", day: 3, kg: 82.5), set("rest-repeat", day: 500, kg: 80)]
        let result = LiftRecords.newBests(templates: templates, observations: observations, history: complete)
        #expect(Set(result.keys) == ["new"])
        let best = try #require(result["new"]?.first)
        #expect(best.previousEstimatedOneRepMaxKilograms == 80)
        #expect(best.estimatedOneRepMaxKilograms == 82.5)
        #expect(best.setIndex == 1)
        #expect(best.weightKilograms == 82.5 && best.repetitions == 1)
        #expect(best.provenance == "computedFromCompleteHistory")
        #expect(result == LiftRecords.newBests(templates: templates, observations: observations.reversed(), history: complete))
        #expect(result == LiftRecords.newBests(templates: templates, observations: observations + observations, history: complete))
    }
    @Test func incompleteHistoryAndUnsupportedMetricsNeverClaimABest() {
        let observations = [set("old", day: 1, kg: 80), set("new", day: 2, kg: 90),
            set("bw-old", day: 1, kg: 0, reps: 5, template: "BW"), set("bw-new", day: 2, kg: 10, reps: 20, template: "BW"),
            set("as-old", day: 1, kg: 20, reps: 5, template: "AS"), set("as-new", day: 2, kg: 40, reps: 20, template: "AS"),
            set("tm-old", day: 1, kg: 10, reps: 5, template: "TM"), set("tm-new", day: 2, kg: 20, reps: 20, template: "TM")]
        for state in [LiftHistoryState.waiting, .counting, .failed, .disabled] {
            #expect(LiftRecords.newBests(templates: templates, observations: observations,
                history: .init(state: state, workoutsCounted: 10, countedFrom: nil)).isEmpty)
        }
        #expect(Set(LiftRecords.newBests(templates: templates, observations: observations, history: complete).keys) == ["new"])
    }
    @Test func sameTimestampIsNotEarlierAndSubDisplayPrecisionIsATie() {
        let observations = [set("a", day: 1, kg: 80), set("b", day: 1, kg: 90),
            set("tiny", day: 2, kg: 90.01), set("higher", day: 3, kg: 90.1)]
        #expect(Set(LiftRecords.newBests(templates: templates, observations: observations, history: complete).keys) == ["higher"])
    }
    @Test func editingDeletingAndLateBaselineRebuildTheEvidence() {
        let original = [set("a", day: 1, kg: 80), set("b", day: 2, kg: 90), set("c", day: 3, kg: 85)]
        #expect(Set(LiftRecords.newBests(templates: templates, observations: original, history: complete).keys) == ["b"])
        let edited = [original[0], set("b", day: 2, kg: 82), original[2]]
        #expect(Set(LiftRecords.newBests(templates: templates, observations: edited, history: complete).keys) == ["b", "c"])
        #expect(Set(LiftRecords.newBests(templates: templates, observations: [original[0], original[2]], history: complete).keys) == ["c"])
        #expect(LiftRecords.newBests(templates: templates, observations: original + [set("late", day: 0, kg: 100)], history: complete).isEmpty)
    }
    @Test func epleyUsesWorkingRepetitionsAndLegacyPayloadsStayNeutral() throws {
        let observations = [set("old", day: 1, kg: 100), set("new", day: 2, kg: 90, reps: 5),
            set("invalid", day: 3, kg: .infinity), set("negative", day: 4, kg: -1)]
        let evidence = LiftRecords.newBests(templates: templates, observations: observations, history: complete)
        #expect(evidence["new"]?.first?.estimatedOneRepMaxKilograms == 105)
        #expect(Set(evidence.keys) == ["new"])
        let summary = WorkoutSummaryPayload(id: "w", title: "Workout", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 0), exerciseCount: 0, attributions: [], detailsAvailable: false)
        let data = try JSONEncoder().encode(summary)
        #expect(try JSONDecoder().decode(WorkoutSummaryPayload.self, from: data).hasNewBest == false)
        let counts = WorkoutLiftCountLinePayload(key: "bench", name: "Bench", sessions: 1, repetitions: 5, milestones: [])
        #expect(try JSONDecoder().decode(WorkoutLiftCountLinePayload.self, from: JSONEncoder().encode(counts)).newBest == nil)
        var state = PersonalBestSheenHistory(maximumAccounts: 2, maximumWorkoutsPerAccount: 2)
        _ = state.claim(workoutID: "w", hasNewBest: true, accountScope: "A")
        var restored = try JSONDecoder().decode(PersonalBestSheenHistory.self, from: JSONEncoder().encode(state))
        let repeated = restored.claim(workoutID: "w", hasNewBest: true, accountScope: "A")
        #expect(!repeated)
    }
    @Test func summaryRoundTripRetainsWeekendAndPersonalBestTogether() throws {
        let weekend = BonusWeekend(startsAt: Date(timeIntervalSince1970: 100))
        var summary = WorkoutSummaryPayload(id: "both", title: "Workout", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 150), exerciseCount: 1,
            attributions: [.init(skill: .chest, xp: 10)], detailsAvailable: true, bonusWeekend: weekend)
        summary.hasNewBest = true
        let data = try JSONEncoder().encode(summary)
        let decoded = try JSONDecoder().decode(WorkoutSummaryPayload.self, from: data)
        #expect(decoded.bonusWeekend == weekend)
        #expect(decoded.hasNewBest)
        #expect(decoded.bestSet == nil, "Earlier summaries only carried the flag")
        let evidence = LiftRecords.newBests(templates: templates, observations: [
            set("old", day: 1, kg: 80), set("both", day: 2, kg: 85, index: 2)
        ], history: complete)
        summary.bestSet = try #require(evidence["both"]?.first)
        let updated = try JSONEncoder().encode(summary)
        #expect(try JSONDecoder().decode(WorkoutSummaryPayload.self, from: updated) == summary)
        struct OlderReader: Decodable { let hasNewBest: Bool }
        #expect(try JSONDecoder().decode(OlderReader.self, from: updated).hasNewBest)
        #expect(decoded.totalXP == 10)
    }
    @Test func sheenIsAccountScopedOnceOnlyAndBounded() {
        var state = PersonalBestSheenHistory(maximumAccounts: 2, maximumWorkoutsPerAccount: 2)
        let claim1 = !state.claim(workoutID: "w", hasNewBest: false, accountScope: "A")
        #expect(claim1)
        let claim2 = state.claim(workoutID: "w", hasNewBest: true, accountScope: "A")
        #expect(claim2)
        let claim3 = !state.claim(workoutID: "w", hasNewBest: true, accountScope: "A")
        #expect(claim3)
        let claim4 = state.claim(workoutID: "w", hasNewBest: true, accountScope: "B")
        #expect(claim4)
        let claim5 = !state.claim(workoutID: "w", hasNewBest: true, accountScope: "A")
        #expect(claim5)
        _ = state.claim(workoutID: "x", hasNewBest: true, accountScope: "A")
        _ = state.claim(workoutID: "y", hasNewBest: true, accountScope: "A")
        let claim6 = state.claim(workoutID: "w", hasNewBest: true, accountScope: "A")
        #expect(claim6)
        _ = state.claim(workoutID: "z", hasNewBest: true, accountScope: "C")
        #expect(state.accountCount == 2 && state.retainedWorkoutCount <= 4)
        let otherAccountEvicted = state.claim(workoutID: "w", hasNewBest: true, accountScope: "B")
        #expect(otherAccountEvicted)
        let emptyScope = state.claim(workoutID: "w", hasNewBest: true, accountScope: "")
        #expect(!emptyScope)
    }
    @Test func presentationAcceptsOnlyKnownFiniteActualImprovements() throws {
        func best(previous: Double = 110, next: Double = 116.7, weight: Double = 100,
                  repetitions: Double = 5, skill: Skill = .chest, index: Int = 0) -> WorkoutNewBestPayload {
            .init(key: "bench", name: "Bench press", skill: skill, templateID: "bench",
                  exerciseIndex: index, setIndex: 0, weightKilograms: weight, repetitions: repetitions,
                  previousEstimatedOneRepMaxKilograms: previous, estimatedOneRepMaxKilograms: next)
        }
        #expect(best().isPresentationEligible)
        for invalid in [best(previous: 0), best(previous: 116.7), best(previous: 116.69),
                        best(next: .infinity), best(weight: .nan), best(weight: 0),
                        best(repetitions: -1), best(skill: .endurance), best(index: -1)] {
            #expect(!invalid.isPresentationEligible)
        }
        let encoded = try JSONEncoder().encode(best())
        var fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        fields["ruleVersion"] = 2
        let future = try JSONDecoder().decode(WorkoutNewBestPayload.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(!future.isPresentationEligible)
        fields["ruleVersion"] = 1
        fields["provenance"] = "futureOrPartialHistory"
        let unproven = try JSONDecoder().decode(WorkoutNewBestPayload.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(!unproven.isPresentationEligible)
        #expect(best().previousEstimatedOneRepMaxKilograms == 110)
    }

    // MARK: - Which lift, which set and by how much

    private func loggedSet(_ index: Int, kg: Double?, reps: Double?, type: String = "normal",
                           isScored: Bool = true, message: String? = nil) -> WorkoutSetPayload {
        .init(index: index, type: type, weightKilograms: kg, repetitions: reps, distanceMetres: nil,
              durationSeconds: nil, rpe: nil, attributions: [], isScored: isScored, message: message)
    }
    private func detail(_ exercises: [WorkoutExercisePayload], bests: [WorkoutNewBestPayload]?,
                        detailsAvailable: Bool = true, frozenOriginal: Bool? = nil,
                        sourceRemoved: Bool? = nil) -> WorkoutDetailPayload {
        var detail = WorkoutDetailPayload(id: "w", title: "Push day", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 0), attributions: [], exercises: exercises,
            detailsAvailable: detailsAvailable, detailMessage: nil,
            frozenOriginal: frozenOriginal, sourceRemoved: sourceRemoved)
        detail.newBests = bests
        return detail
    }

    /// A custom exercise earns no XP, so the server stores its sets as not
    /// scored, but its lift is counted and can set a best. The Log row wore a
    /// rosette for one that no page would explain (TestFlight, October 2026).
    @Test func aBestOnACustomExerciseIsShownThoughItsSetIsNeverScored() throws {
        let custom = LiftTemplate(id: "mine", title: "Garage Press", type: "weight_reps", skill: .chest, isCustom: true)
        let bests = LiftRecords.newBests(templates: [custom], observations: [
            set("old", day: 1, kg: 80, template: "mine"), set("new", day: 2, kg: 90, template: "mine")], history: complete)
        let best = try #require(bests["new"]?.first)
        let exercise = WorkoutExercisePayload(index: 0, title: "Garage Press", templateID: "mine", sets: [
            loggedSet(0, kg: 90, reps: 1, isScored: false, message: IngestCopy.customExerciseNotScored.message)])
        let shown = try #require(detail([exercise], bests: [best]).presentableNewBests.first)
        #expect(shown.best == best)
        #expect(shown.exercise.title == "Garage Press")
        #expect(shown.set.weightKilograms == 90 && !shown.set.isScored)
        #expect(shown.gainKilograms == 10)
    }

    @Test func aPageShowsOnlyRecordsItKnowsWithTheSetThatMadeThem() {
        func record(_ kind: String = "mostReps", set: Int = 1, reps: Double = 9, figure: Double = 9, over previous: Double = 8) -> WorkoutRecordPayload {
            .init(kind: kind, key: "bench-press", name: "Bench Press", skill: .chest, templateID: "BB", exerciseIndex: 0, setIndex: set,
                  weightKilograms: 80, repetitions: reps, figure: figure, previousFigure: previous)
        }
        func shown(_ records: [WorkoutRecordPayload]?, frozenOriginal: Bool? = nil, sourceRemoved: Bool? = nil) -> [WorkoutRecordPayload] {
            var page = detail([.init(index: 0, title: "Bench Press", templateID: "BB", sets: [loggedSet(0, kg: 80, reps: 9, type: "warmup"), loggedSet(1, kg: 80, reps: 9)])],
                              bests: nil, frozenOriginal: frozenOriginal, sourceRemoved: sourceRemoved)
            page.records = records
            return page.presentableRecords
        }
        #expect(shown([record(), record("later"), record(set: 0), record(set: 2), record(reps: 10), record(over: 9), record(over: 0)]) == [record()])
        // Less help than before is below nothing both times.
        let help = WorkoutRecordPayload(kind: "heaviestWeight", key: "dip", name: "Dip", skill: .chest, templateID: "BB", exerciseIndex: 0, setIndex: 1,
                                        weightKilograms: 80, repetitions: 9, figure: -80, previousFigure: -85, load: .assisted)
        #expect(shown([help]) == [help])
        #expect(shown(nil).isEmpty && shown([record()], frozenOriginal: true).isEmpty && shown([record()], sourceRemoved: true).isEmpty)
    }

    @Test func everyBestInAWorkoutNamesItsExerciseItsSetAndTheGainInTheOrderLifted() throws {
        let bench = WorkoutNewBestPayload(key: "bench-press", name: "Bench Press", skill: .chest, templateID: "BB",
            exerciseIndex: 5, setIndex: 1, weightKilograms: 100, repetitions: 5,
            previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)
        let row = WorkoutNewBestPayload(key: "row", name: "Row", skill: .back, templateID: "ROW",
            exerciseIndex: 1, setIndex: 0, weightKilograms: 60, repetitions: 1,
            previousEstimatedOneRepMaxKilograms: 59.9, estimatedOneRepMaxKilograms: 60)
        let exercises = (0..<7).map { index in
            WorkoutExercisePayload(index: index, title: "Exercise \(index)", templateID: [1: "ROW", 5: "BB"][index] ?? "other",
                sets: [loggedSet(0, kg: 60, reps: 1), loggedSet(1, kg: 100, reps: 5)])
        }
        let workout = detail(exercises, bests: [bench, row])
        let shown = workout.presentableNewBests
        #expect(shown.map(\.best) == [row, bench], "in the order the exercises were done")
        #expect(shown.map(\.exercise.index) == [1, 5])
        #expect(shown.map(\.set.index) == [0, 1])
        #expect(shown.map(\.gainKilograms) == [0.1, 6.7], "the difference between the two printed figures")
        #expect(Set(shown.map(\.id)).count == 2)
        #expect(workout.presentableNewBest(forExercise: 5)?.best == bench)
        #expect(workout.presentableNewBest(forExercise: 2) == nil)
        #expect(detail(exercises, bests: nil).presentableNewBests.isEmpty)
    }

    @Test func aBestThatDoesNotMatchThePageItWouldSitOnIsNotShown() throws {
        let best = WorkoutNewBestPayload(key: "bench-press", name: "Bench Press", skill: .chest, templateID: "BB",
            exerciseIndex: 0, setIndex: 1, weightKilograms: 100, repetitions: 5,
            previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)
        func exercise(index: Int = 0, template: String? = "BB", set: WorkoutSetPayload) -> WorkoutExercisePayload {
            .init(index: index, title: "Bench press", templateID: template, sets: [loggedSet(0, kg: 60, reps: 5), set])
        }
        let match = loggedSet(1, kg: 100, reps: 5)
        // The control: without it, a rule that shows nothing at all would pass every line below.
        #expect(detail([exercise(set: match)], bests: [best]).presentableNewBests.map(\.best) == [best])
        #expect(detail([exercise(set: match)], bests: [best], frozenOriginal: false, sourceRemoved: false)
            .presentableNewBests.count == 1)

        let elsewhere = [
            exercise(set: loggedSet(1, kg: 100, reps: 5, type: "warmup")), exercise(set: loggedSet(1, kg: 99, reps: 5)),
            exercise(set: loggedSet(1, kg: 100, reps: 6)), exercise(set: loggedSet(1, kg: nil, reps: 5)),
            exercise(set: loggedSet(2, kg: 100, reps: 5)), exercise(index: 1, set: match),
            exercise(template: "DB", set: match), exercise(template: nil, set: match),
        ]
        for other in elsewhere { #expect(detail([other], bests: [best]).presentableNewBests.isEmpty, "\(other)") }

        let page = [exercise(set: match)]
        #expect(detail(page, bests: [best], frozenOriginal: true).presentableNewBests.isEmpty, "a preserved original")
        #expect(detail(page, bests: [best], sourceRemoved: true).presentableNewBests.isEmpty)
        #expect(detail(page, bests: [best], detailsAvailable: false).presentableNewBests.isEmpty)
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(best)) as? [String: Any])
        fields["ruleVersion"] = 2
        let future = try JSONDecoder().decode(WorkoutNewBestPayload.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(detail(page, bests: [future]).presentableNewBests.isEmpty)
        #expect(detail(page, bests: [future, best]).presentableNewBests.map(\.best) == [best])
    }

}
