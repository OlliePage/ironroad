import IronroadCore
import IronroadServer
import Foundation
import GRDB

public enum SQLiteSkillLedgerError: Error, Equatable, CustomStringConvertible {
    case invalidStoredAward(id: Int64)
    case attributionMismatch(workoutID: String, skill: Skill)

    public var description: String {
        switch self {
        case .invalidStoredAward(let id):
            "Stored XP event \(id) contains invalid numeric data."
        case .attributionMismatch(let workoutID, let skill):
            "Exercise XP in workout \(workoutID) does not reconcile with its \(skill.displayName) award."
        }
    }
}

/// GRDB-backed read path for one skill's immutable XP ledger.
public struct SQLiteSkillLedgerStore: SkillLedgerStore {
    private let database: IronroadDatabase
    private let constants: SkillLedgerConstants
    private let historyConstants: WorkoutHistoryConstants
    private let now: @Sendable () -> Date

    public init(
        database: IronroadDatabase,
        constants: SkillLedgerConstants = .default,
        historyConstants: WorkoutHistoryConstants = .default,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.database = database
        self.constants = constants
        self.historyConstants = historyConstants
        self.now = now
    }

    public func entries(
        for skill: Skill,
        awardLimit: Int,
        includeDecayEvents: Bool = true,
        user: UserID
    ) async throws -> SkillLedgerPage {
        try await entries(for: skill, awardLimit: awardLimit, includeDecayEvents: includeDecayEvents, after: nil, user: user)
    }

