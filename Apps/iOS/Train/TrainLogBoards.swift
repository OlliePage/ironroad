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
        default: false
        }
    }

    /// What is left once Push A has taken its 18.
    var energy: Int { self == .logRow || self == .logDetail ? 82 : 100 }

    /// The three that Push A earned are in the purse.
    var coins: Int64 { self == .logRow || self == .logDetail ? 15 : 12 }

    /// What is open there, as `--ironroad-open=` would name it.
    var logWords: [String]? {
        switch self {
        case .logRow, .logRowWaiting: ["log", "plain"]
        case .logDetail: ["log", "plain", "workout", "0"]
        case .shrunkOnLog: ["log", "plain", "workout", "2", "exercise", "0"]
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
            recoveryEnergyDebit: detail.recoveryEnergyDebit, recoveryEnergyXP: detail.recoveryEnergyXP, badge: detail.badge)
        row.hasNewBest = detail.newBests?.isEmpty == false
        return row
    }

    /// Ended at a time in London in December, which is Greenwich's.
    private static func ended(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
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

    static let pushA: WorkoutDetailPayload = {
        var detail = workout(
            "ironroad-push-a", "Push A", .ironroad, ended: ended(12, 18, 32), minutes: 52,
            xp: [.init(skill: .chest, xp: 4_078), .init(skill: .shoulders, xp: 3_217), .init(skill: .triceps, xp: 5_155)],
            exercises: exercises([
                ("79D0BB3A", "Bench Press", [(80, 9, 1), (80, 8, 1), (80, 8, 1), (80, 8, 1)], [.chest: 2_500, .shoulders: 700, .triceps: 1_700]),
                ("07B38369", "Incline Press", three(28, 10), [.chest: 1_578, .shoulders: 517, .triceps: 455]),
                ("7B8D84E8", "Overhead Press", three(45, 8), [.shoulders: 1_200, .triceps: 1_000]),
                ("422B08F1", "Lateral Raise", three(10, 15), [.shoulders: 800]),
                ("94B7239B", "Rope Pushdown", three(27.5, 12), [.triceps: 2_000]),
            ]), energy: (18, 11))
        detail.newBests = [.init(key: "movement:bench press", name: "Bench Press", skill: .chest, templateID: "79D0BB3A",
                                  exerciseIndex: 0, setIndex: 0, weightKilograms: 80, repetitions: 9,
                                  previousEstimatedOneRepMaxKilograms: 101.3, estimatedOneRepMaxKilograms: 104)]
        return detail
    }()

    static let swim = workout("activity-health-swim", "Swimming", .health, ended: ended(11, 12, 46), minutes: 28,
                              xp: [.init(skill: .endurance, xp: 6_240)])

    static let run = workout("activity-health-run", "Run, 6 km", .ironroad, ended: ended(10, 7, 21), minutes: 33,
                             xp: [.init(skill: .endurance, xp: 15_702)]
                                 + [Skill.conditioning, .calves, .quads, .hamstrings].map { .init(skill: $0, xp: 5_181) })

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
