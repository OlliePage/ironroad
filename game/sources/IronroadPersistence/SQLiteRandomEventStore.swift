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

/// Arrival payloads remain frozen. Only the best display progress changes,
/// in the existing score transaction; this table cannot grant a reward.
func migrateRandomEventProgress(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE random_event_progress (
            event_id INTEGER PRIMARY KEY NOT NULL REFERENCES random_event(id),
            user_id TEXT NOT NULL,
            progress INTEGER NOT NULL CHECK(progress >= 0)
        )
        """)
}

/// v111: which of the other Health visitors a player's phone can judge, one row
/// each, so that answering for one never moves another's date. The Roadwarden
/// keeps his own table, and a server put back to an earlier version still finds
/// it as it left it.
func migrateHealthVisitorCapability(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE random_event_visitor_capability (
            user_id TEXT NOT NULL,
            visitor_id TEXT NOT NULL,
            enabled INTEGER NOT NULL CHECK(enabled IN (0, 1)),
            enabled_at DOUBLE NOT NULL,
            PRIMARY KEY(user_id, visitor_id)
        )
        """)
}

/// Roadwarden-only capability boundary. Both composition and the phone must opt in.
/// Rewards use a dedicated ledger because a session_drop row can already be open,
/// and its unique workout/item key cannot represent two independent opening states.
/// The original lifting visitors need no phone capability. The smith requires
/// a phone that can show the terms and collect the player's decision.
public struct SQLiteRandomEventStore: RandomEventStore {
    private let database: IronroadDatabase
    private let enabled: Bool
    private let liftingVisitorsEnabled: Bool
    /// The Floating Llama, the Stoker and the Willow.
    private let healthVisitorsEnabled: Bool
    private let rookVisitsEnabled: Bool

    public init(database: IronroadDatabase, enabled: Bool = false, liftingVisitorsEnabled: Bool = false,
                healthVisitorsEnabled: Bool = false, rookVisitsEnabled: Bool = false) {
        self.rookVisitsEnabled = rookVisitsEnabled
        self.database = database
        self.enabled = enabled
        self.liftingVisitorsEnabled = liftingVisitorsEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
    }

