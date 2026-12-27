# Source schema reference

Generated from a fully migrated SQLite schema; no row data is included.
Types and foreign keys below are physical declarations, not a guarantee of logical ownership.
See [schema audit](schema-audit.md) for business meaning and missing account-key relationships.

99 tables including the migration ledger.

NULL semantics depend on the field; unknown values must not be assumed to be zero.

## activity

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `activity_id` | TEXT | yes | 2 |
| `activity_type` | TEXT | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `scoring_version` | INTEGER | yes | — |
| `rules_version` | INTEGER | yes | — |
| `revision` | INTEGER | yes | — |
| `scored_record_id` | TEXT | yes | — |
| `method` | TEXT | yes | — |
| `explanation` | TEXT | yes | — |
| `speed_factor` | DOUBLE | no | — |
| `founding_base_xp` | DOUBLE | yes | — |
| `settle_after` | DOUBLE | no | — |
| `energy_workout_id` | TEXT | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## activity_award_skill

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `activity_id` | TEXT | yes | 2 |
| `skill` | TEXT | yes | 3 |
| `base_xp` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `activity.user_id`
- FK 0: `activity_id` → `activity.activity_id`

## activity_correction_operation

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `operation_id` | TEXT | yes | 2 |
| `workout_id` | TEXT | yes | — |
| `exercise_index` | INTEGER | yes | — |
| `digest` | TEXT | yes | — |
| `activity_id` | TEXT | yes | — |
| `credited_xp_json` | TEXT | yes | — |
| `knock_on_xp_json` | TEXT | yes | — |
| `applied_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## activity_record

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `record_id` | TEXT | yes | 2 |
| `activity_id` | TEXT | yes | — |
| `source` | TEXT | yes | — |
| `source_workout_id` | TEXT | yes | — |
| `activity_type` | TEXT | yes | — |
| `window_start` | DOUBLE | yes | — |
| `window_end` | DOUBLE | yes | — |
| `window_is_exact` | INTEGER | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `active_seconds` | DOUBLE | no | — |
| `elapsed_seconds` | DOUBLE | no | — |
| `distance_metres` | DOUBLE | no | — |
| `average_watts` | DOUBLE | no | — |
| `heart_rate_base_xp` | DOUBLE | no | — |
| `rules_version` | INTEGER | yes | — |
| `link_state` | TEXT | yes | — |
| `recorded_at` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `activity.user_id`
- FK 0: `activity_id` → `activity.activity_id`

## activity_revision

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `activity_id` | TEXT | yes | 2 |
| `revision` | INTEGER | yes | 3 |
| `cause` | TEXT | yes | — |
| `cause_key` | TEXT | yes | — |
| `scored_record_id` | TEXT | yes | — |
| `method` | TEXT | yes | — |
| `base_xp_json` | TEXT | yes | — |
| `recorded_at` | DOUBLE | yes | — |
| `related_activity_id` | TEXT | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `activity.user_id`
- FK 0: `activity_id` → `activity.activity_id`

## activity_settlement

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `activity_id` | TEXT | yes | 2 |
| `cause` | TEXT | yes | — |
| `seed_key` | TEXT | yes | — |
| `loot_base_xp` | DOUBLE | yes | — |
| `settled_at` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `activity.user_id`
- FK 0: `activity_id` → `activity.activity_id`

## bag_item

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `item_id` | TEXT | yes | 2 |
| `quantity` | INTEGER | yes | — |
| `worn_slot` | TEXT | no | — |
| `updated_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## body_mass_reading

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `reading_id` | TEXT | yes | — |
| `kilograms` | DOUBLE | yes | — |
| `measured_at` | DOUBLE | yes | — |
| `source` | TEXT | yes | — |
| `received_at` | DOUBLE | yes | — |
| `projection_run_id` | INTEGER | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `projection_run_id` → `projection_run.id`

## clue_scroll

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `source` | TEXT | yes | — |
| `source_ref` | TEXT | yes | — |
| `template` | TEXT | yes | — |
| `params_json` | TEXT | yes | — |
| `condition_text` | TEXT | yes | — |
| `skill` | TEXT | no | — |
| `target` | INTEGER | yes | — |
| `issued_at` | DOUBLE | yes | — |
| `completed_at` | DOUBLE | no | — |
| `completed_workout_id` | TEXT | no | — |
| `reward_json` | TEXT | yes | — |
| `roll` | DOUBLE | no | — |
| `chance` | DOUBLE | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## content_version

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `version` | INTEGER | no | 1 |
| `published_at` | REAL | yes | — |
| `sha256` | TEXT | yes | — |
| `body_json` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## correction_event

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `schema_version` | INTEGER | yes | — |
| `cause` | TEXT | yes | — |
| `cause_key` | TEXT | yes | — |
| `projection_run_id` | INTEGER | yes | — |
| `source_workout_id` | TEXT | no | — |
| `occurred_at` | DOUBLE | yes | — |
| `finalized_at` | DOUBLE | yes | — |
| `skills_json` | TEXT | yes | — |
| `presentation_json` | TEXT | yes | — |
| `seen_at` | DOUBLE | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `projection_run.user_id`
- FK 0: `projection_run_id` → `projection_run.id`

