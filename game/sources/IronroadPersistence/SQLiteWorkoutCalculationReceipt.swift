import Foundation
import GRDB
import IronroadCore
import IronroadServer

func migrateWorkoutCalculationReceipts(in db: Database) throws {
    try db.execute(sql: """
        CREATE UNIQUE INDEX idx_workout_log_calculation_owner ON workout_log(user_id, workout_id);
        CREATE TABLE workout_calculation_receipt (
            user_id TEXT NOT NULL,
            workout_id TEXT NOT NULL,
            receipt_schema_version INTEGER NOT NULL CHECK (receipt_schema_version = 1),
            recorded_at DOUBLE NOT NULL,
            completeness TEXT NOT NULL CHECK (completeness IN ('complete', 'sourceInputsUnavailable')),
            scoring_version INTEGER NOT NULL,
            scoring_input_json TEXT,
            source_workout_json TEXT NOT NULL,
            calculation_context_json TEXT,
            energy_outcome_json TEXT NOT NULL,
            energy_status TEXT NOT NULL,
            energy_evidence_source TEXT,
            energy_balance INTEGER,
            energy_tier TEXT,
            energy_multiplier_numerator INTEGER NOT NULL,
            energy_multiplier_denominator INTEGER NOT NULL CHECK (energy_multiplier_denominator > 0),
            energy_formula_version INTEGER NOT NULL,
            energy_rules_version INTEGER,
            original_snapshot_id INTEGER,
            snapshot_json TEXT,
            snapshot_age_seconds DOUBLE,
            recovery_tick_count INTEGER,
            intervening_debit_count INTEGER,
            debit_high_water INTEGER,
            intervening_debits_json TEXT NOT NULL,
            PRIMARY KEY (user_id, workout_id),
            FOREIGN KEY (user_id, workout_id) REFERENCES workout_log(user_id, workout_id),
            CHECK ((original_snapshot_id IS NULL) = (snapshot_json IS NULL)),
            CHECK (completeness <> 'complete' OR (scoring_input_json IS NOT NULL AND calculation_context_json IS NOT NULL))
        );
        CREATE TABLE workout_calculation_skill (
            user_id TEXT NOT NULL,
            workout_id TEXT NOT NULL,
            skill TEXT NOT NULL,
            earned_xp_before_energy DOUBLE NOT NULL,
            earned_xp_after_energy DOUBLE NOT NULL,
            muscle_memory_xp_after_energy DOUBLE NOT NULL,
            account_total_before DOUBLE NOT NULL,
            account_total_after DOUBLE NOT NULL,
            account_level_before INTEGER NOT NULL,
            account_level_after INTEGER NOT NULL,
            PRIMARY KEY (user_id, workout_id, skill),
            FOREIGN KEY (user_id, workout_id) REFERENCES workout_calculation_receipt(user_id, workout_id)
                DEFERRABLE INITIALLY DEFERRED
        );
        CREATE TABLE workout_calculation_set (
            user_id TEXT NOT NULL,
            workout_id TEXT NOT NULL,
            exercise_index INTEGER NOT NULL,
            set_index INTEGER NOT NULL,
            skill TEXT NOT NULL,
            xp_before_energy DOUBLE NOT NULL,
            xp_after_energy DOUBLE NOT NULL,
            PRIMARY KEY (user_id, workout_id, exercise_index, set_index, skill),
            FOREIGN KEY (user_id, workout_id) REFERENCES workout_calculation_receipt(user_id, workout_id)
                DEFERRABLE INITIALLY DEFERRED
        );
        """)
    // Header is inserted LAST and seals the child collection. Deferred FKs
    // prevent orphan children, including when capture fails mid-transaction.
    for table in ["workout_calculation_receipt", "workout_calculation_skill", "workout_calculation_set"] {
        try db.execute(sql: """
            CREATE TRIGGER \(table)_no_update BEFORE UPDATE ON \(table)
            BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is immutable'); END;
            CREATE TRIGGER \(table)_no_delete BEFORE DELETE ON \(table)
            BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is immutable'); END;
            CREATE TRIGGER \(table)_sealed BEFORE INSERT ON \(table)
            WHEN EXISTS (SELECT 1 FROM workout_calculation_receipt r
                WHERE r.user_id = NEW.user_id AND r.workout_id = NEW.workout_id)
            BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is sealed'); END;
            """)
    }
}

