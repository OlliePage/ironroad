import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// One account transaction owns the rolling-week receipt and its delivery fan-out.
/// Forecasts are read-only; they never repair or materialize historical XP.
public struct SQLiteDecayDigestStore: DecayDigestStore {
    private let database: IronroadDatabase
    private let enabled: Bool
    private let deliveryCreationEnabled: Bool
    private let bodyMassResolver: ProjectionBodyMassResolver

    public init(database: IronroadDatabase, enabled: Bool = false, deliveryCreationEnabled: Bool = false,
                bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) {
        self.database = database
        self.enabled = enabled
        self.deliveryCreationEnabled = deliveryCreationEnabled
        self.bodyMassResolver = bodyMassResolver
    }

    /// Current skill totals and their short-lived warning share one read
    /// transaction and one source history. No forecast state is persisted.
    public func skillsSnapshot(at now: Date, for user: UserID) async throws -> DecaySkillSnapshot? {
        guard enabled else { return nil }
        let forecastAt = now.addingTimeInterval(DecayDigestConstants.warningSeconds)
        guard now.timeIntervalSince1970.isFinite, now.timeIntervalSince1970 >= -62_135_596_800,
              forecastAt.timeIntervalSince1970 < 253_402_300_800 else { throw WorkoutOutcomeStoreError.validation }
        return try await database.writer.read { db in
            let snapshots = try readDecaySnapshots(at: now, forecastAt: forecastAt, in: db, for: user,
                                                  bodyMassResolver: bodyMassResolver, levelFallsSince: LevelFall.since(now))
            let skills = try DecayDigest.forecast(current: snapshots.current, future: snapshots.future)
            let forecast = try SkillDecayForecastPayload(generatedAt: now, forecastAt: forecastAt,
                validUntil: now.addingTimeInterval(SkillDecayForecastPayload.freshnessSeconds), skills: skills).validated()
            return DecaySkillSnapshot(totals: Skill.allCases.compactMap { snapshots.current[$0] }, forecast: forecast, decayStartsAt: snapshots.decayStartsAt,
                dropDates: try decayIsPaused(at: now, in: db, for: user) ? [:] : snapshots.dropDates, levelFalls: snapshots.levelFalls,
                bestsHeld: snapshots.bestsHeld)
        }
    }