## correction_push_delivery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `delivery_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | — |
| `platform` | TEXT | yes | — |
| `registration_revision` | INTEGER | yes | — |
| `apns_id` | TEXT | yes | — |
| `collapse_id` | TEXT | yes | — |
| `state` | TEXT | yes | — |
| `attempts` | INTEGER | yes | — |
| `created_at` | DOUBLE | yes | — |
| `due_at` | DOUBLE | yes | — |
| `expires_at` | DOUBLE | yes | — |
| `lease_id` | TEXT | no | — |
| `lease_expires_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `provider_status` | INTEGER | no | — |
| `failure_kind` | TEXT | no | — |
| `failure_reason` | TEXT | no | — |
| `silent_sent` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `installation_id` → `device_push_registration.installation_id`
- FK 0: `platform` → `device_push_registration.platform`
- FK 1: `user_id` → `correction_event.user_id`
- FK 1: `event_id` → `correction_event.event_id`

## decay_digest_event

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `schema_version` | INTEGER | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `finalized_at` | DOUBLE | yes | — |
| `forecast_at` | DOUBLE | yes | — |
| `skills_json` | TEXT | yes | — |
| `presentation_json` | TEXT | yes | — |
| `seen_at` | DOUBLE | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## decay_digest_push_delivery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `delivery_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | — |
| `platform` | TEXT | yes | — |
| `registration_revision` | INTEGER | yes | — |
| `apns_id` | TEXT | yes | — |
| `collapse_id` | TEXT | yes | — |
| `state` | TEXT | yes | — |
| `attempts` | INTEGER | yes | — |
| `created_at` | DOUBLE | yes | — |
| `due_at` | DOUBLE | yes | — |
| `expires_at` | DOUBLE | yes | — |
| `lease_id` | TEXT | no | — |
| `lease_expires_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `provider_status` | INTEGER | no | — |
| `failure_kind` | TEXT | no | — |
| `failure_reason` | TEXT | no | — |
| `silent_sent` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `installation_id` → `device_push_registration.installation_id`
- FK 0: `platform` → `device_push_registration.platform`
- FK 1: `user_id` → `decay_digest_event.user_id`
- FK 1: `event_id` → `decay_digest_event.event_id`

## decay_pause

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `pause_id` | TEXT | yes | 2 |
| `started_at` | REAL | yes | — |
| `ended_at` | REAL | no | — |
| `created_at` | REAL | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## derived_award

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `award_id` | TEXT | yes | — |
| `source` | TEXT | yes | — |
| `skill` | TEXT | yes | — |
| `xp` | DOUBLE | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `formula_version` | INTEGER | yes | — |
| `received_at` | DOUBLE | yes | — |
| `scoring_version` | INTEGER | yes | — |
| `started_at` | DOUBLE | no | — |
| `credited_minutes` | DOUBLE | no | — |
| `local_day` | TEXT | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## device_push_registration

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | 1 |
| `platform` | TEXT | yes | 2 |
| `environment` | TEXT | yes | — |
| `topic` | TEXT | yes | — |
| `token` | BLOB | yes | — |
| `revision` | INTEGER | yes | — |
| `app_version` | TEXT | yes | — |
| `enabled` | INTEGER | yes | — |
| `updated_at` | DOUBLE | yes | — |
| `time_zone` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## diary_notice

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `task_id` | TEXT | yes | 2 |
| `evidence_ref` | TEXT | yes | — |
| `linked_refs` | TEXT | yes | — |
| `noticed_at` | REAL | yes | — |
| `seen_at` | REAL | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## diary_outing

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `outing_id` | TEXT | yes | 2 |
| `kind` | TEXT | yes | — |
| `started_at` | REAL | yes | — |
| `ended_at` | REAL | yes | — |
| `duration_seconds` | REAL | yes | — |
| `distance_metres` | REAL | no | — |
| `ascent_metres` | REAL | no | — |
| `payload_json` | TEXT | yes | — |
| `recorded_at` | REAL | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## diary_reward_claim

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `diary_id` | TEXT | yes | 2 |
| `tier` | TEXT | yes | 3 |
| `claimed_at` | REAL | yes | — |
| `items_json` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## diary_strike

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `task_id` | TEXT | yes | 2 |
| `evidence_ref` | TEXT | yes | 3 |
| `evidence_summary` | TEXT | yes | — |
| `struck_at` | REAL | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## diary_tier_notice

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `diary_id` | TEXT | yes | 2 |
| `tier` | TEXT | yes | 3 |
| `diary_complete` | INTEGER | yes | — |
| `finalized_at` | DOUBLE | yes | — |
| `presentation_json` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## diary_tier_push_baseline

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `baselined_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## diary_tier_push_delivery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `delivery_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | — |
| `platform` | TEXT | yes | — |
| `registration_revision` | INTEGER | yes | — |
| `apns_id` | TEXT | yes | — |
| `collapse_id` | TEXT | yes | — |
| `state` | TEXT | yes | — |
| `attempts` | INTEGER | yes | — |
| `created_at` | DOUBLE | yes | — |
| `due_at` | DOUBLE | yes | — |
| `expires_at` | DOUBLE | yes | — |
| `lease_id` | TEXT | no | — |
| `lease_expires_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `provider_status` | INTEGER | no | — |
| `failure_kind` | TEXT | no | — |
| `failure_reason` | TEXT | no | — |
| `silent_sent` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `installation_id` → `device_push_registration.installation_id`
- FK 0: `platform` → `device_push_registration.platform`
- FK 1: `user_id` → `diary_tier_notice.user_id`
- FK 1: `event_id` → `diary_tier_notice.event_id`

## energy_history_adjustment

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `operation_key` | TEXT | yes | 2 |
| `operation_kind` | TEXT | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `projection_run_id` | INTEGER | no | — |
| `source_kind` | TEXT | yes | 3 |
| `source_id` | TEXT | yes | 4 |
| `skill` | TEXT | yes | 5 |
| `component` | TEXT | yes | 6 |
| `amount` | DOUBLE | yes | — |
| `after_amount` | DOUBLE | yes | — |
| `revision` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `projection_run.user_id`
- FK 0: `projection_run_id` → `projection_run.id`
- FK 1: `user_id` → `energy_history_source.user_id`
- FK 1: `source_kind` → `energy_history_source.source_kind`
- FK 1: `source_id` → `energy_history_source.source_id`

## energy_history_origin_amount

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `source_kind` | TEXT | yes | 2 |
| `source_id` | TEXT | yes | 3 |
| `skill` | TEXT | yes | 4 |
| `component` | TEXT | yes | 5 |
| `amount` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `energy_history_source.user_id`
- FK 0: `source_kind` → `energy_history_source.source_kind`
- FK 0: `source_id` → `energy_history_source.source_id`

## energy_history_source

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `source_kind` | TEXT | yes | 2 |
| `source_id` | TEXT | yes | 3 |
| `schema_version` | INTEGER | yes | — |
| `captured_at` | DOUBLE | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `capture_reason` | TEXT | yes | — |
| `energy_workout_id` | TEXT | no | — |
| `display_json` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## equipment_discovery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | TEXT | yes | 1 |
| `user_id` | TEXT | yes | — |
| `workout_id` | TEXT | yes | — |
| `item_id` | TEXT | yes | — |
| `slot` | TEXT | no | — |
| `item_json` | TEXT | yes | — |
| `rarity` | TEXT | yes | — |
| `acquired_at` | DOUBLE | yes | — |
| `finalized_at` | DOUBLE | yes | — |
| `seen_at` | DOUBLE | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## equipment_discovery_action

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `operation_id` | TEXT | yes | 2 |
| `discovery_id` | TEXT | yes | — |
| `choice` | TEXT | yes | — |
| `expected_slot_item_id` | TEXT | no | — |
| `expected_equipment_state_token` | TEXT | yes | — |
| `applied_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## equipment_discovery_notice

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `finalized_at` | DOUBLE | yes | — |
| `presentation_json` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `equipment_discovery.user_id`
- FK 0: `event_id` → `equipment_discovery.id`

