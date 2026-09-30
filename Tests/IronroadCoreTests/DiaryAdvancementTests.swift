import Foundation
import Testing

@testable import IronroadCore

/// `DiaryProgress.counted` (task 2: what already counts on a part-done
/// counting task) and `DiaryAdvancement.templateIDs` (task 3: which library
/// templates would tick or advance an open task). Hand-built tasks and
/// evidence only, the same rule `DiaryJudgeLiftTests` and `DiaryStrikeTests`
/// follow — a row Ollie edits in DataGrip can never change what this suite
/// asserts.
@Suite("Diary judge: counted items and advancement")
struct DiaryAdvancementTests {

    private static let day: TimeInterval = 86_400
    private static let start = Date(timeIntervalSince1970: 1_790_000_000)
    private func at(_ days: Double) -> Date { Self.start.addingTimeInterval(days * Self.day) }

    private func set(
        _ workout: String, day: Double, title: String, type: String = "weight_reps", primary: String = "chest",
        templateID: String? = nil, kg: Double? = 60, reps: Double? = 5
    ) -> DiarySetEvidence {
        DiarySetEvidence(
            workoutID: workout, startedAt: at(day).addingTimeInterval(-3_600), occurredAt: at(day),
            exerciseIndex: 0, setIndex: 0, templateID: templateID ?? "id-\(title)", title: title,
            templateType: type, primaryMuscleGroup: primary, isCustom: false, setType: "normal",
            weightKilograms: kg, repetitions: reps, durationSeconds: nil, distanceMetres: nil)
    }

    private let configured80: @Sendable (Date) -> BodyMassReading? = { _ in
        BodyMassReading(kilograms: 80, measuredAt: nil, source: .configured)
    }

    private func library(_ entries: [(id: String, title: String, type: String, primary: String)]) -> [DiaryLibraryTemplate] {
        entries.map {
            DiaryLibraryTemplate(id: $0.id, title: $0.title, type: $0.type, primaryMuscleGroup: $0.primary, isCustom: false)
        }
    }

    /// Any weight/reps title — a hand-built matcher for tests that need to
    /// mix several lifts freely without `TestMovements.barbellAny`'s own
    /// "(barbell)"/curated-title constraint.
    private static let anyWeightReps = DiaryLiftMatcher(id: "any", anyTitle: true, types: ["weight_reps"])

    // MARK: - Counted items (task 2)