    public func saved(eventID: String, for user: UserID) async throws -> WorkoutSavedFacts? {
        guard enabled else { return nil }
        return try await database.writer.read { db in
            guard let outcome = try readStoredWorkoutOutcome(eventID: eventID, for: user, from: db) else { return nil }
            let (entries, _) = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver)
            // A run logged inside the workout is a record of its own. One that
            // another app had sent first belongs to that earlier session.
            let own = try Set(String.fetchAll(db, sql: """
                SELECT activity_id FROM activity_record WHERE user_id = ? AND source = 'hevy' AND source_workout_id = ?
                    AND link_state IN ('founding', 'separated')
                """, arguments: [user.rawValue, outcome.workoutID])).union([outcome.workoutID])
            guard let endedAt = entries.filter({ own.contains($0.id) }).map(\.occurredAt).max() else { return nil }
            let earlier = entries.filter { $0.occurredAt <= endedAt && !own.contains($0.id) }
            let pauses = SkillDecay.effectiveIntervals(try rawPauseIntervals(in: db, for: user), rules: .default, now: endedAt)
            let isPaused = pauses.contains { $0.start <= endedAt && ($0.end.map { $0 > endedAt } ?? true) }
            let speeds = try decaySpeeds(in: db, for: user)
            func standing(_ stream: [ProjectionEntry]) throws -> ProjectionState {
                try Projection.folded(stream: stream, versions: ScoringVersion.registry, decayPauses: pauses, decaySpeeds: speeds,
                                      keepsXPChanges: true).snapshot(evaluateDecayThrough: endedAt)
            }
            let before = try standing(earlier), after = try standing(earlier + entries.filter { own.contains($0.id) })
            func fading(_ skill: Skill, in state: ProjectionState) -> SkillFading? {
                guard let held = state.totals[skill] else { return nil }
                return SkillFading(level: held.level, best: state.bestsHeld?.level(of: held), decayStartsAt: state.decayStartsAt[skill],
                                   dropsAt: isPaused ? nil : state.dropDates[skill]?.first, now: endedAt)
            }
            let saved = Skill.allCases.compactMap { skill -> SavedSkill? in
                guard fading(skill, in: before) != nil, let old = before.totals[skill], let new = after.totals[skill], let bests = before.bestsHeld,
                      let started = before.decayStartsAt[skill], let starts = after.decayStartsAt[skill], starts > started else { return nil }
                return SavedSkill(skill: skill, levelBefore: old.level, levelAfter: new.level, bestLevel: bests.level(of: old))
            }
            let left = Skill.allCases.compactMap { skill in
                saved.contains { $0.skill == skill } ? nil : fading(skill, in: after).map { StillFadingSkill(skill: skill, levelsLost: $0.levelsLost) }
            }
            return WorkoutSavedFacts(workoutTitle: outcome.workoutTitle, endedAt: endedAt, payload: .init(saved: saved, stillFading: left))
        }
    }

    public func evaluate(at now: Date, for user: UserID) async throws -> DecayDigestEvaluation {
        guard enabled else { return .silent }
        let forecastAt = now.addingTimeInterval(DecayDigestConstants.warningSeconds)
        guard now.timeIntervalSince1970.isFinite, now.timeIntervalSince1970 >= -62_135_596_800,
              forecastAt.timeIntervalSince1970 < 253_402_300_800 else { throw WorkoutOutcomeStoreError.validation }
        return try await database.writer.write { db in
            if let last = try Double.fetchOne(db, sql: "SELECT MAX(occurred_at) FROM decay_digest_event WHERE user_id = ?", arguments: [user.rawValue]),
               now.timeIntervalSince1970 - last < DecayDigestConstants.minimumIntervalSeconds {
                return .tooSoon
            }
            let skills = try readDecayDigestForecast(at: now, forecastAt: forecastAt, in: db, for: user,
                                                    bodyMassResolver: bodyMassResolver)
            guard !skills.isEmpty else { return .silent }
            let presentation = try DecayDigestContentV1.make(skills: skills, forecastAt: forecastAt)
            var eventID: String
            repeat {
                eventID = "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            } while try Bool.fetchOne(db, sql: """
                SELECT EXISTS (SELECT 1 FROM game_event WHERE event_id = ?)
                    OR EXISTS (SELECT 1 FROM correction_event WHERE event_id = ?)
                    OR EXISTS (SELECT 1 FROM decay_digest_event WHERE event_id = ?)
                """, arguments: [eventID, eventID, eventID]) ?? false
            _ = try DecayDigestOutcomePayload(id: eventID, occurredAt: now, finalizedAt: now,
                forecastAt: forecastAt, skills: skills, presentation: presentation, seenAt: nil).validated()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try db.execute(sql: """
                INSERT INTO decay_digest_event (user_id, event_id, schema_version, occurred_at, finalized_at,
                    forecast_at, skills_json, presentation_json) VALUES (?, ?, 1, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, eventID, now.timeIntervalSince1970, now.timeIntervalSince1970,
                    forecastAt.timeIntervalSince1970, String(decoding: try encoder.encode(skills), as: UTF8.self),
                    String(decoding: try encoder.encode(presentation), as: UTF8.self)])
            let preference = try Bool.fetchOne(db, sql: "SELECT decay_warnings FROM notification_preference WHERE user_id = ? AND singleton_id = 1",
                                               arguments: [user.rawValue]) ?? NotificationPreferenceSet.defaults.decayWarnings
            guard deliveryCreationEnabled, preference else { return .issued(eventID: eventID, deliveries: 0) }
            let registrations = try Row.fetchAll(db, sql: """
                SELECT installation_id, platform, revision FROM device_push_registration
                WHERE user_id = ? AND enabled = 1 ORDER BY installation_id, platform
                """, arguments: [user.rawValue])
            for registration in registrations {
                try db.execute(sql: """
                    INSERT INTO decay_digest_push_delivery (user_id, delivery_id, event_id, installation_id, platform,
                        registration_revision, apns_id, collapse_id, state, attempts, created_at, due_at, expires_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', 0, ?, ?, ?)
                    """, arguments: [user.rawValue, UUID().uuidString.lowercased(), eventID,
                        registration["installation_id"] as String, registration["platform"] as String,
                        registration["revision"] as Int, UUID().uuidString.lowercased(), eventID,
                        now.timeIntervalSince1970, now.timeIntervalSince1970,
                        now.addingTimeInterval(86_400).timeIntervalSince1970])
            }
            return .issued(eventID: eventID, deliveries: registrations.count)
        }
    }
}

func readDecayDigestForecast(at now: Date, forecastAt: Date, in db: Database, for user: UserID,
                            bodyMassResolver: ProjectionBodyMassResolver) throws -> [WorkoutOutcomeSkillProgression] {
    let snapshots = try readDecaySnapshots(at: now, forecastAt: forecastAt, in: db, for: user,
                                          bodyMassResolver: bodyMassResolver)
    return try DecayDigest.forecast(current: snapshots.current, future: snapshots.future)
}

