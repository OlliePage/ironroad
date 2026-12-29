import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Logging
import Testing

@testable import IronroadServer

/// A workout all the way to what it wins: one whole server with everything
/// switched on, sent what the app sends and asked for the pages the app reads.
/// Each page has tests of its own. This one says that they agree with each
/// other, and that no copy of a workout is paid.
@Suite("A workout and what it wins")
struct WorkoutToRewardTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let templates = [
        HevyExerciseTemplate(id: "reward-press", title: "Press", type: "weight_reps", primaryMuscleGroup: .chest,
                             secondaryMuscleGroups: [.triceps], isCustom: false)
    ]
    private static func uuid(_ number: Int) -> String { "00000000-0000-4000-8000-" + String(format: "%012d", number) }

    // MARK: What is sent

    private enum Kind: String, CaseIterable {
        case lift, run, ride, gymBike, row, swim, stretch

        /// Nil for a lift, and for a stretch until this server knows of them.
        var activity: ActivityType? {
            switch self {
            case .lift: nil
            case .run: .running
            case .ride, .gymBike: .cycling
            case .row: .rowing
            case .swim: .swimming
            case .stretch: ActivityType(rawValue: "stretching")
            }
        }

        var metres: Double? {
            switch self {
            case .run: 5_000
            case .ride: 12_000
            case .row: 6_000
            case .swim: 1_500
            case .lift, .gymBike, .stretch: nil
            }
        }

        /// A Watch may send what it measured by its distance, and lifts (`WatchBounds`).
        var comesFromAWatch: Bool { self == .lift || metres != nil }

        static let known = allCases.filter { $0 == .lift || $0.activity != nil }
    }

    private struct Workout {
        let kind: Kind
        /// Its own in the Log.
        let id: String
        let path: String
        let body: Data

        /// Half an hour, less the seconds that somebody faster saves, or longer at the same pace.
        /// They are saved from start to end: medals go by that, and time saved by standing still wins none.
        init(_ kind: Kind, number: Int, lasting length: Double = 1_800, saving seconds: Double = 0, endedAt end: Date) throws {
            let uuid = WorkoutToRewardTests.uuid(number), start = end.addingTimeInterval(seconds - length)
            self.kind = kind
            guard let activity = kind.activity else {
                id = LoggedWorkouts.workoutID(for: uuid)
                path = "/train/workouts"
                body = try APIJSONCoding.encode(LoggedWorkoutSubmission(
                    schemaVersion: 1, id: uuid, routineID: nil, title: "Push", startedAt: start, endedAt: end, keepBoth: false,
                    exercises: [.init(templateID: "reward-press", title: "Press", supersetID: nil, sets: (0..<10).map { _ in
                        LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)
                    })]))
                return
            }
            let evidence = Self.evidence(kind, activity, length: length, saving: seconds)
            let method = try ActivityScoring.score(evidence, version: .current).method
            let recordID = ActivityAwards.healthRecordID(workoutUUID: uuid)
            id = ActivityAwards.activityID(foundingRecordID: recordID)
            path = "/activities/health"
            body = try APIJSONCoding.encode(HealthActivitySubmission(
                submissionID: recordID, workoutUUID: uuid, sourceRevision: 1, activity: activity, startedAt: start, endedAt: end,
                activeSeconds: evidence.activeSeconds, distanceMetres: evidence.distanceMetres, averageWatts: evidence.averageWatts,
                method: method, heartRateBaseXP: nil, formulaVersion: ScoringVersion.current.id))
        }

        /// What it is paid by, chosen by the app's own code.
        static func evidence(_ kind: Kind, _ activity: ActivityType, length: Double, saving seconds: Double = 0) -> ActivityEvidence {
            var recorded = RunBody(runID: UUID(), activity: activity, isIndoor: kind == .gymBike || kind == .row, plannedMetres: nil,
                                   startedAt: Date(timeIntervalSince1970: 0), distanceSource: .typed)
            if kind == .gymBike { recorded.typedWatts = 180 }
            return recorded.evidence(metres: kind.metres.map { $0 * length / 1_800 }, activeSeconds: length - seconds)
        }
    }

    /// A day on the bike that finds a chest and Endurance's pet. The luck of an
    /// outing is drawn from its own ID, so one that is lucky can be looked for.
    private static func luckyDay(endedAt end: Date) throws -> Workout {
        let day = 86_400.0
        let base = try ActivityScoring.score(Workout.evidence(.ride, .cycling, length: day), version: .current).skillShares
        let chance = SkillPets.chance(peakEarnedXPBefore: 0, after: base[.endurance] ?? 0)
        let lucky = (1_000..<100_000).first { number in
            let recordID = ActivityAwards.healthRecordID(workoutUUID: uuid(number))
            var luck = SeededStream(seed: ActivitySettlement.seed(user: .owner, recordIDs: [recordID]), name: "activity-loot")
            let won = SessionRewardDraws.draw(baseXPBySkill: base, occurredAt: end, clueScrollRules: .default,
                                              dropRoll: { luck.nextUnit() }, gearRoll: { _ in 0.999 })
            return !won.sessionDrops.isEmpty && SkillPets.wins(roll: won.petRolls[.endurance] ?? 1, chance: chance)
        }
        return try Workout(.ride, number: #require(lucky), lasting: day, endedAt: end)
    }

    // MARK: What is shown

    private struct Pages: Equatable {
        let skills: [SkillPayload]
        let log: [WorkoutSummaryPayload]
        let chests: [SessionDropBundlePayload]
        let bag: BagPayload
        let pets: [SkillPetPayload]

        var found: Set<String> { Set(pets.filter(\.owned).map(\.skill)) }
        var held: [String: Int] { Dictionary(bag.stacks.map { ($0.itemID.rawValue, $0.quantity) }, uniquingKeysWith: +) }
    }

    /// It moves on by an hour for each workout, as the limits on what a player may ask expect.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        /// 06:00 on a Monday, so that the hours to come stay clear of a weekend.
        private var time = Date(timeIntervalSince1970: 1_797_832_800)
        var now: Date { lock.withLock { time } }
        func passAnHour() { lock.withLock { time += 3_600 } }
    }

    private struct Server: Sendable {
        let client: any TestClientProtocol
        let clock: Clock
        let watchKey: String

        func read(_ path: String) async throws -> Data { try await Self.ask(client, .get, path, key: WorkoutToRewardTests.readKey) }

        /// Whether it was known already.
        func send(_ workout: Workout, fromTheWatch: Bool) async throws -> Bool {
            struct Receipt: Decodable { let duplicate: Bool }
            return try JSONDecoder().decode(Receipt.self, from: await write(workout.path, workout.body, fromTheWatch)).duplicate
        }

        func open(_ workout: Workout, fromTheWatch: Bool) async throws -> OpenDropsResponse {
            try APIJSONCoding.decode(OpenDropsResponse.self, from: await write("/drops/\(workout.id)/open", nil, fromTheWatch))
        }

        private func write(_ path: String, _ body: Data?, _ fromTheWatch: Bool) async throws -> Data {
            try await Self.ask(client, .post, path, key: fromTheWatch ? watchKey : WorkoutToRewardTests.writeKey, body)
        }

        static func ask(_ client: any TestClientProtocol, _ method: HTTPRequest.Method, _ path: String, key: String,
                        _ body: Data? = nil) async throws -> Data {
            let (status, answer) = try await client.execute(
                uri: path, method: method, headers: [.authorization: key, .init("X-Ironroad-Outcome-Extras")!: "1"],
                body: body.map { ByteBuffer(bytes: $0) }) { ($0.status, Data(buffer: $0.body)) }
            try #require(status == .ok, "\(path) answered \(status.code): \(String(decoding: answer, as: UTF8.self))")
            return answer
        }

        func pages() async throws -> Pages {
            Pages(
                skills: try JSONDecoder().decode(SkillsPayload.self, from: await read("/skills")).skills,
                log: try JSONDecoder().decode(WorkoutListPayload.self, from: await read("/workouts")).workouts,
                chests: try APIJSONCoding.decode(SessionDropsPayload.self, from: await read("/drops")).bundles,
                bag: try APIJSONCoding.decode(BagPayload.self, from: await read("/bag")),
                pets: try JSONDecoder().decode(SkillPetsPayload.self, from: await read("/pets")).pets)
        }
    }

    private func withServer(_ body: @escaping @Sendable (Server) async throws -> Void) async throws {
        let clock = Clock(), database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: Self.readKey, at: clock.now)
        let set = SQLiteStoreSet(
            database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
            now: { clock.now }, projectionBodyMassResolver: { _, _, _ in 80 }, diariesEnabled: true, mixingEnabled: true, outfits: .live,
            refreshExerciseTemplates: { Self.templates })
        let forecast = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: set.exerciseTemplates,
            fetchLibrary: { HevyRoutineLibrary(routines: [], folders: [], fetchedAt: $0) }, connection: "test",
            configuredBodyMassKilograms: 80, now: { clock.now }, playerTemplates: set.stores.playerTemplates)
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent("workout-to-reward-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: archive) }
        let composition = try await ServerComposition.build(
            stores: set.stores,
            settings: ServerSettings(
                webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey,
                bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                archiveDirectory: archive, activityScoringEnabled: true),
            fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(), now: { clock.now },
            diariesEnabled: true, xpForecast: forecast, xpForecastEnabled: true, trainParts: Set(TrainPart.allCases),
            mixingEnabled: true, outfits: .live, logger: Logger(label: "test.workout-to-reward"))
        let runner = composition.runner
        try await Application(router: composition.router).test(.router) { client in
            struct Made: Decodable { let watchKey: String }
            let made = try JSONDecoder().decode(Made.self, from: await Server.ask(client, .post, "/watch/key", key: Self.writeKey))
            try await body(Server(client: client, clock: clock, watchKey: made.watchKey))
            await runner.drain()
        }
    }

    // MARK: The whole way

    @Test("A workout of every kind, from the iPhone and from the Watch, is on every page with the same XP and is paid once, and so are its chest and its pet")
    func everyKind() async throws {
        try await withServer { server in
            let ride = try Self.luckyDay(endedAt: server.clock.now)
            let rideHasChest = try await play(ride, fromTheWatch: false, on: server)
            let pet = try await server.pages().pets.first { $0.skill == Skill.endurance.rawValue }
            #expect(rideHasChest && pet?.sourceWorkoutID == ride.id, "a lucky day on the bike")

            let kinds = Kind.known
            var liftHasChest = false, number = 0
            // The server draws a lift's luck, so a few more may be needed until one has won a chest.
            while number < 2 * kinds.count || (!liftHasChest && number < 60) {
                let round = number / kinds.count, kind = round < 2 ? kinds[number % kinds.count] : .lift
                server.clock.passAnHour()
                // The second of its kind is faster, which wins a run its medal.
                let workout = try Workout(kind, number: number, saving: 20 * Double(round), endedAt: server.clock.now)
                let hasChest = try await play(workout, fromTheWatch: kind.comesFromAWatch && !round.isMultiple(of: 2), on: server)
                if kind == .lift, hasChest { liftHasChest = true }
                if kind == .run {
                    let row = try await server.pages().log.first { $0.id == workout.id }
                    #expect((row?.medal != nil) == (round > 0), "the medal of run \(round + 1)")
                }
                number += 1
            }
            #expect(liftHasChest)
        }
    }

    /// Whether it won a chest.
    private func play(_ workout: Workout, fromTheWatch: Bool, on server: Server) async throws -> Bool {
        let name = "\(workout.kind) from the \(fromTheWatch ? "Watch" : "iPhone")"
        let before = try await server.pages()
        let wasKnown = try await server.send(workout, fromTheWatch: fromTheWatch)
        #expect(!wasKnown, "\(name)")

        // The Log, the workout's own page and the result that is shown at the end say one figure.
        let after = try await server.pages()
        let rows = after.log.filter { $0.id == workout.id }
        #expect(rows.count == 1, "\(name) in the Log")
        let page = try JSONDecoder().decode(WorkoutDetailPayload.self, from: await server.read("/workouts/\(workout.id)"))
        let resultID = try #require(page.resultID, "\(name) has no result")
        let result = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: await server.read("/outcomes/\(resultID)"))
        #expect(result.workoutID == workout.id && result.totalXP > 0, "\(name)")
        let bySkill = result.skillAwards.reduce(0.0) { $0 + $1.xpAwarded }
        for shown in [rows.first?.totalXP ?? 0, page.totalXP, bySkill] {
            #expect(abs(shown - result.totalXP) < 0.01, "\(name): \(shown) of \(result.totalXP) XP")
        }

        // Home has gained exactly that, and stands at the levels the result says.
        for (was, now) in zip(before.skills, after.skills) {
            let award = result.skillAwards.first { $0.skill.rawValue == now.skill }
            #expect(abs(now.totalXP - was.totalXP - (award?.xpAwarded ?? 0)) < 0.01, "\(name): \(now.skill)")
            #expect(now.level == (award?.levelAfter ?? was.level), "\(name): \(now.skill)")
        }

        #expect(after.found.subtracting(before.found) == Set(result.petWins.map(\.rawValue)), "\(name): pets")

        // A chest that the result promises is there, shut, and no other is.
        let chest = after.chests.first { $0.workoutID == workout.id }
        if case .sealed(let dropID, _)? = result.reward {
            #expect(dropID == workout.id && chest?.state == .unopened, "\(name): chest")
        } else {
            #expect(chest == nil, "\(name): a chest its result does not name")
        }

        // Sent again after a lost answer, and by the other device, which has it from Health.
        for isWatch in workout.kind.comesFromAWatch ? [fromTheWatch, !fromTheWatch] : [fromTheWatch] {
            let isKnown = try await server.send(workout, fromTheWatch: isWatch)
            #expect(isKnown, "\(name), sent again")
        }
        let afterCopies = try await server.pages()
        #expect(afterCopies == after, "\(name): a copy of it changed something")

        // Opened on the other device, its things are in the bag once.
        guard let chest else { return false }
        func count(_ items: [SessionDropItemPayload]) -> [String: Int] {
            Dictionary(items.map { ($0.itemID, $0.quantity) }, uniquingKeysWith: +)
        }
        let inside = count(chest.items)
        let first = try await server.open(workout, fromTheWatch: !fromTheWatch), again = try await server.open(workout, fromTheWatch: fromTheWatch)
        #expect(!inside.isEmpty && count(first.items) == inside && count(again.items) == inside, "\(name): what the chest held")
        #expect(!first.duplicate && again.duplicate, "\(name): opened twice")
        let opened = try await server.pages()
        #expect(opened.held == after.held.merging(inside, uniquingKeysWith: +), "\(name): the bag")
        #expect(opened.skills == after.skills && opened.log == after.log, "\(name): opening a chest pays no XP")
        return true
    }
}
