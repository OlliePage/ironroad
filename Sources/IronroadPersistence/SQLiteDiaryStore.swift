import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteDiaryStoreError: Error, Equatable {
    /// A `diary_reward_claim` row whose `diary_id` or `tier` no longer
    /// parses. Never silently dropped: a dropped claim would make its tier
    /// claimable again and pay its reward twice.
    case corruptClaim
}

func migrateDiaries(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE diary_outing (
            user_id TEXT NOT NULL, outing_id TEXT NOT NULL, kind TEXT NOT NULL,
            started_at REAL NOT NULL, ended_at REAL NOT NULL, duration_seconds REAL NOT NULL,
            distance_metres REAL, ascent_metres REAL,
            payload_json TEXT NOT NULL, recorded_at REAL NOT NULL,
            PRIMARY KEY (user_id, outing_id));
        CREATE TABLE diary_task_completion (
            user_id TEXT NOT NULL, task_id TEXT NOT NULL, catalogue_version INTEGER NOT NULL,
            completed_at REAL NOT NULL, evidence_ref TEXT NOT NULL, evidence_summary TEXT NOT NULL,
            recorded_at REAL NOT NULL, seen_at REAL,
            PRIMARY KEY (user_id, task_id));
        CREATE TABLE diary_reward_claim (
            user_id TEXT NOT NULL, diary_id TEXT NOT NULL, tier TEXT NOT NULL,
            claimed_at REAL NOT NULL, items_json TEXT NOT NULL,
            PRIMARY KEY (user_id, diary_id, tier));
        """)
}

/// Diaries read the immutable workout trace and the Health outings the phone
/// has submitted, tick tasks permanently the moment either shows a task
/// satisfied, and pay a tier's reward once. A stored tick or claim never
/// unwinds, even when the evidence that earned it is later edited or
/// soft-deleted — `DiaryBook`'s own rule, enforced here by never reading a
/// stored completion back out of the judge's standings.
public struct SQLiteDiaryStore: DiaryStore {
    private let database: IronroadDatabase
    private let bodyMass: SQLiteBodyMassProvider
    private let enabled: Bool
    private let rules: DiaryRules

    public init(database: IronroadDatabase, bodyMass: SQLiteBodyMassProvider, enabled: Bool = false,
                rules: DiaryRules = .default) {
        self.database = database
        self.bodyMass = bodyMass
        self.enabled = enabled
        self.rules = rules
    }

    public func diaries(at date: Date, for user: UserID) async throws -> DiariesPayload {
        try validate(date)
        return try await database.writer.write { db in
            try materialise(in: db, for: user, at: date).payload
        }
    }

    public func recordOutings(_ submission: DiaryOutingSubmission, at date: Date,
                              for user: UserID) async throws -> DiaryOutingReceipt {
        try validate(date)
        guard submission.outings.count <= rules.maximumOutingsPerSubmission else {
            throw DiaryStoreError.invalid("too_many_outings")
        }
        for outing in submission.outings {
            if let reason = outing.validate(now: date, rules: rules) { throw DiaryStoreError.invalid(reason) }
        }
        return try await database.writer.write { db in
            var recorded = 0
            var duplicates = 0
            var conflicts: [String] = []
            for outing in submission.outings {
                let canonical = String(decoding: try APIJSONCoding.encode(outing), as: UTF8.self)
                if let existing = try Row.fetchOne(db, sql: """
                    SELECT payload_json FROM diary_outing WHERE user_id = ? AND outing_id = ?
                    """, arguments: [user.rawValue, outing.id]) {
                    let stored: String = existing["payload_json"]
                    if stored == canonical { duplicates += 1 } else { conflicts.append(outing.id) }
                    continue
                }
                try db.execute(sql: """
                    INSERT INTO diary_outing (user_id, outing_id, kind, started_at, ended_at, duration_seconds,
                        distance_metres, ascent_metres, payload_json, recorded_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [user.rawValue, outing.id, outing.kind.rawValue,
                                      outing.startedAt.timeIntervalSince1970, outing.endedAt.timeIntervalSince1970,
                                      outing.durationSeconds, outing.distanceMetres, outing.ascentMetres,
                                      canonical, date.timeIntervalSince1970])
                recorded += 1
            }
            let materialised = try materialise(in: db, for: user, at: date)
            return DiaryOutingReceipt(recorded: recorded, duplicates: duplicates, conflicts: conflicts,
                                      newlyCompleted: materialised.newlyCompleted)
        }
    }

    public func acknowledge(_ request: DiaryAcknowledgement, at date: Date,
                            for user: UserID) async throws -> DiaryAcknowledgementReceipt {
        try validate(date)
        guard request.taskIDs.count <= rules.maximumAcknowledgedTasks else {
            throw DiaryStoreError.invalid("too_many_task_ids")
        }
        // SQLite accepts `IN ()`, so the guard below is purely "nothing to
        // write", not a defence against invalid SQL.
        guard !request.taskIDs.isEmpty else { return DiaryAcknowledgementReceipt(acknowledged: 0) }
        return try await database.writer.write { db in
            let placeholders = request.taskIDs.map { _ in "?" }.joined(separator: ", ")
            // `StatementArguments(arrayLiteral:)` named explicitly: a bare
            // `StatementArguments([date.timeIntervalSince1970, user.rawValue])`
            // is not an array-literal-in-parameter-position, so the compiler
            // tries to unify Double and String into one Sequence.Element and
            // fails, rather than reaching for the heterogeneous initialiser.
            let arguments = StatementArguments(arrayLiteral: date.timeIntervalSince1970, user.rawValue)
                + StatementArguments(request.taskIDs)
            try db.execute(sql: """
                UPDATE diary_task_completion SET seen_at = ?
                WHERE user_id = ? AND seen_at IS NULL AND task_id IN (\(placeholders))
                """, arguments: arguments)
            return DiaryAcknowledgementReceipt(acknowledged: db.changesCount)
        }
    }

    public func claimReward(diary: DiaryID, tier: DiaryTier, at date: Date,
                            for user: UserID) async throws -> DiaryRewardClaimReceipt {
        try validate(date)
        return try await database.writer.write { db in
            let materialised = try materialise(in: db, for: user, at: date)
            if let existing = try Row.fetchOne(db, sql: """
                SELECT claimed_at, items_json FROM diary_reward_claim WHERE user_id = ? AND diary_id = ? AND tier = ?
                """, arguments: [user.rawValue, diary.rawValue, tier.rawValue]) {
                let claimedAt: Double = existing["claimed_at"]
                let itemsJSON: String = existing["items_json"]
                let items = try APIJSONCoding.decode([DiaryRewardItemPayload].self, from: Data(itemsJSON.utf8))
                return DiaryRewardClaimReceipt(diary: diary, tier: tier, items: items,
                    claimedAt: Date(timeIntervalSince1970: claimedAt), duplicate: true)
            }
            // Ids are now validated by shape, not by case membership, so a
            // well-formed but unknown diary (or a tier the catalogue has no
            // tasks for) reaches here rather than being refused at the
            // route. Left unchecked it would fall into `tierIsComplete`
            // below, which answers false — never true — for an empty task
            // list, so the caller would see `diary_tier_incomplete` for a
            // diary that does not exist rather than `diary_not_found`.
            guard !DiaryCatalogue.builtIn.tasks(in: diary, tier: tier).isEmpty else {
                throw DiaryStoreError.notFound
            }
            guard DiaryBook.tierIsComplete(diary, tier, completions: materialised.completedTaskIDs) else {
                throw DiaryStoreError.tierIncomplete
            }
            // Read the reward back off the payload just materialised, rather
            // than reading the catalogue's rewards a second time, so the claim
            // receipt always shows the same item names the book itself displays.
            guard let tierPayload = materialised.payload.diaries.first(where: { $0.id == diary })?
                .tiers.first(where: { $0.tier == tier }) else {
                throw DiaryStoreError.invalid("unknown_tier")
            }
            let items = tierPayload.reward.items
            let itemsJSON = String(decoding: try APIJSONCoding.encode(items), as: UTF8.self)
            try db.execute(sql: """
                INSERT INTO diary_reward_claim (user_id, diary_id, tier, claimed_at, items_json)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, diary.rawValue, tier.rawValue, date.timeIntervalSince1970, itemsJSON])
            for item in items {
                try bagAdjust(db, item: ItemID(rawValue: item.itemID), by: 1, at: date, for: user)
            }
            return DiaryRewardClaimReceipt(diary: diary, tier: tier, items: items, claimedAt: date, duplicate: false)
        }
    }

    private func validate(_ date: Date) throws {
        guard enabled else { throw DiaryStoreError.unavailable }
        guard date.timeIntervalSince1970.isFinite else { throw DiaryStoreError.invalid("invalid_date") }
    }

    /// Judges the evidence as it stands now, permanently ticks any task the
    /// judge finds satisfied that has no stored row yet, and rebuilds the
    /// payload from storage — never from the judge's standings directly — so
    /// a tick or claim already on record always wins over a later edit.
    private func materialise(in db: Database, for user: UserID, at date: Date) throws -> MaterialisedDiaries {
        let sets = try readSets(in: db, for: user)
        let healthOutings = try readStoredOutings(in: db, for: user)
        let pauses = try readPauses(in: db, for: user, now: date)
        // `readingResolver` needs the open `Database` and cannot be captured
        // inside `DiaryEvidence`'s `@Sendable` closure, so every distinct set
        // date is resolved up front, inside this same transaction, and the
        // judge is handed a plain cache lookup instead.
        let resolveBodyMass = bodyMass.readingResolver
        var resolving: [Date: BodyMassReading] = [:]
        for occurredAt in Set(sets.map(\.occurredAt)) {
            resolving[occurredAt] = try resolveBodyMass(db, occurredAt, user)
        }
        // Rebound as a `let` so the `@Sendable` closure below captures an
        // immutable snapshot rather than the loop's mutable box.
        let massByDate = resolving
        let evidence = DiaryEvidence(sets: sets, healthOutings: healthOutings,
            bodyMass: { massByDate[$0] }, pauses: pauses, now: date)
        let standings = DiaryJudge.evaluate(evidence, tasks: DiaryCatalogue.builtIn.tasks, rules: rules)

        let existing = Set(try String.fetchAll(db, sql: "SELECT task_id FROM diary_task_completion WHERE user_id = ?",
            arguments: [user.rawValue]))
        var inserted: [String] = []
        for standing in standings {
            guard let completion = standing.completion, !existing.contains(standing.taskID) else { continue }
            try db.execute(sql: """
                INSERT OR IGNORE INTO diary_task_completion
                    (user_id, task_id, catalogue_version, completed_at, evidence_ref, evidence_summary, recorded_at, seen_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, NULL)
                """, arguments: [user.rawValue, standing.taskID, DiaryBook.builtInCatalogueVersion,
                                  completion.occurredAt.timeIntervalSince1970, completion.evidenceRef,
                                  completion.summary, date.timeIntervalSince1970])
            // `existing` already excludes this task id, so `OR IGNORE` only
            // fires here on a same-transaction race that cannot happen
            // (one writer). Checked anyway so "actually inserted" is true by
            // construction rather than by the pre-filter's absence alone.
            if db.changesCount == 1 { inserted.append(standing.taskID) }
        }

        let completions = try readStoredCompletions(in: db, for: user)
        let claims = try readStoredClaims(in: db, for: user)
        let evidenceSince = try readEvidenceSince(in: db, for: user)
        let payload = DiaryBook.payload(standings: standings, completions: completions, claims: claims,
            evidenceSince: evidenceSince, tasks: DiaryCatalogue.builtIn.tasks)
        return MaterialisedDiaries(payload: payload, newlyCompleted: inserted,
            completedTaskIDs: Set(completions.map(\.taskID)))
    }
}

// MARK: - Materialisation

private struct MaterialisedDiaries {
    let payload: DiariesPayload
    /// Task ids this call's `INSERT OR IGNORE` actually inserted (`db.changesCount == 1`), in catalogue order.
    let newlyCompleted: [String]
    let completedTaskIDs: Set<String>
}

/// The immutable Hevy trace, scoped to this user at every join so a shared
/// workout id could never pull in another account's exercises or sets (the
/// house form: `SQLiteStrengthStandardsStore.swift`'s `readObservations`). A
/// soft-deleted workout drops out here — and only here: its stored ticks
/// stay exactly as recorded, because materialisation never removes a row.
private func readSets(in db: Database, for user: UserID) throws -> [DiarySetEvidence] {
    try Row.fetchAll(db, sql: """
        SELECT wl.workout_id, wl.started_at, wl.ended_at, we.exercise_index, ws.set_index,
               we.template_id, COALESCE(et.title, we.title) AS title, et.type, et.primary_muscle_group,
               COALESCE(et.is_custom, 0) AS is_custom, ws.set_type, ws.weight_kg, ws.repetitions,
               ws.duration_seconds, ws.distance_metres
        FROM workout_set ws
        JOIN workout_exercise we ON we.workout_id = ws.workout_id AND we.exercise_index = ws.exercise_index
        JOIN workout_log wl ON wl.workout_id = ws.workout_id AND we.user_id = wl.user_id AND ws.user_id = wl.user_id
        LEFT JOIN exercise_template et ON et.id = we.template_id
        WHERE wl.user_id = ? AND wl.deleted_at IS NULL
        ORDER BY wl.ended_at, wl.workout_id, we.exercise_index, ws.set_index
        """, arguments: [user.rawValue]).map { row in
        let startedAt: Double? = row["started_at"]
        let endedAt: Double = row["ended_at"]
        return DiarySetEvidence(
            workoutID: row["workout_id"],
            startedAt: startedAt.map(Date.init(timeIntervalSince1970:)),
            occurredAt: Date(timeIntervalSince1970: endedAt),
            exerciseIndex: row["exercise_index"],
            setIndex: row["set_index"],
            templateID: row["template_id"],
            title: row["title"],
            templateType: row["type"],
            primaryMuscleGroup: row["primary_muscle_group"],
            isCustom: row["is_custom"],
            setType: row["set_type"],
            weightKilograms: row["weight_kg"],
            repetitions: row["repetitions"],
            durationSeconds: row["duration_seconds"],
            distanceMetres: row["distance_metres"]
        )
    }
}

/// Every outing the phone has ever submitted, read from its typed columns
/// straight into evidence (never through `payload_json`, which stays the
/// canonical form `recordOutings` compares for duplicate/conflict detection
/// only). A row whose `kind` no longer parses is skipped rather than
/// thrown — the judge's own rule (bad data is skipped, never thrown) applied
/// to stored evidence too, so one odd row cannot hide every other tick. The
/// judge groups duplicate outings itself (`DiaryOutings.groups`).
private func readStoredOutings(in db: Database, for user: UserID) throws -> [DiaryOutingEvidence] {
    try Row.fetchAll(db, sql: """
        SELECT outing_id, kind, started_at, ended_at, duration_seconds, distance_metres, ascent_metres
        FROM diary_outing WHERE user_id = ?
        """, arguments: [user.rawValue]).compactMap { row in
        guard let kind = DiaryOutingKind(rawValue: row["kind"]) else { return nil }
        let startedAt: Double = row["started_at"]
        let endedAt: Double = row["ended_at"]
        return DiaryOutingEvidence(
            id: row["outing_id"], source: .health, kind: kind,
            startedAt: Date(timeIntervalSince1970: startedAt), endedAt: Date(timeIntervalSince1970: endedAt),
            durationSeconds: row["duration_seconds"], distanceMetres: row["distance_metres"],
            ascentMetres: row["ascent_metres"])
    }
}

/// Raw, untruncated pause intervals, reusing `rawPauseIntervals`
/// (`SQLiteSkillDecayStore.swift`) rather than repeating its query and row
/// decoding, converted to `DateInterval`, which the judge takes directly. An
/// open pause (`ended_at IS NULL`) is still open at `date`; a row whose end
/// somehow precedes its start is dropped rather than handed to
/// `DateInterval`, which traps on that.
private func readPauses(in db: Database, for user: UserID, now date: Date) throws -> [DateInterval] {
    try rawPauseIntervals(in: db, for: user).compactMap { interval in
        let end = interval.end ?? date
        guard end >= interval.start else { return nil }
        return DateInterval(start: interval.start, end: end)
    }
}

private func readStoredCompletions(in db: Database, for user: UserID) throws -> [DiaryBook.StoredCompletion] {
    try Row.fetchAll(db, sql: """
        SELECT task_id, completed_at, evidence_summary, seen_at FROM diary_task_completion WHERE user_id = ?
        """, arguments: [user.rawValue]).map { row in
        let completedAt: Double = row["completed_at"]
        let seenAt: Double? = row["seen_at"]
        return DiaryBook.StoredCompletion(
            taskID: row["task_id"], completedAt: Date(timeIntervalSince1970: completedAt),
            summary: row["evidence_summary"], seenAt: seenAt.map(Date.init(timeIntervalSince1970:)))
    }
}

/// Unlike a stored completion or outing row, a claim row that fails to parse
/// is thrown rather than skipped: dropping it would make its tier look
/// unclaimed again, and `claimReward` would pay it a second time.
private func readStoredClaims(in db: Database, for user: UserID) throws -> [DiaryBook.StoredClaim] {
    try Row.fetchAll(db, sql: "SELECT diary_id, tier, claimed_at FROM diary_reward_claim WHERE user_id = ?",
        arguments: [user.rawValue]).map { row in
        guard let diary = DiaryID(rawValue: row["diary_id"]), let tier = DiaryTier(rawValue: row["tier"]) else {
            throw SQLiteDiaryStoreError.corruptClaim
        }
        let claimedAt: Double = row["claimed_at"]
        return DiaryBook.StoredClaim(diary: diary, tier: tier, claimedAt: Date(timeIntervalSince1970: claimedAt))
    }
}

private func readEvidenceSince(in db: Database, for user: UserID) throws -> Date? {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT MIN(ended_at) AS earliest FROM workout_log WHERE user_id = ? AND deleted_at IS NULL
        """, arguments: [user.rawValue]) else { return nil }
    let earliest: Double? = row["earliest"]
    return earliest.map(Date.init(timeIntervalSince1970:))
}