/// The original commit owns this receipt. Edits, replays and Energy checks
/// never write here. Missing legacy receipts remain absent, not reconstructed.
func writeWorkoutCalculationReceipt(workout: WorkoutDetailPayload, scoringInput: WorkoutScoringInput?,
    scoringVersion: Int, estimate: CachedEnergyEstimate?, beforeTotals: [SkillTotals], recordedAt: Date,
    bodyMassResolver: ProjectionBodyMassResolver, in db: Database, for user: UserID) throws {
    let id = workout.id
    let args: StatementArguments = [user.rawValue, id]
    guard let outcome = try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_xp_outcome WHERE user_id=? AND workout_id=?", arguments: args) else {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: id)
    }
    let numerator: Int = outcome["multiplier_numerator"]
    let denominator: Int = outcome["multiplier_denominator"]
    let multiplier = Double(numerator) / Double(denominator)
    let snapshot = try estimate?.snapshotRow.flatMap { rowID in
        try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_snapshot WHERE user_id=? AND id=?", arguments: [user.rawValue, rowID])
    }
    // Exactly the debits the estimate rolled forward, at the prices it used.
    let debits: [Row]
    if let snapshot, let start = workout.startedAt {
        debits = try readRollForwardDebitRows(after: snapshot["workout_cursor"], excluding: id,
            from: Date(timeIntervalSince1970: snapshot["passive_anchor"]), before: start, for: user, in: db)
    } else { debits = [] }

    // Observe the same pure fold after nested activity settlements have landed.
    // This extra read-only pass occurs once per new workout, never on replay.
    var trace: WorkoutCalculationTrace?
    if scoringInput != nil {
        let (stream, _) = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver)
        let pauses = SkillDecay.effectiveIntervals(try skillPauseIntervals(in: db, for: user), rules: .default, now: recordedAt)
        trace = try Projection.replay(stream: stream, versions: ScoringVersion.registry,
            evaluateDecayThrough: recordedAt, decayPauses: pauses,
            decaySpeeds: try decaySpeeds(in: db, for: user), captureWorkoutID: id).workoutCalculation
    }
    let earned = try Row.fetchAll(db, sql: "SELECT skill,xp FROM xp_event WHERE user_id=? AND workout_id=? AND kind='earned'", arguments: args)
    let bonuses = try Row.fetchAll(db, sql: "SELECT skill,xp_bonus FROM muscle_memory_event WHERE user_id=? AND workout_id=?", arguments: args)
    let afterTotals = try readTotals(in: db, for: user)
    for skill in Skill.allCases {
        let before = beforeTotals.first { $0.skill == skill } ?? SkillTotals(skill: skill, earned: 0, granted: 0)
        let after = afterTotals.first { $0.skill == skill } ?? SkillTotals(skill: skill, earned: 0, granted: 0)
        let rawXP = earned.first { ($0["skill"] as String) == skill.rawValue }.map { $0["xp"] as Double } ?? 0
        let rawBonus = bonuses.first { ($0["skill"] as String) == skill.rawValue }.map { $0["xp_bonus"] as Double } ?? 0
        try db.execute(sql: """
            INSERT INTO workout_calculation_skill VALUES (?,?,?,?,?,?,?,?,?,?)
            """, arguments: [user.rawValue,id,skill.rawValue,rawXP,rawXP * multiplier,rawBonus * multiplier,
                before.total,after.total,before.level,after.level])
    }
    for row in try Row.fetchAll(db, sql: "SELECT exercise_index,set_index,skill,xp FROM workout_set_xp WHERE user_id=? AND workout_id=?", arguments: args) {
        let xp: Double = row["xp"]
        try db.execute(sql: "INSERT INTO workout_calculation_set VALUES (?,?,?,?,?,?,?)",
            arguments: [user.rawValue,id,row["exercise_index"] as Int,row["set_index"] as Int,row["skill"] as String,xp,xp * multiplier])
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    encoder.dateEncodingStrategy = .secondsSince1970
    var sourceData = try encoder.encode(workout)
    let weekend = try readBonusWeekend(workoutID: id, in: db, for: user)
    let comeback = try readComeback(sourceID: id, in: db, for: user)
    if weekend != nil || comeback != nil {
        var object = try JSONSerialization.jsonObject(with: sourceData) as! [String: Any]
        if let weekend { object["bonusWeekend"] = try JSONSerialization.jsonObject(with: encoder.encode(weekend)) }
        if let comeback { object["comeback"] = try JSONSerialization.jsonObject(with: encoder.encode(comeback)) }
        sourceData = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
    let source = String(decoding: sourceData, as: UTF8.self)
    let input = try scoringInput.map { String(decoding: try encoder.encode($0), as: UTF8.self) }
    let outcomeFields = ["status", "finalization_policy", "pre_workout_balance", "tier", "multiplier_numerator", "multiplier_denominator",
        "formula_version", "evidence_version", "energy_rules_version", "evidence_source", "finalized_at"]
    let outcomeJSON = try receiptJSON(receiptRow(outcome, columns: outcomeFields))
    let context = try trace.map { try receiptJSON(calculationContext($0)) }
    let snapshotJSON = try snapshot.map { try receiptJSON(receiptRow($0)) }
    var arguments: StatementArguments = [user.rawValue,id,recordedAt.timeIntervalSince1970,trace == nil ? "sourceInputsUnavailable" : "complete",scoringVersion,
        input,source,context,outcomeJSON,outcome["status"] as String,outcome["evidence_source"] as String?,
        outcome["pre_workout_balance"] as Int?,outcome["tier"] as String?,numerator,denominator,
        outcome["formula_version"] as Int,outcome["energy_rules_version"] as Int?,estimate?.snapshotRow,
        snapshotJSON,estimate?.snapshotAge,estimate?.ticks,estimate?.debits,estimate?.highWater,
        try receiptJSON(debits.map { receiptRow($0) })]
    // The standard-night count arrived with v76; migration suites still score
    // workouts on older schemas, which never credited a standard night.
    let recordsNights = try db.columns(in: "workout_calculation_receipt").contains { $0.name == "assumed_night_count" }
    if recordsNights { arguments += [estimate.map { $0.snapshotRow == nil ? nil : $0.assumedNights } ?? nil] }
    try db.execute(sql: """
        INSERT INTO workout_calculation_receipt (
            user_id,workout_id,receipt_schema_version,recorded_at,completeness,scoring_version,
            scoring_input_json,source_workout_json,calculation_context_json,energy_outcome_json,
            energy_status,energy_evidence_source,energy_balance,energy_tier,energy_multiplier_numerator,
            energy_multiplier_denominator,energy_formula_version,energy_rules_version,original_snapshot_id,
            snapshot_json,snapshot_age_seconds,recovery_tick_count,intervening_debit_count,debit_high_water,intervening_debits_json\(recordsNights ? ",assumed_night_count" : "")
        ) VALUES (?,?,1,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?\(recordsNights ? ",?" : ""))
        """, arguments: arguments)
}

private func receiptJSON(_ value: Any) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), as: UTF8.self)
}

