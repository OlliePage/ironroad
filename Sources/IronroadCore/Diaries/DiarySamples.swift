import Foundation

/// A fixed, clearly sample-only book for screenshots and review builds: a
/// lifter a few weeks into Ironroad, judged by the real judge against
/// whichever catalogue is passed in, so every progress line on the review
/// screens is one the judge actually writes. Never shown against a real
/// server.
public enum DiarySamples {

    /// One sample lift entry, exactly as `review(now:)`'s old inline `lift`
    /// calls read: a workout id, how many days ago, the exercise's index in
    /// that workout, its title/type/primary muscle group, and its working
    /// sets. Shared by `review(now:)` (which turns every entry into evidence
    /// the judge sees) and `reviewLifts(now:)`/`libraryTemplates(now:)`
    /// (which turn the same entries into `LiftObservation`/`LiftTemplate`
    /// rows a lifts-list review reads) — one list, never two that could
    /// silently drift apart.
    private static func withSampleLifts(_ record: (
        _ workout: String, _ daysAgo: Double, _ exercise: Int, _ title: String, _ type: String, _ primary: String,
        _ kg: Double?, _ reps: Double?, _ seconds: Double?, _ count: Int
    ) -> Void) {
        record("sample-1", 20, 0, "Bench Press (Barbell)", "weight_reps", "chest", 80, 5, nil, 3)
        record("sample-1", 20, 1, "Squat (Barbell)", "weight_reps", "quadriceps", 100, 5, nil, 3)
        record("sample-1", 20, 2, "Deadlift (Barbell)", "weight_reps", "glutes", 140, 5, nil, 2)
        record("sample-1", 20, 3, "Overhead Press (Barbell)", "weight_reps", "shoulders", 50, 5, nil, 3)
        record("sample-1", 20, 4, "Bent Over Row (Barbell)", "weight_reps", "upper_back", 70, 8, nil, 3)

        record("sample-2", 13, 0, "Bench Press (Barbell)", "weight_reps", "chest", 85, 5, nil, 3)
        record("sample-2", 13, 1, "Incline Bench Press (Barbell)", "weight_reps", "chest", 60, 8, nil, 3)
        record("sample-2", 13, 2, "Pull Up", "reps_only", "lats", nil, 12, nil, 1)
        record("sample-2", 13, 3, "Chest Dip", "reps_only", "chest", nil, 15, nil, 1)
        record("sample-2", 13, 4, "Push Up", "reps_only", "chest", nil, 30, nil, 1)
        record("sample-2", 13, 5, "Dead Hang", "duration", "upper_back", nil, nil, 45, 1)
        record("sample-2", 13, 6, "Bench Press (Dumbbell)", "weight_reps", "chest", 30, 8, nil, 3)
        record("sample-2", 13, 7, "Dumbbell Row", "weight_reps", "lats", 32, 10, nil, 2)
        record("sample-2", 13, 8, "Bulgarian Split Squat (Dumbbell)", "weight_reps", "quadriceps", 16, 8, nil, 2)

        record("sample-3", 6, 0, "Squat (Barbell)", "weight_reps", "quadriceps", 110, 5, nil, 3)
        record("sample-3", 6, 1, "Deadlift (Barbell)", "weight_reps", "glutes", 160, 3, nil, 2)
        record("sample-3", 6, 2, "Front Squat", "weight_reps", "quadriceps", 80, 5, nil, 3)
        record("sample-3", 6, 3, "Romanian Deadlift (Barbell)", "weight_reps", "hamstrings", 100, 8, nil, 3)
        record("sample-3", 6, 4, "Pull Up", "reps_only", "lats", nil, 10, nil, 1)
        record("sample-3", 6, 5, "Handstand Hold", "duration", "full_body", nil, nil, 8, 1)
        record("sample-3", 6, 6, "L-Sit Hold", "duration", "abdominals", nil, nil, 12, 1)
        record("sample-3", 6, 7, "Hanging Leg Raise", "reps_only", "abdominals", nil, 10, nil, 1)

        record("sample-4", 1, 0, "Bench Press (Barbell)", "weight_reps", "chest", 90, 5, nil, 3)
        record("sample-4", 1, 1, "Overhead Press (Barbell)", "weight_reps", "shoulders", 55, 5, nil, 3)
        record("sample-4", 1, 2, "Chin Up", "reps_only", "lats", nil, 8, nil, 1)
        record("sample-4", 1, 3, "Shoulder Press (Dumbbell)", "weight_reps", "shoulders", 20, 8, nil, 3)
        record("sample-4", 1, 4, "Seated Overhead Press (Dumbbell)", "weight_reps", "shoulders", 18, 10, nil, 1)
    }