## equipment_discovery_push_delivery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `delivery_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | — |
| `platform` | TEXT | yes | — |
| `registration_revision` | INTEGER | yes | — |
| `apns_id` | TEXT | yes | — |
| `collapse_id` | TEXT | yes | — |
| `state` | TEXT | yes | — |
| `attempts` | INTEGER | yes | — |
| `created_at` | DOUBLE | yes | — |
| `due_at` | DOUBLE | yes | — |
| `expires_at` | DOUBLE | yes | — |
| `lease_id` | TEXT | no | — |
| `lease_expires_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `provider_status` | INTEGER | no | — |
| `failure_kind` | TEXT | no | — |
| `failure_reason` | TEXT | no | — |
| `silent_sent` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `installation_id` → `device_push_registration.installation_id`
- FK 0: `platform` → `device_push_registration.platform`
- FK 1: `user_id` → `equipment_discovery_notice.user_id`
- FK 1: `event_id` → `equipment_discovery_notice.event_id`

## equipment_drop

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `item_id` | TEXT | yes | 3 |
| `slot` | TEXT | yes | — |
| `source_workout_id` | TEXT | yes | 2 |
| `base_workout_xp` | DOUBLE | yes | — |
| `roll` | DOUBLE | yes | — |
| `chance` | DOUBLE | yes | — |
| `acquired_at` | DOUBLE | yes | — |
| `equipped_at` | DOUBLE | no | — |
| `discarded_at` | DOUBLE | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `source_workout_id` → `workout_log.workout_id`

## equipment_pilot_roll

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `item_id` | TEXT | yes | 3 |
| `rules_version` | INTEGER | yes | — |
| `base_workout_xp` | DOUBLE | yes | — |
| `roll` | DOUBLE | yes | — |
| `chance` | DOUBLE | yes | — |
| `won` | INTEGER | yes | — |
| `acquired_at` | DOUBLE | yes | — |
| `finalized_at` | DOUBLE | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## event_receipt

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `created_at` | DOUBLE | yes | — |
| `seen_at` | DOUBLE | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `event_id` → `game_event.event_id`

## exercise_template

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | TEXT | yes | 1 |
| `title` | TEXT | no | — |
| `type` | TEXT | no | — |
| `primary_muscle_group` | TEXT | no | — |
| `secondary_muscle_groups` | TEXT | no | — |
| `is_custom` | INTEGER | no | — |
| `fetched_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## fight

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `species_id` | TEXT | yes | — |
| `seed` | TEXT | yes | — |
| `rules_version` | INTEGER | yes | — |
| `input_json` | TEXT | yes | — |
| `opened_at` | DOUBLE | yes | — |
| `submitted_at` | DOUBLE | no | — |
| `choices_json` | TEXT | no | — |
| `outcome` | TEXT | no | — |
| `fingerprint` | TEXT | no | — |
| `abandoned_at` | DOUBLE | no | — |
| `abandoned_reason` | TEXT | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## fight_drop

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `fight_id` | INTEGER | yes | — |
| `user_id` | TEXT | yes | — |
| `item_id` | TEXT | yes | — |
| `quantity` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `fight_id` → `fight.id`

