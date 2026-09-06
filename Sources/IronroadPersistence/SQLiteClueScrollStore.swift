import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteClueScrollStoreError: Error, Equatable {
    case invalidDate
    case corruptRecord(id: Int64)
}

/// `GET /quests`'s read side. Issuing a scroll from a winning session roll,
/// and judging every active scroll against a new workout, both happen
/// inside `SQLiteWorkoutScoreStore.commit`'s own transaction (below), after
/// `writeSessionDrops` — nothing here ever issues, judges or credits a
/// reward; it only reads what that commit already wrote.
public struct SQLiteClueScrollStore: ClueScrollStore {
    private let database: IronroadDatabase
    private let rules: ClueScrollRules

    public init(database: IronroadDatabase, rules: ClueScrollRules = .default) {
        self.database = database
        self.rules = rules
    }

    public func quests(at date: Date, for user: UserID) async throws -> QuestsPayload {
        guard date.timeIntervalSince1970.isFinite else {
            throw SQLiteClueScrollStoreError.invalidDate
        }
        return try await database.writer.read { db in
            try readQuests(db: db, at: date, for: user, rules: rules)
        }
    }

    /// `wd-nodes`'s seam (Decision 7): issues a clue scroll inside the
    /// caller's own transaction, for an event node's grant. Applies the same
    /// `maximumActiveScrolls` cap a session win does, and returns `nil` when
    /// capped or when no template is eligible. `db` must already be inside a
    /// write transaction — this performs no transaction of its own, so the
    /// grant commits or rolls back with the caller's own work.
    public static func grant(
        db: Database,
        user: UserID,
        at date: Date,
        source: ClueScrollSource,
        sourceRef: String,
        rules: ClueScrollRules = .default
    ) throws -> ClueScrollRecord? {
        try issueClueScroll(
            db: db, user: user, at: date, source: source, sourceRef: sourceRef, rules: rules,
            roll: nil, chance: nil
        ).record
    }
}

// MARK: - Issue (Decisions 1-2, and Decision 7's seam)

/// Issues a scroll for `(user, source, sourceRef)` if, and only if, the user
/// is not already at `rules.maximumActiveScrolls` and at least one template
/// is eligible for their recent history. A repeat call for the same
/// `(user, source, sourceRef)` is a no-op that returns the existing row
/// (`UNIQUE (user_id, source, source_ref)`), never a second scroll. Returns
/// which of those three shapes happened (fixer pass L2), alongside the
/// record itself when one resulted or already existed.
func issueClueScroll(
    db: Database,
    user: UserID,
    at date: Date,
    source: ClueScrollSource,
    sourceRef: String,
    rules: ClueScrollRules,
    // The session roll that won this issuance, and the chance it beat
    // (fixer pass M4) — persisted on the row for audit, alongside the
    // params/reward JSON already frozen at issue time. `nil` for the event
    // seam (`grant`, above), which issues from `SeededStream.passes`
    // rather than a unit roll against a chance.
    roll: Double? = nil,
    chance: Double? = nil
) throws -> (outcome: ClueScrollIssueOutcome, record: ClueScrollRecord?) {
    let activeCount = try Int.fetchOne(
        db,
        sql: """
            SELECT COUNT(*) FROM clue_scroll
            WHERE user_id = ? AND completed_at IS NULL AND expires_at > ?
            """,
        arguments: [user.rawValue, date.timeIntervalSince1970]
    ) ?? 0
    guard activeCount < rules.maximumActiveScrolls else { return (.capped, nil) }

    // A session-sourced scroll never has its own history biased by the very
    // workout it is about to be issued from.
    let excludedWorkoutID = source == .session ? sourceRef : nil
    let history = try clueScrollHistory(
        db: db, at: date, for: user, excludingWorkoutID: excludedWorkoutID, rules: rules
    )
    let seed = FNV1a64.hash(user.rawValue.utf8)
    guard let generated = ClueScrollGenerator.generate(
        seed: seed, sourceRef: sourceRef, history: history, rules: rules
    ) else { return (.nothingEligible, nil) }

    let paramsJSON = String(decoding: try APIJSONCoding.encode(generated.params), as: UTF8.self)
    let rewardJSON = String(
        decoding: try APIJSONCoding.encode([
            SessionDropItemPayload(
                itemID: generated.rewardItemID.rawValue, quantity: generated.rewardQuantity
            )
        ]),
        as: UTF8.self
    )
    let expiresAt = date.addingTimeInterval(rules.expiryDays * ClueScrollConstants.secondsPerDay)

    try db.execute(
        sql: """
            INSERT INTO clue_scroll (
                user_id, source, source_ref, template, params_json, condition_text,
                skill, target, issued_at, expires_at, reward_json, roll, chance
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (user_id, source, source_ref) DO NOTHING
            """,
        arguments: [
            user.rawValue, source.rawValue, sourceRef, generated.templateID.rawValue,
            paramsJSON, generated.conditionText, generated.params.skill?.rawValue,
            generated.target, date.timeIntervalSince1970, expiresAt.timeIntervalSince1970,
            rewardJSON, roll, chance
        ]
    )

    // Either this insert won (a fresh scroll) or it lost the race to
    // `ON CONFLICT ... DO NOTHING` (a genuine retry, or another writer):
    // both read back identically, so there is nothing left to branch on
    // here (fixer pass L5 — the two-armed `guard db.changesCount == 1`
    // this replaced called the same function on both arms).
    let record = try fetchClueScrollRecord(db: db, user: user, source: source, sourceRef: sourceRef)
    return (.issued(ref: sourceRef), record)
}