/// Shared by immutable weekly receipts and live skill responses. Both derive
/// current/future totals from the caller's transaction without materialization.
private func readDecaySnapshots(at now: Date, forecastAt: Date, in db: Database, for user: UserID,
                               bodyMassResolver: ProjectionBodyMassResolver, levelFallsSince: Date? = nil) throws
    -> (current: [Skill: SkillTotals], future: [Skill: SkillTotals], decayStartsAt: [Skill: Date], dropDates: [Skill: [Date]],
        levelFalls: [LevelFall], bestsHeld: HeadlineNumbers.BestsHeld?) {
    let snapshots = try readDecayedStanding(at: [now, forecastAt], in: db, for: user, bodyMassResolver: bodyMassResolver,
                                            levelFallsSince: levelFallsSince, keepsBests: levelFallsSince != nil)
    return (current: snapshots[0].totals, future: snapshots[1].totals, decayStartsAt: snapshots[0].decayStartsAt,
            dropDates: snapshots[0].dropDates, levelFalls: snapshots[0].levelFalls, bestsHeld: snapshots[0].bestsHeld)
}

/// Totals with decay evaluated up to each of `dates` from the source
/// history, in the caller's transaction and never materialised: what
/// `GET /skills` shows while the decay forecast is on. The lamp spend prices
/// from the same read so it charges the level the phone was shown.
func readDecayedTotals(at dates: [Date], in db: Database, for user: UserID,
                       bodyMassResolver: ProjectionBodyMassResolver) throws -> [[Skill: SkillTotals]] {
    try readDecayedStanding(at: dates, in: db, for: user, bodyMassResolver: bodyMassResolver).map(\.totals)
}

