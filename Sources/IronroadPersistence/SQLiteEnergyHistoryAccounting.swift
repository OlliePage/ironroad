import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Stable accounting identities survive replay's replacement of xp_event rows.
struct EnergyHistoryKey: Hashable {
    let sourceKind: String
    let sourceID: String
    let skill: Skill
    let component: String
}
struct EnergyHistoryContribution {
    let amount: Double
    let occurredAt: Date
}
typealias EnergyHistoryContributions = [EnergyHistoryKey: EnergyHistoryContribution]

struct EnergyHistorySource {
    let kind: String
    let id: String
    let capturedAt: Date
    var reason = "initialScore"
    var energyWorkoutID: String? = nil
    var requireReceiptAgreement = true
}

enum EnergyHistoryOperation {
    case projection(runID: Int64, at: Date)
    case award(id: String, kind: XPKind, at: Date)
    case decay(id: String, at: Date)

    var fields: (key: String, kind: String, at: Date, run: Int64?) {
        switch self {
        case let .projection(run, at): ("projection:\(run)", "projection", at, run)
        case let .award(id, kind, at): ("award:\(kind.rawValue):\(id)", "award", at, nil)
        case let .decay(id, at): ("decay:\(id)", "decay", at, nil)
        }
    }
}

/// Task 10's check writer owns its complete net effect, including its floor.
/// Explicit scoped ownership prevents those writes also becoming ordinary deltas.
enum EnergyHistoryMutationOwner {
    case ordinary
    case energyCheck(user: UserID, operationID: UUID)

    func pendingFloorAwardID(for user: UserID) throws -> String? {
        switch self {
        case .ordinary: return nil
        case .energyCheck(let owner, let operationID):
            guard owner == user else { throw Projection.Error.invalidEntry }
            return "energy-floor:" + operationID.uuidString.lowercased()
        }
    }

    func permitsOrdinaryReconciliation(for user: UserID) throws -> Bool {
        switch self {
        case .ordinary: return true
        case .energyCheck(let owner, _):
            guard owner == user else { throw Projection.Error.invalidEntry }
            return false
        }
    }
}

func readEnergyHistoryContributions(in db: Database, for user: UserID) throws -> EnergyHistoryContributions {
    var result: EnergyHistoryContributions = [:]
    func add(_ row: Row, kind: String, component: String) throws {
        guard let skill = Skill(rawValue: row["skill"]),
              let amount: Double = row["amount"], amount.isFinite,
              let time: Double = row["occurred_at"], time.isFinite else { throw Projection.Error.invalidEntry }
        result[EnergyHistoryKey(sourceKind: kind, sourceID: row["source_id"], skill: skill, component: component)] =
            EnergyHistoryContribution(amount: amount, occurredAt: Date(timeIntervalSince1970: time))
    }
    for row in try Row.fetchAll(db, sql: """
        SELECT event.workout_id AS source_id, event.skill, event.kind, MIN(event.occurred_at) AS occurred_at,
               SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS amount
        FROM xp_event event LEFT JOIN recovery_energy_xp_outcome outcome ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE event.user_id = ? GROUP BY event.workout_id, event.skill, event.kind
        """, arguments: [user.rawValue]) {
        let granted = (row["kind"] as String) == "granted"
        try add(row, kind: granted ? "grant" : "award", component: granted ? "granted" : "earned")
    }
    for row in try readMuscleMemoryRows(in: db, for: user) { try add(row, kind: "award", component: "muscleMemory") }
    for row in try Row.fetchAll(db, sql: """
        SELECT skill || ':' || evaluated_day AS source_id, skill, occurred_at, -xp_removed AS amount
        FROM skill_decay_event WHERE user_id = ?
        """, arguments: [user.rawValue]) { try add(row, kind: "decay", component: "decay") }
    for totals in try readTotals(in: db, for: user) {
        let raw = totals.earned + totals.granted + totals.muscleMemory - totals.decayed
        guard raw.isFinite else { throw Projection.Error.invalidEntry }
        result[EnergyHistoryKey(sourceKind: "balanceClamp", sourceID: totals.skill.rawValue,
            skill: totals.skill, component: "clamp")] = EnergyHistoryContribution(amount: max(0, -raw), occurredAt: .distantPast)
    }
    return result
}