    public func events(at date: Date, for user: UserID) async throws -> RandomEventsPayload {
        try validateEventDate(date)
        return try await database.writer.read { db in
            let judged = try judgedHealthVisitors(roadwarden: enabled, others: healthVisitorsEnabled, in: db, for: user)
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM random_event WHERE user_id = ?
                ORDER BY arrived_at DESC, id DESC
                """, arguments: [user.rawValue])
            let payloads = try rows.map { try readRandomEvent($0, in: db, for: user) }
            // A visit the player was never allowed to see (its path's
            // capability or flag was off, or still is) must not surface
            // later either as active or as a farewell — the same gate
            // `active` already applies.
            let registered = try rookVisitsEnabled ? RookVisitPool.registered(in: db, for: user) : nil
            let rivalActive = try registered == true && SQLiteRivalProfileStore.settings(db, user).state == .active
            func visible(_ event: RandomEventPayload) -> Bool {
                if event.visitorID == .rook {
                    guard rivalActive, let visit = event.rook else { return false }
                    return visit.scene == .road ? judged[.roadwarden] != nil : liftingVisitorsEnabled
                }
                return RandomEventVisitors.visitor(for: event.visitorID).path == .serverTrace
                    ? liftingVisitorsEnabled : judged[event.visitorID] != nil
            }
            let active = payloads.first { event in
                guard event.completedAt == nil, event.arrivedAt <= date,
                      event.departsAt.map({ date < $0 }) ?? true else { return false }
                return visible(event)
            }
            var departed: [RandomEventPayload] = []
            var past: [RandomEventPastVisit] = []
            for event in payloads where visible(event) && (event.completedAt != nil || event.hasDeparted(at: date)) {
                let best = try bestAttempt(during: event, in: db, for: user)
                let visit = event.reaching(best.reached)
                if visit.completedAt == nil { departed.append(visit) }
                if let kept = RandomEventPastVisit(visit, reachedMinutes: best.minutes, at: date) { past.append(kept) }
            }
            let smithEnabled: Bool? = liftingVisitorsEnabled ? try smithEnabledSince(in: db, for: user) != nil : nil
            // A current visit, an unseen reward or a farewell can show Rook.
            // Historical marks and visitors hidden by settings need no body.
            let showsRival = rivalActive && (active?.rook != nil || payloads.contains {
                $0.rook != nil && $0.seenAt == nil && ($0.completedAt != nil || $0.hasDeparted(at: date)) && visible($0)
            })
            return RandomEventsPayload(enabled: judged[.roadwarden] != nil, active: active,
                completed: payloads.filter { $0.completedAt != nil }, departed: departed, serverNow: date,
                liftingEnabled: liftingVisitorsEnabled, healthVisitors: healthVisitorsEnabled
                    ? Dictionary(uniqueKeysWithValues: RandomEventVisitors.healthMinutes.map { ($0, judged[$0] != nil) }) : nil,
                records: RandomEventVisitorRecord.all(in: past),
                smithWager: smithEnabled == true ? try latestSmithWager(at: date, hidingSeen: true, in: db, for: user) : nil,
                smithEnabled: smithEnabled, rookEnabled: registered,
                plumKnot: rivalActive ? try plumKnotState(in: db, for: user) : nil,
                rivalBody: showsRival ? RivalCalendar.visitBody(in: db, for: user) : nil)
        }
    }

    public func setCapability(_ request: RandomEventCapabilityRequest, at date: Date, for user: UserID) async throws {
        try validateEventDate(date)
        let others = request.answers.filter { $0.key != .roadwarden }
        // Switched off, the new visitors are refused as an older server refuses them.
        guard healthVisitorsEnabled || others.isEmpty,
              liftingVisitorsEnabled || request.smithWager == nil,
              rookVisitsEnabled || request.rookVisits == nil else { throw RandomEventStoreError.unavailable }
        let capabilities = request.rookVisits.map { others.merging([.rook: $0]) { _, value in value } } ?? others
        try await database.writer.write { db in
            if let smith = request.smithWager {
                try db.execute(sql: """
                    INSERT INTO smith_wager_capability(user_id, enabled_at) VALUES (?, ?)
                    ON CONFLICT(user_id) DO UPDATE SET enabled_at = excluded.enabled_at
                    WHERE smith_wager_capability.enabled_at IS NULL OR excluded.enabled_at IS NULL
                    """, arguments: [user.rawValue, smith ? date.timeIntervalSince1970 : nil])
            }
            if let roadwardenHealth = request.roadwardenHealth {
                try db.execute(sql: """
                    INSERT INTO random_event_capability(user_id, enabled, enabled_at) VALUES (?, ?, ?)
                    ON CONFLICT(user_id) DO UPDATE SET enabled = excluded.enabled,
                        enabled_at = CASE WHEN random_event_capability.enabled = excluded.enabled
                            THEN random_event_capability.enabled_at ELSE excluded.enabled_at END
                    """, arguments: [user.rawValue, roadwardenHealth, date.timeIntervalSince1970])
            }
            for (visitorID, isJudged) in capabilities {
                try db.execute(sql: """
                    INSERT INTO random_event_visitor_capability(user_id, visitor_id, enabled, enabled_at) VALUES (?, ?, ?, ?)
                    ON CONFLICT(user_id, visitor_id) DO UPDATE SET enabled = excluded.enabled,
                        enabled_at = CASE WHEN random_event_visitor_capability.enabled = excluded.enabled
                            THEN random_event_visitor_capability.enabled_at ELSE excluded.enabled_at END
                    """, arguments: [user.rawValue, visitorID.rawValue, isJudged, date.timeIntervalSince1970])
            }
        }
    }

    public func replyToRook(_ request: RookVisitReply, at date: Date, for user: UserID) async throws -> RandomEventPayload {
        try validateEventDate(date)
        guard rookVisitsEnabled, liftingVisitorsEnabled else { throw RandomEventStoreError.unavailable }
        return try await database.writer.write { db in
            guard try RookVisitPool.registered(in: db, for: user),
                  try SQLiteRivalProfileStore.settings(db, user).state == .active,
                  let row = try Row.fetchOne(db, sql: "SELECT * FROM random_event WHERE id = ? AND user_id = ?",
                                             arguments: [request.id, user.rawValue]) else { throw RandomEventStoreError.notFound }
            let event = try readRandomEvent(row, in: db, for: user)
            guard var visit = event.rook, visit.scene == .inn else { throw RandomEventStoreError.notFound }
            if !visit.needsReply {
                guard visit.stretch == request.stretch else { throw RandomEventStoreError.conflict }
                return event
            }
            guard event.arrivedAt <= date, !event.hasDeparted(at: date), event.completedAt == nil else {
                throw RandomEventStoreError.conflict
            }
            visit.reply(stretch: request.stretch, at: date)
            return try visit.save(event, grade: request.stretch ? event.lampGrade.next : event.lampGrade, in: db, for: user)
        }
    }

    public func decideSmithWager(_ request: SmithWagerDecision, at date: Date, for user: UserID) async throws -> SmithWager {
        try validateEventDate(date)
        guard liftingVisitorsEnabled else { throw RandomEventStoreError.unavailable }
        return try await database.writer.write { db in
            try recordSmithDecision(request, at: date, in: db, for: user)
        }
    }

    public func markSmithFarewell(_ request: SmithFarewellRequest, at date: Date, for user: UserID) async throws -> SmithFarewellRequest {
        try validateEventDate(date)
        guard liftingVisitorsEnabled else { throw RandomEventStoreError.unavailable }
        return try await database.writer.write { db in
            try recordSmithFarewell(request, at: date, in: db, for: user)
        }
    }

    public func complete(eventID: Int64, request: RandomEventCompletionRequest, at date: Date,
                         for user: UserID) async throws -> RandomEventCompletionReceipt {
        try validateEventDate(date)
        guard enabled || healthVisitorsEnabled else { throw RandomEventStoreError.unavailable }
        return try await database.writer.write { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM random_event WHERE id = ? AND user_id = ?",
                arguments: [eventID, user.rawValue]) else { throw RandomEventStoreError.notFound }
            let event = try readRandomEvent(row, in: db, for: user)
            guard event.visitorID != .rook else { throw RandomEventStoreError.invalidEvidence }
            // Each visitor's own switch decides, the Roadwarden's for the rest.
            let isMinutes = RandomEventVisitors.healthMinutes.contains(event.visitorID)
            guard isMinutes ? healthVisitorsEnabled : enabled else { throw RandomEventStoreError.unavailable }
            let canonical = String(decoding: try APIJSONCoding.encode(request), as: UTF8.self)
            if let saved = row["claim_json"] as String? {
                guard try saved == canonical || claimsTheSameOuting(request, asSaved: saved) else { throw RandomEventStoreError.conflict }
                return RandomEventCompletionReceipt(eventID: eventID, duplicate: true, rewardWorkoutID: request.awardID)
            }
            let judged = try judgedHealthVisitors(roadwarden: enabled, others: healthVisitorsEnabled, in: db, for: user)
            guard judged[isMinutes ? event.visitorID : .roadwarden] != nil else { throw RandomEventStoreError.unavailable }
            let sourceRef: String = row["source_ref"]
            guard request.formulaVersion == 1, request.satisfied,
                  DerivedAwards.isDerivedAwardID(request.awardID), request.awardID != sourceRef,
                  request.startedAt.timeIntervalSince1970.isFinite, request.endedAt.timeIntervalSince1970.isFinite,
                  request.startedAt >= event.arrivedAt, request.endedAt > request.startedAt,
                  request.endedAt <= date.addingTimeInterval(DerivedAwardConstants.default.maximumFutureSkewSeconds),
                  event.departsAt.map({ request.endedAt < $0 }) ?? true
            else { throw RandomEventStoreError.invalidEvidence }
            let isProven: Bool
            switch event.visitorID {
            case .roadwarden: isProven = try provesDistance(request, for: event, in: db, for: user)
            case .floatingLlama, .stoker, .willow: isProven = try provesMinutes(request, for: event, in: db, for: user)
            case .rook, .quarryman, .ironbelly: isProven = false
            }
            guard isProven else { throw RandomEventStoreError.invalidEvidence }
            // The judgement happened within the visit. A delayed, unchanged offline
            // submission may finish afterwards; it never changes that original window.
            // Another expired visit can complete late after this reward was frozen.
            // Recheck inside this transaction so even worn cosmetics remain once-only.
            let cosmeticID = RandomEventVisitors.visitor(for: event.visitorID).cosmeticItemID.rawValue
            let cosmeticOwned = try randomEventCosmeticOwned(in: db, for: user, visitor: event.visitorID)
            for item in event.reward where item.itemID != cosmeticID || !cosmeticOwned {
                try bagAdjust(db, item: ItemID(rawValue: item.itemID), by: item.quantity, at: date, for: user)
                try db.execute(sql: """
                    INSERT INTO random_event_reward(event_id, user_id, proof_award_id, item_id, quantity, granted_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """, arguments: [eventID, user.rawValue, request.awardID, item.itemID, item.quantity,
                                       date.timeIntervalSince1970])
            }
            try db.execute(sql: """
                UPDATE random_event SET completed_at = ?, completed_ref = ?, claim_json = ?, seen_at = NULL
                WHERE id = ? AND user_id = ? AND completed_at IS NULL
                """, arguments: [date.timeIntervalSince1970, request.awardID, canonical, eventID, user.rawValue])
            return RandomEventCompletionReceipt(eventID: eventID, duplicate: false, rewardWorkoutID: request.awardID)
        }
    }

    /// Not behind the server's flag: a granted reward outlives it, so its mark must too.
    public func markSeen(eventID: Int64, rewarded: Bool, at date: Date,
                         for user: UserID) async throws -> RandomEventSeenReceipt {
        try validateEventDate(date)
        return try await database.writer.write { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM random_event WHERE id = ? AND user_id = ?",
                arguments: [eventID, user.rawValue]) else { throw RandomEventStoreError.notFound }
            let event = try readRandomEvent(row, in: db, for: user)
            // A farewell said just before a late proof lands must not hide the reward.
            guard rewarded ? event.completedAt != nil : event.hasDeparted(at: date) else {
                return RandomEventSeenReceipt(eventID: eventID, seenAt: nil)
            }
            if let seenAt = event.seenAt { return RandomEventSeenReceipt(eventID: eventID, seenAt: seenAt) }
            try db.execute(sql: "UPDATE random_event SET seen_at = ? WHERE id = ? AND user_id = ?",
                arguments: [date.timeIntervalSince1970, eventID, user.rawValue])
            return RandomEventSeenReceipt(eventID: eventID, seenAt: date)
        }
    }
}

/// Whether this claim is for the outing that already finished the visit, as
/// when a second device sends its own copy: the same judgement at the same
/// times. The award it names is the other device's own.
private func claimsTheSameOuting(_ request: RandomEventCompletionRequest, asSaved json: String) throws -> Bool {
    let saved = try APIJSONCoding.decode(RandomEventCompletionRequest.self, from: Data(json.utf8))
    return DerivedAwards.isDerivedAwardID(request.awardID)
        && request.formulaVersion == saved.formulaVersion && request.satisfied == saved.satisfied
        && withinSameOutingSeconds(request.startedAt, saved.startedAt) && withinSameOutingSeconds(request.endedAt, saved.endedAt)
}

/// The Roadwarden's proof: an Endurance outing the server has paid, inside the
/// visit. The distance itself is the phone's word; nothing raw comes here.
private func provesDistance(_ request: RandomEventCompletionRequest, for event: RandomEventPayload,
                            in db: Database, for user: UserID) throws -> Bool {
    guard event.params.skill == .endurance, [.distanceOuting, .pacedDistance].contains(event.templateID) else { return false }
    // A legacy Health award proves completion first; stage 3, Task 4 adds a
    // second, independent proof so a Health *activity* (no `derived_award` row
    // at all) can complete the same visit, using the `derived-<uuid>` id the
    // phone's `RandomEventHealthProof` already sends today.
    let legacyProof = try Row.fetchOne(db, sql: """
        SELECT source, skill, occurred_at FROM derived_award
        WHERE user_id = ? AND award_id = ? AND xp > 0
          AND NOT EXISTS(SELECT 1 FROM workout_log w WHERE w.user_id = derived_award.user_id
              AND w.workout_id = derived_award.award_id AND w.deleted_at IS NOT NULL)
        """, arguments: [user.rawValue, request.awardID])
    let legacyProofSatisfies = legacyProof.map {
        ($0["source"] as String) == "healthkit.workout.endurance"
            && ($0["skill"] as String) == Skill.endurance.rawValue
            && abs(($0["occurred_at"] as Double) - request.endedAt.timeIntervalSince1970) < 0.001
    } ?? false
    if legacyProofSatisfies { return true }
    return try outingRecordIDs(claimedBy: request, in: db, for: user)
        .contains { try outingWasDuring(event, recordID: $0, endedAt: request.endedAt, in: db, for: user) }
}

/// The other Health visitors' proof: one sitting the server has paid, inside
/// the visit and long enough. The server holds these minutes itself, so it
/// judges them again rather than take the phone's word, and one sitting never
/// finishes two visits.
private func provesMinutes(_ request: RandomEventCompletionRequest, for event: RandomEventPayload,
                           in db: Database, for user: UserID) throws -> Bool {
    let isUsed = try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM random_event WHERE user_id = ? AND completed_ref = ? AND id <> ?)
        """, arguments: [user.rawValue, request.awardID, event.id]) ?? false
    guard !isUsed, let sitting = try event.visitorID == .floatingLlama
        ? mindfulSitting(claimedBy: request, in: db, for: user)
        : outingMinutes(claimedBy: request, in: db, for: user) else { return false }
    return sitting.startedAt >= event.arrivedAt.timeIntervalSince1970 - 0.001
        && event.departsAt.map({ sitting.endedAt < $0.timeIntervalSince1970 }) ?? true
        && RandomEventJudge.evaluate(templateID: event.templateID, params: event.params,
                                     outing: RandomEventOuting(skill: sitting.skill, seconds: sitting.seconds)).satisfied
}

/// One sitting as the server recorded it.
private struct RecordedSitting {
    let skill: Skill
    let startedAt: Double
    let endedAt: Double
    let seconds: Double
}

/// The mindful sitting at the claim's times. One award is one sitting, and it
/// keeps when it began and how many of its minutes counted, so a day's total
/// can never pass as one. An award that kept neither, from before
/// `v93-mindful-sitting`, shows no sitting at all, and one that says it is
/// longer than its own times is not believed.
private func mindfulSitting(claimedBy request: RandomEventCompletionRequest,
                            in db: Database, for user: UserID) throws -> RecordedSitting? {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT award.started_at, award.occurred_at, award.credited_minutes FROM derived_award award
        WHERE award.user_id = ? AND award.source = 'healthkit.mindful-minutes' AND award.skill = ? AND award.xp > 0
          AND award.credited_minutes > 0
          AND award.started_at BETWEEN ? AND ? AND award.occurred_at BETWEEN ? AND ?
          AND NOT EXISTS(SELECT 1 FROM workout_log log WHERE log.user_id = award.user_id
              AND log.workout_id = award.award_id AND log.deleted_at IS NOT NULL)
        ORDER BY award.award_id = ? DESC, award.received_at LIMIT 1
        """, arguments: [user.rawValue, Skill.prayer.rawValue,
                         request.startedAt.timeIntervalSince1970 - sameOutingSeconds, request.startedAt.timeIntervalSince1970 + sameOutingSeconds,
                         request.endedAt.timeIntervalSince1970 - sameOutingSeconds, request.endedAt.timeIntervalSince1970 + sameOutingSeconds,
                         request.awardID]) else { return nil }
    let startedAt: Double = row["started_at"], endedAt: Double = row["occurred_at"]
    let seconds = (row["credited_minutes"] as Double) * 60
    guard seconds <= endedAt - startedAt + 1 else { return nil }
    return RecordedSitting(skill: .prayer, startedAt: startedAt, endedAt: endedAt, seconds: seconds)
}

/// The recorded outing at the claim's times, whichever device sent it, with its
/// active time and the one skill it was mostly for. An outing that scored as an
/// older award kept no length, so it proves nothing.
private func outingMinutes(claimedBy request: RandomEventCompletionRequest,
                           in db: Database, for user: UserID) throws -> RecordedSitting? {
    for recordID in try outingRecordIDs(claimedBy: request, in: db, for: user) {
        guard let outing = try Row.fetchOne(db, sql: """
            SELECT r.activity_id, r.window_start, r.occurred_at,
                   COALESCE(r.active_seconds, r.elapsed_seconds, r.window_end - r.window_start) AS seconds
            FROM activity_record r
            JOIN activity a ON a.user_id = r.user_id AND a.activity_id = r.activity_id
            WHERE r.user_id = ? AND r.record_id = ? AND r.source = 'health'
              AND r.link_state IN ('founding', 'linked', 'separated') AND NOT \(activityIsDeletedSQL("a"))
            """, arguments: [user.rawValue, recordID]) else { continue }
        let endedAt: Double = outing["occurred_at"], startedAt: Double = outing["window_start"]
        guard withinSameOutingSeconds(Date(timeIntervalSince1970: endedAt), request.endedAt),
              withinSameOutingSeconds(Date(timeIntervalSince1970: startedAt), request.startedAt) else { continue }
        let paid = try skillsPaid(byActivity: outing["activity_id"], in: db, for: user)
        guard let skill = RandomEventOuting.mainSkill(paying: paid) else { continue }
        return RecordedSitting(skill: skill, startedAt: startedAt, endedAt: endedAt, seconds: outing["seconds"])
    }
    return nil
}

private func skillsPaid(byActivity activityID: String, in db: Database, for user: UserID) throws -> [Skill: Double] {
    try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
                     arguments: [user.rawValue, activityID])
        .reduce(into: [Skill: Double]()) { paid, row in
            if let skill = Skill(rawValue: row["skill"] as String) { paid[skill] = row["base_xp"] }
        }
}

/// The most that was done of what a visitor asked, in one go, inside the visit.
/// For a lifting visitor it was kept as each workout was scored. For the others
/// it is read from the outings and sittings the server recorded, by the rule
/// that judges a claim. Zero only when nothing was done; nil when something was
/// and its size was never sent. `minutes` is the quickest time for a paced
/// distance that was covered.
private func bestAttempt(during event: RandomEventPayload, in db: Database,
                         for user: UserID) throws -> (reached: Int?, minutes: Int?) {
    guard let departsAt = event.departsAt else { return (event.progress, nil) }
    let window: StatementArguments = [user.rawValue, event.arrivedAt.timeIntervalSince1970 - 0.001, departsAt.timeIntervalSince1970]
    guard RandomEventVisitors.visitor(for: event.visitorID).path == .deviceHealth else {
        if let progress = event.progress { return (progress, nil) }
        // Scored while the visitors were switched off, so nobody looked.
        let wasTried = try Bool.fetchOne(db, sql: """
            SELECT EXISTS(SELECT 1 FROM workout_log log
                WHERE log.user_id = ? AND COALESCE(log.started_at, log.ended_at) >= ? AND log.ended_at < ? AND log.deleted_at IS NULL
                  AND EXISTS(SELECT 1 FROM workout_set effort
                      WHERE effort.workout_id = log.workout_id AND effort.user_id = log.user_id AND effort.is_scored = 1))
            """, arguments: window) ?? false
        return (wasTried ? nil : 0, nil)
    }
    guard let skill = event.params.skill else { return (nil, nil) }
    let outings = try skill == .prayer ? mindfulSittings(in: window, in: db)
        : recordedOutings(for: skill, in: window, in: db, for: user)
    let reached = outings.map {
        RandomEventJudge.evaluate(templateID: event.templateID, params: event.params, outing: $0).progress
    }.max() ?? 0
    if reached == 0 {
        // An outing that paid Endurance and sent no distance is not nothing.
        let sentNoDistance = skill == .endurance && !outings.isEmpty
        let isUnknown = try sentNoDistance || hasAwardOfUnknownSize(for: skill, in: window, in: db)
        return (isUnknown ? nil : 0, nil)
    }
    guard event.templateID == .pacedDistance else { return (reached, nil) }
    let times = outings.filter { ($0.distanceMetres ?? 0) >= Double(event.params.target) }.map(\.minutes)
    return (reached, times.min().map { Int($0.rounded(.up)) })
}

/// `window` is the player, the arrival and the departure, in that order.
private func mindfulSittings(in window: StatementArguments, in db: Database) throws -> [RandomEventOuting] {
    try Double.fetchAll(db, sql: """
        SELECT award.credited_minutes FROM derived_award award
        WHERE award.user_id = ? AND award.started_at >= ? AND award.occurred_at < ?
          AND award.source = 'healthkit.mindful-minutes' AND award.xp > 0 AND award.credited_minutes > 0
          AND award.credited_minutes * 60 <= award.occurred_at - award.started_at + 1
          AND NOT EXISTS(SELECT 1 FROM workout_log log WHERE log.user_id = award.user_id
              AND log.workout_id = award.award_id AND log.deleted_at IS NOT NULL)
        """, arguments: window).map { RandomEventOuting(skill: .prayer, seconds: $0 * 60) }
}

/// Distance counts whenever an outing paid Endurance. Minutes count for the one
/// skill the outing was mostly for.
private func recordedOutings(for skill: Skill, in window: StatementArguments, in db: Database,
                             for user: UserID) throws -> [RandomEventOuting] {
    let rows = try Row.fetchAll(db, sql: """
        SELECT r.activity_id, r.distance_metres,
               COALESCE(r.active_seconds, r.elapsed_seconds, r.window_end - r.window_start) AS seconds
        FROM activity_record r
        JOIN activity a ON a.user_id = r.user_id AND a.activity_id = r.activity_id
        WHERE r.user_id = ? AND r.window_start >= ? AND r.occurred_at < ? AND r.source = 'health'
          AND r.link_state IN ('founding', 'linked', 'separated') AND NOT \(activityIsDeletedSQL("a"))
        """, arguments: window)
    var outings: [RandomEventOuting] = []
    for row in rows {
        let paid = try skillsPaid(byActivity: row["activity_id"], in: db, for: user)
        let seconds: Double = row["seconds"]
        if skill == .endurance {
            guard let xp = paid[.endurance], xp > 0 else { continue }
            outings.append(RandomEventOuting(skill: skill, minutes: seconds / 60, distanceMetres: row["distance_metres"]))
        } else if RandomEventOuting.mainSkill(paying: paid) == skill {
            outings.append(RandomEventOuting(skill: skill, seconds: seconds))
        }
    }
    return outings
}

/// Whether an older app sent an award for this skill inside the visit, which
/// says that something was done and not how much.
private func hasAwardOfUnknownSize(for skill: Skill, in window: StatementArguments, in db: Database) throws -> Bool {
    try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM derived_award award
            WHERE award.user_id = ? AND award.occurred_at > ? + 0.002 AND award.occurred_at < ?
              AND award.skill = ? AND award.xp > 0 AND award.credited_minutes IS NULL
              AND NOT EXISTS(SELECT 1 FROM workout_log log WHERE log.user_id = award.user_id
                  AND log.workout_id = award.award_id AND log.deleted_at IS NOT NULL))
        """, arguments: window + [skill.rawValue]) ?? false
}

/// The record a claim names, or the same outing under another device's ID. The
/// claim does not say what kind of outing it was, so each kind is looked for.
private func outingRecordIDs(claimedBy request: RandomEventCompletionRequest,
                             in db: Database, for user: UserID) throws -> [String] {
    // `DerivedAwards.isDerivedAwardID` already required the `derived-` prefix.
    let recordID = ActivityAwards.healthRecordID(
        workoutUUID: String(request.awardID.dropFirst(DerivedAwardConstants.awardIDPrefix.count)))
    let isRecorded = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM activity_record WHERE user_id = ? AND record_id = ?)",
                                       arguments: [user.rawValue, recordID]) ?? false
    return isRecorded ? [recordID] : try ActivityType.allCases.compactMap {
        try sameOuting(activity: $0, start: request.startedAt, end: request.endedAt, distanceMetres: nil, for: user, in: db)
    }
}

