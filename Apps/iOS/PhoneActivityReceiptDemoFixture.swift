#if DEBUG
import Foundation
import IronroadCore

/// `--ironroad-demo-activity-receipts` (wired like `--ironroad-demo-skills`,
/// combined with `--ironroad-ui-smoke`): drives the real Adventure Log
/// inside the full app shell without a server, for manual review and
/// `IronroadJourneyTests`. Two Hevy workouts: `Full body`,
/// whose fifth exercise is the 19 September row (performance distance,
/// Conditioning credited, settled, one find), and `Leg day`, whose row has a
/// pending "Same activity?" question. The 19 September row's credited XP is
/// computed from `ScoringVersion.v6.levelMultiplier` and the app's own
/// whole-XP formatter, never hard-coded, so this fixture and
/// a test's expectation cannot drift apart
/// (plan Task 3).
/// An `actor`, not a `@MainActor` class: `PhoneAdventureLogViewModel` and
/// `PhoneWorkoutDetailViewModel` capture its methods inside `@Sendable`
/// request closures, so the fixture itself must be `Sendable` — an actor is,
/// automatically, and its one mutable flag stays isolated to it.
actor PhoneActivityReceiptDemoFixture {
    static let fullBodyWorkoutID = "demo-activity-full-body"
    static let legDayWorkoutID = "demo-activity-leg-day"
    static let rowingExerciseIndex = 4
    static let conditioningLevel = 1
    static let conditioningBaseXP: Double = 700

    /// The 19 September row's whole credited Conditioning XP at the
    /// fixture's chosen level: base XP times v6's level multiplier `P`,
    /// rounded to the nearest whole XP the server would actually store and
    /// display.
    static var conditioningCreditedXP: Double {
        (conditioningBaseXP * ScoringVersion.v6.levelMultiplier(forLevel: conditioningLevel)).rounded()
    }

    static let rowingActivityID =
        "activity-\(ActivityAwards.hevyRecordID(workoutID: fullBodyWorkoutID, exerciseIndex: rowingExerciseIndex))"
    static let legDayActivityID =
        "activity-\(ActivityAwards.hevyRecordID(workoutID: legDayWorkoutID, exerciseIndex: 0))"
    static let legDayQuestionRecordID = "health-demo-leg-day-a"
    /// No Hevy record at all: its own Adventure Log entry, not folded into
    /// any workout (owner decision 6).
    static let healthOnlyRecordID = "health-demo-morning-walk"
    static let healthOnlyActivityID = ActivityAwards.activityID(foundingRecordID: healthOnlyRecordID)

    private static let endedAt = Date(timeIntervalSince1970: 1_789_776_000)

    /// With `--ironroad-energy-debt-review`, Full body carries a rules-v2
    /// effort cost: 48,230 XP before bonuses against a 50,000 median is 106.
    static let energyDebtReview = ProcessInfo.processInfo.arguments.contains("--ironroad-energy-debt-review")
    /// With `--ironroad-skill-sources-review`, Full body also carries a
    /// muscle-memory bonus and a rowing activity no exercise owns, both on
    /// Back, so its skill page shows every kind of source line.
    static let skillSourcesReview = ProcessInfo.processInfo.arguments.contains("--ironroad-skill-sources-review")
    /// With `--ironroad-new-best-review`, Full body's Deadlift set a new best.
    static let newBestReview = ProcessInfo.processInfo.arguments.contains("--ironroad-new-best-review")
    private static let deadliftTemplateID = "C6272009"
    private static let deadliftBest = WorkoutNewBestPayload(
        key: "movement:deadlift", name: "Deadlift", skill: .glutes, templateID: deadliftTemplateID,
        exerciseIndex: 2, setIndex: 0, weightKilograms: 100, repetitions: 5,
        previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)
    static let effortDebit = RecoveryEnergyCalculator.workoutDebit(
        workoutID: fullBodyWorkoutID, title: "Full body", startedAt: endedAt.addingTimeInterval(-3_600),
        endedAt: endedAt, effortXP: 48_230, referenceEfforts: [50_000, 50_000, 50_000], rules: .v2)

    /// Mutated once "Separate" or "Same" is tapped, so the next detail read
    /// shows the question resolved — the same shape a real answer-then-
    /// refresh round trip produces.
    private(set) var legDayQuestionAnswered = false

    var workoutList: WorkoutListPayload {
        if let log = TrainFixture.board?.log { return WorkoutListPayload(workouts: log.map(TrainLogBoards.summary)) }
        var fullBody = WorkoutSummaryPayload(
            id: Self.fullBodyWorkoutID, title: "Full body",
            startedAt: Self.endedAt.addingTimeInterval(-3_600), endedAt: Self.endedAt,
            exerciseCount: Self.fullBodyExercises.count,
            attributions: Self.listAttributions(Self.fullBodyExercises, receipts: [rowingReceipt]),
            detailsAvailable: true,
            recoveryEnergyDebit: Self.energyDebtReview ? Self.effortDebit : nil
        )
        fullBody.hasNewBest = Self.newBestReview
        return WorkoutListPayload(workouts: [
            fullBody,
            WorkoutSummaryPayload(
                id: Self.legDayWorkoutID, title: "Leg day",
                startedAt: Self.endedAt.addingTimeInterval(-90_000),
                endedAt: Self.endedAt.addingTimeInterval(-86_400),
                exerciseCount: Self.legDayExercises.count,
                attributions: Self.listAttributions(Self.legDayExercises, receipts: [legDayReceipt]),
                detailsAvailable: true
            ),
            // A Health-only activity: no Hevy record, so its own entry
            // (owner decision 6) — the same shape a derived award's summary
            // takes (`detailsAvailable == false`, no exercises).
            WorkoutSummaryPayload(
                id: Self.healthOnlyActivityID, title: ActivityDisplayCopy.title(for: .walking),
                startedAt: Self.healthOnlyRecord.windowStart,
                endedAt: Self.healthOnlyRecord.windowEnd,
                exerciseCount: 0,
                attributions: Self.healthOnlyReceipt.credited,
                detailsAvailable: false,
                bonusAttributions: Self.healthOnlyMuscleMemory
            )
        ])
    }

    /// A workout's own `attributions` are one row per skill (`ReadPayloadValidation.workouts`
    /// refuses a repeated skill id), not the raw per-set rows an exercise
    /// carries — the same aggregation `SQLiteWorkoutHistoryStore` does for a
    /// real workout.
    private static func aggregatedAttributions(_ exercises: [WorkoutExercisePayload]) -> [WorkoutXPAttributionPayload] {
        var totals: [String: Double] = [:]
        for exercise in exercises {
            for attribution in exercise.attributions {
                totals[attribution.skill, default: 0] += attribution.xp
            }
        }
        return totals.sorted { $0.key < $1.key }.compactMap { skill, xp in
            guard let known = Skill(rawValue: skill) else { return nil }
            return WorkoutXPAttributionPayload(skill: known, xp: xp)
        }
    }

    /// What the server's list read does (`readHevyWorkoutActivityCredit`): a
    /// summary's attributions already include its activities' credited XP.
    private static func listAttributions(
        _ exercises: [WorkoutExercisePayload], receipts: [ActivityReceiptPayload]
    ) -> [WorkoutXPAttributionPayload] {
        var totals: [String: Double] = [:]
        for attribution in aggregatedAttributions(exercises) + receipts.flatMap(\.credited) {
            totals[attribution.skill, default: 0] += attribution.xp
        }
        return totals.sorted { $0.key < $1.key }.compactMap { skill, xp in
            Skill(rawValue: skill).map { WorkoutXPAttributionPayload(skill: $0, xp: xp) }
        }
    }

    func detail(for workoutID: String) throws -> WorkoutDetailPayload {
        if let workout = TrainFixture.board?.log?.first(where: { $0.id == workoutID }) { return workout }
        switch workoutID {
        case Self.fullBodyWorkoutID: return fullBodyDetail
        case Self.legDayWorkoutID: return legDayDetail
        case Self.healthOnlyActivityID: return healthOnlyDetail
        default: throw SkillsAPIError.server(status: 404)
        }
    }

    func answer(recordID: String, answer: ActivityAnswer) -> ActivityAnswerReceiptPayload {
        if recordID == Self.legDayQuestionRecordID { legDayQuestionAnswered = true }
        return ActivityAnswerReceiptPayload(
            recordID: recordID, answer: answer, activityIDs: [Self.legDayActivityID], duplicate: false
        )
    }

    private var fullBodyDetail: WorkoutDetailPayload {
        var detail = WorkoutDetailPayload(
            id: Self.fullBodyWorkoutID, title: "Full body",
            startedAt: Self.endedAt.addingTimeInterval(-3_600), endedAt: Self.endedAt,
            attributions: Self.aggregatedAttributions(Self.fullBodyExercises),
            exercises: Self.fullBodyExercises,
            detailsAvailable: true, detailMessage: nil,
            activities: Self.skillSourcesReview ? [rowingReceipt, unownedRowingReceipt] : [rowingReceipt],
            bonusAttributions: Self.skillSourcesReview ? [WorkoutXPAttributionPayload(skill: .back, xp: 20)] : nil
        )
        if Self.newBestReview { detail.newBests = [Self.deadliftBest] }
        detail.resultID = TrainLogBoards.fullBodyResult.id
        return detail
    }

    private var legDayDetail: WorkoutDetailPayload {
        WorkoutDetailPayload(
            id: Self.legDayWorkoutID, title: "Leg day",
            startedAt: Self.endedAt.addingTimeInterval(-90_000),
            endedAt: Self.endedAt.addingTimeInterval(-86_400),
            attributions: Self.aggregatedAttributions(Self.legDayExercises),
            exercises: Self.legDayExercises,
            detailsAvailable: true, detailMessage: nil,
            activities: [legDayReceipt]
        )
    }

    /// A Health-only activity's own detail (owner decision 6): no exercise
    /// trace at all — `activity` is the whole body of the screen.
    private var healthOnlyDetail: WorkoutDetailPayload {
        WorkoutDetailPayload(
            id: Self.healthOnlyActivityID, title: ActivityDisplayCopy.title(for: .walking),
            startedAt: Self.healthOnlyRecord.windowStart,
            endedAt: Self.healthOnlyRecord.windowEnd,
            attributions: Self.healthOnlyReceipt.credited,
            exercises: [], detailsAvailable: false, detailMessage: nil,
            activity: Self.healthOnlyReceipt,
            bonusAttributions: Self.healthOnlyMuscleMemory
        )
    }

    private static let fullBodyExercises: [WorkoutExercisePayload] = [
        WorkoutExercisePayload(index: 0, title: "Bench Press", templateID: nil, sets: [
            WorkoutSetPayload(index: 0, type: "normal", weightKilograms: 60, repetitions: 8,
                distanceMetres: nil, durationSeconds: nil, rpe: 7,
                attributions: [WorkoutXPAttributionPayload(skill: .chest, xp: 83)], isScored: true, message: nil)
        ]),
        WorkoutExercisePayload(index: 1, title: "Back Squat", templateID: nil, sets: [
            WorkoutSetPayload(index: 0, type: "normal", weightKilograms: 80, repetitions: 6,
                distanceMetres: nil, durationSeconds: nil, rpe: 8,
                attributions: [WorkoutXPAttributionPayload(skill: .quads, xp: 96)], isScored: true, message: nil)
        ]),
        WorkoutExercisePayload(index: 2, title: "Deadlift", templateID: newBestReview ? deadliftTemplateID : nil, sets: [
            WorkoutSetPayload(index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
                distanceMetres: nil, durationSeconds: nil, rpe: 8,
                attributions: [WorkoutXPAttributionPayload(skill: .back, xp: 112)], isScored: true, message: nil)
        ]),
        WorkoutExercisePayload(index: 3, title: "Pull-up", templateID: nil, sets: [
            WorkoutSetPayload(index: 0, type: "normal", weightKilograms: nil, repetitions: 10,
                distanceMetres: nil, durationSeconds: nil, rpe: 7,
                attributions: [WorkoutXPAttributionPayload(skill: .back, xp: 44)], isScored: true, message: nil)
        ]),
        // The 19 September row: a Hevy exercise with no logged sets of its
        // own — its XP lives entirely on the activity receipt beneath it
        // (owner decision 6), not on this exercise's attributions.
        WorkoutExercisePayload(index: rowingExerciseIndex, title: "Rowing", templateID: nil, sets: [
            WorkoutSetPayload(index: 0, type: "cardio", weightKilograms: nil, repetitions: nil,
                distanceMetres: 1_000, durationSeconds: 300, rpe: nil,
                attributions: [], isScored: false, message: nil)
        ])
    ]

    private static let legDayExercises: [WorkoutExercisePayload] = [
        WorkoutExercisePayload(index: 0, title: "Assault Bike", templateID: nil, sets: [
            WorkoutSetPayload(index: 0, type: "cardio", weightKilograms: nil, repetitions: nil,
                distanceMetres: nil, durationSeconds: 600, rpe: nil,
                attributions: [], isScored: false, message: nil)
        ])
    ]

    private var rowingReceipt: ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: Self.rowingActivityID, activity: .rowing,
            title: ActivityDisplayCopy.title(for: .rowing),
            method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance),
            speedFactor: 1.02,
            credited: [WorkoutXPAttributionPayload(skill: .conditioning, xp: Self.conditioningCreditedXP)],
            sources: [ActivitySourcePayload(source: .hevy, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHevy.message,
            revisions: [ActivityRevisionPayload(revision: 1, cause: .initial, reason: nil, recordedAt: Self.endedAt)],
            question: nil,
            settled: true,
            finds: [SessionDropItemPayload(itemID: "fragment_iron_frame", quantity: 1)],
            hevyExerciseIndex: Self.rowingExerciseIndex
        )
    }

    /// A rowing session on Back that no Full body exercise owns (review only).
    private var unownedRowingReceipt: ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: "demo-unowned-rowing", activity: .rowing,
            title: ActivityDisplayCopy.title(for: .rowing),
            method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance),
            speedFactor: 1.0,
            credited: [WorkoutXPAttributionPayload(skill: .back, xp: 10)],
            sources: [ActivitySourcePayload(source: .hevy, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHevy.message,
            revisions: [ActivityRevisionPayload(revision: 1, cause: .initial, reason: nil, recordedAt: Self.endedAt)],
            question: nil,
            settled: true,
            finds: [],
            hevyExerciseIndex: nil
        )
    }

    /// 2.8 km in 2,000 seconds. Scored below by the app's own rules, so the
    /// receipt's facts, its tiles and the sum behind them always agree.
    private static let healthOnlyRecord = ActivityRecord(
        recordID: healthOnlyRecordID, source: .health, sourceWorkoutID: "demo-morning-walk", activity: .walking,
        windowStart: endedAt.addingTimeInterval(-200_000), windowEnd: endedAt.addingTimeInterval(-198_000),
        windowIsExact: true, occurredAt: endedAt.addingTimeInterval(-198_000), activeSeconds: 2_000,
        elapsedSeconds: 2_000, distanceMetres: 2_800, averageWatts: nil, heartRateBaseXP: nil
    )
    private static let healthOnlyMuscleMemory = [WorkoutXPAttributionPayload(skill: .endurance, xp: 40)]

    private static let healthOnlyReceipt: ActivityReceiptPayload = {
        let score = try? ActivityScoring.score(healthOnlyRecord.evidence(), version: .current)
        let base = score?.skillShares ?? [:]
        let earned = base.mapValues { $0 * ScoringVersion.current.levelMultiplier(forLevel: 12) }
        return ActivityReceiptPayload(
            activityID: healthOnlyActivityID, activity: .walking,
            title: ActivityDisplayCopy.title(for: .walking),
            method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance),
            speedFactor: score?.speedFactor,
            credited: Skill.allCases.compactMap { skill in earned[skill].map { .init(skill: skill, xp: $0) } },
            sources: [ActivitySourcePayload(source: .health, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHealth.message,
            revisions: [ActivityRevisionPayload(
                revision: 1, cause: .initial, reason: nil,
                recordedAt: healthOnlyRecord.windowEnd
            )],
            question: nil,
            settled: true,
            finds: [SessionDropItemPayload(itemID: "fragment_moor_palette", quantity: 1)],
            findsSealed: true,
            measurements: ActivityMeasurementsPayload(record: healthOnlyRecord),
            basis: .workingOut(
                record: healthOnlyRecord, method: .performanceDistance, rules: .current, grading: .current,
                baseXP: base, earned: earned, muscleMemory: [.endurance: healthOnlyMuscleMemory[0].xp],
                weekendMultiplier: 1, energyMultiplier: 1)
        )
    }()

    private var legDayReceipt: ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: Self.legDayActivityID, activity: .cycling,
            title: ActivityDisplayCopy.title(for: .cycling),
            method: .durationEstimate,
            explanation: ActivityScoreCopy.estimatedFromDuration.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .durationEstimate),
            speedFactor: nil,
            credited: [WorkoutXPAttributionPayload(skill: .conditioning, xp: 140)],
            sources: [
                ActivitySourcePayload(source: .hevy, state: .founding, isPaying: true),
                ActivitySourcePayload(source: .health, state: .pending, isPaying: false)
            ],
            sourcesLine: ActivityReceiptCopy.recordedInHevy.message,
            revisions: [ActivityRevisionPayload(
                revision: 1, cause: .initial, reason: nil,
                recordedAt: Self.endedAt.addingTimeInterval(-86_400)
            )],
            question: legDayQuestionAnswered ? nil : ActivityQuestionPayload(
                recordID: Self.legDayQuestionRecordID, source: .health,
                prompt: ActivityReceiptCopy.questionPrompt.message,
                detail: ActivityReceiptCopy.questionDetail.message,
                sameLabel: ActivityReceiptCopy.answerSame.message,
                separateLabel: ActivityReceiptCopy.answerSeparate.message
            ),
            settled: false,
            finds: [],
            hevyExerciseIndex: 0
        )
    }
}
#endif
