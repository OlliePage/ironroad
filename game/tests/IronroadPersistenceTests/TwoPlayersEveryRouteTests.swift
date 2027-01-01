import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadServer
import Logging
import Testing

@testable import IronroadCore
@testable import IronroadPersistence

/// Two players on one server, through every route that belongs to a player. The
/// list is the router's own, so a new route fails the first test, by its name,
/// until it has a step here.
///
/// A leak need not name anyone: it can be one too many in a count. So each
/// answer is compared with the same server's had the other never joined. One
/// route has a narrow exception for the public profile: `Leaderboard`.
@Suite("Two players on one server, through every route")
struct TwoPlayersEveryRouteTests {
    /// 08:00 UTC on 15 February 2027, past everything that the fixture played.
    private static let start = AccountDataFixture.day(31)

    @Test("Every player's route is asked here, and each of the two can use them")
    func everyRoute() async throws {
        let lived = try await Self.lived.value
        let asked = Set(Step.asked(on: lived.routes).map(\.route))
        #expect(asked == lived.routes, "\(asked.symmetricDifference(lived.routes).sorted())")
        #expect(lived.surprises.isEmpty, "\(lived.surprises.joined(separator: "\n"))")
    }

    @Test("A player reads the same as if the other had never joined, and changes nothing of theirs", arguments: AccountDataFixture.users)
    func alone(asker: UserID) async throws {
        let other = try #require(AccountDataFixture.users.first(where: { $0 != asker }))
        let lived = try await Self.lived.value.file, found = Notes()
        try await AccountDataFixture.inFolder { folder in
            let (together, alone) = (folder.appendingPathComponent("together.sqlite"), folder.appendingPathComponent("alone.sqlite"))
            for file in [together, alone] { try lived.write(to: file) }
            try Self.fill(other, in: together.path)
            try Self.takeOut(other, of: alone.path, leaving: asker)
            try await Self.withWorld(together.path, startingAt: Self.start.addingTimeInterval(600)) { both in
                try await Self.withWorld(alone.path, startingAt: Self.start.addingTimeInterval(600)) { one in
                    try await Self.read(as: asker, beside: other, in: both, and: one, found)
                    try await Self.write(as: asker, over: other, in: both, and: one, found)
                }
            }
        }
        #expect(found.all.isEmpty, "\(found.all.joined(separator: "\n"))")
    }

    @Test("Somebody let in today finds every part on, and all that they read is as if nobody had ever played")
    func newcomer() async throws {
        let lived = try await Self.lived.value.file, found = Notes()
        try await AccountDataFixture.inFolder { folder in
            let (together, alone) = (folder.appendingPathComponent("together.sqlite"), folder.appendingPathComponent("alone.sqlite"))
            try lived.write(to: together)
            let newcomer = try Self.letIn(to: together.path)
            try FileManager.default.copyItem(at: together, to: alone)
            for user in AccountDataFixture.users {
                try Self.fill(user, in: together.path)
                try Self.takeOut(user, of: alone.path, leaving: newcomer)
            }
            try await Self.withWorld(together.path, startingAt: Self.start.addingTimeInterval(600)) { all in
                try await Self.withWorld(alone.path, startingAt: Self.start.addingTimeInterval(600)) { one in
                    let keys = try await (all.signIn(newcomer), one.signIn(newcomer))
                    for named in AccountDataFixture.users {
                        for step in all.steps where step.isRead && step.route != Leaderboard.route {
                            let uri = try step.uri(for: Belongings(user: named, database: all.database))
                            let answers = try await (all.ask(step, uri, nil, keys.0), one.ask(step, uri, nil, keys.1))
                            if [401, 403].contains(answers.0.status) || answers.0.status >= 500 {
                                found.add("\(step.route) is not open: \(answers.0.status) \(answers.0.text.prefix(200))")
                            }
                            if let difference = answers.0.difference(from: answers.1) {
                                found.add("\(step.route), with \(named)'s ids: \(difference)")
                            }
                            if step.route == "GET /train" {
                                let parts = try APIJSONCoding.decode(TrainHomePayload.self, from: Data(answers.0.text.utf8)).parts
                                for part in TrainPart.allCases where !parts[part] { found.add("Train's \(part) is off") }
                            }
                        }
                    }
                }
            }
        }
        #expect(found.all.isEmpty, "\(found.all.joined(separator: "\n"))")
    }

    @Test("The leaderboard tells only a human name, total, fifteen levels and the gear that player wears")
    func leaderboard() throws {
        func levels(_ level: Int, of skills: [Skill] = Skill.allCases) -> [String: Any] {
            ["totalLevel": level * skills.count, "skills": skills.map { ["skill": $0.rawValue, "level": level] as [String: Any] }]
        }
        func player(_ name: String, _ levels: [String: Any], worn: [String: String] = [:]) -> [String: Any] {
            ["name": name, "levels": levels, "outfit": ["worn": worn]]
        }
        let rowan = player("Rowan", levels(3)), alex = player("Alex", levels(7))
        func faults(_ rows: [[String: Any]], _ more: [String: Any] = [:], worn: [String: String] = [:]) throws -> [String] {
            let alone: [String: Any] = ["you": levels(3), "yourOutfit": ["worn": [String: String]()], "friends": [rowan]]
            let together = alone.merging(["friends": rows]) { $1 }.merging(more) { $1 }
            return Leaderboard.faults(in: String(decoding: try Step.json(together), as: UTF8.self),
                                      alone: String(decoding: try Step.json(alone), as: UTF8.self), hiding: ["subject-of-alex"],
                                      name: "Alex", worn: worn)
        }
        #expect(try faults([alex, rowan]) == [])
        let gear = ["head": "leather_hood", "weapon": "ironbound_barbell"]
        let dressed = player("Alex", levels(7), worn: gear)
        #expect(try faults([rowan, dressed], worn: gear) == [])
        #expect(try !faults([rowan, dressed]).isEmpty, "a valid outfit worn by somebody else")
        #expect(try !faults([rowan, alex], worn: gear).isEmpty, "missing equipped items")
        #expect(try !faults([rowan, alex.filter { $0.key != "outfit" }]).isEmpty)
        #expect(try !faults([rowan, player("Rook", levels(7))]).isEmpty, "a rival replacing the human")
        #expect(try !faults([rowan, alex, player("Rook", levels(7))]).isEmpty, "a rival in the list")
        for invalid in [["head": "ironbound_barbell"], ["body": "leather_hood"], ["head": "coins"],
                        ["head": "subject-of-alex"], ["reserve": "leather_hood"]] {
            #expect(try !faults([rowan, player("Alex", levels(7), worn: invalid)], worn: invalid).isEmpty)
        }
        let malformed: [Any] = [NSNull(), [String: Any](), ["worn": NSNull()], ["worn": ["head": 1]],
                                ["worn": ["head": ["item": "leather_hood", "source": "private"]]],
                                ["worn": gear, "reserve": ["abbey_cowl"]] as [String: Any]]
        for value in malformed {
            #expect(try !faults([rowan, alex.merging(["outfit": value]) { $1 }], worn: gear).isEmpty)
        }

        let tooMuch: [String: Any] = ["linkID": "5e0c1f52", "rank": 1, "email": "alex@example.com", "xp": 9_000, "weight": 80,
                                      "lastWorkoutAt": "2027-02-15T08:00:00Z", "joinedAt": NSNull(), "bag": [Any]()]
        for (field, value) in tooMuch {
            #expect(try !faults([rowan, alex.merging([field: value]) { $1 }]).isEmpty, "\(field) beside the name")
            #expect(try !faults([rowan, player("Alex", levels(7).merging([field: value]) { $1 })]).isEmpty, "\(field) beside the total level")
            let tiles = Skill.allCases.map { ["skill": $0.rawValue, "level": 7, field: value] as [String: Any] }
            #expect(try !faults([rowan, player("Alex", ["totalLevel": 105, "skills": tiles])]).isEmpty, "\(field) beside a level")
            #expect(try !faults([rowan, alex], [field: value]).isEmpty, "\(field) beside the list")
        }
        #expect(try !faults([rowan, player("Alex", levels(7, of: Array(Skill.allCases.dropLast())))]).isEmpty, "one level short")
        #expect(try !faults([rowan, player("Alex", levels(7, of: Skill.allCases + [.chest]))]).isEmpty, "one level twice")
        #expect(try !faults([rowan, player("Alex", levels(7).merging(["totalLevel": 9_000]) { $1 })]).isEmpty, "XP as a level")
        #expect(try !faults([rowan, player("alex@example.com", levels(7))]).isEmpty, "an email as the name")
        #expect(try !faults([rowan, player("subject-of-alex", levels(7))]).isEmpty, "an account's id as the name")
        #expect(try !faults([rowan, alex, alex]).isEmpty, "one player twice")
        #expect(try !faults([rowan]).isEmpty, "a player who does not show")
        #expect(try !faults([player("Rowan", levels(4)), alex]).isEmpty, "the player's own levels changed")
    }

