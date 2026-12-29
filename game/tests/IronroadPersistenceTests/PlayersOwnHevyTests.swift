import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import IronroadCore
import Logging
import Testing

@testable import IronroadPersistence
@testable import IronroadServer

/// Players who have each given the key to their own Hevy, on real stores and the
/// real composition. Hevy is made up, and holds one account for each key.
@Suite("Each player's own Hevy")
struct PlayersOwnHevyTests {
    /// 18:00 on an ordinary day.
    private static let six = Date(timeIntervalSince1970: 1_798_000_000)
    private static let ownersKey = "0wner000-1111-4a5b-9c8d-0f1e2d3c4b5a"
    private static let samsKey = "5a35a35a-2222-4d19-8e35-a1b2c3d4e5f6"
    private static let kitsKey = "717c17c1-3333-4e20-9f46-b2c3d4e5f6a7"
    private static let sam = try! UserID("sam"), kit = try! UserID("kit")
    private static let day: TimeInterval = 86_400

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = PlayersOwnHevyTests.six
        var now: Date { lock.withLock { date } }
        func advance(by seconds: TimeInterval) { lock.withLock { date += seconds } }
    }

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var written: [String] = []
        var lines: [String] { lock.withLock { written } }
        var logger: Logger { Logger(label: "test.hevy") { _ in Handler(log: self) } }

        private struct Handler: LogHandler {
            let log: Log
            var metadata: Logger.Metadata = [:]
            var logLevel: Logger.Level = .trace

            subscript(metadataKey key: String) -> Logger.Metadata.Value? {
                get { metadata[key] }
                set { metadata[key] = newValue }
            }

            func log(event: LogEvent) {
                let error = event.error.map { " \($0)" } ?? ""
                // In the order of their names: a dictionary's own differs from one line to the next.
                let told = (event.metadata ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ")
                let line = "\(event.level) \(event.message) \(metadata) [\(told)]\(error)"
                log.lock.withLock { log.written.append(line) }
            }
        }
    }

    private enum Mood: String, CaseIterable, Sendable { case well, hangs, refuses, busy, isDown, losesWorkouts }

    /// One person's Hevy account. When it fails, its words repeat the key.
    private actor Account {
        private let key: String
        private var mood = Mood.well
        private var workouts: [HevyWorkout]
        private let exercises: [HevyExerciseTemplate]
        private let routines: [HevyRoutine]
        private(set) var calls = 0

        init(key: String, workouts: [HevyWorkout], exercises: [HevyExerciseTemplate], routine: String) {
            (self.key, self.workouts, self.exercises) = (key, workouts, exercises)
            routines = [HevyRoutine(id: "routine-\(routine)", title: routine, exercises: [])]
        }

        func turn(_ mood: Mood) { self.mood = mood }
        func add(_ workout: HevyWorkout) { workouts.insert(workout, at: 0) }

        private func answers() async throws {
            calls += 1
            switch mood {
            case .well, .losesWorkouts: return
            case .hangs: try await Task.sleep(for: .seconds(3_600))
            case .refuses: throw HevyError.unauthorised(status: 401)
            case .busy: throw HevyError.rateLimited(retryAfter: 900)
            case .isDown: throw HevyError.serverError(status: 502, body: "no answer for \(key)")
            }
        }

        private func newest() async throws -> HevyWorkout? {
            try await answers()
            return workouts.first
        }

        private func workout(_ id: String) async throws -> HevyWorkout {
            try await answers()
            if mood == .losesWorkouts { throw HevyError.serverError(status: 500, body: "no \(id) for \(key)") }
            guard let workout = workouts.first(where: { $0.id == id }) else { throw HevyError.workoutNotFound(id: id) }
            return workout
        }

        private func page(_ number: Int) async throws -> HevyPage<HevyWorkout> {
            try await answers()
            return HevyPage(page: number, pageCount: 1, items: number == 1 ? workouts : [])
        }

        private func events(_ number: Int) async throws -> HevyPage<HevyWorkoutEvent> {
            try await answers()
            return HevyPage(page: number, pageCount: 0, items: [])
        }

        private func templates() async throws -> [HevyExerciseTemplate] {
            try await answers()
            return exercises
        }

        private func library(_ date: Date) async throws -> HevyRoutineLibrary {
            try await answers()
            return HevyRoutineLibrary(routines: routines, folders: [], fetchedAt: date)
        }

        nonisolated var made: HevyCalls {
            HevyCalls(
                newestWorkout: { try await self.newest() }, workout: { try await self.workout($0) },
                workouts: { number, _ in try await self.page(number) }, workoutEvents: { _, number, _ in try await self.events(number) },
                exerciseTemplates: { try await self.templates() }, routineLibrary: { try await self.library($0) })
        }
    }

    // MARK: What is in everybody's Hevy

    private static let bench = HevyExerciseTemplate(id: "bench", title: "Bench Press", type: "weight_reps",
        primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)

    private static func custom(_ name: String) -> HevyExerciseTemplate {
        HevyExerciseTemplate(id: "custom-\(name)", title: "Typed by \(name)", type: "weight_reps", primaryMuscleGroup: .chest,
                             secondaryMuscleGroups: [], isCustom: true)
    }

    private static func lift(_ id: String, hoursAgo: Double, with templates: [String] = ["bench"]) -> HevyWorkout {
        let format = ISO8601DateFormatter(), end = six.addingTimeInterval(-hoursAgo * 3_600)
        let sets = [HevySet(type: .normal, weightKg: 80, reps: 8), HevySet(type: .normal, weightKg: 80, reps: 7)]
        return HevyWorkout(id: id, title: "Lift \(id)", startTime: format.string(from: end.addingTimeInterval(-3_600)),
                           endTime: format.string(from: end), updatedAt: format.string(from: end),
                           exercises: templates.map { HevyExercise(title: $0, exerciseTemplateID: $0, sets: sets) })
    }

    // MARK: A server

    private struct World {
        let folder: URL
        let clock = Clock(), log = Log()
        let accounts: [String: Account]
        let database: IronroadDatabase
        let set: SQLiteStoreSet
        /// A hub is made anew by each server that starts, on the same database.
        let makeHub: @Sendable () -> HevyConnections
        let hub: HevyConnections
        let forecasts: XPForecastService
        let server: ServerComposition

        /// - Parameters:
        ///   - secret: What the keys are sealed with, by its first byte.
        ///   - accounts: Nil gives each of the three an account of their own.
        init(in folder: URL, secret: UInt8 = 1, takesKeys: Bool = true, accounts given: [String: Account]? = nil) async throws {
            self.folder = folder
            let accounts = given ?? PlayersOwnHevyTests.threeAccounts()
            self.accounts = accounts
            database = try IronroadDatabase(path: folder.appendingPathComponent("server.sqlite").path)
            let clock = self.clock, owners = try #require(accounts[PlayersOwnHevyTests.ownersKey]).made
            for (index, user) in [UserID.owner, PlayersOwnHevyTests.sam, PlayersOwnHevyTests.kit].enumerated() {
                try await database.writer.write { db in
                    try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                                   arguments: [user.rawValue, String(repeating: "\(index)", count: 64)])
                }
                try await seedEnergyTestNotificationPreferences(database, user: user)
            }
            let set = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { clock.now }, projectionBodyMassResolver: { _, _, _ in 80 },
                refreshExerciseTemplates: { try await owners.exerciseTemplates() })
            self.set = set
            for (index, user) in [UserID.owner, PlayersOwnHevyTests.sam, PlayersOwnHevyTests.kit].enumerated() {
                _ = try await set.bodyMass.record(
                    BodyMassReadingRequest(readingID: "mass-11111111-1111-4111-8111-11111111111\(index)", kilograms: 80,
                                           measuredAt: PlayersOwnHevyTests.six.addingTimeInterval(-30 * PlayersOwnHevyTests.day), source: .manual),
                    receivedAt: PlayersOwnHevyTests.six, for: user)
            }
            let vault = try #require(HevyKeyVault(secret: Data((0..<32).map { secret &+ $0 })))
            let logger = log.logger
            let makeHub: @Sendable () -> HevyConnections = {
                HevyConnections(
                    store: set.hevyConnections, vault: vault, ownersKey: PlayersOwnHevyTests.ownersKey,
                    makeCalls: { key in
                        let nobodys = Account(key: key.text, workouts: [], exercises: [], routine: "nobody")
                        return (accounts[key.text] ?? nobodys).made
                    },
                    makeTemplates: { set.exerciseTemplates(for: $0, refresh: $1) }, now: { clock.now }, logger: logger)
            }
            let hub = makeHub()
            (self.makeHub, self.hub) = (makeHub, hub)
            let forecasts = XPForecastService(
                store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: set.exerciseTemplates,
                fetchLibrary: { try await owners.routineLibrary($0) }, connection: "owner", configuredBodyMassKilograms: 80,
                now: { clock.now },
                playerTemplates: set.stores.playerTemplates.reading { user in
                    guard takesKeys else { return nil }
                    return try await hub.templates(for: user)
                },
                ownRoutines: set.ownRoutines, workouts: set.loggedWorkouts,
                playersRoutines: { user in
                    guard takesKeys else { return nil }
                    return try await hub.routines(for: user)
                })
            self.forecasts = forecasts
            server = try await ServerComposition.build(
                stores: set.stores, settings: Self.settings(folder), fetchWorkout: owners.workout, currentUser: SingleOwnerUserResolver(),
                fetchWorkoutEvents: owners.workoutEvents, fetchWorkouts: owners.workouts, hevyConnections: takesKeys ? hub : nil,
                now: { clock.now }, logger: logger)
        }

        static func settings(_ folder: URL) -> ServerSettings {
            ServerSettings(
                webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
                appWriteAPIKey: nil, bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                archiveDirectory: folder.appendingPathComponent("archive"), activityScoringEnabled: true)
        }

        /// The composition's own service, without its waits: only the first look
        /// comes by itself, and players start at once. It has a hub of its own,
        /// as a server that has just started does.
        func reading(_ body: (HevyConnections) async throws -> Void) async throws {
            let stores = set.stores, logger = log.logger, clock = self.clock, hub = makeHub()
            let assembly = HevyAssembly(stores: stores, settings: Self.settings(folder), ownPlayer: .owner, judgesDiaries: false,
                                        mixingEnabled: false, outfits: nil, meter: nil, now: { clock.now }, logger: logger)
            let queues = try #require(assembly.others(EveryPlayer(.owner), hevy: hub, runner: DetachedBackgroundRunner()))
            let service = HevyPlayersService(
                connections: hub,
                makeWork: { reader in
                    let queue = await queues.queue(for: reader.user)
                    return assembly.work(for: reader, on: try #require(queue))
                },
                sleep: { if $0 > HevyPlayersService.spacing * 3 { try await Task.sleep(for: .seconds(3_600)) } }, logger: logger)
            let running = Task { try await service.run() }
            do {
                try await body(hub)
            } catch {
                running.cancel()
                _ = await running.result
                throw error
            }
            running.cancel()
            try await running.value
        }

        func account(_ key: String) throws -> Account { try #require(accounts[key]) }

        /// The workouts a player has been paid for.
        func paid(_ user: UserID) async throws -> [String] {
            try await database.writer.read { db in
                try String.fetchAll(db, sql: "SELECT DISTINCT workout_id FROM xp_event WHERE user_id = ? AND kind = 'earned' ORDER BY workout_id",
                                    arguments: [user.rawValue])
            }
        }

        func bothArePaid() async throws -> Bool {
            let sams = try await paid(PlayersOwnHevyTests.sam), kits = try await paid(PlayersOwnHevyTests.kit)
            return sams == ["sams"] && kits == ["kits"]
        }

        func xp(_ user: UserID) async throws -> [String] {
            try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT workout_id, skill, kind, xp FROM xp_event WHERE user_id = ? ORDER BY workout_id, skill, kind, xp",
                                 arguments: [user.rawValue]).map(\.description)
            }
        }

        func state(_ user: UserID) async throws -> HevyConnection.State? { try await set.hevyConnections.connection(for: user)?.state }

        func ask(_ uri: String) async throws -> String {
            try await Application(router: server.router).test(.router) { client in
                try await client.execute(uri: uri, method: .get,
                                         headers: [.authorization: "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"]) { String(buffer: $0.body) }
            }
        }
    }

    private static func threeAccounts() -> [String: Account] {
        [
            ownersKey: Account(key: ownersKey, workouts: [lift("owners", hoursAgo: 2, with: ["bench", "custom-owner"])],
                               exercises: [bench, custom("owner")], routine: "Owner's plan"),
            samsKey: Account(key: samsKey, workouts: [lift("sams", hoursAgo: 3, with: ["bench", "custom-sam"]), lift("sams-older", hoursAgo: 90)],
                             exercises: [bench, custom("sam")], routine: "Sam's plan"),
            kitsKey: Account(key: kitsKey, workouts: [lift("kits", hoursAgo: 4)], exercises: [bench, custom("kit")], routine: "Kit's plan")
        ]
    }

    private func inWorld(_ body: (World) async throws -> Void) async throws {
        try await AccountDataFixture.inFolder { try await body(try await World(in: $0)) }
    }

    /// Waits for something another task is about to do, and in the end gives up.
    private func soon(_ condition: () async throws -> Bool) async throws -> Bool {
        // By goes as well as by the clock: on a busy Mac twenty seconds can pass with hardly a look taken.
        let deadline = ContinuousClock.now + .seconds(20)
        var goes = 0
        while goes < 1_000 || ContinuousClock.now < deadline {
            if try await condition() { return true }
            goes += 1
            try await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    // MARK: Reading

    @Test("Each player is paid for the last lift in their own Hevy, once, and no other player's Hevy brings them anything")
    func eachTheirOwn() async throws {
        try await inWorld { world in
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            _ = try await world.hub.connect(Self.kitsKey, for: Self.kit)
            for _ in 0..<2 { // The second time is a server that has started again.
                try await world.reading { _ in
                    let came = try await soon { try await world.bothArePaid() }
                    #expect(came)
                }
            }
            let xp = [try await world.xp(Self.sam), try await world.xp(Self.kit)]
            try await world.reading { _ in try await Task.sleep(for: .milliseconds(200)) }
            #expect(try await world.xp(Self.sam) == xp[0])
            #expect(try await world.xp(Self.kit) == xp[1])
            #expect(try await world.paid(.owner).isEmpty)
        }
    }

    @Test("A lift in Hevy from before the day they joined pays nothing, and still counts towards their records")
    func fromBeforeJoining() async throws {
        try await inWorld { world in
            try await world.database.writer.write { db in
                try db.execute(sql: "UPDATE account SET joined_at = ? WHERE user_id = 'sam'", arguments: [Self.six.addingTimeInterval(Self.day).timeIntervalSince1970])
            }
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            _ = try await world.hub.connect(Self.kitsKey, for: Self.kit)
            func counted() async throws -> [String] {
                try await world.database.writer.read { db in
                    try String.fetchAll(db, sql: "SELECT workout_id FROM lift_history_workout WHERE user_id = 'sam' ORDER BY workout_id")
                }
            }
            try await world.reading { _ in
                let came = try await soon {
                    let paid = try await world.paid(Self.kit), counts = try await counted()
                    return paid == ["kits"] && counts == ["sams", "sams-older"]
                }
                #expect(came)
            }
            #expect(try await world.paid(Self.sam).isEmpty)
        }
    }

    /// The queue outlives the key: without one it goes on with what is logged here.
    @Test("A player with a key who also logs lifts in Ironroad has one queue for both, and is paid once for each")
    func oneQueueForBoth() async throws {
        try await inWorld { world in
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            let lifts = try #require(world.server.othersLifts), queue = try #require(await lifts.queue(for: Self.sam))
            func log(_ n: Int, hoursAgo: Double) async throws -> String {
                let id = "77777777-0000-4000-8000-00000000000\(n)", end = Self.six.addingTimeInterval(-hoursAgo * 3_600)
                let lift = LoggedWorkoutSubmission(
                    schemaVersion: 1, id: id, routineID: nil, title: "Here", startedAt: end.addingTimeInterval(-1_800), endedAt: end, keepBoth: false,
                    exercises: [.init(templateID: "bench", title: "Bench Press", supersetID: nil,
                                      sets: [LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8)])])
                #expect(try await world.set.loggedWorkouts.record(lift, body: APIJSONCoding.encode(lift), receivedAt: Self.six, for: Self.sam) == .recorded)
                return LoggedWorkouts.idPrefix + id
            }
            let here = try await log(1, hoursAgo: 12)
            #expect(await queue.ingest.submitLogged(workoutID: here) == .scored)
            #expect(await queue.ingest.submitDiscoveredWorkout(workoutID: "sams") == .accepted(workoutID: "sams"))
            await queue.runner.drain()
            #expect(try await world.paid(Self.sam) == [here, "sams"].sorted())
            let same = try #require(await lifts.queue(for: Self.sam))
            #expect(same.runner === queue.runner)

            _ = try await world.hub.disconnect(Self.sam)
            #expect(await queue.ingest.submitDiscoveredWorkout(workoutID: "sams-older") == .accepted(workoutID: "sams-older"))
            await queue.runner.drain()
            let later = try await log(2, hoursAgo: 1)
            #expect(await queue.ingest.submitLogged(workoutID: later) == .scored)
            #expect(try await world.paid(Self.sam) == [here, later, "sams"].sorted())
            #expect(try await world.paid(.owner).isEmpty)
        }
    }

    @Test("A lift logged in Ironroad that is being scored is left alone when its player's Hevy begins to be read")
    func besideALoggedLift() async throws {
        try await inWorld { world in
            let logged = LoggedWorkouts.idPrefix + AccountDataFixture.uuid(1, of: .owner)
            let stores = try #require(world.set.stores.hevyStores)
            let ledger = stores(Self.sam).ingestLedger
            #expect(try await ledger.claim(workoutID: logged, staleAfter: 0))
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            try await world.reading { _ in
                let came = try await soon { try await world.paid(Self.sam) == ["sams"] }
                #expect(came)
            }
            #expect(try await ledger.status(workoutID: logged) == .inFlight(since: Self.six))
        }
    }

    @Test("One player's Hevy that hangs, refuses, is busy or is down holds up nobody else", arguments: [Mood.hangs, .refuses, .busy, .isDown])
    private func nobodyWaits(mood: Mood) async throws {
        try await inWorld { world in
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            world.clock.advance(by: 1)
            _ = try await world.hub.connect(Self.kitsKey, for: Self.kit)
            let sams = try world.account(Self.samsKey)
            await sams.turn(mood)
            try await world.reading { _ in
                let came = try await soon { try await world.paid(Self.kit) == ["kits"] }
                #expect(came)
                #expect(try await world.paid(Self.sam).isEmpty)
                #expect(try await soon { try await world.state(Self.sam) == (mood == .refuses ? .refused : .connected) })
            }
            #expect(try await world.state(Self.kit) == .connected)
        }
    }

    @Test("A refused key is asked about once a day, and what was done meanwhile counts when Hevy takes it again")
    func refusedAndTakenAgain() async throws {
        try await inWorld { world in
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            let sams = try world.account(Self.samsKey)
            await sams.turn(.refuses)
            try await world.reading { _ in
                let came = try await soon { try await world.state(Self.sam) == .refused }
                #expect(came)
            }
            #expect(try await world.hub.status(for: Self.sam).known == .refused)
            let calls = await sams.calls
            #expect(try await world.hub.due().isEmpty)

            world.clock.advance(by: Self.day)
            try await world.reading { _ in
                #expect(try await soon { await sams.calls == calls + 1 })
                try await Task.sleep(for: .milliseconds(100))
            }
            #expect(await sams.calls == calls + 1)
            #expect(try await world.state(Self.sam) == .refused)

            await sams.turn(.well)
            world.clock.advance(by: Self.day)
            try await world.reading { _ in
                let came = try await soon { try await world.paid(Self.sam) == ["sams"] }
                #expect(came)
            }
            #expect(try await world.state(Self.sam) == .connected)
        }
    }

    @Test("A key taken back in the middle of a download ends it, and nothing more is asked or written")
    func takenBackMidway() async throws {
        try await inWorld { world in
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            let sams = try world.account(Self.samsKey)
            await sams.turn(.hangs)
            let before = await sams.calls
            try await world.reading { hub in
                #expect(try await soon { await sams.calls > before })
                _ = try await hub.disconnect(Self.sam)
                await sams.turn(.well)
                try await Task.sleep(for: .milliseconds(200))
                let after = await sams.calls
                try await Task.sleep(for: .milliseconds(200))
                #expect(await sams.calls == after)
            }
            #expect(try await world.paid(Self.sam).isEmpty)
            #expect(try await world.state(Self.sam) == nil)
        }
    }

    @Test("A key that a command took away while the server runs opens nothing more, even for work under way")
    func takenAwayByACommand() async throws {
        try await inWorld { world in
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            let sams = try world.account(Self.samsKey)
            let routines = try #require(try await world.hub.routines(for: Self.sam))
            _ = try await routines.fetch(world.clock.now)
            _ = try SQLiteAccountCommands(database: world.database).close(Self.sam, at: world.clock.now)
            let calls = await sams.calls
            await #expect(throws: CancellationError.self) { _ = try await routines.fetch(world.clock.now) }
            #expect(await sams.calls == calls)
            #expect(try await world.hub.due().isEmpty)
        }
    }

    // MARK: Whose is whose

    @Test("Two players who give one key at the same moment: one of them has it")
    func oneKeyTwoPlayers() async throws {
        try await inWorld { world in
            let taken = await withTaskGroup(of: Bool.self) { group in
                for user in [Self.sam, Self.kit] {
                    let hub = world.makeHub()
                    group.addTask { (try? await hub.connect(Self.samsKey, for: user)) != nil }
                }
                return await group.reduce(into: 0) { $0 += $1 ? 1 : 0 }
            }
            let kept = try await world.set.hevyConnections.connections()
            #expect(taken == 1)
            #expect(kept.count == 1)
        }
    }

    @Test("A second key to an account that is already somebody's is refused, the owner's included")
    func oneAccountTwoKeys() async throws {
        let second = "5a35a35a-4444-4d19-8e35-000000000000", third = "5a35a35a-5555-4d19-8e35-000000000000"
        var accounts = Self.threeAccounts()
        accounts[second] = Account(key: second, workouts: [Self.lift("sams", hoursAgo: 3)], exercises: [Self.bench], routine: "Sam's plan")
        accounts[third] = Account(key: third, workouts: [Self.lift("owners", hoursAgo: 2)], exercises: [Self.bench], routine: "Owner's plan")
        let given = accounts
        try await AccountDataFixture.inFolder { folder in
            let world = try await World(in: folder, accounts: given)
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            try await world.reading { _ in
                let came = try await soon { try await world.paid(Self.sam) == ["sams"] }
                #expect(came)
            }
            _ = await world.server.ingest.receive(authorizationHeader: "hook", body: Data(#"{"workoutId":"owners"}"#.utf8))
            await world.server.runner.drain()
            #expect(try await world.paid(.owner) == ["owners"])
            for key in [second, third] {
                await #expect(throws: HevyConnectionRefusal.inUse) { _ = try await world.hub.connect(key, for: Self.kit) }
            }
            #expect(try await world.state(Self.kit) == nil)
        }
    }

    @Test("Refreshing routines reads the player's own Hevy, and nobody else's")
    func routines() async throws {
        try await inWorld { world in
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            func refresh(_ user: UserID) async throws -> (titles: [String], problem: XPForecastLibraryProblem?) {
                let answer = try await world.forecasts.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil,
                                                                     timeZone: "Europe/London", energy: nil, for: user)
                return (answer.folders.flatMap(\.routines).map(\.title), answer.problem)
            }
            let owners = try await refresh(.owner), sams = try await refresh(Self.sam), kits = try await refresh(Self.kit)
            #expect(owners.titles == ["Owner's plan"] && owners.problem == nil)
            #expect(sams.titles == ["Sam's plan"] && sams.problem == nil)
            #expect(kits.titles.isEmpty && kits.problem == nil)

            // Refused: the saved ones stay, with the reason, and the owner's go on.
            let account = try world.account(Self.samsKey)
            await account.turn(.refuses)
            let refused = try await refresh(Self.sam), after = try await refresh(.owner)
            #expect(refused.titles == ["Sam's plan"] && refused.problem == .unauthorised)
            #expect(after.titles == ["Owner's plan"] && after.problem == nil)

            // Taken back: they stay, and Hevy is not said to have failed.
            _ = try await world.hub.disconnect(Self.sam)
            let without = try await refresh(Self.sam)
            #expect(without.titles == ["Sam's plan"] && without.problem == nil)
        }
    }

    @Test("What one player made up in Hevy is offered to nobody else, and only the owner's Hevy may change the shared list")
    func exercises() async throws {
        try await inWorld { world in
            func offered(_ user: UserID) async throws -> [String] {
                try await world.set.trainExercises.exercises(historyEnabled: true, for: user).compactMap(\.template.id).sorted()
            }
            let wanted = ["bench", "custom-owner", "custom-sam", "custom-kit"]
            let owners = try await world.set.exerciseTemplates.knownTemplates(forIDs: ["bench", "custom-owner"])
            #expect(owners.count == 2)

            let renamed = HevyExerciseTemplate(id: "bench", title: "Changed by Sam", type: "duration", primaryMuscleGroup: .calves,
                                               secondaryMuscleGroups: [], isCustom: true)
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            let sams = world.set.exerciseTemplates(for: Self.sam) { [renamed, Self.custom("sam"), Self.custom("owner")] }
            #expect(try await sams.knownTemplates(forIDs: wanted).mapValues(\.title) == ["bench": "Bench Press", "custom-sam": "Typed by sam"])
            // Kit has given no key, so theirs is the list as it was last saved.
            _ = try await world.hub.connect(Self.kitsKey, for: Self.kit)
            let kits = world.set.exerciseTemplates(for: Self.kit) { [Self.bench] }
            #expect(try await kits.knownTemplates(forIDs: wanted).mapValues(\.title) == ["bench": "Bench Press"])

            #expect(try await offered(.owner) == ["bench", "custom-owner"])
            #expect(try await offered(Self.sam) == ["bench", "custom-sam"])
            #expect(try await offered(Self.kit) == ["bench"])

            // So it is with what a page names, before any of them was lifted.
            _ = try await world.hub.disconnect(Self.kit)
            let hub = world.hub
            let looked = world.set.stores.playerTemplates.reading { try await hub.templates(for: $0) }
            for (user, named) in [(Self.sam, ["bench", "custom-sam"]), (Self.kit, ["bench"])] {
                let found = try await looked.knownTemplates(forIDs: wanted, for: user)
                #expect(try await looked.shown(found, to: user).keys.sorted() == named)
            }
        }
    }

    @Test("A player can plan what they made up in their own Hevy, and nobody can plan what somebody else did, the owner included")
    func madeUpByItself() async throws {
        try await inWorld { world in
            func canPlan(_ id: String, _ user: UserID) async throws -> Bool {
                let asked = XPForecastPlanCreateRequest(templateID: id, plannedAt: Self.six.addingTimeInterval(Self.day), timeZone: "Europe/London")
                do {
                    _ = try await world.forecasts.createPlan(asked, for: user)
                    return true
                } catch let error as XPForecastServiceError where error == .invalidRequest("templateID") {
                    return false
                }
            }
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            _ = try await world.hub.connect(Self.kitsKey, for: Self.kit)
            let people: [(name: String, user: UserID)] = [("owner", .owner), ("sam", Self.sam), ("kit", Self.kit)]
            for maker in people {
                // The maker first, so that it is in the list when the others ask.
                #expect(try await canPlan("custom-\(maker.name)", maker.user))
                for other in people where other.user != maker.user {
                    let could = try await canPlan("custom-\(maker.name)", other.user)
                    #expect(!could, "\(other.name) planned what \(maker.name) made up")
                }
                #expect(try await canPlan("bench", maker.user))
            }
            // With no key left there is only the list that has everybody's in it.
            for user in [Self.sam, Self.kit] { _ = try await world.hub.disconnect(user) }
            #expect(try await canPlan("custom-sam", Self.sam))
            #expect(try await canPlan("custom-sam", Self.kit) == false)
        }
    }

    @Test("Another player's Hevy changes nothing in the list Ironroad fills, and a new start changes nothing of theirs")
    func ironroadsOwnList() async throws {
        try await inWorld { world in
            func rows(_ sql: String) async throws -> [String] {
                try await world.database.writer.read { db in try Row.fetchAll(db, sql: sql).map(\.description) }
            }
            let list = "SELECT * FROM exercise_template WHERE is_custom = 0 ORDER BY id"
            let made = "SELECT * FROM hevy_custom_exercise JOIN exercise_template ON id = template_id"
            try await SQLiteExerciseTemplateCache.fill(world.database)
            let filled = try await rows(list)
            #expect(filled.count == ExerciseLibrary.templates.count)
            #expect(try await rows(made).isEmpty)

            let bench = "79D0BB3A"
            let renamed = HevyExerciseTemplate(id: bench, title: "Changed by Sam", type: "duration", primaryMuscleGroup: .calves,
                                               secondaryMuscleGroups: [], isCustom: true)
            _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
            let sams = world.set.exerciseTemplates(for: Self.sam) { [renamed, Self.custom("sam")] }
            let seen = try await sams.knownTemplates(forIDs: [bench, "custom-sam"]).mapValues(\.title)
            #expect(seen == [bench: "Bench Press (Barbell)", "custom-sam": "Typed by sam"])
            #expect(try await rows(list) == filled)

            let theirs = try await rows(made)
            #expect(theirs.count == 1)
            try await SQLiteExerciseTemplateCache.fill(world.database)
            #expect(try await rows(list) == filled)
            #expect(try await rows(made) == theirs)
        }
    }

    // MARK: The key itself

    @Test("The key is in no log line, answer, saved error, export or file of the server's, whatever Hevy does",
          arguments: [Mood.well, .refuses, .isDown, .losesWorkouts])
    private func keyIsNowhere(mood: Mood) async throws {
        try await AccountDataFixture.inFolder { folder in
            var said: [String] = []
            let accounts = Self.threeAccounts()
            for _ in 0..<2 { // Once, and again after a restart.
                let world = try await World(in: folder, accounts: accounts)
                let sams = try world.account(Self.samsKey)
                await sams.turn(.well)
                let connected = try await world.hub.connect(Self.samsKey, for: Self.sam)
                said.append("\(connected)")
                // Their first look, whose moment is what "after they connected" is held against.
                _ = try await world.set.workoutImport.connect(at: world.clock.now, for: Self.sam)
                // One done after they connected, so it is asked for by itself.
                world.clock.advance(by: 7_200)
                await sams.add(Self.lift("late-\(said.count)", hoursAgo: -1))
                await sams.turn(mood)
                let calls = await sams.calls
                func errors() async throws -> [String] {
                    try await world.database.writer.read { try String.fetchAll($0, sql: "SELECT error FROM ingest WHERE error IS NOT NULL") }
                }
                try await world.reading { _ in
                    #expect(try await soon { await sams.calls > calls })
                    // What Hevy said of the workout it lost, which is what could give the key away.
                    if mood == .losesWorkouts { #expect(try await soon { try await errors().contains { $0.contains("HTTP 500") } }) }
                    try await Task.sleep(for: .milliseconds(300))
                }
                let status = try await world.hub.status(for: Self.sam)
                said.append("\(status)")
                let kept = try await errors()
                #expect(kept.contains { $0.contains("HTTP 500") } == (mood == .losesWorkouts), "\(kept)")
                said += kept
                let file = folder.appendingPathComponent("export-\(said.count).json")
                let exported = try SQLiteAccountExport(database: world.database).write(for: Self.sam, to: file.path, at: Self.six)
                #expect(exported.rowsByTable["hevy_connection"] == 1)
                said.append(try AccountList.read(databasePath: folder.appendingPathComponent("server.sqlite").path).text)
                said += world.log.lines
                try world.database.writer.close()
            }
            let hidden = ["5a35a35a", "a1b2c3d4e5f6"]
            #expect(!said.contains { line in hidden.contains { line.contains($0) } })
            // The database, its log, the exports and the archive.
            let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)).allObjects
                .compactMap { $0 as? URL }.filter { !$0.hasDirectoryPath }
            #expect(files.count >= 3)
            for file in files {
                let bytes = try Data(contentsOf: file)
                for part in hidden { #expect(bytes.range(of: Data(part.utf8)) == nil, "\(file.lastPathComponent)") }
            }
        }
    }

    @Test("Under another secret a kept key opens nothing and Hevy is not asked, and the player only has to give it again")
    func changedSecret() async throws {
        try await AccountDataFixture.inFolder { folder in
            let accounts = Self.threeAccounts(), sams = try #require(accounts[Self.samsKey])
            let first = try await World(in: folder, accounts: accounts)
            _ = try await first.hub.connect(Self.samsKey, for: Self.sam)
            try first.database.writer.close()
            let calls = await sams.calls

            let second = try await World(in: folder, secret: 2, accounts: accounts)
            #expect(try await second.hub.status(for: Self.sam).known == .refused)
            #expect(try await second.hub.due().isEmpty)
            #expect(try await second.hub.templates(for: Self.sam) == nil)
            #expect(await sams.calls == calls)
            #expect(try await second.hub.connect(Self.samsKey, for: Self.sam).known == .connected)
            #expect(try await second.hub.status(for: Self.sam).known == .connected)
        }
    }

    // MARK: The owner

    /// What the owner has with two friends' Hevys being read beside theirs is
    /// what they have on a server that knows nothing of any of this.
    @Test("The owner's Hevy is read, scored, answered for and logged exactly as it was")
    func ownerIsUnchanged() async throws {
        struct Seen: Equatable {
            var xp: [String], answers: [String], lines: [String], services: [String]
        }
        func run(withFriends: Bool) async throws -> Seen {
            try await AccountDataFixture.inFolder { folder in
                let world = try await World(in: folder, takesKeys: withFriends)
                if withFriends {
                    _ = try await world.hub.connect(Self.samsKey, for: Self.sam)
                    _ = try await world.hub.connect(Self.kitsKey, for: Self.kit)
                    try await world.reading { _ in
                        let came = try await soon { try await world.bothArePaid() }
                        #expect(came)
                    }
                }
                let others = world.log.lines.count
                try await world.server.workoutImport?.runOnce()
                await world.server.runner.drain()
                _ = await world.server.ingest.receive(authorizationHeader: "hook", body: Data(#"{"workoutId":"owners"}"#.utf8))
                await world.server.runner.drain()
                for case let service as WorkoutReconciliationService in world.server.services { await service.runOnePass() }
                #expect(try await world.paid(.owner) == ["owners"])
                var answers: [String] = []
                for uri in ["/sync", "/skills", "/workout-sources", "/reconciliation"] {
                    // Every value as it was sent. Only the order of the keys, which Swift draws afresh each time, is made the same.
                    let answer = try JSONSerialization.jsonObject(with: Data(try await world.ask(uri).utf8))
                    answers.append(String(decoding: try JSONSerialization.data(withJSONObject: answer, options: .sortedKeys), as: UTF8.self))
                }
                // What a workout finds is drawn by lot each time it is scored, friends or none, so what was won is no difference.
                let luck = ["Session drop rolled", "Clue scroll roll won", "Clue scroll win capped", "Skill pet won", "Gear drop won"]
                let lines = world.log.lines.dropFirst(others).filter { line in !luck.contains { line.hasPrefix("info \($0) ") } }
                    .map { $0.replacingOccurrences(of: folder.path, with: "") }
                return Seen(xp: try await world.xp(.owner), answers: answers, lines: lines,
                            services: world.server.services.map { "\(type(of: $0))" }.filter { $0 != "HevyPlayersService" })
            }
        }
        let before = try await run(withFriends: false), after = try await run(withFriends: true)
        #expect(!before.xp.isEmpty && !before.services.isEmpty)
        #expect(after == before)
    }

    @Test("The migration adds two empty tables and changes nothing that is there")
    func migration() async throws {
        try await inWorld { world in
            _ = await world.server.ingest.receive(authorizationHeader: "hook", body: Data(#"{"workoutId":"owners"}"#.utf8))
            await world.server.runner.drain()
            let xp = try await world.xp(.owner), exercises = try AccountDataFixture.exerciseIDs(world.database)
            try await world.database.writer.write { db in
                try db.execute(sql: """
                    DROP TABLE hevy_connection; DROP TABLE hevy_custom_exercise;
                    DELETE FROM grdb_migrations WHERE identifier = 'v106-hevy-per-player'
                    """)
            }
            try IronroadDatabase.migrator.migrate(world.database.writer)
            #expect(try await world.xp(.owner) == xp && !xp.isEmpty)
            #expect(try AccountDataFixture.exerciseIDs(world.database) == exercises)
            for table in ["hevy_connection", "hevy_custom_exercise"] {
                #expect(try await world.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)") } == 0)
            }
        }
    }
}
