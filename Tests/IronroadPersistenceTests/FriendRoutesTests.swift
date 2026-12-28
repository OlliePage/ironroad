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

    // MARK: What a friend sees

    /// Decision 26. A new key here needs Ollie's word and a new privacy policy.
    @Test("A friend is a total level and a grid, by the reader's own name for them, and the answer has no other key in it")
    func nothingElse() async throws {
        try await withServer { server in
            try await server.befriend()
            _ = try await server.code(from: Self.alex, for: "Kit")
            let answer = try #require(try JSONSerialization.jsonObject(with: await server.friends(of: Self.alex)) as? [String: Any])
            #expect(Set(answer.keys) == ["you", "friends", "invitations"])
            let friend = try #require((answer["friends"] as? [[String: Any]])?.first)
            #expect(Set(friend.keys) == ["linkID", "name", "levels"])
            let invitation = try #require((answer["invitations"] as? [[String: Any]])?.first)
            #expect(Set(invitation.keys) == ["requestID", "name", "code", "expiresAt"])
            for levels in [answer["you"], friend["levels"]] {
                let levels = try #require(levels as? [String: Any])
                #expect(Set(levels.keys) == ["totalLevel", "skills"])
                let skills = try #require(levels["skills"] as? [[String: Any]])
                #expect(skills.compactMap { $0["skill"] as? String } == Skill.allCases.map(\.rawValue))
                #expect(skills.allSatisfy { Set($0.keys) == ["skill", "level"] })
            }
        }
    }

    /// The other player here has trained, fought, run, planned, weighed
    /// themselves and named exercises: a row in every account table.
    @Test("Of all that a player keeps, a friend is sent levels: no workout, weight, place, email, date or account",
          arguments: AccountDataFixture.users)
    func privateRecord(friend: UserID) async throws {
        try await AccountDataFixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await AccountDataFixture.copy(in: folder))
            let reader: UserID = friend == .owner ? AccountDataFixture.friend : .owner
            // The fixture's accounts are made-up rows, and those are closed.
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE account SET erase_requested_at = NULL")
                try db.execute(sql: "UPDATE account SET closed_at = NULL")
            }
            let payload = try await SQLiteFriendStore(database: database).friends(at: AccountDataFixture.day(0), for: reader)
            let seen = try #require(payload.friends.first)
            #expect(payload.friends.count == 1 && seen.levels.totalLevel > Skill.allCases.count, "They have trained")

            // Every text in it is a skill, the friendship's id or the reader's
            // own name for them, and every number is a level.
            let own = try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT link_id, name FROM friendship WHERE user_id = ?", arguments: [reader.rawValue])
                    .flatMap { [$0["link_id"], $0["name"]] as [String] }
            }
            let sent = Self.values(in: try JSONSerialization.jsonObject(with: APIJSONCoding.encode(seen)))
            #expect(Set(sent.texts).subtracting(Skill.allCases.map(\.rawValue)) == Set(own))
            #expect(sent.numbers.sorted() == (seen.levels.skills.map(\.level) + [seen.levels.totalLevel]).sorted())
            #expect(seen.levels.skills.allSatisfy { (1...99).contains($0.level) })
        }
    }

    @Test("A third player is in nobody's answer, and sees nobody's levels")
    func thirdPlayer() async throws {
        try await withServer { server in
            try await server.train(Self.sandy, xp: 5_000_000)
            try await server.befriend()
            for user in [Self.alex, Self.rowan] {
                let answer = try await server.payload(of: user)
                #expect(answer.friends.count == 1)
                #expect((answer.friends.map(\.levels) + [answer.you]).allSatisfy { $0.totalLevel == Skill.allCases.count })
            }
            #expect(try await server.payload(of: Self.sandy).friends.isEmpty)
        }
    }

    @Test("Nobody is sent an account's id, their own included, or what a friend calls them")
    func noAccounts() async throws {
        try await withServer { server in
            try await server.befriend()
            let (toAlex, toRowan) = (try await server.friends(of: Self.alex), try await server.friends(of: Self.rowan))
            for answer in [toAlex, toRowan] {
                let texts = Self.values(in: try JSONSerialization.jsonObject(with: answer)).texts
                for user in [Self.alex, Self.rowan, Self.sandy] { #expect(!texts.contains(user.rawValue)) }
            }
            #expect(!String(decoding: toAlex, as: UTF8.self).contains("Alex Marchbanks"))
            #expect(!String(decoding: toRowan, as: UTF8.self).contains("Ro Quillfeather"))
        }
    }

    // MARK: The same levels as the player's own

    @Test("A friend sees the levels the player's own Skills screen shows, before a drop, on the day and after it", arguments: [true, false])
    func sameLevels(liveDecay: Bool) async throws {
        try await withServer(liveDecay: liveDecay) { server in
            try await server.train(Self.rowan, xp: 200_000)
            try await server.befriend()
            var totals: Set<Int> = []
            for _ in 0..<12 {
                let seen = try #require(try await server.payload(of: Self.alex).friends.first).levels
                let own = try await server.ownSkills(of: Self.rowan)
                #expect(seen.totalLevel == own.totalLevel)
                let levels = Dictionary(uniqueKeysWithValues: seen.skills.map { ($0.skill, $0.level) })
                for skill in own.skills { #expect(levels[skill.skill] == skill.level, "\(skill.skill)") }
                #expect(try await server.payload(of: Self.rowan).you == seen, "They see of themselves what their friends do")
                totals.insert(seen.totalLevel)
                server.clock.advance(by: 5 * Self.day)
            }
            #expect(liveDecay == (totals.count > 1), "The test should cross a drop when levels fade: \(totals)")
        }
    }

    // MARK: Changing them

    @Test("Every change answers with the list as it then is")
    func wholeList() async throws {
        try await withServer { server in
            let request = #"{"requestID":"3f2504e0-4f89-41d3-9a0c-0305e82c33aa","name":" Rowan "}"#
            for _ in 1...2 {
                let made = try await server.list(.post, "/friends/invitations", request, as: Self.alex)
                #expect(made.invitations.map(\.name) == ["Rowan"])
                #expect(made.invitations.map(\.expiresAt) == [Self.start.addingTimeInterval(14 * Self.day)])
            }
            #expect(try await server.list(.delete, "/friends/invitations/3f2504e0-4f89-41d3-9a0c-0305e82c33aa", as: Self.alex).invitations.isEmpty)

            let code = try await server.code(from: Self.alex, for: "Ro")
            let typed = "\(code.prefix(4))-\(code.suffix(4))".lowercased()
            let accepted = try await server.list(.post, "/friends/accept", #"{"code":"\#(typed)","name":"Alex"}"#, as: Self.rowan)
            #expect(accepted.friends.map(\.name) == ["Alex"])
            let link = try #require(accepted.friends.first).linkID
            #expect(try await server.list(.put, "/friends/\(link)", #"{"name":"Rowan"}"#, as: Self.alex).friends.map(\.name) == ["Rowan"])
            for _ in 1...2 { #expect(try await server.list(.delete, "/friends/\(link)", as: Self.rowan).friends.isEmpty) }
            #expect(try await server.payload(of: Self.alex).friends.isEmpty)
        }
    }

    @Test("What cannot be done says why, in a code the app can read")
    func refusals() async throws {
        try await withServer { server in
            let id = "3f2504e0-4f89-41d3-9a0c-0305e82c33aa", own = try await server.code(from: Self.alex, for: "Ro")
            _ = try await server.list(.post, "/friends/invitations", #"{"requestID":"\#(id)","name":"Sam"}"#, as: Self.alex)
            let long = String(repeating: "x", count: 41)
            let refusals: [(HTTPRequest.Method, String, String?, Int, String)] = [
                (.post, "/friends/invitations", #"{"requestID":"\#(id)","name":"Kit"}"#, 409, "invitation_changed"),
                (.post, "/friends/invitations", #"{"requestID":"\#(id.uppercased())","name":"Kit"}"#, 400, "invalid_request"),
                (.post, "/friends/invitations", #"{"requestID":"one","name":"Kit"}"#, 400, "invalid_request"),
                (.post, "/friends/invitations", #"{"requestID":"\#(id)","name":" "}"#, 400, "name_invalid"),
                (.post, "/friends/invitations", #"{"requestID":"\#(id)","name":"\#(long)"}"#, 400, "name_invalid"),
                (.post, "/friends/invitations", #"{"requestID":"\#(id)","name":"Sam","email":"sam@example.com"}"#, 400, "invalid_request"),
                (.post, "/friends/invitations", #"{"requestID":"\#(id)"}"#, 400, "invalid_request"),
                (.post, "/friends/invitations", String(repeating: " ", count: 1_025), 413, "payload_too_large"),
                (.delete, "/friends/invitations/one", nil, 400, "invalid_request"),
                (.post, "/friends/accept", #"{"code":"\#(own)","name":"Me"}"#, 409, "own_code"),
                (.post, "/friends/accept", #"{"code":"\#(own)","name":""}"#, 400, "name_invalid"),
                (.put, "/friends/\(id)", #"{"name":"Kit"}"#, 404, "friend_not_found"),
                (.put, "/friends/one", #"{"name":"Kit"}"#, 400, "invalid_request"),
                (.delete, "/friends/one", nil, 400, "invalid_request")
            ]
            for (method, path, body, status, code) in refusals {
                let answer = try await server.call(method, path, body, as: Self.alex)
                #expect(answer.status.code == status && Self.errorCode(answer.body) == code, "\(method) \(path) \(body?.prefix(80) ?? "")")
            }
            for _ in 3...20 { _ = try await server.code(from: Self.alex, for: "Kit") }
            let more = try await server.call(.post, "/friends/invitations", #"{"requestID":"\#(UUID().uuidString.lowercased())","name":"Kit"}"#, as: Self.alex)
            #expect(more.status == .conflict && Self.errorCode(more.body) == "too_many_invitations")
        }
    }

    /// Or somebody trying codes would learn which had been one.
    @Test("A code that was never one gets the same answer, to the byte, as one that is used, cancelled, old or a closed player's")
    func oneAnswerForEveryBadCode() async throws {
        try await withServer { server in
            let old = try await server.code(from: Self.alex, for: "Kit")
            server.clock.advance(by: 14 * Self.day)
            let used = try await server.code(from: Self.alex, for: "Ro"), closed = try await server.code(from: Self.rowan, for: "Sam")
            _ = try await server.list(.post, "/friends/accept", #"{"code":"\#(used)","name":"Alex"}"#, as: Self.rowan)
            let cancelled = try await server.code(from: Self.alex, for: "Kit")
            let request = try #require(try await server.payload(of: Self.alex).invitations.first).requestID
            _ = try await server.list(.delete, "/friends/invitations/\(request)", as: Self.alex)
            try await server.database.writer.write { try $0.execute(sql: "UPDATE account SET closed_at = 2 WHERE user_id = 'rowan'") }
            var answers: Set<Data> = []
            for code in [old, used, cancelled, closed, "BBBBBBBB", "K7QF", "", "' OR 1=1 --"] {
                let answer = try await server.call(.post, "/friends/accept", #"{"code":"\#(code)","name":"Someone"}"#, as: Self.sandy)
                #expect(answer.status == .notFound)
                answers.insert(answer.body)
            }
            #expect(answers.count == 1)
            #expect(Self.errorCode(try #require(answers.first)) == "code_not_found")
        }
    }

    // MARK: Off, and out of order

    @Test("Switched off, every route says so, nothing is read or changed, and nothing is deleted")
    func switchedOff() async throws {
        try await withServer { server in
            try await server.befriend()
            let link = try #require(try await server.payload(of: Self.alex).friends.first).linkID
            try await server.restarted(friends: false) { off in
                for (method, path, body) in [
                    (.get, "/friends", nil), (.post, "/friends/invitations", #"{"requestID":"\#(link)","name":"Kit"}"#),
                    (.delete, "/friends/invitations/\(link)", nil), (.post, "/friends/accept", #"{"code":"BBBBBBBB","name":"Kit"}"#),
                    (.put, "/friends/\(link)", #"{"name":"Kit"}"#), (.delete, "/friends/\(link)", nil)
                ] as [(HTTPRequest.Method, String, String?)] {
                    let answer = try await off.call(method, path, body, as: Self.alex)
                    #expect(answer.status == .serviceUnavailable && Self.errorCode(answer.body) == "friends_unavailable", "\(method) \(path)")
                }
            }
            #expect(try await server.payload(of: Self.alex).friends.map(\.name) == ["Ro Quillfeather"])
        }
    }

    @Test("The log never has a name, a code, or two players in it, whatever is done and whatever goes wrong")
    func quietLog() async throws {
        try await withServer { server in
            let code = try await server.code(from: Self.alex, for: "Ro Quillfeather")
            let accept = #"{"code":"\#(code)","name":"Alex Marchbanks"}"#
            _ = try await server.call(.post, "/friends/accept", accept, as: Self.sandy, key: \.read)
            _ = try await server.list(.post, "/friends/accept", accept, as: Self.rowan)
            let link = try #require(try await server.payload(of: Self.alex).friends.first).linkID
            _ = try await server.list(.put, "/friends/\(link)", #"{"name":"Ro Quillfeather"}"#, as: Self.alex)
            let unused = try await server.code(from: Self.alex, for: "Ro Quillfeather")
            // The tables go, so each of these fails in the database.
            try await server.database.writer.write { try $0.execute(sql: "DROP TABLE friend_invitation; DROP TABLE friendship") }
            let before = server.log.lines.count
            for (method, path, body) in [
                (.get, "/friends", nil), (.post, "/friends/invitations", #"{"requestID":"\#(link)","name":"Ro Quillfeather"}"#),
                (.post, "/friends/accept", #"{"code":"\#(unused)","name":"Alex Marchbanks"}"#),
                (.put, "/friends/\(link)", #"{"name":"Ro Quillfeather"}"#), (.delete, "/friends/\(link)", nil)
            ] as [(HTTPRequest.Method, String, String?)] {
                let answer = try await server.call(method, path, body, as: Self.alex)
                #expect(answer.status == .serviceUnavailable && Self.errorCode(answer.body) == "service_unavailable", "\(method) \(path)")
            }
            #expect(server.log.lines.count >= before + 5, "Each fault should be in the log")
            for text in ["Quillfeather", "Marchbanks", code, unused] {
                #expect(!server.log.lines.contains { $0.localizedCaseInsensitiveContains(text) }, "\(text)")
            }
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

        func list(_ method: HTTPRequest.Method, _ path: String, _ body: String? = nil, as user: UserID) async throws -> FriendsPayload {
            let answer = try await call(method, path, body, as: user)
            try #require(answer.status == .ok, "\(method) \(path)")
            return try APIJSONCoding.decode(FriendsPayload.self, from: answer.body)
        }

        func friends(of user: UserID) async throws -> Data { try await call(.get, "/friends", as: user).body }
        func payload(of user: UserID) async throws -> FriendsPayload { try await list(.get, "/friends", as: user) }

        /// What the player's own phone asks for.
        func ownSkills(of user: UserID) async throws -> SkillsPayload {
            let key = try #require(keys[user]).read.text
            let response = try await client.execute(uri: "/skills", method: .get,
                headers: [.authorization: key, .init("X-Ironroad-Decay-Forecast")!: "1"], body: nil)
            return try APIJSONCoding.decode(SkillsPayload.self, from: Data(buffer: response.body))
        }

        func code(from user: UserID, for name: String) async throws -> String {
            let id = UUID().uuidString.lowercased()
            let made = try await list(.post, "/friends/invitations", #"{"requestID":"\#(id)","name":"\#(name)"}"#, as: user)
            return try #require(made.invitations.first { $0.requestID == id }).code
        }

        /// Alex and Rowan are friends.
        func befriend() async throws {
            let code = try await code(from: alex, for: "Ro Quillfeather")
            _ = try await list(.post, "/friends/accept", #"{"code":"\#(code)","name":"Alex Marchbanks"}"#, as: rowan)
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

        /// Another server over the same database.
        func restarted(friends: Bool, _ body: @escaping @Sendable (Server) async throws -> Void) async throws {
            try await FriendRoutesTests.serve(database, in: folder, keys: keys, clock: clock, friends: friends, liveDecay: false, body)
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
            try await Self.serve(database, in: folder, keys: keys, clock: Clock(), friends: true, liveDecay: liveDecay, body)
        }
    }

    private static func serve(
        _ database: IronroadDatabase, in folder: URL, keys: [UserID: SignInKeys], clock: Clock, friends: Bool, liveDecay: Bool,
        _ body: @escaping @Sendable (Server) async throws -> Void
    ) async throws {
        let log = Log()
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default, now: { clock.now },
            decayDigestEnabled: liveDecay, projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: { [] })
        let settings = ServerSettings(webhookSecret: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil, notificationWriteAPIKey: nil,
            operatorAPIKey: "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42", signIn: .friends, friendsEnabled: friends,
            bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
            archiveDirectory: folder.appendingPathComponent("archive"))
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