    // MARK: What is compared

    private static func read(as asker: UserID, beside other: UserID, in both: World, and one: World, _ found: Notes) async throws {
        let keys = try await (both.signIn(asker), one.signIn(asker))
        for named in [asker, other] {
            for step in both.steps where step.isRead {
                let uri = try step.uri(for: Belongings(user: named, database: both.database))
                let answers = try await (both.ask(step, uri, nil, keys.0), one.ask(step, uri, nil, keys.1))
                if step.route == Leaderboard.route, (answers.0.status, answers.1.status) == (200, 200) {
                    let ids: [String] = try Belongings(user: other, database: both.database).row("""
                        SELECT user_id, local_tag, apple_subject FROM account WHERE user_id = :user
                        """).databaseValues.compactMap(String.fromDatabaseValue)
                    if !Leaderboard.rows(answers.1.text).isEmpty { found.add("A lone player has company in /friends") }
                    Leaderboard.faults(in: answers.0.text, alone: answers.1.text, hiding: ids, name: "Called \(other)",
                                       worn: ["head": Self.hat(of: other)]).forEach { found.add("\(step.route): \($0)") }
                    continue
                }
                if let difference = answers.0.difference(from: answers.1) {
                    found.add("\(step.route), with \(named)'s ids: \(difference)")
                }
            }
        }
        // An account that is closed is on nobody's leaderboard.
        func setClosed(_ date: Double?) async throws {
            try await both.database.writer.write { db in
                try db.execute(sql: "UPDATE account SET closed_at = ? WHERE user_id = ?", arguments: [date, other.rawValue])
            }
        }
        try await setClosed(1)
        if let answers = try await leaderboards(in: both, and: one, keys), let difference = answers.0.difference(from: answers.1) {
            found.add("\(Leaderboard.route), once \(other)'s account is closed: \(difference)")
        }
        try await setClosed(nil)
    }

    /// As the asker is given it in each, or nil on a server without one.
    private static func leaderboards(in both: World, and one: World, _ keys: (SignInKeys, SignInKeys)) async throws -> (Answer, Answer)? {
        guard let step = both.steps.first(where: { $0.route == Leaderboard.route }) else { return nil }
        return try await (both.ask(step, "/friends", nil, keys.0), one.ask(step, "/friends", nil, keys.1))
    }

    /// The other's own requests, sent again with the asker's keys.
    private static func write(as asker: UserID, over other: UserID, in both: World, and one: World, _ found: Notes) async throws {
        let keys = try await (both.signIn(asker), one.signIn(asker))
        let theirs = Belongings(user: other, database: both.database)
        let marks = ["-\(other)", "of \(other)", "by \(other)"] + (1...40).map { AccountDataFixture.uuid($0, of: other) }
        // Their name is for the leaderboard to tell, and for no answer to a change.
        var names: [String] = []
        if let answers = try await leaderboards(in: both, and: one, keys) {
            names = Leaderboard.others(in: answers.0.text, alone: answers.1.text).compactMap { $0["name"] as? String }.map { "\"\($0)\"" }
        }
        var before = try AccountDataFixture.rows(of: other, in: both.database), saved: [(uri: String, sent: String)] = []
        for step in both.steps where !step.isRead {
            let uri = try step.uri(for: theirs)
            var body = try step.body?(theirs, asker)
            if step.route == Step.savingARoutine {
                // Under their id, and with the asker's title on it, so that a
                // later answer shows whose it is: this one, or the one they have.
                var routine = Step.routine(of: other)
                routine.title = "Routine of \(asker)"
                body = try Step.wire(RoutineSaveRequest(baseRevision: 0, routine: routine))
            }
            let answers = try await (both.ask(step, uri, body, keys.0), one.ask(step, uri, body, keys.1))
            let after = try AccountDataFixture.rows(of: other, in: both.database)
            let changed = Set(AccountDataFixture.differences(before, after)).subtracting(step.takes)
            if !changed.isEmpty { found.add("\(step.route) changed \(other)'s \(changed.sorted())") }
            before = after
            let (status, alone) = (answers.0.status, answers.1.status)
            if status >= 500 || (status != alone && !step.meetsTheOthers) {
                found.add("\(step.route) answered \(status), and \(alone) alone")
            }
            let sent = uri + String(decoding: body ?? Data(), as: UTF8.self)
            // What the asker saved under this very name comes back to them, as
            // long as it does with nobody else there.
            let own = saved.filter { uri.hasPrefix($0.uri) }.map { $0.sent }.joined(separator: "\n")
            saved.append((uri, sent))
            let told: [String] = marks.filter {
                answers.0.text.contains($0) && !sent.contains($0) && !(own.contains($0) && answers.1.text.contains($0))
            } + names.filter { answers.0.text.contains($0) && !answers.1.text.contains($0) }
            if !told.isEmpty { found.add("\(step.route) told of \(told)") }
        }
    }

    // MARK: Two accounts, and one

    /// Both players have used every route of theirs. It takes seconds, so it is
    /// done once and copied.
    private static let lived = Task { () async throws -> (file: Data, routes: Set<String>, surprises: [String]) in
        let (notes, routes) = (Notes(), Notes())
        let file = try await AccountDataFixture.inFolder { folder in
            let path = try await AccountDataFixture.copy(in: folder, filled: false)
            try await openAccounts(in: path)
            try await withWorld(path, startingAt: start) { world in
                world.routes.forEach(routes.add)
                for user in AccountDataFixture.users {
                    let keys = try await world.signIn(user), mine = Belongings(user: user, database: world.database)
                    for step in world.steps {
                        let answer = try await world.ask(step, step.uri(for: mine), step.body?(mine, user), keys)
                        let isRight = step.isRefusedToTheOwner && user == .owner ? answer.status == 403
                            : 200..<300 ~= answer.status || step.or.contains(answer.status)
                        if !isRight { notes.add("\(step.route) answered \(user) with \(answer.status): \(answer.text.prefix(200))") }
                    }
                }
            }
            return try Data(contentsOf: URL(fileURLWithPath: path))
        }
        return (file, Set(routes.all), notes.all)
    }

