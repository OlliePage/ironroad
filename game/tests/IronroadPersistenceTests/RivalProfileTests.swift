import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Rival practice across devices")
struct RivalProfileTests {
    // Monday 31 March 2025 at 00:00 London, after a 167-hour week.
    private static let monday = Date(timeIntervalSince1970: 1_743_375_600)
    private static let friend = try! UserID("friend")

    @Test("No profile until introduced, defer once, rename privately, reject stale edits")
    func optIn() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRivalProfileStore(database: database)
        let now = Self.monday
        let fresh = try await store.profile(at: now, for: .owner)
        #expect(fresh.settings == RivalSettings())
        #expect(fresh.kind == .computerRival && fresh.effectiveLimit == 1)
        let later = try await store.save(.init(state: .deferred), at: now, for: .owner)
        #expect(later.settings.state == .deferred)
        let meet = RivalMeetingRequest(workoutID: UUID(), revision: 1, weekStart: fresh.weekStart)
        await #expect(throws: RivalError.unavailable) { try await store.meet(meet, at: now, for: .owner) }
        let update = RivalSettings(revision: 1, state: .active, name: "  Flint ", difficulty: .hardcore, weeklyLimit: 2)
        let saved = try await store.save(update, at: now, for: .owner)
        #expect(saved.effectiveLimit == 2 && saved.settings.name == "Flint")
        await #expect(throws: RivalError.stale) { try await store.save(update, at: now, for: .owner) }
        #expect(try await SQLiteRivalProfileStore(database: database).profile(at: now, for: .owner) == saved)
        #expect(try await store.profile(at: now, for: Self.friend) == fresh)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM rival_profile") } == 1)
    }

    @Test("A new rival starts with nothing. The plan is read-only even with weeks to catch up")
    func preview() async throws {
        let db = try IronroadDatabase.inMemory()
        let store = SQLiteRivalProfileStore(database: db)
        let date = Self.monday
        _ = try await store.save(.init(state: .active), at: date, for: .owner)
        try await db.writer.write { db in
            try db.execute(sql: """
                UPDATE rival_profile SET career_json = json_set(career_json, '$.checkpoint.training.seed', 17)
                WHERE user_id = 'owner'
                """)
        }
        let fresh = try await store.profile(at: date, for: .owner)
        #expect(fresh.season?.levels == FriendLevels(levelsBySkill: [:]))
        #expect(fresh.season?.equipped == [] && fresh.reserveGear == [])
        #expect(fresh.gearSources == [:] && fresh.season?.sessions == [])
        let plan = try #require(fresh.season?.plan)
        #expect(!plan.isEmpty)
        let future = date.addingTimeInterval(21 * 86400)
        let preview = try await store.preview(at: future, for: .owner)
        #expect(preview.season?.plan?.first == plan.first(where: { $0.date >= future }))
        #expect(try await store.preview(at: date, for: Self.friend).season == nil)
        #expect(try await store.profile(at: date, for: .owner) == fresh)
        #expect(try await db.writer.read { try rookBalance(in: $0, for: .owner) } == 0)
        let played = try await store.profile(at: future, for: .owner)
        #expect(played.season?.plan == preview.season?.plan)
        let logs = try #require(played.season?.sessions)
        #expect(!logs.isEmpty && Set(logs.map(\.id)).count == logs.count)
        #expect(try await store.profile(at: future, for: .owner) == played)
        #expect(try await db.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM workout_log") } == 0)
    }

    @Test("One training day a week stays one even with multiple sessions, across the clock change")
    func frequency() async throws {
        let db = try IronroadDatabase.inMemory()
        let now = Self.monday
        let store = SQLiteRivalProfileStore(database: db)
        let week = 7.0 * 86400
        try await db.writer.write { conn in
            for day in [1, 8, 15, 22, 29, 0] {
                for index in 1...2 {
                    let end = now.addingTimeInterval(-Double(day) * 86400 + Double(index) * 3600)
                    let id = "lift-\(day)-\(index)"
                    try conn.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', ?, 'earned', ?)",
                                     arguments: [id, end.timeIntervalSince1970])
                    try conn.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES ('owner', ?, 'Gym', ?)",
                                     arguments: [id, end.timeIntervalSince1970])
                    try conn.execute(sql: "INSERT INTO workout_exercise (user_id, workout_id, exercise_index, title) VALUES ('owner', ?, 0, 'Bench')",
                                     arguments: [id])
                }
            }
        }
        let before = try await store.profile(at: now, for: .owner)
        #expect(before.weekStart == now)
        #expect(before.trainingDays == [1, 1, 1, 1] && before.effectiveLimit == 1)
        #expect(try await store.profile(at: now, for: Self.friend).trainingDays == [0, 0, 0, 0])
        for i in 0..<4 {
            let start = now.addingTimeInterval(-Double(i) * week - 3 * 86400)
            let id = UUID().uuidString.lowercased()
            let run = HealthActivitySubmission(submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .running,
                startedAt: start, endedAt: start.addingTimeInterval(1800), activeSeconds: 1800, distanceMetres: 5000,
                averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
            _ = try await SQLiteHealthActivityStore(database: db)
                .record(run, record: HealthActivities.validate(run, now: now), receivedAt: now, for: .owner)
        }
        let after = try await store.profile(at: now, for: .owner)
        #expect(after.trainingDays == [2, 2, 2, 2] && after.effectiveLimit == 2)
        #expect(try await store.profile(at: now.addingTimeInterval(-1), for: .owner).weekStart == now.addingTimeInterval(-167 * 3600))
    }

    @Test("Concurrent sessions share the cap, retries cost nothing, pause and Monday are respected")
    func limit() async throws {
        let store = SQLiteRivalProfileStore(database: try IronroadDatabase.inMemory())
        let now = Self.monday
        let saved = try await store.save(.init(state: .active), at: now, for: .owner)
        let requests = (0..<2).map { _ in RivalMeetingRequest(workoutID: UUID(), revision: 1, weekStart: saved.weekStart) }
        let winners = await withTaskGroup(of: Int?.self) { group in
            for (index, request) in requests.enumerated() {
                group.addTask { (try? await store.meet(request, at: now, for: .owner)) == nil ? nil : index }
            }
            var admitted: [Int] = []
            for await result in group { if let result { admitted.append(result) } }
            return admitted
        }
        #expect(winners.count == 1)
        let first = requests[try #require(winners.first)]
        #expect(try await store.meet(first, at: now, for: .owner).meetingsThisWeek == 1)
        let next = now.addingTimeInterval(7 * 86400)
        await #expect(throws: RivalError.stale) { try await store.meet(first, at: next, for: .owner) }
        _ = try await store.save(.init(revision: 1, state: .paused), at: now, for: .owner)
        let second = RivalMeetingRequest(workoutID: UUID(), revision: 2, weekStart: next)
        await #expect(throws: RivalError.unavailable) { try await store.meet(second, at: next, for: .owner) }
        let resumed = try await store.save(.init(revision: 2, state: .active), at: next, for: .owner)
        #expect(resumed.meetingsThisWeek == 0)
        let third = RivalMeetingRequest(workoutID: UUID(), revision: 3, weekStart: next)
        #expect(try await store.meet(third, at: next, for: .owner).meetingsThisWeek == 1)
    }

    @Test("Rival levels start at the owner's skills, then advance independently even when a late workout arrives")
    func independentTraining() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRivalProfileStore(database: database)
        let ledger = SQLiteSkillXPStore(database: database)
        let start = Self.monday
        try await ledger.append(workoutID: "before", xpBySkill: [.chest: 4000], kind: .earned,
                                occurredAt: start.addingTimeInterval(-86400), for: .owner)
        let first = try await store.save(.init(state: .active), at: start, for: .owner)
        let initial = try #require(first.season)
        #expect(initial.levels.skills.first { $0.skill == Skill.chest.rawValue }?.level == LevelCurve.level(forXP: 4000))
        #expect(initial.playerXP == 0 && initial.rivalXP == 0)
        let after = start.addingTimeInterval(35 * 86400)
        let missed = try await store.profile(at: after, for: .owner)
        let rival = try #require(missed.season)
        #expect(rival.week == 6 && rival.playerXP == 0 && rival.recent.count == 7)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM xp_event") } == 1)

        let yesterday = after.addingTimeInterval(-3600)
        try await ledger.append(workoutID: "late", xpBySkill: [.back: 600, .chest: 450], kind: .earned, occurredAt: yesterday, for: .owner)
        try await ledger.append(workoutID: "lamp", xpBySkill: [.back: 500], kind: .granted, occurredAt: yesterday, for: .owner)
        try await ledger.append(workoutID: "late-friend", xpBySkill: [.back: 3000], kind: .earned, occurredAt: yesterday, for: Self.friend)
        let reopened = try await SQLiteRivalProfileStore(database: database).profile(at: after, for: .owner)
        #expect(reopened.season?.playerXP == 1050)
        #expect(reopened.season?.rivalXP == rival.rivalXP)
        #expect(reopened.season?.recent == rival.recent)
        #expect(reopened.season?.levels == rival.levels)
        let balances = try await database.writer.read { db in
            try (rookBalance(in: db, for: .owner), rookBalance(in: db, for: Self.friend))
        }
        #expect(balances.0 == Int64(rival.rivalXP / Kinetics.xpPerCoin) * Kinetics.thousandthsPerCoin)
        #expect(balances.1 == 0)
        #expect(try await store.profile(at: after, for: Self.friend).season == nil)
    }

    @Test("Edits do not reroll the season, paused days do not count and an offline season rolls over exactly once")
    func offlineSeason() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRivalProfileStore(database: database)
        let ledger = SQLiteSkillXPStore(database: database)
        let calendar = SkillWeeklyXP.calendar
        let start = try #require(calendar.date(byAdding: .day, value: -7, to: Self.monday))
        let active = try await store.save(.init(state: .active), at: start, for: .owner)
        let opening = try #require(active.season)
        let endOfWeek = try await store.profile(at: Self.monday, for: .owner)
        let paused = try await store.save(.init(revision: 1, state: .paused, name: "Ash"), at: Self.monday, for: .owner)
        var frozen = endOfWeek.season
        frozen?.plan = nil
        #expect(paused.season == frozen)
        let resume = Self.monday.addingTimeInterval(14 * 86400)
        try await ledger.append(workoutID: "paused", xpBySkill: [.chest: 500], kind: .earned,
                                occurredAt: Self.monday.addingTimeInterval(3600), for: .owner)
        let back = try await store.save(.init(revision: 2, state: .active, difficulty: .hardcore), at: resume, for: .owner)
        #expect(back.season?.recent == paused.season?.recent)
        #expect(back.season?.playerXP == 0)
        let boundary = resume.addingTimeInterval(77 * 86400)
        let last = try await store.profile(at: boundary.addingTimeInterval(-1), for: .owner)
        #expect(last.season?.number == opening.number)
        let next = try await store.profile(at: boundary, for: .owner)
        #expect(next.season?.number == opening.number + 1)
        #expect(next.season?.playerXP == 0 && next.season?.rivalXP == 0)
        #expect(try await store.profile(at: boundary, for: .owner) == next)
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    @Test("Only the signed-in player can reserve practice, using the week and revision the server sent")
    func routes() async throws {
        let read = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
        let write = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
        let store = SQLiteRivalProfileStore(database: try IronroadDatabase.inMemory())
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner())
        let router = WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: read, appWriteAPIKey: write, rival: store, now: { Self.monday })
        try await Application(router: router).test(.router) { client in
            let uri = "/rival"
            let unknown = try await client.execute(uri: uri, method: .get)
            #expect(unknown.status == .unauthorized)
            let valid = #"{"revision":0,"state":"active","name":"Flint","difficulty":"normal","weeklyLimit":1}"#
            let denied = try await client.execute(uri: uri, method: .put, headers: [.authorization: read], body: .init(string: valid))
            #expect(denied.status == .unauthorized)
            for body in [
                valid.replacingOccurrences(of: "Flint", with: "  "),
                valid.replacingOccurrences(of: "Flint", with: "This name is too long"),
                valid.replacingOccurrences(of: "normal", with: "brutal"),
                valid.replacingOccurrences(of: ":1}", with: ":8}"),
                valid.replacingOccurrences(of: ":1}", with: #":1,"user":"friend"}"#)
            ] {
                let response = try await client.execute(uri: uri, method: .put, headers: [.authorization: write], body: .init(string: body))
                #expect(response.status == .badRequest)
            }
            let kept = try await client.execute(uri: uri, method: .put, headers: [.authorization: write], body: .init(string: valid))
            #expect(kept.status == .ok)
            let repeatEdit = try await client.execute(uri: uri, method: .put, headers: [.authorization: write], body: .init(string: valid))
            #expect(repeatEdit.status == .conflict)
            let response = try await client.execute(uri: uri, method: .get, headers: [.authorization: read])
            let profile = try APIJSONCoding.decode(RivalProfile.self, from: Data(response.body.readableBytesView))
            #expect(profile.settings.name == "Flint" && profile.settings.revision == 1)
            #expect(profile.weekStart == Self.monday && profile.season != nil)
            let wager = #"{"revision":1,"season":1,"yourItem":"coins","rivalItem":"blackiron_cuirass"}"#
            let cannotBet = try await client.execute(uri: "/rival/wager", method: .post, headers: [.authorization: read],
                                                     body: .init(string: wager))
            #expect(cannotBet.status == .unauthorized)
            let fabricated = wager.replacingOccurrences(of: "}", with: #","playerXP":10000}"#)
            let invalid = try await client.execute(uri: "/rival/wager", method: .post, headers: [.authorization: write],
                                                   body: .init(string: fabricated))
            #expect(invalid.status == .badRequest)
            let unowned = try await client.execute(uri: "/rival/wager", method: .post, headers: [.authorization: write],
                                                   body: .init(string: wager))
            #expect(unowned.status == .conflict)
            let session = UUID()
            for (id, expected) in [(session, 200), (session, 200), (UUID(), 409)] {
                let request = RivalMeetingRequest(workoutID: id, revision: profile.settings.revision, weekStart: profile.weekStart)
                let result = try await client.execute(uri: "/rival/meet", method: .post, headers: [.authorization: write],
                                                      body: .init(bytes: try APIJSONCoding.encode(request)))
                #expect(result.status.code == expected)
                if expected == 200 {
                    let updated = try APIJSONCoding.decode(RivalProfile.self, from: Data(result.body.readableBytesView))
                    #expect(updated.season == profile.season)
                }
            }
        }
    }
}