## game_event

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `schema_version` | INTEGER | yes | — |
| `source` | TEXT | yes | — |
| `source_workout_id` | TEXT | yes | — |
| `workout_id` | TEXT | yes | — |
| `workout_title` | TEXT | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `created_at` | DOUBLE | yes | — |
| `state` | TEXT | yes | — |
| `finalized_at` | DOUBLE | no | — |
| `energy_status` | TEXT | no | — |
| `energy_tier` | TEXT | no | — |
| `multiplier_numerator` | INTEGER | no | — |
| `multiplier_denominator` | INTEGER | no | — |
| `total_xp` | DOUBLE | no | — |
| `total_level_before` | INTEGER | no | — |
| `total_level_after` | INTEGER | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `workout_log.workout_id`

## game_event_presentation

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `content_version` | INTEGER | yes | — |
| `category` | TEXT | yes | — |
| `category_identifier` | TEXT | yes | — |
| `title` | TEXT | yes | — |
| `body` | TEXT | yes | — |
| `icon_token` | TEXT | yes | — |
| `action_identifier` | TEXT | yes | — |
| `action_title` | TEXT | yes | — |
| `route` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `event_id` → `game_event.event_id`

## game_event_progression

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `schema_version` | INTEGER | yes | — |
| `ordinal` | INTEGER | yes | — |
| `skill` | TEXT | yes | 2 |
| `as_of` | DOUBLE | yes | — |
| `total_xp_before` | DOUBLE | yes | — |
| `total_xp_after` | DOUBLE | yes | — |
| `level_before` | INTEGER | yes | — |
| `level_after` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `game_event.user_id`
- FK 0: `event_id` → `game_event.event_id`
- FK 0: `schema_version` → `game_event.schema_version`

## game_event_reward

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `drop_id` | TEXT | yes | — |
| `clue_casket` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `game_event.user_id`
- FK 0: `event_id` → `game_event.event_id`

## game_event_skill_award

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `schema_version` | INTEGER | yes | — |
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `ordinal` | INTEGER | yes | — |
| `skill` | TEXT | yes | 2 |
| `xp_awarded` | DOUBLE | yes | — |
| `total_xp_before` | DOUBLE | yes | — |
| `total_xp_after` | DOUBLE | yes | — |
| `level_before` | INTEGER | yes | — |
| `level_after` | INTEGER | yes | — |
| `muscle_memory_bonus_xp` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `game_event.user_id`
- FK 0: `event_id` → `game_event.event_id`
- FK 0: `schema_version` → `game_event.schema_version`
- FK 1: `event_id` → `game_event.event_id`

## grdb_migrations

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `identifier` | TEXT | yes | 1 |

No declared foreign keys. Logical joins require the audit/data dictionary.

## ingest

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `workout_id` | TEXT | yes | 1 |
| `state` | TEXT | yes | — |
| `since` | DOUBLE | yes | — |
| `error` | TEXT | no | — |
| `user_id` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## journey_gather

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `region_id` | TEXT | yes | — |
| `leg` | INTEGER | yes | — |
| `table_id` | TEXT | yes | — |
| `spend_ordinal` | INTEGER | yes | — |
| `items_json` | TEXT | yes | — |
| `occurred_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## journey_node_event

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `region_id` | TEXT | yes | — |
| `leg` | INTEGER | yes | — |
| `kind` | TEXT | yes | — |
| `spend_ordinal` | INTEGER | yes | — |
| `item_id` | TEXT | no | — |
| `quantity` | INTEGER | no | — |
| `clue_scroll_ref` | TEXT | no | — |
| `occurred_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## journey_spend

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `ordinal` | INTEGER | yes | — |
| `region_id` | TEXT | yes | — |
| `from_leg` | INTEGER | yes | — |
| `to_leg` | INTEGER | yes | — |
| `cost` | INTEGER | yes | — |
| `spent_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## kinetics_forge

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `current_units` | INTEGER | yes | — |
| `eligible_units` | INTEGER | yes | — |
| `forged` | INTEGER | yes | — |
| `remainder_before` | INTEGER | yes | — |
| `remainder_after` | INTEGER | yes | — |
| `balance_after` | INTEGER | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## kinetics_policy

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `enabled_at` | REAL | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## lamp_spend

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `request_id` | TEXT | yes | — |
| `item_id` | TEXT | yes | — |
| `skill` | TEXT | yes | — |
| `quantity` | INTEGER | yes | — |
| `xp` | INTEGER | yes | — |
| `level_before` | INTEGER | yes | — |
| `level_after` | INTEGER | yes | — |
| `occurred_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## level_up_push_delivery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `delivery_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `notification_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | — |
| `platform` | TEXT | yes | — |
| `registration_revision` | INTEGER | yes | — |
| `apns_id` | TEXT | yes | — |
| `collapse_id` | TEXT | yes | — |
| `state` | TEXT | yes | — |
| `attempts` | INTEGER | yes | — |
| `created_at` | DOUBLE | yes | — |
| `due_at` | DOUBLE | yes | — |
| `expires_at` | DOUBLE | yes | — |
| `lease_id` | TEXT | no | — |
| `lease_expires_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `provider_status` | INTEGER | no | — |
| `failure_kind` | TEXT | no | — |
| `failure_reason` | TEXT | no | — |
| `silent_sent` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `device_push_registration.user_id`
- FK 0: `installation_id` → `device_push_registration.installation_id`
- FK 0: `platform` → `device_push_registration.platform`
- FK 1: `user_id` → `workout_level_up_notice.user_id`
- FK 1: `event_id` → `workout_level_up_notice.event_id`
- FK 1: `notification_id` → `workout_level_up_notice.notification_id`

## lift_history_exercise

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `exercise_index` | INTEGER | yes | 3 |
| `title` | TEXT | yes | — |
| `template_id` | TEXT | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `lift_history_workout.user_id`
- FK 0: `workout_id` → `lift_history_workout.workout_id`

## lift_history_import

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `next_page` | INTEGER | yes | — |
| `page_count` | INTEGER | no | — |
| `started_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `last_attempt_at` | DOUBLE | no | — |
| `failure_code` | TEXT | no | — |
| `scan_started_at` | DOUBLE | no | — |
| `scan_completed_at` | DOUBLE | no | — |
| `scans_completed` | INTEGER | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## lift_history_set

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `exercise_index` | INTEGER | yes | 3 |
| `set_index` | INTEGER | yes | 4 |
| `set_type` | TEXT | yes | — |
| `weight_kg` | DOUBLE | no | — |
| `repetitions` | DOUBLE | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `lift_history_exercise.user_id`
- FK 0: `workout_id` → `lift_history_exercise.workout_id`
- FK 0: `exercise_index` → `lift_history_exercise.exercise_index`