    public func entries(for skill: Skill, awardLimit: Int, includeDecayEvents: Bool = true,
                        after: String?, user: UserID) async throws -> SkillLedgerPage {
        let boundedLimit = min(awardLimit, constants.maximumAwardLimit)
        let snapshotDate = now()

        return try await database.writer.read { db in
            let (todayXP, weeklyXP) = try readEarnedXP(for: skill, at: snapshotDate, from: db, user: user)
            guard boundedLimit > 0 else {
                return SkillLedgerPage(entries: [], hasMore: false, weeklyXP: weeklyXP, todayXP: todayXP)
            }
            let hasHistory = try db.tableExists("energy_history_source") && (Bool.fetchOne(db,
                sql: "SELECT EXISTS(SELECT 1 FROM energy_history_source WHERE user_id = ?)", arguments: [user.rawValue]) ?? false)
            if hasHistory {
                let page = try readEnergyHistoryLedger(skill: skill, limit: boundedLimit, includeDecay: includeDecayEvents,
                    after: after, in: db, for: user)
                return SkillLedgerPage(entries: page.entries, hasMore: page.hasMore,
                    nextCursor: page.nextCursor, weeklyXP: weeklyXP, todayXP: todayXP)
            }
            guard after == nil else { throw SkillLedgerContinuationError.unsupported }
            var awards = try readAwards(
                user: user,
                for: skill,
                limit: boundedLimit + 1,
                from: db
            )
            let awardsHasMore = awards.count > boundedLimit
            if awardsHasMore { awards.removeLast(awards.count - boundedLimit) }

            let detailedWorkoutIDs = awards.compactMap { award in
                award.kind == XPKind.earned.rawValue && award.workoutTitle != nil
                    ? award.workoutID
                    : nil
            }
            let contributions = try readExerciseContributions(
                user: user,
                for: skill,
                workoutIDs: detailedWorkoutIDs,
                from: db
            )

            var entries: [SkillLedgerEntryPayload] = []
            for award in awards {
                let occurredAt = Date(timeIntervalSince1970: award.occurredAt)
                guard award.xp.isFinite,
                      award.xp >= 0,
                      award.occurredAt.isFinite
                else {
                    throw SQLiteSkillLedgerError.invalidStoredAward(id: award.id)
                }

                let exerciseRows = contributions[award.workoutID] ?? []
                // `workoutTitle` alone is not proof of an exercise trace: a
                // derived award (`SQLiteDerivedAwardStore`) writes a
                // `workout_log` title beside its earned XP but deliberately
                // no `workout_set_xp` rows (Decision 1 of the derived-awards
                // plan), so it must fall to the untraced branch below rather
                // than be compared against an empty trace. The bypass is
                // keyed on the award actually being a derived award — its id
                // carries `DerivedAwardConstants.awardIDPrefix` — never
                // merely on "no exercise rows", so a titled Hevy earned
                // award with XP but zero trace rows (corruption) still takes
                // the traced branch below and throws `attributionMismatch`.
                if award.kind == XPKind.earned.rawValue,
                   let workoutTitle = award.workoutTitle,
                   !DerivedAwards.isDerivedAwardID(award.workoutID),
                   !ActivityAwards.isActivityAwardID(award.workoutID)
                {
                    let tracedXP = exerciseRows.reduce(0) { $0 + $1.xp }
                    guard historyConstants.reconciles(tracedXP, award.xp) else {
                        throw SQLiteSkillLedgerError.attributionMismatch(
                            workoutID: award.workoutID,
                            skill: skill
                        )
                    }

                    for exercise in exerciseRows {
                        entries.append(SkillLedgerEntryPayload(
                            id: "xp-\(award.id)-exercise-\(exercise.index)",
                            workoutID: award.workoutID,
                            workoutTitle: workoutTitle,
                            occurredAt: occurredAt,
                            exerciseIndex: exercise.index,
                            exerciseTitle: exercise.title,
                            exerciseTemplateID: exercise.templateID,
                            setCount: exercise.setCount,
                            xp: exercise.xp,
                            kind: award.kind,
                            detailsAvailable: true
                        ))
                    }
                } else {
                    // Stage 5, Task 2, owner decision 6: an `activity-` award
                    // that has a Hevy record names and opens that workout
                    // instead of a separate activity entry — its receipt
                    // sits under that workout's own detail, not this one's.
                    var parentWorkoutID: String?
                    var parentWorkoutTitle: String?
                    if ActivityAwards.isActivityAwardID(award.workoutID),
                       let parent = try activityParentHevyWorkout(activityID: award.workoutID, in: db, for: user) {
                        parentWorkoutID = parent.id
                        parentWorkoutTitle = parent.title
                    }
                    entries.append(SkillLedgerEntryPayload(
                        id: "xp-\(award.id)",
                        workoutID: award.workoutID,
                        workoutTitle: award.workoutTitle ?? fallbackTitle(for: award.kind, workoutID: award.workoutID),
                        occurredAt: occurredAt,
                        exerciseIndex: nil,
                        exerciseTitle: nil,
                        setCount: 0,
                        xp: award.xp,
                        kind: award.kind,
                        detailsAvailable: false,
                        parentWorkoutID: parentWorkoutID,
                        parentWorkoutTitle: parentWorkoutTitle
                    ))
                }
            }

            // Atrophy's own event log (`nt-decay-warning-ux`, decision D3):
            // one row per nightly decay event, merged in by the same
            // reverse-chronological order as earned/granted awards so a
            // decay night sits exactly where it happened rather than at the
            // top or bottom of the page. Paginated by event count, the same
            // contract `awards` already uses — `boundedLimit` bounds distinct
            // events, not the exercise-split rows an earned award may expand
            // into, and decay events never split.
            //
            // Gated on `includeDecayEvents` (blocker fix): a client that has
            // not opted in gets none of this — not read, not merged, not
            // counted toward `hasMore` — so it sees exactly the ledger it
            // always did.
            var decayEvents: [StoredDecayEvent] = []
            var decayHasMore = false
            if includeDecayEvents {
                decayEvents = try readDecayEvents(
                    user: user,
                    for: skill,
                    limit: boundedLimit + 1,
                    from: db
                )
                decayHasMore = decayEvents.count > boundedLimit
                if decayHasMore { decayEvents.removeLast(decayEvents.count - boundedLimit) }
            }
            let decayEntries = decayEvents.map { event in
                SkillLedgerEntryPayload(
                    id: "decay-\(event.id)",
                    workoutID: "decay-\(event.evaluatedDay)",
                    // Third review, nit: distinct from `entryTitle`'s
                    // "Atrophy" and `kindLabel`'s "ATROPHY" — a row otherwise
                    // read the same word three times.
                    workoutTitle: "Nightly atrophy",
                    occurredAt: Date(timeIntervalSince1970: event.occurredAt),
                    exerciseIndex: nil,
                    exerciseTitle: nil,
                    setCount: 0,
                    xp: -event.xpRemoved,
                    kind: SkillLedgerEntryKind.decay,
                    detailsAvailable: false
                )
            }

            // A merge, not a full re-sort: `entries` already holds an earned
            // award's exercise-split rows in ascending exercise-index order
            // at their shared timestamp (`exactExerciseRows`,
            // `detailedRowsResolveThroughWorkoutHistory`), and a comparator
            // keyed only on `occurredAt` would be free to reorder same-
            // timestamp rows however its tie-break liked. Interleaving two
            // already-ordered sequences, taking `entries[i]` whenever
            // `decayEntries[j]` is not strictly newer, keeps that guarantee
            // intact and only decides where each decay row falls between
            // award rows.
            var merged: [SkillLedgerEntryPayload] = []
            merged.reserveCapacity(entries.count + decayEntries.count)
            var awardIndex = 0
            var decayIndex = 0
            while awardIndex < entries.count, decayIndex < decayEntries.count {
                if decayEntries[decayIndex].occurredAt > entries[awardIndex].occurredAt {
                    merged.append(decayEntries[decayIndex])
                    decayIndex += 1
                } else {
                    merged.append(entries[awardIndex])
                    awardIndex += 1
                }
            }
            merged.append(contentsOf: entries[awardIndex...])
            merged.append(contentsOf: decayEntries[decayIndex...])

            // Only the awards side needs trimming, not both (should-fix,
            // second review — corrected after the first attempt trimmed
            // *awards* whenever decay was the truncated list, which decay
            // almost always is: nightly, it accumulates far faster than
            // awards do, so treating its truncation as symmetric silently
            // dropped real, complete award history that had nothing to do
            // with the bug). When awards are truncated, the page is only
            // verified complete down to the oldest award shown; a decay row
            // older than that is not proof nothing was earned in that
            // period, since an older award exists but was not fetched — the
            // gap the finding describes. Decay being truncated is not the
            // same problem: awards stay exactly as complete as they were
            // fetched, so no award row needs trimming for it.
            if awardsHasMore, let awardsCutoff = entries.last?.occurredAt {
                merged.removeAll { $0.kind == SkillLedgerEntryKind.decay && $0.occurredAt < awardsCutoff }
            }

            return SkillLedgerPage(entries: merged, hasMore: awardsHasMore || decayHasMore,
                weeklyXP: weeklyXP, todayXP: todayXP)
        }
    }
}

