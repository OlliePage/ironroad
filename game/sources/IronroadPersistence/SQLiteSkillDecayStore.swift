import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Atrophy materialization uses the same chronological fold as scoring and
/// replay. A previous partial-day checkpoint is updated as time advances;
/// evaluation cadence therefore cannot change Stats or the canonical rows.
/// Histories predating every recoverable scoring/derived input retain the
/// legacy append-only evaluator below. Mixed unknown inputs refuse replay.
public struct SQLiteSkillDecayStore: SkillDecayStore {
    private let database: IronroadDatabase
    private let legacyRules: SkillDecay.Rules
    private let bodyMassResolver: ProjectionBodyMassResolver

    /// `rules` preserves the pre-projection legacy evaluator's configuration.
    /// Recoverable entries always use their stamped version's decay rules;
    /// this argument cannot silently change historical scoring semantics.
    public init(database: IronroadDatabase, rules: SkillDecay.Rules = .default,
                bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) {
        self.database = database
        self.legacyRules = rules
        self.bodyMassResolver = bodyMassResolver
    }

    @discardableResult
    public func evaluate(at now: Date, for user: UserID) async throws -> SkillDecayBatch {
        try validate(occurredAt: now)

        return try await database.writer.write { db in
            if try hasRecordedInputs(in: db, for: user) {
                return try evaluateProjectedDecay(at: now, in: db, for: user, bodyMassResolver: bodyMassResolver)
            }
            // Atrophy's manual pause: one effective-interval list, computed
            // once per evaluation and shared by every skill, exactly as
            // `docs/superpowers/specs/2026-09-15-decay-pause-design.md`
            // decides. The recorded-inputs branch above reaches the same
            // list through `Projection.replay(decayPauses:)`.
            let rawPauses = try skillPauseIntervals(in: db, for: user)
            let speeds = try decaySpeeds(in: db, for: user)
            let effectivePauses = SkillDecay.effectiveIntervals(rawPauses, rules: .default, now: now)
            var appendedRowCount = 0
            var totalXPRemoved = 0.0
            for skill in Skill.allCases {
                let (appended, removed) = try evaluateOneSkill(
                    skill,
                    at: now,
                    in: db,
                    for: user,
                    rules: legacyRules.group(for: skill),
                    speeds: speeds,
                    pausedIntervals: effectivePauses
                )
                appendedRowCount += appended
                totalXPRemoved += removed
            }
            try reconcileProtectedEnergyHistory(operation: .decay(id: UUID().uuidString.lowercased(), at: now), in: db, for: user)
            return SkillDecayBatch(
                appendedRowCount: appendedRowCount,
                totalXPRemoved: totalXPRemoved
            )
        }
    }

    public func decayedBySkill(for user: UserID) async throws -> [Skill: Double] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT skill, SUM(xp_removed) AS total
                    FROM skill_decay_event
                    WHERE user_id = ?
                    GROUP BY skill
                    """,
                arguments: [user.rawValue]
            ).reduce(into: [:]) { result, row in
                let skillRaw: String = row["skill"]
                guard let skill = Skill(rawValue: skillRaw) else { return }
                result[skill] = row["total"] as Double? ?? 0
            }
        }
    }
}

/// Whether this player's history can be worked out again from what is kept. A
/// workout from Apple Health can: somebody who has nothing else is as replayable
/// as anybody, and the older sum never puts back what an earlier night took.
func hasRecordedInputs(in db: Database, for user: UserID) throws -> Bool {
    try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM workout_scoring_input WHERE user_id = :user)
            OR EXISTS (SELECT 1 FROM derived_award WHERE user_id = :user)
            OR EXISTS (SELECT 1 FROM activity WHERE user_id = :user)
        """, arguments: ["user": user.rawValue]) ?? false
}