## lift_history_workout

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `ended_at` | DOUBLE | yes | — |
| `imported_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## muscle_memory_event

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `workout_id` | TEXT | yes | — |
| `skill` | TEXT | yes | — |
| `xp_bonus` | DOUBLE | yes | — |
| `occurred_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## notification_preference

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `singleton_id` | INTEGER | yes | 2 |
| `schema_version` | INTEGER | yes | — |
| `workout_summaries` | INTEGER | yes | — |
| `level_ups` | INTEGER | yes | — |
| `loot_ready` | INTEGER | yes | — |
| `zero_xp_diagnostics` | INTEGER | yes | — |
| `decay_warnings` | INTEGER | yes | — |
| `bonus_events` | INTEGER | yes | — |
| `revision` | INTEGER | yes | — |
| `updated_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## operator_item_grant

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `item_id` | TEXT | yes | — |
| `quantity` | INTEGER | yes | — |
| `operation_id` | TEXT | yes | — |
| `granted_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## pile_item

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `fight_id` | INTEGER | yes | — |
| `item_id` | TEXT | yes | — |
| `quantity` | INTEGER | yes | — |
| `dropped_at` | DOUBLE | yes | — |
| `recovered_at` | DOUBLE | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `fight_id` → `fight.id`

## projection_run

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `reason` | TEXT | yes | — |
| `from_workout_id` | TEXT | no | — |
| `started_at` | DOUBLE | yes | — |
| `finished_at` | DOUBLE | yes | — |
| `workouts_replayed` | INTEGER | yes | — |
| `levels_changed_json` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## push_delivery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `delivery_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | — |
| `platform` | TEXT | yes | — |
| `registration_revision` | INTEGER | yes | — |
| `apns_id` | TEXT | yes | — |
| `collapse_id` | TEXT | yes | — |
| `state` | TEXT | yes | — |
| `attempts` | INTEGER | yes | — |
| `created_at` | DOUBLE | yes | — |
| `due_at` | DOUBLE | yes | — |
| `expires_at` | DOUBLE | yes | — |
| `lease_id` | TEXT | no | — |
| `lease_expires_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `provider_status` | INTEGER | no | — |
| `failure_kind` | TEXT | no | — |
| `failure_reason` | TEXT | no | — |
| `silent_sent` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `installation_id` → `device_push_registration.installation_id`
- FK 0: `platform` → `device_push_registration.platform`
- FK 1: `event_id` → `game_event.event_id`

## random_event

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `source_ref` | TEXT | yes | — |
| `arrived_at` | DOUBLE | yes | — |
| `payload_json` | TEXT | yes | — |
| `completed_at` | DOUBLE | no | — |
| `completed_ref` | TEXT | no | — |
| `claim_json` | TEXT | no | — |
| `seen_at` | DOUBLE | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## random_event_arrival_notice

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `event_id` | TEXT | yes | 1 |
| `random_event_id` | INTEGER | yes | — |
| `finalized_at` | DOUBLE | yes | — |
| `presentation_json` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `random_event_id` → `random_event.id`

## random_event_capability

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `enabled` | INTEGER | yes | — |
| `enabled_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## random_event_push_delivery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `delivery_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | — |
| `platform` | TEXT | yes | — |
| `registration_revision` | INTEGER | yes | — |
| `apns_id` | TEXT | yes | — |
| `collapse_id` | TEXT | yes | — |
| `state` | TEXT | yes | — |
| `attempts` | INTEGER | yes | — |
| `created_at` | DOUBLE | yes | — |
| `due_at` | DOUBLE | yes | — |
| `expires_at` | DOUBLE | yes | — |
| `lease_id` | TEXT | no | — |
| `lease_expires_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `provider_status` | INTEGER | no | — |
| `failure_kind` | TEXT | no | — |
| `failure_reason` | TEXT | no | — |
| `silent_sent` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `installation_id` → `device_push_registration.installation_id`
- FK 0: `platform` → `device_push_registration.platform`
- FK 1: `user_id` → `random_event_arrival_notice.user_id`
- FK 1: `event_id` → `random_event_arrival_notice.event_id`

## random_event_reward

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `event_id` | INTEGER | yes | 1 |
| `user_id` | TEXT | yes | — |
| `proof_award_id` | TEXT | yes | — |
| `item_id` | TEXT | yes | 2 |
| `quantity` | INTEGER | yes | — |
| `granted_at` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `event_id` → `random_event.id`

## reconciliation_cursor

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `since` | DOUBLE | yes | — |
| `last_pass_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## recovery_energy_check

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `workout_id` | TEXT | yes | — |
| `operation_key` | TEXT | yes | — |
| `evidence_sha256` | TEXT | yes | — |
| `final_totals_json` | TEXT | yes | — |
| `source` | TEXT | yes | — |
| `changed` | INTEGER | yes | — |
| `from_status` | TEXT | yes | — |
| `from_tier` | TEXT | no | — |
| `from_balance` | INTEGER | no | — |
| `from_multiplier_numerator` | INTEGER | yes | — |
| `from_multiplier_denominator` | INTEGER | yes | — |
| `to_tier` | TEXT | yes | — |
| `to_balance` | INTEGER | yes | — |
| `to_multiplier_numerator` | INTEGER | yes | — |
| `to_multiplier_denominator` | INTEGER | yes | — |
| `snapshot_row` | INTEGER | no | — |
| `debit_high_water` | INTEGER | yes | — |
| `challenge` | TEXT | no | — |
| `store_instance_id` | TEXT | no | — |
| `ledger_revision` | INTEGER | no | — |
| `workout_cursor` | INTEGER | no | — |
| `computed_at` | DOUBLE | no | — |
| `projection_run_id` | INTEGER | no | — |
| `floor_award_id` | TEXT | no | — |
| `checked_at` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `projection_run.user_id`
- FK 0: `projection_run_id` → `projection_run.id`
- FK 1: `user_id` → `recovery_energy_xp_outcome.user_id`
- FK 1: `workout_id` → `recovery_energy_xp_outcome.workout_id`

