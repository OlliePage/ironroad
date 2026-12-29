import Foundation
import Testing

@testable import IronroadCore

@Suite("Diary judge: lifts")
struct DiaryJudgeLiftTests {

    private static let day: TimeInterval = 86_400
    private static let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func at(_ days: Double) -> Date { Self.start.addingTimeInterval(days * Self.day) }

    private func set(
        _ workout: String,
        day: Double,
        exercise: Int = 0,
        index: Int = 0,
        title: String = "Bench Press (Barbell)",
        type: String = "weight_reps",
        primary: String = "chest",
        setType: String = "normal",
        custom: Bool = false,
        kg: Double? = nil,
        reps: Double? = nil,
        seconds: Double? = nil
    ) -> DiarySetEvidence {
        DiarySetEvidence(
            workoutID: workout, startedAt: at(day).addingTimeInterval(-3_600), occurredAt: at(day),
            exerciseIndex: exercise, setIndex: index, templateID: "id-\(title)", title: title,
            templateType: type, primaryMuscleGroup: primary, isCustom: custom, setType: setType,
            weightKilograms: kg, repetitions: reps, durationSeconds: seconds, distanceMetres: nil
        )
    }

    private let configured80: @Sendable (Date) -> BodyMassReading? = { _ in
        BodyMassReading(kilograms: 80, measuredAt: nil, source: .configured)
    }

    @Test("Strict standard explains same-movement dumbbell sets, never unrelated, custom or warm-up sets")
    func strictStandardExcludedEquipment() throws {
        let bench = try #require(DiaryCatalogue.builtIn.movements["standard-bench-press"])
        func example(_ id: String, template: String = "3601968B", custom: Bool = false,
                     kind: String = "normal") -> DiarySetEvidence {
            DiarySetEvidence(workoutID: id, startedAt: at(1), occurredAt: at(1), exerciseIndex: 0,
                setIndex: 0, templateID: template, title: "Bench Press (Dumbbell)", templateType: "weight_reps",
                primaryMuscleGroup: "chest", isCustom: custom, setType: kind,
                weightKilograms: 30, repetitions: 8, durationSeconds: nil, distanceMetres: nil)
        }
        let result = standing(.estimatedMax(bench, bodyMassRatio: 1.5), [
            example("dumbbell"), example("machine", template: "7EB3F7C3"),
            example("incline", template: "07B38369"), example("custom", custom: true),
            example("warm", kind: "warmup")])
        #expect(result.completion == nil)
        #expect(result.progress?.fraction == 0)
        #expect(result.progress?.text.contains("2 sets on other equipment don't count: this standard needs a barbell.") == true)
        let empty = standing(.estimatedMax(bench, bodyMassRatio: 1.5), [example("unrelated", template: "07B38369")])
        #expect(empty.progress?.text.contains("don't count") == false)
    }

    private func standing(
        _ requirement: DiaryRequirement,
        _ sets: [DiarySetEvidence],
        bodyMass: (@Sendable (Date) -> BodyMassReading?)? = nil
    ) -> DiaryStanding {
        let task = DiaryTask("test.task", "barbell", .easy, "A test task.", requirement)
        let evidence = DiaryEvidence(sets: sets, bodyMass: bodyMass ?? configured80, now: at(100))
        return DiaryJudge.evaluate(evidence, tasks: [task])[0]
    }

    @Test("Logging a lift ticks on its first working set, dated by the workout's end")
    func logLift() {
        let result = standing(.logLift(TestMovements.bench), [
            set("warm", day: 1, setType: "warmup", kg: 40, reps: 10),
            set("real", day: 2, kg: 60, reps: 8),
            set("later", day: 3, kg: 70, reps: 8)
        ])
        #expect(result.completion?.occurredAt == at(2))
        #expect(result.completion?.evidenceRef == "real")
        #expect(result.completion?.summary == "Bench Press (Barbell), 60 kg × 8")
        #expect(result.progress == nil)
    }

    @Test("Custom templates and warm-ups never tick anything")
    func customAndWarmUpsIgnored() {
        let result = standing(.logLift(TestMovements.bench), [
            set("custom", day: 1, custom: true, kg: 60, reps: 8),
            set("warm", day: 2, setType: "warmup", kg: 60, reps: 8)
        ])
        #expect(result.completion == nil)
    }

