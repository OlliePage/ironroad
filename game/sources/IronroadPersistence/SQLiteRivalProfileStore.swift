import Foundation
import GRDB
import IronroadCore
import IronroadServer

func migrateRivalProfile(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE rival_profile (
            user_id TEXT PRIMARY KEY NOT NULL,
            revision INTEGER NOT NULL CHECK (revision > 0),
            state TEXT NOT NULL CHECK (state IN ('deferred', 'active', 'paused')),
            name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 20),
            difficulty TEXT NOT NULL CHECK (difficulty IN ('easy', 'normal', 'hardcore')),
            weekly_limit INTEGER NOT NULL CHECK (weekly_limit BETWEEN 0 AND 7),
            career_json TEXT
        );
        CREATE TABLE rival_meeting (
            user_id TEXT NOT NULL,
            week_start DOUBLE NOT NULL,
            workout_id TEXT NOT NULL,
            match_json BLOB,
            joined_at REAL,
            staked INTEGER DEFAULT 0,
            PRIMARY KEY (user_id, week_start, workout_id)
        );
        """)
    try migrateFriendOutfits(in: db)
}

/// A private opponent has no user ID of its own and writes no training history.
/// A staked visit keeps its draw until settlement. Only the meeting receipt
/// remains after that, through the following week for retries and the cap.
public struct SQLiteRivalProfileStore: RivalProfileStore {
    private let database: IronroadDatabase

    private let friends: SQLiteFriendStore

    private let roadVisits: Bool
    private let liftingVisits: RandomEventRules?

    public init(database: IronroadDatabase, friends: SQLiteFriendStore? = nil,
                roadVisits: Bool = false, liftingVisits: RandomEventRules? = nil) {
        self.roadVisits = roadVisits
        self.liftingVisits = liftingVisits
        self.database = database
        self.friends = friends ?? SQLiteFriendStore(database: database)
    }

    public func rowReceipt(runID: UUID, for user: UserID) async throws -> RivalRowReceipt {
        try await database.writer.read { db in
            // Unknown IDs, other players' rows and rejected visits all look alike.
            guard let row = try Row.fetchOne(db, sql: """
                SELECT outcome, CASE WHEN outcome = 'won' AND drop_candidate IS NOT NULL THEN drop_item END AS drop_item, EXISTS (
                    SELECT 1 FROM activity_track t WHERE t.user_id = r.user_id AND t.run_id = r.run_id COLLATE NOCASE
                ) AS uploaded
                FROM row_rival_outcome r WHERE user_id = ? AND run_id = ? AND meeting_id IS NOT NULL
                """, arguments: [user.rawValue, runID.uuidString.lowercased()]) else {
                return RivalRowReceipt(runID: runID, settled: true)
            }
            let settled = (row["outcome"] as String?) != nil || (row["uploaded"] as Bool)
            return RivalRowReceipt(runID: runID, settled: settled, itemID: row["drop_item"])
        }
    }

    public func profile(at now: Date, for user: UserID) async throws -> RivalProfile {
        try validate(occurredAt: now)
        return try await database.writer.write { db in try read(db, now, user) }
    }

    public func preview(at now: Date, for user: UserID) async throws -> RivalProfile {
        try validate(occurredAt: now)
        return try await database.writer.read { db in
            let allowance = try Self.allowance(db, now, user)
            let result = try RivalCalendar.preview(in: db, for: user, at: now, settings: allowance.settings)
            var profile = RivalProfile(settings: allowance.settings, weekStart: allowance.weekStart,
                                       trainingDays: allowance.trainingDays, meetingsThisWeek: allowance.meetingsThisWeek,
                                       season: result?.season)
            profile.confirmedTrainingDay = result?.confirmed
            return profile
        }
    }

    public func save(_ settings: RivalSettings, at now: Date, for user: UserID) async throws -> RivalProfile {
        try validate(occurredAt: now)
        guard let name = RivalSettings.keptName(settings.name), (0...7).contains(settings.weeklyLimit),
              settings.state != .unintroduced, settings.revision >= 0 else { throw RivalError.invalid }
        return try await database.writer.write { db in
            let current = try Self.settings(db, user)
            guard settings.revision == current.revision else { throw RivalError.stale }
            let introduced = current.state == .active || current.state == .paused
            guard settings.state == .active || settings.state == (introduced ? .paused : .deferred) else {
                throw RivalError.invalid
            }
            try db.execute(sql: """
                INSERT INTO rival_profile (user_id, revision, state, name, difficulty, weekly_limit)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(user_id) DO UPDATE SET revision = excluded.revision, state = excluded.state,
                    name = excluded.name, difficulty = excluded.difficulty, weekly_limit = excluded.weekly_limit
                """, arguments: [user.rawValue, current.revision + 1, settings.state.rawValue, name,
                                 settings.difficulty.rawValue, settings.weeklyLimit])
            return try read(db, now, user, previous: current)
        }
    }

    public func wager(_ request: RivalWagerRequest, at now: Date, for user: UserID) async throws -> RivalProfile {
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            try read(db, now, user, wager: request)
        }
    }

    public func meet(_ request: RivalMeetingRequest, start: TrainStartPayload? = nil, activity: ActivityType? = nil,
                     at now: Date, for user: UserID) async throws -> RivalProfile {
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            var profile = try read(db, now, user)
            profile.match = nil
            guard request.revision == profile.settings.revision, request.weekStart == profile.weekStart else {
                throw RivalError.stale
            }
            guard profile.settings.state == .active else { throw RivalError.unavailable }
            if request.rowGhostID != nil || request.rowMetres != nil {
                guard request.routineID == nil, request.rowGhostID != nil, request.rowMetres != nil,
                      request.workoutID.uuid.15 < 64 else { throw RivalError.unavailable }
            }
            // The route has re-opened this player's plan. Recheck the saved
            // occurrence in this transaction too, including on a lost reply.
            if let lift = request.liftPlan {
                guard request.scheduled == true, activity == nil, request.rowGhostID == nil, request.rowMetres == nil,
                      let start, start.routineID == request.routineID, start.rivalLiftPlan == lift, lift.matches(start),
                      try lift.isCurrent(in: db, for: user, on: now) else { throw RivalError.stale }
            } else if start?.planID != nil || start?.rivalLiftPlan != nil { throw RivalError.invalid }
            let week = profile.weekStart.timeIntervalSince1970
            let key: StatementArguments = [user.rawValue, week, request.workoutID.uuidString]
            if let row = try Row.fetchOne(db, sql: """
                SELECT match_json FROM rival_meeting WHERE user_id = ? AND week_start = ? AND workout_id = ?
                """, arguments: key) {
                if let data: Data = row["match_json"] { profile.match = try JSONDecoder().decode(RivalMatch.self, from: data) }
                guard profile.match?.routineID == request.routineID,
                      profile.match?.plannedVisit?.plan == request.liftPlan else { throw RivalError.stale }
                if let visit = profile.match?.plannedVisit {
                    guard visit.workoutID == request.workoutID, visit.revision == request.revision else { throw RivalError.stale }
                }
                profile.rowMeeting = try SQLiteRowRivalLedger.retry(in: db, for: user, request: request)
                return profile
            }
            if let lift = request.liftPlan {
                // The same plan opened on a second device cannot draw a second rival.
                let existing = try Row.fetchAll(db, sql: """
                    SELECT workout_id, match_json FROM rival_meeting WHERE user_id = ?
                    """, arguments: [user.rawValue])
                for row in existing {
                    if row["workout_id"] as String == request.workoutID.uuidString { throw RivalError.stale }
                    if let data: Data = row["match_json"],
                       try JSONDecoder().decode(RivalMatch.self, from: data).plannedVisit?.plan.id == lift.id {
                        throw RivalError.unavailable
                    }
                }
                let key = LoggedWorkouts.workoutID(for: request.workoutID.uuidString.lowercased())
                guard try Int.fetchOne(db, sql: """
                    SELECT 1 FROM logged_workout WHERE workout_id = ?
                    UNION ALL SELECT 1 FROM workout_log WHERE workout_id = ?
                    UNION ALL SELECT 1 FROM rook_wager WHERE workout_id = ?
                    """, arguments: [key, key, key]) == nil else { throw RivalError.stale }
            }
            // Preserve a reserved visit on retry, but never start a prize race on a stale offer.
            if request.rowGhostID != nil, profile.rowReturnsEnabled != true { throw RivalError.unavailable }
            guard profile.meetingsThisWeek < profile.effectiveLimit else { throw RivalError.unavailable }
            // The first workout of a new week might be the only chance to
            // answer last week's visitor. Keep existing meeting retries above.
            if (roadVisits || liftingVisits != nil), request.rowGhostID == nil,
               try RookVisitPool.registered(in: db, for: user) {
                let row = try Row.fetchOne(db, sql: """
                    SELECT * FROM random_event WHERE user_id = ?
                    ORDER BY arrived_at DESC, id DESC LIMIT 1
                    """, arguments: [user.rawValue])
                let latest = try row.map { try readRandomEvent($0, in: db, for: user) }
                if let event = latest, event.completedAt == nil, !event.hasDeparted(at: now) {
                    if let visit = event.rook {
                        if roadVisits, let race = visit.race, race.kind == activity, request.routineID == nil,
                           try randomEventCapability(in: db, for: user) != nil { throw RivalError.unavailable }
                        if liftingVisits != nil, let lift = visit.templateID,
                           start?.exercises.contains(where: { $0.templateID == lift }) == true { throw RivalError.unavailable }
                    }
                } else if let rules = liftingVisits, let start,
                          start.exercises.contains(where: { $0.targets.filter { $0.kind == "normal" }.count >= 3 }) {
                    // Check the same seeded arrival gate the score commit uses.
                    // Otherwise automatic practice takes every eligible routine.
                    // Only the completed workout can draw a visitor or a prize.
                    let id = LoggedWorkouts.workoutID(for: request.workoutID.uuidString.lowercased())
                    var stream = RandomEventGenerator.stream(seed: FNV1a64.hash(user.rawValue.utf8), sourceRef: id)
                    if RandomEventGenerator.arrives(stream: &stream, liveEventCount: 0,
                        lastArrivalAt: latest?.arrivedAt, now: now, rules: rules),
                       try smithAllowsArrival(at: now, rules: rules, in: db, for: user) {
                        throw RivalError.unavailable
                    }
                }
            }
            let today = SkillWeeklyXP.calendar.startOfDay(for: now)
            let plan = profile.season?.plan?.first { SkillWeeklyXP.calendar.isDate($0.date, inSameDayAs: today) }
            var data: Data?
            if let id = request.routineID {
                let visit = request.liftPlan.map { RivalPlanVisit(plan: $0, workoutID: request.workoutID, revision: request.revision) }
                guard let start, start.routineID == id, start.planID == visit?.plan.id,
                      let match = RivalMatch(start, settings: profile.settings, sessions: profile.season?.sessions ?? [],
                                             levels: profile.season?.levels, plannedVisit: visit) else { throw RivalError.unavailable }
                if request.scheduled == true, match.isFirstSession != true {
                    guard let plan, plan.activity == nil else { throw RivalError.unavailable }
                }
                data = try JSONEncoder().encode(match)
                profile.match = match
            } else if request.scheduled == true {
                guard let activity, plan?.activity == activity else { throw RivalError.unavailable }
            }
            try db.execute(sql: """
                INSERT INTO rival_meeting (user_id, week_start, workout_id, match_json, joined_at) VALUES (?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, week, request.workoutID.uuidString, data, now.timeIntervalSince1970])
            var answer = RivalProfile(settings: profile.settings, weekStart: profile.weekStart, trainingDays: profile.trainingDays,
                                      meetingsThisWeek: profile.meetingsThisWeek + 1, season: profile.season, wager: profile.wager)
            answer.confirmedTrainingDay = profile.confirmedTrainingDay
            answer.gearSources = profile.gearSources
            answer.reserveGear = profile.reserveGear
            answer.keepsakes = profile.keepsakes
            answer.match = profile.match
            answer.rowReturnsEnabled = profile.rowReturnsEnabled
            if let ghostID = request.rowGhostID, let line = request.rowMetres {
                answer.rowMeeting = try SQLiteRowRivalLedger.enrol(in: db, for: user, runID: request.workoutID,
                    ghostID: ghostID, line: line, difficulty: profile.settings.difficulty, at: now)
            }
            return answer
        }
    }

    private enum StoreError: Error { case invalidProfile, invalidWeek }

    static func settings(_ db: Database, _ user: UserID) throws -> RivalSettings {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM rival_profile WHERE user_id = ?", arguments: [user.rawValue])
        else { return RivalSettings() }
        guard let state = RivalSettings.State(rawValue: row["state"]),
              let difficulty = RivalDifficulty(rawValue: row["difficulty"]) else { throw StoreError.invalidProfile }
        return RivalSettings(revision: row["revision"], state: state, name: row["name"],
                             difficulty: difficulty, weeklyLimit: row["weekly_limit"])
    }

    static func allowance(_ db: Database, _ now: Date, _ user: UserID) throws -> RivalProfile {
        let calendar = SkillWeeklyXP.calendar
        let weeks = SkillWeeklyXP.weekStarts(containing: now).suffix(5)
        guard weeks.count == 5, let first = weeks.first, let week = weeks.last else { throw StoreError.invalidWeek }
        // Match the session list's exclusions without fetching every set and exercise.
        let dates = try Double.fetchAll(db, sql: """
            SELECT w.ended_at FROM workout_log w
            WHERE w.user_id = :user AND w.ended_at >= :start AND w.ended_at < :end
              AND \(SQLiteXPForecastStore.recordedWorkout)
            UNION ALL
            SELECT a.occurred_at FROM activity a
            JOIN activity_record r ON r.user_id = a.user_id AND r.record_id = a.scored_record_id
            WHERE a.user_id = :user AND a.occurred_at >= :start AND a.occurred_at < :end
              AND \(SQLiteXPForecastStore.separateHealthActivity)
            """, arguments: ["user": user.rawValue, "start": first.timeIntervalSince1970, "end": week.timeIntervalSince1970])
        let days = Set(dates.map { calendar.startOfDay(for: Date(timeIntervalSince1970: $0)) })
        let trainingDays = zip(weeks, weeks.dropFirst()).map { from, to in
            days.filter { (from..<to).contains($0) }.count
        }
        let count = try Int.fetchOne(db, sql: "SELECT count(*) FROM rival_meeting WHERE user_id = ? AND week_start = ?",
                                     arguments: [user.rawValue, week.timeIntervalSince1970]) ?? 0
        let settings = try Self.settings(db, user)
        return RivalProfile(settings: settings, weekStart: week, trainingDays: trainingDays, meetingsThisWeek: count)
    }

    private func read(_ db: Database, _ now: Date, _ user: UserID, previous: RivalSettings? = nil,
                      wager: RivalWagerRequest? = nil) throws -> RivalProfile {
        let allowance = try Self.allowance(db, now, user)
        let week = allowance.weekStart, settings = allowance.settings
        let trainingDays = allowance.trainingDays, count = allowance.meetingsThisWeek
        guard let first = SkillWeeklyXP.weekStarts(containing: now).suffix(5).first else { throw StoreError.invalidWeek }
        let result = try RivalCalendar.season(in: db, for: user, at: now, settings: settings, previous: previous,
                                              baseline: first..<week, days: trainingDays.reduce(0, +), friends: friends, wager: wager)
        var profile = RivalProfile(settings: settings, weekStart: week, trainingDays: trainingDays,
                                   meetingsThisWeek: count, season: result?.season, wager: result?.wager)
        profile.confirmedTrainingDay = result?.confirmed
        profile.gearSources = result?.sources
        profile.reserveGear = result?.reserve
        if profile.season != nil {
            profile.keepsakes = try readRookCollection(in: db, for: user)
        }
        // Older clients understand this optional field. Keep ordinary races for everyone
        // except the owner of a specific, unlocked loss that Rook is still wearing.
        if profile.season?.equipped.contains(RivalWardrobe.riverItem) == true,
           try SQLiteRowRivalDrop.candidate(in: db, for: user) != nil {
            profile.rowReturnsEnabled = true
        }
        let lockedID = result?.wager.locked?.workoutID
        if let id = lockedID {
            profile.match = try lockedMatch(id, in: db, for: user)
        }
        // The profile carries the latest receipt. Discard the workout figures
        // as soon as they stop deciding a stake, and remove old visits even
        // if the player never requests another workout meeting.
        try db.execute(sql: """
            UPDATE rival_meeting SET match_json = NULL
            WHERE user_id = ? AND staked = 1 AND match_json IS NOT NULL AND workout_id IS NOT ?
            """, arguments: [user.rawValue, lockedID?.uuidString])
        try db.execute(sql: """
            DELETE FROM rival_meeting WHERE user_id = ? AND week_start < ? AND workout_id IS NOT ?
            """, arguments: [user.rawValue, week.timeIntervalSince1970 - 8 * 86400, lockedID?.uuidString])
        return profile
    }
}

