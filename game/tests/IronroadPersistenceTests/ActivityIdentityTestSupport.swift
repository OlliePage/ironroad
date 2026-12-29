import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// Shared fixtures for `ActivityIdentityTests`, `ActivitySettlementTests` and
/// `ActivityAnswerRouteTests` (stages 4's Tasks 3–7): one Hevy row and one
/// Health workout, close enough in time and figures to be a sure match under
/// `ActivityMatching.Rules.v1`.
let t0 = Date(timeIntervalSince1970: 86_400 * 20_350 + 9.5 * 3600)

func hevyRow(_ index: Int = 4, workout: String = "w", activity: ActivityType = .rowing, active: Double? = 300, metres: Double? = 1000) -> ActivityAwardRequest {
    ActivityAwardRequest(record: ActivityRecord(
        recordID: "hevy-\(workout)-\(index)", source: .hevy, sourceWorkoutID: workout, activity: activity,
        windowStart: t0, windowEnd: t0.addingTimeInterval(5400), windowIsExact: false, occurredAt: t0.addingTimeInterval(5400),
        activeSeconds: active, elapsedSeconds: nil, distanceMetres: metres, averageWatts: nil), rulesVersion: 6)
}

func healthRow(_ id: String = "health-a", activity: ActivityType = .rowing, start: Double = 3000, active: Double? = 305, metres: Double? = 990,
              watts: Double? = nil, sourceWorkoutID: String? = nil, duration: Double = 320) -> ActivityAwardRequest {
    ActivityAwardRequest(record: ActivityRecord(
        recordID: id, source: .health, sourceWorkoutID: sourceWorkoutID ?? id, activity: activity,
        windowStart: t0.addingTimeInterval(start), windowEnd: t0.addingTimeInterval(start + duration), windowIsExact: true,
        occurredAt: t0.addingTimeInterval(start + duration), activeSeconds: active, elapsedSeconds: duration,
        distanceMetres: metres, averageWatts: watts), rulesVersion: 6)
}

@discardableResult
func arrive(_ request: ActivityAwardRequest, _ database: IronroadDatabase, randomEvents: RandomEventRules? = nil,
           mixingEnabled: Bool = false,
           bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) throws -> ActivityResolution {
    let settlementRules = HealthSessionRewardRules(
        clueScrollRules: .default,
        randomEventsEnabled: randomEvents != nil,
        randomEventRules: randomEvents ?? .default,
        mixingEnabled: mixingEnabled
    )
    return try database.writer.write { db in
        let resolution = try resolveActivity(request, causeKey: "test:\(request.record.recordID)",
                                             recordedAt: request.record.occurredAt, settlementRules: settlementRules,
                                             bodyMassResolver: bodyMassResolver, in: db, for: .owner)
        if let anchor = resolution.replayAnchor {
            try performReplay(anchor: anchor, reason: .activityRevision, now: t0.addingTimeInterval(86_400), in: db, for: .owner,
                              bodyMassResolver: bodyMassResolver)
        }
        return resolution
    }
}

func state(_ database: IronroadDatabase) throws -> (activities: Int, paidIDs: Set<String>, base: [String: Double]) {
    try database.writer.read { db in
        (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
         Set(try String.fetchAll(db, sql: "SELECT DISTINCT workout_id FROM xp_event WHERE workout_id LIKE 'activity-%'")),
         try Row.fetchAll(db, sql: "SELECT skill, SUM(base_xp) AS b FROM activity_award_skill GROUP BY skill")
            .reduce(into: [:]) { $0[$1["skill"] as String] = $1["b"] as Double })
    }
}

func skillTotals(_ database: IronroadDatabase) async throws -> [Skill: Double] {
    Dictionary(uniqueKeysWithValues: try await SQLiteSkillXPStore(database: database).totals(for: .owner).map { ($0.skill, $0.total) })
}

/// The stored result of one activity starts from `before`, the totals read
/// before its own XP landed, and ends at the totals that stand now. Each
/// awarded skill rose by what it was paid, or by a little more when that
/// raised the level a later session is scored at, and every level raised has
/// its notice.
@discardableResult
func expectResultMovedByItsOwnXP(_ activityID: String, from before: [Skill: Double], _ database: IronroadDatabase,
                                 sourceLocation: SourceLocation = #_sourceLocation) async throws -> WorkoutOutcomePayload {
    let outcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: activityID),
                               sourceLocation: sourceLocation)
    let now = try await skillTotals(database)
    #expect(!outcome.skillAwards.isEmpty, sourceLocation: sourceLocation)
    for award in outcome.skillAwards {
        #expect(abs(award.totalXPBefore - (before[award.skill] ?? 0)) < 1e-6, "\(award.skill)", sourceLocation: sourceLocation)
        #expect(abs(award.totalXPAfter - (now[award.skill] ?? 0)) < 1e-6, "\(award.skill)", sourceLocation: sourceLocation)
        #expect(award.totalXPAfter >= award.totalXPBefore + award.xpAwarded - 1e-6, "\(award.skill)", sourceLocation: sourceLocation)
    }
    let raised = outcome.progression?.levelIncreases.map(\.skill.rawValue) ?? []
    #expect(!raised.isEmpty, sourceLocation: sourceLocation)
    #expect(outcome.totalLevelAfter > outcome.totalLevelBefore, sourceLocation: sourceLocation)
    #expect(outcome.presentation.category == .levelUp, sourceLocation: sourceLocation)
    let noticed = try await database.writer.read { db in
        try String.fetchAll(db, sql: "SELECT skill FROM workout_level_up_notice WHERE event_id = ?", arguments: [outcome.id])
    }
    #expect(Set(raised).isSubset(of: noticed), sourceLocation: sourceLocation)
    return outcome
}

