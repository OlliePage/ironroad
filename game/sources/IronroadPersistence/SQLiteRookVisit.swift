import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// A meeting receipt consumes one of the same London week's appearances.
/// A non-UUID key can never name a recorded workout, row or stake.
struct RookVisitPool {
    let week: Date
    private typealias Choice = (visit: RookVisit, figures: TrainFiguresPayload?)
    private let choices: [Choice]
    private let previous: RookVisit.Scene?

    static func registered(in db: Database, for user: UserID) throws -> Bool {
        try Bool.fetchOne(db, sql: """
            SELECT enabled FROM random_event_visitor_capability WHERE user_id = ? AND visitor_id = ?
            """, arguments: [user.rawValue, RandomEventVisitorID.rook.rawValue]) == true
    }

    static func available(at now: Date, in db: Database, for user: UserID) throws -> RivalProfile? {
        guard try registered(in: db, for: user), try SQLiteRivalProfileStore.settings(db, user).state == .active else { return nil }
        let profile = try SQLiteRivalProfileStore.allowance(db, now, user)
        guard profile.meetingsThisWeek < profile.effectiveLimit,
              RivalSettings.keptName(profile.settings.name) != nil else { return nil }
        return profile
    }

    static func road(proof: String, at now: Date, since: Date, in db: Database, for user: UserID) throws -> Self? {
        guard let profile = try available(at: now, in: db, for: user),
              let effort = try roadEvidence(proof: proof, in: db, for: user), effort.start >= since,
              effort.end <= now else { return nil }
        return Self(week: profile.weekStart, choices: [(.init(name: profile.settings.name, race: effort.race), nil)], previous: nil)
    }

    /// Only a settled, measured, paid Health record. Neither a derived
    /// minutes claim nor the phone's assertion is evidence of distance.
    /// Apple Health can assign a different UUID. Exclude a rival meeting
    /// during that outing even before the separate track arrives.
    static func roadEvidence(proof: String, in db: Database, for user: UserID) throws
        -> (race: RookVisit.Race, start: Date, end: Date, activityID: String)? {
        guard let row = try Row.fetchOne(db, sql: """
            SELECT a.activity_id, r.activity_type, r.window_start, r.window_end, r.distance_metres,
                   COALESCE(r.active_seconds, r.elapsed_seconds, r.window_end - r.window_start) AS seconds
            FROM activity_record r
            JOIN activity a ON a.user_id = r.user_id AND a.activity_id = r.activity_id
            JOIN activity_settlement s ON s.user_id = r.user_id AND s.activity_id = r.activity_id
            WHERE r.user_id = ? AND 'derived-' || r.source_workout_id = ? AND r.source = 'health'
              AND r.record_id = a.scored_record_id AND r.link_state IN ('founding', 'linked', 'separated')
              AND NOT EXISTS (
                  SELECT 1 FROM rival_meeting m WHERE m.user_id = r.user_id
                    AND (m.workout_id = UPPER(r.source_workout_id)
                      OR (m.joined_at BETWEEN r.window_start AND r.window_end AND m.workout_id NOT LIKE 'visitor-%'))
              )
              AND s.loot_base_xp > 0 AND NOT \(activityIsDeletedSQL("a"))
            """, arguments: [user.rawValue, proof]),
            let type = ActivityType(rawValue: row["activity_type"]), [.walking, .running, .cycling].contains(type),
            let distance: Double = row["distance_metres"], let metres = Int(exactly: distance.rounded(.down)), metres > 0,
            let seconds = Int(exactly: (row["seconds"] as Double).rounded(.up)), seconds > 1 else { return nil }
        let start = Date(timeIntervalSince1970: row["window_start"])
        let end = Date(timeIntervalSince1970: row["window_end"])
        guard Double(seconds) <= end.timeIntervalSince(start) + 1 else { return nil }
        return (.init(kind: type, metres: metres, seconds: seconds), start, end, row["activity_id"])
    }

