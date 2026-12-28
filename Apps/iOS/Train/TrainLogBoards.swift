#if DEBUG
import Foundation
import IronroadCore

/// The Log behind the boards that show it, with the figures they are drawn with.
extension TrainFixture.Board {
    /// The workouts in the Log, the newest first.
    var log: [WorkoutDetailPayload]? {
        switch self {
        case .logRow, .logDetail: [TrainLogBoards.pushA, TrainLogBoards.swim, TrainLogBoards.pullB]
        case .logRowWaiting: [TrainLogBoards.swim, TrainLogBoards.pullB]
        case .medalLog, .medalPage: TrainLogBoards.medals
        case .choice: [TrainLogBoards.pushA, TrainLogBoards.swim(named: "Swim, 1.2 km"), TrainLogBoards.run, TrainLogBoards.pullB]
        // The board's Home has read its Log and found it empty.
        case .shrunkOnHome: []
        case .shrunkOnLog: [TrainLogBoards.swim, TrainLogBoards.run, TrainLogBoards.pullB]
        default: nil
        }
    }

    /// Finish has been pressed.
    var isFinish: Bool {
        switch self {
        case .save, .finishEmpty, .finishDiscard, .finishNoSignal, .finishWaiting, .finishTwice, .padFinish, .padFinishDiscard,
             .padFinishNoSignal, .padFinishTwice: true
        default: isPaid
        }
    }

    /// Saved, and its result is here.
    var isPaid: Bool {
        [.rush, .rushUp, .finish, .rushDone, .rushDoneTwoBests, .rushDoneRecords, .rushDonePlain, .rushNine,
         .padRush, .padRushUp, .padRushDone, .padRushDoneRecords, .padRushNarrow, .petUp, .petDone, .padPetDone].contains(self)
    }

    /// What the server paid, where the finish shows it.
    var result: PhoneClaimedResult? {
        switch self {
        case .rushNine: .init(outcome: TrainLogBoards.fullBodyResult, pours: true)
        case .rushDonePlain: .init(outcome: TrainLogBoards.pushAResult(hasChest: false), pours: true)
        case .petUp, .petDone, .padPetDone: .init(outcome: TrainLogBoards.pushAResult(hasChest: true, pets: [.chest]), pours: true)
        default: isPaid ? .init(outcome: TrainLogBoards.pushAResult(hasChest: true), pours: true) : nil
        }
    }

    /// The workout of that result, as the Log has it.
    var collected: WorkoutDetailPayload? {
        switch self {
        case .rushNine: TrainLogBoards.fullBody
        case .rushDone, .petUp, .petDone: TrainLogBoards.pushA(bench: "Bench Press (Barbell)", bests: 1)
        case .rushDoneTwoBests: TrainLogBoards.pushA(bests: 2)
        case .rushDoneRecords, .padRushDoneRecords: TrainLogBoards.pushARecords
        case .rushDonePlain: TrainLogBoards.pushA(bests: 0)
        default: TrainLogBoards.pushA
        }
    }

    /// What is left once Push A has taken its 18.
    var energy: Int { [.logRow, .logDetail, .medalLog, .medalPage].contains(self) ? 82 : 100 }

    /// The three that Push A earned are in the purse.
    var coins: Int64 { [.logRow, .logDetail, .medalLog, .medalPage, .padRushDone, .padRushDoneRecords, .padRushNarrow, .padPetDone].contains(self) ? 15 : 12 }

    /// What is open there, as `--ironroad-open=` would name it.
    var logWords: [String]? {
        switch self {
        case .logRow, .logRowWaiting, .medalLog: ["log", "plain"]
        case .medalPage: ["log", "plain", "workout", "0"]
        case .logDetail: ["log", "plain", "workout", "0"]
        case .shrunkOnLog: ["log", "plain", "workout", "2", "exercise", "0"]
        case .choice: ["settings", "cardio", "sample"]
        // Sleep has no page of its own on an iPhone, so the list itself is open.
        case .heartSwitchOff, .heartSwitchOn, .heartSwitchRefused: ["settings", "sleep", "sample"]
        case .liftPage, .liftPageOnce: ["log", "lifts"]
        case .padLiftPage: ["log", "lifts", "0"]
        default: nil
        }
    }
}

enum TrainLogBoards {
    private typealias Lift = (id: String, title: String, sets: [(Double, Int, Double)], xp: KeyValuePairs<Skill, Double>)

    static func summary(_ detail: WorkoutDetailPayload) -> WorkoutSummaryPayload {
        var row = WorkoutSummaryPayload(
            id: detail.id, title: detail.title, startedAt: detail.startedAt, endedAt: detail.endedAt,
            exerciseCount: detail.exercises.count, attributions: detail.attributions, detailsAvailable: detail.detailsAvailable,
            recoveryEnergyDebit: detail.recoveryEnergyDebit, recoveryEnergyXP: detail.recoveryEnergyXP, badge: detail.badge,
            pictureTemplateID: detail.exercises.first?.templateID ?? pictures[detail.id])
        row.hasNewBest = detail.newBests?.isEmpty == false
        row.medal = detail.medals?.first
        return row
    }