    @Test("Distinct lifts count different library exercises and tick on the one that makes the number")
    func distinctLifts() {
        let lifts = ["Bench Press (Barbell)", "Squat (Barbell)", "Deadlift (Barbell)"]
        let sets = lifts.enumerated().map { index, title in
            set("w\(index)", day: Double(index + 1), title: title, kg: 60, reps: 5)
        } + [set("again", day: 9, title: "Bench Press (Barbell)", kg: 60, reps: 5)]
        let done = standing(.distinctLifts(TestMovements.barbellAny, count: 3), sets)
        #expect(done.completion?.evidenceRef == "w2")
        #expect(done.completion?.summary == "3 different lifts")

        let open = standing(.distinctLifts(TestMovements.barbellAny, count: 10), sets)
        #expect(open.completion == nil)
        #expect(open.progress?.text == "3 of 10 lifts")
        #expect(open.progress?.fraction == 0.3)
    }

    @Test("Repetitions in one set need an unloaded set of enough repetitions")
    func repetitionsInSet() {
        let pull = { (workout: String, day: Double, reps: Double, kg: Double?) in
            self.set(workout, day: day, title: "Pull Up", type: "reps_only", primary: "lats", kg: kg, reps: reps)
        }
        let result = standing(.repetitionsInSet(TestMovements.pullUpStrict, repetitions: 10), [
            pull("a", 1, 8, nil), pull("b", 2, 12, 10), pull("c", 3, 10, nil)
        ])
        #expect(result.completion?.evidenceRef == "c")
        #expect(result.completion?.summary == "Pull Up, 10 repetitions")

        let open = standing(.repetitionsInSet(TestMovements.pullUpStrict, repetitions: 15), [pull("a", 1, 8, nil)])
        #expect(open.progress?.text == "best 8 of 15 repetitions")
    }

    @Test("A load for repetitions reads the mass of the lift's own day")
    func loadForRepetitionsUsesTheDaysMass() {
        let changing: @Sendable (Date) -> BodyMassReading? = { date in
            let kilograms: Double = date < Date(timeIntervalSince1970: 1_790_000_000 + 5 * 86_400) ? 90 : 70
            return BodyMassReading(kilograms: kilograms, measuredAt: date.addingTimeInterval(-86_400), source: .measured)
        }
        // 70 kg × 5 is 0.78 of 90 kg on day 2 and 1.0 of 70 kg on day 6.
        let result = standing(.loadForRepetitions(TestMovements.squat, bodyMassRatio: 1.0, repetitions: 5), [
            set("early", day: 2, title: "Squat (Barbell)", primary: "quadriceps", kg: 70, reps: 5),
            set("late", day: 6, title: "Squat (Barbell)", primary: "quadriceps", kg: 70, reps: 5)
        ], bodyMass: changing)
        #expect(result.completion?.evidenceRef == "late")
    }

    @Test("A stale measured mass verifies nothing; a configured one always does")
    func staleMassDoesNotVerify() {
        let stale: @Sendable (Date) -> BodyMassReading? = { date in
            BodyMassReading(kilograms: 80, measuredAt: date.addingTimeInterval(-15 * 86_400), source: .measured)
        }
        let heavy = [set("w", day: 1, kg: 80, reps: 5)]
        let staleResult = standing(.loadForRepetitions(TestMovements.bench, bodyMassRatio: 0.75, repetitions: 5),
                                   heavy, bodyMass: stale)
        #expect(staleResult.completion == nil)
        #expect(staleResult.progress?.text == "Add your body weight in Settings to count this")

        let configured = standing(.loadForRepetitions(TestMovements.bench, bodyMassRatio: 0.75, repetitions: 5), heavy)
        #expect(configured.completion != nil)
    }

    @Test("A reading from after the lift cannot verify it")
    func futureReadingDoesNotVerify() {
        let future = BodyMassReading(kilograms: 80, measuredAt: at(3), source: .measured)
        #expect(!DiaryJudge.isVerified(future, at: at(2)))
        #expect(DiaryJudge.isVerified(future, at: at(3)))
        #expect(DiaryJudge.isVerified(future, at: at(17)))
        #expect(!DiaryJudge.isVerified(future, at: at(17.5)))
    }