/// One skill's day-by-day catch-up, run inside `evaluate`'s single write
/// transaction. Returns how many rows this call appended and the XP they
/// removed; both are zero when the skill has never been fed, or is still
/// within grace.
private func evaluateOneSkill(
    _ skill: Skill,
    at now: Date,
    in db: Database,
    for user: UserID,
    rules: SkillDecay.GroupRules,
    speeds: [SkillDecay.SpeedChange],
    pausedIntervals: [SkillDecay.PauseInterval]
) throws -> (appended: Int, removed: Double) {
    let rows = try legacyDecayPlan(skill, at: now, in: db, for: user, rules: rules, speeds: speeds,
                                   pausedIntervals: pausedIntervals)
    var appended = 0
    var removed = 0.0
    for row in rows {
        try db.execute(sql: """
            INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
            VALUES (?, ?, ?, ?, ?) ON CONFLICT(user_id, skill, evaluated_day) DO NOTHING
            """, arguments: [user.rawValue, skill.rawValue, String(row.evaluatedDay), row.xpRemoved,
                              row.occurredAt!.timeIntervalSince1970])
        if db.changesCount == 1 { appended += 1; removed += row.xpRemoved }
    }
    return (appended, removed)
}

/// The peak: earned + granted, with the same recovery-energy projection
/// multiplier `SQLiteSkillXPStore.totals` applies, so decay measures against
/// the same total the app ever displays. Extracted from `legacyDecayPlan` so
/// a test can call the real query directly (review finding 9, PR #187, 28
/// Sep 2026) instead of restating it, which would stay green if the two
/// drifted apart again.
func legacyPeakXP(_ skill: Skill, in db: Database, for user: UserID) throws -> Double {
    try Double.fetchOne(
        db,
        sql: """
            SELECT COALESCE(SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))), 0)
            FROM xp_event event
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON \(activityAwareEnergyOutcomeJoinSQL())
            WHERE event.user_id = ? AND event.skill = ?
            """,
        arguments: [user.rawValue, skill.rawValue]
    ) ?? 0
}

/// What muscle memory has paid a skill, under the same Energy multiplier. A
/// skill fades from everything it holds, and this is part of it.
private func legacyMuscleMemoryXP(_ skill: Skill, in db: Database, for user: UserID) throws -> Double {
    try Double.fetchOne(db, sql: """
        SELECT COALESCE(SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))), 0)
        FROM (SELECT user_id, workout_id, skill, xp_bonus AS xp, 'earned' AS kind FROM muscle_memory_event WHERE user_id = ?) event
        LEFT JOIN recovery_energy_xp_outcome outcome ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE event.skill = ?
        """, arguments: [user.rawValue, skill.rawValue]) ?? 0
}