/// The levels lost and the bests held are of the first of `dates`, and only when asked for.
func readDecayedStanding(at dates: [Date], in db: Database, for user: UserID,
                         bodyMassResolver: ProjectionBodyMassResolver, levelFallsSince: Date? = nil, keepsBests: Bool = false) throws
    -> [(totals: [Skill: SkillTotals], decayStartsAt: [Skill: Date], dropDates: [Skill: [Date]], levelFalls: [LevelFall],
         bestsHeld: HeadlineNumbers.BestsHeld?)] {
    let rawPauses = try rawPauseIntervals(in: db, for: user)
    // Open intervals continue into the forecast only while annual allowance remains.
    let pauses = dates.map { SkillDecay.effectiveIntervals(rawPauses, rules: .default, now: $0) }
    let speeds = try decaySpeeds(in: db, for: user)
    let recorded = try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM workout_scoring_input WHERE user_id = ?)
            OR EXISTS (SELECT 1 FROM derived_award WHERE user_id = ?)
        """, arguments: [user.rawValue, user.rawValue]) ?? false
    if recorded {
        let (entries, _) = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver)
        return try zip(dates, pauses).map { date, pauses in
            let isShown = date == dates.first
            let fold = try Projection.folded(stream: entries, versions: ScoringVersion.registry, decayPauses: pauses, decaySpeeds: speeds,
                                             levelFallsSince: isShown ? levelFallsSince : nil, keepsXPChanges: isShown && keepsBests)
            let state = try fold.snapshot(evaluateDecayThrough: date)
            return (state.totals, state.decayStartsAt, state.dropDates, LevelFall.all(in: state, of: fold, stream: entries, at: date),
                    state.bestsHeld)
        }
    }
    let baseline = try readLegacyDigestTotals(in: db, for: user)
    let bestsHeld: HeadlineNumbers.BestsHeld? = try keepsBests ? readBestsHeld(for: user, from: db) : nil
    let lastFed = try Row.fetchAll(db, sql: """
        SELECT skill, MAX(occurred_at) AS last_fed FROM xp_event
        WHERE user_id = ? AND kind = 'earned' GROUP BY skill
        """, arguments: [user.rawValue]).reduce(into: [Skill: Date]()) { result, row in
            guard let skill = Skill(rawValue: row["skill"]) else { return }
            result[skill] = Date(timeIntervalSince1970: row["last_fed"])
        }
    return try zip(dates, pauses).map { date, pauses in
        let totals = try Dictionary(uniqueKeysWithValues: baseline.map { row in
            let planned = try legacyDecayPlan(row.skill, at: date, in: db, for: user,
                rules: SkillDecay.Rules.default.group(for: row.skill), speeds: speeds, pausedIntervals: pauses)
            return (row.skill, SkillTotals(skill: row.skill, earned: row.earned, granted: row.granted,
                decayed: row.decayed + planned.reduce(0) { $0 + $1.xpRemoved }, muscleMemory: row.muscleMemory))
        })
        let starts = lastFed.reduce(into: [Skill: Date]()) { result, row in
            let rules = SkillDecay.rules(at: date, base: SkillDecay.Rules.default.group(for: row.key), speeds: speeds)
            result[row.key] = SkillDecay.graceEndInstant(lastFedAt: row.value, graceDays: rules.graceDays, pausedIntervals: pauses)
        }
        let drops = lastFed.reduce(into: [Skill: [Date]]()) { result, row in
            guard let first = speeds.first, first.startsAt <= date, let held = totals[row.key] else { return }
            result[row.key] = SkillDecay.drops(currentTotal: held.total, peakXP: held.earned + held.granted, lastFedAt: row.value,
                now: date, rules: SkillDecay.rules(at: date, base: SkillDecay.Rules.default.group(for: row.key), speeds: speeds),
                pausedIntervals: pauses)
        }
        return (totals, starts, drops, [], date == dates.first ? bestsHeld : nil)
    }
}

/// Whether a pause is holding every skill still at `now`, allowance included.
/// It holds a dropped pile as well (`SQLiteFightStore`).
func decayIsPaused(at now: Date, in db: Database, for user: UserID) throws -> Bool {
    let raw = try rawPauseIntervals(in: db, for: user)
    guard raw.contains(where: { $0.end == nil && $0.start <= now }) else { return false }
    let held = SkillDecay.effectiveIntervals(raw, rules: .default, now: now)
    return held.last?.end.map { $0 >= now } ?? true
}

/// Isolated scoped snapshot: legacy Stats/history scoping repairs are separate work.
/// Both XP and muscle-memory outcomes must match the owning account.
private func readLegacyDigestTotals(in db: Database, for user: UserID) throws -> [SkillTotals] {
    let amounts = try Row.fetchAll(db, sql: """
        SELECT event.skill, event.kind, SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS total
        FROM xp_event event LEFT JOIN recovery_energy_xp_outcome outcome
            ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE event.user_id = ? GROUP BY event.skill, event.kind
        """, arguments: [user.rawValue])
    let bonuses = try Row.fetchAll(db, sql: """
        SELECT event.skill, SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS total
        FROM (SELECT user_id, workout_id, skill, xp_bonus AS xp, 'earned' AS kind FROM muscle_memory_event WHERE user_id = ?) event
        LEFT JOIN recovery_energy_xp_outcome outcome
            ON \(activityAwareEnergyOutcomeJoinSQL())
        GROUP BY event.skill
        """, arguments: [user.rawValue])
    let removals = try Row.fetchAll(db, sql: "SELECT skill, SUM(xp_removed) AS total FROM skill_decay_event WHERE user_id = ? GROUP BY skill", arguments: [user.rawValue])
    return Skill.allCases.map { skill in
        func value(_ rows: [Row], kind: XPKind? = nil) -> Double {
            rows.first { ($0["skill"] as String) == skill.rawValue && (kind == nil || ($0["kind"] as String) == kind!.rawValue) }?["total"] as Double? ?? 0
        }
        return SkillTotals(skill: skill, earned: value(amounts, kind: .earned), granted: value(amounts, kind: .granted),
                           decayed: value(removals), muscleMemory: value(bonuses))
    }
}

func readStoredDecayDigest(eventID: String, for user: UserID, from db: Database) throws -> DecayDigestOutcomePayload? {
    guard let row = try Row.fetchOne(db, sql: "SELECT * FROM decay_digest_event WHERE user_id = ? AND event_id = ?", arguments: [user.rawValue, eventID]) else { return nil }
    do {
        let skills: String = row["skills_json"]
        let presentation: String = row["presentation_json"]
        return try DecayDigestOutcomePayload(schemaVersion: row["schema_version"], id: row["event_id"],
            occurredAt: Date(timeIntervalSince1970: row["occurred_at"]), finalizedAt: Date(timeIntervalSince1970: row["finalized_at"]),
            forecastAt: Date(timeIntervalSince1970: row["forecast_at"]),
            skills: JSONDecoder().decode([WorkoutOutcomeSkillProgression].self, from: Data(skills.utf8)),
            presentation: JSONDecoder().decode(WorkoutOutcomePresentationPayload.self, from: Data(presentation.utf8)),
            seenAt: (row["seen_at"] as Double?).map(Date.init(timeIntervalSince1970:))).validated()
    } catch { throw WorkoutOutcomeStoreError.corruption }
}