## recovery_energy_snapshot

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `snapshot_id` | TEXT | yes | — |
| `schema_version` | INTEGER | yes | — |
| `store_instance_id` | TEXT | yes | — |
| `ledger_revision` | INTEGER | yes | — |
| `energy_rules_version` | INTEGER | yes | — |
| `balance` | INTEGER | yes | — |
| `as_of` | DOUBLE | yes | — |
| `workout_cursor` | INTEGER | yes | — |
| `passive_anchor` | DOUBLE | yes | — |
| `received_at` | DOUBLE | yes | — |
| `body_sha256` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## recovery_energy_workout_debit

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `sequence` | INTEGER | no | 1 |
| `workout_id` | TEXT | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `title` | TEXT | yes | — |
| `cost` | INTEGER | yes | — |
| `formula_version` | INTEGER | yes | — |
| `started_at` | DOUBLE | no | — |
| `user_id` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `workout_log.workout_id`

## recovery_energy_xp_outcome

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `workout_id` | TEXT | yes | 1 |
| `challenge` | TEXT | yes | — |
| `status` | TEXT | yes | — |
| `deadline_at` | DOUBLE | yes | — |
| `pre_workout_balance` | INTEGER | no | — |
| `tier` | TEXT | no | — |
| `multiplier_numerator` | INTEGER | yes | — |
| `multiplier_denominator` | INTEGER | yes | — |
| `formula_version` | INTEGER | yes | — |
| `energy_rules_version` | INTEGER | no | — |
| `store_instance_id` | TEXT | no | — |
| `ledger_revision` | INTEGER | no | — |
| `workout_cursor` | INTEGER | no | — |
| `computed_at` | DOUBLE | no | — |
| `evidence_status` | TEXT | no | — |
| `finalized_at` | DOUBLE | no | — |
| `evidence_version` | INTEGER | no | — |
| `issued_energy_rules_version` | INTEGER | no | — |
| `user_id` | TEXT | yes | — |
| `event_schema_version` | INTEGER | no | — |
| `finalization_policy` | TEXT | yes | — |
| `evidence_source` | TEXT | no | — |
| `energy_snapshot_row` | INTEGER | no | — |
| `estimate_debit_high_water` | INTEGER | no | — |
| `check_closes_at` | DOUBLE | no | — |
| `check_confirmed_at` | DOUBLE | no | — |
| `scored_status` | TEXT | no | — |
| `scored_tier` | TEXT | no | — |
| `scored_balance` | INTEGER | no | — |
| `scored_multiplier_numerator` | INTEGER | no | — |
| `scored_multiplier_denominator` | INTEGER | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `recovery_energy_workout_debit.workout_id`