    private static func openAccounts(in path: String) async throws {
        let database = try IronroadDatabase(path: path)
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "a-read-key", at: AccountDataFixture.day(-90))
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend', ?, 1)",
                           arguments: [String(repeating: "f", count: 64)])
            // Enough for each to mix their own, and what the other asked for.
            for user in AccountDataFixture.users {
                for item in ["creatine_salts", "whey_shake"] {
                    try db.execute(sql: """
                        INSERT INTO bag_item (user_id, item_id, quantity, updated_at) VALUES (?, ?, 4, 0)
                        ON CONFLICT (user_id, item_id) DO UPDATE SET quantity = quantity + 4
                        """, arguments: [user.rawValue, item])
                }
            }
        }
        let grants = SQLiteOperatorItemGrantStore(database: database)
        for user in AccountDataFixture.users {
            _ = try grants.grant(item: Whetstone.itemID, quantity: 2, operationID: "two-players", at: start, for: user)
        }
        // Each is in a fight of their own, which no route may show the other or
        // play on. A server opens only what was met on the road, and nobody here
        // has walked since they lost, so this store is one that does not ask.
        let fights = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        for user in AccountDataFixture.users {
            _ = try #require(try await fights.openFresh(
                speciesID: "moor_bandit", levelsBySkill: SQLiteFightStoreTests.uniform(40), seed: 8, at: start, for: user))
        }
        try database.writer.close()
    }

    /// By the operator's own command, which gives them all that an account begins with.
    private static func letIn(to path: String) throws -> UserID {
        let database = try IronroadDatabase(path: path)
        try database.writer.write { db in
            try db.execute(sql: "INSERT INTO join_request (words, apple_subject, requested_at) VALUES ('amber otter', 'subject-of-newcomer', 1)")
        }
        _ = try SQLiteAccountCommands(database: database).admit(words: "amber otter", label: "Newcomer", at: start)
        let user = try database.writer.read { try String.fetchOne($0, sql: "SELECT user_id FROM account WHERE label = 'Newcomer'") }
        try database.writer.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
        try database.writer.close()
        return try UserID(try #require(user))
    }

    private static func hat(of player: UserID) -> String { player == .owner ? "leather_hood" : "abbey_cowl" }

    /// So that there is something of the other's in every table there is.
    private static func fill(_ user: UserID, in path: String) throws {
        let database = try IronroadDatabase(path: path)
        try AccountDataFixture.fillEmptyTables(database, for: [user])
        // Give the other player a known, distinct outfit independently of the route.
        try database.writer.write { db in
            try db.execute(sql: "UPDATE bag_item SET worn_slot = NULL WHERE user_id = ? AND worn_slot IS NOT NULL",
                           arguments: [user.rawValue])
            try db.execute(sql: "UPDATE equipment_drop SET equipped_at = NULL WHERE user_id = ? AND discarded_at IS NULL",
                           arguments: [user.rawValue])
            let hat = Self.hat(of: user)
            try bagAdjust(db, item: ItemID(rawValue: hat), by: 1, at: Self.start, for: user)
            try db.execute(sql: "UPDATE bag_item SET worn_slot = 'head' WHERE user_id = ? AND item_id = ?",
                           arguments: [user.rawValue, hat])
        }
        let empty = try database.writer.read { db in
            try AccountTableManifest.accountTables.filter { try AccountDataFixture.rowCount($0, for: user, in: db) == 0 }
        }
        #expect(empty.isEmpty, "\(empty)")
        try database.writer.close()
    }

    /// The exercise list is the server's, and the owner sees all of it: an erase
    /// that took names off it would make a difference that is no leak.
    private static func takeOut(_ user: UserID, of path: String, leaving asker: UserID) throws {
        let database = try IronroadDatabase(path: path)
        let list = try database.writer.read { try Row.fetchAll($0, sql: "SELECT * FROM exercise_template") }
        _ = try SQLiteAccountErasure(database: database).erase(user, includingOwner: true)
        if asker == .owner {
            try database.writer.write { db in
                for row in list {
                    try db.execute(sql: """
                        INSERT OR IGNORE INTO exercise_template (\(row.columnNames.joined(separator: ", ")))
                        VALUES (\(row.columnNames.map { _ in "?" }.joined(separator: ", ")))
                        """, arguments: StatementArguments(row.databaseValues))
                }
            }
        }
        try database.writer.close()
    }

    // MARK: A server

    /// Moves only when it is told to.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date: Date
        init(_ date: Date) { self.date = date }
        var now: Date { lock.withLock { date } }
        func advance(by seconds: TimeInterval) { lock.withLock { date += seconds } }
    }

    private final class Notes: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        var all: [String] { lock.withLock { lines } }
        func add(_ line: String) { lock.withLock { lines.append(line) } }
    }

    private struct Answer: Sendable {
        let status: Int
        let text: String

        /// Nil when both say the same. Swift orders a dictionary afresh each
        /// time, so a list is compared by what is in it, and a sum to twelve figures.
        func difference(from other: Answer) -> String? {
            guard status == other.status else { return "\(status), and \(other.status) alone" }
            let (mine, theirs) = (Array(plain), Array(other.plain))
            guard mine != theirs else { return nil }
            let same = zip(mine, theirs).prefix { $0 == $1 }.count, from = max(0, same - 60)
            return "…\(String(mine.dropFirst(from).prefix(160)))… and alone …\(String(theirs.dropFirst(from).prefix(160)))…"
        }

        private var plain: String {
            (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)).map { spell(withoutNewIDs($0)) } ?? text
        }
    }

    private struct World: Sendable {
        let database: IronroadDatabase
        let signIns: SQLiteSignInStore
        let runner: DetachedBackgroundRunner
        let clock: Clock
        let routes: [String]
        let client: any TestClientProtocol

        var steps: [Step] { Step.asked(on: Set(routes)) }

        func signIn(_ user: UserID) async throws -> SignInKeys { try await signIns.begin(for: user, at: clock.now) }

        /// A second passes before each, or a player would run out of requests.
        /// What the server does afterwards is done by the time this returns.
        func ask(_ step: Step, _ uri: String, _ body: Data?, _ keys: SignInKeys) async throws -> Answer {
            clock.advance(by: 1)
            var headers: HTTPFields = [.authorization: step.key(of: keys).text]
            for name in ["Decay-Forecast", "Decay-Ledger", "Decay-Digest", "Kinetics", "Outcome-Extras", "Encounters"] {
                headers[.init("X-Ironroad-\(name)")!] = "1"
            }
            headers[.init(CombatRules.clientVersionHeader)!] = "\(CombatRules.default.schemaVersion)"
            let response = try await client.execute(uri: uri, method: step.method, headers: headers,
                                                    body: body.map { ByteBuffer(bytes: $0) })
            await runner.drain()
            return Answer(status: response.status.code, text: String(buffer: response.body))
        }
    }

    /// With every part switched on, as they are on the real one.
    private static func withWorld(
        _ path: String, startingAt date: Date, _ body: @escaping @Sendable (World) async throws -> Void
    ) async throws {
        let database = try IronroadDatabase(path: path), clock = Clock(date)
        let logger = Logger(label: "two-players") { _ in SwiftLogNoOpLogHandler() }
        var visitorRules = RandomEventRules.default
        visitorRules.rookVisitsEnabled = true
        let set = SQLiteStoreSet(
            database: database, user: .owner, energyXPDeadlinePolicy: .default, now: { clock.now },
            exerciseTemplateTimeToLive: 400 * 86_400, deliveryCreationEnabled: true, decayDigestEnabled: true,
            randomEventsEnabled: true, randomEventRules: visitorRules, liftingVisitorsEnabled: true, projectionBodyMassResolver: { _, _, _ in 80 },
            diariesEnabled: true, diaryPushEnabled: true, mixingEnabled: true, refreshExerciseTemplates: { AccountDataFixture.templates })
        let settings = ServerSettings(
            webhookSecret: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8", webhookPath: "/webhooks/hevy", readAPIKey: nil,
            appWriteAPIKey: nil, signIn: .friends, publicURL: "https://ironroad.example", bodyMassKilograms: 80,
            failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
            archiveDirectory: URL(fileURLWithPath: path + "-archive"), activityScoringEnabled: true)
        try await set.whetstones.configure(enabled: true, at: start)
        let forecast = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }, mixingEnabled: true),
            templates: set.exerciseTemplates,
            fetchLibrary: { HevyRoutineLibrary(routines: [Step.hevyRoutine], folders: [], fetchedAt: $0) },
            connection: "test", configuredBodyMassKilograms: 80, now: { clock.now }, bonusWeekends: set.bonusWeekends,
            playerTemplates: set.stores.playerTemplates, ownRoutines: set.ownRoutines, workouts: set.loggedWorkouts)
        // It takes any key, and there is nothing in it: what a player's own Hevy
        // brings in is `PlayersOwnHevyTests`' to compare.
        let hevy = HevyConnections(
            store: set.hevyConnections, vault: try #require(HevyKeyVault(secret: Data(repeating: 7, count: 32))), ownersKey: nil,
            makeCalls: { _ in
                HevyCalls(newestWorkout: { nil }, workout: { throw HevyError.workoutNotFound(id: $0) },
                          workouts: { page, _ in HevyPage(page: page, pageCount: 0, items: []) },
                          workoutEvents: { _, page, _ in HevyPage(page: page, pageCount: 0, items: []) }, exerciseTemplates: { [] },
                          routineLibrary: { HevyRoutineLibrary(routines: [], folders: [], fetchedAt: $0) })
            },
            makeTemplates: { set.exerciseTemplates(for: $0, refresh: $1) }, now: { clock.now }, logger: logger)
        let composition = try await ServerComposition.build(
            stores: set.stores, settings: settings, fetchWorkout: { _ in throw CancellationError() },
            currentUser: SingleOwnerUserResolver(), hevyConnections: hevy, now: { clock.now }, diariesEnabled: true, diaryPushEnabled: true,
            xpForecast: forecast, xpForecastEnabled: true, trainParts: Set(TrainPart.allCases), mixingEnabled: true,
            fetchAppleKeys: { _ in throw CancellationError() }, logger: logger)
        // Nobody's as a player. `PlayerRouteAccessTests` holds which key opens
        // each, and `SignInServerTests` that a player's own opens no report.
        let notPlayers = [
            "GET /health", // Says that the server is up, and no more.
            "POST /webhooks/hevy", // Takes Hevy's word alone.
            "POST /content", // Takes the publishing key alone.
            "GET /health/report", "GET /reconciliation", "GET /operator/summary", // The operator's.
            "POST /auth/apple/challenge", "POST /auth/apple/sign-in" // How a player gets their keys, so there is none to ask with.
        ]
        let routes = composition.router.routes
            .map { "\($0.method.rawValue) /\($0.path.components.map(\.description).joined(separator: "/"))" }
            .filter { !notPlayers.contains($0) }
        let (signIns, runner) = (set.signIns, composition.runner)
        try await Application(router: composition.router).test(.router) { client in
            try await body(World(database: database, signIns: signIns, runner: runner, clock: clock, routes: routes, client: client))
        }
        try await database.writer.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
        try database.writer.close()
    }
}

