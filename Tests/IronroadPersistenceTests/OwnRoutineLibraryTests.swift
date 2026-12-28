import Foundation
import HevyKit
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

/// The player's own routines wherever a routine is read: the TRAIN tab, START,
/// and the forecast's library and plans.
struct OwnRoutineLibraryTests {
    private static let now = ISO8601DateFormatter().date(from: "2026-10-07T08:00:00Z")!
    private static func days(_ count: Double) -> Date { now.addingTimeInterval(count * 86_400) }

    private static let templates = [
        HevyExerciseTemplate(id: "BENCH", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: .chest,
                             secondaryMuscleGroups: [.triceps], isCustom: false),
        HevyExerciseTemplate(id: "SQUAT", title: "Squat (Barbell)", type: "weight_reps", primaryMuscleGroup: .quadriceps,
                             secondaryMuscleGroups: [], isCustom: false),
    ]

    private static func hevy(_ id: String, _ title: String, _ kilograms: Double = 80, updated: String = "2026-10-01T08:00:00Z") -> HevyRoutine {
        HevyRoutine(id: id, title: title, folderID: 1, updatedAt: updated, exercises: [
            HevyRoutineExercise(title: "Bench Press (Barbell)", exerciseTemplateID: "BENCH", restSeconds: 90,
                                sets: Array(repeating: HevyRoutineSet(type: .normal, weightKg: kilograms, reps: 8), count: 3)),
        ])
    }

    private struct World {
        let database: IronroadDatabase
        let stores: SQLiteStoreSet
        let forecasts: XPForecastService
        let train: TrainService