    /// A separate practice meeting also takes the workout, even without a stake.
    static func availableForVisit(_ workoutID: String, in db: Database, for user: UserID) throws -> Bool {
        guard LoggedWorkouts.isLoggedHere(workoutID: workoutID) else { return true }
        let id = String(workoutID.dropFirst(LoggedWorkouts.idPrefix.count))
        // The meeting ledger is pruned after the retry window. A paid
        // submission retains its slot bindings even after that receipt goes.
        if let body = try Data.fetchOne(db, sql: "SELECT body FROM logged_workout WHERE user_id = ? AND workout_id = ?",
                                        arguments: [user.rawValue, workoutID]) {
            let submission = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: body)
            if submission.rookSlots != nil || submission.rookPracticeSlots != nil { return false }
        }
        return try Bool.fetchOne(db, sql: """
            SELECT NOT EXISTS(
                SELECT 1 FROM rook_wager WHERE user_id = ? AND workout_id = ? AND accepted_at IS NOT NULL
                UNION ALL SELECT 1 FROM rival_meeting WHERE user_id = ? AND workout_id = ?
            )
            """, arguments: [user.rawValue, workoutID, user.rawValue, id.uppercased()]) == true
    }

    /// Keep the first three normal working sets from one occurrence. A fourth
    /// cannot replace a weak or unpriced earlier set.
    static func workingSets(_ exercise: WorkoutExercisePayload) -> [RookLift]? {
        guard exercise.isWeightAndReps else { return nil }
        let sets = exercise.sets.filter { $0.type == "normal" }.prefix(3).compactMap { set -> RookLift? in
            guard set.isScored, let kg = set.weightKilograms, kg > 0,
                  let count = set.repetitions, let reps = Int(exactly: count), reps > 0 else { return nil }
            return RookLift(kilograms: kg, reps: reps)
        }
        return sets.count == 3 ? sets : nil
    }

    static func lifting(_ workout: WorkoutDetailPayload, at now: Date, since: Date, mass: Double?,
                        events: [RandomEventPayload], in db: Database, for user: UserID) throws -> Self? {
        guard let mass, mass.isFinite, mass > 0, workout.endedAt <= now,
              try availableForVisit(workout.id, in: db, for: user),
              let profile = try available(at: now, in: db, for: user) else { return nil }
        // A real visitor scorecard, including a loss, is a shared story. The
        // rematch keeps the original three marks and their scoring reference.
        let previous = events.compactMap(\.rook).first?.scene
        var choices = [Choice]()
        if let past = events.first(where: {
            $0.arrivedAt >= since && $0.rook?.scene == .yard && $0.rook?.scores.count == 3
        }), let rematch = past.rook?.rematch(name: profile.settings.name),
           let json = try String.fetchOne(db, sql: "SELECT claim_json FROM random_event WHERE user_id = ? AND id = ?",
                                         arguments: [user.rawValue, past.id]) {
            choices.append((rematch, try APIJSONCoding.decode(TrainFiguresPayload.self, from: Data(json.utf8))))
        }
        if workout.exercises.contains(where: { workingSets($0) != nil }) {
            let totals = try readTotals(in: db, for: user)
            let player = TrainPlayerFigures(schemaVersion: 1, scoringVersion: ScoringVersion.current.id, instant: now,
                bodyMassKilograms: mass, energyMultiplier: 1, trainingMultiplier: nil, comebackMultiplier: nil,
                drinkMultiplier: nil, totalsBefore: totals.map {
                    .init(skill: $0.skill.rawValue, earned: $0.earned, granted: $0.granted, decayed: $0.decayed,
                          muscleMemory: $0.muscleMemory)
                })
            for exercise in workout.exercises {
                guard let id = exercise.templateID, let baseline = workingSets(exercise),
                      let best = try Row.fetchOne(db, sql: "SELECT * FROM rolling_best WHERE user_id = ? AND exercise_id = ?",
                                                 arguments: [user.rawValue, id]) else { continue }
                let shares = try Row.fetchAll(db, sql: """
                    SELECT skill, share FROM workout_exercise_attribution
                    WHERE user_id = ? AND workout_id = ? AND exercise_index = ? ORDER BY skill
                    """, arguments: [user.rawValue, workout.id, exercise.index])
                guard !shares.isEmpty else { continue }
                let figures = TrainFiguresPayload(player: player, exercises: [
                    .init(templateID: id, title: exercise.title, entryKind: .weighted,
                          shares: shares.map { .init(skill: $0["skill"], share: $0["share"]) },
                          rollingBest: .init(exerciseID: id, peak: best["peak"], referenceValue: best["reference_value"],
                                             lastObservation: Date(timeIntervalSince1970: best["last_observation"])))
                ])
                var dice = SeededStream(seed: FNV1a64.hash(user.rawValue.utf8), name: "yard:\(workout.id):\(id)")
                guard let yard = RookVisit.yard(settings: profile.settings, figures: figures, baseline: baseline,
                                               stream: &dice) else { continue }
                choices.append((yard, figures))
                break
            }
        }
        guard !choices.isEmpty else { return nil }
        return Self(week: profile.weekStart, choices: choices, previous: previous)
    }

    func offer(grade: RandomEventLampGrade, stream: inout SeededStream, proof: String, now: Date,
               rules: RandomEventRules, in db: Database, for user: UserID) throws {
        // Scene preference belongs here, after the one visitor draw.
        let fresh = choices.filter { $0.visit.scene != previous }
        let candidates = fresh.isEmpty ? choices : fresh
        let chosen = candidates[stream.draw(0, candidates.count - 1)]
        let arrival = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970 * 1_000) / 1_000)
        let deadline = RandomEventGenerator.departure(arrivedAt: arrival, rules: rules)
        // Resolve the cloak once on arrival. An inn stretch can still add a grade.
        let lamp = try rookLamp(grade, source: proof, in: db, for: user)
        let payload = chosen.visit.payload(id: 0, grade: lamp, arrival: arrival, deadline: deadline)
        // claim_json is private. Ordinary visits keep the phone proof here.
        // A rival never accepts a client proof, so keep the server reference here instead.
        let reference = try chosen.figures.map { String(decoding: try APIJSONCoding.encode($0), as: UTF8.self) }
        try db.execute(sql: """
            INSERT INTO random_event(user_id, source_ref, arrived_at, payload_json, claim_json) VALUES (?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, proof, arrival.timeIntervalSince1970,
                               String(decoding: try APIJSONCoding.encode(payload), as: UTF8.self), reference])
        let key = "visitor-\(db.lastInsertedRowID)"
        try db.execute(sql: "INSERT INTO rival_meeting(user_id, week_start, workout_id, joined_at) VALUES (?, ?, ?, ?)",
                       arguments: [user.rawValue, week.timeIntervalSince1970, key, arrival.timeIntervalSince1970])
    }
}

extension RookVisit {
    func payload(id: Int64, grade: RandomEventLampGrade, arrival: Date, deadline: Date?) -> RandomEventPayload {
        RandomEventPayload(id: id, visitorID: .rook, templateID: .rookMatch, params: .init(target: target),
                           conditionText: task, pitch: stretch ? .stretch : .atLevel, targetLevel: 1,
                           lampGrade: grade, cosmeticAlreadyOwned: false, arrivedAt: arrival, departsAt: deadline,
                           completedAt: nil, reward: [.init(itemID: grade.itemID.rawValue, quantity: 1)],
                           rewardWorkoutID: nil, progress: progress, rook: self)
    }

    func save(_ event: RandomEventPayload, grade: RandomEventLampGrade, in db: Database, for user: UserID) throws -> RandomEventPayload {
        let updated = payload(id: event.id, grade: grade, arrival: event.arrivedAt, deadline: event.departsAt)
        try db.execute(sql: "UPDATE random_event SET payload_json = ? WHERE user_id = ? AND id = ? AND completed_at IS NULL",
                       arguments: [String(decoding: try APIJSONCoding.encode(updated), as: UTF8.self), user.rawValue, event.id])
        guard db.changesCount == 1 else { throw RandomEventStoreError.conflict }
        return updated
    }
}

func judgeRookVisit(proof: String, workout: WorkoutDetailPayload? = nil, now: Date, in db: Database, for user: UserID) throws {
    guard try RookVisitPool.registered(in: db, for: user),
          try SQLiteRivalProfileStore.settings(db, user).state == .active,
          let row = try Row.fetchOne(db, sql: """
              SELECT * FROM random_event WHERE user_id = ? AND completed_at IS NULL
              ORDER BY arrived_at DESC, id DESC LIMIT 1
              """, arguments: [user.rawValue]), (row["source_ref"] as String) != proof else { return }
    let event = try readRandomEvent(row, in: db, for: user)
    guard var visit = event.rook, !visit.needsReply, event.arrivedAt <= now, !event.hasDeparted(at: now) else { return }
    let start = visit.repliedAt ?? event.arrivedAt
    let workoutID: String
    if let workout {
        guard let began = workout.startedAt, began >= start, workout.endedAt > began, workout.endedAt <= now,
              try RookVisitPool.availableForVisit(workout.id, in: db, for: user),
              let exercise = workout.exercises.first(where: { $0.templateID == visit.templateID }),
              let lifts = RookVisitPool.workingSets(exercise), let json: String = row["claim_json"] else { return }
        workoutID = workout.id
        let figures = try APIJSONCoding.decode(TrainFiguresPayload.self, from: Data(json.utf8))
        guard visit.record(lifts, using: figures) else { return }
    } else {
        guard visit.scene == .road, let effort = try RookVisitPool.roadEvidence(proof: proof, in: db, for: user),
              effort.start >= start, effort.end <= now else { return }
        workoutID = effort.activityID
        guard visit.record(effort.race) else { return }
    }
    // Equal scores on different days are separate efforts. Repeated
    // deliveries of one effort share a single key.
    try visit.recordResult(workoutID: workoutID, at: now, in: db, for: user)
    guard visit != event.rook else { return }
    let updated = try visit.save(event, grade: event.lampGrade, in: db, for: user)
    guard visit.won else { return }
    try db.execute(sql: """
        UPDATE random_event SET completed_at = ?, completed_ref = ?, seen_at = NULL
        WHERE id = ? AND user_id = ? AND completed_at IS NULL
        """, arguments: [now.timeIntervalSince1970, proof, event.id, user.rawValue])
    guard db.changesCount == 1 else { throw RandomEventStoreError.conflict }
    try grantPlumKnot(workoutID: workoutID, at: now, in: db, for: user)
    try awardVisitKeepsake(eventID: event.id, proof: proof, at: now, in: db, for: user)
    let lamp = updated.lampGrade.itemID
    try bagAdjust(db, item: lamp, by: 1, at: now, for: user)
    try db.execute(sql: """
        INSERT INTO random_event_reward(event_id, user_id, proof_award_id, item_id, quantity, granted_at)
        VALUES (?, ?, ?, ?, 1, ?)
        """, arguments: [event.id, user.rawValue, proof, lamp.rawValue, now.timeIntervalSince1970])
}