/// Whether a recorded outing paid Endurance and was during the visit. The
/// record's own times decide that; the claim is only the device's word, and its
/// end need only be near enough to be the same outing's.
///
/// Review finding 3 (PR #187, 28 Sep 2026): compare against the Health record's
/// own occurred_at (`r`), not the activity's (`a`). For a Hevy-founded activity
/// the two differ -- `a.occurred_at` is the founding Hevy workout's end and
/// never moves (D5) -- so matching on it made the phone's own proof (which sends
/// the Health workout's own end, `PhoneRandomEventStore.swift`) fail for exactly
/// the activities this feature exists to complete. `separated` joins
/// `founding`/`linked`: settlement's own `pays()` (see
/// `SQLiteActivitySettlement.swift`) arrives the Roadwarden for a separated
/// record's own activity too, so completion must accept it on the same terms.
private func outingWasDuring(_ event: RandomEventPayload, recordID: String, endedAt: Date,
                             in db: Database, for user: UserID) throws -> Bool {
    guard let outing = try Row.fetchOne(db, sql: """
        SELECT r.window_start, r.occurred_at, s.base_xp
        FROM activity_record r
        JOIN activity a ON a.user_id = r.user_id AND a.activity_id = r.activity_id
        JOIN activity_award_skill s ON s.user_id = a.user_id AND s.activity_id = a.activity_id AND s.skill = ?
        WHERE r.user_id = ? AND r.record_id = ? AND r.link_state IN ('founding', 'linked', 'separated')
          AND NOT \(activityIsDeletedSQL("a"))
        """, arguments: [Skill.endurance.rawValue, user.rawValue, recordID]) else { return false }
    let ended = Date(timeIntervalSince1970: outing["occurred_at"])
    return (outing["base_xp"] as Double) > 0
        && (outing["window_start"] as Double) >= event.arrivedAt.timeIntervalSince1970 - 0.001
        && event.departsAt.map({ ended < $0 }) ?? true
        && withinSameOutingSeconds(ended, endedAt)
}