private func receiptRow(_ row: Row, columns: [String]? = nil) -> [String: Any] {
    var result: [String: Any] = [:]
    for (name, value) in row where columns == nil || columns!.contains(name) {
        switch value.storage {
        case .null: result[name] = NSNull()
        case .int64(let number): result[name] = number
        case .double(let number): result[name] = number
        case .string(let string): result[name] = string
        case .blob(let data): result[name] = ["encoding": "base64", "value": data.base64EncodedString()]
        }
    }
    return result
}

private func calculationContext(_ trace: WorkoutCalculationTrace) -> [String: Any] {
    func amounts(_ values: [Skill: Double]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) })
    }
    func result(_ value: LiftingXP.Result) -> [String: Any] {
        ["xp_by_skill": amounts(value.xpBySkill), "sets": value.setResults.map { row -> [String: Any] in
            ["exercise_id": row.exerciseID, "adapted_set_index": row.setIndex,
             "xp_by_skill": amounts(row.xpBySkill), "is_scored": row.isScored, "message": row.message as Any? ?? NSNull()]
        }]
    }
    let totals = trace.totalsBefore.values.sorted { $0.skill.rawValue < $1.skill.rawValue }.map { value -> [String: Any] in
        ["skill": value.skill.rawValue,"earned": value.earned,"granted": value.granted,"decayed": value.decayed,
         "muscle_memory": value.muscleMemory,"total": value.total,"level": value.level,"peak_level": value.peakLevel]
    }
    let exercises = trace.exercises.map { exercise -> [String: Any] in
        var best: Any = NSNull()
        if let value = exercise.rollingBest {
            best = ["peak": value.peak,"reference_value": value.referenceValue,"last_observation": value.lastObservation.timeIntervalSince1970]
        }
        return ["exercise_id": exercise.id,"rolling_best_before": best,
            "attribution": exercise.attribution.map { ["skill": $0.skill.rawValue,"share": $0.share] as [String: Any] },
            "sets": exercise.sets.map { ["effective_load_kilograms": $0.weightKilograms,"repetitions": $0.repetitions,"kind": String(describing: $0.kind)] as [String: Any] }]
    }
    var context: [String: Any] = ["schema_version": 1,"scoring_version": trace.workout.scoringVersion,
        "training_multiplier": trace.workout.trainingMultiplier,
        "body_mass_kilograms": trace.workout.bodyMassKilograms as Any? ?? NSNull(),
        "totals_before": totals,"adapted_exercises": exercises,
        "source_coordinates": trace.workout.sourceCoordinatesByExerciseID.mapValues { $0.map { ["exercise_index": $0.exerciseIndex,"set_index": $0.setIndex] } },
        "modifiers_by_exercise_id": trace.workout.modifiersByExerciseID.mapValues(amounts),
        "unmodified": result(trace.result.unmodified),"base_before_level_multiplier": result(trace.result.baseBeforeP),
        "progression_before_energy": result(trace.result.progressionBeforeEnergy),
        "raw_muscle_memory_bonus": amounts(trace.result.rawMuscleMemoryBonus)]
    // Named only when there was one, so every other receipt reads as before.
    if trace.workout.comebackMultiplier != 1 { context["comeback_multiplier"] = trace.workout.comebackMultiplier }
    if trace.workout.drinkMultiplier != 1 { context["drink_multiplier"] = trace.workout.drinkMultiplier }
    // Only a version with the neglect bonus adds the key, so an earlier
    // version's receipt is written exactly as it always was. A skill's base
    // here is less than its `base_before_level_multiplier` when the session
    // closed the gap part-way.
    if let neglect = trace.result.neglect {
        context["neglect"] = ["lifting_average": neglect.liftingAverage,
                              "base_xp_at_average": amounts(neglect.baseXPAtAverage)] as [String: Any]
    }
    return context
}