    @Test("An estimated max refuses a heavy single and accepts two repetitions")
    func estimatedMaxNeedsTwoRepetitions() {
        // 100 kg × 1 would be 1.25 × 80 kg; a single never counts.
        let single = standing(.estimatedMax(TestMovements.bench, bodyMassRatio: 1.25), [
            set("single", day: 1, kg: 100, reps: 1)
        ])
        #expect(single.completion == nil)
        #expect(single.progress?.text == "Best so far: 0 × your body weight (goal 1.25 ×)")

        // Epley: 95 × (1 + 2/30) = 101.33, which is 1.27 × 80.
        let double = standing(.estimatedMax(TestMovements.bench, bodyMassRatio: 1.25), [
            set("single", day: 1, kg: 100, reps: 1),
            set("double", day: 2, kg: 95, reps: 2)
        ])
        #expect(double.completion?.evidenceRef == "double")
    }

    @Test("An estimate uses two to twelve repetitions; Epley has no ceiling, so beyond that it is not a working-set estimate")
    func estimatedMaxHasAnUpperRepetitionBound() {
        // Epley: 60 × (1 + 30/30) = 120, which would be 1.5 × an 80 kg body
        // mass — but 30 repetitions is not a working-set estimate, so it
        // never counts, not even as progress.
        let tooMany = standing(.estimatedMax(TestMovements.bench, bodyMassRatio: 1.5), [
            set("light", day: 1, kg: 60, reps: 30)
        ])
        #expect(tooMany.completion == nil)
        #expect(tooMany.progress?.text == "Best so far: 0 × your body weight (goal 1.5 ×)")

        // Epley: 75 × (1 + 12/30) = 105, which is 1.31 × 80 kg — twelve
        // repetitions is still within bound.
        let atTheLimit = standing(.estimatedMax(TestMovements.bench, bodyMassRatio: 1.25), [
            set("twelve", day: 1, kg: 75, reps: 12)
        ])
        #expect(atTheLimit.completion?.evidenceRef == "twelve")
    }

    @Test("Estimated max shows the best ratio so far and ticks on the first qualifying lift, not a later better one")
    func estimatedMaxProgressAndFirstCompletion() {
        let open = standing(.estimatedMax(TestMovements.bench, bodyMassRatio: 1.25), [
            set("a", day: 1, kg: 60, reps: 5), set("b", day: 2, kg: 69, reps: 5)
        ])
        // 69 × (1 + 5/30) = 80.5 → 1.01 of 80 kg.
        #expect(open.progress?.text == "Best so far: 1.01 × your body weight (goal 1.25 ×)")

        let done = standing(.estimatedMax(TestMovements.bench, bodyMassRatio: 1.0), [
            set("first", day: 1, kg: 70, reps: 5), set("better", day: 2, kg: 90, reps: 5)
        ])
        #expect(done.completion?.evidenceRef == "first")
    }

    @Test("The barbell total adds each lift's best ratio and ticks when the running sum crosses")
    func estimatedTotal() {
        let squat = { (workout: String, day: Double, kg: Double) in
            self.set(workout, day: day, title: "Squat (Barbell)", primary: "quadriceps", kg: kg, reps: 5)
        }
        let dead = { (workout: String, day: Double, kg: Double) in
            self.set(workout, day: day, title: "Deadlift (Barbell)", primary: "glutes", kg: kg, reps: 5)
        }
        let requirement = DiaryRequirement.estimatedTotal(
            [TestMovements.squat, TestMovements.bench, TestMovements.deadlift], bodyMassRatio: 4.5)
        // Estimates: bench 96 × 7/6 = 112 (1.4), squat 110 × 7/6 = 128.33 (1.6), deadlift 60 → 70 (0.875) then 120 → 140 (1.75).
        let result = standing(requirement, [
            set("bench", day: 1, kg: 96, reps: 5),
            squat("squat", 2, 110),
            dead("light", 3, 60),
            dead("heavy", 4, 120)
        ])
        #expect(result.completion?.evidenceRef == "heavy")
        #expect(result.completion?.summary == "Squat 1.6 + bench press 1.4 + deadlift 1.75 = 4.75 × your body weight")

        let open = standing(requirement, [set("bench", day: 1, kg: 96, reps: 5), squat("squat", 2, 110)])
        #expect(open.progress?.text == "Combined so far: 3 × your body weight (goal 4.5 ×)")
    }