private func validateEventDate(_ date: Date) throws {
    guard date.timeIntervalSince1970.isFinite else { throw RandomEventStoreError.invalidEvidence }
}

func randomEventCapability(in db: Database, for user: UserID) throws -> Double? {
    try Double.fetchOne(db, sql: "SELECT enabled_at FROM random_event_capability WHERE user_id = ? AND enabled = 1",
        arguments: [user.rawValue])
}

/// The Health visitors that are switched on and that this player's phone has
/// said it can judge, each with when it first said so.
private func judgedHealthVisitors(roadwarden: Bool, others: Bool,
                                  in db: Database, for user: UserID) throws -> [RandomEventVisitorID: Double] {
    var judged: [RandomEventVisitorID: Double] = [:]
    if roadwarden { judged[.roadwarden] = try randomEventCapability(in: db, for: user) }
    guard others else { return judged }
    for row in try Row.fetchAll(db, sql: """
        SELECT visitor_id, enabled_at FROM random_event_visitor_capability WHERE user_id = ? AND enabled = 1
        """, arguments: [user.rawValue]) {
        guard let visitorID = RandomEventVisitorID(rawValue: row["visitor_id"] as String),
              RandomEventVisitors.healthMinutes.contains(visitorID) else { continue }
        judged[visitorID] = row["enabled_at"]
    }
    return judged
}