/// Only a routine the player saved, of revision 1 or more, keeps the ids of its
/// exercises and sets. What START copies from a past workout, a plan or one of
/// Hevy's is of revision 0 and is given new ones at each reading, so they differ
/// from one reading to the next with nobody else there. All else in it is compared.
private func withoutNewIDs(_ value: Any) -> Any {
    if let list = value as? [Any] { return list.map(withoutNewIDs) }
    guard var object = value as? [String: Any] else { return value }
    object = object.mapValues(withoutNewIDs)
    guard object["revision"] as? Int == 0, let exercises = object["exercises"] as? [[String: Any]] else { return object }
    object["exercises"] = exercises.map { exercise -> [String: Any] in
        var exercise = exercise
        exercise["id"] = nil
        if let sets = exercise["sets"] as? [[String: Any]] { exercise["sets"] = sets.map { $0.filter { $0.key != "id" } } }
        return exercise
    }
    return object
}

private func spell(_ value: Any) -> String {
    switch value {
    case let object as [String: Any]: "{\(object.map { "\($0.key): \(spell($0.value))" }.sorted().joined(separator: ", "))}"
    case let list as [Any]: "[\(list.map(spell).sorted().joined(separator: ", "))]"
    case let number as NSNumber: String(format: "%.12g", number.doubleValue)
    default: "\(value)"
    }
}

/// Only human names, totals, skill levels and currently worn catalogue items
/// cross accounts. Neither a private rival nor an item's history belongs here.
private enum Leaderboard {
    static let route = "GET /friends"
    private static let list = "friends"

    /// Those in the list who are not there alone.
    static func others(in together: String, alone: String) -> [[String: Any]] {
        var before = rows(alone).map(spell)
        return rows(together).filter { row in
            guard let place = before.firstIndex(of: spell(row)) else { return true }
            before.remove(at: place)
            return false
        }
    }