/// The muscle-memory XP of every workout, or of one, by skill and at the Energy rate it has now.
func readMuscleMemoryRows(in db: Database, for user: UserID, workoutID: String? = nil) throws -> [Row] {
    var arguments: StatementArguments = [user.rawValue]
    if let workoutID { arguments += [workoutID] }
    return try Row.fetchAll(db, sql: """
        SELECT event.workout_id AS source_id, event.skill, MIN(event.occurred_at) AS occurred_at,
               SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS amount
        FROM (SELECT user_id, workout_id, skill, xp_bonus AS xp, occurred_at, 'earned' AS kind
              FROM muscle_memory_event WHERE user_id = ?\(workoutID == nil ? "" : " AND workout_id = ?")) event
        LEFT JOIN recovery_energy_xp_outcome outcome ON \(activityAwareEnergyOutcomeJoinSQL())
        GROUP BY event.workout_id, event.skill
        """, arguments: arguments)
}

/// Only original display facts: no questions, source-edit state or Health samples.
struct EnergyHistoryDisplay: Codable {
    var version = 1
    let title: String
    let exercises: [WorkoutExercisePayload]
    let activity: Activity?
    let journeyBaseXP: Double?
    let journeyMultiplierNumerator: Int?
    let journeyMultiplierDenominator: Int?
    struct Activity: Codable {
        let activityID: String
        let title: String
        let method: String
        let explanation: String
        let credited: [WorkoutXPAttributionPayload]
        let parentWorkoutID: String?
        let parentWorkoutTitle: String?
        let hevyExerciseIndex: Int?
        /// As `readGradedLevels` gave them when the entry was saved.
        let gradedLevels: [String: GradedLevel]?
        /// What the entry was scored from. A fuller copy of the same outing
        /// writes over the recording, and this entry keeps its first price.
        let measured: Measured?
    }
    struct Measured: Codable {
        let activeSeconds: Double?
        let distanceMetres: Double?
        let averageWatts: Double?
        let heartRateBaseXP: Double?
    }
}

@discardableResult
func captureInitialEnergyHistory(source: EnergyHistorySource, in db: Database, for user: UserID) throws -> Bool {
    guard try !energyHistoryHasSource(kind: source.kind, id: source.id, in: db, for: user) else { return false }
    let snapshot = try readEnergyHistorySnapshot(source: source, in: db, for: user)
    try insertEnergyHistorySnapshot(snapshot, in: db, for: user)
    return true
}

struct EnergyHistorySnapshot {
    let source: EnergyHistorySource
    let occurredAt: Date
    let displayJSON: String
    let contributions: EnergyHistoryContributions
}