// MARK: - Judge (Decisions 3-4)

/// Evaluates every one of the user's active scrolls (issued, not completed,
/// `expiresAt > occurredAt`) against `session`, completing every one that is
/// satisfied and crediting its reward into `session_drop` for `workoutID` —
/// the bundle the user already opens from that workout row, the spec's
/// casket. A scroll whose own `sourceRef` is `workoutID` (issued by this
/// very workout, when `source == .session`) is excluded, so a scroll can
/// never complete itself; this relies on `issueClueScroll` running after
/// this function within the same commit, not on the filter alone.
func judgeClueScrolls(
    db: Database,
    workoutID: String,
    occurredAt: Date,
    session: ClueScrollSession,
    for user: UserID
) throws {
    // `expires_at > occurredAt` (fixer pass L1): the same open-at-the-end
    // comparator the cap check and `readQuests`' active list use for "now",
    // applied here to "this workout's own `occurredAt`" — one comparator
    // everywhere, rather than the judge alone treating the boundary as
    // closed. A workout landing exactly at `expiresAt` therefore never
    // completes the scroll it would otherwise satisfy; one landing a moment
    // earlier still does.
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT id, source, source_ref, template, params_json, condition_text,
                   skill, target, issued_at, expires_at, reward_json
            FROM clue_scroll
            WHERE user_id = ? AND completed_at IS NULL AND expires_at > ?
              AND NOT (source = 'session' AND source_ref = ?)
            ORDER BY id
            """,
        arguments: [user.rawValue, occurredAt.timeIntervalSince1970, workoutID]
    )

    for row in rows {
        let record = try clueScrollRecord(from: row)

        var sessionsInWindow = 0
        if record.templateID == .sessionsInWindow {
            sessionsInWindow = try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) FROM xp_award
                    WHERE user_id = ? AND kind = 'earned'
                      AND occurred_at >= ? AND occurred_at <= ?
                    """,
                arguments: [
                    user.rawValue, record.issuedAt.timeIntervalSince1970,
                    record.expiresAt.timeIntervalSince1970
                ]
            ) ?? 0
        }

        let progress = ClueScrollJudge.evaluate(
            scroll: record, session: session, sessionsInWindow: sessionsInWindow
        )
        guard progress >= record.target else { continue }

        // `AND user_id = ?` (fixer pass L3): belt-and-braces against `id`
        // ever being handed a cross-user value — `rows` above is already
        // scoped to `user`, but the update itself must never rely on that
        // alone, the same reasoning every other user-owned write in this
        // codebase names `user_id` for.
        try db.execute(
            sql: """
                UPDATE clue_scroll SET completed_at = ?, completed_workout_id = ?
                WHERE id = ? AND user_id = ? AND completed_at IS NULL
                """,
            arguments: [occurredAt.timeIntervalSince1970, workoutID, record.id, user.rawValue]
        )
        // Defence in depth: nothing else can complete this scroll between
        // the read above and here, but if it somehow already were, the
        // reward must not be credited a second time.
        guard db.changesCount == 1 else { continue }

        // `session_drop`'s own `UNIQUE (user_id, workout_id, item_id)` means
        // this workout may already carry a normal session-drop roll of the
        // very same fragment; the upsert sums the quantity rather than
        // colliding. `roll = 0, chance = 1` is the "always wins" pair
        // `session_drop`'s CHECK constraints actually admit (see the
        // migration comment).
        try db.execute(
            sql: """
                INSERT INTO session_drop (
                    user_id, workout_id, item_id, quantity, roll, chance,
                    occurred_at, opened_at
                ) VALUES (?, ?, ?, ?, 0, 1, ?, NULL)
                ON CONFLICT (user_id, workout_id, item_id)
                DO UPDATE SET quantity = quantity + excluded.quantity
                """,
            arguments: [
                user.rawValue, workoutID, record.rewardItemID.rawValue, record.rewardQuantity,
                occurredAt.timeIntervalSince1970
            ]
        )
    }
}

