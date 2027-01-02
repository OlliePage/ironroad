#if DEBUG
import Foundation
import IronroadCore

/// The workouts on the boards (`TrainFixture`). Only what a set weighs and what
/// each lift is measured against is written here: every XP figure is worked out
/// by the app's own scorer, as it is for a player.
enum TrainBoards {
    // MARK: - The exercises

    struct Lift {
        let id: String, name: String
        var mark: String?
        var kind = LiftEntryKind.weighted
        /// Where its sets are of a distance.
        var activity = ActivityType.running
        /// What its sets are measured against. Nil for one never done before.
        var best: Double?
        /// Its best one-rep max, where that is not `best`.
        var record: Double?
        var shares: [(skill: Skill, share: Double)] = []
        var targets: [LoggedSet]
        /// Last time's sets, where they were not the targets.
        var last: [LoggedSet]?
        /// What the server says of its past, for a rest to tell.
        var history: [LiftHistoryFact]?
        var superset: Int?
        /// Without them no set of it is a record.
        var hasMarks = true
        var rest = 150
        var note: String?
    }

    static func sets(_ count: Int, _ kilograms: Double?, _ repetitions: Int, kind: String = "normal") -> [LoggedSet] {
        Array(repeating: LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions), count: count)
    }

    private static func press(_ chest: Double, _ triceps: Double, _ shoulders: Double) -> [(skill: Skill, share: Double)] {
        [(.chest, chest), (.triceps, triceps), (.shoulders, shoulders)]
    }

    private static let bench = bench(1)
    /// `scale` is for `PadPlan`, whose figures are a little different from the other boards'.
    private static func bench(_ scale: Double) -> Lift {
        let warmUps = sets(1, 40, 10, kind: "warmup") + sets(1, 60, 5, kind: "warmup")
        return Lift(id: "79D0BB3A", name: "Bench Press", mark: "BB", best: 101.34, shares: press(1.00023 * scale, 0.98558 * scale, 0.35733 * scale),
                    targets: warmUps + sets(4, 80, 8), last: warmUps + sets(3, 80, 8) + sets(1, 80, 7))
    }
    private static func incline(_ scale: Double = 1) -> Lift {
        Lift(id: "07B38369", name: "Incline Press", mark: "DB", best: 38.5,
             shares: press(0.79328 * scale, 0.78166 * scale, 0.28340 * scale), targets: sets(3, 28, 10))
    }
    /// For the rest before an exercise that no picture has been drawn for.
    private static let noPictureID = "no-picture"
    private static func noted(_ lift: Lift) -> Lift {
        var lift = lift
        lift.note = "Elbows in. Slow on the way down."
        return lift
    }
    private static func overhead(_ scale: Double = 1) -> Lift {
        Lift(id: "7B8D84E8", name: "Overhead Press", mark: "BB", best: 59,
             shares: [(.shoulders, 0.91344 * scale), (.triceps, 0.34291 * scale)], targets: sets(3, 45, 8))
    }
    private static func lateral(_ scale: Double = 1) -> Lift {
        Lift(id: "422B08F1", name: "Lateral Raise", mark: "DB", best: 16, shares: [(.shoulders, 0.79982 * scale)], targets: sets(3, 10, 15))
    }
    private static let rope = Lift(id: "94B7239B", name: "Rope Pushdown", best: 40, shares: [(.triceps, 0.88475)], targets: sets(3, 27.5, 12))
    private static let machine = Lift(id: "7EB3F7C3", name: "Chest Press Machine", best: 90, record: 86.7, shares: press(1.09912, 1.08301, 0.39266),
                                      targets: sets(3, 65, 10))
    private static let weightedDip = Lift(id: "10347BAC", name: "Triceps Dip (Weighted)", kind: .weightedBodyweight, best: 116,
                                          shares: press(0.98873, 0.97424, 0.35322), targets: sets(3, 10, 8))
    private static let assistedDip = Lift(id: "4B4BF8C2", name: "Triceps Dip (Assisted)", kind: .assisted, best: 80,
                                          shares: press(1.04766, 1.03231, 0.37427), targets: sets(3, 20, 8))
    private static let floorPress = Lift(id: "D53F2886", name: "Floor Press", shares: press(1.00024, 0.98558, 0.35733),
                                         targets: sets(3, 60, 10), last: [])
    private static let pushUp = Lift(id: "392887AA", name: "Push Up", kind: .bodyweight, best: 125, shares: press(0.80032, 0.78860, 0.28591),
                                     targets: sets(3, nil, 15), last: sets(2, nil, 15) + sets(1, nil, 14))
    /// The longest name there is, with no picture yet.
    private static let calfRaise = Lift(id: "5DA40761", name: "Single Leg Standing Calf Raise (Dumbbell)", best: 18, shares: [(.calves, 0.8)],
                                        targets: sets(3, 12, 15), rest: 90)
    private static func plank(_ seconds: Double) -> LoggedSet { LoggedSet(kind: "normal", durationSeconds: seconds) }
    private static let plank = Lift(id: "C6C9B8A0", name: "Plank", kind: .timed, best: 110, shares: [(.core, 0.70057)],
                                    targets: [plank(45), plank(45), plank(45)], last: [plank(45), plank(45), plank(40)])
    private static let sidePlank = Lift(id: "E3EDA509", name: "Side Plank", kind: .timed, shares: [(.core, 0.70057)],
                                        targets: [plank(30), plank(30), plank(30)], last: [])
    private static let noPictureHoldID = "no-picture-hold"
    private static let ringPlank = Lift(id: noPictureHoldID, name: "Long Lever Plank with Feet on the Rings", kind: .timed, best: plank.best,
                                        shares: plank.shares, targets: plank.targets, last: plank.last)
    private static let hamstring = Lift(id: "527DA061", name: "Seated hamstring", kind: .timed, best: 110, shares: [(.flexibility, 0.0551)],
                                        targets: plank.targets, last: plank.last)
    private static func sprints(_ count: Int) -> Lift {
        Lift(id: "9283BABA", name: "Sprints", kind: .distance,
             targets: Array(repeating: LoggedSet(kind: "normal", distanceMetres: 400), count: count),
             last: [91, 92, 92, 92, 93, 94].prefix(count).map { LoggedSet(kind: "normal", durationSeconds: $0, distanceMetres: 400) })
    }

    /// The machine Ollie rowed on in a routine on 28 December 2026.
    private static let rowing = Lift(id: "0222DB42", name: "Rowing Machine", kind: .distance, activity: .rowing,
                                     targets: Array(repeating: LoggedSet(kind: "normal", distanceMetres: 1_000), count: 3),
                                     last: [282, 285, 288].map { LoggedSet(kind: "normal", durationSeconds: $0, distanceMetres: 1_000) })

    /// The boards' own figure for a set, by count from the first one drawn.
    static func drawn(_ templateID: String, _ kilograms: Double?, _ count: Int) -> Double? {
        let templateID = templateID == noPictureID ? "07B38369" : templateID == noPictureHoldID ? plank.id : templateID
        let strips: [(String, Double?, from: Int, [Double])] = [
            (bench.id, 40, 10, [444]), (bench.id, 60, 5, [253]), (bench.id, 80, 5, [919, 1_118, 1_323, 1_532, 1_747, 1_965, 2_188]),
            (bench.id, 82.5, 6, [1_227, 1_451, 1_680, 1_915, 2_155]),
            ("07B38369", 28, 7, [505, 586, 668, 751, 835, 919, 1_005]), ("07B38369", 30, 8, [720, 821, 924, 1_029, 1_136]),
            ("7B8D84E8", 45, 6, [404, 478, 1_661.0 / 3, 631, 710]), (rope.id, 27.5, 9, [262, 294, 327, 360, 393, 427, 461]),
            (machine.id, 65, 10, [1_558]), (machine.id, 67.5, 8, [1_360, 1_551, 1_745, 1_943, 2_145]),
            (weightedDip.id, 10, 8, [1_643]), (weightedDip.id, 12.5, 6, [1_300, 1_537, 1_781, 2_029, 2_284]),
            (assistedDip.id, 20, 8, [1_349]), (assistedDip.id, 17.5, 6, [1_109, 1_311, 1_519, 1_731, 1_948]),
            // Only the finish says to an XP what these three pay.
            ("422B08F1", TrainFixture.board?.isFinish == true ? 10 : 0, 15, [625.0 / 3]),
            // The Lock Screen's has another figure for its fifteen.
            (pushUp.id, nil, TrainFixture.board == .lockBodyWeight ? 15 : 0, [1_204]), (calfRaise.id, 12, 15, [412]),
            (pushUp.id, nil, 13, [1_350, 1_471, 1_594, 1_719, 1_846]),
            // By fives of seconds.
            (plank.id, nil, 7, [638, 744, 853, 965, 1_080]),
        ]
        guard let strip = strips.first(where: { $0.0 == templateID && $0.1 == kilograms && ($0.from..<$0.from + $0.3.count).contains(count) }) else { return nil }
        return strip.3[count - strip.from]
    }

    // MARK: - The routines

    /// Every skill has one, and those with no place on the boards are far from
    /// their next, so that no other ring stands on the road.
    static let levels: [(skill: Skill, level: Int, xpLeft: Int)] = {
        // The boards' Triceps is reached by the last set of all.
        let drawn: [(skill: Skill, level: Int, xpLeft: Int)] = TrainFixture.skills.map { $0.skill == .triceps ? ($0.skill, $0.level, 5_130) : $0 }
            + [(.shoulders, 52, 9_000), (.core, 40, LevelCurve.xp(forLevel: 41) - LevelCurve.xp(forLevel: 40))]
        return drawn + Skill.allCases.filter { skill in !drawn.contains { $0.skill == skill } }.map { ($0, 62, 30_000) }
    }()

    /// The finish has other levels than the workout's boards.
    private static let finishLevels: [(skill: Skill, level: Int, xpLeft: Int)] = levels.map { level in
        switch level.skill {
        case .triceps: TrainFixture.skills.first { $0.skill == .triceps }!
        case .shoulders: (skill: Skill.shoulders, level: 54, xpLeft: Int(0.70001 * Double(LevelCurve.xp(forLevel: 55) - LevelCurve.xp(forLevel: 54))))
        default: level
        }
    }
    static let finishGains: [Skill: Double] = [.chest: 4_078, .triceps: 5_155, .shoulders: 3_217]

    private static let bodyKilograms = 82.0

    /// Of a lift done with the body, what it asks for is all that was ever done: `best` has the body in it.
    private static func marks(_ lift: Lift) -> TrainRecordMarks? {
        guard lift.hasMarks, let load = lift.kind.recordLoad, let best = lift.record ?? lift.best else { return nil }
        let single = load == .load ? [LoggedSet(kind: "normal", weightKilograms: best, repetitions: 1)] : []
        let sets = (single + lift.targets).map { set in
            LiftRecordSet(type: set.kind, weightKilograms: set.weightKilograms, repetitions: set.repetitions.map(Double.init), load: load)
        }
        return TrainRecordMarks(standing: LiftRecordMarks(group: lift.id, sets: sets, bodyKilograms: load == .load ? nil : bodyKilograms),
                                history: lift.history)
    }

    static func payload(_ lifts: [Lift], id: String = "push-a", title: String = "Push A", lastXP: Double? = 11_571, trainingMultiplier: Double? = nil,
                        levels: [(skill: Skill, level: Int, xpLeft: Int)] = levels, recentSeconds: [Double]? = nil) -> TrainStartPayload {
        let player = TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: 9, instant: TrainFixture.instant, bodyMassKilograms: bodyKilograms, energyMultiplier: 1,
            trainingMultiplier: trainingMultiplier, comebackMultiplier: nil, drinkMultiplier: nil,
            totalsBefore: levels.map { level in
                .init(skill: level.skill.rawValue, earned: Double(LevelCurve.xp(forLevel: level.level + 1) - level.xpLeft),
                      granted: 0, decayed: 0, muscleMemory: 0)
            })
        return TrainStartPayload(
            schemaVersion: 1, routineID: id, title: title,
            exercises: lifts.map { .init(templateID: $0.id, title: $0.name, notes: $0.note, supersetID: $0.superset, restSeconds: $0.rest,
                                         targets: $0.targets) },
            figures: .init(player: player, exercises: lifts.map { lift in
                .init(templateID: lift.id, title: lift.name, shortName: lift.name, mark: lift.mark, entryKind: lift.kind,
                      activity: lift.kind == .distance ? .init(type: lift.activity, countsDistance: true) : nil,
                      needsWeight: lift.kind == .weighted, shares: lift.shares.map { .init(skill: $0.skill.rawValue, share: $0.share) },
                      rollingBest: lift.best.map { .init(exerciseID: lift.id, peak: $0, referenceValue: $0,
                                                         lastObservation: TrainFixture.instant.addingTimeInterval(-86_400)) },
                      lastSets: lift.last ?? lift.targets, marks: marks(lift))
            }), lastXP: lastXP, recentSeconds: recentSeconds)
    }

    /// One exercise of every sort a player logs, for the UI tests.
    static let everySort: TrainStartPayload = {
        var side = lateral(), down = rope, hold = plank
        (side.superset, down.superset) = (0, 0)
        (side.rest, down.rest, hold.rest) = (120, 120, 120)
        return payload([bench, side, down, hold, sprints(3)])
    }()

    private static let floorBench = Lift(id: bench.id, name: bench.name, mark: bench.mark, best: bench.best, shares: bench.shares, targets: sets(4, 80, 8))

    /// What `Swap`, `SwapLong` and `RoutinePick` have on them.
    static let exerciseList: [TrainExerciseListing] = {
        // The fewer of its muscles one shares, the later a swap offers it.
        func one(_ id: String, _ title: String, _ main: Skill, _ other: [Skill], days: Double? = nil, _ kilograms: Double? = nil, _ count: Int = 10,
                 kind: LiftEntryKind = .weighted) -> TrainExerciseListing {
            TrainExerciseListing(id: id, title: title, mark: CanonicalLiftMovements.entry(for: id)?.movement.mark,
                                 entryKind: kind, mainSkills: [main], otherSkills: other, last: days.map {
                .init(at: TrainFixture.instant.addingTimeInterval(-$0 * 86_400),
                      sets: sets(3, kilograms, count))
            })
        }
        let press: [Skill] = [.triceps, .shoulders], pull: [Skill] = [.biceps, .forearms]
        return [
            one(bench.id, "Bench Press", .chest, press, days: 7, 80, 8), one("7EB3F7C3", "Chest Press Machine", .chest, press, days: 9, 65),
            one("07B38369", "Incline Press", .chest, press, days: 12, 28), one("D53F2886", "Floor Press", .chest, press),
            one("12017185", "Chest Fly", .chest, [.shoulders], days: 20, 14, 12),
            one("914F3A96", "Chest Supported Incline Row (Dumbbell)", .back, pull, days: 8, 24),
            one("6A6C31A5", "Lat Pulldown", .back, [], days: 3, 60), one("55E6546F", "Bent Over Row (Barbell)", .back, [], days: 4, 70, 8),
            one("1B2B1E7C", "Pull Up", .back, [], days: 5, nil, 8, kind: .bodyweight), one("F1E57334", "Dumbbell Row", .back, [.biceps], days: 6, 30, 9),
            one("C3BCABB3", "Seated Cable Row - Bar Wide Grip", .back, pull, days: 7, 55),
            one("23E92538", "Bent Over Row (Dumbbell)", .back, pull, days: 7.5, 24), one("6A8D3193", "Chest Supported T Bar Row", .back, pull),
        ]
    }()

    /// `RoutinePick` has five for the back and then the way to make one, with two of them ticked.
    static let exercisesToPick = exerciseList.filter { !["914F3A96", "23E92538", "6A8D3193"].contains($0.id) }
    static let picked = ["6A6C31A5", "55E6546F"]

    // MARK: An exercise of the player's own

    private static func zercher(_ name: String = "Zercher Carry", others: [Skill] = [.back, .biceps]) -> OwnExercise {
        OwnExercise(id: "own-00000000-0000-4000-8000-000000000001", name: name, main: .core, others: others, counted: .weightAndRepetitions)
    }
    /// Its row, made a moment ago and not done yet.
    static let carry = TrainExerciseListing(zercher(), madeAt: TrainFixture.instant)

    /// What the page has on it. Nil for a board of the list.
    static func form(for board: TrainFixture.Board) -> OwnExerciseForm? {
        func filled(_ name: String = "Zercher Carry", _ muscles: [Skill] = [.core, .back, .biceps]) -> OwnExerciseForm {
            var form = OwnExerciseForm(search: name)
            muscles.forEach { form.tap($0) }
            return form
        }
        switch board {
        case .own: return filled()
        case .padOwn, .padOwnWorkout, .padOwnTall: return filled("Zercher Carry", [.core, .back])
        case .ownBlank: return OwnExerciseForm()
        case .ownTyping: return filled("Zerch", [])
        case .ownFull: return filled("Zercher Carry", [.core, .back, .biceps, .shoulders, .forearms, .quads])
        case .ownNoSignal:
            var form = filled()
            form.problem = .noSignal
            return form
        case .ownCorrect: return OwnExerciseForm(correcting: zercher())
        default: return nil
        }
    }

    static let pushA = payload([bench, incline(), overhead(), lateral(), rope])
    /// It took 52 minutes the last time, as its pages say.
    static let planned = payload([bench(0.9999), incline(2_340.0 / 2_253), overhead(1_740.0 / 1_661), lateral(642.0 / 625), rope], recentSeconds: [3_120])

    /// The same as one of the player's own, whose page the boards draw.
    static func own(_ start: TrainStartPayload, id: String? = nil) -> TrainStartPayload {
        let made = start.routine
        return start.carrying(RoutineDocument(id: "ir-00000000-0000-4000-8000-000000000001", sourceRoutineID: id, title: made.title, titleIsTyped: true, revision: 1,
                                              createdAt: TrainFixture.instant, exercises: made.exercises))
    }

    /// A ready-made routine before any weight of it is known.
    static let starter: TrainStartPayload = {
        func lift(_ id: String, _ name: String, _ count: Int, _ skills: [Skill]) -> Lift {
            Lift(id: id, name: name, shares: skills.enumerated().map { ($1, 1 / Double($0 + 1)) }, targets: sets(count, nil, 10), last: [])
        }
        return payload([lift("6A6C31A5", "Lat Pulldown", 3, [.back, .biceps, .forearms]), lift("55E6546F", "Bent Over Row (Barbell)", 4, [.back, .biceps, .forearms]),
                        lift("BE640BA0", "Face Pull", 3, [.shoulders]), lift("37FCC2BB", "Bicep Curl (Dumbbell)", 3, [.biceps, .forearms])],
                       title: "Pull", lastXP: nil)
    }()

    // MARK: - The workouts

    /// A board's workout, as it stood before the tap the board is of.
    struct Scene {
        var workout: LiveWorkout
        var tap: LiveWorkout.Entry?
        /// Whether the weight of the set in hand is open, or the kind of the
        /// second one.
        var panel: TrainPlace.Panel?
        var rivalProfile: RivalProfile?
    }

    /// One set done, at its planned weight or another.
    private struct Done {
        var kilograms: Double?
        let count: Int
        init(_ count: Int, at kilograms: Double? = nil) {
            self.count = count
            self.kilograms = kilograms
        }
    }

    private static let started: [Done] = [Done(10), Done(5), Done(8), Done(8)]
    /// Bench Press whole, 7,188 XP.
    private static let benchDone = started + [Done(9), Done(8, at: 82.5)]
    private static func three(_ count: Int) -> [Done] { Array(repeating: Done(count), count: 3) }

    /// Every board of the sets keeps to them, as if the player had left the road.
    static func scene(for board: TrainFixture.Board) -> Scene? {
        if let rest = restScene(for: board) { return rest }
        var scene = board.isLock ? lockScene(for: board) : setsScene(for: board)
        if scene?.workout.finishedAt == nil { scene?.workout.restFace = .table }
        return scene
    }

    // MARK: The rest road

    /// A real free match in the bench fixture. No player file or service.
    static func rivalBench(season: RivalSeason? = nil) -> LiveWorkout {
        var press = bench
        press.targets = sets(4, 60, 8)
        press.last = press.targets
        press.rest = 90
        var id = UUID().uuid
        id.15 = 0
        let start = payload([press])
        var workout = LiveWorkout(start, id: UUID(uuid: id), at: TrainFixture.instant.addingTimeInterval(-600))
        if let season, let match = RivalMatch(start, settings: .init(state: .active)) {
            workout.join(match, season: season)
        } else {
            workout.offerRookMatch()
        }
        workout.acceptRookMatch()
        for (index, reps) in [8, 8, 9].enumerated() {
            try? workout.log(.repetitions(reps), at: TrainFixture.instant.addingTimeInterval(Double(index * 120 - 250)))
        }
        workout.restFace = .road
        return workout
    }

    /// A settled visit and an accepted practice match on the ordinary bench road.
    static func plumKnotScene() -> Scene? {
        var press = bench
        press.targets = sets(4, 60, 8)
        press.last = press.targets
        press.rest = 90
        press.hasMarks = false
        // Use the local practice encounter. Keep the first visit eligible
        // and each row in the middle of Rook’s range, for a draw at 60 × 8.
        var bytes = UUID().uuid
        bytes.0 = 0
        bytes.1 = 0
        bytes.15 = 0
        var workout = LiveWorkout(payload([press]), id: UUID(uuid: bytes),
                                  at: TrainFixture.instant.addingTimeInterval(-130)) {
            var row = UUID().uuid
            row.15 = 128
            return UUID(uuid: row)
        }
        workout.offerRookMatch()
        workout.acceptRookMatch()
        do {
            try workout.log(.repetitions(8), at: TrainFixture.instant.addingTimeInterval(-10))
        } catch { return nil }
        workout.restFace = .road
        var profile = RivalProfile(settings: .init(state: .active), weekStart: workout.startedAt, trainingDays: [], meetingsThisWeek: 1)
        profile.keepsakes = RookCollection(owned: [.plumKnot], visitorWins: 1, scores: nil, plumKnot: .rival)
        return Scene(workout: workout, rivalProfile: profile)
    }

    private static func restScene(for board: TrainFixture.Board) -> Scene? {
        if [.restStart, .padRestStart].contains(board),
           ProcessInfo.processInfo.arguments.contains("--ironroad-rook-knot") {
            return plumKnotScene()
        }
        if [.restStart, .padRestStart].contains(board),
           ProcessInfo.processInfo.arguments.contains("--ironroad-rook-rest") {
            return Scene(workout: rivalBench(season: RookSample.outfit(ProcessInfo.processInfo.arguments)))
        }
        /// Also done a year ago to the day, which the road says. The panel has the last time of all.
        func aYearAgo(_ lift: Lift) -> Lift {
            var lift = lift
            lift.history = [LiftHistoryFact(.yearAgo, date: TrainFixture.instant.addingTimeInterval(-365 * 86_400), weightKilograms: 62.5,
                                            repetitions: 8, count: 0)]
            return lift
        }
        let push = [bench, incline(), overhead(), lateral(), rope], onBench = [started + [Done(9)]]
        func rest(_ workout: LiveWorkout, _ line: String? = nil, next kilograms: Double? = nil) -> Scene {
            var workout = workout
            if let kilograms, let current = workout.current { workout.setWeight(kilograms, current) }
            workout.restFace = [.restTableReady, .padRestTable].contains(board) ? .table : .road
            // `-ironroad-train-fact <id>` puts one of the app's own facts on the strip, for its photograph.
            let fact = RestFacts.builtIn.first { $0.id == UserDefaults.standard.string(forKey: "ironroad-train-fact") }
            workout.chooseRestLine(facts: (fact?.text ?? line).map { [RestFact(id: "board", muscle: nil, text: $0)] } ?? [], timeZone: .gmt,
                                   history: { fact == nil ? WorkoutLogCopy.history($0, now: TrainFixture.instant) : nil })
            return Scene(workout: workout)
        }
        /// `rested` is how much of the 2:30 has gone.
        func benched(_ rested: TimeInterval, hasPast: Bool = true) -> Scene {
            rest(make([hasPast ? aYearAgo(bench) : bench] + push.dropFirst(), onBench, rested: rested, for: board), next: 82.5)
        }
        func dumbbells(_ rested: TimeInterval, _ lift: Lift) -> Scene {
            rest(make([bench, noted(lift), overhead(), lateral(), rope], [benchDone, [Done(10)]], rested: rested, for: board))
        }
        func sprinting(_ rested: TimeInterval) -> Scene {
            rest(make([], [[Done(90), Done(91), Done(92)]], rested: rested, payload: intervals, for: board),
                 "Your heart rate falls fastest in the first minute of rest.")
        }
        switch board {
        case .restStart, .padRestStart: return benched(13)
        case .restMid, .padRestTall, .padRestNarrow: return benched(54)
        case .restTableReady, .padRestTable, .restNoLine: return benched(board == .restTableReady ? 150 : 54, hasPast: false)
        case .restEnd, .padRestReady: return benched(150)
        case .restDumbbell: return dumbbells(62, incline())
        case .padRestMid: return dumbbells(88, incline())
        case .restNoPicture:
            let own = incline()
            return dumbbells(62, Lift(id: noPictureID, name: "Low Incline Dumbbell Press, Neutral Grip", mark: "DB", best: own.best,
                                      shares: own.shares, targets: own.targets))
        case .restCable:
            return rest(make(push, [benchDone, three(10), three(8), three(15), [Done(12)]], rested: 90, for: board),
                        "Your triceps are the biggest muscle in your upper arm.")
        case .restSprint: return sprinting(110)
        case .padRestEnd: return sprinting(124)
        case .restFirstSet:
            let fresh = Lift(id: bench.id, name: bench.name, mark: bench.mark, best: bench.best, shares: bench.shares, targets: sets(4, 80, 8))
            return rest(make([incline(), aYearAgo(fresh), overhead(), lateral(), rope], [three(10)], rested: 40, for: board), next: 82.5)
        default: return nil
        }
    }

    private static let intervals = payload([sprints(6)], title: "Intervals", lastXP: 14_570, trainingMultiplier: 0.48497)

    /// `rested` is how long ago the last set was: 54 seconds leaves 1:36 of 2:30.
    private static func make(_ lifts: [Lift], _ done: [[Done]], rested: TimeInterval? = 54, payload: TrainStartPayload? = nil,
                             for board: TrainFixture.Board) -> LiveWorkout {
        typealias Board = TrainFixture.Board
        // On an iPad on its side the boards are two minutes later, and so are the three with a finished exercise in green.
        let gone: TimeInterval = [Board.padSet, .padCable, .padDumbbell, .padSprint, .padRestTable, .padHoldBefore, .padHoldGetReady, .padHolding, .padHoldLonger,
                                  .padHoldFirstTime, .padHoldNoPicture, .padOwnWorkout, .padSetRoad, .padSetRiver,
                                  .padDoneListed, .padDoneListedTall, .padDoneListedNarrow].contains(board) ? 1_570
            : [.allDone, .padAllDone].contains(board) ? 3_080 : board == .finishEmpty ? 180 : board.isFinish ? 3_100 : 1_450
        var workout = LiveWorkout(payload ?? Self.payload(lifts), id: UUID(), at: TrainFixture.instant.addingTimeInterval(-gone))
        var left = done.joined().count
        // One whose clock runs was started just after the last set's rest.
        let lastSet: TimeInterval = [Board.sprintRunning, .setRoad, .padSetRoad].contains(board) ? 80 : rested ?? 160
        for (block, sets) in zip(workout.blocks, done) {
            workout.bringForward(block.id)
            for set in sets {
                left -= 1
                guard let current = workout.current else { continue }
                if let kilograms = set.kilograms { workout.setWeight(kilograms, current) }
                let kind = workout.figures.exercises.first { $0.templateID == block.templateID }?.entryKind
                let entry: LiveWorkout.Entry = switch kind {
                case .timed: .hold(seconds: Double(set.count))
                case .distance: .distance(metres: 400, seconds: Double(set.count))
                default: .repetitions(set.count)
                }
                try? workout.log(entry, at: TrainFixture.instant.addingTimeInterval(-lastSet - Double(100 * left)))
            }
        }
        if rested == nil { workout.endRest() }
        return workout
    }

    // MARK: The Lock Screen

    private static func lockScene(for board: TrainFixture.Board) -> Scene? {
        func shortRest(_ lift: Lift) -> Lift {
            var lift = lift
            lift.rest = 90
            return lift
        }
        func scene(_ lift: Lift, _ before: [Done], rested: TimeInterval) -> Scene {
            Scene(workout: make([bench, incline(), overhead(), lift, rope], [benchDone, three(10), three(8), before], rested: rested, for: board))
        }
        // Its third set beats one, which only the record's own boards show.
        var plain = bench
        plain.hasMarks = false
        let push = [plain, incline(), overhead(), lateral(), rope]
        switch board {
        case .lockRecord: return Scene(workout: make([bench] + push.dropFirst(), [started + [Done(9)]], rested: 54, for: board))
        case .lockRecordNext:
            let short = Lift(id: bench.id, name: bench.name, mark: bench.mark, best: bench.best, shares: bench.shares, targets: sets(1, 80, 8))
            return Scene(workout: make([short, calfRaise] + push.dropFirst(), [[Done(9)]], rested: 54, for: board))
        case .lock, .lockRestOver:
            return Scene(workout: make(push, [started + [Done(9)]], rested: board == .lock ? 54 : 150, for: board))
        case .lockNoRest:
            let fresh = Lift(id: bench.id, name: bench.name, mark: bench.mark, best: bench.best, shares: bench.shares, targets: sets(4, 80, 8))
            return Scene(workout: make([fresh, incline(), overhead(), lateral(), rope], [], for: board))
        case .lockAllDone:
            return Scene(workout: make(push, [started + [Done(9), Done(7)], three(10), three(8), three(15), three(12)], for: board))
        case .lockWaiting: return scene(floorPress, [Done(10)], rested: 78)
        case .lockHold: return scene(shortRest(plank), [Done(45), Done(45)], rested: 38)
        case .lockLongName: return scene(calfRaise, [Done(15)], rested: 49)
        case .lockBodyWeight: return scene(shortRest(pushUp), [Done(15)], rested: 28)
        default: return nil
        }
    }

    private static func setsScene(for board: TrainFixture.Board) -> Scene? {
        func make(_ lifts: [Lift], _ done: [[Done]], rested: TimeInterval? = 54, payload: TrainStartPayload? = nil) -> LiveWorkout {
            Self.make(lifts, done, rested: rested, payload: payload, for: board)
        }
        func weighed(_ workout: LiveWorkout, _ kilograms: Double) -> Scene? {
            guard let current = workout.current else { return nil }
            var workout = workout
            workout.setWeight(kilograms, current)
            return Scene(workout: workout, panel: .weight(current))
        }
        /// START was tapped on the hold `ago` seconds since, with so many of its sets done.
        func holding(_ hold: Lift, after sets: Int, tapped ago: TimeInterval) -> Scene {
            var workout = make([bench, incline(), overhead(), hold, rope], threeDone + [Array(repeating: Done(45), count: sets)], rested: nil)
            workout.startHold(targetSeconds: Int(hold.targets[0].durationSeconds ?? 0), at: TrainFixture.instant.addingTimeInterval(-ago))
            return Scene(workout: workout)
        }
        let push = [bench, incline(), overhead(), lateral(), rope]
        let threeDone = [benchDone, three(10), three(8)]

        switch board {
        // With a moment asked for, the eight has just been tapped.
        case .workout, .padSet:
            return Scene(workout: make(push, [started], rested: nil), tap: TrainFixture.moment == nil ? nil : .repetitions(TrainFixture.tapped ?? 8))
        case .workoutUpright, .workoutNarrow: return Scene(workout: make(push, [started]))
        case .best: return Scene(workout: make(push, [started]), tap: .repetitions(9))
        case .hit: return Scene(workout: make(push, [started]), tap: .repetitions(9))
        case .swap:
            let workout = make([floorBench, incline(), overhead(), lateral(), rope], [], rested: nil)
            return Scene(workout: workout, panel: workout.blocks.first.map { .swap($0.id) })
        case .swapLong:
            let row = Lift(id: "914F3A96", name: "Chest Supported Incline Row (Dumbbell)", shares: [(.back, 1), (.biceps, 0.5), (.forearms, 0.3)],
                           targets: sets(3, 24, 10))
            let workout = make([row, lateral(), rope], [], rested: nil)
            return Scene(workout: workout, panel: workout.blocks.first.map { .swap($0.id) })
        case .padOwnTall: return Scene(workout: make(push, [started]), panel: .addExercises)
        case .padOwnWorkout: return Scene(workout: make(push, [started], rested: nil), panel: .addExercises)
        case .kind:
            let workout = make(push, [started + [Done(9)]])
            return Scene(workout: workout, panel: .kind(.init(block: workout.blocks[0].id, row: workout.blocks[0].rows[1].id)))
        case .load: return weighed(make(push, [started + [Done(9)]]), 82.5)
        case .loadDumbbell: return weighed(make(push, [benchDone, [Done(10)]]), 30)
        case .loadMachine: return weighed(make([bench, incline(), overhead(), lateral(), machine], threeDone + [three(15), [Done(10)]]), 67.5)
        case .loadAdded: return weighed(make([bench, incline(), overhead(), lateral(), weightedDip], threeDone + [three(15), [Done(8)]]), 12.5)
        case .loadAssist: return weighed(make([bench, incline(), overhead(), lateral(), assistedDip], threeDone + [three(15), [Done(8)]]), 17.5)
        case .dumbbell, .padDumbbell, .padDoneListed, .padDoneListedTall, .padDoneListedNarrow:
            return Scene(workout: make(push, [benchDone, [Done(10)]]))
        case .cable, .padCable: return Scene(workout: make(push, threeDone + [three(15), [Done(12)]]))
        case .hold:
            let workout = make([bench, incline(), overhead(), plank, rope], threeDone + [[Done(45)]])
            return Scene(workout: workout, panel: workout.current.map { .typedHold($0) })
        case .holdBefore, .padHoldBefore:
            return Scene(workout: make([bench, incline(), overhead(), plank, rope], threeDone + [[Done(45), Done(45)]]))
        case .holdGetReady, .padHoldGetReady: return holding(plank, after: 2, tapped: 2)
        case .holding, .padHolding: return holding(plank, after: 2, tapped: 33)
        case .holdNoPicture, .padHoldNoPicture: return holding(ringPlank, after: 2, tapped: 33)
        case .stretch: return holding(hamstring, after: 2, tapped: 33)
        case .holdFirstTime, .padHoldFirstTime: return holding(sidePlank, after: 0, tapped: 17)
        case .holdLonger, .padHoldLonger:
            var scene = holding(plank, after: 2, tapped: 52)
            scene.workout.holdLonger(now: TrainFixture.instant.addingTimeInterval(-10))
            return scene
        case .bodyweight, .setsHeart, .setsHeartLost, .setsHeartAsking: return Scene(workout: make([bench, incline(), overhead(), pushUp, rope], threeDone + [[Done(15), Done(16)]]))
        case .firstTime, .setRemoved: return Scene(workout: make([bench, floorPress, overhead(), lateral(), rope], [benchDone, [Done(10), Done(10)]]))
        case .firstTimeSum:
            return Scene(workout: make([bench, floorPress, overhead(), lateral(), rope], [benchDone, [Done(10), Done(10)]]), tap: .repetitions(10))
        case .lastOfExercise: return Scene(workout: make(push, [benchDone], rested: 0))
        case .outOfOrder, .doneListed:
            // The board of the finished row has four exercises: a fifth would push the row off the foot of the page.
            var workout = make(board == .doneListed ? Array(push.dropLast()) : push, [benchDone, [Done(10)]], rested: board == .outOfOrder ? 54 : nil)
            workout.bringForward(workout.blocks[2].id)
            return Scene(workout: workout)
        case .allDone, .padAllDone:
            return Scene(workout: make(push, [started + [Done(9), Done(7)], three(10), three(8), three(15), three(12)]))
        case .sprint, .padSprint, .sprintRunning, .setRoad, .padSetRoad:
            var workout = make([], [[Done(90), Done(91), Done(92)]],
                               payload: intervals)
            if [.sprintRunning, .setRoad, .padSetRoad].contains(board) { workout.startClock(at: TrainFixture.instant.addingTimeInterval(-74)) }
            return Scene(workout: workout)
        case .setRiver, .padSetRiver:
            var workout = make([], [], payload: payload([rowing], title: "Rowing", lastXP: 14_570))
            workout.startClock(at: TrainFixture.instant.addingTimeInterval(-74))
            return Scene(workout: workout)
        case .shrunkOnHome, .shrunkOnLog: return Scene(workout: make(push, [started + [Done(8)]]))
        case .save, .finishEmpty, .finishDiscard, .finishNoSignal, .finishWaiting, .finishTwice, .padFinish, .padFinishDiscard,
             .padFinishNoSignal, .padFinishTwice:
            let isEmpty = board == .finishEmpty
            var workout = make(push, isEmpty ? [] : [started + [Done(9), Done(7)], three(10), three(8), three(15), three(12)],
                               payload: payload(push, levels: finishLevels))
            workout.finishedAt = TrainFixture.instant
            return Scene(workout: workout, panel: board == .finishDiscard || board == .padFinishDiscard ? .discard : nil)
        case .rush, .rushUp, .finish, .rushDone, .rushDoneTwoBests, .rushDoneRecords, .rushDonePlain,
             .padRush, .padRushUp, .padRushDone, .padRushDoneRecords, .padRushNarrow, .petUp, .petDone, .padPetDone:
            // Four of its sets beat last time's, or there was no last time.
            let isFirst = board == .rushDonePlain
            var better = incline()
            better.last = sets(3, 28, 9)
            let lifts = [bench, better, overhead(), lateral(), rope].map { lift in
                var lift = lift
                if isFirst { lift.last = [] }
                return lift
            }
            var workout = make(lifts, [started + [Done(9), Done(7)], three(10), three(8), three(15), three(12)],
                               payload: payload(lifts, lastXP: isFirst ? nil : 11_571, levels: finishLevels))
            workout.finishedAt = TrainFixture.instant
            return Scene(workout: workout)
        case .rushNine:
            let lifts = [Lift(id: "D04AC939", name: "Squat", shares: [(.quads, 1), (.glutes, 0.9)], targets: sets(4, 100, 8), last: []),
                         Lift(id: bench.id, name: bench.name, shares: press(1, 0.98, 0.36), targets: sets(4, 80, 8), last: []),
                         Lift(id: "55E6546F", name: "Bent Over Row", shares: [(.back, 1), (.biceps, 0.4), (.forearms, 0.3)], targets: sets(4, 60, 10), last: []),
                         Lift(id: plank.id, name: plank.name, kind: .timed, shares: plank.shares, targets: plank.targets, last: []),
                         Lift(id: "243710DE", name: "Treadmill", kind: .distance, targets: [LoggedSet(kind: "normal", distanceMetres: 1_000)], last: [])]
            var workout = make(lifts, [Array(repeating: Done(8), count: 4), Array(repeating: Done(8), count: 4), Array(repeating: Done(10), count: 4),
                                       three(45), [Done(330)]], payload: payload(lifts, title: "Full Body", lastXP: nil, levels: finishLevels))
            workout.finishedAt = TrainFixture.instant
            return Scene(workout: workout)
        // The rest boards are `restScene`'s.
        default: return nil
        }
    }
}