func readEnergyHistorySnapshot(source: EnergyHistorySource, contributions vector: EnergyHistoryContributions? = nil,
                               in db: Database, for user: UserID) throws -> EnergyHistorySnapshot {
    let contributions = try (vector ?? readEnergyHistoryContributions(in: db, for: user)).filter {
        $0.key.sourceKind == source.kind && $0.key.sourceID == source.id
    }
    let log = try Row.fetchOne(db, sql: "SELECT title, ended_at FROM workout_log WHERE user_id = ? AND workout_id = ?",
                              arguments: [user.rawValue, source.id])
    let receipt = source.kind == "award" ? try readActivityReceipt(activityID: source.id, in: db, for: user) : nil
    let parent = receipt != nil ? try activityParentHevyWorkout(activityID: source.id, in: db, for: user) : nil
    let exercises = source.kind == "award" ? try readEnergyHistoryExercises(workoutID: source.id, for: user, from: db) : []
    if !exercises.isEmpty {
        var traced: [Skill: Double] = [:]
        for exercise in exercises {
            for set in exercise.sets {
                for share in set.attributions {
                    guard let skill = Skill(rawValue: share.skill) else { throw Projection.Error.invalidEntry }
                    traced[skill, default: 0] += share.xp
                }
            }
        }
        for skill in Skill.allCases {
            let earned = contributions[EnergyHistoryKey(sourceKind: source.kind, sourceID: source.id, skill: skill, component: "earned")]?.amount ?? 0
            guard WorkoutHistoryConstants.default.reconciles(traced[skill] ?? 0, earned) else { throw Projection.Error.invalidEntry }
        }
    }
    let base = try Double.fetchOne(db, sql: "SELECT base_xp_before_p FROM workout_base_award WHERE user_id = ? AND workout_id = ?",
                                 arguments: [user.rawValue, source.id])
    let inheritedEnergyID = try String.fetchOne(db,
        sql: "SELECT energy_workout_id FROM activity WHERE user_id = ? AND activity_id = ?",
        arguments: [user.rawValue, source.id])
    let energy = try readRecoveryEnergyXPOutcome(workoutID: inheritedEnergyID ?? source.id, for: user, from: db)
    let isDerived = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM derived_award WHERE user_id = ? AND award_id = ?)",
                                     arguments: [user.rawValue, source.id]) ?? false
    let fallbackBase: Double? = try Double.fetchOne(db, sql: """
        SELECT SUM(event.xp) FROM xp_event event JOIN workout_log log
        ON log.user_id = event.user_id AND log.workout_id = event.workout_id
        WHERE event.user_id = ? AND event.workout_id = ? AND event.kind = 'earned' AND log.scoring_version = 1
        """, arguments: [user.rawValue, source.id])
    let gradedLevels = receipt == nil ? nil : try readGradedLevels(activityID: source.id, in: db, for: user)
    let measured = receipt == nil ? nil : try String.fetchOne(db,
        sql: "SELECT scored_record_id FROM activity WHERE user_id = ? AND activity_id = ?",
        arguments: [user.rawValue, source.id]).flatMap { recordID -> EnergyHistoryDisplay.Measured? in
            // A recording that cannot be read costs the entry its sum, never the entry.
            guard let record = try? readActivityRecord(recordID: recordID, in: db, for: user) else { return nil }
            return .init(activeSeconds: record.activeSeconds, distanceMetres: record.distanceMetres,
                         averageWatts: record.averageWatts, heartRateBaseXP: record.heartRateBaseXP)
        }
    let display = EnergyHistoryDisplay(title: receipt?.title ?? (log?["title"] as String?) ?? "Workout",
        exercises: exercises, activity: receipt.map {
            .init(activityID: $0.activityID, title: $0.title, method: $0.method.rawValue, explanation: $0.explanation,
                  credited: $0.credited, parentWorkoutID: parent?.id, parentWorkoutTitle: parent?.title, hevyExerciseIndex: $0.hevyExerciseIndex,
                  gradedLevels: gradedLevels, measured: measured)
        }, journeyBaseXP: base ?? fallbackBase,
        journeyMultiplierNumerator: isDerived ? 1 : energy?.multiplier.numerator,
        journeyMultiplierDenominator: isDerived ? 1 : energy?.multiplier.denominator)
    // Match the immutable receipt's actual earned and bonus scope, never a
    // parent workout's additional independently awarded activity credit.
    for row in try Row.fetchAll(db, sql: """
        SELECT a.skill, a.xp_awarded, a.muscle_memory_bonus_xp FROM game_event_skill_award a
        JOIN game_event event ON event.user_id = a.user_id AND event.event_id = a.event_id
        WHERE event.user_id = ? AND event.source_workout_id = ? AND event.state = 'terminal'
        """, arguments: [user.rawValue, source.id]) where source.reason == "initialScore" && source.requireReceiptAgreement {
        guard let skill = Skill(rawValue: row["skill"]) else { throw Projection.Error.invalidEntry }
        let earned = contributions[EnergyHistoryKey(sourceKind: source.kind, sourceID: source.id, skill: skill, component: "earned")]?.amount ?? 0
        let bonus = contributions[EnergyHistoryKey(sourceKind: source.kind, sourceID: source.id, skill: skill, component: "muscleMemory")]?.amount ?? 0
        guard WorkoutHistoryConstants.default.reconciles(earned + bonus, row["xp_awarded"]),
              WorkoutHistoryConstants.default.reconciles(bonus, row["muscle_memory_bonus_xp"]) else { throw Projection.Error.invalidEntry }
    }
    let occurredAt = contributions.values.map(\.occurredAt).min() ?? source.capturedAt
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return EnergyHistorySnapshot(source: source, occurredAt: occurredAt,
        displayJSON: String(decoding: try encoder.encode(display), as: UTF8.self), contributions: contributions)
}