extension RivalLiftPlan {
    /// Only a currently saved routine can invite a rival. Use the planner's
    /// local date for the occurrence and the London week for the meeting cap.
    func isCurrent(in db: Database, for user: UserID, on date: Date) throws -> Bool {
        guard let body = try String.fetchOne(db, sql: """
            SELECT body_json FROM xp_forecast_plan WHERE user_id = ? AND plan_id = ?
            """, arguments: [user.rawValue, id]),
              let record = try? APIJSONCoding.decode(XPForecastPlanRecord.self, from: Data(body.utf8)),
              record.id == id, record.kind == .routine, record.pastSession == nil,
              try record.rivalRevision() == version, let zone = TimeZone(identifier: record.timeZone) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.isDate(date, inSameDayAs: record.plannedAt)
    }
}

func lockedMatch(_ workoutID: UUID, in db: Database, for user: UserID) throws -> RivalMatch {
    guard let data = try Data.fetchOne(db, sql: """
        SELECT match_json FROM rival_meeting WHERE user_id = ? AND workout_id = ? AND staked = 1
        """, arguments: [user.rawValue, workoutID.uuidString]) else { throw RivalError.stale }
    return try JSONDecoder().decode(RivalMatch.self, from: data)
}

func validateRivalWorkout(workoutID: UUID, difficulty: RivalDifficulty, in db: Database, at now: Date, for user: UserID) throws {
    let id = LoggedWorkouts.workoutID(for: workoutID.uuidString.lowercased())
    try chooseGearStake(workoutID, in: db, for: user)
    // Reserving gear requires a recent, unused lifting invitation with a server plan.
    try db.execute(sql: """
        UPDATE rival_meeting SET staked = 1
        WHERE user_id = ? AND workout_id = ? AND joined_at BETWEEN ? AND ?
          AND staked = 0 AND match_json IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM logged_workout WHERE workout_id = ?)
          AND NOT EXISTS (SELECT 1 FROM workout_log WHERE workout_id = ?)
          AND NOT EXISTS (SELECT 1 FROM rival_meeting WHERE user_id = ? AND workout_id = ? AND staked = 1)
        """, arguments: [user.rawValue, workoutID.uuidString, now.timeIntervalSince1970 - 300, now.timeIntervalSince1970,
                         id, id, user.rawValue, workoutID.uuidString])
    guard db.changesCount == 1 else { throw RivalError.stale }
    // The practice preview is never the draw that decides ownership. Redraw
    // exactly once on acceptance, preserving the original comparable lifts.
    let match = try lockedMatch(workoutID, in: db, for: user)
    guard match.plannedVisit == nil, match.isFirstSession != true else { throw RivalError.unavailable }
    let locked = match.redrawn(difficulty: difficulty)
    try db.execute(sql: """
        UPDATE rival_meeting SET match_json = ? WHERE user_id = ? AND workout_id = ? AND staked = 1
        """, arguments: [try JSONEncoder().encode(locked), user.rawValue, workoutID.uuidString])
}