    /// What `together` tells beyond that of the one other player there is.
    /// `ids` are the account's own, which are nobody's name.
    static func faults(in together: String, alone: String, hiding ids: [String], name expectedName: String,
                       worn expectedWorn: [String: String]) -> [String] {
        guard var rest = object(together), var before = object(alone), rest[list] is [[String: Any]], before[list] is [[String: Any]] else {
            return ["it has no list named \(list)"]
        }
        rest.removeValue(forKey: list)
        before.removeValue(forKey: list)
        var faults: [String] = []
        if !Set(rest.keys).isSubset(of: ["you", "name", "suggestedName", "yourOutfit"]) {
            faults.append("unexpected top-level profile field")
        }
        if spell(rest) != spell(before) { faults.append("beside the list, \(spell(rest)), and alone \(spell(before))") }
        let others = Self.others(in: together, alone: alone)
        if others.count != 1 || rows(together).count != rows(alone).count + 1 {
            faults.append("\(rows(together).count) in the list, and \(rows(alone).count) alone, for one more player")
        }
        for row in others {
            guard Set(row.keys) == ["name", "levels", "outfit"],
                  let levels = row["levels"] as? [String: Any], Set(levels.keys) == ["totalLevel", "skills"],
                  let tiles = levels["skills"] as? [[String: Any]], tiles.allSatisfy({ Set($0.keys) == ["skill", "level"] }),
                  let outfit = row["outfit"] as? [String: Any], Set(outfit.keys) == ["worn"],
                  let worn = outfit["worn"] as? [String: String] else {
                faults.append("unexpected or missing public profile fields")
                continue
            }
            let name = row["name"] as? String ?? ""
            if name != expectedName || FriendName.kept(name) != name || ids.contains(name) { faults.append("unexpected player name") }
            if worn != expectedWorn { faults.append("the outfit is not this player's worn gear") }
            for (slot, id) in worn {
                let actual = EquipmentItemID(rawValue: id).map { EquipmentCatalog.item($0).slot.rawValue }
                    ?? ItemCatalog.item(ItemID(rawValue: id))?.slot?.rawValue
                if actual != slot { faults.append("unknown item or incorrect equipment slot") }
            }
            var bySkill: [Skill: Int] = [:]
            for tile in tiles {
                if let skill = (tile["skill"] as? String).flatMap(Skill.init(rawValue:)) { bySkill[skill] = tile["level"] as? Int }
            }
            if tiles.count != Skill.allCases.count || bySkill.count != tiles.count
                || !bySkill.values.allSatisfy({ (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains($0) })
                || levels["totalLevel"] as? Int != HeadlineNumbers.totalLevel(levelsBySkill: bySkill) {
                faults.append("the levels are not the fifteen and their total: \(spell(levels))")
            }
        }
        return faults
    }

    private static func object(_ text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }

    static func rows(_ text: String) -> [[String: Any]] { object(text)?[list] as? [[String: Any]] ?? [] }
}

/// What one player has, by the names a request would use. Each is looked up when
/// it is asked for, because the requests before have changed things.
private struct Belongings: Sendable {
    let user: UserID
    let database: IronroadDatabase

    func uuid(_ n: Int) -> String { AccountDataFixture.uuid(n, of: user) }

    /// `:user` is this player.
    func first(_ sql: String) throws -> String {
        try #require(try database.writer.read { try String.fetchOne($0, sql: sql, arguments: ["user": user.rawValue]) }, "\(user): \(sql)")
    }

    func row(_ sql: String) throws -> Row {
        try #require(try database.writer.read { try Row.fetchOne($0, sql: sql, arguments: ["user": user.rawValue]) }, "\(user): \(sql)")
    }

    var pushRevision: Int? {
        get throws {
            try database.writer.read { db in
                try Int.fetchOne(db, sql: """
                    SELECT revision FROM device_push_registration WHERE user_id = ? AND installation_id = ? AND platform = 'ios'
                    """, arguments: [user.rawValue, uuid(1)])
            }
        }
    }
}

/// One request a player can make. With a player's own things in it, it is theirs;
/// with the other's, it is what a wrong or a curious app would send.
private struct Step: Sendable {
    typealias Body = @Sendable (_ mine: Belongings, _ asker: UserID) throws -> Data

    /// As the router spells it.
    let route: String
    /// What it may tell its own player besides yes.
    let or: Set<Int>
    /// The owner's Hevy key is one of the server's settings, and not theirs to
    /// give or take back in the app.
    let isRefusedToTheOwner: Bool
    /// One run, walk or workout is one account's, whoever sends it next. So its
    /// id may be refused beside the player who has it, and taken without them.
    let meetsTheOthers: Bool
    /// What passes to the asker by design.
    let takes: Set<String>
    let query: String
    let parts: @Sendable (Belongings) throws -> [String]
    let body: Body?

    init(_ route: String, or: Set<Int> = [], refusedToTheOwner: Bool = false, meetsTheOthers: Bool = false,
         takes: Set<String> = [], query: String = "", parts: @escaping @Sendable (Belongings) throws -> [String] = { _ in [] },
         body: Body? = nil) {
        (self.route, self.or, isRefusedToTheOwner) = (route, or, refusedToTheOwner)
        (self.meetsTheOthers, self.takes) = (meetsTheOthers, takes)
        (self.query, self.parts, self.body) = (query, parts, body)
    }

    var method: HTTPRequest.Method { HTTPRequest.Method(rawValue: String(route.prefix { $0 != " " }))! }
    var isRead: Bool { method == .get }

    func uri(for player: Belongings) throws -> String {
        var values = try parts(player)[...]
        let path = route.drop { $0 != "/" }.split(separator: "/").map { $0.hasPrefix("{") ? values.removeFirst() : String($0) }
        return "/" + path.joined(separator: "/") + (query.isEmpty ? "" : "?\(query)")
    }

    func key(of keys: SignInKeys) -> PersonalKey {
        if route.contains(" /devices/") || route == "POST /outcomes/{eventID}/seen" { return keys.notificationWrite }
        return isRead && route != "GET /fights/open" ? keys.read : keys.appWrite
    }

    static let savingARoutine = "PUT /train/routines/{routineID}"
    private static let all = [devices, game, health, forecast, train, reads, readsOfOne, leaving].flatMap { $0 }

    /// The leaderboard comes with `sh-friends`, and is asked from that day on.
    static func asked(on routes: Set<String>) -> [Step] {
        all.filter { $0.route != Leaderboard.route || routes.contains(Leaderboard.route) }
    }

    // MARK: Bodies

    private static let start = AccountDataFixture.day(31)
    static func json(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
    static func wire(_ value: some Encodable) throws -> Data { try APIJSONCoding.encode(value) }

    static let hevyRoutine = HevyRoutine(id: "routine-owner", title: "Plan of owner", exercises: [
        HevyRoutineExercise(index: 0, title: "Bench Press", exerciseTemplateID: "bench", restSeconds: 90)
    ])

    static func exercise(of user: UserID) -> OwnExercise {
        OwnExercise(id: "own-\(AccountDataFixture.uuid(31, of: user))", name: "Made by \(user)", main: .chest, counted: .weightAndRepetitions)
    }

    /// The owner's stands in for one of Hevy's.
    static func routine(of user: UserID) -> RoutineDocument {
        RoutineDocument(id: "ir-\(AccountDataFixture.uuid(32, of: user))", sourceRoutineID: user == .owner ? hevyRoutine.id : nil,
                        title: "Routine of \(user)", createdAt: start, exercises: [
            .init(id: HealthSessionTestSupport.uuid(1), templateID: "bench", title: "Bench Press", restSeconds: 90, sets: [
                .init(id: HealthSessionTestSupport.uuid(2), set: LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8))
            ])
        ])
    }