func insertEnergyHistorySnapshot(_ snapshot: EnergyHistorySnapshot, in db: Database, for user: UserID) throws {
    let source = snapshot.source
    try db.execute(sql: """
        INSERT INTO energy_history_source (user_id, source_kind, source_id, schema_version, captured_at,
            occurred_at, capture_reason, energy_workout_id, display_json) VALUES (?, ?, ?, 1, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, source.kind, source.id, source.capturedAt.timeIntervalSince1970,
            snapshot.occurredAt.timeIntervalSince1970, source.reason, source.energyWorkoutID, snapshot.displayJSON])
    for (key, value) in snapshot.contributions {
        try db.execute(sql: """
            INSERT INTO energy_history_origin_amount (user_id, source_kind, source_id, skill, component, amount)
            VALUES (?, ?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, key.sourceKind, key.sourceID, key.skill.rawValue, key.component, value.amount])
    }
}

func energyHistoryHasSource(kind: String, id: String, in db: Database, for user: UserID) throws -> Bool {
    try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM energy_history_source WHERE user_id = ? AND source_kind = ? AND source_id = ?)",
                      arguments: [user.rawValue, kind, id]) ?? false
}

/// Neumaier summation is used only to price an ordinary residual. Exact
/// canonical checkpoints decide whether a real change occurred; summation
/// error must never manufacture a mutation on an unchanged replay.
private struct EnergyHistoryAccountedAmount {
    var sum = 0.0
    var correction = 0.0
    var canonical = 0.0
    var revision: Int64 = 0

    mutating func add(_ value: Double) throws {
        let next = sum + value
        guard value.isFinite, next.isFinite else { throw Projection.Error.invalidEntry }
        correction += abs(sum) >= abs(value) ? (sum - next) + value : (value - next) + sum
        guard correction.isFinite else { throw Projection.Error.invalidEntry }
        sum = next
    }
    func amount() throws -> Double {
        let value = sum + correction
        guard value.isFinite else { throw Projection.Error.invalidEntry }
        return value
    }
}

