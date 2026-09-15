import Foundation
import GRDB
import IronroadCore
import IronroadServer

func migrateRandomEvents(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE random_event_capability (
            user_id TEXT PRIMARY KEY NOT NULL,
            enabled INTEGER NOT NULL CHECK(enabled IN (0, 1)),
            enabled_at DOUBLE NOT NULL
        );
        CREATE TABLE random_event (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            source_ref TEXT NOT NULL,
            arrived_at DOUBLE NOT NULL,
            payload_json TEXT NOT NULL,
            completed_at DOUBLE,
            completed_ref TEXT,
            claim_json TEXT,
            UNIQUE(user_id, source_ref)
        );
        CREATE INDEX random_event_user_arrival ON random_event(user_id, arrived_at DESC);
        CREATE TABLE random_event_reward (
            event_id INTEGER NOT NULL REFERENCES random_event(id),
            user_id TEXT NOT NULL,
            proof_award_id TEXT NOT NULL,
            item_id TEXT NOT NULL,
            quantity INTEGER NOT NULL CHECK(quantity > 0),
            granted_at DOUBLE NOT NULL,
            PRIMARY KEY(event_id, item_id)
        );
        """)
}

/// Roadwarden-only capability boundary. Both composition and the phone must opt in.
/// Rewards use a dedicated ledger because a session_drop row can already be open,
/// and its unique workout/item key cannot represent two independent opening states.
public struct SQLiteRandomEventStore: RandomEventStore {
    private let database: IronroadDatabase
    private let enabled: Bool

    public init(database: IronroadDatabase, enabled: Bool = false) {
        self.database = database
        self.enabled = enabled
    }

    public func events(at date: Date, for user: UserID) async throws -> RandomEventsPayload {
        try validateEventDate(date)
        return try await database.writer.read { db in
            let capable = try randomEventCapability(in: db, for: user) != nil
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM random_event WHERE user_id = ?
                ORDER BY arrived_at DESC, id DESC
                """, arguments: [user.rawValue])
            let payloads = try rows.map { try readRandomEvent($0, in: db, for: user) }
            let active = enabled && capable ? payloads.first {
                $0.completedAt == nil && $0.arrivedAt <= date && ($0.departsAt.map { date < $0 } ?? true)
            } : nil
            return RandomEventsPayload(enabled: enabled && capable, active: active,
                completed: payloads.filter { $0.completedAt != nil }, serverNow: date)
        }
    }

    public func setCapability(_ request: RandomEventCapabilityRequest, at date: Date, for user: UserID) async throws {
        try validateEventDate(date)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO random_event_capability(user_id, enabled, enabled_at) VALUES (?, ?, ?)
                ON CONFLICT(user_id) DO UPDATE SET enabled = excluded.enabled,
                    enabled_at = CASE WHEN random_event_capability.enabled = excluded.enabled
                        THEN random_event_capability.enabled_at ELSE excluded.enabled_at END
                """, arguments: [user.rawValue, request.roadwardenHealth, date.timeIntervalSince1970])
        }
    }

    public func complete(eventID: Int64, request: RandomEventCompletionRequest, at date: Date,
                         for user: UserID) async throws -> RandomEventCompletionReceipt {
        try validateEventDate(date)
        guard enabled else { throw RandomEventStoreError.unavailable }
        return try await database.writer.write { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM random_event WHERE id = ? AND user_id = ?",
                arguments: [eventID, user.rawValue]) else { throw RandomEventStoreError.notFound }
            let canonical = String(decoding: try APIJSONCoding.encode(request), as: UTF8.self)
            if let saved = row["claim_json"] as String? {
                guard saved == canonical else { throw RandomEventStoreError.conflict }
                return RandomEventCompletionReceipt(eventID: eventID, duplicate: true, rewardWorkoutID: request.awardID)
            }
            guard try randomEventCapability(in: db, for: user) != nil else { throw RandomEventStoreError.unavailable }
            let event = try readRandomEvent(row, in: db, for: user)
            let sourceRef: String = row["source_ref"]
            guard request.formulaVersion == 1, request.satisfied,
                  DerivedAwards.isDerivedAwardID(request.awardID), request.awardID != sourceRef,
                  request.startedAt.timeIntervalSince1970.isFinite, request.endedAt.timeIntervalSince1970.isFinite,
                  request.startedAt >= event.arrivedAt, request.endedAt > request.startedAt,
                  request.endedAt <= date.addingTimeInterval(DerivedAwardConstants.default.maximumFutureSkewSeconds),
                  event.departsAt.map({ request.endedAt < $0 }) ?? true,
                  event.visitorID == .roadwarden, event.params.skill == .endurance,
                  [.distanceOuting, .pacedDistance].contains(event.templateID)
            else { throw RandomEventStoreError.invalidEvidence }
            guard let proof = try Row.fetchOne(db, sql: """
                SELECT source, skill, occurred_at FROM derived_award
                WHERE user_id = ? AND award_id = ? AND xp > 0
                  AND NOT EXISTS(SELECT 1 FROM workout_log w WHERE w.user_id = derived_award.user_id
                      AND w.workout_id = derived_award.award_id AND w.deleted_at IS NOT NULL)
                """, arguments: [user.rawValue, request.awardID]),
                  (proof["source"] as String) == "healthkit.workout.endurance",
                  (proof["skill"] as String) == Skill.endurance.rawValue,
                  abs((proof["occurred_at"] as Double) - request.endedAt.timeIntervalSince1970) < 0.001
            else { throw RandomEventStoreError.invalidEvidence }
            // The judgement happened within the visit. A delayed, unchanged offline
            // submission may finish afterwards; it never changes that original window.
            // Another expired visit can complete late after this reward was frozen.
            // Recheck inside this transaction so even worn cosmetics remain once-only.
            let cosmeticID = RandomEventVisitors.visitor(for: event.visitorID).cosmeticItemID.rawValue
            let cosmeticOwned = try randomEventCosmeticOwned(in: db, for: user)
            for item in event.reward where item.itemID != cosmeticID || !cosmeticOwned {
                try bagAdjust(db, item: ItemID(rawValue: item.itemID), by: item.quantity, at: date, for: user)
                try db.execute(sql: """
                    INSERT INTO random_event_reward(event_id, user_id, proof_award_id, item_id, quantity, granted_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """, arguments: [eventID, user.rawValue, request.awardID, item.itemID, item.quantity,
                                       date.timeIntervalSince1970])
            }
            try db.execute(sql: """
                UPDATE random_event SET completed_at = ?, completed_ref = ?, claim_json = ?
                WHERE id = ? AND user_id = ? AND completed_at IS NULL
                """, arguments: [date.timeIntervalSince1970, request.awardID, canonical, eventID, user.rawValue])
            return RandomEventCompletionReceipt(eventID: eventID, duplicate: false, rewardWorkoutID: request.awardID)
        }
    }
}

private func validateEventDate(_ date: Date) throws {
    guard date.timeIntervalSince1970.isFinite else { throw RandomEventStoreError.invalidEvidence }
}

private func randomEventCapability(in db: Database, for user: UserID) throws -> Double? {
    try Double.fetchOne(db, sql: "SELECT enabled_at FROM random_event_capability WHERE user_id = ? AND enabled = 1",
        arguments: [user.rawValue])
}

private func randomEventCosmeticOwned(in db: Database, for user: UserID) throws -> Bool {
    try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM bag_item WHERE user_id = ? AND item_id = ? AND quantity > 0)",
        arguments: [user.rawValue, RandomEventVisitors.visitor(for: .roadwarden).cosmeticItemID.rawValue]) ?? false
}

private func readRandomEvent(_ row: Row, in db: Database, for user: UserID) throws -> RandomEventPayload {
    let frozen = try APIJSONCoding.decode(RandomEventPayload.self, from: Data((row["payload_json"] as String).utf8))
    let completed = (row["completed_at"] as Double?).map(Date.init(timeIntervalSince1970:))
    let rewards: [SessionDropItemPayload]
    if completed != nil {
        rewards = try Row.fetchAll(db, sql: """
            SELECT item_id, quantity FROM random_event_reward WHERE event_id = ? AND user_id = ? ORDER BY item_id
            """, arguments: [row["id"] as Int64, user.rawValue]).map {
                SessionDropItemPayload(itemID: $0["item_id"], quantity: $0["quantity"])
            }
    } else { rewards = frozen.reward }
    return RandomEventPayload(id: row["id"], visitorID: frozen.visitorID, templateID: frozen.templateID,
        params: frozen.params, conditionText: frozen.conditionText, pitch: frozen.pitch, targetLevel: frozen.targetLevel,
        lampGrade: frozen.lampGrade, cosmeticAlreadyOwned: try randomEventCosmeticOwned(in: db, for: user),
        arrivedAt: frozen.arrivedAt, departsAt: frozen.departsAt, completedAt: completed,
        reward: rewards, rewardWorkoutID: row["completed_ref"])
}

/// Runs only inside the successful derived-award transaction, after projection.
/// A narrow context offers only Roadwarden while retaining the shared arrival,
/// cadence, target, stretch and reward rules. No other visitor is activated.
func issueRoadwardenAfterDerivedAward(_ request: DerivedAwardRequest, receivedAt: Date,
                                     rules: RandomEventRules, in db: Database, for user: UserID) throws {
    try rules.validate()
    guard request.skill == .endurance, request.source == "healthkit.workout.endurance", request.xp > 0,
          let enabledAt = try randomEventCapability(in: db, for: user),
          request.occurredAt.timeIntervalSince1970 >= enabledAt,
          request.occurredAt >= receivedAt.addingTimeInterval(-rules.historyDays * RandomEventRules.secondsPerDay)
    else { return }
    let rows = try Row.fetchAll(db, sql: "SELECT * FROM random_event WHERE user_id = ? ORDER BY arrived_at DESC",
        arguments: [user.rawValue])
    let events = try rows.map { try readRandomEvent($0, in: db, for: user) }
    let liveCount = events.filter { $0.completedAt == nil && ($0.departsAt.map { receivedAt < $0 } ?? true) }.count
    var stream = RandomEventGenerator.stream(seed: FNV1a64.hash(user.rawValue.utf8), sourceRef: request.awardID)
    guard RandomEventGenerator.arrives(stream: &stream, liveEventCount: liveCount,
        lastArrivalAt: events.first?.arrivedAt, now: receivedAt, rules: rules) else { return }
    let totals = try readTotals(in: db, for: user)
    let owned = try randomEventCosmeticOwned(in: db, for: user)
    let cosmetic = RandomEventVisitors.visitor(for: .roadwarden).cosmeticItemID
    let context = RandomEventContext(levelsBySkill: Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) }),
        trainedSkills: [.endurance], ownedCosmetics: owned ? [cosmetic] : [], availablePaths: [.deviceHealth])
    guard let generated = RandomEventGenerator.generate(stream: &stream, context: context, rules: rules),
          generated.visitorID == .roadwarden else { return }
    let arrival = Date(timeIntervalSince1970: floor(receivedAt.timeIntervalSince1970 * 1_000) / 1_000)
    var rewards = [SessionDropItemPayload(itemID: generated.lampGrade.itemID.rawValue, quantity: 1)]
    if let item = generated.cosmeticItemID { rewards.append(.init(itemID: item.rawValue, quantity: 1)) }
    let frozen = RandomEventPayload(id: 0, visitorID: generated.visitorID, templateID: generated.templateID,
        params: generated.params, conditionText: generated.conditionText, pitch: generated.pitch,
        targetLevel: generated.targetLevel, lampGrade: generated.lampGrade, cosmeticAlreadyOwned: owned,
        arrivedAt: arrival, departsAt: RandomEventGenerator.departure(arrivedAt: arrival, rules: rules), completedAt: nil,
        reward: rewards, rewardWorkoutID: nil)
    try db.execute(sql: """
        INSERT INTO random_event(user_id, source_ref, arrived_at, payload_json) VALUES (?, ?, ?, ?)
        """, arguments: [user.rawValue, request.awardID, arrival.timeIntervalSince1970,
                           String(decoding: try APIJSONCoding.encode(frozen), as: UTF8.self)])
}