// MARK: - History

/// The user's lifting history over `rules.historyDays`, ending at `date`,
/// for a template's eligibility and parameter draw. `excludingWorkoutID`
/// leaves out the workout currently being scored, so a session's own trace
/// can never bias the target it might itself later be judged against.
func clueScrollHistory(
    db: Database,
    at date: Date,
    for user: UserID,
    excludingWorkoutID: String?,
    rules: ClueScrollRules
) throws -> ClueScrollHistory {
    let windowStart = date.addingTimeInterval(-rules.historyDays * ClueScrollConstants.secondsPerDay)
    let recentStart = date.addingTimeInterval(-rules.untrainedDays * ClueScrollConstants.secondsPerDay)

    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT ws.workout_id AS workout_id, wl.ended_at AS ended_at, xp.skill AS skill,
                   COUNT(*) AS set_count,
                   SUM(COALESCE(ws.weight_kg, 0) * COALESCE(ws.repetitions, 0)) AS volume
            FROM workout_set ws
            JOIN workout_set_xp xp
              ON xp.workout_id = ws.workout_id AND xp.exercise_index = ws.exercise_index
                 AND xp.set_index = ws.set_index
            JOIN workout_log wl ON wl.workout_id = ws.workout_id
            WHERE ws.user_id = ? AND ws.is_scored = 1
              AND wl.ended_at >= ? AND wl.ended_at <= ?
              AND (? IS NULL OR ws.workout_id != ?)
            GROUP BY ws.workout_id, xp.skill
            """,
        arguments: [
            user.rawValue, windowStart.timeIntervalSince1970, date.timeIntervalSince1970,
            excludingWorkoutID, excludingWorkoutID
        ]
    )

    var bestSetCount: [Skill: Int] = [:]
    var bestVolume: [Skill: Double] = [:]
    var recentSkills: Set<Skill> = []
    var seenWorkoutIDs: Set<String> = []

    for row in rows {
        guard let skill = Skill(rawValue: row["skill"] as String) else { continue }
        let setCount: Int = row["set_count"]
        let volume: Double = row["volume"]
        bestSetCount[skill] = max(bestSetCount[skill] ?? 0, setCount)
        bestVolume[skill] = max(bestVolume[skill] ?? 0, volume)

        let endedAt: Double = row["ended_at"]
        if endedAt >= recentStart.timeIntervalSince1970 {
            recentSkills.insert(skill)
        }
        seenWorkoutIDs.insert(row["workout_id"] as String)
    }

    let liftingSkills = Skill.lifting.compactMap { skill -> ClueScrollHistory.SkillHistory? in
        guard let count = bestSetCount[skill] else { return nil }
        return ClueScrollHistory.SkillHistory(
            skill: skill, bestSessionSetCount: count, bestSessionVolume: bestVolume[skill] ?? 0
        )
    }
    // `seenWorkoutIDs.count` (fixer pass L4), not a second `COUNT(*)` query
    // against `workout_log`: nothing in `ClueScrollTemplates.all` ever reads
    // `ClueScrollHistory.sessionCount` (`sessions_in_window`'s own progress
    // is counted separately, straight from `xp_award`, by the judge and the
    // read path below), so the extra round-trip bought nothing. This reuses
    // the workout ids the primary query already collected, at the small
    // cost of excluding a session that scored zero sets — irrelevant here,
    // since such a session touches no skill this history tracks either.
    return ClueScrollHistory(
        liftingSkills: liftingSkills, trainedRecentlySkills: recentSkills,
        sessionCount: seenWorkoutIDs.count
    )
}

// MARK: - Read (GET /quests)

func readQuests(
    db: Database, at date: Date, for user: UserID, rules: ClueScrollRules
) throws -> QuestsPayload {
    let activeRows = try Row.fetchAll(
        db,
        sql: """
            SELECT id, source, source_ref, template, params_json, condition_text,
                   skill, target, issued_at, expires_at, reward_json
            FROM clue_scroll
            WHERE user_id = ? AND completed_at IS NULL AND expires_at > ?
            ORDER BY issued_at DESC, id DESC
            """,
        arguments: [user.rawValue, date.timeIntervalSince1970]
    )
    let completedRows = try Row.fetchAll(
        db,
        sql: """
            SELECT id, source, source_ref, template, params_json, condition_text,
                   skill, target, issued_at, expires_at, completed_at, completed_workout_id,
                   reward_json
            FROM clue_scroll
            WHERE user_id = ? AND completed_at IS NOT NULL
            ORDER BY completed_at DESC, id DESC
            LIMIT ?
            """,
        arguments: [user.rawValue, ClueScrollConstants.maximumListed]
    )
    let perishedRows = try Row.fetchAll(
        db,
        sql: """
            SELECT id, source, source_ref, template, params_json, condition_text,
                   skill, target, issued_at, expires_at, reward_json
            FROM clue_scroll
            WHERE user_id = ? AND completed_at IS NULL AND expires_at <= ?
            ORDER BY expires_at DESC, id DESC
            LIMIT ?
            """,
        arguments: [user.rawValue, date.timeIntervalSince1970, ClueScrollConstants.maximumListed]
    )

    // Fixer pass L7: only `active` ever needs a live figure — a `completed`
    // scroll already has its stored `target` (below), and a `perished` one
    // has none, since it can never complete and nobody is waiting on its
    // count to move. Reading `perished` live too was pure waste: an
    // unbounded page of long-dead scrolls, each paying its own query, for a
    // number the payload never uses to decide anything.
    let active = try liveProgress(for: activeRows, at: date, db: db, for: user)
    let completed = try completedRows.map { row -> ClueScrollPayload in
        let record = try clueScrollRecord(from: row)
        return payload(from: record, progress: record.target)
    }
    let perished = try perishedRows.map { row -> ClueScrollPayload in
        payload(from: try clueScrollRecord(from: row), progress: 0, now: date)
    }

    return QuestsPayload(active: active, completed: completed, perished: perished)
}

/// A distinct `[issuedAt, windowEnd]` span, used only to key the caches
/// below: several active scrolls issued around the same moment, with the
/// same `expiresAt` bound by `min(now, expiresAt)`, share one span.
private struct ClueScrollWindow: Hashable {
    let from: Date
    let to: Date
}

/// Every active scroll's payload, with progress computed live — the best
/// session in `[issuedAt, min(now, expiresAt)]` — never merely the progress
/// it last had at judge time. The two per-window reads below (the set/volume
/// scan `sets_on_skill`/`untrained_skills`/`volume_on_skill` share, and
/// `sessions_in_window`'s own `xp_award` count) are each read at most once
/// per distinct `ClueScrollWindow` across every row, not once per scroll
/// (fixer pass L7).
private func liveProgress(
    for rows: [Row], at date: Date, db: Database, for user: UserID
) throws -> [ClueScrollPayload] {
    var sessionsCache: [ClueScrollWindow: [String: ClueScrollSession]] = [:]
    var sessionCountCache: [ClueScrollWindow: Int] = [:]

    return try rows.map { row in
        let record = try clueScrollRecord(from: row)
        let windowEnd = min(date, record.expiresAt)
        let window = ClueScrollWindow(from: record.issuedAt, to: windowEnd)

        let progress: Int
        if record.templateID == .sessionsInWindow {
            if let cached = sessionCountCache[window] {
                progress = cached
            } else {
                let count = try Int.fetchOne(
                    db,
                    sql: """
                        SELECT COUNT(*) FROM xp_award
                        WHERE user_id = ? AND kind = 'earned' AND occurred_at >= ? AND occurred_at <= ?
                        """,
                    arguments: [user.rawValue, window.from.timeIntervalSince1970, window.to.timeIntervalSince1970]
                ) ?? 0
                sessionCountCache[window] = count
                progress = count
            }
        } else if windowEnd < record.issuedAt {
            progress = 0
        } else {
            let sessions: [String: ClueScrollSession]
            if let cached = sessionsCache[window] {
                sessions = cached
            } else {
                let fetched = try sessionsInWindow(db: db, user: user, from: window.from, to: window.to)
                sessionsCache[window] = fetched
                sessions = fetched
            }
            // Fixer pass H1: a session-sourced scroll's own issuing workout
            // must never count toward its own live progress. `issuedAt`
            // equals that workout's own `ended_at`, and the window read
            // above is inclusive of it (`>= issuedAt`), while the judge
            // (Decision 3) already excludes that very workout from ever
            // completing the scroll it issued — so without this exclusion
            // the read and the judge disagree: progress could already read
            // `>= target` immediately after issue, yet the scroll can never
            // actually complete, because the judge never re-evaluates that
            // same session again. Excluded here, from the shared cache,
            // rather than baked into the cached query itself, so scrolls
            // sharing one window still share one read.
            let excludedWorkoutID = record.source == .session ? record.sourceRef : nil
            progress = sessions
                .filter { $0.key != excludedWorkoutID }
                .values
                .map { ClueScrollJudge.evaluate(scroll: record, session: $0, sessionsInWindow: 0) }
                .max() ?? 0
        }

        return payload(from: record, progress: progress, now: date)
    }
}

/// Every scored session's per-skill facts in `[from, to]`, keyed by
/// `workout_id`, for a live progress read. The same join shape
/// `clueScrollHistory` uses, without the best-per-skill collapse: the
/// caller needs one `ClueScrollSession` per session, not one figure per
/// skill.
private func sessionsInWindow(
    db: Database, user: UserID, from: Date, to: Date
) throws -> [String: ClueScrollSession] {
    guard to >= from else { return [:] }
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT ws.workout_id AS workout_id, xp.skill AS skill,
                   COUNT(*) AS set_count,
                   SUM(COALESCE(ws.weight_kg, 0) * COALESCE(ws.repetitions, 0)) AS volume
            FROM workout_set ws
            JOIN workout_set_xp xp
              ON xp.workout_id = ws.workout_id AND xp.exercise_index = ws.exercise_index
                 AND xp.set_index = ws.set_index
            JOIN workout_log wl ON wl.workout_id = ws.workout_id
            WHERE ws.user_id = ? AND ws.is_scored = 1
              AND wl.ended_at >= ? AND wl.ended_at <= ?
            GROUP BY ws.workout_id, xp.skill
            """,
        arguments: [user.rawValue, from.timeIntervalSince1970, to.timeIntervalSince1970]
    )

    var counts: [String: [Skill: Int]] = [:]
    var volumes: [String: [Skill: Double]] = [:]
    for row in rows {
        guard let skill = Skill(rawValue: row["skill"] as String) else { continue }
        let workoutID: String = row["workout_id"]
        counts[workoutID, default: [:]][skill] = row["set_count"]
        volumes[workoutID, default: [:]][skill] = row["volume"]
    }

    var result: [String: ClueScrollSession] = [:]
    for workoutID in Set(counts.keys).union(volumes.keys) {
        result[workoutID] = ClueScrollSession(
            scoredSetCountBySkill: counts[workoutID] ?? [:],
            volumeBySkill: volumes[workoutID] ?? [:]
        )
    }
    return result
}