    private static func sampleSets(now: Date) -> [DiarySetEvidence] {
        let day: TimeInterval = 86_400
        func at(_ daysAgo: Double) -> Date { now.addingTimeInterval(-daysAgo * day) }

        var sets: [DiarySetEvidence] = []
        withSampleLifts { workout, daysAgo, exercise, title, type, primary, kg, reps, seconds, count in
            for index in 0..<count {
                sets.append(DiarySetEvidence(
                    workoutID: workout, startedAt: at(daysAgo).addingTimeInterval(-4_200), occurredAt: at(daysAgo),
                    exerciseIndex: exercise, setIndex: index, templateID: "sample-\(title)", title: title,
                    templateType: type, primaryMuscleGroup: primary, isCustom: false, setType: "normal",
                    weightKilograms: kg, repetitions: reps, durationSeconds: seconds, distanceMetres: nil))
            }
        }
        return sets
    }

    /// Every sample title's library entry, deduplicated by id, plus one
    /// deliberately **untrained** variant the review Lifts list and lift
    /// record screens need to show a diary mark and a "Counts towards" list
    /// with no simulator interaction (it-diaries-polish): the sample trains
    /// "Bulgarian Split Squat (Dumbbell)" (sample-2), one of only two lifts
    /// that currently count towards the still-open "four different
    /// single-arm or single-leg lifts" task (`dumbbell.medium.four-one-side`,
    /// movement `unilateral`, count 4) — never a barbell split squat. This
    /// untrained "Bulgarian Split Squat (Barbell)" shares that trained
    /// lift's row (same base name, so `LiftMovement.parse` groups them) and
    /// still matches `unilateral`'s "split squat" substring, so the row
    /// marks even though this specific variant has never been trained.
    static func libraryTemplates(now: Date) -> [DiaryLibraryTemplate] {
        var seen = Set<String>()
        var templates: [DiaryLibraryTemplate] = []
        withSampleLifts { _, _, _, title, type, primary, _, _, _, _ in
            let id = "sample-\(title)"
            guard seen.insert(id).inserted else { return }
            templates.append(DiaryLibraryTemplate(id: id, title: title, type: type, primaryMuscleGroup: primary, isCustom: false))
        }
        templates.append(DiaryLibraryTemplate(
            id: "sample-Bulgarian Split Squat (Barbell)", title: "Bulgarian Split Squat (Barbell)", type: "weight_reps",
            primaryMuscleGroup: "quadriceps", isCustom: false))
        return templates
    }

    /// The lifting skill `DiaryLibraryTemplate.primaryMuscleGroup` maps to,
    /// review-sample-only (the server's own mapping,
    /// `MuscleGroupAttribution.skill(for:)`, lives in HevyKit, which
    /// `IronroadCore` cannot depend on) — every primary muscle group
    /// `withSampleLifts` actually uses.
    private static func liftingSkill(forPrimaryMuscleGroup group: String?) -> Skill? {
        switch group {
        case "chest": .chest
        case "quadriceps": .quads
        case "glutes", "lower_back": .glutes
        case "hamstrings": .hamstrings
        case "shoulders": .shoulders
        case "upper_back", "lats": .back
        case "abdominals", "full_body": .core
        default: nil
        }
    }