    /// Ended at a time in London in December, which is Greenwich's.
    static func ended(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        // Midnight as 1 December 2026 begins.
        Date(timeIntervalSince1970: 1_796_083_200 + Double((day - 1) * 86_400 + hour * 3_600 + minute * 60))
    }

    private static func workout(_ id: String, _ title: String, _ badge: LogBadge, ended: Date, minutes: Double,
                                xp: [WorkoutXPAttributionPayload], exercises: [WorkoutExercisePayload] = [],
                                energy: (cost: Int, tenths: Int)? = nil) -> WorkoutDetailPayload {
        let start = ended.addingTimeInterval(-minutes * 60)
        let total = xp.reduce(0) { $0 + $1.xp }
        return WorkoutDetailPayload(
            id: id, title: title, startedAt: start, endedAt: ended, attributions: xp, exercises: exercises,
            detailsAvailable: !exercises.isEmpty, detailMessage: nil,
            recoveryEnergyDebit: energy.map {
                .init(workoutID: id, startedAt: start, occurredAt: ended, title: title, cost: $0.cost, formulaVersion: 1)
            },
            recoveryEnergyXP: energy.map {
                .init(status: .applied, preWorkoutBalance: $0.tenths > 10 ? 100 : 70, tier: $0.tenths > 10 ? .freshLegs : .normal,
                      multiplier: .init(numerator: $0.tenths, denominator: 10), formulaVersion: 1,
                      baseXP: total * 10 / Double($0.tenths), awardedXP: total)
            },
            badge: badge.rawValue)
    }

    /// Each set has its kilograms, its repetitions and its part of the lift's XP.
    private static func exercises(_ lifts: [Lift]) -> [WorkoutExercisePayload] {
        lifts.enumerated().map { index, lift in
            WorkoutExercisePayload(index: index, title: lift.title, templateID: lift.id, sets: lift.sets.enumerated().map { number, set in
                WorkoutSetPayload(
                    index: number, type: "normal", weightKilograms: set.0, repetitions: Double(set.1), distanceMetres: nil,
                    durationSeconds: nil, rpe: nil,
                    attributions: lift.xp.map { .init(skill: $0.key, xp: $0.value * set.2 / lift.sets.reduce(0) { $0 + $1.2 }) },
                    isScored: true, message: nil)
            }, isWeightAndReps: true)
        }
    }

    private static func three(_ kilograms: Double, _ repetitions: Int) -> [(Double, Int, Double)] {
        Array(repeating: (kilograms, repetitions, 1), count: 3)
    }

    /// Push A before it has been sent, which its row is all there is to see of.
    static let waiting: UnsentWorkout = {
        let end = ended(12, 18, 32)
        return UnsentWorkout(id: UUID().uuidString.lowercased(), body: Data("{}".utf8), title: "Push A", startedAt: end.addingTimeInterval(-52 * 60),
                             endedAt: end, setCount: 16, previewXP: 12_450)
    }()

    static let pushA = pushA(bests: 1)

    /// The first set of the bench beat three of its records. The press went up in weight.
    static let pushARecords: WorkoutDetailPayload = {
        var detail = pushA(bench: "Bench Press (Barbell)", press: "Standing Overhead Press (Barbell)", bests: 1)
        func record(_ kind: LiftRecordKind, _ lift: (name: String, skill: Skill, id: String, index: Int), _ set: (Double, Double),
                    _ figure: Double, over previous: Double) -> WorkoutRecordPayload {
            .init(kind: kind.rawValue, key: "movement:\(lift.name)", name: lift.name, skill: lift.skill, templateID: lift.id, exerciseIndex: lift.index,
                  setIndex: 0, weightKilograms: set.0, repetitions: set.1, figure: figure, previousFigure: previous)
        }
        let bench = (name: "Bench Press", skill: Skill.chest, id: "79D0BB3A", index: 0)
        detail.records = [record(.oneRepMax, bench, (80, 9), 104, over: 101.3), record(.mostReps, bench, (80, 9), 9, over: 8),
                          record(.biggestSet, bench, (80, 9), 720, over: 640),
                          record(.heaviestWeight, (name: "Overhead Press", skill: .shoulders, id: "7B8D84E8", index: 2), (45, 8), 45, over: 42.5)]
        return detail
    }()