    private static let copy: @Sendable (Belongings) throws -> [String] = {
        [try $0.first("""
            SELECT item_id || '@' || source_workout_id FROM equipment_drop WHERE user_id = :user AND discarded_at IS NULL
            ORDER BY equipped_at IS NOT NULL, acquired_at DESC LIMIT 1
            """)]
    }
    private static let visit: @Sendable (Belongings) throws -> [String] = {
        [try $0.first("SELECT CAST(id AS TEXT) FROM random_event WHERE user_id = :user AND completed_at IS NOT NULL ORDER BY id LIMIT 1")]
    }
    private static let outcome: @Sendable (Belongings) throws -> [String] = {
        [try $0.first("SELECT event_id FROM game_event WHERE user_id = :user AND workout_id = 'latest-' || :user ORDER BY event_id LIMIT 1")]
    }
    private static let find: @Sendable (Belongings) throws -> [String] = {
        [try $0.first("SELECT id FROM equipment_discovery WHERE user_id = :user ORDER BY acquired_at DESC, id LIMIT 1")]
    }
    private static let latest: @Sendable (Belongings) throws -> [String] = { ["latest-\($0.user)"] }
    private static let pastSession: @Sendable (Belongings) throws -> [String] = { ["workout:latest-\($0.user)"] }
    private static let install: @Sendable (Belongings) throws -> [String] = { [$0.uuid(1)] }
    private static let plan: @Sendable (Belongings) throws -> [String] = { [$0.uuid(12)] }
    private static let weighIn: @Sendable (Belongings) throws -> [String] = { ["weight", "mass-\($0.uuid(26))"] }
    private static let run: @Sendable (Belongings) throws -> [String] = { ["health-\($0.uuid(27))"] }
    private static let ownExercise: @Sendable (Belongings) throws -> [String] = { [exercise(of: $0.user).id] }
    private static let ownRoutine: @Sendable (Belongings) throws -> [String] = { [routine(of: $0.user).id] }

    private static func token(_ user: UserID) -> String { AccountDataFixture.token(user).map { String(format: "%02x", $0) }.joined() }

    // MARK: Writes

    private static let devices: [Step] = [
        Step("PUT /notification-preferences", body: { mine, asker in
            let revision: Int = try Belongings(user: asker, database: mine.database)
                .row("SELECT revision FROM notification_preference WHERE user_id = :user")["revision"]
            return try json(["schemaVersion": 1, "expectedRevision": revision, "preferences": [
                "workoutSummaries": true, "levelUps": true, "lootReady": true, "zeroXPDiagnostics": false, "decayWarnings": true,
                "bonusEvents": true
            ]])
        }),
        Step("DELETE /devices/{installationID}/push", parts: install, body: { mine, _ in
            try json(["schemaVersion": 1, "platform": "ios", "expectedRevision": mine.pushRevision ?? 1, "token": token(mine.user)])
        }),
        // A phone has one registration, and it is whoever's signed in on it.
        Step("PUT /devices/{installationID}/push", takes: ["device_push_registration", "level_up_push_delivery"], parts: install,
             body: { mine, asker in
            let revision: Any? = asker == mine.user ? try mine.pushRevision : nil
            return try json(["schemaVersion": 1, "platform": "ios", "environment": "sandbox", "token": token(mine.user),
                             "expectedRevision": revision ?? NSNull(), "appVersion": "0.1.0"])
        }),
        Step("PUT /devices/{installationID}/timezone", parts: install, body: { _, _ in
            try json(["schemaVersion": 1, "platform": "ios", "timeZone": "Europe/Paris"])
        }),
        // What the others see them as.
        Step("PUT /friends/name", body: { mine, _ in try json(["name": "Called \(mine.user)"]) }),
        Step("DELETE /watch/key"), Step("POST /watch/key")
    ]

    private static let game: [Step] = [
        Step("POST /outcomes/{eventID}/seen", parts: outcome, body: { _, _ in try json(["schemaVersion": 1]) }),
        Step("POST /events/rook/reply", or: [404], body: { _, _ in try wire(RookVisitReply(id: 1, stretch: true)) }),
        Step("POST /events/wager", or: [404], body: { _, _ in try wire(SmithWagerDecision(id: "absent", accept: true)) }),
        Step("POST /events/wager/seen", or: [404], body: { _, _ in try wire(SmithFarewellRequest(id: "absent")) }),
        Step("POST /events/capability", body: { _, _ in try json(["roadwardenHealth": true]) }),
        Step("POST /events/{eventID}/complete", parts: visit, body: { mine, _ in
            try wire(RandomEventCompletionRequest(
                awardID: "derived-\(mine.uuid(6))", startedAt: AccountDataFixture.day(-79).addingTimeInterval(3 * 3_600),
                endedAt: AccountDataFixture.day(-79).addingTimeInterval(4 * 3_600)))
        }),
        Step("POST /events/{eventID}/seen", parts: visit, body: { _, _ in try json(["rewarded": true]) }),
        Step("POST /diaries/seen", body: { _, _ in try json(["taskIDs": ["barbell.easy.bench-press"]]) }),
        Step("POST /diaries/{diary}/{tier}/claim", or: [409], parts: { _ in ["barbell", "easy"] }),
        Step("POST /diaries/tasks/{taskID}/strike", or: [409], parts: { _ in ["barbell.easy.bench-press"] }),
        Step("POST /diaries/tasks/{taskID}/restore", or: [409], parts: { _ in ["barbell.easy.bench-press"] }),
        Step("PUT /equipment/slots/{slot}", parts: { _ in ["weapon"] }, body: { mine, _ in
            let piece = try copy(mine)[0]
            return try json(["itemID": String(piece.prefix { $0 != "@" }), "copyID": piece])
        }),
        Step("POST /equipment/copies/{copyID}/discard", parts: copy),
        Step("POST /equipment-discoveries/{id}/action", or: [409], parts: find, body: { mine, _ in
            try wire(EquipmentDiscoveryActionRequest(operationID: mine.uuid(24), choice: .keep, expectedSlotItemID: nil,
                                                     expectedEquipmentStateToken: "as it was"))
        }),
        Step("PUT /energy/snapshots/{snapshotID}", parts: { [$0.uuid(21)] }, body: { mine, _ in
            try wire(RecoveryEnergySnapshotUploadPayload(
                snapshotID: mine.uuid(21), storeInstanceID: "phone-of-\(mine.user)", ledgerRevision: 3, balance: 40, asOf: start,
                workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-3_600)))
        }),
        // It was answered for in the fixture, so the same answer comes back.
        Step("PUT /energy/workouts/{workoutID}/xp-finalisation", or: [409, 412], parts: latest, body: { mine, _ in
            let asked = try mine.row("SELECT * FROM recovery_energy_xp_outcome WHERE user_id = :user AND workout_id = 'latest-' || :user")
            let cursor = try mine.row("SELECT MAX(sequence) AS last FROM recovery_energy_workout_debit WHERE user_id = :user")
            return try JSONEncoder().encode(RecoveryEnergyXPAttestationPayload(
                formulaVersion: asked["formula_version"], evidenceVersion: asked["evidence_version"], workoutID: "latest-\(mine.user)",
                challenge: asked["challenge"], preWorkoutBalance: 7, energyRulesVersion: asked["issued_energy_rules_version"],
                storeInstanceID: "phone-of-\(mine.user)", ledgerRevision: 2, workoutCursor: cursor["last"],
                computedAt: AccountDataFixture.day(0), evidenceStatus: .complete))
        }),
        // Each is in a fight already (`openAccounts`), so neither may begin another.
        Step("POST /fights", or: [404, 409, 410], body: { _, _ in try wire(FightOpenRequest(speciesID: "reeve")) }),
        Step("PUT /fights/{fightID}/turns", or: [400, 409, 410], parts: {
            [try $0.first("SELECT CAST(MAX(id) AS TEXT) FROM fight WHERE user_id = :user")]
        }, body: { _, _ in try wire(FightTurnsPayload(plays: [.endTurn])) }),
        // No fight is won by saying so. What matters is whose it looks for. This
        // end leaves out the play that was kept just above, which is the 412.
        Step("POST /fights/{fightID}/plays", or: [400, 409, 410, 412, 422], parts: {
            [try $0.first("SELECT CAST(MAX(id) AS TEXT) FROM fight WHERE user_id = :user")]
        }, body: { _, _ in try json(["plays": [Any](), "fingerprint": String(repeating: "0", count: 16)]) }),
        Step("POST /bag/mix", body: { mine, _ in
            try wire(ItemMixRequest(requestID: mine.uuid(22), firstItemID: "creatine_salts", secondItemID: "whey_shake"))
        }),
        Step("POST /bag/drink", or: [409], body: { mine, _ in
            try wire(ItemDrinkRequest(requestID: mine.uuid(23), itemID: "creatine_shake"))
        }),
        Step("PUT /bag/worn/{slot}", parts: { _ in ["ammunition"] }, body: { _, _ in try wire(WornSlotUpdateRequest(itemID: nil)) }),
        Step("POST /bag/repairs", or: [409], body: { mine, _ in
            try wire(GearRepairRequest(transactionID: GearRepairRequest.transactionIDPrefix + mine.uuid(35), itemID: "strongmans_harness", thousandths: 1_000))
        }),
        Step("POST /bag/lamps/spend", or: [409], body: { mine, _ in
            try wire(LampSpendRequest(requestID: "lamp-\(mine.uuid(25))", itemID: "lamp_lesser", skill: .chest, quantity: 1))
        }),
        Step("POST /bag/whetstones/use", or: [409], body: { mine, _ in
            try wire(WhetstoneUseRequest(requestID: "whetstone-\(mine.uuid(34))", skill: .chest))
        }),
        Step("POST /pile/recover"),
        Step("POST /drops/{workoutID}/open", or: [409], parts: latest),
        // Coins are retired, so the merchant refuses everybody.
        Step("POST /shop/sell", or: [409], body: { mine, _ in
            try wire(ShopTransactionRequest(transactionID: "shop-\(mine.uuid(28))", itemID: "lamp_lesser", quantity: 1, thousandths: 1))
        }),
        Step("POST /shop/buy", or: [409], body: { mine, _ in
            try wire(ShopTransactionRequest(transactionID: "shop-\(mine.uuid(29))", itemID: "lamp_lesser", quantity: 1, thousandths: 1))
        }),
        Step("POST /journey/spend", or: [400, 409], body: { _, _ in try wire(JourneySpendRequest(regionID: "lowlands", toLeg: 5, ordinal: 3)) })
    ]