/// What an activity's own stored rolls won, judged by the tables they were
/// drawn for.
func lootWon(by activityID: String, _ database: IronroadDatabase) throws -> [SessionDropRoll] {
    try database.writer.read { db in
        let base = try Double.fetchOne(db, sql: "SELECT loot_base_xp FROM activity_settlement WHERE activity_id = ?",
                                       arguments: [activityID]) ?? 0
        let rolls = try Double.fetchAll(db, sql: "SELECT roll FROM session_drop_roll WHERE workout_id = ? ORDER BY entry_index",
                                        arguments: [activityID])
        let gear = try Row.fetchAll(db, sql: "SELECT item_id, roll, one_in FROM gear_drop_roll WHERE workout_id = ?",
                                    arguments: [activityID]).map { row -> GearDropRoll in
            let oneIn: Double = row["one_in"]
            return GearDropRoll(itemID: ItemID(rawValue: row["item_id"]), roll: row["roll"], oneIn: oneIn,
                                chance: GearDropTable.chance(oneIn: oneIn, baseWorkoutXP: base))
        }
        // Eight of the nine: the last decides the clue scroll.
        return (SessionDropTable.default.roll(baseWorkoutXP: base, unitRolls: Array(rolls.prefix(8))) + winningSessionDrops(gear))
            .sorted { $0.itemID.rawValue < $1.itemID.rawValue }
    }
}

/// What is in an activity's chest.
func chest(of activityID: String, _ database: IronroadDatabase) throws -> [SessionDropRoll] {
    try database.writer.read { db in
        try Row.fetchAll(db, sql: "SELECT item_id, quantity, roll, chance FROM session_drop WHERE workout_id = ? ORDER BY item_id",
                         arguments: [activityID])
            .map { SessionDropRoll(itemID: ItemID(rawValue: $0["item_id"]), quantity: $0["quantity"], roll: $0["roll"], chance: $0["chance"]) }
    }
}

/// The gear an activity rolls for: every workout's, and its own kind's.
func gearRolledFor(_ activityID: String, mixingEnabled: Bool = false, in db: Database) throws -> [GearDropEntry] {
    let base = try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE activity_id = ?", arguments: [activityID])
        .reduce(into: [Skill: Double]()) { base, row in
            if let skill = Skill(rawValue: row["skill"]) { base[skill] = row["base_xp"] }
        }
    let activity = try String.fetchOne(db, sql: "SELECT activity_type FROM activity WHERE activity_id = ?", arguments: [activityID])
        .flatMap(ActivityType.init(rawValue:))
    let everyWorkout: GearDropTable = mixingEnabled ? .builtInWithIngredients : .builtIn
    let itsOwn = GearDropTable.builtInSkillGear.found(inSessionEarning: base, activity: activity)
    return GearDropTable(entries: everyWorkout.entries + itsOwn.entries).entries
}

struct NothingWon: Error {}

/// The first of these recordings that wins something. The draw comes from the
/// recording's own id and about three in ten win nothing, so a test that needs
/// a full chest has to look for one.
func recordingThatWins(_ make: (Int) -> ActivityAwardRequest) throws -> ActivityAwardRequest {
    for number in 0..<20 {
        let request = make(number), database = try IronroadDatabase.inMemory()
        try arrive(request, database)
        if try !lootWon(by: request.activityID, database).isEmpty { return request }
    }
    throw NothingWon()
}

/// A half-hour 5 km run, big enough for the tables' best odds. One from each
/// app are the same run. `later` keeps Apple Health's apart, for two at the same
/// time are asked about.
func fullSizeRun(_ number: Int, source: ActivitySource, later: Double = 0) -> ActivityAwardRequest {
    source == .hevy ? hevyRow(number, activity: .running, active: 1800, metres: 5000)
        : healthRow("health-run-\(number)", activity: .running, start: 3000 + later, active: 1800, metres: 5000, duration: 1800)
}