/// Worn copies stay in `bag_item`, so this covers them too.
private func randomEventCosmeticOwned(in db: Database, for user: UserID,
                                      visitor: RandomEventVisitorID = .roadwarden) throws -> Bool {
    try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM bag_item WHERE user_id = ? AND item_id = ? AND quantity > 0)",
        arguments: [user.rawValue, RandomEventVisitors.visitor(for: visitor).cosmeticItemID.rawValue]) ?? false
}

func readRandomEvent(_ row: Row, in db: Database, for user: UserID) throws -> RandomEventPayload {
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
        lampGrade: frozen.lampGrade,
        cosmeticAlreadyOwned: frozen.rook != nil ? false : try randomEventCosmeticOwned(in: db, for: user, visitor: frozen.visitorID),
        arrivedAt: frozen.arrivedAt, departsAt: frozen.departsAt, completedAt: completed,
        reward: rewards, rewardWorkoutID: row["completed_ref"],
        progress: try frozen.rook?.progress ?? Int.fetchOne(db, sql: "SELECT progress FROM random_event_progress WHERE event_id = ? AND user_id = ?",
            arguments: [row["id"] as Int64, user.rawValue]),
        seenAt: (row["seen_at"] as Double?).map(Date.init(timeIntervalSince1970:)), rook: frozen.rook)
}

/// Runs only inside the successful derived-award transaction, after
/// projection. A thin wrapper over `issueRoadwardenAfterHealthSession`
/// (stage 3, Task 4), kept so every existing call site and test still reads
/// the legacy request's own fields: a legacy Health award arrives here only
/// when it is an Endurance award from the endurance-workout source.
func issueRoadwardenAfterDerivedAward(_ request: DerivedAwardRequest, receivedAt: Date,
                                     rules: RandomEventRules, in db: Database, for user: UserID) throws {
    try rules.validate()
    guard request.skill == .endurance, request.source == "healthkit.workout.endurance" else { return }
    try issueRoadwardenAfterHealthSession(proofID: request.awardID, enduranceBaseXP: request.xp,
                                          occurredAt: request.occurredAt, receivedAt: receivedAt,
                                          rules: rules, in: db, for: user)
}

/// A narrow context offers only Roadwarden while retaining the shared
/// arrival, cadence, target, stretch and reward rules. No other visitor is
/// activated. Generalised (stage 3, Task 4) so both the legacy derived-award
/// path and stage 4's activity settlement can trigger an arrival from the
/// same rules, keyed to whichever session's id is the arrival's `sourceRef`.
func issueRoadwardenAfterHealthSession(proofID: String, enduranceBaseXP: Double, occurredAt: Date, receivedAt: Date,
                                       rules: RandomEventRules, in db: Database, for user: UserID) throws {
    try rules.validate()
    guard enduranceBaseXP > 0,
          let enabledAt = try randomEventCapability(in: db, for: user),
          occurredAt.timeIntervalSince1970 >= enabledAt,
          occurredAt >= receivedAt.addingTimeInterval(-rules.historyDays * RandomEventRules.secondsPerDay)
    else { return }
    try drawHealthVisitor(proofID: proofID, at: receivedAt, rules: rules, roadEnabled: true, in: db, for: user) { [.endurance] }
}