/// Equipment uses the same original-set indices as Kinetic contests. A
/// late offline workout can outlive its meeting receipt and still earns XP.
func validateGearSlots(_ submission: LoggedWorkoutSubmission, receivedAt: Date, in db: Database, for user: UserID) throws {
    guard let slots = submission.rookSlots else { return }
    guard let id = UUID(uuidString: submission.id), slots.count == submission.exercises.reduce(0, { $0 + $1.sets.count }) else {
        throw LoggedWorkoutError.invalid("rookSlots")
    }
    guard let row = try Row.fetchOne(db, sql: """
        SELECT match_json FROM rival_meeting WHERE user_id = ? AND workout_id = ? AND staked = 1
        """, arguments: [user.rawValue, id.uuidString]) else {
        if receivedAt.timeIntervalSince(submission.endedAt) > LoggedWorkoutLimits.length { return }
        throw LoggedWorkoutError.invalid("rookSlots")
    }
    guard let data: Data = row["match_json"] else { return } // Already released.
    let match = try JSONDecoder().decode(RivalMatch.self, from: data)
    guard submission.routineID == match.routineID, submission.planID == nil else { throw LoggedWorkoutError.invalid("rookSlots") }
    _ = try match.scores(submission.exercises, finished: true, slots: slots)
}