/// This graph reports canonical current earned XP, not the ledger's frozen
/// original awards or their separately dated correction rows. Bonus weekends
/// are already in the stored training award and Energy uses the same projection
/// as headline earned totals. The separate muscle_memory_event bonus, grants
/// and decay never enter this query. No receipt or progression row is changed.
/// Today is the day that holds `date`, counted from its own week's rows.
private func readEarnedXP(for skill: Skill, at date: Date, from db: Database,
                          user: UserID) throws -> (today: Double, weekly: [WeeklyXPPayload]) {
    let calendar = SkillWeeklyXP.calendar
    let starts = SkillWeeklyXP.weekStarts(containing: date)
    guard let first = starts.first, let last = starts.last,
          let end = calendar.date(byAdding: .weekOfYear, value: 1, to: last) else {
        throw Projection.Error.invalidEntry
    }
    let startOfToday = calendar.startOfDay(for: date)
    var today = 0.0
    var totals = Dictionary(uniqueKeysWithValues: starts.map { ($0, 0.0) })
    let rows = try Row.fetchAll(db, sql: """
        SELECT event.id, event.occurred_at,
               event.xp * (\(recoveryEnergyXPProgressionProjectionSQL)) AS xp
        FROM xp_event event
        LEFT JOIN recovery_energy_xp_outcome outcome
          ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE event.user_id = ? AND event.skill = ? AND event.kind = 'earned'
          AND event.occurred_at >= ? AND event.occurred_at < ?
        ORDER BY event.occurred_at, event.id
        """, arguments: [user.rawValue, skill.rawValue, first.timeIntervalSince1970, end.timeIntervalSince1970])
    for row in rows {
        let xp: Double = row["xp"], time: Double = row["occurred_at"]
        let occurredAt = Date(timeIntervalSince1970: time)
        guard xp.isFinite, xp >= 0, time.isFinite,
              let week = calendar.dateInterval(of: .weekOfYear, for: occurredAt)?.start,
              let previous = totals[week], (previous + xp).isFinite else {
            throw SQLiteSkillLedgerError.invalidStoredAward(id: row["id"])
        }
        totals[week] = previous + xp
        if calendar.startOfDay(for: occurredAt) == startOfToday { today += xp }
    }
    return (today, starts.map { WeeklyXPPayload(weekStart: $0, xp: totals[$0]!) })
}

