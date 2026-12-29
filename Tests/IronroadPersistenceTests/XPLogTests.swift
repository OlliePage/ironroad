import Foundation
import GRDB
import Testing

@testable import IronroadCore
@testable import IronroadPersistence
@testable import IronroadServer

/// `pl-xp-history`: the two XP logs of an account, on the history that
/// `PlayerDataDeletionTests` made for its two players.
@Suite("Two XP logs for each account")
struct XPLogTests {
    private typealias Fixture = AccountDataFixture
    private typealias Shared = PlayerDataDeletionTests

    private static let user = Fixture.friend

    /// The fixture has a made-up row in every table; these begin empty.
    private func played(_ body: (IronroadDatabase, SQLiteStoreSet) async throws -> Void) async throws {
        try await Shared().played { database, set in
            try await database.writer.write { db in
                for table in ["xp_history", "xp_history_entry", "xp_sent", "xp_check"] { try db.execute(sql: "DELETE FROM \(table)") }
            }
            try await body(database, set)
        }
    }

    private func count(_ rows: String, in database: IronroadDatabase) async throws -> Int {
        try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(rows)") ?? 0 }
    }

    /// Brings the history up to date and holds it against the books, skill by
    /// skill. Returns why each new line is there.
    @discardableResult
    private func keep(_ database: IronroadDatabase, _ set: SQLiteStoreSet, at now: Date, for user: UserID = XPLogTests.user) async throws -> [Skill: [String]] {
        let last = try await database.writer.read { try Int64.fetchOne($0, sql: "SELECT MAX(id) FROM xp_history") ?? 0 }
        #expect(try await set.xpLogs.keep(at: now, for: user))
        #expect(try await !set.xpLogs.keep(at: now, for: user), "nothing is told twice")
        return try await database.writer.read { db in
            for held in try readTotals(in: db, for: user) {
                let lines = try Row.fetchAll(db, sql: "SELECT xp + own_lines_xp AS xp, xp_after, level_after FROM xp_history WHERE user_id = ? AND skill = ? ORDER BY id",
                                             arguments: [user.rawValue, held.skill.rawValue])
                #expect(abs(lines.reduce(0.0) { $0 + ($1["xp"] as Double) } - held.total) < 1e-3, "\(held.skill) adds up")
                let latest = try #require(lines.last)
                #expect(abs((latest["xp_after"] as Double) - held.total) < 1e-3)
                #expect((latest["level_after"] as Int) == held.level)
            }
            return try Row.fetchAll(db, sql: "SELECT skill, reason FROM xp_history WHERE user_id = ? AND id > ? ORDER BY id",
                                    arguments: [user.rawValue, last]).reduce(into: [:]) { why, line in
                why[try #require(Skill(rawValue: line["skill"])), default: []].append(line["reason"])
            }
        }
    }

    @Test("Saved, corrected, faded, granted and deleted, the lines add up to the total after each step")
    func addsUp() async throws {
        try await played { database, set in
            let user = Self.user, id = LoggedWorkouts.workoutID(for: Shared.uuid(41, of: user))
            let opened = try await keep(database, set, at: Shared.now)
            #expect(opened == Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, ["opening"]) }))

            try await Shared.lift(id, at: Fixture.day(31.5), for: user, in: database, set)
            #expect(try await keep(database, set, at: Fixture.day(31.6))[.chest]?.first == "workout")

            try await database.writer.write { db in
                try db.execute(sql: "UPDATE xp_event SET xp = xp / 2 WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
            }
            #expect(try await keep(database, set, at: Fixture.day(31.7))[.chest] == ["correction"])

            // One line a day for each skill that fades.
            for day in [100.0, 101] {
                _ = try await set.skillDecay.evaluate(at: Fixture.day(day), for: user)
                let faded = try await keep(database, set, at: Fixture.day(day))
                #expect(!faded.isEmpty && faded.values.allSatisfy { $0 == ["fading"] })
            }

            try await database.writer.write { db in
                let at = Fixture.day(101).timeIntervalSince1970
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, 'a-lamp', 'granted', ?)",
                               arguments: [user.rawValue, at])
                try db.execute(sql: "INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES (?, 'a-lamp', 'back', 250, 'granted', ?)",
                               arguments: [user.rawValue, at])
            }
            #expect(try await keep(database, set, at: Fixture.day(101)) == [.back: ["grant"]])

            let asked = try await set.playerData.previewWorkout(id, at: Fixture.day(101), for: user)
            _ = try await set.playerData.deleteWorkout(id, stamp: asked.stamp, at: Fixture.day(101), for: user)
            try await database.writer.read { db in
                let deletions = try Row.fetchAll(db, sql: """
                    SELECT skill, xp, own_lines_xp, source_id FROM xp_history WHERE user_id = ? AND reason = 'deletion'
                    """, arguments: [user.rawValue])
                #expect(!deletions.isEmpty && Set(deletions.map { $0["skill"] as String }).count == deletions.count, "one line for each skill")
                for line in deletions {
                    let xp: Double = line["xp"], own: Double = line["own_lines_xp"], source: String? = line["source_id"]
                    #expect(xp < 0 && abs(xp + own) < 1e-6 && source == nil)
                }
            }
            for table in ["xp_history", "xp_history_entry"] { #expect(try await count("\(table) WHERE source_id = '\(id)'", in: database) == 0) }
            // Without it other skills' fading is another.
            _ = try await set.xpLogs.keep(at: Fixture.day(101), for: user)
            let (lines, total) = try await database.writer.read { db in
                (try Double.fetchOne(db, sql: "SELECT SUM(xp + own_lines_xp) FROM xp_history WHERE user_id = ?", arguments: [user.rawValue]) ?? 0,
                 try readTotals(in: db, for: user).reduce(0.0) { $0 + $1.total })
            }
            #expect(abs(lines - total) < 1e-3)
        }
    }

    @Test("A workout that Hevy or a phone took out leaves one line for each skill as well")
    func hidden() async throws {
        try await played { database, set in
            let id = LoggedWorkouts.workoutID(for: Shared.uuid(21, of: Self.user))
            try await keep(database, set, at: Shared.now)
            #expect(try await set.workoutHistory.removeWorkout(id: id, for: Self.user))
            #expect(try await keep(database, set, at: Shared.now)[.chest]?.first == "deletion")
            #expect(try await count("xp_history_entry WHERE source_id = '\(id)'", in: database) == 0)
        }
    }

    @Test("Somebody who joins later opens at nothing, and all they have is told")
    func joinedLater() async throws {
        try await played { database, set in
            _ = try await set.xpLogs.keep(at: Shared.now, for: .owner)
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE account SET joined_at = ? WHERE user_id = ?",
                               arguments: [Shared.now.timeIntervalSince1970 + 1, Self.user.rawValue])
            }
            let chest = try #require(try await keep(database, set, at: Shared.now.addingTimeInterval(60))[.chest])
            #expect(chest.first == "opening" && chest.contains("workout"))
            #expect(try await count("xp_history WHERE user_id = 'friend' AND reason = 'opening' AND xp <> 0", in: database) == 0)
        }
    }

    @Test("They agree, and a difference planted in one workout and one skill is named exactly")
    func plantedDifference() async throws {
        try await played { database, set in
            let user = Self.user, id = LoggedWorkouts.workoutID(for: Shared.uuid(21, of: user))
            try await keep(database, set, at: Shared.now)
            #expect(try await set.xpLogs.compare(.start, at: Shared.now, for: user) == [])
            #expect(try await count("xp_check WHERE user_id = 'friend'", in: database) == Skill.allCases.count)

            try await database.writer.write { db in
                try db.execute(sql: "UPDATE xp_event SET xp = xp + 50 WHERE user_id = ? AND workout_id = ? AND skill = 'chest'",
                               arguments: [user.rawValue, id])
            }
            for occasion in XPCheckOccasion.allCases {
                let found = try await set.xpLogs.compare(occasion, at: Shared.now, for: user)
                #expect(found.map(\.skill) == [.chest])
                #expect(found.first?.partedAt == Fixture.day(4))
            }
            let named = try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT DISTINCT workout_id, parted_reason, skill FROM xp_check WHERE parted_at IS NOT NULL")
                    .map { [$0["workout_id"] as String?, $0["parted_reason"], $0["skill"]] }
            }
            #expect(named == [[id, "workout", "chest"]])
            let said = try await database.writer.read { try AccountXPReport.text(in: $0, user: user, skill: .chest, since: "2026-12-01") }
            #expect(said.contains("chest parts first at a workout of ") && said.contains("opening balance"))
            #expect(!said.contains(id))
        }
    }

    @Test("Scored with a made-up body weight, it names the first lift and the two weights")
    func madeUpBodyWeight() async throws {
        try await played { database, _ in
            let logs = SQLiteXPLogStore(database: database, bodyMassResolver: { _, _, _ in 120 })
            #expect(try await logs.compare(.start, at: Shared.now, for: Self.user).contains { $0.skill == .chest })
            try await database.writer.read { db in
                let named = try #require(try Row.fetchOne(db, sql: "SELECT * FROM xp_check WHERE skill = 'chest'"))
                let first = try Double.fetchOne(db, sql: """
                    SELECT MIN(event.occurred_at) FROM xp_event event
                    JOIN workout_scoring_input input ON input.user_id = event.user_id AND input.workout_id = event.workout_id
                    LEFT JOIN recovery_energy_xp_outcome outcome ON outcome.user_id = event.user_id AND outcome.workout_id = event.workout_id
                    WHERE event.user_id = ? AND event.skill = 'chest' AND event.kind = 'earned' AND outcome.status IS NOT 'pending'
                    """, arguments: [Self.user.rawValue])
                #expect((named["parted_at"] as Double?) == first)
                #expect((named["phone_body_mass_kg"] as Double?) == 120)
                let books = try #require(named["books_body_mass_kg"] as Double?)
                #expect((79...82).contains(books))
            }
        }
    }

    @Test("What the phone was sent is kept once for each change and once a day")
    func sent() async throws {
        try await played { database, set in
            let totals = try await set.skillXP.totals(for: Self.user)
            func send(at now: Date) async throws -> Int {
                try await set.xpLogs.keepSent(totals, at: now, for: Self.user)
                return try await count("xp_sent", in: database) / Skill.allCases.count
            }
            #expect(try await send(at: Shared.now) == 1)
            #expect(try await send(at: Shared.now.addingTimeInterval(1)) == 1)
            try await keep(database, set, at: Shared.now)
            #expect(try await send(at: Shared.now.addingTimeInterval(2)) == 2)
            #expect(try await send(at: Shared.now.addingTimeInterval(86_400)) == 3)
        }
    }

    @Test("A log that cannot be written never fails a save")
    func failingLog() async throws {
        try await played { database, set in
            let user = Self.user, before = try await set.skillXP.totals(for: user).reduce(0) { $0 + $1.total }
            try await database.writer.write { db in
                for table in ["xp_history", "xp_history_entry", "xp_sent", "xp_check"] { try db.execute(sql: "DROP TABLE \(table)") }
            }
            try await Shared.lift(LoggedWorkouts.workoutID(for: Shared.uuid(41, of: user)), at: Fixture.day(31.5), for: user, in: database, set)
            await set.xpLogs.keepAndCompare(.change, at: Fixture.day(31.6), for: user, logger: .init(label: "test"))
            #expect(try await set.skillXP.totals(for: user).reduce(0) { $0 + $1.total } > before)
        }
    }
}