    @Test("The barbell total shows the body-mass hint when candidate sets exist but none has a verified mass")
    func estimatedTotalNeedsBodyMass() {
        let stale: @Sendable (Date) -> BodyMassReading? = { date in
            BodyMassReading(kilograms: 80, measuredAt: date.addingTimeInterval(-15 * 86_400), source: .measured)
        }
        let requirement = DiaryRequirement.estimatedTotal(
            [TestMovements.squat, TestMovements.bench, TestMovements.deadlift], bodyMassRatio: 4.5)
        let result = standing(requirement, [
            set("bench", day: 1, kg: 96, reps: 5),
            set("squat", day: 2, title: "Squat (Barbell)", primary: "quadriceps", kg: 110, reps: 5)
        ], bodyMass: stale)
        #expect(result.completion == nil)
        #expect(result.progress?.fraction == 0)
        #expect(result.progress?.text == "Add your body weight in Settings to count this")
    }

    @Test("A hold ticks on a long enough timed set")
    func holdSeconds() {
        let hold = { (workout: String, seconds: Double) in
            self.set(workout, day: 1, title: "Handstand Hold", type: "duration", primary: "full_body", seconds: seconds)
        }
        let open = standing(.holdSeconds(TestMovements.handstandHold, seconds: 30), [hold("a", 22)])
        #expect(open.progress?.text == "best 22 of 30 seconds")
        let done = standing(.holdSeconds(TestMovements.handstandHold, seconds: 30), [hold("a", 22), hold("b", 31)])
        #expect(done.completion?.summary == "Handstand Hold, 31 seconds")
    }

    @Test("Volume in one sitting sums one workout only")
    func volumeInSitting() {
        let sets = [
            set("a", day: 1, index: 0, kg: 100, reps: 10), set("a", day: 1, index: 1, kg: 100, reps: 10),
            set("b", day: 2, index: 0, kg: 100, reps: 10), set("b", day: 2, index: 1, kg: 100, reps: 10),
            set("b", day: 2, index: 2, kg: 100, reps: 15)
        ]
        let done = standing(.volumeInSitting(TestMovements.barbellAny, kilograms: 3_500), sets)
        #expect(done.completion?.evidenceRef == "b")
        #expect(done.completion?.summary == "3,500 kg in one sitting")

        let open = standing(.volumeInSitting(TestMovements.barbellAny, kilograms: 5_000), sets)
        #expect(open.progress?.text == "best 3,500 of 5,000 kg in one sitting")
    }