private struct StoredSkillAward {
    let id: Int64
    let workoutID: String
    let workoutTitle: String?
    let occurredAt: Double
    let xp: Double
    let kind: String
}

private struct StoredExerciseContribution {
    let index: Int
    let title: String
    let templateID: String?
    let setCount: Int
    let xp: Double
}

private struct StoredDecayEvent {
    let id: Int64
    let evaluatedDay: String
    let occurredAt: Double
    let xpRemoved: Double
}

/// One row per past-grace night `SQLiteSkillDecayStore.evaluate` already
/// wrote to `skill_decay_event` (`UNIQUE (user_id, skill, evaluated_day)`),
/// most recent first — the same table `decayedBySkill` sums, so summing
/// these `xpRemoved` values reconciles with `SkillTotals.decayed` exactly.
private func readDecayEvents(
    user: UserID,
    for skill: Skill,
    limit: Int,
    from db: Database
) throws -> [StoredDecayEvent] {
    // A night that is past grace but paused (`nt-decay-pause`) still gets a
    // `skill_decay_event` row so `lastEvaluatedDay` advances past it, but
    // `xp_removed` is 0 — nothing actually left the skill that night. Such a
    // row must never surface as an Atrophy history entry (it would read
    // "−0 XP · Removed by a night without practice" for a night that was, in
    // fact, an approved pause). Excluding it here costs nothing toward
    // reconciliation, because a zero-XP row never contributed to the sum
    // `decayedBySkill` already computes over the same table.
    try Row.fetchAll(
        db,
        sql: """
            SELECT id, evaluated_day, occurred_at, xp_removed
            FROM skill_decay_event
            WHERE user_id = ? AND skill = ? AND xp_removed > 0
            ORDER BY occurred_at DESC, id DESC
            LIMIT ?
            """,
        arguments: [user.rawValue, skill.rawValue, limit]
    ).map { row in
        StoredDecayEvent(
            id: row["id"],
            evaluatedDay: row["evaluated_day"],
            occurredAt: row["occurred_at"],
            xpRemoved: row["xp_removed"]
        )
    }
}