/// A Health session with the other Health visitors switched on: one draw among
/// those the phone can judge, `skills` being what the session paid for.
///
/// - Only a session that trained one of their skills draws at all. With the
///   Roadwarden alone that is an Endurance session and no other, and the visit
///   that comes is the one `issueRoadwardenAfterHealthSession` would have sent.
/// - A visitor is offered when their skill was trained inside the history
///   window, whichever session of it that was, as the lifting visitors are.
/// - One that the phone could not yet judge when this session ended is not
///   offered, however late the session arrives.
func issueHealthVisitorAfterHealthSession(proofID: String, skills: Set<Skill>, occurredAt: Date, receivedAt: Date,
                                          rules: HealthSessionRewardRules, in db: Database, for user: UserID) throws {
    let eventRules = rules.randomEventRules
    try eventRules.validate()
    let windowStart = receivedAt.addingTimeInterval(-eventRules.historyDays * RandomEventRules.secondsPerDay)
    let offered = try judgedHealthVisitors(roadwarden: rules.randomEventsEnabled, others: rules.healthVisitorsEnabled, in: db, for: user)
        .filter { occurredAt.timeIntervalSince1970 >= $0.value }
        .reduce(into: Set<Skill>()) { $0.formUnion(RandomEventVisitors.visitor(for: $1.key).skills) }
    let ownSkills = offered.intersection(skills)
    guard !ownSkills.isEmpty, occurredAt >= windowStart else { return }
    try drawHealthVisitor(proofID: proofID, at: receivedAt, rules: eventRules, roadEnabled: offered.contains(.endurance), in: db, for: user) {
        let trained = try String.fetchAll(db, sql: """
            SELECT award.skill FROM derived_award award
            WHERE award.user_id = ? AND award.xp > 0 AND award.occurred_at BETWEEN ? AND ?
              AND NOT EXISTS(SELECT 1 FROM workout_log log WHERE log.user_id = award.user_id
                  AND log.workout_id = award.award_id AND log.deleted_at IS NOT NULL)
            UNION
            SELECT s.skill FROM activity_award_skill s
            JOIN activity a ON a.user_id = s.user_id AND a.activity_id = s.activity_id
            WHERE s.user_id = ? AND s.base_xp > 0 AND a.occurred_at BETWEEN ? AND ? AND NOT \(activityIsDeletedSQL("a"))
            """, arguments: [user.rawValue, windowStart.timeIntervalSince1970, max(receivedAt, occurredAt).timeIntervalSince1970,
                             user.rawValue, windowStart.timeIntervalSince1970, max(receivedAt, occurredAt).timeIntervalSince1970])
        return ownSkills.union(offered.intersection(trained.compactMap(Skill.init(rawValue:))))
    }
}

/// The one draw both of the above make. `offering` is asked only when somebody
/// is coming, for the skills whose visitor it may be.
private func drawHealthVisitor(proofID: String, at receivedAt: Date, rules: RandomEventRules,
                               roadEnabled: Bool, in db: Database, for user: UserID, offering skills: () throws -> Set<Skill>) throws {
    if rules.rookVisitsEnabled && roadEnabled {
        try judgeRookVisit(proof: proofID, now: receivedAt, in: db, for: user)
    }
    let rows = try Row.fetchAll(db, sql: "SELECT * FROM random_event WHERE user_id = ? ORDER BY arrived_at DESC",
        arguments: [user.rawValue])
    let events = try rows.map { try readRandomEvent($0, in: db, for: user) }
    let liveCount = events.filter { $0.completedAt == nil && ($0.departsAt.map { receivedAt < $0 } ?? true) }.count
    guard try smithAllowsArrival(at: receivedAt, rules: rules, in: db, for: user) else { return }
    var stream = RandomEventGenerator.stream(seed: FNV1a64.hash(user.rawValue.utf8), sourceRef: proofID)
    guard RandomEventGenerator.arrives(stream: &stream, liveEventCount: liveCount,
        lastArrivalAt: events.first?.arrivedAt, now: receivedAt, rules: rules) else { return }
    let totals = try readTotals(in: db, for: user)
    let owned = try ownedVisitorCosmetics(in: db, for: user)
    let context = RandomEventContext(levelsBySkill: Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) }),
        trainedSkills: try skills(), ownedCosmetics: owned, availablePaths: [.deviceHealth])
    let pool = try rules.rookVisitsEnabled && roadEnabled ? RookVisitPool.road(proof: proofID, at: receivedAt,
        since: receivedAt.addingTimeInterval(-rules.historyDays * RandomEventRules.secondsPerDay), in: db, for: user) : nil
    guard let generated = try drawOrdinaryOrOfferRook(pool, events: events, stream: &stream, context: context,
        rules: rules, proof: proofID, now: receivedAt, in: db, for: user) else { return }
    let isOwned = owned.contains(RandomEventVisitors.visitor(for: generated.visitorID).cosmeticItemID)
    _ = try insertRandomEvent(generated, sourceRef: proofID, at: receivedAt, cosmeticOwned: isOwned,
                              rules: rules, in: db, for: user)
}

/// Every visitor's keepsake the player already has, worn or not.
private func ownedVisitorCosmetics(in db: Database, for user: UserID) throws -> Set<ItemID> {
    let cosmetics = Set(RandomEventVisitors.all.map(\.cosmeticItemID))
    return Set(try String.fetchAll(db, sql: "SELECT item_id FROM bag_item WHERE user_id = ? AND quantity > 0",
        arguments: [user.rawValue]).map { ItemID(rawValue: $0) }).intersection(cosmetics)
}

/// Freezes a generated visit at its arrival, which is kept to whole
/// milliseconds so the column and the frozen payload's date agree exactly.
private func insertRandomEvent(_ generated: GeneratedRandomEvent, sourceRef: String, at now: Date, cosmeticOwned: Bool,
                               rules: RandomEventRules, in db: Database, for user: UserID) throws -> (id: Int64, arrivedAt: Date) {
    let arrival = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970 * 1_000) / 1_000)
    var rewards = [SessionDropItemPayload(itemID: generated.lampGrade.itemID.rawValue, quantity: 1)]
    if let item = generated.cosmeticItemID { rewards.append(.init(itemID: item.rawValue, quantity: 1)) }
    let frozen = RandomEventPayload(id: 0, visitorID: generated.visitorID, templateID: generated.templateID,
        params: generated.params, conditionText: generated.conditionText, pitch: generated.pitch,
        targetLevel: generated.targetLevel, lampGrade: generated.lampGrade, cosmeticAlreadyOwned: cosmeticOwned,
        arrivedAt: arrival, departsAt: RandomEventGenerator.departure(arrivedAt: arrival, rules: rules), completedAt: nil,
        reward: rewards, rewardWorkoutID: nil)
    try db.execute(sql: """
        INSERT INTO random_event(user_id, source_ref, arrived_at, payload_json) VALUES (?, ?, ?, ?)
        """, arguments: [user.rawValue, sourceRef, arrival.timeIntervalSince1970,
                           String(decoding: try APIJSONCoding.encode(frozen), as: UTF8.self)])
    return (db.lastInsertedRowID, arrival)
}

// MARK: - Lifting visitors (`it-random-events-server`)

