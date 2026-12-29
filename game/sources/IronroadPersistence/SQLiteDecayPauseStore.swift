import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteDecayPauseError: Error, Equatable {
    case invalidStoredPause
}

/// One row per pause in `decay_pause`, open while `ended_at` is NULL. Every
/// read derives the *effective*, allowance-truncated interval list
/// (`SkillDecay.effectiveIntervals`) fresh from the raw rows; nothing here
/// ever stores a truncated value, exactly as
/// `docs/superpowers/specs/2026-09-15-decay-pause-design.md` decides.
public struct SQLiteDecayPauseStore: DecayPauseStore {
    private struct StoredPause {
        let pauseID: String
        let startedAt: Date
        let endedAt: Date?
    }

    private let database: IronroadDatabase
    private let rules: SkillDecay.PauseRules

    public init(database: IronroadDatabase, rules: SkillDecay.PauseRules = .default) {
        self.database = database
        self.rules = rules
    }

    public func state(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload {
        try validate(occurredAt: now)
        return try await database.writer.read { db in
            try Self.readState(at: now, in: db, for: user, rules: rules)
        }
    }

    public func start(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload {
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            let pauses = try Self.storedPauses(in: db, for: user)
            // Idempotent: a pause already open answers the current state
            // rather than starting a second one or re-checking the allowance.
            guard !pauses.contains(where: { $0.endedAt == nil }) else {
                return try Self.state(from: pauses, at: now, for: user, rules: rules)
            }
            let effective = SkillDecay.effectiveIntervals(
                pauses.map { SkillDecay.PauseInterval(start: $0.startedAt, end: $0.endedAt) },
                rules: rules, now: now
            )
            let remaining = SkillDecay.remainingAllowanceSeconds(
                in: effective, forYearContaining: now, rules: rules
            )
            guard remaining > 0 else { throw DecayPauseError.allowanceExhausted }
            let pauseID = "pause_" + UUID().uuidString.lowercased()
            try db.execute(sql: """
                INSERT INTO decay_pause (user_id, pause_id, started_at, ended_at, created_at)
                VALUES (?, ?, ?, NULL, ?)
                """, arguments: [user.rawValue, pauseID, now.timeIntervalSince1970, now.timeIntervalSince1970])
            return try Self.readState(at: now, in: db, for: user, rules: rules)
        }
    }

    public func end(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload {
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            let pauses = try Self.storedPauses(in: db, for: user)
            if let open = pauses.first(where: { $0.endedAt == nil }) {
                try db.execute(sql: """
                    UPDATE decay_pause SET ended_at = ? WHERE user_id = ? AND pause_id = ?
                    """, arguments: [now.timeIntervalSince1970, user.rawValue, open.pauseID])
            }
            return try Self.readState(at: now, in: db, for: user, rules: rules)
        }
    }

    private static func storedPauses(in db: Database, for user: UserID) throws -> [StoredPause] {
        try Row.fetchAll(db, sql: """
            SELECT pause_id, started_at, ended_at FROM decay_pause
            WHERE user_id = ? ORDER BY started_at, pause_id
            """, arguments: [user.rawValue]).map { row in
            let startedAtRaw: Double = row["started_at"]
            let endedAtRaw: Double? = row["ended_at"]
            guard startedAtRaw.isFinite, endedAtRaw.map({ $0.isFinite }) ?? true else {
                throw SQLiteDecayPauseError.invalidStoredPause
            }
            return StoredPause(
                pauseID: row["pause_id"],
                startedAt: Date(timeIntervalSince1970: startedAtRaw),
                endedAt: endedAtRaw.map { Date(timeIntervalSince1970: $0) }
            )
        }
    }

    private static func readState(
        at now: Date, in db: Database, for user: UserID, rules: SkillDecay.PauseRules
    ) throws -> DecayPauseStatePayload {
        try state(from: storedPauses(in: db, for: user), at: now, for: user, rules: rules)
    }

    private static func state(
        from pauses: [StoredPause], at now: Date, for user: UserID, rules: SkillDecay.PauseRules
    ) throws -> DecayPauseStatePayload {
        let raw = pauses.map { SkillDecay.PauseInterval(start: $0.startedAt, end: $0.endedAt) }
        let effective = SkillDecay.effectiveIntervals(raw, rules: rules, now: now)
        let year = SkillDecay.utcYear(of: now)
        let remaining = SkillDecay.remainingAllowanceSeconds(
            in: effective, forYearContaining: now, rules: rules
        )

        var active: DecayPauseStatePayload.ActivePause?
        if let open = pauses.first(where: { $0.endedAt == nil }) {
            // The open pause is always the chronologically last raw
            // interval (a new one cannot start while one is open), so
            // *usually* the last effective interval is the one that covers
            // it -- whether or not it happened to merge with an
            // immediately-adjacent earlier pause. But when `now` here is
            // exactly the open pause's own `started_at` -- which is exactly
            // what the route handler's own reply computes, reading the row
            // straight back after inserting it with that same instant --
            // its raw interval is zero length once closed at `now`, and
            // `SkillDecay.effectiveIntervals` drops zero-length intervals by
            // design (see `futureIntervalDropped` in `SkillDecayPauseTests`).
            // `effective.last` is then whatever pause came before, which
            // must never be reported as *this* pause's cutoff: only trust it
            // when its end actually reaches the open pause's own start (that
            // condition also holds, harmlessly, for a genuinely merged
            // adjacent earlier pause). Otherwise nothing has truncated this
            // pause yet, so the honest answer is nil, not a stale time.
            let effectiveEnd = effective.last?.end
            let coversOpenPause = effectiveEnd.map { $0 >= open.startedAt } == true
            let allowanceCutoff = coversOpenPause ? effectiveEnd : nil
            active = .init(
                pauseID: open.pauseID,
                startedAt: open.startedAt,
                endsByAllowanceAt: (allowanceCutoff.map { $0 < now } == true) ? allowanceCutoff : nil
            )
        }

        let pausesThisYear = effective
            .filter { SkillDecay.utcYear(of: $0.start) == year }
            .map { DecayPauseStatePayload.PauseSummary(startedAt: $0.start, endedAt: $0.end) }

        return DecayPauseStatePayload(
            active: active,
            year: year,
            asOf: now,
            allowanceSeconds: rules.allowanceSecondsPerYear,
            remainingSeconds: remaining,
            pausesThisYear: pausesThisYear
        )
    }
}