func rivalWorkoutResult(workoutID: UUID, acceptedAt: Date,
                        in db: Database, at now: Date, for user: UserID) throws -> (player: Int, rival: Int)? {
    let id = LoggedWorkouts.workoutID(for: workoutID.uuidString.lowercased())
    let end = acceptedAt.addingTimeInterval(86400)
    guard let row = try Row.fetchOne(db, sql: """
        SELECT l.body, l.received_at FROM logged_workout l
        JOIN workout_log w ON w.user_id = l.user_id AND w.workout_id = l.workout_id
        WHERE l.user_id = ? AND l.workout_id = ? AND w.deleted_at IS NULL
        """, arguments: [user.rawValue, id]) else {
        if now < end { return nil }
        return (0, 0)
    }
    let received = Date(timeIntervalSince1970: row["received_at"])
    guard received >= acceptedAt, received <= end,
          let sent = try? APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: row["body"]),
          sent.id == workoutID.uuidString.lowercased(), sent.planID == nil,
          sent.endedAt >= acceptedAt, sent.endedAt <= end else { return (0, 0) }
    let match = try lockedMatch(workoutID, in: db, for: user)
    // An unscorable or incompatible submission voids the stake. A bad set
    // must not permanently lock the gear or prevent the next invitation.
    guard sent.routineID == match.routineID,
          let score = try? match.scores(sent.exercises, finished: true, slots: sent.rookSlots) else { return (0, 0) }
    return score
}
