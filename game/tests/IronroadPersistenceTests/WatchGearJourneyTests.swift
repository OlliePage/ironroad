import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadPersistence
@testable import IronroadServer

/// What can be proved of `pl-equipment-progression-release` without a Watch on
/// a wrist: gear from the Watch alone, through the whole server.
///
/// The requests are the Watch's own. `game/tests/Fixtures/watch-gear/requests.json`
/// is held from both sides: `WatchActionsTests` checks that the app sends
/// exactly these, and here the server is given exactly these.
@Suite("Gear from the Watch alone, through the whole server")
struct WatchGearJourneyTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let iPhoneKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let installation = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
    private static let start = Date(timeIntervalSince1970: 1_790_000_000)
    private static let bench = HevyExerciseTemplate(
        id: "bench", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps, .shoulders], isCustom: false)

    private struct Sent: Decodable, Sendable {
        let method: String
        let path: String
        let body: String?
    }

    private static func requests() throws -> [String: Sent] {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try JSONDecoder().decode([String: Sent].self,
                                        from: Data(contentsOf: tests.appendingPathComponent("Fixtures/watch-gear/requests.json")))
    }

    // MARK: A server

    /// "first", "second", and then "day-2" and on.
    private static func ended(_ id: String) -> Date {
        let day = id == "first" ? 0 : id == "second" ? 1 : Int(id.dropFirst(4)) ?? 0
        return start.addingTimeInterval(Double(day) * 86_400)
    }

    /// The same lift every day.
    private static func workout(_ id: String) -> HevyWorkout {
        let formatter = ISO8601DateFormatter()
        return HevyWorkout(
            id: id, title: id, startTime: formatter.string(from: ended(id).addingTimeInterval(-3_600)),
            endTime: formatter.string(from: ended(id)),
            exercises: [HevyExercise(title: "Bench Press (Barbell)", exerciseTemplateID: "bench",
                                     sets: (0..<8).map { _ in HevySet(type: .normal, weightKg: 80, reps: 8) })])
    }

    /// Moves only when a workout is finished.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = WatchGearJourneyTests.start.addingTimeInterval(-7_200)
        var now: Date { lock.withLock { date } }
        func set(_ date: Date) { lock.withLock { self.date = date } }
    }

    private struct Answer: Sendable, Equatable {
        let status: HTTPResponse.Status
        let body: Data

        func decoded<Value: Decodable>(as type: Value.Type) throws -> Value { try APIJSONCoding.decode(type, from: body) }

        func errorCode() throws -> String {
            struct Refusal: Decodable {
                struct Detail: Decodable { let code: String }
                let error: Detail
            }
            return try decoded(as: Refusal.self).error.code
        }

        /// What is on the head, of the bag that a change is answered with.
        func head() throws -> String? { try decoded(as: BagPayload.self).worn.first { $0.slot == "head" }?.itemID }
    }

    private struct Server: Sendable {
        let clock: Clock
        let database: IronroadDatabase
        let scoring: ScoringWorkoutProcessor
        let runner: DetachedBackgroundRunner
        let client: any TestClientProtocol
        let requests: [String: Sent]

        func finish(_ id: String) async throws {
            clock.set(ended(id).addingTimeInterval(60))
            try await scoring.process(workoutID: id)
            await runner.drain()
        }

        /// Puts a piece in a workout's box, which chance would do once in many.
        func pack(_ item: ItemID, in id: String) async throws {
            try await database.writer.write { db in
                try db.execute(sql: """
                    INSERT OR IGNORE INTO session_drop (user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at)
                    VALUES ('owner', ?, ?, 1, 0.001, 0.01, ?, NULL)
                    """, arguments: [id, item.rawValue, ended(id).timeIntervalSince1970])
            }
        }

        func send(_ method: HTTPRequest.Method, _ path: String, _ body: String? = nil, key: String) async throws -> Answer {
            let response = try await client.execute(
                uri: path, method: method,
                // The last says that this app knows a result can name what broke.
                headers: [.authorization: key, .contentType: "application/json", .init("X-Ironroad-Broken-Gear")!: "1"],
                body: body.map { ByteBuffer(string: $0) })
            return Answer(status: response.status, body: Data(buffer: response.body))
        }

        /// One of the Watch's own requests, byte for byte.
        func send(_ name: String, key: String) async throws -> Answer {
            let sent = try #require(requests[name], "\(name) is not in requests.json")
            let method = try #require(HTTPRequest.Method(rawValue: sent.method))
            return try await send(method, sent.path, sent.body, key: key)
        }

        /// What the iPhone gets for its Watch.
        func watchKey() async throws -> String {
            struct Made: Decodable { let watchKey: String }
            let answer = try await send(.post, "/watch/key", key: iPhoneKey)
            try #require(answer.status == .ok)
            return try JSONDecoder().decode(Made.self, from: answer.body).watchKey
        }

        /// The bag as each of the player's devices reads it.
        func bag() async throws -> BagPayload { try await send(.get, "/bag", key: readKey).decoded(as: BagPayload.self) }

        func gear() async throws -> WornBag.Gear? {
            try await send(.get, "/bag", key: readKey).decoded(as: WornBag.self).gear
        }

        /// What the hood reads, from 100 down to 0. A piece the bag does not name reads 100.
        func hoodLeft() async throws -> Int { try await gear()?.pieces.first { $0.itemID == "leather_hood" }?.left ?? 100 }

        /// What a workout's result says broke in it.
        func broke(in id: String) async throws -> [String] {
            struct Page: Decodable {
                struct Outcome: Decodable { let workoutID: String?, brokenGear: [String]? }
                let outcomes: [Outcome]
            }
            let page = try await send(.get, "/outcomes?state=unseen&limit=50", key: readKey).decoded(as: Page.self)
            return try #require(page.outcomes.first { $0.workoutID == id }).brokenGear ?? []
        }

        /// What the hood multiplied a workout's XP by, or nil if it was not on.
        func hoodPaid(in id: String) async throws -> Double? {
            try await database.writer.read { db in
                try Double.fetchOne(db, sql: """
                    SELECT json_extract(piece.value, '$.multiplier') FROM workout_scoring_input input
                    JOIN json_each(input.input_json, '$.outfit.worn') piece
                    WHERE input.workout_id = ? AND json_extract(piece.value, '$.itemID') = 'leather_hood'
                    """, arguments: [id])
            }
        }

        func repairHood(_ number: Int, for thousandths: Int64, key: String) async throws -> Answer {
            try await send(.post, "/bag/repairs", """
                {"itemID":"leather_hood","thousandths":\(thousandths),"transactionID":"repair-11111111-1111-4111-8111-00000000000\(number)"}
                """, key: key)
        }

        func paid(for id: String) async throws -> Paid {
            let page = try await send(.get, "/outcomes?state=unseen&limit=50", key: readKey).decoded(as: WorkoutOutcomeListPayload.self)
            let outcome = try #require(page.outcomes.first { $0.workoutID == id })
            return try await database.writer.read { db in
                Paid(outcome: outcome,
                     xp: try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE workout_id = ? AND kind = 'earned'",
                                          arguments: [id]).reduce(into: [:]) { $0[$1["skill"] as String] = $1["xp"] as Double },
                     toldWatch: try Int.fetchOne(db, sql: """
                        SELECT COUNT(*) FROM level_up_push_delivery WHERE event_id = ? AND platform = 'watchos'
                        """, arguments: [outcome.id]) ?? 0)
            }
        }
    }

    /// What wear adds to the bag (`it-degradation`), by its names on the wire.
    private struct WornBag: Decodable, Sendable {
        struct Gear: Decodable, Sendable {
            struct Piece: Decodable, Sendable { let itemID: String, left: Int, repairThousandths: Int64 }
            let kineticsThousandths: Int64
            let pieces: [Piece]
        }
        let gear: Gear?
    }

    private struct Paid: Sendable {
        let outcome: WorkoutOutcomePayload
        let xp: [String: Double]
        /// The level-ups waiting to be sent to the Watch.
        let toldWatch: Int
    }

    private func withServer<Value: Sendable>(_ body: @escaping @Sendable (Server) async throws -> Value) async throws -> Value {
        try await AccountDataFixture.inFolder { folder in
            let clock = Clock()
            let database = try IronroadDatabase.inMemory()
            let requests = try Self.requests()
            try await SQLiteRecoveryEnergyRules.record(
                version: ServerConfiguration.defaultEnergyRulesVersion, at: Date(timeIntervalSince1970: 1), in: database)
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: Self.readKey, at: clock.now)
            _ = try await SQLiteDevicePushRegistrationStore(database: database).register(
                installationID: Self.installation, platform: .watchos, environment: .sandbox,
                token: PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "1", at: clock.now, for: .owner)
            let set = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { clock.now }, deliveryCreationEnabled: true, projectionBodyMassResolver: { _, _, _ in 80 }, outfits: .live,
                refreshExerciseTemplates: { [Self.bench] })
            let settings = ServerSettings(
                webhookSecret: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8", webhookPath: "/webhooks/hevy",
                readAPIKey: Self.readKey, appWriteAPIKey: Self.iPhoneKey, signIn: .owner, bodyMassKilograms: 80,
                failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                archiveDirectory: folder.appendingPathComponent("archive"), activityScoringEnabled: true)
            let composition = try await ServerComposition.build(
                stores: set.stores, settings: settings, fetchWorkout: { Self.workout($0) }, currentUser: SingleOwnerUserResolver(),
                now: { clock.now }, outfits: .live, logger: .init(label: "test.watch-gear"))
            let (scoring, runner) = (composition.scoringProcessor, composition.runner)
            return try await Application(router: composition.router).test(.router) { client in
                try await body(Server(clock: clock, database: database, scoring: scoring, runner: runner, client: client, requests: requests))
            }
        }
    }

    // MARK: Open, wear, and be paid

    @Test("Opened and put on from the Watch, a find pays from the next workout, by just what it says, and the Watch is told")
    func openWearAndBePaid() async throws {
        let bare = try await withServer { server -> Paid in
            try await server.finish("first")
            try await server.finish("second")
            return try await server.paid(for: "second")
        }
        let geared = try await withServer { server -> Paid in
            try await server.finish("first")
            try await server.pack("leather_hood", in: "first")
            let watch = try await server.watchKey()

            let opened = try await server.send("openBox", key: watch)
            #expect(opened.status == .ok)
            #expect(try opened.decoded(as: OpenDropsResponse.self).items.contains { $0.itemID == "leather_hood" })
            #expect(try await server.bag().worn.isEmpty, "opening puts nothing on")

            let worn = try await server.send("wearHood", key: watch)
            #expect(worn.status == .ok)
            #expect(try worn.head() == "leather_hood")
            // The iPhone reads the same, and what it adds.
            let bag = try await server.bag()
            #expect(bag.worn == [WornItemPayload(slot: "head", itemID: "leather_hood")])
            #expect(bag.liftingXPMultiplier == OutfitLadder.live.multiplier(for: "leather_hood"))

            let before = try await server.database.writer.read { try Double.fetchOne($0, sql: "SELECT SUM(xp) FROM xp_event") }
            #expect(try await server.send("wearHood", key: watch).status == .ok, "the same again, after a lost answer")
            let after = try await server.database.writer.read { try Double.fetchOne($0, sql: "SELECT SUM(xp) FROM xp_event") }
            #expect(before == after, "gear pays nothing for work already done")

            try await server.finish("second")
            return try await server.paid(for: "second")
        }

        let share = try #require(OutfitLadder.live.multiplier(for: "leather_hood"))
        #expect(share > 1)
        #expect(!bare.xp.isEmpty && geared.xp.keys.sorted() == bare.xp.keys.sorted())
        for (skill, xp) in bare.xp { #expect(abs((geared.xp[skill] ?? 0) / xp - share) < 1e-9, "\(skill)") }
        // The result the Watch shows is that same XP, and each level in it is on its way there.
        #expect(abs(geared.outcome.totalXP - geared.xp.values.reduce(0, +)) < 1e-6)
        let levels = try LevelUpNotificationContent.notices(for: geared.outcome).count
        #expect(levels > 0 && geared.toldWatch == levels)
    }

    @Test("The Watch and the iPhone change the same head, and the last one to ask is what both then see")
    func twoDevices() async throws {
        try await withServer { server in
            try await server.finish("first")
            try await server.pack("leather_hood", in: "first")
            let watch = try await server.watchKey()
            _ = try await server.send("openBox", key: watch)

            #expect(try await server.send("wearHood", key: watch).status == .ok)
            #expect(try await server.send("takeOff", key: Self.iPhoneKey).status == .ok)
            #expect(try await server.bag().worn.isEmpty)
            #expect(try await server.send("wearHood", key: Self.iPhoneKey).status == .ok)
            let off = try await server.send("takeOff", key: watch)
            #expect(off.status == .ok)
            #expect(try off.head() == nil)
            #expect(try await server.bag().worn.isEmpty)
            #expect(try await server.bag().stacks.contains { $0.itemID == "leather_hood" }, "taken off is not thrown away")
        }
    }

    @Test("The Watch wears nothing the player has not got or cannot carry, and what was on stays on")
    func refused() async throws {
        try await withServer { server in
            try await server.finish("first")
            try await server.pack("leather_hood", in: "first")
            let watch = try await server.watchKey()
            // Still in its box.
            let boxed = try await server.send("wearHood", key: watch)
            #expect(boxed.status == .conflict)
            #expect(try boxed.errorCode() == "item_not_owned")

            _ = try await server.send("openBox", key: watch)
            #expect(try await server.send("wearHood", key: watch).status == .ok)
            try await server.database.writer.write { db in
                try bagAdjust(db, item: "blackiron_helm", by: 1, at: server.clock.now, for: .owner)
            }
            // It asks for level 75, which one workout never reaches.
            let heavy = try await server.send("wearHelm", key: watch)
            #expect(heavy.status == .conflict)
            #expect(try heavy.errorCode() == "requirement_not_met")
            #expect(try await server.bag().worn == [WornItemPayload(slot: "head", itemID: "leather_hood")])
        }
    }

    // MARK: Break, and be repaired

    @Test("Worn out, a piece is off the body and pays nothing until Kinetics repair it, and then the Watch puts it back on")
    func breakAndRepair() async throws {
        let full = try #require(OutfitLadder.live.multiplier(for: "leather_hood"))
        try await withServer { server in
            // A new database forges from the real day it was made, which is
            // after these workouts. Players' servers have forged since before them.
            try await server.database.writer.write { db in
                try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0")
            }
            try await server.finish("first")
            try await server.pack("leather_hood", in: "first")
            let watch = try await server.watchKey()
            _ = try await server.send("openBox", key: watch)
            #expect(try await server.send("wearHood", key: watch).status == .ok)

            // Workout after workout, until it is no longer on the head.
            var day = 1
            var readings = [try await server.hoodLeft()]
            while try await !server.bag().worn.isEmpty, day < 60 {
                day += 1
                try await server.finish("day-\(day)")
                let paid = try #require(try await server.hoodPaid(in: "day-\(day)"))
                #expect(abs(paid - full) < 1e-12, "it gives all it has until it breaks, day \(day)")
                let left = try await server.hoodLeft()
                if left != readings.last { readings.append(left) }
            }
            #expect(readings == [100, 75, 50, 25, 0])
            #expect(day == 21, "twenty workouts")
            #expect(try await server.broke(in: "day-20").isEmpty)
            #expect(try await server.broke(in: "day-21") == ["leather_hood"], "the player is told, by the workout that did it")
            #expect(try await server.bag().stacks.contains { $0.itemID == "leather_hood" }, "broken, and still the player's")

            // The Watch cannot put it on, and the next workout pays nothing for it.
            let broken = try await server.send("wearHood", key: watch)
            #expect(broken.status == .conflict)
            #expect(try broken.errorCode() == "item_broken")
            #expect(try await server.bag().worn.isEmpty)
            try await server.finish("day-\(day + 1)")
            #expect(try await server.hoodPaid(in: "day-\(day + 1)") == nil)

            // A Watch may not spend Kinetics
            // (`docs/superpowers/specs/2026-12-26-watch-key-design.md`), and asking costs nothing.
            let before = try #require(try await server.gear())
            let price = try #require(before.pieces.first { $0.itemID == "leather_hood" }).repairThousandths
            #expect(price > 0 && before.kineticsThousandths >= price)
            let asked = try await server.repairHood(1, for: price, key: watch)
            #expect(asked.status == .forbidden)
            #expect(try asked.errorCode() == "key_not_allowed")
            #expect(try await server.gear()?.kineticsThousandths == before.kineticsThousandths)
            #expect(try await server.hoodLeft() == 0)

            // The iPhone's key repairs it, once, however often it asks.
            for _ in 0..<2 { #expect(try await server.repairHood(2, for: price, key: Self.iPhoneKey).status == .ok) }
            #expect(try await server.hoodLeft() == 100)
            let spent = try await server.database.writer.read { db in
                try Int64.fetchOne(db, sql: "SELECT SUM(thousandths) FROM kinetics_ledger WHERE item_id = 'leather_hood'")
            }
            #expect(spent == -price)
            #expect(try await server.bag().worn.isEmpty, "it stays off until the player puts it on")

            let again = try await server.send("wearHood", key: watch)
            #expect(again.status == .ok)
            #expect(try again.head() == "leather_hood")
            try await server.finish("day-\(day + 2)")
            let paidAgain = try #require(try await server.hoodPaid(in: "day-\(day + 2)"))
            #expect(abs(paidAgain - full) < 1e-12)
        }
    }
}
