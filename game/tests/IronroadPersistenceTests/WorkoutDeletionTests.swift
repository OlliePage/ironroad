import Foundation
import GRDB
import IronroadServer
import Testing

@testable import IronroadCore
@testable import IronroadPersistence

/// `pl-delete-one-workout`: one workout, deleted from the history that
/// `PlayerDataDeletionTests` made for its two players.
@Suite("Deleting one workout")
struct WorkoutDeletionTests {
    private typealias Fixture = AccountDataFixture
    private typealias Shared = PlayerDataDeletionTests

    private static let now = Shared.now
    private let shared = PlayerDataDeletionTests()

    /// One of each sort that the Log lists.
    enum Sort: String, CaseIterable {
        case lift, run, sitting, hevys

        func id(of user: UserID) -> String {
            switch self {
            case .lift: LoggedWorkouts.workoutID(for: Shared.uuid(21, of: user))
            case .run: ActivityAwards.activityID(foundingRecordID: ActivityAwards.healthRecordID(workoutUUID: Shared.uuid(20, of: user)))
            case .sitting: "derived-\(Shared.uuid(22, of: user))"
            case .hevys: "latest-\(user)"
            }
        }

        /// Its id, with those of what it was made of.
        func names(of user: UserID) -> [String] {
            switch self {
            case .lift, .sitting: [id(of: user)]
            case .run: [id(of: user), ActivityAwards.healthRecordID(workoutUUID: Shared.uuid(20, of: user)), Shared.uuid(20, of: user)]
            // Its third exercise is a rowing machine, which is an activity of its own.
            case .hevys: [id(of: user), "hevy-\(id(of: user))-2", "activity-hevy-\(id(of: user))-2"]
            }
        }

        var copies: [WorkoutDeletionPayload.Copy] {
            switch self {
            case .lift: []
            case .run, .sitting: [.health]
            case .hevys: [.hevy]
            }
        }
    }

    // MARK: Reading

    private func xp(_ set: SQLiteStoreSet, _ user: UserID) async throws -> Double {
        try await set.skillXP.totals(for: user).reduce(0) { $0 + $1.total }
    }

    /// Everything it has forged, and what one workout has.
    private func units(_ database: IronroadDatabase, _ user: UserID) async throws -> Int64 {
        try await database.writer.read { try bankedKineticsUnits(in: $0, for: user) }
    }

    private func units(of id: String, _ database: IronroadDatabase) async throws -> Int64 {
        try await database.writer.read {
            try Int64.fetchOne($0, sql: "SELECT current_units FROM kinetics_forge WHERE workout_id = ?", arguments: [id]) ?? 0
        }
    }

    private func balance(_ database: IronroadDatabase, _ user: UserID) async throws -> Int64 {
        try await database.writer.read { try kineticsBalanceThousandths(in: $0, for: user) }
    }

    private func replay(_ set: SQLiteStoreSet, _ user: UserID) async throws {
        _ = try await set.projection.replay(fromDate: nil, reason: .devReplay, now: Self.now, for: user)
    }

    @discardableResult
    private func delete(_ id: String, _ set: SQLiteStoreSet, _ user: UserID) async throws -> WorkoutDeletionPayload {
        let asked = try await set.playerData.previewWorkout(id, at: Self.now, for: user)
        return try await set.playerData.deleteWorkout(id, stamp: asked.stamp, at: Self.now, for: user)
    }