    static func pushA(bench: String = "Bench Press", press: String = "Overhead Press", bests: Int,
                      _ badge: LogBadge = .ironroad, ended end: Date = ended(12, 18, 32)) -> WorkoutDetailPayload {
        var detail = workout(
            "ironroad-push-a", "Push A", badge, ended: end, minutes: 52,
            xp: [.init(skill: .chest, xp: 4_078), .init(skill: .shoulders, xp: 3_217), .init(skill: .triceps, xp: 5_155)],
            exercises: exercises([
                ("79D0BB3A", bench, [(80, 9, 1), (80, 8, 1), (80, 8, 1), (80, 8, 1)], [.chest: 2_500, .shoulders: 700, .triceps: 1_700]),
                ("07B38369", "Incline Press", three(28, 10), [.chest: 1_578, .shoulders: 517, .triceps: 455]),
                ("7B8D84E8", press, three(45, 8), [.shoulders: 1_200, .triceps: 1_000]),
                ("422B08F1", "Lateral Raise", three(10, 15), [.shoulders: 800]),
                ("94B7239B", "Rope Pushdown", three(27.5, 12), [.triceps: 2_000]),
            ]), energy: (18, 11))
        detail.newBests = [.init(key: "movement:bench press", name: "Bench Press", skill: .chest, templateID: "79D0BB3A",
                                  exerciseIndex: 0, setIndex: 0, weightKilograms: 80, repetitions: 9,
                                  previousEstimatedOneRepMaxKilograms: 101.3, estimatedOneRepMaxKilograms: 104),
                            .init(key: "movement:rope pushdown", name: "Rope Pushdown", skill: .triceps, templateID: "94B7239B",
                                  exerciseIndex: 4, setIndex: 0, weightKilograms: 27.5, repetitions: 12,
                                  previousEstimatedOneRepMaxKilograms: 37, estimatedOneRepMaxKilograms: 38.5)].prefix(bests).map { $0 }
        return detail
    }

    // MARK: - What the finish is paid

    /// Each skill's XP from this workout and what it came to: a level, and how far through it.
    /// `carried`: XP left over from the last forge. Nil is a result with no receipt.
    static func result(_ title: String, hasChest: Bool, _ awards: [(skill: Skill, xp: Double, after: Double)], carried: Double? = 0,
                       pets: [Skill] = [], levels: Int = 0) -> WorkoutOutcomePayload {
        let total = awards.reduce(0) { $0 + $1.xp }
        // In the server's order. The finish has its own.
        let paid = Skill.allCases.compactMap { skill in awards.first { $0.skill == skill } }.map { award in
            WorkoutOutcomeSkillAward(
                skill: award.skill, xpAwarded: award.xp, totalXPBefore: award.after - award.xp, totalXPAfter: award.after,
                levelBefore: LevelCurve.level(forXP: Int(award.after - award.xp)), levelAfter: LevelCurve.level(forXP: Int(award.after)))
        }
        return WorkoutOutcomePayload(
            id: "evt_0123456789abcdef0123456789abcdef", source: .hevy, sourceWorkoutID: "ironroad-push-a", workoutID: "ironroad-push-a",
            workoutTitle: title, occurredAt: TrainFixture.instant, finalizedAt: TrainFixture.instant,
            energyXP: .init(status: .applied, tier: .freshLegs, multiplierNumerator: 11, multiplierDenominator: 10), totalXP: total,
            totalLevelBefore: 600, totalLevelAfter: 600 + paid.reduce(0) { $0 + $1.levelAfter - $1.levelBefore }, skillAwards: paid,
            reward: hasChest ? .sealed(dropID: "ironroad-push-a", clueCasket: false) : nil,
            presentation: levels > 0
                ? .init(contentVersion: 1, category: .levelUp, categoryIdentifier: .levelUp, title: "\(levels) levels gained!", body: "XP earned.",
                        iconToken: .skill(.chest), actionIdentifier: .viewLevels, actionTitle: "View levels", route: .workoutOutcome)
                : .init(contentVersion: 1, category: .workoutSummary, categoryIdentifier: .workoutSummary, title: title, body: "XP earned.",
                                iconToken: .skill(.chest), actionIdentifier: .viewWorkout, actionTitle: "View workout", route: .workoutOutcome),
            seenAt: nil, kinetics: carried.flatMap { try? Kinetics.forge(xp: total, bankedUnits: Int64($0) * Kinetics.unitsPerXP) }, petWins: pets)
    }

    /// - Parameter levels: for a result outside TRAIN, which leads with them and has nothing left to forge.
    static func pushAResult(hasChest: Bool, pets: [Skill] = [], levels: Int = 0) -> WorkoutOutcomePayload {
        result("Push A", hasChest: hasChest, [(.chest, 4_078, 185_689), (.triceps, 5_155, 112_200), (.shoulders, 3_217, 158_818)],
               carried: levels > 0 ? nil : 0, pets: pets, levels: levels)
    }

