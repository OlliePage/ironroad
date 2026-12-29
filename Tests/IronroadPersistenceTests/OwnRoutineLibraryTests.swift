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

        static func forecasts(_ database: IronroadDatabase, _ stores: SQLiteStoreSet, _ routines: [HevyRoutine]?, connection: String)
            -> XPForecastService {
            XPForecastService(
                store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }, mixingEnabled: true),
                templates: stores.exerciseTemplates,
                fetchLibrary: {
                    guard let routines else { throw HevyRoutineLibrary.FetchError.libraryChangedDuringFetch }
                    return HevyRoutineLibrary(routines: routines, folders: [.init(id: 1, index: 0, title: "Split")], fetchedAt: $0)
                },
                connection: connection, configuredBodyMassKilograms: 80, now: { OwnRoutineLibraryTests.now },
                playerTemplates: stores.stores.playerTemplates, ownRoutines: stores.ownRoutines, workouts: stores.loggedWorkouts)
        }

        func refresh() async throws -> XPForecastRoutineLibraryPayload {
            try await forecasts.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner)
        }
        /// Hevy as it is now. Nil when it does not answer.
        func refresh(_ routines: [HevyRoutine]?) async throws -> XPForecastRoutineLibraryPayload {
            try await Self.forecasts(database, stores, routines, connection: "test")
                .refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner)
        }
        /// What a server from before the library left: Hevy's own copy, and nothing taken.
        func leaveOldCopy(_ routines: [HevyRoutine]) async throws {
            try await SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }).storeLibrary(
                .init(connection: "test", fetchedAt: OwnRoutineLibraryTests.days(-3), routines: routines,
                      folders: [.init(id: 1, index: 0, title: "Split")]), for: .owner)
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
            #expect(try await stores.ownRoutines.delete(id: id, andHevys: true, at: OwnRoutineLibraryTests.now, for: .owner))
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

    @Test("A player whose Hevy was never read still has their own")
    func ownWithNoHevyLibrary() async throws {
        let world = try await World(nil)
        #expect(try await world.library().folders.isEmpty)
        let own = try await world.change("starter-push") { $0.title = "Mine" }
        let library = try await world.library(plannedAt: Self.days(1))
        #expect(library.fetchedAt == nil && library.folders.map { $0.routines.map(\.title) } == [["Mine"]])
        #expect(try await world.start(own.id).title == "Mine")
        #expect(try await world.plan(own.id).routineTitle == "Mine")
        // The two they have not touched are still offered.
        let titles = try await world.home().routines.map(\.title)
        #expect(titles == ["Mine", "Pull", "Legs"])

    }

    @Test("The first time, the copy Hevy left is taken by itself: the same names, folders and order")
    func theOldCopyIsTakenByItself() async throws {
        let world = try await World(nil)
        try await world.leaveOldCopy([Self.hevy("push", "Push"), Self.hevy("legs", "Legs")])
        #expect(try await world.stores.ownRoutines.library(for: .owner).takenAt == nil)
        let library = try await world.library()
        #expect(library.folders.map(\.title) == ["Split"] && library.folders[0].routines.map(\.title) == ["Push", "Legs"])
        #expect(library.fetchedAt == Self.days(-3) && library.update == nil)
        let home = try await world.home()
        #expect(home.routines.map(\.title) == ["Push", "Legs"] && home.routines.allSatisfy { $0.isFromHevy == true && $0.isNewerInHevy == false })
        #expect(home.folders == [RoutineFolder(folderID: 1, title: "Split", count: 2)] && home.routines.map(\.folderID) == [1, 1])
    }

    @Test("Refresh pressed first after that says only what is new")
    func refreshingFirstSaysOnlyWhatIsNew() async throws {
        let world = try await World(nil)
        try await world.leaveOldCopy([Self.hevy("push", "Push"), Self.hevy("legs", "Legs")])
        let library = try await world.refresh([Self.hevy("push", "Push"), Self.hevy("legs", "Legs"), Self.hevy("pull", "Pull")])
        #expect(library.update == RoutineUpdate(added: ["pull"], updated: 0, newer: 0))
        #expect(library.folders.map { $0.routines.map(\.title) } == [["Push", "Legs", "Pull"]])
    }

    @Test("Another key for Hevy keeps the list")
    func anotherHevyKeyKeepsTheList() async throws {
        let world = try await World()
        let other = World.forecasts(world.database, world.stores, [], connection: "another")
        let library = try await other.library(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner)
        #expect(library.folders.map { $0.routines.map(\.title) } == [["Push", "Legs"]] && library.fetchedAt == Self.now)
    }

    @Test("When Hevy does not answer, the list stays and nothing is said to have come in")
    func hevyDownKeepsTheList() async throws {
        let world = try await World()
        let library = try await world.refresh(nil)
        #expect(library.problem == .unavailable && library.update == nil)
        #expect(library.folders.map { $0.routines.map(\.title) } == [["Push", "Legs"]])
    }

    @Test("A plan saved before the copy was taken stays quiet after it")
    func aPlanStaysQuietAfterTheCopy() async throws {
        let world = try await World(nil)
        try await world.leaveOldCopy([Self.hevy("push", "Push")])
        let store = SQLiteXPForecastStore(database: world.database, bodyMassResolver: { _, _, _ in 80 })
        try await store.insertPlan(.init(id: "plan", routineID: "push", folderTitle: "Split", snapshot: Self.hevy("push", "Push"), plannedAt: Self.days(1),
                                         timeZone: "UTC", overrides: [], createdAt: Self.days(-3), updatedAt: Self.days(-3)), for: .owner)
        #expect(try await world.plan().source == .current)
        _ = try await world.refresh([Self.hevy("push", "Push")])
        #expect(try await world.plan().source == .current)
        _ = try await world.refresh([Self.hevy("push", "Push B", updated: "2026-10-06T08:00:00Z")])
        #expect(try await world.plan().source == .newerAvailable)
    }

    @Test("Hevy's newer version is offered on the player's own, and once taken it has their last time and their plan")
    func lastTimeSurvivesTakingHevysVersion() async throws {
        let world = try await World()
        let own = try await world.change("push") { $0.title = "Mine" }
        _ = try await world.plan(own.id)
        try await world.done("Mine", routineID: own.id, at: Self.now.addingTimeInterval(-600), minutes: 40)
        let newer = "2026-10-06T08:00:00Z"
        let library = try await world.refresh([Self.hevy("push", "Push B", updated: newer), Self.hevy("legs", "Legs")])
        #expect(library.update == RoutineUpdate(added: [], updated: 0, newer: 1))
        #expect(library.folders[0].routines.map(\.isNewerInHevy) == [true, false] && library.folders[0].routines.map(\.isFromHevy) == [true, true])
        #expect(try await world.home().routines.first { $0.routineID == own.id }?.isNewerInHevy == true)

        #expect(try await world.stores.ownRoutines.answer(id: own.id, takesHevys: true, revision: newer, at: Self.now, for: .owner))
        let card = try #require(try await world.home().routines.first { $0.routineID == "push" })
        #expect(card.title == "Push B" && card.lastDoneAt == Self.now.addingTimeInterval(-600) && card.lastXP != nil && card.isNewerInHevy == false)
        #expect(try await world.plan().source == .newerAvailable)
        #expect(try await world.start(own.id).title == "Push B")
    }

    /// A workout done in Hevy says only the title of the routine it was done from.
    @Test("What was done in Hevy still counts once Hevy gives the routine another name", arguments: ["untouched", "keep", "take"])
    func lastTimeSurvivesANewName(_ answer: String) async throws {
        let world = try await World()
        let done = Self.now.addingTimeInterval(-600), newer = "2026-10-06T08:00:00Z"
        try await world.done("Push", routineID: nil, at: done, minutes: 40)
        if answer != "untouched" { try await world.change("push") { $0.title = "Mine" } }
        _ = try await world.refresh([Self.hevy("push", "Push B", updated: newer), Self.hevy("legs", "Legs")])
        if answer != "untouched" {
            #expect(try await world.stores.ownRoutines.answer(id: "push", takesHevys: answer == "take", revision: newer, at: Self.now, for: .owner))
        }
        let card = try #require(try await world.home().routines.first { $0.title == (answer == "keep" ? "Mine" : "Push B") })
        #expect(card.lastDoneAt == done && card.lastXP != nil)

        // Unless another routine has the old name now.
        _ = try await world.refresh([Self.hevy("push", "Push B", updated: newer), Self.hevy("legs", "Push", updated: newer)])
        let cards = try await world.home().routines
        #expect(cards.first { $0.title == "Push" }?.lastDoneAt == done)
        #expect(cards.first { $0.title == card.title }?.lastDoneAt == nil)
    }

    @Test("The badge stays on one of Hevy's that the player has changed, and one made here has none")
    func theBadgeMeansItCameFromHevy() async throws {
        let world = try await World()
        try await world.change("push") { $0.title = "Mine" }
        let fresh = RoutineDocument(id: RoutineDocument.newID(), title: "New", createdAt: Self.now, exercises: [])
        _ = try await world.stores.ownRoutines.save(fresh, baseRevision: 0, at: Self.now, for: .owner)
        let cards = Dictionary(uniqueKeysWithValues: try await world.home().routines.map { ($0.title, $0) })
        #expect(cards["Mine"]?.isFromHevy == true && cards["Legs"]?.isFromHevy == true && cards["New"]?.isFromHevy == false)
        #expect(cards["New"]?.folderID == nil && cards["New"]?.folderTitle == "No folder")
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

    @Test("A plan made from Hevy's copy is told of the player's version, takes it, and keeps its own copy when that is deleted")
    func plansFollowTheReplacement() async throws {
        let world = try await World()
        let untouched = try await world.plan("push")
        #expect(untouched.source == .current)
        let own = try await world.change("push") { $0.title = "Push, mine" }
        #expect(try await world.plan().source == .newerAvailable)
        try await world.delete(own.id)
        #expect(try await world.plan().source == .deleted)
        #expect(try await world.stores.ownRoutines.restore(id: own.id, for: .owner) == .saved(own))
        let updated = try await world.update(world.plan())
        #expect(updated.source == .current && updated.routineTitle == "Push, mine")
        try await world.delete(own.id)
        let left = try await world.plan()
        #expect(left.source == .deleted && left.routineTitle == "Push, mine")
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

    /// The first exercise's weights in the plan, on the page and on START.
    private static func weights(_ world: World, plan: XPForecastPlanPayload) async throws -> [[Double?]] {
        func shown(_ routine: String?, _ plan: String?) async throws -> [Double?] {
            try await world.forecasts.routineDetail(routineID: routine, planID: plan, plannedAt: nil, timeZone: "UTC", energy: nil, for: .owner)
                .exercises[0].sets.map(\.weightKilograms)
        }
        return [try await shown(nil, plan.id), try await shown(plan.routineID, nil),
                try await world.start(plan.routineID).exercises[0].targets.map(\.weightKilograms)]
    }

    @Test("Planning and START work out one of Hevy's from the weight last lifted, or Hevy's own for a lift never done")
    func planningAndStartAgree() async throws {
        let world = try await World([Self.hevy("push", "Push", 80)])
        #expect(try await Self.weights(world, plan: world.plan("push")) == Array(repeating: [80, 80, 80], count: 3))
        let light = try #require(try await world.library(plannedAt: Self.days(2)).folders[0].routines[0].estimate?.xp)
        try await world.forecasts.deletePlan(id: world.plan().id, for: .owner)
        try await world.done("Push", routineID: "push", 90, at: Self.now.addingTimeInterval(-600), minutes: 45)
        let plan = try await world.plan("push")
        #expect(try await Self.weights(world, plan: plan) == Array(repeating: [90, 90, 90], count: 3) && plan.source == .current)
        let heavy = try #require(try await world.library(plannedAt: Self.days(2)).folders[0].routines[0].estimate?.xp)
        #expect(heavy != light)
    }

    @Test("A routine with no weights in Hevy has an XP figure once its lift has been done")
    func noWeightInHevyIsNoLongerUnknown() async throws {
        let bare = HevyRoutine(id: "push", title: "Push", folderID: 1, updatedAt: "one", exercises: [
            HevyRoutineExercise(title: "Bench", exerciseTemplateID: "BENCH", sets: [HevyRoutineSet(type: .normal, reps: 8)])])
        let world = try await World([bare])
        func estimate() async throws -> Double { try #require(try await world.library(plannedAt: Self.days(1)).folders[0].routines[0].estimate).xp }
        #expect(try await estimate() == 0)
        try await world.done("Elsewhere", routineID: "other", 60, at: Self.now.addingTimeInterval(-600), minutes: 45)
        #expect(try await estimate() > 0)
    }

    @Test("A saved plan keeps the weights it was saved with, until it takes a newer version")
    func aSavedPlanKeepsItsFigure() async throws {
        let world = try await World([Self.hevy("push", "Push", 80)])
        let plan = try await world.plan("push")
        try await world.done("Elsewhere", routineID: "other", 90, at: Self.now.addingTimeInterval(-600), minutes: 45)
        #expect(try await Self.weights(world, plan: plan) == [[80, 80, 80], [90, 90, 90], [90, 90, 90]])
        #expect(try await world.plan().source == .current)
        _ = try await world.update(plan)
        #expect(try await Self.weights(world, plan: plan)[0] == [90, 90, 90])
    }

    @Test("A routine whose repetitions were never filled in opens with some, the player's own too")
    func anOwnRoutineWithNoRepetitionsOpensWithSome() async throws {
        let world = try await World()
        let bare = RoutineDocument(id: RoutineDocument.newID(), title: "Bare", createdAt: Self.now, exercises: [
            .init(templateID: "BENCH", title: "Bench", restSeconds: 90, sets: [.init(set: LoggedSet(kind: "normal", weightKilograms: 60))])])
        _ = try await world.stores.ownRoutines.save(bare, baseRevision: 0, at: Self.now, for: .owner)
        #expect(try await world.start(bare.id).document?.exercises[0].sets[0].set.repetitions == 8)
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

    @Test("A workout logged here starts again as the routine it was done from, whatever that is called now, and as none once it is deleted")
    func aPastWorkoutOfARoutine() async throws {
        let world = try await World()
        try await world.done("Something else", routineID: "push", at: Self.days(-1), minutes: 45)
        let past = try #require(try await world.forecasts.pastSessions(
            plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner).sessions.first).id
        func start() async throws -> TrainStartPayload { try await world.train.start(pastSessionID: past, energy: nil, for: .owner) }
        #expect(try await start().routineID == "push")
        let own = try await world.change("push") { $0.title = "Push, mine" }
        let again = try await start()
        #expect(again.routineID == own.id && again.title == "Something else" && again.recentSeconds == [2_700])

        // A plan made under the old ID is named by the new one, and by none once the routine has gone.
        let plan = try await world.forecasts.createPlan(
            .init(routineID: "push", plannedAt: Self.now.addingTimeInterval(3_600), timeZone: "UTC"), for: .owner).id
        #expect(try await world.home().planned?.map(\.routineID) == [own.id])
        try await world.delete(own.id)
        #expect(try await start().routineID.isEmpty)
        let home = try await world.home()
        #expect(home.planned?.map(\.planID) == [plan] && home.planned?.first?.routineID == nil && home.planned?.first?.title == "Push, mine")
        let copy = try await world.train.start(planID: plan, energy: nil, for: .owner)
        #expect(copy.routineID.isEmpty && copy.exercises.map(\.targets.count) == [3])
    }

    @Test("Ready-made routines are in planning too, for a player with none who may lift, and one can be planned and started")
    func threeToStartInPlanningToo() async throws {
        let world = try await World(nil)
        var forecasts = world.forecasts
        #expect(try await world.library().folders.isEmpty, "with TRAIN off there are none")
        forecasts.offersStarters = { $0 == .owner }
        func library(_ user: UserID = .owner) async throws -> XPForecastRoutineLibraryPayload {
            try await forecasts.library(plannedAt: Self.now.addingTimeInterval(3_600), weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: user)
        }
        let offered = try await library(), routines = offered.folders.flatMap(\.routines)
        #expect(offered.folders.map(\.folderID) == [nil] && routines.map(\.id) == ["starter-push", "starter-pull", "starter-legs"])
        #expect(routines.allSatisfy { $0.isFromHevy == false && $0.isNewerInHevy == false && $0.exerciseCount == 4 && $0.estimate != nil })
        #expect(try await library(UserID("friend")).folders.isEmpty)
        #expect(try await forecasts.routineDetail(
            routineID: "starter-push", planID: nil, plannedAt: nil, timeZone: "UTC", energy: nil, for: .owner).exercises.map(\.sets.count) == [4, 3, 3, 3])

        // An hour apart: two for the same moment, made in the same moment, come in no order.
        func plan(_ id: String, inHours hours: Double) async throws -> XPForecastPlanPayload {
            try await forecasts.createPlan(.init(routineID: id, plannedAt: Self.now.addingTimeInterval(hours * 3_600), timeZone: "UTC"), for: .owner)
        }
        let push = try await plan("starter-push", inHours: 1)
        _ = try await plan("starter-legs", inHours: 2)
        #expect(push.source == .current && push.routineTitle == "Push")
        #expect(try await world.home().planned?.map(\.routineID) == ["starter-push", "starter-legs"])
        let start = try await world.train.start(planID: push.id, energy: nil, for: .owner)
        #expect(start.planID == push.id && start.routineID == "starter-push" && start.exercises.map(\.targets.count) == [4, 3, 3, 3])

        // Once one of them is the player's own the others stay, and so does what was planned from each.
        let own = try await world.change("starter-legs") { $0.exercises.removeLast() }
        let listed = try await library().folders.flatMap(\.routines).map(\.id)
        #expect(listed == [own.id, "starter-push", "starter-pull"])
        #expect(try await forecasts.plans(timeZone: "UTC", for: .owner).plans.map(\.source) == [.current, .current])
        let planned = try await world.home().planned?.map(\.routineID)
        #expect(planned == ["starter-push", own.id])
        #expect(try await world.train.start(planID: push.id, energy: nil, for: .owner).exercises.map(\.targets.count) == [4, 3, 3, 3])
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
        // Made the player's own, it takes its own place in the list, and the other stays.
        let legs = try await world.change("starter-legs")
        let both = try await world.home().routines
        #expect(both.map(\.title) == ["Legs", "Pull"] && both.map(\.source) == ["ironroad", "starter"] && both.allSatisfy { $0.isFromHevy == false })
        guard case .moved(let week?) = try await world.stores.ownRoutines.move(id: legs.id, to: .new("My week"), for: .owner) else {
            Issue.record("not moved"); return
        }
        // In planning too, where it is offered: the folder first, then what is in none.
        var planning = world.forecasts
        planning.offersStarters = { $0 == .owner }
        let folders = try await planning.library(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner).folders
        #expect(folders.map(\.folderID) == [week.folderID, nil])
        #expect(try await world.home().routines.map(\.folderID) == [week.folderID, nil])
        try await world.delete(legs.id)
        #expect(try await world.home().routines.map(\.title) == ["Pull"])
        let again = try await world.start("starter-push")
        #expect(again.figures.exercises.count == 4 && again.exercises.map(\.targets.count) == [4, 3, 3, 3])
    }
}