        /// `routines` nil is a player whose Hevy was never read.
        init(_ routines: [HevyRoutine]? = [hevy("push", "Push"), hevy("legs", "Legs")], connection: String = "test") async throws {
            database = try .inMemory()
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: OwnRoutineLibraryTests.now)
            stores = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { OwnRoutineLibraryTests.now }, projectionBodyMassResolver: { _, _, _ in 80 }, mixingEnabled: true,
                refreshExerciseTemplates: { OwnRoutineLibraryTests.templates })
            forecasts = Self.forecasts(database, stores, routines ?? [], connection: connection)
            train = TrainService(forecasts: forecasts, workouts: stores.loggedWorkouts, history: stores.workoutHistory,
                                 templates: stores.stores.playerTemplates, parts: [.lift], ownRoutines: stores.ownRoutines,
                                 now: { OwnRoutineLibraryTests.now })
            if routines != nil { _ = try await refresh() }
        }

        static func forecasts(_ database: IronroadDatabase, _ stores: SQLiteStoreSet, _ routines: [HevyRoutine], connection: String)
            -> XPForecastService {
            XPForecastService(
                store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }, mixingEnabled: true),
                templates: stores.exerciseTemplates,
                fetchLibrary: { HevyRoutineLibrary(routines: routines, folders: [.init(id: 1, index: 0, title: "Split")], fetchedAt: $0) },
                connection: connection, configuredBodyMassKilograms: 80, now: { OwnRoutineLibraryTests.now },
                playerTemplates: stores.stores.playerTemplates, ownRoutines: stores.ownRoutines, workouts: stores.loggedWorkouts)
        }

        func refresh() async throws -> XPForecastRoutineLibraryPayload {
            try await forecasts.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner)
        }
        func library(plannedAt: Date? = nil) async throws -> XPForecastRoutineLibraryPayload {
            try await forecasts.library(plannedAt: plannedAt, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner)
        }
        func start(_ id: String) async throws -> TrainStartPayload { try await train.start(routineID: id, energy: nil, for: .owner) }
        func home() async throws -> TrainHomePayload { try await train.home(energy: nil, timeZone: "UTC", for: .owner) }

        /// The player opens the routine, changes it, and it is sent.
        @discardableResult
        func change(_ id: String, minutesAgo: Double = 60, _ change: (inout RoutineDocument) -> Void = { _ in }) async throws -> RoutineDocument {
            let at = OwnRoutineLibraryTests.now.addingTimeInterval(-minutesAgo * 60)
            let opened = try #require(try await start(id).document)
            var own = opened.isOwn ? opened : opened.ownVersion(at: at)
            change(&own)
            guard case .saved(let kept) = try await stores.ownRoutines.save(own.validated(), baseRevision: own.revision, at: at, for: .owner) else {
                throw XPForecastServiceError.routineNotFound
            }
            return kept
        }

        func delete(_ id: String) async throws {
            #expect(try await stores.ownRoutines.delete(id: id, at: OwnRoutineLibraryTests.now, for: .owner))
        }

        /// A workout logged in Ironroad from a routine, or, with none, one Hevy sent.
        func done(_ title: String, routineID: String?, _ kilograms: Double = 82.5, at end: Date, minutes: Double) async throws {
            let start = end.addingTimeInterval(-minutes * 60), uuid = UUID().uuidString.lowercased()
            let set = LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: 8)
            let sent = LoggedWorkoutSubmission(
                schemaVersion: 1, id: uuid, routineID: routineID, title: title, startedAt: start, endedAt: end, keepBoth: false,
                exercises: [.init(templateID: "BENCH", title: "Bench", supersetID: nil, sets: [set, set, set])])
            let workout: HevyWorkout
            if routineID == nil {
                let stamp = ISO8601DateFormatter()
                workout = HevyWorkout(id: uuid, title: title, startTime: stamp.string(from: start), endTime: stamp.string(from: end), exercises: [
                    HevyExercise(title: "Bench", exerciseTemplateID: "BENCH", sets: [HevySet(type: .normal, weightKg: kilograms, reps: 8)])])
            } else {
                #expect(try await stores.loggedWorkouts.record(sent, body: APIJSONCoding.encode(sent), receivedAt: end, for: .owner) == .recorded)
                workout = LoggedWorkoutAdapter.workout(sent, startedAt: start, endedAt: end)
            }
            let processor = ScoringWorkoutProcessor(
                fetchWorkout: { _ in workout }, templates: stores.exerciseTemplates,
                scoreStore: SQLiteWorkoutScoreStore(
                    database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: .immediateNeutral,
                    now: { end }, user: .owner, mixingEnabled: true, pilotDropRoll: { 0.999 }),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
            try await processor.process(workoutID: workout.id!)
        }

        func plan(_ id: String) async throws -> XPForecastPlanPayload {
            try await forecasts.createPlan(.init(routineID: id, plannedAt: OwnRoutineLibraryTests.days(1), timeZone: "UTC"), for: .owner)
        }
        func plan() async throws -> XPForecastPlanPayload { try #require(try await forecasts.plans(timeZone: "UTC", for: .owner).plans.first) }
        func update(_ plan: XPForecastPlanPayload) async throws -> XPForecastPlanPayload {
            try await forecasts.updatePlan(id: plan.id, .init(plannedAt: plan.plannedAt, timeZone: "UTC", overrides: [], refreshSource: true), for: .owner)
        }
    }

    @Test("Reading Hevy again does not bring its own copy back in place of the player's version")
    func refreshKeepsTheOwnVersion() async throws {
        let world = try await World()
        let own = try await world.change("push") { $0.title = "Push, mine" }
        for library in [try await world.library(), try await world.refresh()] {
            #expect(library.folders.map { $0.routines.map(\.title) } == [["Push, mine", "Legs"]])
            #expect(library.folders[0].routines[0].id == own.id && library.fetchedAt == Self.now)
        }
        // What is kept of Hevy's is as Hevy sent it.
        let kept = try await SQLiteXPForecastStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }).cachedLibrary(for: .owner)
        #expect(kept?.routines.map(\.title) == ["Push", "Legs"])
        #expect(try await world.home().routines.map(\.source) == ["ironroad", "hevy"])
    }

    @Test("A player whose Hevy was never read, or was read by another connection, still has their own")
    func ownWithNoHevyLibrary() async throws {
        let world = try await World(nil)
        #expect(try await world.library().folders.isEmpty)
        let own = try await world.change("starter-push") { $0.title = "Mine" }
        let library = try await world.library(plannedAt: Self.days(1))
        #expect(library.fetchedAt == nil && library.folders.map { $0.routines.map(\.title) } == [["Mine"]])
        #expect(try await world.start(own.id).title == "Mine")
        #expect(try await world.plan(own.id).routineTitle == "Mine")
        #expect(try await world.home().routines.map(\.title) == ["Mine"])

        let other = World.forecasts(world.database, world.stores, [Self.hevy("push", "Push")], connection: "another")
        _ = try await other.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner)
        #expect(try await world.library().folders.flatMap { $0.routines.map(\.title) } == ["Mine"])
    }

    @Test("A list read before the change still opens, plans and starts the routine by its old number")
    func theOldNumberStillAnswers() async throws {
        let world = try await World()
        let own = try await world.change("push") { $0.title = "Push, mine" }
        let started = try await world.start("push")
        #expect(started.routineID == own.id && started.title == "Push, mine" && started.document?.revision == 1)
        let detail = try await world.forecasts.routineDetail(routineID: "push", planID: nil, plannedAt: nil, timeZone: "UTC", energy: nil, for: .owner)
        #expect(detail.id == own.id && detail.title == "Push, mine" && detail.folderTitle == "Split")
        // The phone matches the plan to what was picked.
        let plan = try await world.plan("push")
        #expect(plan.routineID == "push" && plan.routineTitle == "Push, mine" && plan.source == .current)
    }

    @Test("A plan made from Hevy's copy is told of the player's version, takes it, and can go back when that is deleted")
    func plansFollowTheReplacement() async throws {
        let world = try await World()
        let untouched = try await world.plan("push")
        #expect(untouched.source == .current)
        let own = try await world.change("push") { $0.title = "Push, mine" }
        #expect(try await world.plan().source == .newerAvailable)
        try await world.delete(own.id)
        #expect(try await world.plan().source == .current)
        #expect(try await world.stores.ownRoutines.restore(id: own.id, for: .owner) == .saved(own))
        let updated = try await world.update(world.plan())
        #expect(updated.source == .current && updated.routineTitle == "Push, mine")
        try await world.delete(own.id)
        let waiting = try await world.plan()
        #expect(waiting.source == .newerAvailable)
        let back = try await world.update(waiting)
        #expect(back.source == .current && back.routineTitle == "Push")
    }

    @Test("Doing the workout is no new version of the routine; changing it is; and deleting it leaves the plan its own copy")
    func whatIsNewer() async throws {
        let world = try await World(nil)
        let own = try await world.change("starter-push") {
            $0.exercises = [RoutineEdits.filledIn(templateID: "BENCH", title: "Bench", entry: .weighted, last: [], rest: nil)]
        }
        _ = try await world.plan(own.id)
        try await world.done("Push", routineID: own.id, 90, at: Self.now.addingTimeInterval(-600), minutes: 45)
        #expect(try await world.plan().source == .current)
        #expect(try await world.start(own.id).exercises[0].targets.map(\.weightKilograms) == [90, 90, 90])
        try await world.change(own.id) { $0.title = "Heavier" }
        #expect(try await world.plan().source == .newerAvailable)
        try await world.delete(own.id)
        let plan = try await world.plan()
        #expect(plan.source == .deleted && plan.routineTitle == "Push")
        let detail = try await world.forecasts.routineDetail(routineID: nil, planID: plan.id, plannedAt: nil, timeZone: "UTC", energy: nil, for: .owner)
        #expect(detail.session != nil && detail.exercises.count == 1)
    }

    @Test("START offers the weight typed on the page until the exercise has been done since")
    func typedWeight() async throws {
        let world = try await World()
        try await world.done("Push", routineID: nil, 82.5, at: Self.days(-2), minutes: 60)
        #expect(try await world.start("push").exercises[0].targets.map(\.weightKilograms) == [82.5, 82.5, 82.5])
        let own = try await world.change("push") {
            $0.exercises[0] = RoutineEdits.change(.weight(90), set: $0.exercises[0].sets[1].id, in: $0.exercises[0], at: Self.days(-1))
        }
        #expect(try await world.start(own.id).exercises[0].targets.map(\.weightKilograms) == [82.5, 90, 90])
        // The planner promises what START offers.
        let detail = try await world.forecasts.routineDetail(routineID: own.id, planID: nil, plannedAt: nil, timeZone: "UTC", energy: nil, for: .owner)
        #expect(detail.exercises[0].sets.map(\.weightKilograms) == [82.5, 90, 90])
        try await world.done("Push", routineID: own.id, 85, at: Self.now.addingTimeInterval(-600), minutes: 40)
        #expect(try await world.start(own.id).exercises[0].targets.map(\.weightKilograms) == [85, 85, 85])
    }

    @Test("What was done from Hevy's routine counts for the player's version of it, and one just made stands first")
    func placeAndMinutes() async throws {
        let world = try await World()
        try await world.done("Push", routineID: nil, at: Self.days(-6), minutes: 38)
        try await world.done("Push", routineID: "push", at: Self.days(-4), minutes: 50)
        try await world.done("Legs", routineID: "legs", at: Self.days(-3), minutes: 30)
        let own = try await world.change("push") { $0.title = "Renamed" }
        #expect(try await world.home().routines.map(\.title) == ["Legs", "Renamed"])
        try await world.done("Renamed", routineID: own.id, at: Self.days(-2), minutes: 52)
        let start = try await world.start(own.id)
        #expect(start.recentSeconds == [52 * 60, 50 * 60, 38 * 60] && start.lastXP != nil)
        let fresh = RoutineDocument(id: RoutineDocument.newID(), title: "New", createdAt: Self.now, exercises: [])
        _ = try await world.stores.ownRoutines.save(fresh, baseRevision: 0, at: Self.now, for: .owner)
        let home = try await world.home()
        #expect(home.routines.map(\.title) == ["New", "Renamed", "Legs"])
        #expect(home.routines[1].minutes == 50 && home.routines[1].source == "ironroad" && home.routines[1].lastDoneAt == Self.days(-2))
    }

    @Test("Hevy's routine opens as a document with its own weights, and its repetitions filled in")
    func hevyAsADocument() async throws {
        let world = try await World([HevyRoutine(id: "push", title: "Push", exercises: [
            HevyRoutineExercise(title: "Bench", notes: "Slowly", exerciseTemplateID: "BENCH", sets: [HevyRoutineSet(type: .normal, weightKg: 80)]),
        ])])
        let document = try #require(try await world.start("push").document)
        #expect(document.id == "push" && !document.isOwn && document.revision == 0 && document.exercises[0].notes == "Slowly")
        #expect(document.exercises[0].sets.map(\.set) == [LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)])
        #expect(document.exercises[0].restSeconds == RoutineEdits.newRest)
    }

    @Test("Ready-made routines are for a player with none, and one deleted stays away")
    func starters() async throws {
        #expect(try await World().home().routines.map(\.source) == ["hevy", "hevy"])
        let world = try await World(nil)
        let home = try await world.home()
        #expect(home.routines.map(\.title) == ["Push", "Pull", "Legs"] && home.routines.allSatisfy { $0.source == "starter" })
        #expect(home.routines.map(\.minutes) == [38, 33, 42])
        #expect(try await world.library().folders.isEmpty)
        try await world.delete("starter-push")
        #expect(try await world.home().routines.map(\.title) == ["Pull", "Legs"])
        try await world.change("starter-legs")
        #expect(try await world.home().routines.map(\.source) == ["ironroad"])
        let again = try await world.start("starter-push")
        #expect(again.figures.exercises.count == 4 && again.exercises.map(\.targets.count) == [4, 3, 3, 3])
    }
}
