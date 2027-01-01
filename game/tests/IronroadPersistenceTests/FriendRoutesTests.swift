import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence

/// `/friends` through the whole server, over its own database. Everybody here
/// is made up.
@Suite("Friends, through the whole server")
struct FriendRoutesTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: TimeInterval = 86_400
    private static let (alex, rowan, sandy) = (UserID.owner, try! UserID("rowan"), try! UserID("sandy"))

    // MARK: What the others see

    /// The Friends disclosure covers exactly the fields checked here.
    @Test("Every player has an outfit, even when all their slots are empty")
    func nothingElse() async throws {
        try await withServer { server in
            try await server.name(Self.rowan, "Ro")
            let answer = try #require(try JSONSerialization.jsonObject(with: await server.friends(of: Self.alex)) as? [String: Any])
            #expect(Set(answer.keys) == ["you", "friends", "yourOutfit"])
            let friends = try #require(answer["friends"] as? [[String: Any]])
            #expect(friends.allSatisfy { Set($0.keys) == ["name", "levels", "outfit"] })
            for value in [answer["yourOutfit"]] + friends.map({ $0["outfit"] }) {
                let outfit = try #require(value as? [String: [String: String]])
                #expect(outfit == ["worn": [:]])
            }
            #expect(friends.compactMap { $0["name"] as? String } == ["Ro", "New player"], "Sandy has not chosen one yet")
            for levels in [answer["you"]] + friends.map({ $0["levels"] }) {
                let levels = try #require(levels as? [String: Any])
                #expect(Set(levels.keys) == ["totalLevel", "skills"])
                let skills = try #require(levels["skills"] as? [[String: Any]])
                #expect(skills.compactMap { $0["skill"] as? String } == Skill.allCases.map(\.rawValue))
                #expect(skills.allSatisfy { Set($0.keys) == ["skill", "level"] })
            }
        }
    }

    @Test("Everybody sees current gear from the bag and drops, including when an old phone hid it",
          arguments: [false, true])
    func wornGear(legacyHidden: Bool) async throws {
        try await withServer { server in
            try await server.database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at) VALUES
                        ('rowan', 'leather_hood', 2, 'head', 1),
                        ('rowan', 'wayfarer_boots', 1, NULL, 1);
                    INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                        VALUES ('private-source', 'earned', 60, 'rowan');
                    INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id)
                        VALUES ('private-source', 'Personal session', 50, 60, 'rowan');
                    INSERT INTO equipment_drop
                        (user_id, item_id, slot, source_workout_id, base_workout_xp, roll, chance, acquired_at, equipped_at)
                        VALUES ('rowan', 'ironbound_barbell', 'weapon', 'private-source', 1250, 0.01, 0.25, 60, 80);
                    """)
            }
            if legacyHidden {
                try await server.database.writer.write {
                    try $0.execute(sql: "INSERT INTO friend_outfit (user_id, visibility) VALUES ('rowan', 'hidden')")
                }
            }
            let worn = FriendOutfit(worn: ["head": "leather_hood", "weapon": "ironbound_barbell"])
            #expect(try await server.payload(of: Self.rowan).yourOutfit == worn)
            #expect(try await server.payload(of: Self.sandy).friends.last?.outfit == worn)
            let obsolete = try await server.call(.put, "/friends/outfit", #"{"shared":false}"#, as: Self.rowan)
            #expect(obsolete.status == .notFound)
            let publicData = try await server.friends(of: Self.alex)
            let alex = try APIJSONCoding.decode(FriendsPayload.self, from: publicData)
            #expect(alex.friends.first?.outfit == worn)
            #expect(alex.friends.last?.outfit?.worn == [:])
            let json = try #require(try JSONSerialization.jsonObject(with: publicData) as? [String: Any])
            let rows = try #require(json["friends"] as? [[String: Any]])
            let outfit = try #require(rows.first?["outfit"] as? [String: [String: String]])
            #expect(outfit == ["worn": worn.worn])

            try await server.database.writer.write {
                try $0.execute(sql: "UPDATE bag_item SET worn_slot = NULL WHERE user_id = 'rowan'")
            }
            #expect(try await server.payload(of: Self.sandy).friends.last?.outfit?.worn == ["weapon": "ironbound_barbell"])
            try await server.database.writer.write {
                try $0.execute(sql: "UPDATE equipment_drop SET equipped_at = NULL WHERE user_id = 'rowan'")
            }
            #expect(try await server.payload(of: Self.alex).friends.first?.outfit?.worn == [:])
        }
    }

    @Test("All three players see the same human outfits but fetch only their own rival")
    func separateRivals() async throws {
        try await withServer { server in
            let profiles = SQLiteRivalProfileStore(database: server.database)
            let players = [(Self.alex, "Alex", "Birch", "leather_hood"),
                           (Self.rowan, "Rowan", "Flint", "leather_jerkin"),
                           (Self.sandy, "Sandy", "Hazel", "wayfarer_boots")]
            for (user, name, rival, item) in players {
                try await server.name(user, name)
                _ = try await profiles.save(.init(state: .active, name: rival), at: Self.start, for: user)
                let slot = try #require(ItemCatalog.item(ItemID(rawValue: item))?.slot?.rawValue)
                try await server.database.writer.write {
                    try $0.execute(sql: """
                        INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                        VALUES (?, ?, 1, ?, 1)
                        """, arguments: [user.rawValue, item, slot])
                }
            }
            for (viewer, _, ownRival, _) in players {
                let list = try await server.payload(of: viewer)
                let others = players.filter { $0.0 != viewer }
                #expect(list.friends.map(\.name) == others.map { $0.1 })
                for (row, other) in zip(list.friends, others) {
                    let outfit = try #require(row.outfit)
                    #expect(Array(outfit.worn.values) == [other.3])
                }
                let result = try await server.call(.get, "/rival", as: viewer)
                try #require(result.status == .ok)
                let profile = try APIJSONCoding.decode(RivalProfile.self, from: result.body)
                #expect(profile.settings.name == ownRival)
            }
        }
    }

    /// The other player here has trained, fought, run, planned, weighed
    /// themselves and named exercises: a row in every account table.
    @Test("Of all that a player keeps, others see only a name, levels and worn catalogue items",
          arguments: AccountDataFixture.users)
    func privateRecord(other: UserID) async throws {
        try await AccountDataFixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await AccountDataFixture.copy(in: folder))
            let reader: UserID = other == .owner ? AccountDataFixture.friend : .owner
            // The fixture's accounts are made-up rows, and those are closed.
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE account SET erase_requested_at = NULL")
                try db.execute(sql: "UPDATE account SET closed_at = NULL")
            }
            let payload = try await SQLiteFriendStore(database: database).friends(at: AccountDataFixture.day(0), for: reader)
            let seen = try #require(payload.friends.first)
            #expect(payload.friends.count == 1 && seen.levels.totalLevel > Skill.allCases.count, "They have trained")

            let outfit = try #require(seen.outfit)
            for (slot, id) in outfit.worn {
                let expected = EquipmentItemID(rawValue: id).map { EquipmentCatalog.item($0).slot.rawValue }
                    ?? ItemCatalog.item(ItemID(rawValue: id))?.slot?.rawValue
                #expect(expected == slot)
            }
            var row = try #require(try JSONSerialization.jsonObject(with: APIJSONCoding.encode(seen)) as? [String: Any])
            #expect(row.removeValue(forKey: "outfit") as? [String: [String: String]] == ["worn": outfit.worn])
            let sent = Self.values(in: row)
            #expect(Set(sent.texts).subtracting(Skill.allCases.map(\.rawValue)) == ["name of \(other)"])
            #expect(sent.numbers.sorted() == (seen.levels.skills.map(\.level) + [seen.levels.totalLevel]).sorted())
            #expect(seen.levels.skills.allSatisfy { (1...99).contains($0.level) })
        }
    }

    @Test("Everybody sees everybody else at once, and with one account there is only that player")
    func everybody() async throws {
        try await withServer { server in
            try await server.train(Self.sandy, xp: 5_000_000)
            for user in [Self.alex, Self.rowan, Self.sandy] {
                let answer = try await server.payload(of: user)
                #expect(answer.friends.count == 2)
                let players = answer.friends.map(\.levels) + [answer.you]
                let trained = players.filter { $0.totalLevel > Skill.allCases.count }
                #expect(trained.count == 1)
            }
            try await server.database.writer.write { try $0.execute(sql: "UPDATE account SET closed_at = 2 WHERE user_id <> 'owner'") }
            #expect(try await server.payload(of: Self.alex).friends.isEmpty)
        }
    }

    @Test("Nobody is sent an account's id, their own included, or what Ollie calls somebody else")
    func noAccounts() async throws {
        try await withServer { server in
            try await server.database.writer.write { db in
                try db.execute(sql: "UPDATE account SET label = 'Marchbanks from work' WHERE user_id = 'owner'")
                try db.execute(sql: "UPDATE account SET label = 'Quillfeather from work' WHERE user_id = 'rowan'")
            }
            for (user, own) in [(Self.alex, "Marchbanks from work"), (Self.rowan, "Quillfeather from work")] {
                let texts = Self.values(in: try JSONSerialization.jsonObject(with: await server.friends(of: user))).texts
                for account in [Self.alex, Self.rowan, Self.sandy] { #expect(!texts.contains(account.rawValue)) }
                #expect(texts.filter { $0.contains("from work") } == [own])
                try await server.name(user, "Kit")
                let named = try await server.payload(of: user)
                #expect(named.name == "Kit" && named.suggestedName == nil, "It is only to start them off")
            }
        }
    }

    // MARK: The same levels as the player's own

    @Test("The others see the levels the player's own Skills screen shows, before a drop, on the day and after it", arguments: [true, false])
    func sameLevels(liveDecay: Bool) async throws {
        try await withServer(liveDecay: liveDecay) { server in
            try await server.train(Self.rowan, xp: 200_000)
            var totals: Set<Int> = []
            for _ in 0..<12 {
                let seen = try #require(try await server.payload(of: Self.alex).friends.first).levels
                let own = try await server.ownSkills(of: Self.rowan)
                #expect(seen.totalLevel == own.totalLevel)
                let levels = Dictionary(uniqueKeysWithValues: seen.skills.map { ($0.skill, $0.level) })
                for skill in own.skills { #expect(levels[skill.skill] == skill.level, "\(skill.skill)") }
                #expect(try await server.payload(of: Self.rowan).you == seen, "They see of themselves what the others do")
                totals.insert(seen.totalLevel)
                server.clock.advance(by: 5 * Self.day)
            }
            #expect(liveDecay == (totals.count > 1), "The test should cross a drop when levels fade: \(totals)")
        }
    }

    // MARK: A name

    @Test("A name is trimmed and seen by everybody at once, and it is the player's own alone that changes")
    func naming() async throws {
        try await withServer { server in
            for name in ["Ro", "Rowan", "Rowan"] {
                let answer = try await server.call(.put, "/friends/name", #"{"name":" \#(name) "}"#, as: Self.rowan)
                #expect(answer.status == .ok && answer.body == Data(#"{"name":"\#(name)"}"#.utf8), "It tells of nobody else")
                #expect(try await server.payload(of: Self.rowan).name == name)
                #expect(try await server.payload(of: Self.alex).friends.map(\.name) == [name, "New player"])
            }
            #expect(try await server.payload(of: Self.alex).name == nil)
        }
    }

    @Test("What cannot be a name says why, in a code the app can read, and the old name stays")
    func refusals() async throws {
        try await withServer { server in
            try await server.name(Self.rowan, "Ro")
            for (body, status, code) in [
                (#"{"name":" "}"#, 400, "name_invalid"), (#"{"name":"\#(String(repeating: "x", count: 41))"}"#, 400, "name_invalid"),
                (#"{"name":"Ro\nwan"}"#, 400, "name_invalid"), (#"{"name":"ro@example.com"}"#, 400, "name_invalid"), ("{}", 400, "invalid_request"), ("", 400, "invalid_request"),
                (#"{"name":"Ro","email":"ro@example.com"}"#, 400, "invalid_request"),
                (String(repeating: " ", count: 1_025), 413, "payload_too_large")
            ] {
                let answer = try await server.call(.put, "/friends/name", body, as: Self.rowan)
                #expect(answer.status.code == status && Self.errorCode(answer.body) == code, "\(body.prefix(80))")
            }
            let withTheWrongKey = try await server.call(.put, "/friends/name", #"{"name":"Kit"}"#, as: Self.rowan, key: \.read)
            #expect(withTheWrongKey.status == .unauthorized)
            #expect(try await server.payload(of: Self.rowan).name == "Ro")
        }
    }

    // MARK: Out of order

    @Test("The log never has a name, or two players in it, whatever is done and whatever goes wrong")
    func quietLog() async throws {
        try await withServer { server in
            try await server.name(Self.rowan, "Ro Quillfeather")
            _ = try await server.payload(of: Self.alex)
            // The table goes, so each of these fails in the database.
            try await server.database.writer.write { try $0.execute(sql: "DROP TABLE player_name") }
            let before = server.log.lines.count
            for (method, path, body) in [
                (.get, "/friends", nil), (.put, "/friends/name", #"{"name":"Ro Quillfeather"}"#)
            ] as [(HTTPRequest.Method, String, String?)] {
                let answer = try await server.call(method, path, body, as: Self.rowan)
                #expect(answer.status == .serviceUnavailable && Self.errorCode(answer.body) == "service_unavailable", "\(method) \(path)")
            }
            #expect(server.log.lines.count >= before + 2, "Each fault should be in the log")
            #expect(!server.log.lines.contains { $0.localizedCaseInsensitiveContains("Quillfeather") })
            for line in server.log.lines {
                #expect([Self.alex, Self.rowan, Self.sandy].filter { line.contains($0.rawValue) }.count < 2, "\(line)")
            }
        }
    }

    // MARK: -

    /// Every text and every number in a JSON value, however deep, without its keys.
    private static func values(in json: Any) -> (texts: [String], numbers: [Int]) {
        switch json {
        case let object as [String: Any]: values(in: Array(object.values))
        case let array as [Any]: array.map { values(in: $0) }.reduce(([], [])) { ($0.0 + $1.texts, $0.1 + $1.numbers) }
        case let text as String: ([text], [])
        case let number as NSNumber: ([], [number.intValue])
        default: ([], [])
        }
    }

    private static func errorCode(_ body: Data) -> String? {
        struct Envelope: Decodable { struct Failure: Decodable { let code: String }; let error: Failure }
        return try? JSONDecoder().decode(Envelope.self, from: body).error.code
    }

    /// Moves only when a test moves it.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = FriendRoutesTests.start
        var now: Date { lock.withLock { date } }
        func advance(by seconds: TimeInterval) { lock.withLock { date += seconds } }
    }

    private struct Server: Sendable {
        let folder: URL
        let clock: Clock
        let log: Log
        let database: IronroadDatabase
        let keys: [UserID: SignInKeys]
        let client: any TestClientProtocol

        func call(_ method: HTTPRequest.Method, _ path: String, _ body: String? = nil, as user: UserID,
                  key: KeyPath<SignInKeys, PersonalKey>? = nil) async throws -> (status: HTTPResponse.Status, body: Data) {
            let keys = try #require(keys[user])
            let response = try await client.execute(
                uri: path, method: method,
                headers: [.authorization: (key.map { keys[keyPath: $0] } ?? (method == .get ? keys.read : keys.appWrite)).text],
                body: body.map { ByteBuffer(string: $0) })
            return (response.status, Data(buffer: response.body))
        }

        func name(_ user: UserID, _ name: String) async throws {
            let answer = try await call(.put, "/friends/name", #"{"name":"\#(name)"}"#, as: user)
            try #require(answer.status == .ok, "\(name)")
        }

        func friends(of user: UserID) async throws -> Data {
            let answer = try await call(.get, "/friends", as: user)
            try #require(answer.status == .ok)
            return answer.body
        }

        func payload(of user: UserID) async throws -> FriendsPayload {
            try APIJSONCoding.decode(FriendsPayload.self, from: await friends(of: user))
        }

        /// What the player's own phone asks for.
        func ownSkills(of user: UserID) async throws -> SkillsPayload {
            let key = try #require(keys[user]).read.text
            let response = try await client.execute(uri: "/skills", method: .get,
                headers: [.authorization: key, .init("X-Ironroad-Decay-Forecast")!: "1"], body: nil)
            // As `SkillsAPIClient` reads it: the dates of this answer are numbers.
            return try JSONDecoder().decode(SkillsPayload.self, from: Data(buffer: response.body))
        }

        /// One workout, today.
        func train(_ user: UserID, xp: Double) async throws {
            let at = clock.now.timeIntervalSince1970
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, 'one', 'earned', ?)",
                               arguments: [user.rawValue, at])
                try db.execute(sql: "INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id) VALUES ('one', 'chest', ?, 'earned', ?, ?)",
                               arguments: [xp, at, user.rawValue])
            }
            _ = try await SQLiteDecaySpeedStore(database: database).choose(.normal, at: clock.now, for: user)
        }
    }

    private func withServer(liveDecay: Bool = false, _ body: @escaping @Sendable (Server) async throws -> Void) async throws {
        try await AccountDataFixture.inFolder { folder in
            let database = try IronroadDatabase.inMemory(), signIns = SQLiteSignInStore(database: database)
            var keys: [UserID: SignInKeys] = [:]
            for (user, letter) in [(Self.alex, "a"), (Self.rowan, "b"), (Self.sandy, "c")] {
                try await database.writer.write { db in
                    try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                                   arguments: [user.rawValue, String(repeating: letter, count: 64)])
                }
                keys[user] = try await signIns.begin(for: user, at: Self.start)
            }
            try await Self.serve(database, in: folder, keys: keys, clock: Clock(), liveDecay: liveDecay, body)
        }
    }

    private static func serve(
        _ database: IronroadDatabase, in folder: URL, keys: [UserID: SignInKeys], clock: Clock, liveDecay: Bool,
        _ body: @escaping @Sendable (Server) async throws -> Void
    ) async throws {
        let log = Log()
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default, now: { clock.now },
            decayDigestEnabled: liveDecay, projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: { [] })
        let settings = ServerSettings(webhookSecret: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil, notificationWriteAPIKey: nil,
            operatorAPIKey: "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42", signIn: .friends,
            bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
            archiveDirectory: folder.appendingPathComponent("archive"), activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: set.stores, settings: settings,
            fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(),
            now: { clock.now }, logger: log.logger)
        let runner = composition.runner
        try await Application(router: composition.router).test(.router) { client in
            try await body(Server(folder: folder, clock: clock, log: log, database: database, keys: keys, client: client))
            await runner.drain()
        }
    }

    /// Keeps every line written, whatever the level.
    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var written: [String] = []
        var lines: [String] { lock.withLock { written } }
        var logger: Logger { Logger(label: "test.friends") { _ in Handler(log: self) } }

        private struct Handler: LogHandler {
            let log: Log
            var metadata: Logger.Metadata = [:]
            var logLevel: Logger.Level = .trace
            subscript(metadataKey key: String) -> Logger.Metadata.Value? {
                get { metadata[key] }
                set { metadata[key] = newValue }
            }
            func log(event: LogEvent) {
                log.lock.withLock { log.written.append("\(event.message) \(metadata) \(event.metadata ?? [:]) \(event.error.map { "\($0)" } ?? "")") }
            }
        }
    }
}
