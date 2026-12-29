import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Replayed ordinary drops preserve opened bundles and completed clue rewards")
struct SQLiteProjectedSessionDropTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private let user = try! UserID("drop-owner")
    private let other = try! UserID("drop-other")
    private var lampRolls: [Double] { [0.99, 0.99, 0.99, 0.10, 0.99, 0.99, 0.99, 0.80, 0] }
    /// The lamp again, with a roll that also won a Preservation Potion while they still dropped.
    private var potionRolls: [Double] { [0.99, 0.05, 0.99, 0.10, 0.99, 0.99, 0.99, 0.80, 0] }

    @Test("A stored lamp roll loses at 300 base XP and wins again at 900 without redrawing luck")
    func lossRegainAndNoChangeIdentity() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, workoutID: "lamp", base: 900, rolls: lampRolls)
        let originalRolls = try await rolls(database, workoutID: "lamp", for: user)
        try await reconcile(database, "lamp", base: 300)
        #expect(try await drops(database, "lamp").isEmpty)
        try await reconcile(database, "lamp", base: 900)
        let regained = try await drops(database, "lamp")
        #expect(regained.count == 1)
        #expect(regained.first?["item_id"] as String? == "lamp_lesser")
        #expect(regained.first?["roll"] as Double? == 0.10)
        #expect(regained.first?["chance"] as Double? == 900.0 / 6_250)
        try await reconcile(database, "lamp", base: 900)
        #expect(try await drops(database, "lamp") == regained)
        #expect(try await rolls(database, workoutID: "lamp", for: user) == originalRolls)
        // A changed chance for the same win updates its audit, not its ID.
        try await reconcile(database, "lamp", base: 1_000)
        let larger = try await drops(database, "lamp")
        #expect(larger.first?["id"] as Int64? == regained.first?["id"] as Int64?)
        #expect(larger.first?["chance"] as Double? == 1_000.0 / 6_250)
    }

    @Test("One opened row freezes every item and never creates missing legacy rolls")
    func openedBundleIsImmutable() async throws {
        let database = try IronroadDatabase.inMemory()
        var values = lampRolls
        values[0] = 0.1
        try await seed(database, workoutID: "opened", base: 900, rolls: values)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE session_drop SET opened_at = ? WHERE user_id = ? AND workout_id = ? AND item_id = 'lamp_lesser'",
                           arguments: [date.timeIntervalSince1970, user.rawValue, "opened"])
            try db.execute(sql: "DELETE FROM session_drop_roll WHERE user_id = ? AND workout_id = ?",
                           arguments: [user.rawValue, "opened"])
        }
        let before = try await drops(database, "opened")
        #expect(before.count == 2)
        try await reconcile(database, "opened", base: 0)
        #expect(try await drops(database, "opened") == before)
        #expect(try await rolls(database, workoutID: "opened", for: user).isEmpty)
    }

    @Test("Missing legacy rolls are seeded once from the scoped named stream, including the unused clue draw")
    func deterministicLegacyRolls() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, workoutID: "legacy", base: 0, rolls: nil)
        try await reconcile(database, "legacy", base: 900)
        let expected = [0.4758811661716499, 0.007838902727365982, 0.40731819850842543,
                        0.5125040908187533, 0.3305089771873727, 0.14522383577185716,
                        0.6936160957116618, 0.6888276634342523, 0.8157676143022662]
        let persisted = try await rolls(database, workoutID: "legacy", for: user)
        #expect(persisted.map { $0["entry_index"] as Int } == Array(0..<9))
        #expect(persisted.map { $0["roll"] as Double } == expected)
        // From before rolls were saved, so judged by the original table.
        #expect(persisted.map { $0["table_version"] as Int } == Array(repeating: 1, count: 9))
        let wins = try await drops(database, "legacy")
        #expect(wins.map { $0["item_id"] as String } == ["preservation_potion"])
        try await reconcile(database, "legacy", base: 900)
        #expect(try await drops(database, "legacy") == wins)
        #expect(try await rolls(database, workoutID: "legacy", for: user) == persisted)
        // The final clue draw is stored, but cannot become a fragment pick
        // or an eighth ordinary loot-table entry.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE session_drop_roll SET roll = 0 WHERE user_id = ? AND workout_id = 'legacy' AND entry_index = 8",
                           arguments: [user.rawValue])
        }
        try await reconcile(database, "legacy", base: 900)
        #expect(try await drops(database, "legacy") == wins)
    }

    @Test("A workout stored before the Preservation Potion stopped dropping keeps it, opened or not")
    func storedPotionSurvivesTheUpgrade() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v81-fight-submission-result")
        // Written as the server before this change wrote it: 900 base XP won
        // the potion (0.05 under 900 / 12,500) and the lamp (0.10 under 900 / 6,250).
        try queue.write { db in
            for workoutID in ["unopened", "opened"] {
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', ?)",
                               arguments: [user.rawValue, workoutID, date.timeIntervalSince1970])
                try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES (?, ?, 'Fixture', ?)",
                               arguments: [user.rawValue, workoutID, date.timeIntervalSince1970])
                for (index, roll) in potionRolls.enumerated() {
                    try db.execute(sql: "INSERT INTO session_drop_roll (user_id, workout_id, entry_index, roll) VALUES (?, ?, ?, ?)",
                                   arguments: [user.rawValue, workoutID, index, roll])
                }
                for (item, roll, perUnit) in [("lamp_lesser", 0.10, 6_250.0), ("preservation_potion", 0.05, 12_500)] {
                    try db.execute(sql: """
                        INSERT INTO session_drop (user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at)
                        VALUES (?, ?, ?, 1, ?, ?, ?, ?)
                        """, arguments: [user.rawValue, workoutID, item, roll, 900 / perUnit, date.timeIntervalSince1970,
                                         workoutID == "opened" ? date.timeIntervalSince1970 + 60 : nil])
                }
            }
        }
        func rows() throws -> [SQLiteTestRowSnapshot] {
            try queue.read { try SQLiteTestRowSnapshot.fetchAll($0, sql: "SELECT * FROM session_drop ORDER BY id") }
        }
        func replay(_ workoutID: String, base: Double) throws {
            try queue.write { db in
                try reconcileUnopenedSessionDrops(workoutID: workoutID, baseWorkoutXP: base, occurredAt: date, in: db, for: user)
            }
        }
        let before = try rows()
        #expect(before.count == 4)
        try IronroadDatabase.migrator.migrate(queue)
        for workoutID in ["unopened", "opened"] { try replay(workoutID, base: 900) }
        #expect(try rows() == before)

        // A correction is still judged by the table the workout was rolled
        // on: too small a session loses the potion, and a later one regains it.
        for (base, items) in [(300.0, []), (900, ["lamp_lesser", "preservation_potion"])] {
            for workoutID in ["unopened", "opened"] { try replay(workoutID, base: base) }
            let after = try rows()
            #expect(after.filter { $0["workout_id"] as String == "unopened" }.map { $0["item_id"] as String }.sorted() == items)
            #expect(after.filter { $0["workout_id"] as String == "opened" }
                == before.filter { $0["workout_id"] as String == "opened" })
        }
    }

    @Test("A workout stored today never gains a Preservation Potion, however its base changes")
    func newWorkoutNeverGainsAPotion() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, workoutID: "today", base: 900, rolls: potionRolls)
        #expect(try await rolls(database, workoutID: "today", for: user).allSatisfy { $0["table_version"] as Int == 2 })
        #expect(try await drops(database, "today").map { $0["item_id"] as String } == ["lamp_lesser"])
        for base in [900.0, 100_000, 900] {
            try await reconcile(database, "today", base: base)
            #expect(try await drops(database, "today").map { $0["item_id"] as String } == ["lamp_lesser"], "\(base)")
        }
    }

    @Test("Unavailable legacy base preserves rewards and luck; zero removes ordinary rewards")
    func unavailableAndZeroDiffer() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, workoutID: "unknown", base: 900, rolls: lampRolls)
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM session_drop_roll WHERE user_id = ? AND workout_id = 'unknown'", arguments: [user.rawValue])
        }
        let before = try await drops(database, "unknown")
        try await reconcile(database, "unknown", base: nil)
        #expect(try await drops(database, "unknown") == before)
        #expect(try await rolls(database, workoutID: "unknown", for: user).isEmpty)
        try await reconcile(database, "unknown", base: 0)
        #expect(try await drops(database, "unknown").isEmpty)
        #expect(try await rolls(database, workoutID: "unknown", for: user).count == 9)
    }

    @Test("Malformed stored roll sets refuse before changing any bundle or committing caller writes",
          arguments: ["missing", "extra", "gap", "nonfinite", "negative", "upper-bound", "mixed-table", "unknown-table"])
    func malformedRollsRefuse(_ fault: String) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, workoutID: "malformed", base: 900, rolls: lampRolls)
        try await database.writer.write { db in
            switch fault {
            case "missing": try db.execute(sql: "DELETE FROM session_drop_roll WHERE entry_index = 8")
            case "extra": try db.execute(sql: "INSERT INTO session_drop_roll (user_id, workout_id, entry_index, roll) VALUES (?, 'malformed', 9, 0.5)", arguments: [user.rawValue])
            case "gap": try db.execute(sql: "UPDATE session_drop_roll SET entry_index = 9 WHERE entry_index = 8")
            case "mixed-table": try db.execute(sql: "UPDATE session_drop_roll SET table_version = 1 WHERE entry_index = 8")
            case "unknown-table": try db.execute(sql: "UPDATE session_drop_roll SET table_version = 99")
            default:
                try db.execute(sql: "PRAGMA ignore_check_constraints = ON")
                defer { try? db.execute(sql: "PRAGMA ignore_check_constraints = OFF") }
                let value = fault == "nonfinite" ? Double.infinity : (fault == "negative" ? -0.1 : 1)
                try db.execute(sql: "UPDATE session_drop_roll SET roll = ? WHERE entry_index = 8", arguments: [value])
            }
        }
        let before = try await drops(database, "malformed")
        let sourceRolls = try await rolls(database, workoutID: "malformed", for: user)
        await #expect(throws: SQLiteProjectedSessionDropError.invalidStoredRolls) {
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE workout_log SET title = 'uncommitted' WHERE user_id = ?", arguments: [user.rawValue])
                try reconcileUnopenedSessionDrops(workoutID: "malformed", baseWorkoutXP: 0, occurredAt: date, in: db, for: user)
            }
        }
        #expect(try await drops(database, "malformed") == before)
        #expect(try await rolls(database, workoutID: "malformed", for: user) == sourceRolls)
        let title = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT title FROM workout_log WHERE workout_id = 'malformed'")
        }
        #expect(title == "Fixture")
    }

    @Test("A real completed clue shares an ordinary fragment row and survives rerolls and deletion")
    func completedClueContributionSurvives() async throws {
        let database = try IronroadDatabase.inMemory()
        var values = Array(repeating: 0.99, count: 9)
        values[0] = 0.2
        values[7] = 0
        try await seed(database, workoutID: "clue", base: 900, rolls: values)
        let fragment = FragmentSets.all[0].itemID.rawValue
        try await database.writer.write { db in
            let params = String(decoding: try APIJSONCoding.encode(ClueScrollParameters(skill: .chest, target: 1)), as: UTF8.self)
            let reward = String(decoding: try APIJSONCoding.encode([
                SessionDropItemPayload(itemID: fragment, quantity: 2),
                // The actual judge consumes only the first reward entry;
                // replay must not credit a valid extra legacy JSON entry.
                SessionDropItemPayload(itemID: "lamp_lesser", quantity: 999)
            ]), as: UTF8.self)
            try db.execute(sql: """
                INSERT INTO clue_scroll (user_id, source, source_ref, template, params_json, condition_text,
                    skill, target, issued_at, reward_json)
                VALUES (?, 'event', 'immutable-prize', 'volume_on_skill', ?, 'Fixture', 'chest', 1, ?, ?)
                """, arguments: [user.rawValue, params, date.timeIntervalSince1970 - 1, reward])
            try judgeClueScrolls(db: db, workoutID: "clue", occurredAt: date,
                session: .init(scoredSetCountBySkill: [.chest: 1], volumeBySkill: [.chest: 100]), for: user)
        }
        let original = try await drops(database, "clue")
        #expect(original.count == 1)
        #expect(original.first?["quantity"] as Int? == 3)
        let scrolls = try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM clue_scroll ORDER BY id") }
        #expect(scrolls.first?["completed_workout_id"] as String? == "clue")
        for (base, quantity, editOffset, expectedOffset) in [(300.0, 2, 60.0, 0.0), (900.0, 3, 120.0, 120.0), (0.0, 2, 180.0, 120.0)] {
            try await reconcile(database, "clue", base: base, at: date.addingTimeInterval(editOffset))
            let corrected = try await drops(database, "clue")
            #expect(corrected.count == 1)
            #expect(corrected.first?["item_id"] as String? == fragment)
            #expect(corrected.first?["quantity"] as Int? == quantity)
            #expect(corrected.first?["id"] as Int64? == original.first?["id"] as Int64?)
            // Ordinary/mixed rows follow the revised source date. A row
            // reduced to the immutable clue component retains its date.
            #expect(corrected.first?["occurred_at"] as Double? == date.timeIntervalSince1970 + expectedOffset)
            if quantity == 2 {
                #expect(corrected.first?["roll"] as Double? == 0)
                #expect(corrected.first?["chance"] as Double? == 1)
            }
            let after = try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM clue_scroll ORDER BY id") }
            #expect(after == scrolls)
        }
    }

    @Test("Corrupt or unrecoverable completed clue rewards refuse before seeding or rerolling",
          arguments: ["not-json", "[]", "[{\"itemID\":\"lamp_lesser\",\"quantity\":0}]",
                      "[{\"itemID\":\"lamp_lesser\",\"quantity\":2}]"])
    func corruptClueRewardRefuses(_ json: String) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, workoutID: "corrupt", base: 900, rolls: lampRolls)
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM session_drop_roll WHERE user_id = ?", arguments: [user.rawValue])
            try db.execute(sql: """
                INSERT INTO clue_scroll (user_id, source, source_ref, template, params_json, condition_text,
                    target, issued_at, completed_at, completed_workout_id, reward_json)
                VALUES (?, 'event', 'corrupt-prize', 'volume_on_skill', '{}', 'Fixture', 1, 0, 1, 'corrupt', ?)
                """, arguments: [user.rawValue, json])
        }
        let before = try await drops(database, "corrupt")
        await #expect(throws: SQLiteProjectedSessionDropError.invalidClueReward) {
            try await reconcile(database, "corrupt", base: 0)
        }
        #expect(try await drops(database, "corrupt") == before)
        #expect(try await rolls(database, workoutID: "corrupt", for: user).isEmpty)
    }

    @Test("A foreign workout ID cannot seed luck or mutate another user's rewards")
    func userScopeIsDefended() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, workoutID: "owned", base: 900, rolls: lampRolls)
        let before = try await drops(database, "owned")
        await #expect(throws: SQLiteProjectedSessionDropError.sourceNotOwned) {
            try await database.writer.write { db in
                try reconcileUnopenedSessionDrops(workoutID: "owned", baseWorkoutXP: 0, occurredAt: date, in: db, for: other)
            }
        }
        #expect(try await drops(database, "owned") == before)
        #expect(try await rolls(database, workoutID: "owned", for: other).isEmpty)
    }

    @Test("Invalid numeric inputs refuse, and later caller failure rolls back drops and seeded luck")
    func invalidInputAndRollback() async throws {
        struct Injected: Error {}
        let database = try IronroadDatabase.inMemory()
        try await seed(database, workoutID: "rollback", base: 900, rolls: lampRolls)
        let before = try await drops(database, "rollback")
        for base in [Double.nan, .infinity, -1] {
            await #expect(throws: SQLiteProjectedSessionDropError.invalidBaseXP) {
                try await reconcile(database, "rollback", base: base)
            }
        }
        await #expect(throws: SQLiteProjectedSessionDropError.invalidDate) {
            try await database.writer.write { db in
                try reconcileUnopenedSessionDrops(workoutID: "rollback", baseWorkoutXP: 0,
                    occurredAt: Date(timeIntervalSince1970: .infinity), in: db, for: user)
            }
        }
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM session_drop_roll WHERE user_id = ?", arguments: [user.rawValue])
        }
        await #expect(throws: Injected.self) {
            try await database.writer.write { db in
                try reconcileUnopenedSessionDrops(workoutID: "rollback", baseWorkoutXP: 0, occurredAt: date, in: db, for: user)
                throw Injected()
            }
        }
        #expect(try await drops(database, "rollback") == before)
        #expect(try await rolls(database, workoutID: "rollback", for: user).isEmpty)
    }

    private func seed(_ database: IronroadDatabase, workoutID: String, base: Double, rolls: [Double]?) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', ?)",
                           arguments: [user.rawValue, workoutID, date.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES (?, ?, 'Fixture', ?)",
                           arguments: [user.rawValue, workoutID, date.timeIntervalSince1970])
            if let rolls {
                try writeSessionDropRolls(rolls, workoutID: workoutID, to: db, for: user)
                try writeSessionDrops(SessionDropTable.default.roll(baseWorkoutXP: base, unitRolls: Array(rolls.prefix(8))),
                                      workoutID: workoutID, occurredAt: date, to: db, for: user)
            }
        }
    }

    private func reconcile(_ database: IronroadDatabase, _ workoutID: String, base: Double?, at correctedAt: Date? = nil) async throws {
        try await database.writer.write { db in
            try reconcileUnopenedSessionDrops(workoutID: workoutID, baseWorkoutXP: base, occurredAt: correctedAt ?? date, in: db, for: user)
        }
    }

    private func drops(_ database: IronroadDatabase, _ workoutID: String) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM session_drop WHERE user_id = ? AND workout_id = ? ORDER BY item_id",
                             arguments: [user.rawValue, workoutID])
        }
    }

    private func rolls(_ database: IronroadDatabase, workoutID: String, for user: UserID) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM session_drop_roll WHERE user_id = ? AND workout_id = ? ORDER BY entry_index",
                             arguments: [user.rawValue, workoutID])
        }
    }
}
