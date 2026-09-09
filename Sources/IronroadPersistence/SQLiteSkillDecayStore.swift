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
            let hasRecordedInputs = try Bool.fetchOne(db, sql: """
                SELECT EXISTS (SELECT 1 FROM workout_scoring_input WHERE user_id = ?)
                    OR EXISTS (SELECT 1 FROM derived_award WHERE user_id = ?)
                """, arguments: [user.rawValue, user.rawValue]) ?? false
            if hasRecordedInputs {
                return try evaluateProjectedDecay(at: now, in: db, for: user, bodyMassResolver: bodyMassResolver)
            }
            var appendedRowCount = 0
            var totalXPRemoved = 0.0
            for skill in Skill.allCases {
                let (appended, removed) = try evaluateOneSkill(
                    skill,
                    at: now,
                    in: db,
                    for: user,
                    rules: legacyRules.group(for: skill)
                )
                appendedRowCount += appended
                totalXPRemoved += removed
            }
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

/// One skill's day-by-day catch-up, run inside `evaluate`'s single write
/// transaction. Returns how many rows this call appended and the XP they
/// removed; both are zero when the skill has never been fed, or is still
/// within grace.
private func evaluateOneSkill(
    _ skill: Skill,
    at now: Date,
    in db: Database,
    for user: UserID,
    rules: SkillDecay.GroupRules
) throws -> (appended: Int, removed: Double) {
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
        return (0, 0)
    }
    let lastFedAt = Date(timeIntervalSince1970: lastFedAtSeconds)

    // The peak: earned + granted, with the same recovery-energy projection
    // multiplier `SQLiteSkillXPStore.totals` applies, so decay measures
    // against the same total the app ever displays.
    let peakXP = try Double.fetchOne(
        db,
        sql: """
            SELECT COALESCE(SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))), 0)
            FROM xp_event event
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = event.workout_id
            WHERE event.user_id = ? AND event.skill = ?
            """,
        arguments: [user.rawValue, skill.rawValue]
    ) ?? 0
    guard peakXP.isFinite, peakXP > 0 else { return (0, 0) }

    let elapsedDaysNow = max(0, now.timeIntervalSince(lastFedAt) / secondsPerDay)
    guard elapsedDaysNow > rules.graceDays else { return (0, 0) }

    let graceEndInstant = lastFedAt.addingTimeInterval(rules.graceDays * secondsPerDay)
    let firstDayPastGrace = epochDay(graceEndInstant)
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
    guard startDay <= endDay else { return (0, 0) }

    var decayedSoFar = try Double.fetchOne(
        db,
        sql: """
            SELECT COALESCE(SUM(xp_removed), 0) FROM skill_decay_event
            WHERE user_id = ? AND skill = ?
            """,
        arguments: [user.rawValue, skill.rawValue]
    ) ?? 0

    var appended = 0
    var removed = 0.0

    for day in startDay...endDay {
        // Every day but the last is evaluated at its own end (the start of
        // the next calendar day); the last uses `now` itself, since it may
        // be only partway through — using its end would project decay for
        // time that has not happened yet.
        let checkpoint = day == endDay
            ? now
            : Date(timeIntervalSince1970: Double(day + 1) * secondsPerDay)
        let currentTotal = max(0, peakXP - decayedSoFar)
        let amount = SkillDecay.amountToRemove(
            currentTotal: currentTotal,
            peakXP: peakXP,
            lastFedAt: lastFedAt,
            evaluatedAt: checkpoint,
            rules: rules
        )

        try db.execute(
            sql: """
                INSERT INTO skill_decay_event
                    (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(user_id, skill, evaluated_day) DO NOTHING
                """,
            arguments: [
                user.rawValue, skill.rawValue, String(day), amount,
                checkpoint.timeIntervalSince1970
            ]
        )
        if db.changesCount == 1 {
            appended += 1
            removed += amount
            decayedSoFar += amount
        }
    }

    return (appended, removed)
}

private let secondsPerDay: Double = 86_400

private func epochDay(_ date: Date) -> Int {
    Int((date.timeIntervalSince1970 / secondsPerDay).rounded(.down))
}