private func payload(
    from record: ClueScrollRecord, progress: Int, now: Date? = nil
) -> ClueScrollPayload {
    let reference = now ?? record.completedAt ?? record.expiresAt
    let daysRemaining = max(
        0,
        Int((record.expiresAt.timeIntervalSince(reference) / ClueScrollConstants.secondsPerDay).rounded(.up))
    )
    return ClueScrollPayload(
        id: String(record.id),
        template: record.templateID.rawValue,
        conditionText: record.conditionText,
        skill: record.params.skill?.rawValue,
        // The full candidate set, display names (fixer pass H2) — `nil` for
        // every template but `untrained_skills`, whose `params.skills` is
        // never empty (`draw` never returns fewer than `untrainedRange
        // .lowerBound` candidates).
        skills: record.templateID == .untrainedSkills
            ? record.params.skills.map(\.displayName) : nil,
        target: record.target,
        progress: progress,
        issuedAt: record.issuedAt,
        expiresAt: record.expiresAt,
        daysRemaining: daysRemaining,
        completedAt: record.completedAt,
        completedWorkoutID: record.completedWorkoutID,
        reward: [SessionDropItemPayload(itemID: record.rewardItemID.rawValue, quantity: record.rewardQuantity)]
    )
}

// MARK: - Row decoding