    /// Squat, bench press, row, plank and a kilometre on the treadmill.
    static let fullBodyResult: WorkoutOutcomePayload = {
        let skills: [(Skill, Double, Int, Double)] = [
            (.quads, 2_980, 55, 0.37), (.glutes, 2_980, 53, 0.07), (.chest, 2_752, 56, 0.02), (.triceps, 2_488, 50, 0.77),
            (.shoulders, 2_076, 54, 0.43), (.back, 2_780, 56, 0.98), (.biceps, 860, 48, 0.71), (.forearms, 708, 46, 0.36), (.core, 1_440, 44, 0.60),
        ]
        return result("Full Body", hasChest: false, skills.map { skill, xp, level, part in
            let from = Double(LevelCurve.xp(forLevel: level)), to = Double(LevelCurve.xp(forLevel: level + 1))
            return (skill, xp, (from + (to - from) * part).rounded())
        })
    }()

    /// The treadmill is an award of its own, so its XP is not in the result.
    static let fullBody: WorkoutDetailPayload = {
        let end = TrainFixture.instant
        return WorkoutDetailPayload(
            id: "ironroad-full-body", title: "Full Body", startedAt: end.addingTimeInterval(-52 * 60), endedAt: end, attributions: [],
            exercises: exercises([("243710DE", "Treadmill", [(0, 1, 1)], [.endurance: 6_071])]), detailsAvailable: true, detailMessage: nil,
            activities: [ActivityReceiptPayload(
                activityID: "treadmill", activity: .running, title: "Treadmill", method: .performanceDistance, explanation: "",
                evidenceLabel: "Measured", speedFactor: nil, credited: [.init(skill: .endurance, xp: 6_071)], sources: [], sourcesLine: "",
                revisions: [], question: nil, settled: true, finds: [], hevyExerciseIndex: 0)],
            badge: LogBadge.ironroad.rawValue)
    }()

    /// What the server says of an entry with no exercises in it.
    private static let pictures = [swim.id: ActivityType.swimming, run.id: .running, "activity-health-medal": .running].compactMapValues(\.pictureTemplateID)

    static let swim = swim(named: "Swimming")

    static func swim(named title: String) -> WorkoutDetailPayload {
        workout("activity-health-swim", title, .health, ended: ended(11, 12, 46), minutes: 28,
                xp: [.init(skill: .endurance, xp: 6_240)])
    }

    static let run = workout("activity-health-run", "Run, 6 km", .ironroad, ended: ended(10, 7, 21), minutes: 33,
                             xp: [.init(skill: .endurance, xp: 15_702)]
                                 + [Skill.conditioning, .calves, .quads, .hamstrings].map { .init(skill: $0, xp: 5_181) })

    /// A run with a silver, a swim with a gold, and a lift with a new best.
    static let medals: [WorkoutDetailPayload] = {
        var run = workout("activity-health-medal", "Outdoor run", .ironroad, ended: ended(12, 7, 32), minutes: 33, xp: TrainLogBoards.run.attributions), swim = TrainLogBoards.swim
        run.medals = MedalClimbReview.win("silver")?.after.filter { $0.medal == .silver }
        swim.medals = [MedalHolder(medal: .gold, kind: .swimming, distance: 1_000, effort: MedalEffort(
            id: swim.id, workoutID: swim.id, startedAt: swim.endedAt, raceSeconds: 1_650, metres: 1_000))]
        return [run, swim, pushA(bests: 1, .hevy, ended: ended(8, 18, 14))]
    }()

    static let pullB = workout(
        "pull-b", "Pull B", .hevy, ended: ended(8, 18, 14), minutes: 42,
        xp: [.init(skill: .back, xp: 6_020), .init(skill: .biceps, xp: 3_188), .init(skill: .forearms, xp: 1_280),
             .init(skill: .shoulders, xp: 1_420)],
        exercises: exercises([
            ("55E6546F", "Bent Over Row (Barbell)", [(60, 10, 1_036), (65, 8, 1_048), (65, 8, 1_048), (65, 8, 1_048)],
             [.back: 2_508, .biceps: 836, .forearms: 418, .shoulders: 418]),
            ("6A6C31A5", "Lat Pulldown (Cable)", three(60, 10), [.back: 1_912, .biceps: 394, .shoulders: 540]),
            ("F1E57334", "Dumbbell Row", three(30, 10), [.back: 1_600, .biceps: 300, .shoulders: 462]),
            ("37FCC2BB", "Bicep Curl (Dumbbell)", three(14, 10), [.biceps: 900, .forearms: 430]),
            ("7E3BC8B6", "Hammer Curl (Dumbbell)", three(14, 9), [.biceps: 758, .forearms: 432]),
        ]), energy: (16, 10))
}
#endif
