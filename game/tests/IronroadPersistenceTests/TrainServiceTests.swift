import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

struct TrainServiceTests {
    private static func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private static let now = instant("2026-10-07T08:00:00Z") // Wednesday, 09:00 London
    private static func days(_ count: Double) -> Date { now.addingTimeInterval(count * 86_400) }

    private static let templates = [
        HevyExerciseTemplate(id: "BENCH", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: .chest,
                             secondaryMuscleGroups: [.triceps], isCustom: false),
        HevyExerciseTemplate(id: "DIP", title: "Dip (Weighted)", type: "bodyweight_weighted", primaryMuscleGroup: .triceps,
                             secondaryMuscleGroups: [], isCustom: false),
        HevyExerciseTemplate(id: "AC1BB830", title: "Running", type: "distance_duration", primaryMuscleGroup: .cardio,
                             secondaryMuscleGroups: [], isCustom: false),
        HevyExerciseTemplate(id: "213AB238", title: "Spinning", type: "duration", primaryMuscleGroup: .cardio,
                             secondaryMuscleGroups: [], isCustom: false),
        HevyExerciseTemplate(id: "EC2510CD", title: "Stretching", type: "duration", primaryMuscleGroup: .abdominals,
                             secondaryMuscleGroups: [], isCustom: false),
        HevyExerciseTemplate(id: "OWN-PRESS", title: "My press", type: "weight_reps", primaryMuscleGroup: .chest,
                             secondaryMuscleGroups: [], isCustom: true),
        HevyExerciseTemplate(id: "OWN-FLOW", title: "My flow", type: "duration", primaryMuscleGroup: .chest,
                             secondaryMuscleGroups: [], isCustom: true),
    ]

    private struct Weekend: BonusWeekendStore {
        let weekend: BonusWeekend
        func live(at date: Date) async throws -> BonusWeekend? { weekend.contains(date) ? weekend : nil }
        func recordStart(at date: Date, for user: UserID) async throws {}
    }

    /// How often the page went to Hevy, and how often to the whole of the history.
    private final class Reads: @unchecked Sendable {
        private let lock = NSLock()
        private var counted: [String: Int] = [:]
        func note(_ what: String) { lock.withLock { counted[what, default: 0] += 1 } }
        func take() -> [String: Int] { lock.withLock { defer { counted = [:] }; return counted } }
    }

    private struct CountedStore: XPForecastStore {
        let store: SQLiteXPForecastStore
        let reads: Reads
        func inputs(at date: Date, for user: UserID) async throws -> XPForecastInputs {
            reads.note("history")
            return try await store.inputs(at: date, for: user)
        }
        func plans(for user: UserID) async throws -> [XPForecastPlanRecord] { try await store.plans(for: user) }
        func insertPlan(_ plan: XPForecastPlanRecord, for user: UserID) async throws { try await store.insertPlan(plan, for: user) }
        func replacePlan(_ plan: XPForecastPlanRecord, for user: UserID) async throws -> Bool { try await store.replacePlan(plan, for: user) }
        func deletePlan(id: String, for user: UserID) async throws -> Bool { try await store.deletePlan(id: id, for: user) }
        func cachedLibrary(for user: UserID) async throws -> XPForecastCachedLibrary? { try await store.cachedLibrary(for: user) }
        func storeLibrary(_ library: XPForecastCachedLibrary, for user: UserID) async throws { try await store.storeLibrary(library, for: user) }
        func usualSpeed(of kind: WorkoutRecordingKind, for user: UserID) async throws -> Double? { try await store.usualSpeed(of: kind, for: user) }
        func pastSessions(from: Date, to: Date, for user: UserID) async throws -> [XPForecastPastSession] {
            try await store.pastSessions(from: from, to: to, for: user)
        }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var time: Date
        init(_ time: Date) { self.time = time }
        var now: Date { get { lock.withLock { time } } set { lock.withLock { time = newValue } } }
    }

    /// One player's server, as both entrypoints put it together.
    private struct World {
        let reads = Reads(), clock: Clock
        let database: IronroadDatabase
        let stores: SQLiteStoreSet
        let forecasts: XPForecastService
        let train: TrainService
        let policy: WorkoutXPFinalizationPolicy