private func fetchClueScrollRecord(
    db: Database, user: UserID, source: ClueScrollSource, sourceRef: String
) throws -> ClueScrollRecord? {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT id, source, source_ref, template, params_json, condition_text,
                   skill, target, issued_at, expires_at, completed_at, completed_workout_id,
                   reward_json
            FROM clue_scroll
            WHERE user_id = ? AND source = ? AND source_ref = ?
            """,
        arguments: [user.rawValue, source.rawValue, sourceRef]
    ) else { return nil }
    return try clueScrollRecord(from: row)
}

private func clueScrollRecord(from row: Row) throws -> ClueScrollRecord {
    let id: Int64 = row["id"]
    guard let source = ClueScrollSource(rawValue: row["source"] as String),
          let templateID = ClueScrollTemplateID(rawValue: row["template"] as String)
    else { throw SQLiteClueScrollStoreError.corruptRecord(id: id) }

    let paramsJSON: String = row["params_json"]
    let params = try APIJSONCoding.decode(
        ClueScrollParameters.self, from: Data(paramsJSON.utf8)
    )
    let rewardJSON: String = row["reward_json"]
    let reward = try APIJSONCoding.decode(
        [SessionDropItemPayload].self, from: Data(rewardJSON.utf8)
    )
    guard let firstReward = reward.first else {
        throw SQLiteClueScrollStoreError.corruptRecord(id: id)
    }

    let completedAtSeconds = row["completed_at"] as Double?
    return ClueScrollRecord(
        id: id,
        source: source,
        sourceRef: row["source_ref"],
        templateID: templateID,
        params: params,
        conditionText: row["condition_text"],
        target: row["target"],
        issuedAt: Date(timeIntervalSince1970: row["issued_at"]),
        expiresAt: Date(timeIntervalSince1970: row["expires_at"]),
        completedAt: completedAtSeconds.map(Date.init(timeIntervalSince1970:)),
        completedWorkoutID: row["completed_workout_id"],
        rewardItemID: ItemID(rawValue: firstReward.itemID),
        rewardQuantity: firstReward.quantity
    )
}