/// v49: a lifting arrival's push, in the outbox's two-table shape. The notice
/// is the immutable event the worker reads its presentation from; the
/// delivery table copies the decay digest's, keyed to the notice.
func migrateVisitorArrivalPush(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    try db.execute(sql: """
        CREATE TABLE random_event_arrival_notice (
            user_id TEXT NOT NULL,
            event_id TEXT PRIMARY KEY NOT NULL CHECK (
                length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
                AND substr(event_id, 5) = lower(substr(event_id, 5))
                AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
            ),
            random_event_id INTEGER NOT NULL UNIQUE REFERENCES random_event (id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            finalized_at DOUBLE NOT NULL CHECK (finalized_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            presentation_json TEXT NOT NULL,
            UNIQUE (user_id, event_id)
        )
        """)
    try db.execute(sql: """
        CREATE TABLE random_event_push_delivery (
            user_id TEXT NOT NULL,
            delivery_id TEXT PRIMARY KEY NOT NULL
                CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
            event_id TEXT NOT NULL,
            installation_id TEXT NOT NULL,
            platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
            registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
            apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
            collapse_id TEXT NOT NULL CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
            state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
            attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
            created_at DOUBLE NOT NULL CHECK (created_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            due_at DOUBLE NOT NULL CHECK (due_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            expires_at DOUBLE NOT NULL CHECK (
                expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound) AND expires_at >= created_at
            ),
            lease_id TEXT,
            lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            completed_at DOUBLE CHECK (completed_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            provider_status INTEGER,
            failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
            failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256),
            FOREIGN KEY (user_id, event_id) REFERENCES random_event_arrival_notice (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            UNIQUE (event_id, installation_id, platform, registration_revision),
            CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
                OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
        )
        """)
    try db.execute(sql: "CREATE INDEX idx_random_event_push_delivery_due ON random_event_push_delivery (state, due_at, expires_at)")
}

/// Runs only inside the first score commit of a Hevy workout, after the clue
/// scrolls. A retried ingest never gets here (`claimAward` throws first) and
/// edits and deletions replay without calling it, so a visit is never
/// re-rolled or re-judged: its arrival, target and reward are world state
/// (decision 4). Judging comes first, so a visitor never completes on the
/// workout that summoned it.
func runLiftingVisitors(workout: WorkoutDetailPayload, occurredAt: Date, now: Date, rules: RandomEventRules,
                        bodyMassResolver: ProjectionBodyMassResolver, deliveryCreationEnabled: Bool,
                        in db: Database, for user: UserID) throws {
    try rules.validate()
    if try judgeSmithWager(workoutID: workout.id, now: now, in: db, for: user) { return }
    if rules.rookVisitsEnabled {
        try judgeRookVisit(proof: workout.id, workout: workout, now: now, in: db, for: user)
    }
    try judgeLiftingVisitors(workout: workout, occurredAt: occurredAt, now: now, in: db, for: user)
    try drawLiftingVisitor(workout: workout, occurredAt: occurredAt, now: now, rules: rules,
                           bodyMassResolver: bodyMassResolver, deliveryCreationEnabled: deliveryCreationEnabled,
                           in: db, for: user)
}