    public static func review(now: Date, catalogue: DiaryCatalogue = .builtIn) -> DiariesPayload {
        let day: TimeInterval = 86_400
        func at(_ daysAgo: Double) -> Date { now.addingTimeInterval(-daysAgo * day) }

        let sets = sampleSets(now: now)

        func outing(_ id: String, _ kind: DiaryOutingKind, _ daysAgo: Double, minutes: Double,
                    metres: Double? = nil, ascent: Double? = nil) -> DiaryOutingEvidence {
            DiaryOutingEvidence(id: id, source: .health, kind: kind,
                                startedAt: at(daysAgo).addingTimeInterval(-minutes * 60), endedAt: at(daysAgo),
                                durationSeconds: minutes * 60, distanceMetres: metres, ascentMetres: ascent)
        }
        let outings = [
            outing("sample-run-1", .running, 18, minutes: 27 + 40.0 / 60, metres: 5_100, ascent: 35),
            outing("sample-walk-1", .walking, 12, minutes: 125, metres: 10_400, ascent: 180),
            outing("sample-run-2", .running, 9, minutes: 41, metres: 7_200, ascent: 60),
            outing("sample-row-1", .rowing, 5, minutes: 8 + 10.0 / 60, metres: 2_000),
            outing("sample-yoga-1", .yoga, 16, minutes: 20),
            outing("sample-stretch-1", .stretching, 9, minutes: 15),
            outing("sample-yoga-2", .yoga, 2, minutes: 25)
        ]

        let evidence = DiaryEvidence(
            sets: sets, healthOutings: outings,
            bodyMass: { _ in BodyMassReading(kilograms: 80, measuredAt: nil, source: .configured) },
            now: now)

        // Judge once against the whole catalogue: whichever tiers this
        // evidence completes decide the claimed and claimable tiers below,
        // in catalogue order — never a fixed diary or task id, since this
        // sample runs against `DiaryCatalogue.builtIn` in the app and
        // against a small hand-built catalogue in `DiaryBookTests`.
        let firstPass = DiaryJudge.evaluate(evidence, tasks: catalogue.tasks, rules: .default)
        var completeTiers: [(diary: DiaryID, tier: DiaryTier)] = []
        for diary in catalogue.diaries {
            for tier in DiaryTier.allCases
            where DiaryBook.tierIsComplete(diary.id, tier, standings: firstPass, catalogue: catalogue) {
                completeTiers.append((diary.id, tier))
            }
        }
        let claimedTier = completeTiers.first
        let claimableTier = completeTiers.dropFirst().first
        let reserved = Set([claimedTier, claimableTier].compactMap { $0 }.map { DiaryBook.key($0.diary, $0.tier) })

        // A ticked task outside the two reserved tiers whose strike
        // actually unticks it, tried in catalogue order so the sample is
        // deterministic; none found simply means no struck task this build.
        // Judging only `[task]` per candidate is sufficient — a task's own
        // standing never depends on which other tasks are in the list — so
        // this never re-judges the whole catalogue just to test one.
        var strike: DiaryBook.Strike?
        for task in catalogue.tasks {
            guard !reserved.contains(DiaryBook.key(task.diary, task.tier)),
                  let completion = firstPass.first(where: { $0.taskID == task.id })?.completion
            else { continue }
            let candidate = DiaryBook.Strike(taskID: task.id, evidenceRef: completion.evidenceRef,
                                             evidenceSummary: completion.summary, struckAt: at(0.5))
            let restruck = DiaryJudge.evaluate(evidence, tasks: [task],
                                               strikes: DiaryBook.strikeMap([candidate]), rules: .default)
            if restruck.first?.completion == nil {
                strike = candidate
                break
            }
        }
        let strikes = strike.map { [$0] } ?? []

        let standings = DiaryJudge.evaluate(evidence, tasks: catalogue.tasks,
                                            strikes: DiaryBook.strikeMap(strikes), rules: .default)
        let done = standings.compactMap { standing in
            standing.completion.map { (standing.taskID, $0) }
        }.sorted { $0.1.occurredAt < $1.1.occurredAt }
        let unseen = Set(done.suffix(3).map(\.0))
        let noticeStates = done.map { taskID, completion in
            DiaryBook.NoticeState(taskID: taskID, evidenceRef: completion.evidenceRef, linkedRefs: completion.linkedRefs,
                                  noticedAt: completion.occurredAt,
                                  seenAt: unseen.contains(taskID) ? nil : completion.occurredAt)
        }
        // Claimed at or after the tier's own latest completion — never
        // before, whatever day offsets the evidence above happens to use.
        let claims: [DiaryBook.StoredClaim] = claimedTier.map { tier in
            let tierTaskIDs = Set(catalogue.tasks(in: tier.diary, tier: tier.tier).map(\.id))
            let latestCompletion = firstPass
                .filter { tierTaskIDs.contains($0.taskID) }
                .compactMap { $0.completion?.occurredAt }
                .max() ?? now
            return [DiaryBook.StoredClaim(diary: tier.diary, tier: tier.tier, claimedAt: latestCompletion)]
        } ?? []

        return DiaryBook.payload(
            catalogue: catalogue, catalogueVersion: 0, standings: standings, strikes: strikes,
            noticeStates: noticeStates, claims: claims, evidenceSince: at(20),
            library: libraryTemplates(now: now))
    }

    /// Every lifting skill's lifts payload, built from exactly the sets
    /// `review(now:)` judges plus the library `libraryTemplates(now:)`
    /// defines (the same real `LiftRecords` aggregator the server uses) —
    /// for `PhoneLogLiftsReviewScreen` (`--ironroad-diaries-review-lifts`),
    /// so the Lifts list and a lift's "Counts towards" screenshot need no
    /// simulator interaction either.
    public static func reviewLifts(now: Date) -> [SkillLiftsPayload] {
        let sets = sampleSets(now: now)
        let observations = sets.map { set in
            LiftObservation(
                workoutID: set.workoutID, endedAt: set.occurredAt, exerciseIndex: set.exerciseIndex,
                setIndex: set.setIndex, templateID: set.templateID, exerciseTitle: set.title, setType: set.setType,
                weightKilograms: set.weightKilograms, repetitions: set.repetitions)
        }
        let templates = libraryTemplates(now: now).map { library in
            LiftTemplate(id: library.id, title: library.title, type: library.type,
                        skill: liftingSkill(forPrimaryMuscleGroup: library.primaryMuscleGroup))
        }
        let history = LiftHistoryStatusPayload(state: .complete, workoutsCounted: 0, countedFrom: nil)
        return Skill.lifting.map { skill in
            LiftRecords.skillLifts(skill: skill, templates: templates, observations: observations, history: history)
        }
    }
}
