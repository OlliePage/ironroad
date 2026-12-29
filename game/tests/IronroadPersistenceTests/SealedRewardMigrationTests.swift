import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

/// `v55-outcome-sealed-reward` adds `game_event_reward`, the frozen reward
/// reference, and rebuilds `game_event_presentation` on the production
/// database so a stored presentation may be the loot headline. Every earlier
/// row must survive byte-for-byte, every v10 constraint must survive, and no
/// earlier outcome may gain a reward.
@Suite("Sealed reward migration (v55)")
struct SealedRewardMigrationTests {
    private static let before = "v49-visitor-arrival-push"
    private static let presentationColumns = [
        "user_id", "event_id", "content_version", "category", "category_identifier", "title", "body",
        "icon_token", "action_identifier", "action_title", "route"
    ]

    /// One stored headline of each shape production holds: both frozen
    /// catalogues, every key they render, both sources, both schema
    /// versions, a Kinetics suffix, a longest-allowed and a non-ASCII workout
    /// title, and a second account. Copy comes from the real catalogues.
    private struct Seed {
        let eventID: String
        let user: String
        let source: String
        let schemaVersion: Int
        let workoutTitle: String
        let presentation: WorkoutOutcomePresentationPayload
        let bodySuffix: String
    }

    private static func seeds() throws -> [Seed] {
        let chest = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: 374.10689745911264, totalXPBefore: 0,
                                             totalXPAfter: 374.10689745911264, levelBefore: 1, levelAfter: 4)
        let triceps = WorkoutOutcomeSkillAward(skill: .triceps, xpAwarded: 123.45527616150717, totalXPBefore: 0,
                                               totalXPAfter: 123.45527616150717, levelBefore: 1, levelAfter: 2)
        let steady = WorkoutOutcomeSkillAward(skill: .back, xpAwarded: 1_234.5, totalXPBefore: 102_000,
                                              totalXPAfter: 103_234.5, levelBefore: 50, levelAfter: 50)
        let longTitle = String(repeating: "Ä", count: 64)
        func present(_ title: String, _ xp: Double, _ awards: [WorkoutOutcomeSkillAward],
                     _ content: any WorkoutOutcomeContentProviding) throws -> WorkoutOutcomePresentationPayload {
            try WorkoutOutcomePresenter.make(
                facts: .init(workoutTitle: title, totalXP: xp, skillAwards: awards, reward: nil),
                preferences: .defaults, content: content
            ).presentation
        }
        let v1 = EnglishWorkoutOutcomeContentV1()
        let v2 = EnglishWorkoutOutcomeContentV2()
        return [
            Seed(eventID: "evt_10000000000000000000000000000001", user: "owner", source: "hevy", schemaVersion: 1,
                 workoutTitle: "Push day", presentation: try present("Push day", 497.5621736206198, [chest, triceps], v1),
                 bodySuffix: ""),
            Seed(eventID: "evt_10000000000000000000000000000002", user: "owner", source: "hevy", schemaVersion: 1,
                 workoutTitle: "Leg day", presentation: try present("Leg day", 1_234.5, [steady], v1), bodySuffix: ""),
            Seed(eventID: "evt_10000000000000000000000000000003", user: "owner", source: "hevy", schemaVersion: 1,
                 workoutTitle: "Mobility", presentation: try present("Mobility", 0, [], v1), bodySuffix: ""),
            Seed(eventID: "evt_10000000000000000000000000000004", user: "owner", source: "hevy", schemaVersion: 2,
                 workoutTitle: "Push day", presentation: try present("Push day", 374.10689745911264, [chest], v2),
                 bodySuffix: " Forged 3 Kinetics."),
            Seed(eventID: "evt_10000000000000000000000000000005", user: "owner", source: "hevy", schemaVersion: 2,
                 workoutTitle: longTitle, presentation: try present(longTitle, 1_234.5, [steady], v2),
                 bodySuffix: " Forged 0 Kinetics."),
            Seed(eventID: "evt_10000000000000000000000000000006", user: "owner", source: "healthKit", schemaVersion: 2,
                 workoutTitle: "Früh · Laufen", presentation: try present("Früh · Laufen", 88, [steady], v2),
                 bodySuffix: ""),
            Seed(eventID: "evt_10000000000000000000000000000007", user: "user-b", source: "hevy", schemaVersion: 2,
                 workoutTitle: "Pull day", presentation: try present("Pull day", 497.5621736206198, [chest, triceps], v2),
                 bodySuffix: "")
        ]
    }

    @Test("Every stored headline of every shape survives the rebuild byte-for-byte")
    func everyRowSurvivesByteForByte() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: Self.before)
        let seeds = try Self.seeds()
        try queue.write { db in
            for seed in seeds { try insert(seed, in: db) }
        }
        #expect(Set(seeds.map(\.presentation.category)) == [.workoutSummary, .levelUp])
        #expect(Set(seeds.map(\.presentation.contentVersion)) == [1, 2])

        let presentationBefore = try bytes(of: "game_event_presentation", columns: Self.presentationColumns, in: queue)
        let eventsBefore = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM game_event ORDER BY rowid") }
        let receiptsBefore = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM event_receipt ORDER BY rowid") }
        try IronroadDatabase.migrator.migrate(queue)
        let presentationAfter = try bytes(of: "game_event_presentation", columns: Self.presentationColumns, in: queue)
        let eventsAfter = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM game_event ORDER BY rowid") }
        let receiptsAfter = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM event_receipt ORDER BY rowid") }
        let rewards = try queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM game_event_reward") }
        let health = try queue.read { db in
            (try String.fetchOne(db, sql: "PRAGMA integrity_check"),
             try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").count,
             try Int.fetchOne(db, sql: "PRAGMA foreign_keys"))
        }

        #expect(presentationBefore.count == seeds.count)
        #expect(presentationAfter == presentationBefore)
        #expect(eventsAfter == eventsBefore)
        #expect(receiptsAfter == receiptsBefore)
        #expect(rewards == 0)
        #expect(health.0 == "ok")
        #expect(health.1 == 0)
        #expect(health.2 == 1)
    }

    @Test("The rebuilt table is v10's word for word apart from the three reward clauses")
    func onlyTheRewardClausesChange() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: Self.before)
        let old = try tableSQL("game_event_presentation", in: queue)
        try IronroadDatabase.migrator.migrate(queue)
        let new = try tableSQL("game_event_presentation", in: queue)
        let widened = old
            .replacingOccurrences(of: "CHECK (category IN ('workoutSummary', 'levelUp'))",
                                  with: "CHECK (category IN ('workoutSummary', 'levelUp', 'rewardReady'))")
            .replacingOccurrences(
                of: "AND category_identifier = 'IRONROAD_LEVEL_UP_V1') )",
                with: "AND category_identifier = 'IRONROAD_LEVEL_UP_V1') OR (category = 'rewardReady' AND category_identifier = 'IRONROAD_REWARD_READY_V1') )")
            .replacingOccurrences(
                of: "AND action_identifier = 'VIEW_LEVELS') )",
                with: "AND action_identifier = 'VIEW_LEVELS') OR (category = 'rewardReady' AND action_identifier = 'OPEN_LOOT') )")
        let triggers = try queue.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'trigger' AND tbl_name IN
                    ('game_event_presentation', 'game_event_reward') ORDER BY name
                """)
        }
        #expect(widened != old)
        #expect(new == widened)
        #expect(triggers == ["prevent_pending_game_event_presentation_insert", "prevent_pending_game_event_reward_insert"])
    }

    @Test("Every v10 constraint still refuses what it refused, and the loot headline is allowed")
    func constraintsSurvive() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue)
        let terminal = "evt_20000000000000000000000000000001"
        let pending = "evt_20000000000000000000000000000002"
        try queue.write { db in
            try insertEvent(terminal, user: "owner", source: "hevy", schemaVersion: 2, title: "New", state: "terminal", in: db)
            try insertEvent(pending, user: "owner", source: "hevy", schemaVersion: 2, title: "Pending", state: "pending", in: db)
        }
        let loot: [String: String] = [
            "event_id": terminal, "content_version": "3", "category": "rewardReady",
            "category_identifier": "IRONROAD_REWARD_READY_V1", "title": "Loot found",
            "body": "120 XP earned from New. A loot box is waiting.", "icon_token": "adventureLog",
            "action_identifier": "OPEN_LOOT", "action_title": "Open loot", "route": "workout_outcome"
        ]
        let refused: [(String, [String: String])] = [
            ("content version 0", ["content_version": "0"]),
            ("unknown category", ["category": "decayWarning", "category_identifier": "IRONROAD_DECAY_WARNING_V1",
                                  "action_identifier": "VIEW_SKILL"]),
            ("mismatched identifier", ["category_identifier": "IRONROAD_LEVEL_UP_V1"]),
            ("mismatched action", ["action_identifier": "VIEW_WORKOUT"]),
            ("control character", ["title": "Loot\nfound"]),
            ("title too long", ["title": String(repeating: "x", count: 129)]),
            ("body too long", ["body": String(repeating: "x", count: 513)]),
            ("empty action title", ["action_title": ""]),
            ("unknown icon", ["icon_token": "fitness"]),
            ("unknown route", ["route": "inbox"]),
            ("unknown event", ["event_id": "evt_20000000000000000000000000000009"]),
            ("pending event", ["event_id": pending])
        ]
        for (reason, change) in refused {
            let row = loot.merging(change) { _, new in new }
            #expect(throws: (any Error).self, "\(reason) was accepted") {
                try queue.write { try insertPresentation(row, in: $0) }
            }
        }
        try queue.write { try insertPresentation(loot, in: $0) }
        #expect(throws: (any Error).self, "a second headline for one event was accepted") {
            try queue.write { try insertPresentation(loot, in: $0) }
        }
        for clueCasket in [2, -1] {
            #expect(throws: (any Error).self, "clue_casket \(clueCasket) was accepted") {
                try queue.write { try insertReward(terminal, clueCasket: clueCasket, in: $0) }
            }
        }
        #expect(throws: (any Error).self, "a reward for a pending event was accepted") {
            try queue.write { try insertReward(pending, clueCasket: 0, in: $0) }
        }
        try queue.write { try insertReward(terminal, clueCasket: 1, in: $0) }
    }

    @Test("v55's SQL uses none of the constructs the container's older SQLite rejects")
    func portableSQL() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources/IronroadPersistence/SealedRewardOutcomeMigration.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        // Only the SQL literals: the prose explains the hazard by name.
        let literals = source.components(separatedBy: "\"\"\"").enumerated()
            .filter { $0.offset % 2 == 1 }.map { $0.element.uppercased() }
        #expect(literals.contains { $0.contains("CREATE TABLE GAME_EVENT_REWARD") })
        // `MigrationPortabilityTests` reads only Database.swift, so this file's
        // SQL is guarded here: constraints live in CREATE TABLE, never on an
        // added column, and nothing newer than production's SQLite 3.37.
        for construct in ["ADD COLUMN", "DROP COLUMN", "RENAME COLUMN", "RETURNING", ") STRICT", "GENERATED ALWAYS"] {
            #expect(!literals.contains { $0.contains(construct) }, "\(construct) in the v55 migration")
        }
    }

    // MARK: - Fixtures

    private func insert(_ seed: Seed, in db: Database) throws {
        try insertEvent(seed.eventID, user: seed.user, source: seed.source, schemaVersion: seed.schemaVersion,
                        title: seed.workoutTitle, state: "terminal", in: db)
        let presentation = seed.presentation
        try insertPresentation([
            "user_id": seed.user, "event_id": seed.eventID, "content_version": String(presentation.contentVersion),
            "category": presentation.category.rawValue, "category_identifier": presentation.categoryIdentifier.rawValue,
            "title": presentation.title, "body": presentation.body + seed.bodySuffix,
            "icon_token": presentation.iconToken.rawValue, "action_identifier": presentation.actionIdentifier.rawValue,
            "action_title": presentation.actionTitle, "route": presentation.route.rawValue
        ], in: db)
        try db.execute(sql: "INSERT INTO event_receipt (user_id, event_id, created_at, seen_at) VALUES (?, ?, 100, ?)",
                       arguments: [seed.user, seed.eventID, seed.schemaVersion == 1 ? 250.0 : nil])
    }

    private func insertEvent(_ eventID: String, user: String, source: String, schemaVersion: Int, title: String,
                             state: String, in db: Database) throws {
        let workoutID = "w-\(eventID.suffix(4))"
        try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 100, ?)",
                       arguments: [workoutID, user])
        try db.execute(sql: "INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id) VALUES (?, ?, 0, 100, ?)",
                       arguments: [workoutID, title, user])
        let terminal = state == "terminal"
        try db.execute(sql: """
            INSERT INTO game_event (
                user_id, event_id, schema_version, source, source_workout_id, workout_id,
                workout_title, occurred_at, created_at, state, finalized_at, energy_status,
                energy_tier, multiplier_numerator, multiplier_denominator, total_xp,
                total_level_before, total_level_after
            ) VALUES (?, ?, ?, ?, ?, ?, ?, 100, 100, ?, ?, ?, NULL, ?, ?, ?, ?, ?)
            """, arguments: [
                user, eventID, schemaVersion, source, workoutID, workoutID, title, state,
                terminal ? 100.5 : nil, terminal ? "neutralUnavailable" : nil,
                terminal ? 1 : nil, terminal ? 1 : nil, terminal ? 497.5621736206198 : nil,
                terminal ? 15 : nil, terminal ? 19 : nil
            ])
    }

    /// Every value is bound as text except `content_version`, which is bound
    /// as the integer production stores.
    private func insertPresentation(_ values: [String: String], in db: Database) throws {
        let columns = Self.presentationColumns
        let arguments: [(any DatabaseValueConvertible)?] = columns.map { column in
            let value = column == "user_id" ? (values[column] ?? "owner") : values[column]
            if column == "content_version" { return value.flatMap(Int.init) }
            return value
        }
        try db.execute(
            sql: "INSERT INTO game_event_presentation (\(columns.joined(separator: ", "))) VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))",
            arguments: StatementArguments(arguments)
        )
    }

    private func insertReward(_ eventID: String, clueCasket: Int, in db: Database) throws {
        try db.execute(sql: """
            INSERT INTO game_event_reward (user_id, event_id, drop_id, clue_casket)
            VALUES ('owner', ?, 'w-drop', ?)
            """, arguments: [eventID, clueCasket])
    }

    /// Storage class and exact bytes of every column, so a value that changed
    /// type (an integer copied as a real, text re-encoded) cannot compare
    /// equal.
    private func bytes(of table: String, columns: [String], in queue: DatabaseQueue) throws -> [[String]] {
        let select = (["rowid"] + columns).map { "typeof(\($0)) || ':' || hex(\($0))" }.joined(separator: ", ")
        return try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT \(select) FROM \(table) ORDER BY rowid").map { row in
                (0..<row.count).map { row[$0] as String }
            }
        }
    }

    /// The table's SQL with whitespace collapsed and the quotes SQLite adds
    /// to a renamed table's name removed, so only meaning is compared.
    private func tableSQL(_ table: String, in queue: DatabaseQueue) throws -> String {
        let sql = try queue.read { db in
            try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
                                arguments: [table]) ?? ""
        }
        return sql.replacingOccurrences(of: "\"\(table)\"", with: table)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