func reconcileProtectedEnergyHistory(operation: EnergyHistoryOperation, in db: Database, for user: UserID,
                                     owner: EnergyHistoryMutationOwner = .ordinary) throws {
    guard try owner.permitsOrdinaryReconciliation(for: user),
          try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM energy_history_source WHERE user_id = ?)",
                            arguments: [user.rawValue]) == true else { return }
    let sources = try Row.fetchAll(db, sql: "SELECT source_kind, source_id FROM energy_history_source WHERE user_id = ?",
                                  arguments: [user.rawValue])
    let current = try readEnergyHistoryContributions(in: db, for: user)
    var accounted: [EnergyHistoryKey: EnergyHistoryAccountedAmount] = [:]
    func key(_ row: Row) throws -> EnergyHistoryKey {
        guard let skill = Skill(rawValue: row["skill"]) else { throw Projection.Error.invalidEntry }
        return .init(sourceKind: row["source_kind"], sourceID: row["source_id"], skill: skill, component: row["component"])
    }
    for row in try Row.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount WHERE user_id = ?",
                               arguments: [user.rawValue]) {
        var state = EnergyHistoryAccountedAmount()
        state.canonical = row["amount"]
        try state.add(state.canonical)
        accounted[try key(row)] = state
    }
    // Per-key revision is authoritative even for backdated operations, UUIDs
    // in a different lexical order, and mixed award/check/decay operations.
    for row in try Row.fetchAll(db, sql: """
        SELECT * FROM energy_history_adjustment WHERE user_id = ?
        ORDER BY source_kind, source_id, skill, component, revision
        """, arguments: [user.rawValue]) {
        let key = try key(row)
        var state = accounted[key] ?? EnergyHistoryAccountedAmount()
        let revision: Int64 = row["revision"], canonical: Double = row["after_amount"]
        guard revision > state.revision, canonical.isFinite else { throw Projection.Error.invalidEntry }
        try state.add(row["amount"])
        state.canonical = canonical
        state.revision = revision
        accounted[key] = state
    }
    let operation = operation.fields
    guard operation.at.timeIntervalSince1970.isFinite else { throw Projection.Error.invalidEntry }
    for row in sources {
        let kind: String = row["source_kind"], id: String = row["source_id"]
        let keys = Set(current.keys).union(accounted.keys).filter { $0.sourceKind == kind && $0.sourceID == id }
        for key in keys {
            let state = accounted[key] ?? EnergyHistoryAccountedAmount()
            let canonical = current[key]?.amount ?? 0
            guard canonical != state.canonical else { continue }
            let delta = try canonical - state.amount()
            let (revision, overflow) = state.revision.addingReportingOverflow(1)
            guard canonical.isFinite, delta.isFinite, !overflow else { throw Projection.Error.invalidEntry }
            // A real canonical movement can have zero residual after a prior
            // delta lost precision. Keep this invisible immutable checkpoint;
            // readers filter amount=0 before grouping/count/pagination.
            try db.execute(sql: """
                INSERT INTO energy_history_adjustment (user_id, operation_key, operation_kind, occurred_at,
                    projection_run_id, source_kind, source_id, skill, component, amount, after_amount, revision)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, operation.key, operation.kind, operation.at.timeIntervalSince1970,
                    operation.run, key.sourceKind, key.sourceID, key.skill.rawValue, key.component, delta, canonical, revision])
        }
    }
}

/// Call only at the outer publication boundary, after its final nested replay.
/// Credited, unsettled activities are already exposed by the receipt/history.
func capturePublishedActivityEnergyHistory(excluding previouslyVisible: Set<String>,
    relatedLegacyReceiptIDs: Set<String> = [], at now: Date, in db: Database, for user: UserID) throws {
    guard try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM recovery_energy_xp_outcome WHERE user_id = ? AND scored_status IS NOT NULL)",
                            arguments: [user.rawValue]) == true else { return }
    for row in try Row.fetchAll(db, sql: """
        SELECT a.activity_id, a.energy_workout_id FROM activity a
        WHERE a.user_id = ?
          AND EXISTS (SELECT 1 FROM xp_event event WHERE event.user_id = a.user_id AND event.workout_id = a.activity_id AND event.kind = 'earned')
          AND NOT EXISTS (SELECT 1 FROM recovery_energy_xp_outcome outcome WHERE outcome.user_id = a.user_id AND outcome.workout_id = a.energy_workout_id AND outcome.status = 'pending')
          AND NOT EXISTS (SELECT 1 FROM energy_history_source s WHERE s.user_id = a.user_id AND s.source_kind = 'award' AND s.source_id = a.activity_id)
        """, arguments: [user.rawValue]) {
        let id: String = row["activity_id"]
        guard !previouslyVisible.contains(id) else { continue }
        try captureInitialEnergyHistory(source: .init(kind: "award", id: id, capturedAt: now,
            energyWorkoutID: row["energy_workout_id"], requireReceiptAgreement: !relatedLegacyReceiptIDs.contains(id)),
            in: db, for: user)
    }
}

func visibleEnergyHistoryActivityIDs(in db: Database, for user: UserID) throws -> Set<String> {
    Set(try String.fetchAll(db, sql: """
        SELECT a.activity_id FROM activity a WHERE a.user_id = ?
          AND EXISTS (SELECT 1 FROM xp_event event WHERE event.user_id = a.user_id AND event.workout_id = a.activity_id AND event.kind = 'earned')
          AND NOT EXISTS (SELECT 1 FROM recovery_energy_xp_outcome outcome WHERE outcome.user_id = a.user_id AND outcome.workout_id = a.energy_workout_id AND outcome.status = 'pending')
        """, arguments: [user.rawValue]))
}
