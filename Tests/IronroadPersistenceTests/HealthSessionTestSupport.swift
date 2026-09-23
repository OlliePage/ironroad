import Foundation
import GRDB
import IronroadCore
import IronroadServer

@testable import IronroadPersistence

/// Fixtures shared by every Health-outcome test from `nt-source-neutral-outcomes`
/// stage 1 onward (Tasks 4-8): a pre-release HealthKit-derived award (exactly
/// the shape `SQLiteDerivedAwardStore.record` wrote before this stage touched
/// it), two registered devices, deterministic identifiers, and the row-count
/// / snapshot helpers the finaliser tests assert against.
enum HealthSessionTestSupport {
    static let mindful = DerivedAwardSources.source(id: "healthkit.mindful-minutes")!
    static let endurance = DerivedAwardSources.source(id: "healthkit.workout.endurance")!

    /// Every table a finished result can touch, Health or Hevy alike. Order
    /// matches the brief: xp lineage, projection audit, Kinetics, Energy (kept
    /// empty by a Health result), rewards, the event itself, then delivery.
    static let outcomeTables: [String] = [
        "xp_award", "xp_event", "muscle_memory_event", "workout_log", "derived_award",
        "workout_base_award", "projection_run", "kinetics_forge",
        "recovery_energy_workout_debit", "recovery_energy_xp_outcome",
        "session_drop_roll", "session_drop", "equipment_drop", "skill_pet", "clue_scroll",
        "game_event", "game_event_skill_award", "game_event_progression",
        "game_event_presentation", "event_receipt", "push_delivery",
        "workout_level_up_notice", "level_up_push_delivery", "notification_preference"
    ]

    /// A deterministic, valid `evt_`-prefixed event id: 32 lowercase hex
    /// digits, zero-padded so small `n` values stay readable in failures.
    static func eventID(_ n: Int) -> String {
        let hex = String(n, radix: 16)
        return "evt_" + String(repeating: "0", count: 32 - hex.count) + hex
    }

    /// A deterministic UUID built the same zero-padded way as `eventID`, so a
    /// later task can hand out stable installation/apns identifiers without
    /// reaching for `String(format:)` (unreliable across the Linux Foundation
    /// this suite is also owed a run on).
    static func uuid(_ n: Int) -> UUID {
        let hex = String(n, radix: 16)
        let padded = String(repeating: "0", count: 12 - hex.count) + hex
        return UUID(uuidString: "00000000-0000-0000-0000-\(padded)")!
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func take() -> Int {
            lock.lock(); defer { lock.unlock() }
            value += 1
            return value
        }
    }

    /// A fixed, ordered sequence of `[0, 1)` draws for a deterministic
    /// `dropRoll`/`clueScrollRoll` double. Once exhausted, repeats the final
    /// value rather than trapping, so a test that draws one roll too many
    /// fails on an assertion instead of a crash.
    final class Rolls: @unchecked Sendable {
        private let lock = NSLock()
        private let values: [Double]
        private var index = 0
        private var takenCount = 0

        init(_ values: [Double]) {
            precondition(!values.isEmpty)
            self.values = values
        }

        func next() -> Double {
            lock.lock(); defer { lock.unlock() }
            let value = values[min(index, values.count - 1)]
            if index < values.count - 1 { index += 1 }
            takenCount += 1
            return value
        }

        var drawn: Int {
            lock.lock(); defer { lock.unlock() }
            return takenCount
        }
    }

