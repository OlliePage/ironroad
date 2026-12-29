-- Schema-only fixture from real v72 migration. No source rows.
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

CREATE UNIQUE INDEX idx_workout_log_calculation_owner ON workout_log(user_id, workout_id);

CREATE TRIGGER workout_calculation_receipt_no_delete BEFORE DELETE ON workout_calculation_receipt
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is immutable'); END;

CREATE TRIGGER workout_calculation_receipt_no_update BEFORE UPDATE ON workout_calculation_receipt
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is immutable'); END;

CREATE TRIGGER workout_calculation_receipt_sealed BEFORE INSERT ON workout_calculation_receipt
WHEN EXISTS (SELECT 1 FROM workout_calculation_receipt r
    WHERE r.user_id = NEW.user_id AND r.workout_id = NEW.workout_id)
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is sealed'); END;

CREATE TRIGGER workout_calculation_set_no_delete BEFORE DELETE ON workout_calculation_set
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is immutable'); END;

CREATE TRIGGER workout_calculation_set_no_update BEFORE UPDATE ON workout_calculation_set
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is immutable'); END;

CREATE TRIGGER workout_calculation_set_sealed BEFORE INSERT ON workout_calculation_set
WHEN EXISTS (SELECT 1 FROM workout_calculation_receipt r
    WHERE r.user_id = NEW.user_id AND r.workout_id = NEW.workout_id)
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is sealed'); END;

CREATE TRIGGER workout_calculation_skill_no_delete BEFORE DELETE ON workout_calculation_skill
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is immutable'); END;

CREATE TRIGGER workout_calculation_skill_no_update BEFORE UPDATE ON workout_calculation_skill
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is immutable'); END;

CREATE TRIGGER workout_calculation_skill_sealed BEFORE INSERT ON workout_calculation_skill
WHEN EXISTS (SELECT 1 FROM workout_calculation_receipt r
    WHERE r.user_id = NEW.user_id AND r.workout_id = NEW.workout_id)
BEGIN SELECT RAISE(ABORT, 'Workout calculation receipt is sealed'); END;