    /// The player weighs 80 kg here.
    @Test("An open goal names the best set and what it lacks, and says nothing where nothing was done")
    func howFarShort() {
        let press = { (day: Double, kg: Double, reps: Double) in self.set("w\(day)", day: day, kg: kg, reps: reps) }
        let pull = { (day: Double, reps: Double) in
            self.set("w\(day)", day: day, title: "Pull Up", type: "reps_only", primary: "lats", reps: reps)
        }
        let hold = set("a", day: 1, title: "Handstand Hold", type: "duration", primary: "full_body", seconds: 29.6)
        func shortfall(_ requirement: DiaryRequirement, _ sets: [DiarySetEvidence]) -> String? {
            standing(requirement, sets).progress?.shortfall
        }
        // The best, not the last.
        #expect(shortfall(.repetitionsInSet(TestMovements.pullUpStrict, repetitions: 15), [pull(1, 14), pull(2, 8)])
            == "Your best is Pull Up, 14 repetitions. It is 1 rep short.")
        #expect(shortfall(.loadForRepetitions(TestMovements.bench, bodyMassRatio: 1.25, repetitions: 5), [press(1, 82.5, 5), press(2, 110, 2), press(3, 60, 5)])
            == "Your best is Bench Press (Barbell), 82.5 kg × 5. It is 17.5 kg short.")
        #expect(shortfall(.estimatedMax(TestMovements.bench, bodyMassRatio: 1.75), [press(1, 96, 5)])
            == "Your best is Bench Press (Barbell), 96 kg × 5. Its estimated max is 28 kg short.")
        #expect(shortfall(.estimatedTotal([TestMovements.bench, TestMovements.squat], bodyMassRatio: 4.5), [press(1, 96, 5)])
            == "Your best lifts together are 3.1 × your body weight short.")
        #expect(shortfall(.holdSeconds(TestMovements.handstandHold, seconds: 30), [hold])
            == "Your best is Handstand Hold, 29 seconds. It is 1 second short.")
        #expect(shortfall(.volumeInSitting(TestMovements.barbellAny, kilograms: 5_000), [press(1, 100, 35)])
            == "Your best is 3,500 kg in one sitting. It is 1,500 kg short.")
        #expect(shortfall(.repetitionsInSet(TestMovements.pullUpStrict, repetitions: 15), []) == nil)
        // The sheet's note already says what a running total has to go.
        #expect(shortfall(.lifetimeVolume(TestMovements.barbellAny, kilograms: 5_000), [press(1, 100, 35)]) == nil)
    }

    @Test("What an open lift goal has reached is never rounded up to the goal")
    func openLiftGoalsStopShort() {
        let lift = { (kg: Double, reps: Double) in self.set("a", day: 1, kg: kg, reps: reps) }
        let hold = set("a", day: 1, title: "Handstand Hold", type: "duration", primary: "full_body", seconds: 29.6)
        let cases: [(DiaryRequirement, DiarySetEvidence, String)] = [
            // 59.8 of 80 kg is 0.7475, and 85.5 × 7/6 is 1.2469 of it.
            (.loadForRepetitions(TestMovements.bench, bodyMassRatio: 0.75, repetitions: 5), lift(59.8, 5),
             "Best so far: 0.74 × your body weight for 5 reps (goal 0.75 ×)"),
            (.estimatedMax(TestMovements.bench, bodyMassRatio: 1.25), lift(85.5, 5),
             "Best so far: 1.24 × your body weight (goal 1.25 ×)"),
            (.estimatedTotal([TestMovements.bench], bodyMassRatio: 1.25), lift(85.5, 5),
             "Combined so far: 1.24 × your body weight (goal 1.25 ×)"),
            (.holdSeconds(TestMovements.handstandHold, seconds: 30), hold, "best 29 of 30 seconds"),
            // 62.45 × 8 is 499.6 kg.
            (.volumeInSitting(TestMovements.barbellAny, kilograms: 500), lift(62.45, 8), "best 499 of 500 kg in one sitting"),
            (.lifetimeVolume(TestMovements.barbellAny, kilograms: 500), lift(62.45, 8), "499 of 500 kg"),
            // Anything else goes to the nearest: 59.4 of 80 kg is 0.7425, and 57.4 is 0.7175.
            (.loadForRepetitions(TestMovements.bench, bodyMassRatio: 0.75, repetitions: 5), lift(59.4, 5),
             "Best so far: 0.74 × your body weight for 5 reps (goal 0.75 ×)"),
            (.loadForRepetitions(TestMovements.bench, bodyMassRatio: 0.75, repetitions: 5), lift(57.4, 5),
             "Best so far: 0.72 × your body weight for 5 reps (goal 0.75 ×)")
        ]
        for (requirement, evidence, text) in cases {
            let open = standing(requirement, [evidence])
            #expect(open.completion == nil)
            #expect(open.progress?.text == text)
        }
    }

    @Test("Lifetime totals cross mid-history on the right workout")
    func lifetimeTotals() {
        let pulls = (1...5).map { index in
            set("w\(index)", day: Double(index), title: "Pull Up", type: "reps_only", primary: "lats", reps: 250)
        }
        let reps = standing(.lifetimeRepetitions(TestMovements.pullOrChinStrict, repetitions: 1_000), pulls)
        #expect(reps.completion?.evidenceRef == "w4")
        #expect(reps.completion?.summary == "1,000 repetitions in all")

        let volume = standing(.lifetimeVolume(TestMovements.barbellAny, kilograms: 250_000),
                              [set("a", day: 1, kg: 100, reps: 10)])
        #expect(volume.progress?.text == "1,000 of 250,000 kg")
        #expect(volume.progress?.fraction == 0.004)

        // F10: lifetimeVolume also completes, dated to the workout whose
        // running sum crosses the target — not the first workout, and not
        // the last.
        let volumeCompletion = standing(.lifetimeVolume(TestMovements.barbellAny, kilograms: 1_000), [
            set("a", day: 1, kg: 100, reps: 5),
            set("b", day: 2, kg: 100, reps: 5),
            set("c", day: 3, kg: 100, reps: 5)
        ])
        #expect(volumeCompletion.completion?.evidenceRef == "b")
        #expect(volumeCompletion.completion?.occurredAt == at(2))
        #expect(volumeCompletion.completion?.summary == "1,000 kg in all")
    }

    @Test("Added load reads the weighted variant's belt load against body mass")
    func addedLoad() {
        let result = standing(.addedLoadForRepetitions(TestMovements.weightedPullOrChin, bodyMassRatio: 0.25, repetitions: 5), [
            set("light", day: 1, title: "Pull Up (Weighted)", type: "bodyweight_weighted", primary: "lats", kg: 15, reps: 5),
            set("heavy", day: 2, title: "Pull Up (Weighted)", type: "bodyweight_weighted", primary: "lats", kg: 20, reps: 5)
        ])
        #expect(result.completion?.evidenceRef == "heavy")

        let open = standing(.addedLoadForRepetitions(TestMovements.weightedPullOrChin, bodyMassRatio: 0.25, repetitions: 5), [
            set("light", day: 1, title: "Pull Up (Weighted)", type: "bodyweight_weighted", primary: "lats", kg: 16, reps: 5)
        ])
        #expect(open.progress?.text == "Best so far: 0.2 × your body weight added for 5 reps (goal 0.25 ×)")
    }

    @Test("An unsound set (NaN, negative or absurd) is filtered out entirely, never half-counted by the task it would otherwise tick")
    func unsoundSetsAreIgnored() {
        // A NaN weight used to read as "no weight" (unloaded), so a garbage
        // set could tick `repetitionsInSet`.
        let nanWeight = standing(.repetitionsInSet(TestMovements.pullUpStrict, repetitions: 10), [
            set("bad", day: 1, title: "Pull Up", type: "reps_only", primary: "lats", kg: .nan, reps: 12)
        ])
        #expect(nanWeight.completion == nil)
        #expect(nanWeight.progress?.text == "best 0 of 10 repetitions")

        // A negative repetition count is nonsense, but `matches()` never
        // looks at the numeric fields, so `distinctLifts` would otherwise
        // still count the set as a logged lift.
        let negativeReps = standing(.distinctLifts(TestMovements.barbellAny, count: 1), [
            set("bad", day: 1, kg: 60, reps: -5)
        ])
        #expect(negativeReps.completion == nil)
        #expect(negativeReps.progress?.text == "0 of 1 lifts")

        // A 5,000 kg set is beyond any plausible barbell lift.
        let absurdWeight = standing(.loadForRepetitions(TestMovements.bench, bodyMassRatio: 0.75, repetitions: 5), [
            set("bad", day: 1, kg: 5_000, reps: 5)
        ])
        #expect(absurdWeight.completion == nil)
        #expect(absurdWeight.progress?.text == "Best so far: 0 × your body weight for 5 reps (goal 0.75 ×)")
    }

    @Test("A stored summary uses the singular unit word for a count of one, not a hardcoded plural")
    func singularUnitsInStoredSummaries() {
        // F7: "Dead Hang, 1 seconds" was stored permanently before this.
        let hang = standing(.holdSeconds(TestMovements.deadHang, seconds: 1), [
            set("a", day: 1, title: "Dead Hang", type: "duration", primary: "upper_back", seconds: 1)
        ])
        #expect(hang.completion?.summary == "Dead Hang, 1 second")
        let twoSeconds = standing(.holdSeconds(TestMovements.deadHang, seconds: 1), [
            set("a", day: 1, title: "Dead Hang", type: "duration", primary: "upper_back", seconds: 2)
        ])
        #expect(twoSeconds.completion?.summary == "Dead Hang, 2 seconds")

        // F7: "Yoga for 1 minutes" was stored permanently before this.
        let oneMinute = DiaryJudge.summary(of: DiaryOutingEvidence(
            id: "y", source: .health, kind: .yoga, startedAt: at(0), endedAt: at(0).addingTimeInterval(60),
            durationSeconds: 60, distanceMetres: nil, ascentMetres: nil))
        #expect(oneMinute == "Yoga for 1 minute")
        let twoMinutes = DiaryJudge.summary(of: DiaryOutingEvidence(
            id: "y", source: .health, kind: .yoga, startedAt: at(0), endedAt: at(0).addingTimeInterval(120),
            durationSeconds: 120, distanceMetres: nil, ascentMetres: nil))
        #expect(twoMinutes == "Yoga for 2 minutes")
    }
}