    @Test("A partial distinct-lifts task lists the lifts already counted, by name, in the order first seen")
    func countedListForDistinctLifts() {
        let sets = [
            set("w1", day: 1, title: "Bench Press (Barbell)"),
            set("w2", day: 2, title: "Squat (Barbell)"),
            set("w3", day: 3, title: "Bench Press (Barbell)") // a repeat: not a new distinct lift
        ]
        let task = DiaryTask("test.barbell.medium.ten", "barbell", .medium, "Log ten different barbell lifts.",
                             .distinctLifts(TestMovements.barbellAny, count: 10))
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: sets, now: at(10)), tasks: [task])[0]
        // Named by lift, not by the equipment template that ticked it —
        // owner decision, 28 Sep 2026.
        #expect(standing.progress?.counted == ["Bench Press", "Squat"])
    }

    @Test("Two equipment versions of one lift count once towards a distinct-lifts task, by name and by advancement")
    func distinctLiftsCountsByLiftKeyNotByTemplate() {
        let sets = [
            set("w1", day: 1, title: "Squat (Barbell)"),
            // Same lift as "Squat (Barbell)" (`LiftMovement` strips the
            // equipment suffix): must not add a second distinct lift.
            set("w2", day: 2, title: "Squat (Smith Machine)"),
            set("w3", day: 3, title: "Bench Press (Barbell)")
        ]
        let task = DiaryTask("test.three-lifts", "barbell", .easy, "Log three different lifts.",
                             .distinctLifts(Self.anyWeightReps, count: 3))
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: sets, now: at(10)), tasks: [task])[0]
        #expect(standing.completion == nil)
        #expect(standing.progress?.text == "2 of 3 lifts")
        #expect(standing.progress?.counted == ["Squat", "Bench Press"])
    }

    @Test("Live judging unticks a distinct-lifts task that only reached its target through two versions of one lift")
    func liveJudgingUnticksATaskThatDoubleCountedOneLiftsVariants() {
        let sets = [
            set("w1", day: 1, title: "Squat (Barbell)"),
            set("w2", day: 2, title: "Squat (Smith Machine)"),
            set("w3", day: 3, title: "Bench Press (Barbell)"),
            set("w4", day: 4, title: "Deadlift (Barbell)")
        ]
        let task = DiaryTask("test.four-lifts", "barbell", .easy, "Log four different lifts.",
                             .distinctLifts(Self.anyWeightReps, count: 4))
        // The old per-template rule would have ticked this on the fourth
        // set ("Squat (Smith Machine)" counted separately from "Squat
        // (Barbell)"); by lift there are only three distinct lifts, so a
        // history that used to tick this task now reads as open again —
        // nothing about live judging is ever permanently locked in except
        // a claim (`claimedTierStaysClaimedAfterCountingFixUnticks`, below).
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: sets, now: at(10)), tasks: [task])[0]
        #expect(standing.completion == nil)
        #expect(standing.progress?.text == "3 of 4 lifts")
    }

    @Test("A tier already claimed stays claimed even once the lift-key counting fix unticks its distinct-lifts task")
    func claimedTierStaysClaimedAfterCountingFixUnticks() throws {
        let document = ContentDocument(
            diaries: [DiaryRow(id: "count", position: 1, name: "Count", motto: "Keep moving forward.", icon: "barbell")],
            movements: [MovementRow(id: "any", types: "weight_reps", anyTitle: true)],
            tasks: [DiaryTaskRow(id: "count.easy.four", diaryID: "count", tier: "easy", position: 1,
                                 text: "Log four different lifts.", checkKind: "distinct_lifts",
                                 movement: "any", count: 4)])
        let catalogue = try DiaryCatalogue(document: document)
        let sets = [
            set("w1", day: 1, title: "Squat (Barbell)"),
            set("w2", day: 2, title: "Squat (Smith Machine)"),
            set("w3", day: 3, title: "Bench Press (Barbell)"),
            set("w4", day: 4, title: "Deadlift (Barbell)")
        ]
        let standings = DiaryJudge.evaluate(DiaryEvidence(sets: sets, now: at(10)), tasks: catalogue.tasks)
        let claim = DiaryBook.StoredClaim(diary: "count", tier: .easy, claimedAt: at(5))
        let payload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 0, standings: standings, strikes: [],
                                        noticeStates: [], claims: [claim], evidenceSince: nil)
        let tier = payload.diaries.first { $0.id == "count" }?.tiers.first { $0.tier == .easy }
        #expect(tier?.reward.claimedAt == claim.claimedAt)
        #expect(tier?.reward.claimable == false)
        // The task itself now reads honestly as open, live: only the claim
        // is forever.
        #expect(tier?.isComplete == false)
    }

    @Test("Striking the evidence that made a lift count removes it from the counted list")
    func countedListDropsAfterStrike() {
        let sets = [
            set("w1", day: 1, title: "Bench Press (Barbell)"),
            set("w2", day: 2, title: "Squat (Barbell)")
        ]
        let task = DiaryTask("test.barbell.medium.ten", "barbell", .medium, "Log ten different barbell lifts.",
                             .distinctLifts(TestMovements.barbellAny, count: 10))
        let strikes = DiaryBook.strikeMap([DiaryBook.Strike(
            taskID: task.id, evidenceRef: "w2", evidenceSummary: "Squat (Barbell), 60 kg × 5", struckAt: at(5))])
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: sets, now: at(10)), tasks: [task], strikes: strikes)[0]
        #expect(standing.progress?.counted == ["Bench Press"])
    }

    @Test("Deleting a workout drops what it counted, exactly like that evidence never existed")
    func countedListDropsAfterDeletedWorkout() {
        let task = DiaryTask("test.barbell.medium.ten", "barbell", .medium, "Log ten different barbell lifts.",
                             .distinctLifts(TestMovements.barbellAny, count: 10))
        // "w2" (Squat) is simply absent, as a soft-deleted workout's sets
        // are from `readSets` — never present as struck evidence.
        let afterDeletion = [set("w1", day: 1, title: "Bench Press (Barbell)")]
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: afterDeletion, now: at(10)), tasks: [task])[0]
        #expect(standing.progress?.counted == ["Bench Press"])
    }

    @Test("A partial 'log each outing' task lists the activity kinds already counted")
    func countedListForLogEachOuting() {
        let origin = Date(timeIntervalSince1970: 1_700_000_000)
        let swim = DiaryOutingEvidence(id: "s1", source: .health, kind: .swimming, startedAt: origin,
            endedAt: origin.addingTimeInterval(1_800), durationSeconds: 1_800, distanceMetres: 1_000, ascentMetres: nil)
        let task = DiaryTask("test.water.each", "water", .hard, "A swim, a row and a paddle.",
                             .logEachOuting([[.swimming], [.rowing], [.paddling]]))
        let evidence = DiaryEvidence(sets: [], healthOutings: [swim], now: origin.addingTimeInterval(10_000))
        let standing = DiaryJudge.evaluate(evidence, tasks: [task])[0]
        #expect(standing.progress?.counted == ["Swim"])
    }

    // MARK: - Advancing template ids (task 3, owner decision 28 Sep 2026)

    @Test("A named-lift task advances on any matching library template while it is open")
    func advancingTemplatesForNamedLift() {
        let task = DiaryTask("test.bench", "barbell", .easy, "Log a working set of the barbell bench press.",
                             .logLift(TestMovements.bench))
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: [], now: at(0)), tasks: [task])[0]
        let lib = library([
            ("t-bench-bb", "Bench Press (Barbell)", "weight_reps", "chest"),
            ("t-squat-bb", "Squat (Barbell)", "weight_reps", "quadriceps")
        ])
        let result = DiaryAdvancement.templateIDs(tasks: [task], standings: [standing], struckTaskIDs: [], library: lib)
        #expect(result[task.id] == ["t-bench-bb"])
    }

    @Test("A strength-threshold task advances on its matcher's templates while still open")
    func advancingTemplatesForThreshold() {
        let task = DiaryTask("test.squat.threshold", "barbell", .medium, "Squat your body mass for five repetitions.",
                             .loadForRepetitions(TestMovements.squat, bodyMassRatio: 5.0, repetitions: 5))
        let standing = DiaryJudge.evaluate(
            DiaryEvidence(sets: [], bodyMass: configured80, now: at(0)), tasks: [task])[0]
        let lib = library([("t-squat-bb", "Squat (Barbell)", "weight_reps", "quadriceps")])
        let result = DiaryAdvancement.templateIDs(tasks: [task], standings: [standing], struckTaskIDs: [], library: lib)
        #expect(result[task.id] == ["t-squat-bb"])
    }

    @Test("A different-lifts task excludes a library template already counted, but still advances on a different lift")
    func advancingTemplatesForDistinctLiftsExcludesCounted() {
        let task = DiaryTask("test.barbell.ten", "barbell", .medium, "Log ten different barbell lifts.",
                             .distinctLifts(TestMovements.barbellAny, count: 10))
        let sets = [set("w1", day: 1, title: "Bench Press (Barbell)", templateID: "t-bench-bb")]
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: sets, now: at(5)), tasks: [task])[0]
        let lib = library([
            ("t-bench-bb", "Bench Press (Barbell)", "weight_reps", "chest"),
            ("t-shoulder-bb", "Shoulder Press (Barbell)", "weight_reps", "shoulders")
        ])
        let result = DiaryAdvancement.templateIDs(tasks: [task], standings: [standing], struckTaskIDs: [], library: lib)
        #expect(result[task.id] == ["t-shoulder-bb"])
    }

    @Test("A different-lifts task excludes an untrained sibling of an already-counted lift, not only the trained template")
    func advancingTemplatesForDistinctLiftsExcludesTheWholeLift() {
        // A matcher naming no equipment word at all, like the real
        // "unilateral" movement's own `anyOf` (`split squat`, `lunge`, …) —
        // the review's exact scenario (finding 1, PR #227): a matcher whose
        // titles come in more than one equipment variant.
        let splitSquatAny = DiaryLiftMatcher(id: "split-squat-any", anyOf: ["split squat"], types: ["weight_reps"])
        let task = DiaryTask("test.split-squats", "dumbbell", .medium, "Log five different split squats.",
                             .distinctLifts(splitSquatAny, count: 5))
        // Trained: the dumbbell variant of "Bulgarian Split Squat".
        let sets = [set("w1", day: 1, title: "Bulgarian Split Squat (Dumbbell)", templateID: "t-bss-db")]
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: sets, now: at(5)), tasks: [task])[0]
        let lib = library([
            ("t-bss-db", "Bulgarian Split Squat (Dumbbell)", "weight_reps", "quadriceps"),
            // Untrained barbell version of the SAME lift: must not advance
            // — the whole lift is already counted, not just this template.
            ("t-bss-bb", "Bulgarian Split Squat (Barbell)", "weight_reps", "quadriceps"),
            // A genuinely different lift in the same family: still advances.
            ("t-curtsy-db", "Curtsy Split Squat (Dumbbell)", "weight_reps", "glutes")
        ])
        let result = DiaryAdvancement.templateIDs(tasks: [task], standings: [standing], struckTaskIDs: [], library: lib)
        #expect(result[task.id] == ["t-curtsy-db"])
    }

    @Test("A total-volume task never advances, however many library templates would match its matcher")
    func advancingTemplatesEmptyForTotalVolume() {
        let task = DiaryTask("test.barbell.volume", "barbell", .elite, "Move 250,000 kg on the bar in all.",
                             .lifetimeVolume(TestMovements.barbellAny, kilograms: 250_000))
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: [], now: at(0)), tasks: [task])[0]
        let lib = library([("t-bench-bb", "Bench Press (Barbell)", "weight_reps", "chest")])
        let result = DiaryAdvancement.templateIDs(tasks: [task], standings: [standing], struckTaskIDs: [], library: lib)
        #expect(result[task.id] == nil)
    }

    @Test("A finished task advances nothing, even for a matcher the rule would otherwise cover")
    func advancingTemplatesEmptyForFinishedTask() {
        let task = DiaryTask("test.bench.done", "barbell", .easy, "Log a working set of the barbell bench press.",
                             .logLift(TestMovements.bench))
        let sets = [set("w1", day: 1, title: "Bench Press (Barbell)")]
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: sets, now: at(5)), tasks: [task])[0]
        #expect(standing.completion != nil)
        let lib = library([("t-bench-bb", "Bench Press (Barbell)", "weight_reps", "chest")])
        let result = DiaryAdvancement.templateIDs(tasks: [task], standings: [standing], struckTaskIDs: [], library: lib)
        #expect(result[task.id] == nil)
    }

    @Test("A currently struck task advances nothing, even though it reads as open")
    func advancingTemplatesEmptyForStruckTask() {
        let task = DiaryTask("test.bench.struck", "barbell", .easy, "Log a working set of the barbell bench press.",
                             .logLift(TestMovements.bench))
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: [], now: at(0)), tasks: [task])[0]
        #expect(standing.completion == nil)
        let lib = library([("t-bench-bb", "Bench Press (Barbell)", "weight_reps", "chest")])
        let result = DiaryAdvancement.templateIDs(
            tasks: [task], standings: [standing], struckTaskIDs: [task.id], library: lib)
        #expect(result[task.id] == nil)
    }

    @Test("Nothing advances when the library is empty, and an unrelated matcher never matches")
    func advancingTemplatesEmptyForNoMatchOrEmptyLibrary() {
        let task = DiaryTask("test.bench.nolib", "barbell", .easy, "Log a working set of the barbell bench press.",
                             .logLift(TestMovements.bench))
        let standing = DiaryJudge.evaluate(DiaryEvidence(sets: [], now: at(0)), tasks: [task])[0]
        let empty = DiaryAdvancement.templateIDs(tasks: [task], standings: [standing], struckTaskIDs: [], library: [])
        #expect(empty[task.id] == nil)

        let unrelated = library([("t-pullup", "Pull Up", "reps_only", "lats")])
        let noMatch = DiaryAdvancement.templateIDs(tasks: [task], standings: [standing], struckTaskIDs: [], library: unrelated)
        #expect(noMatch[task.id] == nil)
    }

    // MARK: - The review harness (`DiarySamples`) exercises the real feature

    @Test("The review sample naturally leaves a counting task partial, with its counted list named by lift")
    func reviewSampleHasAPartialCountingTaskWithACountedList() {
        let book = DiarySamples.review(now: Date(timeIntervalSince1970: 1_790_000_000))
        let task = book.diaries.flatMap(\.tiers).flatMap(\.tasks).first { $0.id == "dumbbell.medium.four-one-side" }
        #expect(task != nil)
        #expect(task?.completedAt == nil)
        // Named by lift ("Bulgarian Split Squat", no "(Dumbbell)" suffix) —
        // owner decision, 28 Sep 2026.
        #expect(task?.progress?.counted == ["Dumbbell Row", "Bulgarian Split Squat"])
        // Nothing in the real sample library advances it any more: the only
        // two lifts that ever matched (Dumbbell Row, Bulgarian Split Squat)
        // are already counted, whole lift and all, and no other sample
        // exercise names a single-arm/single-leg movement. This is the fix
        // for review finding 1 (PR #227) working, not a regression — an
        // untrained sibling of an already-counted lift used to (wrongly)
        // still advance this task.
        #expect(task?.advancingTemplateIDs == nil)
    }
}