/// Read-only legacy plan shared by nightly materialization and digest forecasts.
/// Existing append-only checkpoints retain their historical semantics.
func legacyDecayPlan(
    _ skill: Skill,
    at now: Date,
    in db: Database,
    for user: UserID,
    rules: SkillDecay.GroupRules,
    speeds: [SkillDecay.SpeedChange],
    pausedIntervals: [SkillDecay.PauseInterval]
) throws -> [ProjectedDecayEvent] {
    // "Grace resets on any session that feeds it" — `granted` XP does not
    // reset grace, a lamp is not a session, so only `earned` rows anchor it.
    guard let lastFedAtSeconds = try Double.fetchOne(
        db,
        sql: """
            SELECT MAX(occurred_at) FROM xp_event
            WHERE user_id = ? AND skill = ? AND kind = 'earned'
            """,
        arguments: [user.rawValue, skill.rawValue]
    ) else {
        return []
    }
    let lastFedAt = Date(timeIntervalSince1970: lastFedAtSeconds)

    let peakXP = try legacyPeakXP(skill, in: db, for: user)
    guard peakXP.isFinite, peakXP > 0 else { return [] }

    // One definition, shared with the projection fold, so the nightly rows
    // and a replay agree on the first decayed day under a pause or a speed.
    let fadingStartsAt = SkillDecay.fadingStartsAt(
        lastFedAt: lastFedAt, base: rules, speeds: speeds, pausedIntervals: pausedIntervals
    )
    guard fadingStartsAt < now else { return [] }
    let firstDayPastGrace = epochDay(fadingStartsAt)
    let endDay = epochDay(now)

    let lastEvaluatedDay = try Int.fetchOne(
        db,
        sql: """
            SELECT MAX(CAST(evaluated_day AS INTEGER)) FROM skill_decay_event
            WHERE user_id = ? AND skill = ?
            """,
        arguments: [user.rawValue, skill.rawValue]
    )
    // Skips any day still inside the *current* grace window — including
    // every day between an old evaluation and a session that has since
    // reset `lastFedAt` — so a grace reset produces no rows until this
    // skill's new grace has itself elapsed.
    let startDay = max(firstDayPastGrace, (lastEvaluatedDay.map { $0 + 1 }) ?? firstDayPastGrace)
    guard startDay <= endDay else { return [] }

    var decayedSoFar = try Double.fetchOne(
        db,
        sql: """
            SELECT COALESCE(SUM(xp_removed), 0) FROM skill_decay_event
            WHERE user_id = ? AND skill = ?
            """,
        arguments: [user.rawValue, skill.rawValue]
    ) ?? 0

    let muscleMemoryXP = speeds.isEmpty ? 0 : try legacyMuscleMemoryXP(skill, in: db, for: user)
    var fadedThrough = try Double.fetchOne(
        db, sql: "SELECT MAX(occurred_at) FROM skill_decay_event WHERE user_id = ? AND skill = ?",
        arguments: [user.rawValue, skill.rawValue]
    ).map(Date.init(timeIntervalSince1970:)) ?? lastFedAt

    var rows: [ProjectedDecayEvent] = []

    for day in startDay...endDay {
        // Every day but the last is evaluated at its own end (the start of
        // the next calendar day); the last uses `now` itself, since it may
        // be only partway through — using its end would project decay for
        // time that has not happened yet.
        let checkpoint = day == endDay
            ? now
            : Date(timeIntervalSince1970: Double(day + 1) * secondsPerDay)
        let amount = SkillDecay.amountToRemove(
            peakXP: peakXP,
            decayedXP: decayedSoFar,
            muscleMemoryXP: muscleMemoryXP,
            lastFedAt: lastFedAt,
            from: max(lastFedAt, fadedThrough),
            to: checkpoint,
            base: rules,
            speeds: speeds,
            pausedIntervals: pausedIntervals
        )
        fadedThrough = checkpoint

        rows.append(ProjectedDecayEvent(skill: skill, evaluatedDay: day, xpRemoved: amount, occurredAt: checkpoint))
        decayedSoFar += amount
    }

    return rows
}

/// What every sum of a skill's fading waits through: the player's own pauses,
/// and all the time before they joined. Anything else a pause holds still, such
/// as a dropped pile, reads `rawPauseIntervals`.
func skillPauseIntervals(in db: Database, for user: UserID) throws -> [SkillDecay.PauseInterval] {
    try (joinedAt(in: db, for: user).map { [.beforeJoining(at: $0)] } ?? []) + rawPauseIntervals(in: db, for: user)
}

/// This user's raw pause intervals from `decay_pause`, unsorted and
/// untruncated -- exactly as stored. `SkillDecay.effectiveIntervals` is the
/// only place that turns this into what an evaluation may actually use.
func rawPauseIntervals(in db: Database, for user: UserID) throws -> [SkillDecay.PauseInterval] {
    try Row.fetchAll(
        db,
        sql: "SELECT started_at, ended_at FROM decay_pause WHERE user_id = ?",
        arguments: [user.rawValue]
    ).map { row in
        let startedAt: Double = row["started_at"]
        let endedAt: Double? = row["ended_at"]
        return SkillDecay.PauseInterval(
            start: Date(timeIntervalSince1970: startedAt),
            end: endedAt.map { Date(timeIntervalSince1970: $0) }
        )
    }
}

private let secondsPerDay: Double = 86_400

private func epochDay(_ date: Date) -> Int {
    Int((date.timeIntervalSince1970 / secondsPerDay).rounded(.down))
}