@Suite("Diary formatting")
struct DiaryFormatTests {
    @Test("Numbers group thousands and round without a locale")
    func numbers() {
        #expect(DiaryFormat.number(1_234_567.891, decimals: 2) == "1,234,567.89")
        #expect(DiaryFormat.number(1_234.5, decimals: 0) == "1,235")
        #expect(DiaryFormat.number(-12.5, decimals: 0) == "-13")
        #expect(DiaryFormat.number(.nan, decimals: 1) == "0")
        #expect(DiaryFormat.trimmed(5.0, maximumDecimals: 2) == "5")
        #expect(DiaryFormat.trimmed(1.50, maximumDecimals: 2) == "1.5")
    }

    @Test("Units read the way a lifter or runner writes them")
    func units() {
        #expect(DiaryFormat.kilograms(102.5) == "102.5 kg")
        #expect(DiaryFormat.kilograms(100) == "100 kg")
        #expect(DiaryFormat.kilograms(250_000) == "250,000 kg")
        #expect(DiaryFormat.distance(metres: 850) == "850 m")
        #expect(DiaryFormat.distance(metres: 5_020) == "5.02 km")
        #expect(DiaryFormat.distance(metres: 21_100) == "21.1 km")
        #expect(DiaryFormat.distance(metres: 5_000) == "5 km")
        #expect(DiaryFormat.metres(1_352) == "1,352 m")
        #expect(DiaryFormat.clock(seconds: 1_471) == "24:31")
        #expect(DiaryFormat.clock(seconds: 6_330) == "1:45:30")
        #expect(DiaryFormat.clock(seconds: 450) == "7:30")
        #expect(DiaryFormat.repetitions(1) == "1 repetition")
        #expect(DiaryFormat.repetitions(1_000) == "1,000 repetitions")
        #expect(DiaryFormat.hours(seconds: 27_000) == "7.5")
    }

    @Test("Singular and plural unit words, beside repetitions")
    func singularAndPluralUnits() {
        #expect(DiaryFormat.seconds(1) == "1 second")
        #expect(DiaryFormat.seconds(2) == "2 seconds")
        #expect(DiaryFormat.minutesWord(seconds: 60) == "1 minute")
        #expect(DiaryFormat.minutesWord(seconds: 120) == "2 minutes")
        #expect(DiaryFormat.hoursWord(seconds: 3_600) == "1 hour")
        #expect(DiaryFormat.hoursWord(seconds: 7_200) == "2 hours")
    }

    @Test("Formatting is total: a non-finite or absurdly large value never traps")
    func totalFormatting() {
        #expect(DiaryFormat.number(.infinity, decimals: 2) == "0")
        #expect(DiaryFormat.number(-.infinity, decimals: 2) == "0")
        #expect(DiaryFormat.number(1e300, decimals: 2) == "92,233,720,368,547,758.07")
        #expect(DiaryFormat.clock(seconds: .infinity) == "0:00")
        #expect(DiaryFormat.clock(seconds: 1e300) == "0:00")
        #expect(DiaryFormat.clock(seconds: -1e300) == "0:00")
    }
}