    private static let health: [Step] = [
        Step("POST /body-mass", body: { mine, _ in
            try wire(BodyMassReadingRequest(readingID: "mass-\(mine.uuid(26))", kilograms: 82, measuredAt: start.addingTimeInterval(-60),
                                            source: .manual))
        }),
        // What is deleted has to be what the player was shown, and nobody was
        // shown anything here. `PlayerDataDeletionTests` and `WorkoutDeletionTests`
        // delete, beside another player.
        Step("DELETE /my-data/{kind}", or: [409], query: "stamp=none", parts: { _ in ["weight"] }),
        Step("DELETE /my-data/{kind}", or: [404, 409], query: "stamp=none", parts: { _ in ["hidden-workouts"] }),
        Step("DELETE /my-data/{kind}/{item}", or: [409], query: "stamp=none", parts: weighIn),
        Step("DELETE /my-data/{kind}/{item}", or: [409], query: "stamp=none", parts: { ["workouts", "latest-\($0.user)"] }),
        Step("POST /decay/pause", or: [409]), Step("POST /decay/pause/end"),
        Step("PUT /decay/speed", body: { _, _ in try json(["speed": "easy"]) }),
        Step("PUT /rival", or: [409], body: { _, _ in try wire(RivalSettings(state: .active)) }),
        Step("POST /rival/meet", body: { mine, _ in
            try wire(RivalMeetingRequest(workoutID: UUID(uuidString: mine.uuid(35))!, revision: 1,
                                         weekStart: SkillWeeklyXP.weekStarts(containing: start).last!))
        }),
        Step("POST /rival/wager", or: [409], body: { _, _ in
            try json(["revision": 1, "season": 1, "yourItem": "leather_jerkin", "rivalItem": "blackiron_cuirass"])
        }),
        Step("POST /awards/derived", meetsTheOthers: true, body: { mine, _ in
            try wire(DerivedAwardRequest(
                awardID: "derived-\(mine.uuid(26))", source: "healthkit.mindful-minutes", skill: .prayer, xp: 10,
                occurredAt: start.addingTimeInterval(-3_600), formulaVersion: 6, startedAt: start.addingTimeInterval(-4_200),
                creditedMinutes: 10, localDay: "2027-02-15"))
        }),
        Step("POST /activities/health", meetsTheOthers: true, body: { mine, _ in
            try wire(HealthActivitySubmission(
                submissionID: "health-\(mine.uuid(27))", workoutUUID: mine.uuid(27), sourceRevision: 1, activity: .running,
                startedAt: start.addingTimeInterval(-10_800), endedAt: start.addingTimeInterval(-9_000), activeSeconds: 1_800,
                distanceMetres: 5_000, averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6))
        }),
        Step("POST /activities/track", meetsTheOthers: true, body: { mine, _ in
            try wire(ActivityTrackSubmission(
                recordID: "health-\(mine.uuid(27))", runID: mine.uuid(27), activity: .running, startedAt: start.addingTimeInterval(-10_800),
                endedAt: start.addingTimeInterval(-9_000), activeSeconds: 1_800, distanceMetres: 5_000, isIndoor: false,
                distanceSource: .gps, metres: (1...180).map { Double($0) * 5_000 / 180 }))
        }),
        Step("POST /activities/races", body: { mine, _ in
            try wire(RaceWinnersSubmission(races: [.init(recordID: "health-\(mine.uuid(27))", wonBy: .ghost)]))
        }),
        // Nothing is asked about one run by itself.
        Step("POST /activities/questions/{recordID}/answer", or: [404, 409], meetsTheOthers: true, parts: run, body: { _, _ in
            try wire(ActivityAnswerRequest(answer: .separate))
        }),
        Step("POST /diaries/outings", meetsTheOthers: true, body: { mine, _ in
            try wire(DiaryOutingSubmission(outings: [
                DiaryOutingPayload(id: mine.uuid(30), kind: .walking, startedAt: start.addingTimeInterval(-7_200),
                                   endedAt: start.addingTimeInterval(-6_000), durationSeconds: 1_200, distanceMetres: 1_500, ascentMetres: nil)
            ]))
        })
    ]