private func readAwards(
    user: UserID,
    for skill: Skill,
    limit: Int,
    from db: Database
) throws -> [StoredSkillAward] {
    try Row.fetchAll(
        db,
        sql: """
            SELECT event.id, event.workout_id, event.occurred_at,
                   event.xp * (\(recoveryEnergyXPProgressionProjectionSQL)) AS xp,
                   event.kind, history.title AS workout_title
            FROM xp_event event
            LEFT JOIN workout_log history
                ON history.workout_id = event.workout_id
               AND history.user_id = event.user_id
            LEFT JOIN recovery_energy_xp_outcome outcome
                ON \(activityAwareEnergyOutcomeJoinSQL())
            WHERE event.user_id = ? AND event.skill = ? AND event.xp > 0
              AND (
                  event.kind != 'earned'
                  OR outcome.status IS NULL
                  OR outcome.status != 'pending'
              )
            ORDER BY event.occurred_at DESC, event.id DESC
            LIMIT ?
            """,
        arguments: [user.rawValue, skill.rawValue, limit]
    ).map { row in
        StoredSkillAward(
            id: row["id"],
            workoutID: row["workout_id"],
            workoutTitle: row["workout_title"],
            occurredAt: row["occurred_at"],
            xp: row["xp"],
            kind: row["kind"]
        )
    }
}

private func readExerciseContributions(
    user: UserID,
    for skill: Skill,
    workoutIDs: [String],
    from db: Database
) throws -> [String: [StoredExerciseContribution]] {
    let workoutIDs = Array(Set(workoutIDs))
    guard !workoutIDs.isEmpty else { return [:] }

    let placeholders = Array(repeating: "?", count: workoutIDs.count)
        .joined(separator: ", ")
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT set_xp.workout_id, exercise.exercise_index, exercise.title,
                   exercise.template_id, COUNT(*) AS set_count,
                   SUM(set_xp.xp * (\(recoveryEnergyXPMultiplierSQL))) AS xp
            FROM workout_set_xp set_xp
            JOIN workout_exercise exercise
              ON exercise.workout_id = set_xp.workout_id
             AND exercise.exercise_index = set_xp.exercise_index
             AND exercise.user_id = set_xp.user_id
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = set_xp.workout_id
             AND outcome.user_id = set_xp.user_id
            WHERE set_xp.user_id = ? AND set_xp.skill = ?
              AND set_xp.workout_id IN (\(placeholders))
            GROUP BY set_xp.workout_id, exercise.exercise_index, exercise.title,
                     exercise.template_id
            HAVING SUM(set_xp.xp) > 0
            ORDER BY exercise.exercise_index ASC
            """,
        arguments: StatementArguments([user.rawValue, skill.rawValue] + workoutIDs)
    )

    var result: [String: [StoredExerciseContribution]] = [:]
    for row in rows {
        let workoutID: String = row["workout_id"]
        let contribution = StoredExerciseContribution(
            index: row["exercise_index"],
            title: row["title"],
            templateID: row["template_id"],
            setCount: row["set_count"],
            xp: row["xp"]
        )
        guard contribution.xp.isFinite, contribution.xp >= 0 else {
            // The owning award is validated separately; use its mismatch error
            // rather than allowing a non-JSON number through the read API.
            throw SQLiteSkillLedgerError.attributionMismatch(
                workoutID: workoutID,
                skill: skill
            )
        }
        result[workoutID, default: []].append(contribution)
    }
    return result
}

private func fallbackTitle(for kind: String, workoutID: String) -> String {
    kind == XPKind.granted.rawValue ? grantTitle(forAwardID: workoutID) : "Workout"
}

/// A lamp's award id names its grade (`LampSpend.awardID`) and a Whetstone's
/// names the stone, so the row reads as the item rather than as anonymous
/// granted XP.
func grantTitle(forAwardID id: String) -> String {
    if id.hasPrefix("plum-knot-") { return "Plum Knot" }
    let itemID = LampSpend.grade(fromAwardID: id)?.itemID ?? Whetstone.parse(awardID: id).map { _ in Whetstone.itemID }
    return itemID.flatMap { ItemCatalog.item($0)?.name } ?? "Granted XP"
}
