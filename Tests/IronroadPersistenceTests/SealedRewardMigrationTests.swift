import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

/// `v53-outcome-sealed-reward` adds `game_event_reward`, the frozen reward
/// reference, and rebuilds `game_event_presentation` so a stored presentation
/// may be the loot headline. Every earlier row must survive untouched and keep
/// reading as an outcome with no reward.
@Suite("Sealed reward migration (v53)")
struct SealedRewardMigrationTests {
    private static let oldEvent = "evt_0123456789abcdef0123456789abcdef"
    private static let newEvent = "evt_fedcba9876543210fedcba9876543210"
    private static let pendingEvent = "evt_00000000000000000000000000000001"

    @Test("An earlier outcome survives with its copy intact and no reward reference")
    func earlierOutcomeSurvives() throws {
        let queue = try databaseBeforeSealedRewards()
        let before = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM game_event_presentation") }
        let events = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM game_event") }
        try IronroadDatabase.migrator.migrate(queue)
        let after = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM game_event_presentation") }
        let eventsAfter = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM game_event") }
        let rewards = try queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM game_event_reward") }
        #expect(after == before)
        #expect(eventsAfter == events)
        #expect(rewards == 0)
    }

    @Test("The rebuilt table accepts the loot headline and still refuses a mismatched action")
    func lootHeadlineAllowed() throws {
        let queue = try databaseBeforeSealedRewards()
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            try insertEvent(Self.newEvent, workoutID: "w-new", state: "terminal", in: db)
            #expect(throws: (any Error).self) {
                try insertPresentation(Self.newEvent, category: "rewardReady",
                    identifier: "IRONROAD_REWARD_READY_V1", action: "VIEW_WORKOUT", in: db)
            }
            try insertPresentation(Self.newEvent, category: "rewardReady",
                identifier: "IRONROAD_REWARD_READY_V1", action: "OPEN_LOOT", in: db)
            #expect(throws: (any Error).self) {
                try insertReward(Self.newEvent, clueCasket: 2, in: db)
            }
            try insertReward(Self.newEvent, clueCasket: 1, in: db)
        }
    }

    @Test("Neither copy nor a reward can be stored for a pending event")
    func pendingGuardSurvives() throws {
        let queue = try databaseBeforeSealedRewards()
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            try insertEvent(Self.pendingEvent, workoutID: "w-pending", state: "pending", in: db)
            #expect(throws: (any Error).self) {
                try insertPresentation(Self.pendingEvent, category: "workoutSummary",
                    identifier: "IRONROAD_WORKOUT_SUMMARY_V1", action: "VIEW_WORKOUT", in: db)
            }
            #expect(throws: (any Error).self) {
                try insertReward(Self.pendingEvent, clueCasket: 0, in: db)
            }
        }
    }

    // MARK: - Fixtures

    private func databaseBeforeSealedRewards() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v49-visitor-arrival-push")
        try queue.write { db in
            try insertEvent(Self.oldEvent, workoutID: "w-old", state: "terminal", in: db)
            try insertPresentation(Self.oldEvent, category: "workoutSummary",
                identifier: "IRONROAD_WORKOUT_SUMMARY_V1", action: "VIEW_WORKOUT", in: db)
        }
        return queue
    }

    private func insertEvent(_ eventID: String, workoutID: String, state: String, in db: Database) throws {
        try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 100, 'owner')",
                       arguments: [workoutID])
        try db.execute(sql: """
            INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id)
            VALUES (?, 'Old workout', 0, 100, 'owner')
            """, arguments: [workoutID])
        let terminal = state == "terminal"
        try db.execute(sql: """
            INSERT INTO game_event (
                user_id, event_id, schema_version, source, source_workout_id, workout_id,
                workout_title, occurred_at, created_at, state, finalized_at, energy_status,
                energy_tier, multiplier_numerator, multiplier_denominator, total_xp,
                total_level_before, total_level_after
            ) VALUES ('owner', ?, 2, 'hevy', ?, ?, 'Old workout', 100, 100, ?, ?, ?, NULL, ?, ?, ?, ?, ?)
            """, arguments: [
                eventID, workoutID, workoutID, state,
                terminal ? 100.0 : nil, terminal ? "neutralUnavailable" : nil,
                terminal ? 1 : nil, terminal ? 1 : nil, terminal ? 10.0 : nil,
                terminal ? 15 : nil, terminal ? 15 : nil
            ])
    }

    private func insertReward(_ eventID: String, clueCasket: Int, in db: Database) throws {
        try db.execute(sql: """
            INSERT INTO game_event_reward (user_id, event_id, drop_id, clue_casket)
            VALUES ('owner', ?, 'w-new', ?)
            """, arguments: [eventID, clueCasket])
    }

    private func insertPresentation(
        _ eventID: String, category: String, identifier: String, action: String, in db: Database
    ) throws {
        try db.execute(sql: """
            INSERT INTO game_event_presentation (
                user_id, event_id, content_version, category, category_identifier, title, body,
                icon_token, action_identifier, action_title, route
            ) VALUES ('owner', ?, 2, ?, ?, 'Scored', '10 XP earned from Old workout.', 'adventureLog', ?,
                      'View the log', 'workout_outcome')
            """, arguments: [eventID, category, identifier, action])
    }
}