        init(_ routines: [HevyRoutine]? = [], parts: Set<TrainPart> = [.lift], weekend: BonusWeekend? = nil,
             policy: WorkoutXPFinalizationPolicy = .immediateNeutral, outfits: OutfitLadder? = nil, now: Date = TrainServiceTests.now,
             exercises: @escaping @Sendable () async throws -> [HevyExerciseTemplate] = { TrainServiceTests.templates }) async throws {
            let reads = reads, clock = Clock(now)
            self.clock = clock
            database = try IronroadDatabase.inMemory()
            self.policy = policy
            stores = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: policy,
                now: { clock.now }, projectionBodyMassResolver: { _, _, _ in 80 }, mixingEnabled: true,
                refreshExerciseTemplates: { reads.note("exercises"); return try await exercises() })
            forecasts = XPForecastService(
                store: CountedStore(
                    store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }, mixingEnabled: true), reads: reads),
                templates: stores.exerciseTemplates,
                fetchLibrary: {
                    reads.note("routines")
                    return HevyRoutineLibrary(routines: routines ?? [], folders: [.init(id: 1, index: 0, title: "Split")], fetchedAt: $0)
                },
                connection: "test", configuredBodyMassKilograms: 80, outfits: outfits, now: { clock.now },
                bonusWeekends: weekend.map { Weekend(weekend: $0) }, playerTemplates: stores.stores.playerTemplates)
            train = TrainService(forecasts: forecasts, workouts: stores.loggedWorkouts, history: stores.workoutHistory,
                                 templates: stores.stores.playerTemplates, parts: parts, records: stores.liftRecords, historyEnabled: true,
                                 now: { clock.now })
            if routines != nil {
                _ = try await forecasts.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner)
            }
        }

        /// Scores a workout an hour long, as if Hevy had sent it when it ended, or
        /// sent it again since.
        func done(_ title: String, _ exercises: [HevyRoutineExercise], at end: Date, minutes: Double = 60, corrected: Bool = false) async throws {
            let stamp = ISO8601DateFormatter()
            let workout = HevyWorkout(
                id: "\(title)-\(end.timeIntervalSince1970)", title: title, startTime: stamp.string(from: end.addingTimeInterval(-minutes * 60)),
                endTime: stamp.string(from: end), exercises: exercises.map { exercise in
                    HevyExercise(title: exercise.title, exerciseTemplateID: exercise.exerciseTemplateID, sets: (exercise.sets ?? []).map {
                        HevySet(type: $0.type, weightKg: $0.weightKg, reps: $0.reps, distanceMeters: $0.distanceMeters,
                                durationSeconds: $0.durationSeconds)
                    })
                })
            let processor = ScoringWorkoutProcessor(
                fetchWorkout: { _ in workout }, templates: stores.exerciseTemplates,
                scoreStore: SQLiteWorkoutScoreStore(
                    database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: policy,
                    now: { end }, user: .owner, mixingEnabled: true, pilotDropRoll: { 0.999 }),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
            guard corrected else { return try await processor.process(workoutID: workout.id!) }
            #expect(try await processor.reingest(workoutID: workout.id!, causeKey: "hevy-revision:1", at: TrainServiceTests.now) != nil)
        }

        func start(_ id: String) async throws -> TrainStartPayload { try await train.start(routineID: id, energy: nil, for: .owner) }
        func start(plan id: String) async throws -> TrainStartPayload { try await train.start(planID: id, energy: nil, for: .owner) }
        func start(past id: String) async throws -> TrainStartPayload { try await train.start(pastSessionID: id, energy: nil, for: .owner) }
        func home() async throws -> TrainHomePayload { try await train.home(energy: nil, timeZone: "Europe/London", for: .owner) }
        func figures(_ ids: [String] = [], startedAt: Date? = nil, at: Date? = nil) async throws -> TrainFiguresPayload {
            try await train.figures(ids: ids, startedAt: startedAt, at: at, energy: nil, for: .owner)
        }
    }

    private static func set(_ kilograms: Double? = nil, _ reps: Double? = nil, range: ClosedRange<Double>? = nil,
                            seconds: Double? = nil, metres: Double? = nil, _ type: HevySetType = .normal) -> HevyRoutineSet {
        HevyRoutineSet(type: type, weightKg: kilograms, reps: reps,
                       repRange: range.map { .init(start: $0.lowerBound, end: $0.upperBound) },
                       distanceMeters: metres, durationSeconds: seconds)
    }

    private static func exercise(_ id: String, _ sets: [HevyRoutineSet], superset: Double? = nil, rest: Double? = nil) -> HevyRoutineExercise {
        HevyRoutineExercise(title: templates.first { $0.id == id }?.title ?? id, exerciseTemplateID: id, supersetID: superset,
                            restSeconds: rest, sets: sets)
    }

    private static func routine(_ id: String, _ exercises: [HevyRoutineExercise]) -> HevyRoutine {
        HevyRoutine(id: id, title: id, folderID: 1, exercises: exercises)
    }

    private static func bench(_ kilograms: Double?, reps: Double = 8) -> HevyRoutineExercise {
        exercise("BENCH", Array(repeating: set(kilograms, reps), count: 4))
    }

    // MARK: START

    @Test("START offers last time's weight, and the card's levels are worked out from it")
    func offeredWeight() async throws {
        let last = Self.exercise("BENCH", [Self.set(40, 10, .warmup)] + Array(repeating: Self.set(82.5, 8), count: 4))
        func world(_ kilograms: Double) async throws -> World {
            let world = try await World([Self.routine("push", [Self.exercise(
                "BENCH", [Self.set(60, 10, .warmup)] + Array(repeating: Self.set(kilograms, 8), count: 4))])])
            try await world.done("Elsewhere", [last], at: Self.days(-2))
            return world
        }
        let world = try await world(80)
        let start = try await world.start("push")
        #expect(start.exercises[0].targets.map(\.weightKilograms) == [40, 82.5, 82.5, 82.5, 82.5])
        let levels = try #require(try await world.home().suggested?.inReach)
        #expect(!levels.isEmpty && levels.count <= 2)
        // The same routine with those weights typed in Hevy.
        let templates = Dictionary(uniqueKeysWithValues: Self.templates.map { ($0.id!, $0) })
        let typedAndWritten = try await world.forecasts.levelsInReach(
            [Self.routine("push", [last]), Self.routine("push", [Self.exercise("BENCH", [Self.set(60, 10, .warmup), Self.set(20, 8)])])],
            templates: templates, at: Self.now, energy: nil, for: .owner)
        let typed = typedAndWritten[0], written = typedAndWritten[1]
        #expect(levels == Array(typed.prefix(2)) && levels != Array(written.prefix(2)))
    }

    @Test("Repetitions are the routine's, or the bottom of its range, or last time's, or eight")
    func repetitions() async throws {
        let open = Self.exercise("BENCH", [Self.set(80, 5), Self.set(80, range: 6...10), Self.set(80), Self.set(80)])
        let world = try await World([Self.routine("push", [open])])
        #expect(try await world.start("push").exercises[0].targets.map(\.repetitions) == [5, 6, 8, 8])
        #expect(try await !world.start("push").figures.exercises[0].shares.isEmpty)
        try await world.done("push", [Self.exercise("BENCH", [Self.set(80, 5), Self.set(80, 6), Self.set(80, 11)])], at: Self.days(-2))
        #expect(try await world.start("push").exercises[0].targets.map(\.repetitions) == [5, 6, 11, 8])
    }

    @Test("Body weight with a weight hung on it says so, and gives back what was typed")
    func addedWeight() async throws {
        let world = try await World([Self.routine("dips", [Self.exercise("DIP", [Self.set(nil, 8)])])])
        try await world.done("dips", [Self.exercise("DIP", [Self.set(10, 8)])], at: Self.days(-2))
        let start = try await world.start("dips"), dip = start.figures.exercises[0]
        #expect(dip.entryKind == .weightedBodyweight && dip.lastSets[0].weightKilograms == 10 && dip.lastDoneAt == Self.days(-2))
        #expect(start.exercises[0].targets[0].weightKilograms == 10)
        #expect(start.figures.player.bodyMassKilograms == 80)
    }

    @Test("Runs and rides keep their place, say how they are paid, and have no lifting shares")
    func activities() async throws {
        let sprints = Self.exercise("AC1BB830", [Self.set(seconds: 20, metres: 100)], superset: 0)
        let world = try await World([
            Self.routine("mixed", [Self.exercise("BENCH", [Self.set(80, 8)], superset: 0, rest: 90), sprints]),
            Self.routine("cardio", [sprints, Self.exercise("213AB238", [Self.set(seconds: 600)])]),
        ])
        let mixed = try await world.start("mixed")
        #expect(mixed.exercises.map(\.supersetID) == [0, 0] && mixed.exercises.map(\.restSeconds) == [90, nil])
        #expect(mixed.exercises[1].targets == [LoggedSet(kind: "normal", durationSeconds: 20, distanceMetres: 100)])
        #expect(mixed.figures.exercises.map(\.activity) == [nil, .init(type: .running, countsDistance: true)])
        #expect(mixed.figures.exercises.map(\.entryKind) == [.weighted, .distance])
        #expect(mixed.figures.exercises[1].shares.isEmpty && mixed.figures.exercises[0].restSeconds == 90)
        let cardio = try await world.start("cardio")
        #expect(cardio.figures.exercises.map(\.activity) == [.init(type: .running, countsDistance: true), .init(type: .cycling, countsDistance: false)])
        #expect(cardio.exercises.count == 2 && !cardio.figures.player.totalsBefore.isEmpty)
        #expect(try await !world.home().routines.contains { $0.skills.isEmpty })
    }

    @Test("A routine that has gone is not found")
    func gone() async throws {
        await #expect(throws: XPForecastServiceError.routineNotFound) { try await World().start("push") }
    }

    // MARK: START of what was planned, or of what was done

    /// A plan for today, a few `hours` from now, as it was saved then.
    private static func planned(_ id: String, _ routine: HevyRoutine, hours: Double = 9, _ changes: [RoutinePlanOverride] = []) -> XPForecastPlanRecord {
        XPForecastPlanRecord(id: id, routineID: routine.id ?? "", folderTitle: nil, snapshot: routine, plannedAt: now.addingTimeInterval(hours * 3_600),
                             timeZone: "Europe/London", overrides: changes, createdAt: now, updatedAt: now)
    }

    private static func benches(_ count: Int, _ kilograms: Double = 80) -> HevyRoutineExercise {
        exercise("BENCH", Array(repeating: set(kilograms, 8), count: count), rest: 90)
    }

    @Test("The adjusted lift belongs to one account, workout and day, with one visit across devices")
    func plannedRivalBinding() async throws {
        let routine = Self.routine("push", [Self.benches(3)])
        let world = try await World([routine])
        let plans = world.forecasts.store
        for id in ["a", "b"] {
            try await plans.insertPlan(Self.planned(id, routine, [.init(exerciseIndex: 0, setIndex: 0, weightKilograms: 85)]),
                                       for: .owner)
        }
        let start = try await world.start(plan: "a"), second = try await world.start(plan: "b")
        let plan = try #require(start.rivalLiftPlan)
        #expect(start.exercises[0].targets[0].weightKilograms == 85)
        let rival = SQLiteRivalProfileStore(database: world.database)
        let other = try UserID("second")
        let settings = RivalSettings(state: .active, name: "Ash", weeklyLimit: 1)
        let profile = try await rival.save(settings, at: Self.now, for: .owner)
        _ = try await rival.save(settings, at: Self.now, for: other)
        let id = UUID()
        func request(_ workout: UUID, _ lift: RivalLiftPlan?) -> RivalMeetingRequest {
            .init(workoutID: workout, revision: profile.settings.revision, weekStart: profile.weekStart,
                  routineID: start.routineID, scheduled: true, liftPlan: lift)
        }
        let expected = request(id, plan)
        await #expect(throws: RivalError.stale) {
            try await rival.meet(expected, start: start, at: Self.now, for: other)
        }
        let original = try await world.start("push")
        let unadjusted = try RivalLiftPlan(id: plan.id, version: plan.version, exercises: original.exercises)
        await #expect(throws: RivalError.stale) {
            try await rival.meet(request(id, unadjusted), start: start, at: Self.now, for: .owner)
        }
        let meeting = try await rival.meet(expected, start: start, at: Self.now, for: .owner)
        let match = try #require(meeting.match)
        #expect(match.plannedVisit?.workoutID == id)
        #expect(try await rival.meet(expected, start: start, at: Self.now, for: .owner).match == match)
        await #expect(throws: RivalError.unavailable) {
            try await rival.meet(request(UUID(), plan), start: start, at: Self.now, for: .owner)
        }
        await #expect(throws: RivalError.unavailable) {
            try await rival.meet(request(UUID(), second.rivalLiftPlan), start: second, at: Self.now, for: .owner)
        }
        await #expect(throws: RivalError.stale) {
            try await rival.meet(expected, start: start, at: Self.days(1), for: .owner)
        }
        #expect(try await rival.preview(at: Self.now, for: .owner).confirmedTrainingDay == nil)
    }

    @Test("Another player's logged workout causes only a stale invitation and consumes no visit")
    func plannedRivalWorkoutCollision() async throws {
        let routine = Self.routine("push", [Self.benches(3)])
        let world = try await World([routine])
        let other = try UserID("second"), occupied = UUID()
        try await world.database.writer.write { db in
            for (user, letter) in [(UserID.owner, "a"), (other, "b")] {
                try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                    arguments: [user.rawValue, String(repeating: letter, count: 64)])
            }
        }
        let logs = SQLiteLoggedWorkoutStore(database: world.database)
        let sent = LoggedWorkoutSubmission(schemaVersion: 1, id: occupied.uuidString.lowercased(), routineID: nil,
            title: "Private session", startedAt: Self.now.addingTimeInterval(-600), endedAt: Self.now, keepBoth: false,
            exercises: [.init(templateID: "BENCH", title: "Bench", supersetID: nil,
                              sets: [.init(kind: "normal", weightKilograms: 70, repetitions: 8)])])
        let body = try APIJSONCoding.encode(sent)
        #expect(try await logs.record(sent, body: body, receivedAt: Self.now, for: other) == .recorded)

        try await world.forecasts.store.insertPlan(Self.planned("a", routine), for: .owner)
        let start = try await world.start(plan: "a")
        let plan = try #require(start.rivalLiftPlan)
        let rival = SQLiteRivalProfileStore(database: world.database)
        let profile = try await rival.save(.init(state: .active, weeklyLimit: 1), at: Self.now, for: .owner)
        func request(_ workout: UUID) -> RivalMeetingRequest {
            .init(workoutID: workout, revision: profile.settings.revision, weekStart: profile.weekStart,
                  routineID: start.routineID, scheduled: true, liftPlan: plan)
        }
        await #expect(throws: RivalError.stale) {
            try await rival.meet(request(occupied), start: start, at: Self.now, for: .owner)
        }
        let after = try await rival.preview(at: Self.now, for: .owner)
        #expect(after.meetingsThisWeek == 0 && after.match == nil && after.confirmedTrainingDay == nil)
        #expect(try await logs.recording(of: sent.id, body: body, for: other) == .duplicate)
        #expect(try await logs.recording(of: sent.id, body: body, for: .owner) == .conflict)

        let fresh = UUID()
        let joined = try await rival.meet(request(fresh), start: start, at: Self.now, for: .owner)
        #expect(joined.meetingsThisWeek == 1 && joined.match?.plannedVisit?.workoutID == fresh)
        #expect(try await rival.preview(at: Self.now, for: other).meetingsThisWeek == 0)
    }

    @Test("Only consenting practice on the unchanged plan settles, even if the workout is retried or Energy is late",
          arguments: ["accepted", "declined", "edited", "removed", "paused", "oldServer"])
    func plannedRivalSettlement(_ scenario: String) async throws {
        let routine = Self.routine("push", [Self.benches(3)])
        let world = try await World([routine])
        try await SQLiteAccountStore(database: world.database).prepareOwner(readKey: "planned-rival-test", at: Self.now)
        let plans = world.forecasts.store
        try await plans.insertPlan(Self.planned("a", routine), for: .owner)
        let start = try await world.start(plan: "a"), id = UUID()
        let rival = SQLiteRivalProfileStore(database: world.database)
        let profile = try await rival.save(.init(state: .active), at: Self.now, for: .owner)
        let request = RivalMeetingRequest(workoutID: id, revision: profile.settings.revision, weekStart: profile.weekStart,
            routineID: start.routineID, scheduled: true, liftPlan: start.rivalLiftPlan)
        let meeting = try await rival.meet(request, start: start, at: Self.now, for: .owner)
        let match = try #require(meeting.match)
        var workout = LiveWorkout(start, id: id, at: Self.now)
        workout.join(match)
        if scenario == "declined" { workout.trainSolo() } else { workout.acceptRookMatch() }
        try workout.log(.repetitions(8), at: Self.now.addingTimeInterval(30))
        let draft = try #require(workout.submission(finishedAt: Self.now.addingTimeInterval(120), keepBoth: false))
        #expect((draft.rookPlanReceipt != nil) == (scenario != "declined"))
        let finished = try APIJSONCoding.encode(draft)
        let body = scenario == "oldServer" ? try #require(LoggedWorkoutSubmission.withoutRookPractice(finished)) : finished
        let sent = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: body)
        #expect(sent.planID == "a")
        if scenario == "edited" {
            #expect(try await plans.replacePlan(Self.planned("a", routine, hours: 4), for: .owner))
        } else if scenario == "removed" {
            #expect(try await plans.deletePlan(id: "a", for: .owner))
        } else if scenario == "paused" {
            _ = try await rival.save(.init(revision: profile.settings.revision, state: .paused), at: Self.now, for: .owner)
        }
        if ["edited", "removed", "paused"].contains(scenario) {
            await #expect(throws: RivalError.stale) {
                try await rival.meet(request, start: start, at: Self.now, for: .owner)
            }
        }
        let logs = SQLiteLoggedWorkoutStore(database: world.database)
        #expect(try await logs.record(sent, body: body, receivedAt: sent.endedAt, for: .owner) == .recorded)
        if scenario == "accepted" { #expect(try await plans.deletePlan(id: "a", for: .owner)) }
        #expect(try await logs.record(sent, body: body, receivedAt: sent.endedAt, for: .owner) == .duplicate)
        let key = LoggedWorkouts.workoutID(for: sent.id)
        try await world.database.writer.write { db in
            try recordRookPractice(workoutID: key, at: sent.endedAt, in: db, for: .owner)
            try recordRookPractice(workoutID: key, at: sent.endedAt, in: db, for: .owner)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM rook_result") == 0)
        }
        let after = try await rival.preview(at: sent.endedAt, for: .owner)
        #expect(after.confirmedTrainingDay == (scenario == "accepted" ? sent.endedAt : nil))
    }

    @Test("START does the plan with the changes made for its day, and what is sent names the plan")
    func theDaysChangesAreStarted() async throws {
        let world = try await World([Self.routine("push", [Self.benches(3), Self.exercise("EC2510CD", [Self.set(seconds: 40)])])])
        let id = try await world.forecasts.createPlan(
            .init(routineID: "push", plannedAt: Self.now.addingTimeInterval(3_600), timeZone: "Europe/London"), for: .owner).id
        _ = try await world.forecasts.updatePlan(id: id, .init(
            plannedAt: Self.now.addingTimeInterval(3_600), timeZone: "Europe/London", overrides: [
                .init(exerciseIndex: 0, setIndex: 0, weightKilograms: 82.5, repetitions: 8, kind: "normal"),
                .init(exerciseIndex: 0, setIndex: 1, weightKilograms: nil, repetitions: 5, kind: "failure"),
                .init(exerciseIndex: 0, setIndex: 3, weightKilograms: nil, repetitions: 6, kind: nil),
                .init(exerciseIndex: 1, setIndex: 0, weightKilograms: nil, repetitions: 10, kind: nil),
            ], refreshSource: false), for: .owner)
        let start = try await world.start(plan: id), bench = start.exercises[0].targets
        #expect(start.planID == id && start.routineID == "push" && start.title == "push" && start.exercises[0].restSeconds == 90)
        #expect(bench.map(\.weightKilograms) == [82.5, 80, 80, 80] && bench.map(\.repetitions) == [8, 5, 8, 6])
        #expect(bench.map(\.kind) == ["normal", "failure", "normal", "normal"])
        // A hold is planned in repetitions, and done by the clock.
        let tempo = try #require(world.forecasts.scoringVersion.lifting.holdSecondsPerRepetition)
        #expect(start.exercises[1].targets.map(\.durationSeconds) == [10 * tempo] && start.exercises[1].targets[0].repetitions == nil)
        // The routine itself is not changed, nor what its own START begins.
        #expect(start.document?.exercises[0].sets.map(\.set.weightKilograms) == [80, 80, 80])
        let own = try await world.start("push")
        #expect(own.planID == nil && own.exercises[0].targets.map(\.weightKilograms) == [80, 80, 80])

        var workout = LiveWorkout(start, id: UUID(), at: Self.now)
        try workout.log(.repetitions(8), at: Self.now)
        #expect(workout.submission(finishedAt: Self.now, keepBoth: false)?.planID == id)
        #expect(start.carrying(start.routine).planID == id)
    }

    @Test("The changes follow their exercise in a routine changed since, and go with sets that are no longer there")
    func aChangedRoutineTakesThemAlong() async throws {
        let dip = Self.exercise("DIP", [Self.set(10, 8)]), heavier = RoutinePlanOverride(exerciseIndex: 0, setIndex: 0, weightKilograms: 82.5)
        let world = try await World([Self.routine("push", [dip, Self.benches(3)])])
        for (id, sets, first) in [("same", 3, 82.5), ("fewer", 4, 80)] {
            try await world.forecasts.store.insertPlan(Self.planned(id, Self.routine("push", [Self.benches(sets)]), [heavier]), for: .owner)
            let start = try await world.start(plan: id)
            #expect(start.exercises.map(\.templateID) == ["DIP", "BENCH"], "\(id)")
            #expect(start.exercises.map { $0.targets.map(\.weightKilograms) } == [[10], [first, 80, 80]], "\(id)")
        }
    }

    @Test("A plan whose routine has been deleted is still named, and starts its own copy with the weights last lifted")
    func aDeletedRoutineStillStarts() async throws {
        let world = try await World([Self.routine("legs", [Self.exercise("DIP", [Self.set(10, 8)])])])
        try await world.done("Elsewhere", [Self.benches(3, 85)], at: Self.days(-2))
        try await world.forecasts.store.insertPlan(
            Self.planned("p", Self.routine("push", [Self.benches(3)]), [.init(exerciseIndex: 0, setIndex: 0, weightKilograms: 82.5)]), for: .owner)
        let home = try await world.home(), plan = try #require(home.planned?.first)
        #expect(home.planned?.count == 1 && plan.planID == "p" && plan.routineID == nil && plan.pastSessionID == nil && plan.title == "push")
        #expect(home.suggested?.routineID == "legs", "an older app has only routines to open on")
        let start = try await world.start(plan: "p")
        #expect(start.planID == "p" && start.routineID.isEmpty && start.title == "push" && start.lastXP == nil)
        #expect(start.exercises[0].targets.map(\.weightKilograms) == [82.5, 85, 85] && start.exercises[0].restSeconds == 90)
        #expect(LiveWorkout(start, id: UUID(), at: Self.now).routineID == nil)
        // Its page has no routine to save, and starts what START does.
        #expect(start.document?.id == "" && start.carrying(start.routine).exercises == start.exercises)
    }

    @Test("Today's plans are named in their order with the week's XP, and only those still waiting")
    func twoToday() async throws {
        let world = try await World([Self.routine("push", [Self.benches(3)]), Self.routine("dips", [Self.exercise("DIP", [Self.set(10, 8)])])])
        #expect(try await world.home().planned == [])
        func plan(_ routineID: String, hours: Double) async throws -> String {
            try await world.forecasts.createPlan(
                .init(routineID: routineID, plannedAt: Self.now.addingTimeInterval(hours * 3_600), timeZone: "Europe/London"), for: .owner).id
        }
        let evening = try await plan("dips", hours: 9), morning = try await plan("push", hours: 1)
        _ = try await plan("push", hours: 30)
        _ = try await world.forecasts.updatePlan(id: morning, .init(
            plannedAt: Self.now.addingTimeInterval(3_600), timeZone: "Europe/London",
            overrides: [.init(exerciseIndex: 0, setIndex: 0, weightKilograms: 100, repetitions: 8, kind: "normal")], refreshSource: false), for: .owner)
        let home = try await world.home(), planned = try #require(home.planned)
        #expect(planned.map(\.planID) == [morning, evening] && planned.map(\.routineID) == ["push", "dips"] && planned.map(\.title) == ["push", "dips"])
        #expect(planned.map(\.plannedAt) == [1, 9].map { Self.now.addingTimeInterval($0 * 3_600) } && home.suggested?.routineID == "push")
        let week = try await world.forecasts.forecast(
            from: Self.days(-3), to: Self.days(4), timeZone: "Europe/London", energy: nil, for: .owner).sessions
        for (plan, session) in zip(planned, week) {
            let xp = try #require(plan.xp)
            #expect(plan.planID == session.planID && abs(xp - session.xp) < 1e-6 && session.xp > 0)
        }
        // It settles only a plan that was made by the time it ended.
        try await world.done("push", [Self.benches(3)], at: Self.now)
        world.clock.now += 60
        let after = try await world.home()
        #expect(after.planned?.map(\.planID) == [evening] && after.suggested?.routineID == "dips")
    }

    @Test("A past workout starts again with its own sets and repetitions, at the weights last lifted")
    func aPastWorkoutAgain() async throws {
        let world = try await World([Self.routine("push", [Self.benches(3)])])
        let fives = Self.exercise("BENCH", Array(repeating: Self.set(80, 5), count: 4))
        try await world.done("push", [fives], at: Self.days(-3))
        try await world.done("Elsewhere", [Self.benches(4, 90)], at: Self.days(-1))
        let id = "workout:push-\(Self.days(-3).timeIntervalSince1970)", start = try await world.start(past: id)
        #expect(start.exercises[0].targets.map(\.repetitions) == [5, 5, 5, 5] && start.exercises[0].targets.map(\.weightKilograms) == [90, 90, 90, 90])
        // It is a "last time" of the routine Hevy calls the same, whose rest it takes too.
        #expect(start.routineID == "push" && start.planID == nil && start.lastXP != nil && start.exercises[0].restSeconds == 90)
        #expect(start.document?.id == "")
        #expect(try await world.start(past: "workout:Elsewhere-\(Self.days(-1).timeIntervalSince1970)").routineID.isEmpty)
        await #expect(throws: XPForecastServiceError.pastSessionNotFound) { try await world.start(past: "workout:nobody") }

        // Planned for today, it is named as the past workout it is.
        let plan = try await world.forecasts.createPlan(
            .init(pastSessionID: id, plannedAt: Self.now.addingTimeInterval(3_600), timeZone: "Europe/London"), for: .owner).id
        let home = try await world.home(), named = try #require(home.planned?.first)
        #expect(named.planID == plan && named.pastSessionID == id && named.routineID == nil && home.suggested?.routineID == "push")
        let again = try await world.start(plan: plan)
        #expect(again.planID == plan && again.routineID == "push" && again.exercises == start.exercises)
    }

    @Test("Nobody starts another player's plan or past workout")
    func anothersPlan() async throws {
        let world = try await World([Self.routine("push", [Self.benches(3)])]), friend = try UserID("friend")
        try await world.done("push", [Self.benches(3)], at: Self.days(-3))
        try await world.forecasts.store.insertPlan(Self.planned("p", Self.routine("push", [Self.benches(3)])), for: .owner)
        #expect(try await world.start(plan: "p").planID == "p")
        await #expect(throws: XPForecastServiceError.planNotFound) { try await world.train.start(planID: "p", energy: nil, for: friend) }
        await #expect(throws: XPForecastServiceError.pastSessionNotFound) {
            try await world.train.start(pastSessionID: "workout:push-\(Self.days(-3).timeIntervalSince1970)", energy: nil, for: friend)
        }
    }

    // MARK: Figures

    @Test("The figures price a lift as the server then pays it")
    func pricesALift() async throws {
        let world = try await World()
        try await world.done("Before", [Self.bench(80)], at: Self.days(-3))
        try await world.done("Dips", [Self.exercise("DIP", [Self.set(10, 8)])], at: Self.days(-2))
        let figures = try await world.figures(["BENCH", "DIP"], startedAt: Self.now.addingTimeInterval(-3_600)), player = figures.player
        let sets = [("BENCH", 82.5), ("DIP", 95.0)]
        let priced = try XPForecastScoringContextPayload(
            scoringVersion: player.scoringVersion, occurredAt: player.instant, bodyMassKilograms: 80, energyMultiplier: player.energyMultiplier,
            trainingMultiplier: player.trainingMultiplier, comebackMultiplier: player.comebackMultiplier,
            drinkMultiplier: player.drinkMultiplier, totalsBefore: player.totalsBefore,
            rollingBests: figures.exercises.compactMap(\.rollingBest), modifiers: figures.exercises.flatMap(\.modifiers),
            exercises: zip(figures.exercises, sets).map { figure, set in
                .init(id: figure.templateID, attribution: figure.shares,
                      sets: [.init(weightKilograms: set.1, repetitions: 8, kind: "normal")])
            }).credited().total
        try await world.done("Now", [Self.exercise("BENCH", [Self.set(82.5, 8)]), Self.exercise("DIP", [Self.set(15, 8)])], at: Self.now)
        let paid = try #require(try await world.stores.workoutHistory.workout(id: "Now-\(Self.now.timeIntervalSince1970)", for: .owner))
        let total = paid.totalXP + WorkoutSkillTileFigure.bonusXP(attributions: paid.attributions, bonus: paid.bonusAttributions)
        #expect(total > 0 && abs(priced - total) < 1e-6)
    }

    @Test("The marks a set has to beat come with START and the figures, from the player's own history once all of it is read")
    func recordMarks() async throws {
        let world = try await World([HevyRoutine(id: "push", title: "Push", folderID: 1, exercises: [Self.bench(80), Self.exercise("DIP", [Self.set(10, 8)])])])
        try await world.done("Before", [Self.bench(80)], at: Self.days(-3))
        let lifts = SQLiteLiftHistoryImportStore(database: world.database), day = TimeInterval(86_400)
        func press(_ id: String, _ kilograms: Double) throws -> HistoricalWorkout {
            try HistoricalWorkout(workoutID: id, endedAt: Self.days(-30), exercises: [
                HistoricalExercise(index: 0, title: "Bench", templateID: "BENCH", sets: [
                    HistoricalSet(index: 0, setType: "normal", weightKilograms: kilograms, repetitions: 5)])])
        }
        _ = try await lifts.acceptPage([press("old", 100)], page: 1, pageCount: 1, cutoff: Self.now, at: Self.now, for: .owner)
        #expect(try await world.start("push").figures.exercises.allSatisfy { $0.marks == nil })
        try await lifts.complete(at: Self.now.addingTimeInterval(day), for: .owner)
        _ = try await lifts.acceptPage([press("theirs", 200)], page: 1, pageCount: 1, cutoff: Self.now, at: Self.now, for: UserID("friend"))

        let started = try await world.start("push").figures.exercises, asked = try await world.figures(["BENCH", "DIP"]).exercises
        for exercises in [started, asked] {
            #expect(exercises.first { $0.templateID == "BENCH" }?.marks?.standing?.heaviestKilograms == 100)
            #expect(exercises.first { $0.templateID == "DIP" }?.marks == nil)
        }
    }

    @Test("What a rest may say of a lift's past comes with START and the figures: of that exercise alone, and once all of it is read")
    func liftsPast() async throws {
        let world = try await World([Self.routine("push", [Self.bench(80), Self.exercise("OWN-PRESS", [Self.set(40, 8)]), Self.exercise("DIP", [Self.set(10, 8)])])])
        try await world.done("Before", [Self.bench(80), Self.exercise("DIP", [Self.set(10, 8)])], at: Self.days(-7))
        try await world.done("Earlier today", [Self.bench(100)], at: Self.now.addingTimeInterval(-3_600))
        let lifts = SQLiteLiftHistoryImportStore(database: world.database)
        func press(_ id: String, daysAgo: Double, _ template: String, _ kilograms: Double) throws -> HistoricalWorkout {
            try HistoricalWorkout(workoutID: id, endedAt: Self.days(-daysAgo), exercises: [
                HistoricalExercise(index: 0, title: template, templateID: template, sets: [
                    HistoricalSet(index: 0, setType: "warmup", weightKilograms: 200, repetitions: 5),
                    HistoricalSet(index: 1, setType: "normal", weightKilograms: kilograms, repetitions: 5)])])
        }
        let own = try [press("first", daysAgo: 200, "BENCH", 60), press("second", daysAgo: 100, "BENCH", 90), press("other", daysAgo: 50, "OWN-PRESS", 120)]
        _ = try await lifts.acceptPage(own, page: 1, pageCount: 1, cutoff: Self.now, at: Self.now, for: .owner)
        #expect(try await world.start("push").figures.exercises.allSatisfy { $0.marks == nil })
        try await lifts.complete(at: Self.now, for: .owner)
        _ = try await lifts.acceptPage([press("theirs", daysAgo: 20, "BENCH", 150)], page: 1, pageCount: 1, cutoff: Self.now, at: Self.now, for: UserID("friend"))

        let started = try await world.start("push").figures.exercises, asked = try await world.figures(["BENCH", "DIP", "OWN-PRESS"]).exercises
        for exercises in [started, asked] {
            func history(_ id: String) -> [String: LiftHistoryFact] {
                Dictionary((exercises.first { $0.templateID == id }?.marks?.history ?? []).map { ($0.kind, $0) }) { first, _ in first }
            }
            let bench = history("BENCH")
            #expect(Set(bench.keys) == ["bestSet", "addedSinceFirst", "firstTime"])
            #expect(bench["bestSet"]?.weightKilograms == 90 && bench["addedSinceFirst"]?.weightKilograms == 20 && bench["firstTime"]?.repetitions == 5)
            #expect(Set(history("OWN-PRESS").keys) == ["longGap", "lastTime"] && history("DIP").isEmpty)
        }
    }

    @Test("A routine's card has the record its sets come near, by the movement's name, once all the history is read")
    func recordInReach() async throws {
        let world = try await World([
            HevyRoutine(id: "push", title: "Push", folderID: 1, exercises: [
                Self.exercise("DIP", [Self.set(10, 8)]), Self.exercise("BENCH", [Self.set(80, 10, .warmup), Self.set(80, 8), Self.set(80, 8)])]),
            HevyRoutine(id: "easy", title: "Easy", folderID: 1, exercises: [Self.exercise("OWN-PRESS", [Self.set(40, 8)])])])
        try await world.done("Before", [Self.exercise("BENCH", [Self.set(80, 8), Self.set(80, 8)])], at: Self.days(-3))
        func reach(_ id: String) async throws -> TrainRecordInReach? { try await world.home().routines.first { $0.routineID == id }?.recordInReach }
        #expect(try await reach("push") == nil)
        try await SQLiteLiftHistoryImportStore(database: world.database).complete(at: Self.now, for: .owner)
        #expect(try await reach("push") == .init(templateID: "BENCH", title: "Bench Press", weightKilograms: 80, repetitions: 9))
        #expect(try await reach("easy") == nil)
    }

    @Test("Exercises of the player's own: one reviewed only as loaded work, one refused, one nobody knows")
    func ownExercises() async throws {
        let figures = try await World(outfits: .live).figures(["OWN-PRESS", "OWN-FLOW", "nobody", "OWN-PRESS"]).exercises
        #expect(figures.map(\.templateID) == ["OWN-PRESS", "OWN-FLOW", "nobody"])
        #expect(figures.map(\.needsWeight) == [true, false, false])
        #expect(figures.map(\.shares.isEmpty) == [false, true, true])
        #expect(figures.map(\.activity) == [nil, nil, nil])
    }

    @Test("Figures with no exercises are the player's own, and more than forty are refused")
    func bounds() async throws {
        let world = try await World()
        let empty = try await world.figures()
        #expect(empty.exercises.isEmpty && empty.player.totalsBefore.count == Skill.allCases.count)
        await #expect(throws: XPForecastServiceError.invalidRequest("ids")) { try await world.figures((0...40).map { "e\($0)" }) }
    }

    @Test("They are true for the moment asked, if that is within a day")
    func moments() async throws {
        let world = try await World()
        for (asked, answered) in [(-1_200.0, -1_200.0), (100, 100), (121, 0), (-86_401, 0)] {
            #expect(try await world.figures(["BENCH"], at: Self.now.addingTimeInterval(asked)).player.instant
                == Self.now.addingTimeInterval(answered), "\(asked)")
        }
        #expect(try await world.figures().player.instant == Self.now)
    }

    @Test("Outfits score under the version for outfits")
    func outfits() async throws {
        #expect(try await World(outfits: .live).figures().player.scoringVersion == ScoringVersion.withOutfits.id)
    }

    @Test("What worn Endurance gear adds to a run is in the figures, where gear counts", arguments: [true, false])
    func skillGear(engine: Bool) async throws {
        let world = try await World(outfits: engine ? .live : nil)
        #expect(try await world.figures().player.skillGear == nil)
        try await world.database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at) VALUES
                    ('owner', 'rope_sandals', 1, 'feet', 0), ('owner', 'fellrunners_vest', 1, 'body', 0)
                """)
        }
        // The vest asks for Endurance 20, and the player is at 1.
        let worn = try await world.figures().player.skillGear
        #expect(worn == (engine ? [SkillGearBoost(skill: .prayer, activity: nil, multiplier: 1.01)] : nil))
    }

    @Test("A waiting drink and a comeback are in the figures")
    func bonuses() async throws {
        let world = try await World()
        #expect(try await world.figures().player.drinkMultiplier == nil)
        try await SQLiteComebackStore(database: world.database).configure(enabled: true, at: Self.days(-100))
        try await world.done("Before", [Self.bench(80)], at: Self.days(-8))
        try await world.database.writer.write { try bagAdjust($0, item: "creatine_shake", by: 1, at: Self.now, for: .owner) }
        _ = try await SQLiteItemDrinkStore(database: world.database)
            .drink(ItemDrinkRequest(requestID: UUID().uuidString, itemID: "creatine_shake"), at: Self.now, for: .owner)
        let player = try await world.figures().player
        #expect(player.comebackMultiplier == 2 && player.drinkMultiplier == 1.1 && player.trainingMultiplier == nil)
    }

    @Test("A gap that was ten minutes short when the workout started stays short")
    func shortGap() async throws {
        let world = try await World()
        try await SQLiteComebackStore(database: world.database).configure(enabled: true, at: Self.days(-100))
        try await world.done("Before", [Self.bench(80)], at: Self.days(-7).addingTimeInterval(-1_800))
        #expect(try await world.figures(startedAt: Self.now.addingTimeInterval(-2_400), at: Self.now).player.comebackMultiplier == nil)
        #expect(try await world.figures(startedAt: Self.now.addingTimeInterval(-600), at: Self.now).player.comebackMultiplier == 2)
    }

    @Test("A workout that starts or ends in a bonus weekend has it", arguments: [
        ("2026-10-09T23:50:00Z", "2026-10-10T00:10:00Z", 1.5), ("2026-10-11T23:30:00Z", "2026-10-12T00:10:00Z", 1.5),
        ("2026-10-09T22:50:00Z", "2026-10-09T23:50:00Z", nil),
    ])
    func weekend(started: String, ended: String, multiplier: Double?) async throws {
        let end = Self.instant(ended)
        let world = try await World(weekend: BonusWeekend(startsAt: Self.instant("2026-10-10T00:00:00Z")), now: end)
        #expect(try await world.figures(startedAt: Self.instant(started), at: end).player.trainingMultiplier == multiplier)
    }

    @Test("The day's stretching so far is what the server counts when it pays the next, by London's midnight")
    func stretchingEarlier() async throws {
        func stretch(_ minutes: Double) -> HevyRoutineExercise { Self.exercise("EC2510CD", [Self.set(seconds: minutes * 60)]) }
        // Twenty past midnight in London, and still the day before in UTC.
        let end = Self.instant("2026-10-07T23:20:00Z")
        let world = try await World(now: end)
        #expect(try await world.figures().player.flexibilityMinutesEarlierToday == 0)
        try await world.done("Evening", [stretch(60)], at: Self.instant("2026-10-07T22:30:00Z"))
        try await world.done("Late", [Self.bench(80), stretch(40)], at: Self.instant("2026-10-07T23:05:00Z"))
        for (asked, minutes) in [("2026-10-07T22:30:00Z", 0.0), ("2026-10-07T22:50:00Z", 60), ("2026-10-07T23:05:00Z", 0), ("2026-10-07T23:20:00Z", 40)] {
            #expect(try await world.figures(at: Self.instant(asked)).player.flexibilityMinutesEarlierToday == minutes, "\(asked)")
        }
        let player = try await world.figures(["EC2510CD"], startedAt: end.addingTimeInterval(-4_500), at: end).player
        try await world.done("Later", [stretch(75)], at: end, minutes: 75)
        let paid = try #require(try await world.database.writer.read {
            try Double.fetchOne($0, sql: "SELECT founding_base_xp FROM activity WHERE occurred_at = ?", arguments: [end.timeIntervalSince1970])
        })
        func priced(earlier: Double) throws -> Double {
            try ActivityScoring.score(
                ActivityEvidence(activity: .yoga, source: .hevy, activeSeconds: 4_500, flexibilityMinutesEarlierToday: earlier),
                version: #require(ScoringVersion.supported(id: player.scoringVersion))).baseXP
        }
        #expect(try abs(priced(earlier: player.flexibilityMinutesEarlierToday) - paid) < 1e-6)
        #expect(try priced(earlier: 0) > paid + 1)
    }

    @Test("The day's stretching keeps London's day when the clocks change, and is one player's own", arguments: [
        // The clocks go back at 01:00 UTC on 25 October: that day lasts 25 hours.
        ("2026-10-24T23:10:00Z", "2026-10-25T23:50:00Z", 50.0), ("2026-10-25T23:50:00Z", "2026-10-26T00:10:00Z", 0),
        // They go forward on 28 March: that day ends at 23:00 UTC.
        ("2027-03-28T00:05:00Z", "2027-03-28T22:50:00Z", 50), ("2027-03-28T22:50:00Z", "2027-03-28T23:10:00Z", 0),
    ])
    func stretchingWhenTheClocksChange(first: String, next: String, minutes: Double) async throws {
        let end = Self.instant(next), world = try await World(now: end), somebodyElse = try UserID("someone-else")
        try await world.done("First", [Self.exercise("EC2510CD", [Self.set(seconds: 3_000)])], at: Self.instant(first))
        #expect(try await world.figures(at: end).player.flexibilityMinutesEarlierToday == minutes)
        #expect(try await world.train.figures(ids: [], startedAt: nil, at: end, energy: nil, for: somebodyElse)
            .player.flexibilityMinutesEarlierToday == 0)
    }

    @Test("The Log reads the originals once, even with a new best and a comparison beyond the page")
    func logReadsOriginalsOnce() async throws {
        let world = try await World([Self.routine("push", [Self.bench(80)])])
        try await world.done("push", [Self.bench(80)], at: Self.days(-4))
        try await world.done("push", [Self.bench(90)], at: Self.days(-2))
        try await SQLiteLiftHistoryImportStore(database: world.database).complete(at: Self.now, for: .owner)
        let history = world.stores.workoutHistory
        let both = try await history.recentWorkouts(limit: 2, for: .owner)
        try #require(both.count == 2)
        let expected = WorkoutPourPlan.gainOnLastTime(total: both[0].totalXPIncludingMuscleMemory,
                                                       last: both[1].totalXPIncludingMuscleMemory)
        struct Idle: WorkoutProcessor { func process(workoutID: String) async throws {} }
        let key = "read-workout-comparison-for-testing"
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "test-webhook"),
            ledger: InMemoryIngestLedger(), processor: Idle(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let app = Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(), readAPIKey: key,
            workoutHistory: history, workoutHistoryConstants: .init(recentWorkoutLimit: 1),
            liftRecords: world.stores.liftRecords, liftHistoryEnabled: true, train: world.train))
        try await app.test(.router) { client in
            let queries = try await tracedStatements(world.database) {
                let result = try await client.execute(uri: "/workouts", method: .get, headers: [.authorization: key])
                #expect(result.status == .ok)
                let rows = try JSONDecoder().decode(WorkoutListPayload.self, from: Data(buffer: result.body)).workouts
                #expect(rows.map(\.id) == [both[0].id])
                let latest = try #require(rows.first)
                #expect(latest.hasNewBest)
                #expect(latest.comparison?.lastEndedAt == Self.days(-4))
                #expect(latest.comparison?.gain == expected)
            }
            #expect(queries.count { $0.contains("FROM energy_history_origin_amount") } == 1)
        }
    }

    @Test("An unavailable comparison leaves a confirmed best alone and checks only the remaining rows")
    func comparisonUnavailable() async throws {
        struct Unavailable: Error {}
        let world = try await World(nil)
        let replies = ComparisonReplies(train: world.train, tracks: nil, logger: .init(label: "comparison-test"))
        let rows = ["best", "other"].map {
            WorkoutSummaryPayload(id: $0, title: "Lift", startedAt: nil, endedAt: Self.now,
                                  exerciseCount: 1, attributions: [], detailsAvailable: true)
        }
        try await confirmation("Only the second workout needs a further check") { checked in
            var page = WorkoutHistoryPage(workouts: rows, classify: { ids in
                if ids == ["best"] { return [] }
                #expect(ids == ["other"])
                checked()
                throw Unavailable()
            }, previousTotals: { _ in [:] })
            let frozen = try await page.frozenWorkoutIDs(among: ["best"])
            page.workouts[0].hasNewBest = !frozen.contains("best")
            await replies.add(to: &page, for: Caller(user: .owner, signInID: nil))
            #expect(page.workouts.map(\.hasNewBest) == [true, false])
            #expect(page.workouts.allSatisfy { $0.comparison == nil })
        }
    }

    // MARK: The tab

    @Test("The card says how long the routine takes and all that it brought, its run included")
    func lastTime() async throws {
        let session = [Self.bench(80), Self.exercise("AC1BB830", [Self.set(seconds: 1_200, metres: 4_000)])]
        let world = try await World([Self.routine("push", session)])
        for (index, minutes) in [90.0, 40, 61, 50].enumerated() {
            try await world.done("push", index == 3 ? session : [Self.bench(80)], at: Self.days(Double(index) * 2 - 8), minutes: minutes)
        }
        let card = try #require(try await world.home().routines.first)
        #expect(card.minutes == 50 && card.lastDoneAt == Self.days(-2) && card.exerciseCount == 2 && card.setCount == 5)
        let brought = try await world.database.writer.read { db in
            try Double.fetchOne(db, sql: """
                SELECT (SELECT SUM(xp) FROM xp_event WHERE occurred_at = :end) +
                    COALESCE((SELECT SUM(xp_bonus) FROM muscle_memory_event WHERE occurred_at = :end), 0)
                """, arguments: ["end": Self.days(-2).timeIntervalSince1970])!
        }
        #expect(abs(try #require(card.lastXP) - brought) < 1e-6)
        let detail = try #require(try await world.stores.workoutHistory.workout(
            id: "push-\(Self.days(-2).timeIntervalSince1970)", for: .owner))
        #expect(card.lastXP! > detail.totalXP + 1)
        #expect(try await world.start("push").lastXP == card.lastXP)
    }

    @Test("Last time's XP is the Log's, with the muscle memory on its run")
    func lastTimeAfterFading() async throws {
        let run = Self.exercise("AC1BB830", [Self.set(seconds: 3_600, metres: 12_000)])
        let world = try await World([Self.routine("push", [Self.bench(80), run]), Self.routine("run", [run])])
        for day in 0..<6 { try await world.done("Before", [Self.bench(80), run], at: Self.days(Double(day) - 200)) }
        // The Log carries muscle memory once any entry of it is saved.
        try await world.database.writer.write { db throws in
            let source = EnergyHistorySource(kind: "award", id: "Before-\(Self.days(-200).timeIntervalSince1970)", capturedAt: Self.days(-4))
            #expect(try captureInitialEnergyHistory(source: source, in: db, for: .owner))
        }
        for (day, title, session) in [(-3.0, "push", [Self.bench(80), run]), (-2, "run", [run])] {
            try await world.done(title, session, at: Self.days(day))
            let id = "\(title)-\(Self.days(day).timeIntervalSince1970)"
            let log = try #require(try await world.stores.workoutHistory.recentWorkouts(limit: 20, for: .owner).first { $0.id == id })
            let page = try #require(try await world.stores.workoutHistory.workout(id: id, for: .owner))
            let credited = (page.activities ?? []).flatMap(\.credited).reduce(0) { $0 + $1.xp }
            let liftsMemory = WorkoutSkillTileFigure.bonusXP(attributions: page.attributions, bonus: page.bonusAttributions)
            #expect(log.totalXPIncludingMuscleMemory > page.totalXP + liftsMemory + credited + 1, "without memory on the run this proves nothing")
            let card = try #require(try await world.home().routines.first { $0.routineID == title })
            #expect(abs(try #require(card.lastXP) - log.totalXPIncludingMuscleMemory) < 1e-6, "home, \(title)")
            #expect(abs(try #require(try await world.start(title).lastXP) - log.totalXPIncludingMuscleMemory) < 1e-6, "start, \(title)")
        }
    }

    @Test("Last time's XP is the Log's under the live Energy rules, for every sort of workout, corrected or deleted")
    func lastTimeOfEverySort() async throws {
        let run = Self.exercise("AC1BB830", [Self.set(seconds: 1_800, metres: 6_000)])
        let spin = Self.exercise("213AB238", [Self.set(seconds: 1_200)]), stretch = Self.exercise("EC2510CD", [Self.set(seconds: 1_200)])
        let routines = [("lift", [Self.bench(80)]), ("spin", [spin]), ("stretch", [stretch]), ("twice", [run, run]),
                        ("all", [run, Self.bench(80), spin, stretch, run])]
        let world = try await World(routines.map { Self.routine($0.0, $0.1) }, policy: .energyEvidence)
        for day in 0..<4 { try await world.done("Before", routines[4].1, at: Self.days(Double(day) - 200)) }
        for start in [-6.0, -3] {
            for (index, routine) in routines.enumerated() {
                try await world.done(routine.0, routine.1, at: Self.days(start + Double(index) / 4))
            }
        }
        func compare(_ when: String) async throws {
            let log = try await world.stores.workoutHistory.recentWorkouts(limit: 50, for: .owner)
            let cards = try await world.home().routines
            for (title, _) in routines {
                let logged = log.filter { $0.title == title }.max { $0.endedAt < $1.endedAt }?.totalXPIncludingMuscleMemory
                let card = try #require(cards.first { $0.routineID == title }).lastXP, start = try await world.start(title).lastXP
                #expect((logged == nil) == (when == "both deleted" && title == "all"))
                // Apart, because the Linux compiler gives up on them as one sum.
                #expect((logged == nil) == (card == nil), "\(when), \(title)")
                #expect(abs((logged ?? 0) - (card ?? 0)) < 1e-6, "\(when), \(title)")
                #expect(start == card, "\(when), \(title)")
            }
        }
        try await compare("as done")
        try await world.done("all", [run, Self.bench(100), spin, stretch], at: Self.days(-2), corrected: true)
        try await compare("corrected")
        for (day, when) in [(-2.0, "deleted"), (-5, "both deleted")] {
            #expect(try await world.stores.workoutHistory.removeWorkout(id: "all-\(Self.days(day).timeIntervalSince1970)", for: .owner))
            try await compare(when)
        }
    }

    @Test("It suggests today's plan, else what was done longest ago, else the first")
    func suggested() async throws {
        let world = try await World(["a", "b", "c"].map { Self.routine($0, [Self.bench(80)]) })
        #expect(try await world.home().suggested?.routineID == "a")
        try await world.done("b", [Self.bench(80)], at: Self.days(-3))
        try await world.done("c", [Self.bench(80)], at: Self.days(-2))
        let home = try await world.home()
        #expect(home.suggested?.routineID == "b" && home.routines.map(\.routineID) == ["c", "b", "a"])
        #expect(home.routines.allSatisfy { $0.source == "hevy" && $0.folderTitle == "Split" })
        _ = try await world.forecasts.store.insertPlan(XPForecastPlanRecord(
            id: "p", routineID: "a", folderTitle: nil, snapshot: Self.routine("a", [Self.bench(80)]), plannedAt: Self.now.addingTimeInterval(3_600),
            timeZone: "Europe/London", overrides: [], createdAt: Self.now, updatedAt: Self.now), for: .owner)
        #expect(try await world.home().suggested?.routineID == "a")
    }

    @Test("Each routine says what it could reach, and all of them cost one look at Hevy and at the history")
    func everyRoutineInReach() async throws {
        // One of them asks for an exercise Hevy does not know, which is when it is asked again.
        let world = try await World([
            Self.routine("push", [Self.bench(80)]), Self.routine("dips", [Self.exercise("DIP", [Self.set(nil, 8)])]),
            Self.routine("run", [Self.exercise("AC1BB830", [Self.set(seconds: 1_800, metres: 5_000)])]),
            Self.routine("gone", [Self.exercise("nobody", [Self.set(20, 8)])]),
        ])
        // What the dip was done with is offered again, whichever routine is the suggested one.
        try await world.done("Elsewhere", [Self.exercise("DIP", [Self.set(10, 8)])], at: Self.days(-2))
        _ = world.reads.take()
        let home = try await world.home(), reads = world.reads.take()
        #expect(reads["exercises", default: 0] <= 1 && reads["routines"] == nil && reads["history"] == 1)
        let reach = Dictionary(uniqueKeysWithValues: home.routines.map { ($0.routineID, $0.inReach) })
        #expect(reach["push"]?.map(\.skill).contains(Skill.chest.rawValue) == true)
        #expect(reach["dips"]?.map(\.skill) == [Skill.triceps.rawValue])
        #expect(reach["run"]?.isEmpty == false && reach["gone"] == [])
        #expect(reach.values.allSatisfy { $0.count <= 2 })
        #expect(home.suggested == home.routines.first { $0.routineID == home.suggested?.routineID })
    }

    /// Hevy as one test sets it: it answers, refuses, or says nothing for as long as the server would wait.
    private final class Hevy: @unchecked Sendable {
        enum Mood { case answers, isDown, saysNothing }
        private let lock = NSLock()
        private var kept = Mood.answers
        private var asked = 0
        var mood: Mood { get { lock.withLock { kept } } set { lock.withLock { (kept, asked) = (newValue, 0) } } }
        /// How often it has been asked for its exercises in this mood.
        var timesAsked: Int { lock.withLock { asked } }
        func exercises() async throws -> [HevyExerciseTemplate] {
            lock.withLock { asked += 1 }
            switch mood {
            case .answers: return TrainServiceTests.templates
            case .isDown: throw URLError(.cannotConnectToHost)
            case .saysNothing:
                try await Task.sleep(for: .seconds(31.6))
                throw URLError(.timedOut)
            }
        }
    }

    @Test("An exercise Hevy has not told us of hides neither the routines nor its own, while Hevy is down or silent", .timeLimit(.minutes(5)),
          arguments: [Hevy.Mood.isDown, .saysNothing])
    private func hevyAway(_ mood: Hevy.Mood) async throws {
        let hevy = Hevy()
        let world = try await World([
            Self.routine("push", [Self.bench(80)]), Self.routine("new", [Self.exercise("nobody", [Self.set(20, 8)]), Self.bench(60)]),
        ], exercises: { try await hevy.exercises() })
        try await world.done("push", [Self.bench(80)], at: Self.days(-2)) // The others are saved now.
        hevy.mood = mood
        // The iPhone gives up at fifteen seconds. What a page waits for a silent Hevy is `longestWait` for each
        // time Hevy is asked. The clock says only that nobody waited the silence out: with the whole suite
        // running, a page that waits for nothing can take seconds.
        let clock = ContinuousClock(), began = clock.now
        let home = try await world.home()
        #expect(home.routines.map(\.routineID) == ["push", "new"])
        #expect(home.routines[0].skills.first == Skill.chest.rawValue && home.routines[1].exerciseCount == 2)
        let start = try await world.start("new")
        #expect(start.exercises.map(\.templateID) == ["nobody", "BENCH"])
        #expect(clock.now - began < .seconds(30))
        let longest = SQLiteExerciseTemplateCache.longestWait * hevy.timesAsked
        #expect(mood == .isDown || longest < .seconds(12))
    }

    @Test("Before the routines have been read there is a problem and no list")
    func notReadYet() async throws {
        let home = try await World(nil).home()
        #expect(home.problem == "library_unavailable" && home.routines.isEmpty && home.suggested == nil && home.parts[.lift])
    }

    @Test("With nowhere to score anybody else's lift, another player has all but lifting and the Watch beside a lift")
    func theOwnerHasEveryPart() async throws {
        let friend = try UserID("friend"), routines = [Self.routine("push", [Self.bench(80)])]
        let world = try await World(routines, parts: Set(TrainPart.allCases))
        #expect(world.train.parts(for: .owner) == TrainParts(Set(TrainPart.allCases)))
        // Their tab says so, and says nothing of a routine.
        #expect(try await world.train.home(energy: nil, timeZone: "UTC", for: friend)
            == TrainHomePayload(schemaVersion: 1, parts: TrainParts([.run, .lockScreen, .watchRun, .machines])))
        let off = try await World(routines, parts: [])
        #expect(try await off.home() == TrainHomePayload(schemaVersion: 1, parts: TrainParts([])))
        #expect(off.train.parts(for: friend) == TrainParts([]))
    }
}
