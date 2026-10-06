-- DataGrip named parameters: account_id and workout_id. Every join is scoped.

-- 1. Was an initial calculation captured? Missing is unknown, never zero.
SELECT w.workout_id, w.workout_title, w.ended_at_utc,
       c.input_completeness, c.original_energy_balance, c.original_energy_tier,
       c.energy_multiplier_numerator, c.energy_multiplier_denominator,
       c.recovery_tick_count, c.intervening_debit_count
FROM workouts w
LEFT JOIN workout_calculations c
  ON c.account_id=w.account_id AND c.workout_id=w.workout_id
WHERE w.account_id=:account_id AND w.workout_id=:workout_id;

-- 2. Original credited components: one row per skill, without set/check fan-out.
SELECT skill_code, earned_xp_before_energy, earned_xp_after_energy,
       muscle_memory_xp_after_energy, account_level_before, account_level_after
FROM calculation_skill_xp
WHERE account_id=:account_id AND workout_id=:workout_id
ORDER BY skill_code;

-- 3. Explain later checks and level protection, one row per check and skill.
SELECT c.energy_check_id, c.checked_at_utc, c.evidence_source, c.score_changed,
       c.previous_energy_tier, c.revised_energy_tier, t.skill_code,
       t.account_xp_before, t.account_xp_after, t.level_protection_xp
FROM energy_checks c
JOIN energy_check_skill_totals t
  ON t.account_id=c.account_id AND t.energy_check_id=c.energy_check_id
WHERE c.account_id=:account_id AND c.workout_id=:workout_id
ORDER BY c.energy_check_id,t.skill_code;

-- 4. Current set detail, before Energy. Never label this the original award.
SELECT e.exercise_title, s.exercise_index, s.set_index, s.weight_kg,
       s.repetitions, x.skill_code, x.xp_before_energy
FROM workout_sets s
JOIN workout_exercises e ON e.account_id=s.account_id
 AND e.workout_id=s.workout_id AND e.exercise_index=s.exercise_index
LEFT JOIN workout_set_skill_xp_current x ON x.account_id=s.account_id
 AND x.workout_id=s.workout_id AND x.exercise_index=s.exercise_index AND x.set_index=s.set_index
WHERE s.account_id=:account_id AND s.workout_id=:workout_id
ORDER BY s.exercise_index,s.set_index,x.skill_code;

-- 5. Activity Energy anchor; source observation IDs are not this join key.
SELECT a.activity_id, a.activity_type, a.scoring_method, a.energy_workout_id,
       x.skill_code, x.xp_before_energy, e.energy_status, e.energy_tier
FROM activities a
JOIN activity_skill_base_xp x ON x.account_id=a.account_id AND x.activity_id=a.activity_id
LEFT JOIN workout_energy_current e ON e.account_id=a.account_id AND e.workout_id=a.energy_workout_id
WHERE a.account_id=:account_id;

-- 6. Catalogue discovery, including intentionally unexported domains.
SELECT table_name, export_status FROM source_table_dictionary ORDER BY table_name;