    /// Exactly what `SQLiteDerivedAwardStore.record` wrote for a HealthKit
    /// award before this stage: a claimed marker, a `workout_log` row with
    /// no exercises, one `earned` `xp_event`, and the `derived_award`
    /// idempotency row — no rolls, no result, no Energy row. `formula_version`
    /// 1, `scoring_version` current, exactly as a pre-release award was scored.
    static func insertLegacyAward(
        _ db: Database,
        awardID: String,
        source: DerivedAwardSource,
        skill: Skill,
        xp: Double,
        occurredAt: Date,
        user: UserID = .owner
    ) throws {
        try claimAward(workoutID: awardID, kind: .earned, occurredAt: occurredAt, in: db, for: user)
        try writeWorkoutHistory(
            WorkoutDetailPayload(
                id: awardID,
                title: DerivedAwards.sessionTitle(for: source),
                startedAt: occurredAt,
                endedAt: occurredAt,
                attributions: [],
                exercises: [],
                detailsAvailable: true,
                detailMessage: nil
            ),
            scoringVersion: ScoringVersion.current.id,
            to: db,
            for: user
        )
        try write(xpBySkill: [skill: xp], workoutID: awardID, kind: .earned, occurredAt: occurredAt, to: db, for: user)
        try db.execute(
            sql: """
                INSERT INTO derived_award
                    (user_id, award_id, source, skill, xp, occurred_at,
                     formula_version, received_at, scoring_version)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, awardID, source.id, skill.rawValue, xp,
                occurredAt.timeIntervalSince1970, 1, occurredAt.timeIntervalSince1970,
                ScoringVersion.current.id
            ]
        )
    }

    /// One iOS and one watchOS registration, exactly enough for a push
    /// eligibility check to find a device.
    static func registerDevices(_ db: Database, at date: Date) throws {
        for (installationID, platform, topic) in [
            ("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "ios", "uk.co.ollie.ironroad"),
            ("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb", "watchos", "uk.co.ollie.ironroad.watch")
        ] {
            try db.execute(
                sql: """
                    INSERT INTO device_push_registration
                        (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                    VALUES (?, ?, 'sandbox', ?, ?, 1, '1.0', 1, ?)
                    """,
                arguments: [installationID, platform, topic, Data([1]), date.timeIntervalSince1970]
            )
        }
    }

    static func outcome(_ database: IronroadDatabase, workoutID: String, user: UserID = .owner) async throws -> WorkoutOutcomePayload? {
        try await database.writer.read { db in
            guard let eventID = try String.fetchOne(
                db,
                sql: "SELECT event_id FROM game_event WHERE source_workout_id = ? AND state = 'terminal' AND user_id = ?",
                arguments: [workoutID, user.rawValue]
            ) else { return nil }
            return try readStoredWorkoutOutcome(eventID: eventID, for: user, from: db)
        }
    }

    static func counts(_ database: IronroadDatabase, tables: [String]) async throws -> [Int] {
        try await database.writer.read { db in
            try tables.map { table in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0
            }
        }
    }

    static func snapshot(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: outcomeTables.map {
                ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid"))
            })
        }
    }

    /// Copies `SQLiteClueScrollTests.insertRawScroll`'s event-sourced shape:
    /// an `event`-sourced scroll rewarding two Iron Frame fragments.
    /// `sourceRef` is synthesised from `id`, since callers only need a fresh
    /// scroll, not a chosen source reference.
    static func insertScroll(
        _ database: IronroadDatabase,
        id: Int64,
        template: ClueScrollTemplateID,
        target: Int,
        skill: Skill?,
        issuedAt: Date
    ) async throws {
        let params = ClueScrollParameters(skill: skill, target: target)
        let paramsJSON = String(decoding: try APIJSONCoding.encode(params), as: UTF8.self)
        let rewardJSON = String(
            decoding: try APIJSONCoding.encode([
                SessionDropItemPayload(itemID: FragmentSets.ironFrame.itemID.rawValue, quantity: 2)
            ]),
            as: UTF8.self
        )
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO clue_scroll (
                        id, user_id, source, source_ref, template, params_json, condition_text,
                        skill, target, issued_at, reward_json
                    ) VALUES (?, 'owner', 'event', ?, ?, ?, 'test condition', ?, ?, ?, ?)
                    """,
                arguments: [
                    id, "health-scroll-\(id)", template.rawValue, paramsJSON, skill?.rawValue, target,
                    issuedAt.timeIntervalSince1970, rewardJSON
                ]
            )
        }
    }
}