extension TrainFixture.Board {
    /// The Watch beside a lift, on the boards that have one.
    @MainActor
    func watchBeside(_ store: LiveWorkoutStore) -> WatchBeside? {
        let heart: (beats: Double, isBack: Bool)? = switch self {
        case .restStart, .padRestStart, .setsHeart: (142, false)
        case .restMid, .restNoLine, .padRestTall, .padRestNarrow: (121, false)
        case .restDumbbell, .restNoPicture: (119, false)
        case .padRestMid: (114, true)
        case .restCable, .restSprint: (113, true)
        case .padRestEnd: (112, true)
        case .restEnd, .padRestReady: (109, true)
        default: nil
        }
        // `--ironroad-watch ready` or `gone` on any board.
        let words = ProcessInfo.processInfo.arguments, notice = words.firstIndex(of: "--ironroad-watch").flatMap { words.dropFirst($0 + 1).first }
        guard notice != nil || heart != nil || self == .setsHeartLost || self == .setsHeartAsking else { return nil }
        let link = ScriptedBesideLink(self == .setsHeartLost ? .lost : self == .setsHeartAsking ? .asking : .helping)
        link.isReady = notice == "ready"
        // Asked again, as it is when the page opens, it stays as it is drawn.
        link.answer = link.state
        if let heart { link.say(heart.beats, at: TrainFixture.instant) }
        let beside = WatchBeside(store: store, host: BesideHost(WorkoutInHand(store: store, run: nil), link: link))
        beside.pose(beatsAtSet: heart.map { Int($0.beats) - ($0.isBack ? 0 : 1) }, isGone: self == .setsHeartLost || notice == "gone")
        return beside
    }
}
#endif