    private static let forecast: [Step] = [
        Step("POST /forecast/routines/refresh"),
        Step("POST /forecast/plans", body: { mine, _ in
            try wire(XPForecastPlanCreateRequest(pastSessionID: "workout:latest-\(mine.user)", plannedAt: start.addingTimeInterval(2 * 86_400),
                                                 timeZone: "Europe/London"))
        }),
        Step("PUT /forecast/plans/{planID}", parts: plan, body: { _, _ in
            try wire(XPForecastPlanUpdateRequest(plannedAt: start.addingTimeInterval(3 * 86_400), timeZone: "Europe/London", overrides: [],
                                                 refreshSource: false))
        }),
        // The one just made, or the fixture's when that is all there is.
        Step("DELETE /forecast/plans/{planID}", parts: { mine in
            [try mine.first("SELECT plan_id FROM xp_forecast_plan WHERE user_id = :user ORDER BY plan_id = '\(mine.uuid(12))' LIMIT 1")]
        })
    ]

    private static let train: [Step] = [
        Step("PUT /train/exercises/{exerciseID}", parts: ownExercise, body: { mine, _ in
            try wire(OwnExercisePayload(exercise: exercise(of: mine.user)))
        }),
        Step("DELETE /train/exercises/{exerciseID}", parts: ownExercise),
        Step("PUT /train/routines/{routineID}", parts: ownRoutine, body: { mine, _ in
            try wire(RoutineSaveRequest(baseRevision: 0, routine: routine(of: mine.user)))
        }),
        Step("DELETE /train/routines/{routineID}", parts: ownRoutine),
        Step("POST /train/routines/{routineID}/restore", parts: ownRoutine),
        Step("PUT /train/routines/{routineID}/folder", parts: ownRoutine, body: { mine, _ in
            try wire(RoutineMoveRequest(place: .new("Folder of \(mine.user)")))
        }),
        Step("PUT /train/routines/{routineID}/hevy", or: [409], parts: ownRoutine, body: { _, _ in
            try wire(HevyVersionAnswer(takes: false, revision: "an older one"))
        }),
        Step("POST /train/workouts", meetsTheOthers: true, body: { mine, _ in
            try wire(LoggedWorkoutSubmission(
                schemaVersion: 1, id: mine.uuid(33), routineID: nil, title: "Logged by \(mine.user)", startedAt: start.addingTimeInterval(-3_600),
                endedAt: start.addingTimeInterval(-1_800), keepBoth: false, exercises: [
                    .init(templateID: "bench", title: "Bench Press", supersetID: nil,
                          sets: [LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8)])
                ]))
        }),
        // Taken back first, so that there is one from here on.
        Step("DELETE /hevy/connection", refusedToTheOwner: true),
        Step("PUT /hevy/connection", refusedToTheOwner: true, body: { mine, _ in
            try json(["schemaVersion": 1, "key": "made-up-hevy-key-by-\(mine.user)"])
        }),
        Step("PUT /workout-sources", body: { _, _ in try wire(WorkoutSourcesRequest(hevyIsOn: true)) }),
        Step("DELETE /workouts/{workoutID}", parts: {
            [try $0.first("""
                SELECT workout_id FROM workout_log WHERE user_id = :user AND deleted_at IS NULL
                ORDER BY workout_id <> 'quiet-' || :user, ended_at DESC LIMIT 1
                """)]
        })
    ]

    // MARK: Reads

    private static let reads: [Step] = [
        "/account", "/activities/history?kind=running", "/bag", "/bag/whetstones", "/body-mass", "/collection-log", "/decay/pause",
        "/decay/speed", "/rival", "/rival/forecast", "/diaries", "/drops", "/energy/reading", "/energy/workout-cost-revisions", "/energy/workout-debits", "/energy/xp-challenges", "/equipment",
        "/equipment-discoveries", "/events", "/fights/open", "/fights/records", "/forecast/holding?timeZone=Europe/London", "/forecast/plans",
        "/hevy/connection",
        "/forecast/exercise?activity=running&indoor=false&metres=5000", "/forecast/past-sessions?timeZone=Europe/London",
        "/forecast/routines?timeZone=Europe/London", "/forecast?from=2027-02-01T00:00:00Z&to=2027-02-28T00:00:00Z&timeZone=Europe/London",
        "/journey/region",
        "/friends", "/item-log", "/journey", "/notification-preferences", "/outcomes?state=unseen&limit=50", "/pets", "/pile", "/quests",
        "/shop", "/skills", "/strength-standards", "/sync", "/train?timeZone=Europe/London", "/watch/character", "/weigh-ins", "/workout-sources", "/workouts"
    ].map { uri in
        let halves = uri.split(separator: "?", maxSplits: 1).map(String.init)
        return Step("GET \(halves[0])", query: halves.count > 1 ? halves[1] : "")
    }

    private static let readsOfOne: [Step] = [
        Step("GET /rival/rowing/{runID}/receipt", parts: { [$0.uuid(35)] }),
        Step("GET /activities/track/{recordID}", parts: run),
        Step("GET /devices/{installationID}/push", query: "platform=ios", parts: install),
        Step("GET /equipment-discoveries/{id}", parts: find),
        Step("GET /fights/preview/{speciesID}", parts: { _ in ["reeve"] }),
        Step("GET /forecast/past-sessions/{pastSessionID}", parts: pastSession),
        Step("GET /forecast/plans/{planID}/routine", parts: plan),
        // The friend's was kept from another Hevy account, which is not read.
        Step("GET /forecast/routines/{routineID}", or: [404, 409], parts: { ["routine-\($0.user)"] }),
        Step("GET /my-data/{kind}", parts: { _ in ["weight"] }),
        Step("GET /my-data/{kind}", or: [404], parts: { _ in ["hidden-workouts"] }),
        Step("GET /my-data/{kind}/{item}", parts: weighIn),
        // No deletion takes from a bag that a fight counts on.
        Step("GET /my-data/{kind}/{item}", or: [409], parts: { ["workouts", "latest-\($0.user)"] }),
        Step("GET /outcomes/{eventID}", parts: outcome),
        Step("GET /outcomes/{eventID}/saved", or: [404], parts: outcome),
        Step("GET /skills/{skill}/ledger", parts: { _ in ["chest"] }),
        Step("GET /skills/{skill}/lifts", parts: { _ in ["chest"] }),
        Step("GET /skills/{skill}/lifts/sessions", query: "lift=bench%20press", parts: { _ in ["chest"] }),
        Step("GET /workouts/{workoutID}", parts: latest),
        Step("GET /workouts/{workoutID}/counts", parts: latest),
        Step("GET /train/exercises"),
        Step("GET /train/figures", query: "ids=bench"),
        Step("GET /train/past/{pastSessionID}", parts: pastSession),
        Step("GET /train/plans/{planID}", parts: plan),
        Step("GET /train/routines/{routineID}", parts: ownRoutine),
        Step("GET /train/routines/{routineID}/hevy", or: [404], parts: ownRoutine)
    ]

    /// Last, because signing out ends the keys. Deleting needs Apple's word, which
    /// nobody has here: `AccountDeletionRouteTests` has the rest.
    private static let leaving = [
        Step("POST /account/delete", or: [403], body: { _, _ in try json(["schemaVersion": 1, "ticket": "none", "identityToken": "none"]) }),
        Step("POST /auth/sign-out", body: { _, _ in try json(["schemaVersion": 1, "reason": "player"]) })
    ]
}