## rolling_best

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `exercise_id` | TEXT | yes | 2 |
| `peak` | DOUBLE | yes | — |
| `reference_value` | DOUBLE | yes | — |
| `last_observation` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## scoring_rescore_operation

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `operation_id` | TEXT | yes | 2 |
| `target_scoring_version` | INTEGER | yes | — |
| `projection_run_id` | INTEGER | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## session_drop

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `workout_id` | TEXT | yes | — |
| `item_id` | TEXT | yes | — |
| `quantity` | INTEGER | yes | — |
| `roll` | DOUBLE | yes | — |
| `chance` | DOUBLE | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `opened_at` | DOUBLE | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `workout_log.workout_id`

## session_drop_roll

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `entry_index` | INTEGER | yes | 3 |
| `roll` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## shop_transaction

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `transaction_id` | TEXT | yes | — |
| `kind` | TEXT | yes | — |
| `item_id` | TEXT | yes | — |
| `quantity` | INTEGER | yes | — |
| `coins` | INTEGER | yes | — |
| `day` | INTEGER | yes | — |
| `occurred_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## skill_decay_event

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `skill` | TEXT | yes | — |
| `evaluated_day` | TEXT | yes | — |
| `xp_removed` | DOUBLE | yes | — |
| `occurred_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## skill_pet

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `skill` | TEXT | yes | — |
| `source_workout_id` | TEXT | yes | — |
| `peak_earned_xp_before` | DOUBLE | yes | — |
| `peak_earned_xp_after` | DOUBLE | yes | — |
| `roll` | DOUBLE | yes | — |
| `chance` | DOUBLE | yes | — |
| `acquired_at` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `source_workout_id` → `workout_log.workout_id`

## workout_base_award

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `base_xp_before_p` | DOUBLE | no | — |
| `unmodified_base_xp` | DOUBLE | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## workout_calculation_receipt

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `receipt_schema_version` | INTEGER | yes | — |
| `recorded_at` | DOUBLE | yes | — |
| `completeness` | TEXT | yes | — |
| `scoring_version` | INTEGER | yes | — |
| `scoring_input_json` | TEXT | no | — |
| `source_workout_json` | TEXT | yes | — |
| `calculation_context_json` | TEXT | no | — |
| `energy_outcome_json` | TEXT | yes | — |
| `energy_status` | TEXT | yes | — |
| `energy_evidence_source` | TEXT | no | — |
| `energy_balance` | INTEGER | no | — |
| `energy_tier` | TEXT | no | — |
| `energy_multiplier_numerator` | INTEGER | yes | — |
| `energy_multiplier_denominator` | INTEGER | yes | — |
| `energy_formula_version` | INTEGER | yes | — |
| `energy_rules_version` | INTEGER | no | — |
| `original_snapshot_id` | INTEGER | no | — |
| `snapshot_json` | TEXT | no | — |
| `snapshot_age_seconds` | DOUBLE | no | — |
| `recovery_tick_count` | INTEGER | no | — |
| `intervening_debit_count` | INTEGER | no | — |
| `debit_high_water` | INTEGER | no | — |
| `intervening_debits_json` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `workout_log.user_id`
- FK 0: `workout_id` → `workout_log.workout_id`

## workout_calculation_set

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `exercise_index` | INTEGER | yes | 3 |
| `set_index` | INTEGER | yes | 4 |
| `skill` | TEXT | yes | 5 |
| `xp_before_energy` | DOUBLE | yes | — |
| `xp_after_energy` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `workout_calculation_receipt.user_id`
- FK 0: `workout_id` → `workout_calculation_receipt.workout_id`

## workout_calculation_skill

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `skill` | TEXT | yes | 3 |
| `earned_xp_before_energy` | DOUBLE | yes | — |
| `earned_xp_after_energy` | DOUBLE | yes | — |
| `muscle_memory_xp_after_energy` | DOUBLE | yes | — |
| `account_total_before` | DOUBLE | yes | — |
| `account_total_after` | DOUBLE | yes | — |
| `account_level_before` | INTEGER | yes | — |
| `account_level_after` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `workout_calculation_receipt.user_id`
- FK 0: `workout_id` → `workout_calculation_receipt.workout_id`

## workout_exercise

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `workout_id` | TEXT | yes | 1 |
| `exercise_index` | INTEGER | yes | 2 |
| `title` | TEXT | yes | — |
| `template_id` | TEXT | no | — |
| `user_id` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `workout_log.workout_id`

## workout_exercise_attribution

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `exercise_index` | INTEGER | yes | 3 |
| `skill` | TEXT | yes | 4 |
| `share` | DOUBLE | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `workout_exercise.workout_id`
- FK 0: `exercise_index` → `workout_exercise.exercise_index`

## workout_import_queue

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `ended_at` | DOUBLE | yes | — |
| `discovered_at` | DOUBLE | yes | — |
| `submitted_at` | DOUBLE | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `workout_import_state.user_id`