/// A sitting counts for a visit when it started at or after the arrival and
/// ended before the departure, whenever the server hears of it: a workout
/// delivered late still completes the visit it happened inside, as a late
/// Roadwarden proof does.
private func judgeLiftingVisitors(workout: WorkoutDetailPayload, occurredAt: Date, now: Date,
                                  in db: Database, for user: UserID) throws {
    let startedAt = workout.startedAt ?? occurredAt
    let session = RandomEventSession.from(workout: workout)
    let rows = try Row.fetchAll(db, sql: """
        SELECT * FROM random_event WHERE user_id = ? AND completed_at IS NULL AND source_ref <> ?
        ORDER BY arrived_at, id
        """, arguments: [user.rawValue, workout.id])
    for row in rows {
        let event = try readRandomEvent(row, in: db, for: user)
        guard event.visitorID != .rook, RandomEventVisitors.visitor(for: event.visitorID).path == .serverTrace,
              startedAt >= event.arrivedAt, event.departsAt.map({ occurredAt < $0 }) ?? true
        else { continue }
        let judgement = RandomEventJudge.evaluate(templateID: event.templateID, params: event.params, session: session)
        try db.execute(sql: """
            INSERT INTO random_event_progress(event_id, user_id, progress) VALUES (?, ?, ?)
            ON CONFLICT(event_id) DO UPDATE SET progress = MAX(progress, excluded.progress)
            """, arguments: [event.id, user.rawValue, max(0, judgement.progress)])
        guard judgement.satisfied else { continue }
        try db.execute(sql: """
            UPDATE random_event SET completed_at = ?, completed_ref = ?, seen_at = NULL
            WHERE id = ? AND user_id = ? AND completed_at IS NULL
            """, arguments: [now.timeIntervalSince1970, workout.id, event.id, user.rawValue])
        guard db.changesCount == 1 else { continue }
        // Frozen at arrival; the cosmetic may have been found since, and is
        // paid once however many visits offered it.
        let cosmeticID = RandomEventVisitors.visitor(for: event.visitorID).cosmeticItemID.rawValue
        let cosmeticOwned = try randomEventCosmeticOwned(in: db, for: user, visitor: event.visitorID)
        for item in event.reward where item.itemID != cosmeticID || !cosmeticOwned {
            try bagAdjust(db, item: ItemID(rawValue: item.itemID), by: item.quantity, at: now, for: user)
            try db.execute(sql: """
                INSERT INTO random_event_reward(event_id, user_id, proof_award_id, item_id, quantity, granted_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [event.id, user.rawValue, workout.id, item.itemID, item.quantity,
                                   now.timeIntervalSince1970])
        }
    }
}

/// The arrival draw, offering only the visitors the server can judge. The
/// one-live and five-day rules count every visitor, the Roadwarden included.
/// An imported workout older than the history window summons nobody, the
/// Roadwarden's own guard.
private func drawLiftingVisitor(workout: WorkoutDetailPayload, occurredAt: Date, now: Date, rules: RandomEventRules,
                                bodyMassResolver: ProjectionBodyMassResolver, deliveryCreationEnabled: Bool,
                                in db: Database, for user: UserID) throws {
    let workoutID = workout.id
    let windowStart = now.addingTimeInterval(-rules.historyDays * RandomEventRules.secondsPerDay)
    guard occurredAt >= windowStart else { return }
    let rows = try Row.fetchAll(db, sql: "SELECT * FROM random_event WHERE user_id = ? ORDER BY arrived_at DESC, id DESC",
        arguments: [user.rawValue])
    let events = try rows.map { try readRandomEvent($0, in: db, for: user) }
    let liveCount = events.filter { $0.completedAt == nil && ($0.departsAt.map { now < $0 } ?? true) }.count
    guard try smithAllowsArrival(at: now, rules: rules, in: db, for: user) else { return }
    var stream = RandomEventGenerator.stream(seed: FNV1a64.hash(user.rawValue.utf8), sourceRef: workoutID)
    guard RandomEventGenerator.arrives(stream: &stream, liveEventCount: liveCount,
        lastArrivalAt: events.first?.arrivedAt, now: now, rules: rules) else { return }
    if liveCount == 0, try offerSmithWager(workoutID: workoutID, occurredAt: occurredAt, now: now,
                                          rules: rules, in: db, for: user) { return }

    let history = try Row.fetchAll(db, sql: """
        SELECT xp.skill AS skill, MAX(COALESCE(ws.duration_seconds, 0) > 0) AS held
        FROM workout_set ws
        JOIN workout_set_xp xp
          ON xp.workout_id = ws.workout_id AND xp.exercise_index = ws.exercise_index AND xp.set_index = ws.set_index
        JOIN workout_log wl ON wl.workout_id = ws.workout_id AND wl.user_id = ws.user_id
        WHERE ws.user_id = ? AND ws.is_scored = 1 AND wl.deleted_at IS NULL
          AND wl.ended_at >= ? AND wl.ended_at <= ?
        GROUP BY xp.skill
        """, arguments: [user.rawValue, windowStart.timeIntervalSince1970,
                         max(now, occurredAt).timeIntervalSince1970])
    var trained: Set<Skill> = []
    var coreHoldSeen = false
    for row in history {
        guard let skill = Skill(rawValue: row["skill"] as String) else { continue }
        trained.insert(skill)
        if skill == .core, row["held"] as Bool { coreHoldSeen = true }
    }
    let owned = try ownedVisitorCosmetics(in: db, for: user)
    let context = RandomEventContext(
        levelsBySkill: Dictionary(uniqueKeysWithValues: try readTotals(in: db, for: user).map { ($0.skill, $0.level) }),
        trainedSkills: trained, coreHoldSeenInWindow: coreHoldSeen,
        bodyMassKilograms: try bodyMassResolver(db, now, user),
        ownedCosmetics: owned, availablePaths: [.serverTrace]
    )
    let pool = try rules.rookVisitsEnabled ? RookVisitPool.lifting(workout, at: now, since: windowStart,
        mass: context.bodyMassKilograms, events: events, in: db, for: user) : nil
    guard let generated = try drawOrdinaryOrOfferRook(pool, events: events, stream: &stream, context: context,
        rules: rules, proof: workoutID, now: now, in: db, for: user), generated.path == .serverTrace else { return }
    let cosmeticOwned = owned.contains(RandomEventVisitors.visitor(for: generated.visitorID).cosmeticItemID)
    let visit = try insertRandomEvent(generated, sourceRef: workoutID, at: now, cosmeticOwned: cosmeticOwned,
                                      rules: rules, in: db, for: user)
    try queueVisitorArrival(randomEventID: visit.id, visitorID: generated.visitorID, at: visit.arrivedAt,
                            deliveryCreationEnabled: deliveryCreationEnabled, in: db, for: user)
}

/// The notice is written for every lifting arrival; a push is queued to each
/// enabled device only when pushes are on and the player keeps the *Bonus
/// events* switch on. It lives the same 24 hours every outcome push does.
private func queueVisitorArrival(randomEventID: Int64, visitorID: RandomEventVisitorID, at arrival: Date,
                                 deliveryCreationEnabled: Bool, in db: Database, for user: UserID) throws {
    let presentation = try RandomEventArrivalContentV1.make(visitorID: visitorID)
    var eventID: String
    repeat {
        eventID = "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    } while try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM game_event WHERE event_id = ?)
            OR EXISTS (SELECT 1 FROM correction_event WHERE event_id = ?)
            OR EXISTS (SELECT 1 FROM decay_digest_event WHERE event_id = ?)
            OR EXISTS (SELECT 1 FROM random_event_arrival_notice WHERE event_id = ?)
        """, arguments: [eventID, eventID, eventID, eventID]) ?? false
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try db.execute(sql: """
        INSERT INTO random_event_arrival_notice (user_id, event_id, random_event_id, finalized_at, presentation_json)
        VALUES (?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, eventID, randomEventID, arrival.timeIntervalSince1970,
                         String(decoding: try encoder.encode(presentation), as: UTF8.self)])
    let preference = try Bool.fetchOne(db, sql: "SELECT bonus_events FROM notification_preference WHERE user_id = ? AND singleton_id = 1",
                                       arguments: [user.rawValue]) ?? NotificationPreferenceSet.defaults.bonusEvents
    guard deliveryCreationEnabled, preference else { return }
    let registrations = try Row.fetchAll(db, sql: """
        SELECT installation_id, platform, revision FROM device_push_registration
        WHERE user_id = ? AND enabled = 1 ORDER BY installation_id, platform
        """, arguments: [user.rawValue])
    for registration in registrations {
        try db.execute(sql: """
            INSERT INTO random_event_push_delivery (user_id, delivery_id, event_id, installation_id, platform,
                registration_revision, apns_id, collapse_id, state, attempts, created_at, due_at, expires_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', 0, ?, ?, ?)
            """, arguments: [user.rawValue, UUID().uuidString.lowercased(), eventID,
                registration["installation_id"] as String, registration["platform"] as String,
                registration["revision"] as Int, UUID().uuidString.lowercased(), eventID,
                arrival.timeIntervalSince1970, arrival.timeIntervalSince1970,
                arrival.addingTimeInterval(86_400).timeIntervalSince1970])
    }
}

func readStoredVisitorArrival(eventID: String, for user: UserID, from db: Database) throws -> WorkoutOutcomePresentationPayload? {
    guard let json = try String.fetchOne(db, sql: """
        SELECT presentation_json FROM random_event_arrival_notice WHERE user_id = ? AND event_id = ?
        """, arguments: [user.rawValue, eventID]) else { return nil }
    do {
        return try JSONDecoder().decode(WorkoutOutcomePresentationPayload.self, from: Data(json.utf8))
    } catch { throw WorkoutOutcomeStoreError.corruption }
}

private func drawOrdinaryOrOfferRook(_ pool: RookVisitPool?, events: [RandomEventPayload], stream: inout SeededStream,
                                    context: RandomEventContext, rules: RandomEventRules, proof: String,
                                    now: Date, in db: Database, for user: UserID) throws -> GeneratedRandomEvent? {
    let streak = events.prefix(2).prefix { $0.visitorID == .rook }.count
    let ordinary = RandomEventGenerator.eligibleVisitors(context: context, rules: rules)
    let tickets = RandomEventGenerator.visitorTickets(ordinary: ordinary, rookEligible: pool != nil, consecutiveRookVisits: streak)
    guard !tickets.isEmpty else { return nil }
    let visitor = tickets[stream.draw(0, tickets.count - 1)]
    guard visitor.id == .rook, let pool else {
        return RandomEventGenerator.ordinaryVisit(visitor, stream: &stream, context: context, rules: rules)
    }
    let grade = RandomEventGenerator.drawLampGrade(stream: &stream, rules: rules)
    try pool.offer(grade: grade, stream: &stream, proof: proof, now: now, rules: rules, in: db, for: user)
    return nil
}