    /// The tables with a column that holds one of these ids.
    private func tables(naming names: [String], of user: UserID, _ database: IronroadDatabase) async throws -> Set<String> {
        try await database.writer.read { db in
            var found: Set<String> = []
            for table in try AccountTableManifest.tablesWithUser(in: db) {
                for column in try db.columns(in: table).map(\.name) where DeletedSessions.columns.contains(column) {
                    for name in names {
                        let isNamed = try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM \(table) WHERE user_id = ? AND \(column) = ?)",
                                                        arguments: [user.rawValue, name]) ?? false
                        if isNamed { found.insert(table) }
                    }
                }
            }
            return found
        }
    }

    // MARK: Every sort, both players

    @Test("It says exactly what goes, takes that and no more, and leaves the other player alone", arguments: Sort.allCases, Fixture.users)
    func oneOfEach(sort: Sort, user: UserID) async throws {
        try await shared.played { database, set in
            let store = set.playerData, other = Shared.other(than: user), id = sort.id(of: user)
            let (everything, schema) = (try Fixture.contents(database), try Fixture.schema(database))
            let others = try Fixture.rows(of: other, in: database), bankedBefore = try await units(database, user)
            #expect(try await tables(naming: sort.names(of: user), of: user, database).contains("xp_event"))

            let asked = try await store.previewWorkout(id, at: Self.now, for: user)
            #expect(asked.workoutID == id && asked.xpAfter < asked.xpBefore)
            // Hevy's were scored before the fixture switched Kinetics on for any day.
            #expect(asked.forgedThousandths > 0 || sort == .hevys)
            #expect(asked.copies == sort.copies)
            #expect(try Fixture.differences(everything, Fixture.contents(database)) == [], "asking changes nothing")
            await #expect(throws: PlayerDataRefusal.nothingThere, "it is not the other player's") {
                try await store.previewWorkout(id, at: Self.now, for: other)
            }

            let deleted = try await store.deleteWorkout(id, stamp: asked.stamp, at: Self.now, for: user)
            #expect(deleted == asked)
            #expect(try Fixture.differences(others, Fixture.rows(of: other, in: database)) == [])
            let after = try Fixture.contents(database)
            for table in AccountTableManifest.tables where table.holding != .account && table.name != "sqlite_sequence" {
                #expect(after[table.name] == everything[table.name], "\(table.name)")
            }
            #expect(try Fixture.schema(database) == schema, "the triggers are back")
            #expect(try await database.writer.read { try $0.foreignKeyViolations().next() == nil })
            // What is left of it is that it was there, that it is gone, and what it cost.
            let left = try await tables(naming: sort.names(of: user), of: user, database)
            #expect(left.subtracting(DeletedSessions.leftByOne).subtracting(DeletedSessions.blanked.map(\.table)) == [])
            // What the two lifts were called is nowhere in what is left of this player's.
            let still = try Fixture.rows(of: user, in: database).values.joined()
            #expect(!still.contains { $0.contains("Logged here") } == (sort == .lift))
            #expect(!still.contains { $0.contains("Workout latest-\(user)") } == (sort == .hevys))

            // Worked out from the start, it comes to the same.
            let total = try await xp(set, user), banked = try await units(database, user)
            #expect(abs(total - deleted.xpAfter) < 1)
            #expect(banked < bankedBefore || sort == .hevys)
            try await replay(set, user)
            #expect(try await abs(xp(set, user) - total) < 1e-6)
            #expect(try await units(database, user) == banked)

            // The answer was lost, and the phone asks for it once more.
            let settled = try Fixture.contents(database)
            await #expect(throws: PlayerDataRefusal.nothingThere) {
                try await store.deleteWorkout(id, stamp: asked.stamp, at: Self.now, for: user)
            }
            #expect(try Fixture.differences(settled, Fixture.contents(database)) == [])
        }
    }

    @Test("Two deleted one after the other leave no draw behind, nor does working it all out again")
    func twoInTurn() async throws {
        try await shared.played { database, set in
            let user = Fixture.friend, ids = [Sort.lift, .hevys].map { $0.id(of: user) }
            for id in ids { try await delete(id, set, user) }
            try await replay(set, user)
            let left = try await database.writer.read { db in
                try DeletedSessions.ofItsWinnings.filter { table, column in
                    try ids.contains {
                        try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM \(table) WHERE user_id = ? AND \(column) = ?)",
                                          arguments: [user.rawValue, $0]) ?? false
                    }
                }.map(\.table)
            }
            #expect(left == [])
        }
    }

    @Test("Nothing goes when something has changed since the question")
    func changedSinceAsked() async throws {
        try await shared.played { database, set in
            let user = Fixture.friend, id = Sort.lift.id(of: user)
            let asked = try await set.playerData.previewWorkout(id, at: Self.now, for: user)
            try await Fixture.recordRun(Shared.uuid(30, of: user), startedAt: Fixture.day(6), for: user, in: database)
            let everything = try Fixture.contents(database)
            await #expect(throws: PlayerDataRefusal.changedSinceAsked) {
                try await set.playerData.deleteWorkout(id, stamp: asked.stamp, at: Self.now, for: user)
            }
            #expect(try Fixture.differences(everything, Fixture.contents(database)) == [])
        }
    }

    // MARK: What it won

    /// So many of each from the workout's chest, which is open, and so many still in the bag.
    private static func open(_ loot: [(item: ItemID, won: Int, held: Int)], wonBy id: String, in db: Database, for user: UserID) throws {
        try db.execute(sql: "DELETE FROM session_drop WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
        for (item, won, held) in loot {
            try db.execute(sql: """
                INSERT INTO session_drop (user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at)
                VALUES (?, ?, ?, ?, 0, 1, ?, ?)
                """, arguments: [user.rawValue, id, item.rawValue, won, Fixture.day(4).timeIntervalSince1970, Fixture.day(5).timeIntervalSince1970])
            let there = try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                                         arguments: [user.rawValue, item.rawValue]) ?? 0
            try bagAdjust(db, item: item, by: held - there, at: now, for: user)
        }
    }

    @Test("Opened loot goes, worn or not, and what is no longer there is charged, below nothing if it comes to that")
    func openedLoot() async throws {
        try await shared.played { database, set in
            let user = Fixture.friend, id = Sort.lift.id(of: user)
            try await database.writer.write { db in
                // The shop has no price for a lamp, so a rubbed one costs nothing.
                try Self.open([("bread", 3, 1), ("leather_hood", 1, 1), ("lamp_lesser", 1, 0)], wonBy: id, in: db, for: user)
                try db.execute(sql: "UPDATE bag_item SET worn_slot = NULL WHERE user_id = ? AND worn_slot = 'head'", arguments: [user.rawValue])
                try db.execute(sql: "UPDATE bag_item SET worn_slot = 'head' WHERE user_id = ? AND item_id = 'leather_hood'",
                               arguments: [user.rawValue])
                // A tenth of a Kinetic is left in the purse.
                let spent = try 100 - kineticsBalanceThousandths(in: db, for: user)
                try recordKinetics(KineticsLedgerEntry(kind: .buy, itemID: "stew", quantity: 1, thousandths: spent), transactionID: "spent",
                                   at: Self.now, in: db, for: user)
            }

            let deleted = try await delete(id, set, user)
            #expect(deleted.items == [.init(itemID: "bread", quantity: 1), .init(itemID: "leather_hood", quantity: 1)])
            #expect(deleted.charges == [.init(itemID: "bread", quantity: 2, thousandths: 500)])
            #expect(deleted.balanceThousandths == 100 - deleted.forgedThousandths - 500)
            let wallet = try await set.kinetics.wallet(for: user)
            #expect(wallet.balance == 0 && wallet.shortThousandths == -deleted.balanceThousandths && wallet.standing < 0)
            let left = try await database.writer.read { db in
                try Int.fetchOne(db, sql: """
                    SELECT COUNT(*) FROM bag_item WHERE user_id = ? AND item_id IN ('bread', 'leather_hood') AND (quantity > 0 OR worn_slot IS NOT NULL)
                    """, arguments: [user.rawValue])
            }
            #expect(left == 0)
        }
    }

    @Test("Its pet leaves, a clue scroll it solved is open again with its prize gone, and one it found is lost", arguments: [true, false])
    func petAndScrolls(prizeIsInItsChest: Bool) async throws {
        try await shared.played { database, set in
            let user = UserID.owner, id = Sort.lift.id(of: user)
            let skill = try await database.writer.write { db in
                let taken = try String.fetchAll(db, sql: "SELECT skill FROM skill_pet WHERE user_id = ?", arguments: [user.rawValue])
                let skill = try #require(Skill.allCases.map(\.rawValue).first { !taken.contains($0) })
                try db.execute(sql: """
                    INSERT INTO skill_pet (user_id, skill, source_workout_id, peak_earned_xp_before, peak_earned_xp_after, roll, chance, acquired_at)
                    VALUES (?, ?, ?, 0, 1, 0, 1, ?)
                    """, arguments: [user.rawValue, skill, id, Fixture.day(4).timeIntervalSince1970])
                try db.execute(sql: "DELETE FROM clue_scroll WHERE user_id = ? AND (completed_workout_id = ? OR source_ref = ?)",
                               arguments: [user.rawValue, id, id])
                let sittings = String(decoding: try APIJSONCoding.encode(ClueScrollParameters(target: 1)), as: UTF8.self)
                for (source, solvedBy) in [("another", id), (id, nil)] as [(String, String?)] {
                    try db.execute(sql: """
                        INSERT INTO clue_scroll (user_id, source, source_ref, template, params_json, condition_text, target, issued_at,
                            completed_at, completed_workout_id, reward_json)
                        VALUES (?, 'session', ?, 'sessions_since_issue', ?, 'Log 1 sittings', 1, ?, ?, ?, ?)
                        """, arguments: [user.rawValue, source, sittings, Fixture.day(3).timeIntervalSince1970,
                                         solvedBy.map { _ in Fixture.day(4).timeIntervalSince1970 }, solvedBy,
                                         #"[{"itemID":"bread","quantity":1}]"#])
                }
                try db.execute(sql: "DELETE FROM session_drop WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
                if prizeIsInItsChest {
                    try db.execute(sql: """
                        INSERT INTO session_drop (user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at)
                        VALUES (?, ?, 'bread', 1, 0, 1, ?, NULL)
                        """, arguments: [user.rawValue, id, Fixture.day(4).timeIntervalSince1970])
                }
                return skill
            }

            let deleted = try await delete(id, set, user)
            #expect(deleted.pets == [skill] && deleted.scrollsReopened == 1 && deleted.scrollsLost == 1)
            #expect(deleted.items == [] && deleted.charges == [], "the prize was in a chest that was never opened")
            #expect(try await !shared.ids("skill_pet", "skill", of: user, in: database).contains(skill))
            #expect(try await !shared.ids("session_drop", "workout_id", of: user, in: database).contains(id))
            let scrolls = try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT source_ref, completed_at FROM clue_scroll WHERE user_id = ? AND source_ref IN ('another', ?)",
                                 arguments: [user.rawValue, id]).map { "\($0["source_ref"] as String) \(($0["completed_at"] as Double?) == nil)" }
            }
            #expect(scrolls == ["another true"])
        }
    }

    @Test("Loot that a fight counts on is not taken from under it, and nothing is")
    func whileFighting() async throws {
        try await shared.played { database, set in
            let user = UserID.owner, id = Sort.lift.id(of: user)
            try await database.writer.write { try Self.open([("bread", 1, 1)], wonBy: id, in: $0, for: user) }
            let asked = try await set.playerData.previewWorkout(id, at: Self.now, for: user)
            let fights = SQLiteFightStore(database: database, equipment: set.equipment)
            guard case .opened = try await fights.open(speciesID: "reeve", levelsBySkill: SQLiteFightStoreTests.uniform(1), seed: 8,
                                                       at: Self.now, for: user) else { Issue.record("There is no fight"); return }
            let everything = try Fixture.contents(database)
            await #expect(throws: PlayerDataRefusal.fightIsOpen) { try await set.playerData.previewWorkout(id, at: Self.now, for: user) }
            await #expect(throws: PlayerDataRefusal.fightIsOpen) {
                try await set.playerData.deleteWorkout(id, stamp: asked.stamp, at: Self.now, for: user)
            }
            #expect(try Fixture.differences(everything, Fixture.contents(database)) == [])
        }
    }

    // MARK: Again

    @Test("Recorded, deleted and done again, it leaves nothing", arguments: [ActivityType.running, .cycling, .rowing])
    func doneAgain(activity: ActivityType) async throws {
        try await shared.played { database, set in
            let user = UserID.owner, xpBefore = try await xp(set, user)
            let unitsBefore = try await units(database, user), balanceBefore = try await balance(database, user)
            for n in 0..<3 {
                let uuid = Shared.uuid(50 + n, of: user)
                _ = try await shared.send(activity, uuid, endedAt: Fixture.day(20 + Double(n)), isRecordedHere: true, for: user, in: database)
                #expect(try await units(database, user) > unitsBefore)
                try await delete(ActivityAwards.activityID(foundingRecordID: ActivityAwards.healthRecordID(workoutUUID: uuid)), set, user)
                #expect(try await units(database, user) == unitsBefore)
                #expect(try await balance(database, user) == balanceBefore)
                #expect(try await abs(xp(set, user) - xpBefore) < 1e-6)
            }
        }
    }

    @Test("A phone that sends it once more, under its own id or another's, is told it is done with and paid nothing", arguments: Fixture.users)
    func sentAgain(user: UserID) async throws {
        try await shared.played { database, set in
            for sort in [Sort.run, .sitting] { try await delete(sort.id(of: user), set, user) }
            let xpLeft = try await xp(set, user), unitsLeft = try await units(database, user)
            let records = try await shared.ids("activity_record", "record_id", of: user, in: database)
            let run = Shared.uuid(20, of: user), copy = Shared.uuid(60, of: user), end = Fixture.day(2).addingTimeInterval(1_800)
            for (uuid, isRecordedHere) in [(run, true), (run, nil), (copy, false), (copy, true)] as [(String, Bool?)] {
                let receipt = try await shared.send(.running, uuid, endedAt: end, at: Self.now, isRecordedHere: isRecordedHere, for: user, in: database)
                #expect(receipt.duplicate, "\(uuid) \(String(describing: isRecordedHere))")
            }
            for id in [22, 32] {
                guard case .duplicate(_, let paid) = try await Shared.sit(for: user, in: database, id: id) else {
                    Issue.record("\(id) must not be paid again")
                    return
                }
                #expect(paid == 0)
            }
            let outings = [run, copy].map { Shared.outing(.running, $0, endedAt: end) }
            _ = try await set.diaries.recordOutings(DiaryOutingSubmission(outings: outings), at: Self.now, for: user)
            #expect(try await shared.ids("diary_outing", "outing_id", of: user, in: database).isDisjoint(with: [run, copy]))
            #expect(try await shared.ids("activity_record", "record_id", of: user, in: database) == records)
            #expect(try await xp(set, user) == xpLeft)
            #expect(try await units(database, user) == unitsLeft)
        }
    }

    // MARK: Those deleted before

    /// What to do about these is Ollie's to say. Until then nothing takes it.
    @Test("What an older version left of a workout it deleted is still there after a replay and another deletion")
    func deletedByAnOlderVersion() async throws {
        try await shared.played { database, set in
            let user = UserID.owner, run = Sort.run.id(of: user), had = try await units(of: run, database)
            #expect(had > 0)
            #expect(try await set.workoutHistory.removeWorkout(id: run, for: user))
            #expect(try await units(of: run, database) == 0, "this version gives them back")
            // The older one did not.
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE kinetics_forge SET current_units = ? WHERE user_id = ? AND workout_id = ?",
                               arguments: [had, user.rawValue, run])
            }
            let xpLeft = try await xp(set, user), unitsLeft = try await units(database, user)

            try await replay(set, user)
            try await database.writer.write { try reconcileKinetics(in: $0, for: user) }
            #expect(try await units(database, user) == unitsLeft)
            #expect(try await abs(xp(set, user) - xpLeft) < 1e-6)

            let lift = Sort.lift.id(of: user), lifts = try await units(of: lift, database)
            try await delete(lift, set, user)
            #expect(try await units(of: run, database) == had)
            #expect(try await units(database, user) == unitsLeft - lifts, "only the lift's went")
            let hidden = try await set.playerData.hiddenWorkouts(at: Self.now, for: user)
            _ = try await set.playerData.deleteHiddenWorkouts(stamp: hidden.stamp, at: Self.now, for: user)
            #expect(try await units(of: run, database) == had)
        }
    }

    @Test("The hidden ones are counted, go only when the player says so, and take nothing with them")
    func hiddenOnes() async throws {
        try await shared.played { database, set in
            let user = UserID.owner, store = set.playerData
            #expect(try await store.hiddenWorkouts(at: Self.now, for: user).count == 1, "one that was deleted in Hevy")
            for sort in [Sort.run, .lift, .hevys] { #expect(try await set.workoutHistory.removeWorkout(id: sort.id(of: user), for: user)) }
            let asked = try await store.hiddenWorkouts(at: Self.now, for: user)
            #expect(asked.count == 4 && asked.firstAt == Fixture.day(-10) && asked.lastAt == Fixture.day(4))

            try await delete(Sort.sitting.id(of: user), set, user)
            try await replay(set, user)
            #expect(try await store.hiddenWorkouts(at: Self.now, for: user) == asked, "nothing else removes them")
            await #expect(throws: PlayerDataRefusal.changedSinceAsked) {
                try await store.deleteHiddenWorkouts(stamp: "another", at: Self.now, for: user)
            }

            let others = try Fixture.rows(of: Fixture.friend, in: database), before = try Fixture.rows(of: user, in: database)
            #expect(try await store.deleteHiddenWorkouts(stamp: asked.stamp, at: Self.now, for: user) == asked)
            #expect(try Fixture.differences(others, Fixture.rows(of: Fixture.friend, in: database)) == [])
            let after = try Fixture.rows(of: user, in: database)
            for table in ["xp_event", "kinetics_forge", "kinetics_ledger", "bag_item", "session_drop", "equipment_drop", "skill_pet"] {
                #expect(after[table] == before[table], "\(table)")
            }
            for name in ["Logged here", "Workout custom-\(user)", "Workout latest-\(user)"] {
                #expect(!after.values.joined().contains { $0.contains(name) }, "\(name)")
            }
            await #expect(throws: PlayerDataRefusal.nothingThere) { try await store.hiddenWorkouts(at: Self.now, for: user) }

            // And they stay out, as they did while they were only hidden.
            let xpLeft = try await xp(set, user)
            let receipt = try await shared.send(.running, Shared.uuid(20, of: user), endedAt: Fixture.day(2).addingTimeInterval(1_800), at: Self.now,
                                                isRecordedHere: true, for: user, in: database)
            #expect(receipt.duplicate)
            try await replay(set, user)
            #expect(try await abs(xp(set, user) - xpLeft) < 1e-6)
        }
    }

    /// The rowing machine of a hidden workout stands in the Log by itself, and is
    /// paid at the Energy that workout was done on.
    @Test("Cardio that outlives its workout keeps its XP when that goes, and takes the last of its Energy with it", arguments: Fixture.users)
    func cardioThatOutlivesItsWorkout(user: UserID) async throws {
        try await shared.played { database, set in
            let store = set.playerData, workout = Sort.hevys.id(of: user), row = "activity-hevy-\(workout)-2"
            func energy() async throws -> String? {
                try await database.writer.read { db in
                    try Row.fetchOne(db, sql: """
                        SELECT status, pre_workout_balance, multiplier_numerator, multiplier_denominator
                        FROM recovery_energy_xp_outcome WHERE user_id = ? AND workout_id = ?
                        """, arguments: [user.rawValue, workout]).map {
                        let (status, balance) = ($0["status"] as String, $0["pre_workout_balance"] as Int?)
                        return "\(status) \(balance ?? -1) \($0["multiplier_numerator"] as Int)/\($0["multiplier_denominator"] as Int)"
                    }
                }
            }
            #expect(try await set.workoutHistory.removeWorkout(id: workout, for: user))
            let xpBefore = try await xp(set, user), energyBefore = try #require(try await energy())
            #expect(energyBefore.hasPrefix("applied 7 ") && !energyBefore.hasSuffix(" 1/1"), "it was done on next to none")

            let hidden = try await store.hiddenWorkouts(at: Self.now, for: user)
            _ = try await store.deleteHiddenWorkouts(stamp: hidden.stamp, at: Self.now, for: user)
            #expect(try await energy() == energyBefore)
            try await replay(set, user)
            #expect(try await abs(xp(set, user) - xpBefore) < 1e-6)

            let deleted = try await delete(row, set, user)
            #expect(deleted.xpAfter < deleted.xpBefore)
            #expect(try await energy() == "neutralUnavailable -1 1/1")
        }
    }

    // MARK: The lists

    @Test("Each table that a deletion leaves alone goes with one workout, goes in part or stays, and is on one list only")
    func everyTableLeftIsOnOneList() {
        let lists = [Set(DeletedSessions.ofItsWinnings.map(\.table)), DeletedSessions.takenWithOne, DeletedSessions.leftByOne]
        #expect(lists.reduce(into: Set<String>()) { $0.formUnion($1) } == Set(DeletedSessions.left.keys))
        #expect(lists.reduce(0) { $0 + $1.count } == DeletedSessions.left.count)
    }
}