## workout_import_state

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `connected_at` | DOUBLE | yes | — |
| `bootstrap_completed_at` | DOUBLE | no | — |
| `bootstrap_workout_id` | TEXT | no | — |
| `candidate_workout_id` | TEXT | no | — |
| `candidate_ended_at` | DOUBLE | no | — |
| `next_page` | INTEGER | yes | — |
| `scan_fingerprint` | TEXT | no | — |
| `previous_bootstrap_fingerprint` | TEXT | no | — |
| `bootstrap_ready` | INTEGER | yes | — |
| `last_source_contact_at` | DOUBLE | no | — |
| `last_completed_source_check_at` | DOUBLE | no | — |
| `failure_code` | TEXT | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## workout_level_up_notice

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `notification_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `skill` | TEXT | yes | — |
| `final_level` | INTEGER | yes | — |
| `content_version` | INTEGER | yes | — |
| `presentation_json` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `user_id` → `game_event.user_id`
- FK 0: `event_id` → `game_event.event_id`

## workout_log

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `workout_id` | TEXT | yes | 1 |
| `kind` | TEXT | yes | — |
| `title` | TEXT | yes | — |
| `started_at` | DOUBLE | no | — |
| `ended_at` | DOUBLE | yes | — |
| `user_id` | TEXT | yes | — |
| `scoring_version` | INTEGER | yes | — |
| `deleted_at` | DOUBLE | no | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `xp_award.workout_id`
- FK 0: `kind` → `xp_award.kind`

## workout_revision

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `user_id` | TEXT | yes | — |
| `workout_id` | TEXT | yes | — |
| `kind` | TEXT | yes | — |
| `hevy_updated_at` | DOUBLE | no | — |
| `scored_at` | DOUBLE | no | — |
| `observed_at` | DOUBLE | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## workout_revision_application

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `cause_key` | TEXT | yes | 2 |
| `workout_id` | TEXT | yes | — |
| `applied_at` | DOUBLE | yes | — |
| `projection_run_id` | INTEGER | no | — |
| `input_before_json` | TEXT | no | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## workout_scoring_input

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `workout_id` | TEXT | yes | 2 |
| `input_json` | TEXT | yes | — |
| `source_revision` | INTEGER | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## workout_set

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `workout_id` | TEXT | yes | 1 |
| `exercise_index` | INTEGER | yes | 2 |
| `set_index` | INTEGER | yes | 3 |
| `set_type` | TEXT | yes | — |
| `weight_kg` | DOUBLE | no | — |
| `repetitions` | DOUBLE | no | — |
| `distance_metres` | DOUBLE | no | — |
| `duration_seconds` | DOUBLE | no | — |
| `rpe` | DOUBLE | no | — |
| `is_scored` | INTEGER | yes | — |
| `message` | TEXT | no | — |
| `user_id` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `workout_exercise.workout_id`
- FK 0: `exercise_index` → `workout_exercise.exercise_index`

## workout_set_xp

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `workout_id` | TEXT | yes | 1 |
| `exercise_index` | INTEGER | yes | 2 |
| `set_index` | INTEGER | yes | 3 |
| `skill` | TEXT | yes | 4 |
| `xp` | DOUBLE | yes | — |
| `user_id` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `workout_set.workout_id`
- FK 0: `exercise_index` → `workout_set.exercise_index`
- FK 0: `set_index` → `workout_set.set_index`

## xp_award

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `workout_id` | TEXT | yes | 1 |
| `kind` | TEXT | yes | 2 |
| `occurred_at` | DOUBLE | yes | — |
| `user_id` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## xp_event

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `id` | INTEGER | no | 1 |
| `workout_id` | TEXT | yes | — |
| `skill` | TEXT | yes | — |
| `xp` | DOUBLE | yes | — |
| `kind` | TEXT | yes | — |
| `occurred_at` | DOUBLE | yes | — |
| `user_id` | TEXT | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `workout_id` → `xp_award.workout_id`
- FK 0: `kind` → `xp_award.kind`

## xp_forecast_library

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `connection` | TEXT | yes | — |
| `fetched_at` | DOUBLE | yes | — |
| `body_json` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## xp_forecast_nudge

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `kind` | TEXT | yes | 2 |
| `day` | TEXT | yes | 3 |
| `plan_id` | TEXT | no | — |
| `finalized_at` | DOUBLE | yes | — |
| `presentation_json` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

## xp_forecast_nudge_push_delivery

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | — |
| `delivery_id` | TEXT | yes | 1 |
| `event_id` | TEXT | yes | — |
| `installation_id` | TEXT | yes | — |
| `platform` | TEXT | yes | — |
| `registration_revision` | INTEGER | yes | — |
| `apns_id` | TEXT | yes | — |
| `collapse_id` | TEXT | yes | — |
| `state` | TEXT | yes | — |
| `attempts` | INTEGER | yes | — |
| `created_at` | DOUBLE | yes | — |
| `due_at` | DOUBLE | yes | — |
| `expires_at` | DOUBLE | yes | — |
| `lease_id` | TEXT | no | — |
| `lease_expires_at` | DOUBLE | no | — |
| `completed_at` | DOUBLE | no | — |
| `provider_status` | INTEGER | no | — |
| `failure_kind` | TEXT | no | — |
| `failure_reason` | TEXT | no | — |
| `silent_sent` | INTEGER | yes | — |

Declared foreign-key columns (same constraint number means a composite key):

- FK 0: `installation_id` → `device_push_registration.installation_id`
- FK 0: `platform` → `device_push_registration.platform`
- FK 1: `user_id` → `xp_forecast_nudge.user_id`
- FK 1: `event_id` → `xp_forecast_nudge.event_id`

## xp_forecast_plan

| Column | Declared type | NOT NULL | Primary-key position |
|---|---|---|---|
| `user_id` | TEXT | yes | 1 |
| `plan_id` | TEXT | yes | 2 |
| `routine_id` | TEXT | yes | — |
| `planned_at` | DOUBLE | yes | — |
| `body_json` | TEXT | yes | — |

No declared foreign keys. Logical joins require the audit/data dictionary.

