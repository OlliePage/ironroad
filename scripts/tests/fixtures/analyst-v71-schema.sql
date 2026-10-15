-- Schema-only v71 fixture; no production rows. Captured from migrated rehearsal.
CREATE TABLE activity (
    user_id TEXT NOT NULL,
    activity_id TEXT NOT NULL,
    activity_type TEXT NOT NULL,
    occurred_at DOUBLE NOT NULL,
    scoring_version INTEGER NOT NULL,
    rules_version INTEGER NOT NULL,
    revision INTEGER NOT NULL CHECK (revision >= 1),
    scored_record_id TEXT NOT NULL,
    method TEXT NOT NULL,
    explanation TEXT NOT NULL,
    speed_factor DOUBLE,
    founding_base_xp DOUBLE NOT NULL CHECK (founding_base_xp >= 0), settle_after DOUBLE, energy_workout_id TEXT,
    PRIMARY KEY (user_id, activity_id)
);

CREATE TABLE activity_award_skill (
    user_id TEXT NOT NULL,
    activity_id TEXT NOT NULL,
    skill TEXT NOT NULL CHECK (skill IN ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms', 'quads', 'hamstrings', 'glutes', 'calves', 'core', 'endurance', 'conditioning', 'flexibility', 'prayer')),
    base_xp DOUBLE NOT NULL CHECK (base_xp > 0),
    PRIMARY KEY (user_id, activity_id, skill),
    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
);

CREATE TABLE activity_correction_operation (
    user_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    exercise_index INTEGER NOT NULL,
    digest TEXT NOT NULL,
    activity_id TEXT NOT NULL,
    credited_xp_json TEXT NOT NULL,
    knock_on_xp_json TEXT NOT NULL,
    applied_at DOUBLE NOT NULL,
    PRIMARY KEY (user_id, operation_id)
);

CREATE TABLE activity_record (
    user_id TEXT NOT NULL,
    record_id TEXT NOT NULL,
    activity_id TEXT NOT NULL,
    source TEXT NOT NULL CHECK (source IN ('hevy', 'health')),
    source_workout_id TEXT NOT NULL,
    activity_type TEXT NOT NULL,
    window_start DOUBLE NOT NULL,
    window_end DOUBLE NOT NULL,
    window_is_exact INTEGER NOT NULL,
    occurred_at DOUBLE NOT NULL,
    active_seconds DOUBLE,
    elapsed_seconds DOUBLE,
    distance_metres DOUBLE,
    average_watts DOUBLE,
    heart_rate_base_xp DOUBLE,
    rules_version INTEGER NOT NULL,
    link_state TEXT NOT NULL CHECK (link_state IN ('founding', 'linked', 'pending', 'separated')),
    recorded_at DOUBLE NOT NULL,
    PRIMARY KEY (user_id, record_id),
    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
);

CREATE TABLE activity_revision (
    user_id TEXT NOT NULL,
    activity_id TEXT NOT NULL,
    revision INTEGER NOT NULL,
    cause TEXT NOT NULL CHECK (cause IN ('initial', 'linked', 'confirmedSame', 'separated', 'correction')),
    cause_key TEXT NOT NULL,
    scored_record_id TEXT NOT NULL,
    method TEXT NOT NULL,
    base_xp_json TEXT NOT NULL,
    recorded_at DOUBLE NOT NULL, related_activity_id TEXT,
    PRIMARY KEY (user_id, activity_id, revision),
    UNIQUE (user_id, cause_key),
    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
);

CREATE TABLE activity_settlement (
    user_id TEXT NOT NULL,
    activity_id TEXT NOT NULL,
    cause TEXT NOT NULL CHECK (cause IN ('complete', 'deadline', 'waived')),
    seed_key TEXT NOT NULL,
    loot_base_xp DOUBLE NOT NULL CHECK (loot_base_xp >= 0),
    settled_at DOUBLE NOT NULL,
    PRIMARY KEY (user_id, activity_id),
    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
);

CREATE TABLE bag_item (
    user_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity >= 0),
    worn_slot TEXT,
    updated_at DOUBLE NOT NULL,
    PRIMARY KEY (user_id, item_id)
);

CREATE TABLE body_mass_reading (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    reading_id TEXT NOT NULL,
    kilograms DOUBLE NOT NULL CHECK (kilograms > 0),
    measured_at DOUBLE NOT NULL,
    source TEXT NOT NULL CHECK (source IN ('healthkit', 'manual')),
    received_at DOUBLE NOT NULL,
    projection_run_id INTEGER REFERENCES projection_run (id),
    UNIQUE (user_id, reading_id)
);

CREATE TABLE clue_scroll (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    source TEXT NOT NULL CHECK (source IN ('session', 'event')),
    source_ref TEXT NOT NULL,
    template TEXT NOT NULL,
    params_json TEXT NOT NULL,
    condition_text TEXT NOT NULL,
    skill TEXT,
    target INTEGER NOT NULL CHECK (target > 0),
    issued_at DOUBLE NOT NULL,
    completed_at DOUBLE,
    completed_workout_id TEXT,
    reward_json TEXT NOT NULL,
    roll DOUBLE CHECK (roll IS NULL OR (roll >= 0 AND roll < 1)),
    chance DOUBLE CHECK (chance IS NULL OR (chance > 0 AND chance <= 1)),
    UNIQUE (user_id, source, source_ref)
);

CREATE TABLE content_version (
    version INTEGER PRIMARY KEY, published_at REAL NOT NULL, sha256 TEXT NOT NULL, body_json TEXT NOT NULL);

CREATE TABLE correction_event (
    user_id TEXT NOT NULL,
    event_id TEXT PRIMARY KEY NOT NULL CHECK (
        length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
        AND substr(event_id, 5) = lower(substr(event_id, 5))
        AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
    ),
    schema_version INTEGER NOT NULL CHECK (schema_version = 1),
    cause TEXT NOT NULL CHECK (cause IN ('hevy_edit', 'hevy_delete', 'weigh_in', 'rescore')),
    cause_key TEXT NOT NULL CHECK (length(CAST(cause_key AS BLOB)) BETWEEN 1 AND 512),
    projection_run_id INTEGER NOT NULL,
    source_workout_id TEXT CHECK (length(CAST(source_workout_id AS BLOB)) BETWEEN 1 AND 256),
    occurred_at DOUBLE NOT NULL CHECK (occurred_at BETWEEN -62135596800.0 AND 253402300799.999),
    finalized_at DOUBLE NOT NULL CHECK (
        finalized_at BETWEEN -62135596800.0 AND 253402300799.999 AND finalized_at >= occurred_at
    ),
    skills_json TEXT NOT NULL,
    presentation_json TEXT NOT NULL,
    seen_at DOUBLE CHECK (seen_at BETWEEN -62135596800.0 AND 253402300799.999 AND seen_at >= finalized_at),
    UNIQUE (user_id, event_id),
    UNIQUE (user_id, cause_key),
    FOREIGN KEY (user_id, projection_run_id) REFERENCES projection_run (user_id, id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    CHECK (cause NOT IN ('hevy_edit', 'hevy_delete') OR source_workout_id IS NOT NULL)
);

CREATE TABLE correction_push_delivery (
    user_id TEXT NOT NULL,
    delivery_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL,
    installation_id TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
    apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
    collapse_id TEXT NOT NULL CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
    state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at DOUBLE NOT NULL CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    due_at DOUBLE NOT NULL CHECK (due_at BETWEEN -62135596800.0 AND 253402300799.999),
    expires_at DOUBLE NOT NULL CHECK (
        expires_at BETWEEN -62135596800.0 AND 253402300799.999 AND expires_at >= created_at
    ),
    lease_id TEXT,
    lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN -62135596800.0 AND 253402300799.999),
    completed_at DOUBLE CHECK (completed_at BETWEEN -62135596800.0 AND 253402300799.999),
    provider_status INTEGER,
    failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
    failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256), silent_sent INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (user_id, event_id) REFERENCES correction_event (user_id, event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (event_id, installation_id, platform, registration_revision),
    CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
);

CREATE TABLE decay_digest_event (
    user_id TEXT NOT NULL,
    event_id TEXT PRIMARY KEY NOT NULL CHECK (
        length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
        AND substr(event_id, 5) = lower(substr(event_id, 5))
        AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
    ),
    schema_version INTEGER NOT NULL CHECK (schema_version = 1),
    occurred_at DOUBLE NOT NULL CHECK (occurred_at BETWEEN -62135596800.0 AND 253402300799.999),
    finalized_at DOUBLE NOT NULL CHECK (
        finalized_at BETWEEN -62135596800.0 AND 253402300799.999 AND finalized_at >= occurred_at
    ),
    forecast_at DOUBLE NOT NULL CHECK (
        forecast_at BETWEEN -62135596800.0 AND 253402300799.999 AND forecast_at = occurred_at + 172800
    ),
    skills_json TEXT NOT NULL,
    presentation_json TEXT NOT NULL,
    seen_at DOUBLE CHECK (seen_at BETWEEN -62135596800.0 AND 253402300799.999 AND seen_at >= finalized_at),
    UNIQUE (user_id, event_id),
    UNIQUE (user_id, occurred_at)
);

CREATE TABLE decay_digest_push_delivery (
    user_id TEXT NOT NULL,
    delivery_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL,
    installation_id TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
    apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
    collapse_id TEXT NOT NULL CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
    state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at DOUBLE NOT NULL CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    due_at DOUBLE NOT NULL CHECK (due_at BETWEEN -62135596800.0 AND 253402300799.999),
    expires_at DOUBLE NOT NULL CHECK (
        expires_at BETWEEN -62135596800.0 AND 253402300799.999 AND expires_at >= created_at
    ),
    lease_id TEXT,
    lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN -62135596800.0 AND 253402300799.999),
    completed_at DOUBLE CHECK (completed_at BETWEEN -62135596800.0 AND 253402300799.999),
    provider_status INTEGER,
    failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
    failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256), silent_sent INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (user_id, event_id) REFERENCES decay_digest_event (user_id, event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (event_id, installation_id, platform, registration_revision),
    CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
);

CREATE TABLE decay_pause (
    user_id    TEXT NOT NULL,
    pause_id   TEXT NOT NULL,
    started_at REAL NOT NULL,
    ended_at   REAL,
    created_at REAL NOT NULL,
    PRIMARY KEY (user_id, pause_id)
);

CREATE TABLE derived_award (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    award_id TEXT NOT NULL,
    source TEXT NOT NULL,
    skill TEXT NOT NULL CHECK (skill IN ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms', 'quads', 'hamstrings', 'glutes', 'calves', 'core', 'endurance', 'conditioning', 'flexibility', 'prayer')),
    xp DOUBLE NOT NULL CHECK (xp >= 0),
    occurred_at DOUBLE NOT NULL,
    formula_version INTEGER NOT NULL CHECK (formula_version > 0),
    received_at DOUBLE NOT NULL, scoring_version INTEGER NOT NULL DEFAULT 1,
    UNIQUE (user_id, award_id)
);

CREATE TABLE device_push_registration (
    user_id TEXT NOT NULL DEFAULT 'owner',
    installation_id TEXT NOT NULL CHECK (
        length(installation_id) = 36
        AND installation_id = lower(installation_id)
    ),
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    environment TEXT NOT NULL CHECK (environment IN ('sandbox', 'production')),
    topic TEXT NOT NULL CHECK (
        (platform = 'ios' AND topic = 'uk.co.ollie.ironroad')
        OR (platform = 'watchos' AND topic = 'uk.co.ollie.ironroad.watch')
    ),
    token BLOB NOT NULL CHECK (typeof(token) = 'blob' AND length(token) BETWEEN 1 AND 256),
    revision INTEGER NOT NULL CHECK (revision >= 1),
    app_version TEXT NOT NULL CHECK (
        length(CAST(app_version AS BLOB)) BETWEEN 1 AND 64
        AND app_version NOT GLOB '*[^ -~]*'
    ),
    enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
    updated_at DOUBLE NOT NULL
        CHECK (updated_at BETWEEN -62135596800.0 AND 253402300799.999), time_zone TEXT NOT NULL DEFAULT 'Europe/London',
    PRIMARY KEY (installation_id, platform)
);

CREATE TABLE diary_notice (
    user_id TEXT NOT NULL, task_id TEXT NOT NULL, evidence_ref TEXT NOT NULL,
    linked_refs TEXT NOT NULL,
    noticed_at REAL NOT NULL, seen_at REAL,
    PRIMARY KEY (user_id, task_id));

CREATE TABLE diary_outing (
    user_id TEXT NOT NULL, outing_id TEXT NOT NULL, kind TEXT NOT NULL,
    started_at REAL NOT NULL, ended_at REAL NOT NULL, duration_seconds REAL NOT NULL,
    distance_metres REAL, ascent_metres REAL,
    payload_json TEXT NOT NULL, recorded_at REAL NOT NULL,
    PRIMARY KEY (user_id, outing_id));

CREATE TABLE diary_reward_claim (
    user_id TEXT NOT NULL, diary_id TEXT NOT NULL, tier TEXT NOT NULL,
    claimed_at REAL NOT NULL, items_json TEXT NOT NULL,
    PRIMARY KEY (user_id, diary_id, tier));

CREATE TABLE diary_strike (
    user_id TEXT NOT NULL, task_id TEXT NOT NULL, evidence_ref TEXT NOT NULL,
    evidence_summary TEXT NOT NULL, struck_at REAL NOT NULL,
    PRIMARY KEY (user_id, task_id, evidence_ref));

CREATE TABLE diary_tier_notice (
    user_id TEXT NOT NULL,
    event_id TEXT NOT NULL CHECK (
        length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
        AND substr(event_id, 5) = lower(substr(event_id, 5))
        AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
    ),
    diary_id TEXT NOT NULL,
    tier TEXT NOT NULL CHECK (tier IN ('easy', 'medium', 'hard', 'elite')),
    diary_complete INTEGER NOT NULL CHECK (diary_complete IN (0, 1)),
    finalized_at DOUBLE NOT NULL CHECK (finalized_at BETWEEN -62135596800.0 AND 253402300799.999),
    presentation_json TEXT NOT NULL,
    PRIMARY KEY (user_id, diary_id, tier),
    UNIQUE (user_id, event_id)
);

CREATE TABLE diary_tier_push_baseline (
    user_id TEXT PRIMARY KEY NOT NULL,
    baselined_at DOUBLE NOT NULL CHECK (baselined_at BETWEEN -62135596800.0 AND 253402300799.999)
);

CREATE TABLE diary_tier_push_delivery (
    user_id TEXT NOT NULL,
    delivery_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL,
    installation_id TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
    apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
    collapse_id TEXT NOT NULL CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
    state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at DOUBLE NOT NULL CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    due_at DOUBLE NOT NULL CHECK (due_at BETWEEN -62135596800.0 AND 253402300799.999),
    expires_at DOUBLE NOT NULL CHECK (
        expires_at BETWEEN -62135596800.0 AND 253402300799.999 AND expires_at >= created_at
    ),
    lease_id TEXT,
    lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN -62135596800.0 AND 253402300799.999),
    completed_at DOUBLE CHECK (completed_at BETWEEN -62135596800.0 AND 253402300799.999),
    provider_status INTEGER,
    failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
    failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256),
    silent_sent INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (user_id, event_id) REFERENCES diary_tier_notice (user_id, event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (event_id, installation_id, platform, registration_revision),
    CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
);

CREATE TABLE energy_history_adjustment (
    user_id TEXT NOT NULL, operation_key TEXT NOT NULL,
    operation_kind TEXT NOT NULL CHECK (operation_kind IN ('energyCheck', 'projection', 'award', 'decay')),
    occurred_at DOUBLE NOT NULL, projection_run_id INTEGER,
    source_kind TEXT NOT NULL, source_id TEXT NOT NULL, skill TEXT NOT NULL, component TEXT NOT NULL,
    amount DOUBLE NOT NULL CHECK (amount BETWEEN -1.7976931348623157e308 AND 1.7976931348623157e308),
    after_amount DOUBLE NOT NULL CHECK (after_amount BETWEEN -1.7976931348623157e308 AND 1.7976931348623157e308),
    revision INTEGER NOT NULL CHECK (revision > 0),
    PRIMARY KEY (user_id, operation_key, source_kind, source_id, skill, component),
    FOREIGN KEY (user_id, source_kind, source_id)
        REFERENCES energy_history_source(user_id, source_kind, source_id),
    FOREIGN KEY (user_id, projection_run_id) REFERENCES projection_run(user_id, id),
    CHECK (operation_kind NOT IN ('energyCheck', 'projection') OR projection_run_id IS NOT NULL),
    CHECK (operation_kind <> 'projection' OR operation_key = 'projection:' || projection_run_id)
);

CREATE TABLE energy_history_origin_amount (
    user_id TEXT NOT NULL, source_kind TEXT NOT NULL, source_id TEXT NOT NULL,
    skill TEXT NOT NULL, component TEXT NOT NULL,
    amount DOUBLE NOT NULL CHECK (amount BETWEEN -1.7976931348623157e308 AND 1.7976931348623157e308),
    PRIMARY KEY (user_id, source_kind, source_id, skill, component),
    FOREIGN KEY (user_id, source_kind, source_id)
        REFERENCES energy_history_source(user_id, source_kind, source_id)
);

CREATE TABLE energy_history_source (
    user_id TEXT NOT NULL, source_kind TEXT NOT NULL, source_id TEXT NOT NULL,
    schema_version INTEGER NOT NULL, captured_at DOUBLE NOT NULL, occurred_at DOUBLE NOT NULL,
    capture_reason TEXT NOT NULL CHECK (capture_reason IN ('initialScore', 'beforeEnergyCheck')),
    energy_workout_id TEXT, display_json TEXT NOT NULL,
    PRIMARY KEY (user_id, source_kind, source_id)
);

CREATE TABLE equipment_discovery (
    id TEXT PRIMARY KEY NOT NULL,
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    slot TEXT,
    item_json TEXT NOT NULL,
    rarity TEXT NOT NULL,
    acquired_at DOUBLE NOT NULL,
    finalized_at DOUBLE NOT NULL,
    seen_at DOUBLE,
    UNIQUE (user_id, workout_id, item_id)
);

CREATE TABLE equipment_discovery_action (
    user_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    discovery_id TEXT NOT NULL,
    choice TEXT NOT NULL,
    expected_slot_item_id TEXT,
    expected_equipment_state_token TEXT NOT NULL,
    applied_at DOUBLE NOT NULL,
    PRIMARY KEY (user_id, operation_id)
);

CREATE TABLE equipment_discovery_notice (
    user_id TEXT NOT NULL,
    event_id TEXT PRIMARY KEY NOT NULL CHECK (
        length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
        AND substr(event_id, 5) = lower(substr(event_id, 5))
        AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
    ),
    finalized_at DOUBLE NOT NULL CHECK (finalized_at BETWEEN -62135596800.0 AND 253402300799.999),
    presentation_json TEXT NOT NULL,
    FOREIGN KEY (user_id, event_id) REFERENCES equipment_discovery (user_id, id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (user_id, event_id)
);

CREATE TABLE equipment_discovery_push_delivery (
    user_id TEXT NOT NULL,
    delivery_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL,
    installation_id TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
    apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
    collapse_id TEXT NOT NULL CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
    state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at DOUBLE NOT NULL CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    due_at DOUBLE NOT NULL CHECK (due_at BETWEEN -62135596800.0 AND 253402300799.999),
    expires_at DOUBLE NOT NULL CHECK (
        expires_at BETWEEN -62135596800.0 AND 253402300799.999 AND expires_at >= created_at
    ),
    lease_id TEXT,
    lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN -62135596800.0 AND 253402300799.999),
    completed_at DOUBLE CHECK (completed_at BETWEEN -62135596800.0 AND 253402300799.999),
    provider_status INTEGER,
    failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
    failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256), silent_sent INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (user_id, event_id) REFERENCES equipment_discovery_notice (user_id, event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (event_id, installation_id, platform, registration_revision),
    CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
);

CREATE TABLE "equipment_drop" (
    user_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    slot TEXT NOT NULL,
    source_workout_id TEXT NOT NULL,
    base_workout_xp DOUBLE NOT NULL CHECK (base_workout_xp > 0),
    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
    acquired_at DOUBLE NOT NULL,
    equipped_at DOUBLE,
    discarded_at DOUBLE,
    PRIMARY KEY (user_id, source_workout_id, item_id),
    CHECK (discarded_at IS NULL OR equipped_at IS NULL),
    FOREIGN KEY (source_workout_id)
        REFERENCES workout_log (workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE equipment_pilot_roll (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    rules_version INTEGER NOT NULL,
    base_workout_xp DOUBLE NOT NULL,
    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
    chance DOUBLE NOT NULL CHECK (chance >= 0 AND chance <= 1),
    won INTEGER NOT NULL CHECK (won IN (0, 1)),
    acquired_at DOUBLE NOT NULL,
    finalized_at DOUBLE,
    PRIMARY KEY (user_id, workout_id, item_id)
);

CREATE TABLE event_receipt (
    user_id TEXT NOT NULL DEFAULT 'owner',
    event_id TEXT PRIMARY KEY NOT NULL
        REFERENCES game_event(event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    created_at DOUBLE NOT NULL
        CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    seen_at DOUBLE
        CHECK (seen_at BETWEEN -62135596800.0 AND 253402300799.999
            AND seen_at >= created_at)
);

CREATE TABLE exercise_template (
    id TEXT PRIMARY KEY NOT NULL,
    title TEXT,
    type TEXT,
    primary_muscle_group TEXT,
    secondary_muscle_groups TEXT,
    is_custom INTEGER CHECK (is_custom IS NULL OR is_custom IN (0, 1)),
    fetched_at DOUBLE NOT NULL
);

CREATE TABLE fight (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    species_id TEXT NOT NULL,
    seed TEXT NOT NULL CHECK (length(seed) = 16),
    rules_version INTEGER NOT NULL CHECK (rules_version >= 1),
    input_json TEXT NOT NULL,
    opened_at DOUBLE NOT NULL,
    submitted_at DOUBLE,
    choices_json TEXT,
    outcome TEXT CHECK (outcome IN ('won', 'knocked_out', 'fled')),
    fingerprint TEXT CHECK (fingerprint IS NULL OR length(fingerprint) = 16), abandoned_at DOUBLE, abandoned_reason TEXT,
    CHECK (
        (submitted_at IS NULL AND choices_json IS NULL
            AND outcome IS NULL AND fingerprint IS NULL)
        OR
        (submitted_at IS NOT NULL AND choices_json IS NOT NULL
            AND outcome IS NOT NULL AND fingerprint IS NOT NULL)
    )
);

CREATE TABLE fight_drop (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    fight_id INTEGER NOT NULL
        REFERENCES fight(id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    user_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity > 0)
);

CREATE TABLE "game_event" (
    user_id TEXT NOT NULL DEFAULT 'owner',
    event_id TEXT PRIMARY KEY NOT NULL
        CHECK (
            length(CAST(event_id AS BLOB)) = 36
            AND substr(event_id, 1, 4) = 'evt_'
            AND substr(event_id, 5) = lower(substr(event_id, 5))
            AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
        ),
    schema_version INTEGER NOT NULL CHECK (schema_version IN (1, 2)),
    source TEXT NOT NULL CHECK (source IN ('hevy', 'healthKit')),
    source_workout_id TEXT NOT NULL
        CHECK (length(CAST(source_workout_id AS BLOB)) BETWEEN 1 AND 256),
    workout_id TEXT NOT NULL
        REFERENCES workout_log(workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    workout_title TEXT NOT NULL
        CHECK (
            length(CAST(workout_title AS BLOB)) BETWEEN 1 AND 128
            AND instr(workout_title, char(0)) = 0 AND instr(workout_title, char(1)) = 0 AND instr(workout_title, char(2)) = 0 AND instr(workout_title, char(3)) = 0 AND instr(workout_title, char(4)) = 0 AND instr(workout_title, char(5)) = 0 AND instr(workout_title, char(6)) = 0 AND instr(workout_title, char(7)) = 0 AND instr(workout_title, char(8)) = 0 AND instr(workout_title, char(9)) = 0 AND instr(workout_title, char(10)) = 0 AND instr(workout_title, char(11)) = 0 AND instr(workout_title, char(12)) = 0 AND instr(workout_title, char(13)) = 0 AND instr(workout_title, char(14)) = 0 AND instr(workout_title, char(15)) = 0 AND instr(workout_title, char(16)) = 0 AND instr(workout_title, char(17)) = 0 AND instr(workout_title, char(18)) = 0 AND instr(workout_title, char(19)) = 0 AND instr(workout_title, char(20)) = 0 AND instr(workout_title, char(21)) = 0 AND instr(workout_title, char(22)) = 0 AND instr(workout_title, char(23)) = 0 AND instr(workout_title, char(24)) = 0 AND instr(workout_title, char(25)) = 0 AND instr(workout_title, char(26)) = 0 AND instr(workout_title, char(27)) = 0 AND instr(workout_title, char(28)) = 0 AND instr(workout_title, char(29)) = 0 AND instr(workout_title, char(30)) = 0 AND instr(workout_title, char(31)) = 0
        ),
    occurred_at DOUBLE NOT NULL
        CHECK (occurred_at BETWEEN -62135596800.0 AND 253402300799.999),
    created_at DOUBLE NOT NULL
        CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    state TEXT NOT NULL CHECK (state IN ('pending', 'terminal')),
    finalized_at DOUBLE
        CHECK (finalized_at BETWEEN -62135596800.0 AND 253402300799.999),
    energy_status TEXT
        CHECK (energy_status IN ('applied', 'neutralUnavailable')),
    energy_tier TEXT
        CHECK (energy_tier IN ('freshLegs', 'normal', 'lowEnergy', 'exhausted')),
    multiplier_numerator INTEGER,
    multiplier_denominator INTEGER,
    total_xp DOUBLE,
    total_level_before INTEGER,
    total_level_after INTEGER,
    UNIQUE (source, source_workout_id, schema_version),
    UNIQUE (user_id, event_id, schema_version),
    CHECK (
        (state = 'pending'
            AND finalized_at IS NULL
            AND energy_status IS NULL
            AND energy_tier IS NULL
            AND multiplier_numerator IS NULL
            AND multiplier_denominator IS NULL
            AND total_xp IS NULL
            AND total_level_before IS NULL
            AND total_level_after IS NULL)
        OR
        (state = 'terminal'
            AND finalized_at IS NOT NULL
            AND finalized_at >= occurred_at
            AND energy_status IS NOT NULL
            AND multiplier_numerator > 0
            AND multiplier_denominator > 0
            AND total_xp >= 0
            AND total_xp <= 9.223372036854775e18
            AND total_level_before BETWEEN 15 AND 1485
            AND total_level_after BETWEEN 15 AND 1485
            AND (schema_version = 2 OR total_level_after >= total_level_before)
            AND (
                (energy_status = 'neutralUnavailable'
                    AND energy_tier IS NULL
                    AND multiplier_numerator = 1
                    AND multiplier_denominator = 1)
                OR
                (energy_status = 'applied' AND (
                    (energy_tier = 'freshLegs'
                        AND multiplier_numerator = 11
                        AND multiplier_denominator = 10)
                    OR (energy_tier = 'normal'
                        AND multiplier_numerator = 1
                        AND multiplier_denominator = 1)
                    OR (energy_tier = 'lowEnergy'
                        AND multiplier_numerator = 3
                        AND multiplier_denominator = 4)
                    OR (energy_tier = 'exhausted'
                        AND multiplier_numerator = 1
                        AND multiplier_denominator = 4)
                ))
            ))
    )
);

CREATE TABLE "game_event_presentation" (
    user_id TEXT NOT NULL DEFAULT 'owner',
    event_id TEXT PRIMARY KEY NOT NULL
        REFERENCES game_event(event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    content_version INTEGER NOT NULL CHECK (content_version > 0),
    category TEXT NOT NULL CHECK (category IN ('workoutSummary', 'levelUp', 'rewardReady')),
    category_identifier TEXT NOT NULL CHECK (
        (category = 'workoutSummary'
            AND category_identifier = 'IRONROAD_WORKOUT_SUMMARY_V1')
        OR (category = 'levelUp'
            AND category_identifier = 'IRONROAD_LEVEL_UP_V1')
        OR (category = 'rewardReady'
            AND category_identifier = 'IRONROAD_REWARD_READY_V1')
    ),
    title TEXT NOT NULL CHECK (
        length(CAST(title AS BLOB)) BETWEEN 1 AND 128
        AND instr(title, char(0)) = 0 AND instr(title, char(1)) = 0 AND instr(title, char(2)) = 0 AND instr(title, char(3)) = 0 AND instr(title, char(4)) = 0 AND instr(title, char(5)) = 0 AND instr(title, char(6)) = 0 AND instr(title, char(7)) = 0 AND instr(title, char(8)) = 0 AND instr(title, char(9)) = 0 AND instr(title, char(10)) = 0 AND instr(title, char(11)) = 0 AND instr(title, char(12)) = 0 AND instr(title, char(13)) = 0 AND instr(title, char(14)) = 0 AND instr(title, char(15)) = 0 AND instr(title, char(16)) = 0 AND instr(title, char(17)) = 0 AND instr(title, char(18)) = 0 AND instr(title, char(19)) = 0 AND instr(title, char(20)) = 0 AND instr(title, char(21)) = 0 AND instr(title, char(22)) = 0 AND instr(title, char(23)) = 0 AND instr(title, char(24)) = 0 AND instr(title, char(25)) = 0 AND instr(title, char(26)) = 0 AND instr(title, char(27)) = 0 AND instr(title, char(28)) = 0 AND instr(title, char(29)) = 0 AND instr(title, char(30)) = 0 AND instr(title, char(31)) = 0
    ),
    body TEXT NOT NULL CHECK (
        length(CAST(body AS BLOB)) BETWEEN 1 AND 512
        AND instr(body, char(0)) = 0 AND instr(body, char(1)) = 0 AND instr(body, char(2)) = 0 AND instr(body, char(3)) = 0 AND instr(body, char(4)) = 0 AND instr(body, char(5)) = 0 AND instr(body, char(6)) = 0 AND instr(body, char(7)) = 0 AND instr(body, char(8)) = 0 AND instr(body, char(9)) = 0 AND instr(body, char(10)) = 0 AND instr(body, char(11)) = 0 AND instr(body, char(12)) = 0 AND instr(body, char(13)) = 0 AND instr(body, char(14)) = 0 AND instr(body, char(15)) = 0 AND instr(body, char(16)) = 0 AND instr(body, char(17)) = 0 AND instr(body, char(18)) = 0 AND instr(body, char(19)) = 0 AND instr(body, char(20)) = 0 AND instr(body, char(21)) = 0 AND instr(body, char(22)) = 0 AND instr(body, char(23)) = 0 AND instr(body, char(24)) = 0 AND instr(body, char(25)) = 0 AND instr(body, char(26)) = 0 AND instr(body, char(27)) = 0 AND instr(body, char(28)) = 0 AND instr(body, char(29)) = 0 AND instr(body, char(30)) = 0 AND instr(body, char(31)) = 0
    ),
    icon_token TEXT NOT NULL CHECK (icon_token IN ('adventureLog', 'skill.chest', 'skill.back', 'skill.shoulders', 'skill.biceps', 'skill.triceps', 'skill.forearms', 'skill.quads', 'skill.hamstrings', 'skill.glutes', 'skill.calves', 'skill.core', 'skill.endurance', 'skill.conditioning', 'skill.flexibility', 'skill.prayer')),
    action_identifier TEXT NOT NULL CHECK (
        (category = 'workoutSummary' AND action_identifier = 'VIEW_WORKOUT')
        OR (category = 'levelUp' AND action_identifier = 'VIEW_LEVELS')
        OR (category = 'rewardReady' AND action_identifier = 'OPEN_LOOT')
    ),
    action_title TEXT NOT NULL CHECK (
        length(CAST(action_title AS BLOB)) BETWEEN 1 AND 64
        AND instr(action_title, char(0)) = 0 AND instr(action_title, char(1)) = 0 AND instr(action_title, char(2)) = 0 AND instr(action_title, char(3)) = 0 AND instr(action_title, char(4)) = 0 AND instr(action_title, char(5)) = 0 AND instr(action_title, char(6)) = 0 AND instr(action_title, char(7)) = 0 AND instr(action_title, char(8)) = 0 AND instr(action_title, char(9)) = 0 AND instr(action_title, char(10)) = 0 AND instr(action_title, char(11)) = 0 AND instr(action_title, char(12)) = 0 AND instr(action_title, char(13)) = 0 AND instr(action_title, char(14)) = 0 AND instr(action_title, char(15)) = 0 AND instr(action_title, char(16)) = 0 AND instr(action_title, char(17)) = 0 AND instr(action_title, char(18)) = 0 AND instr(action_title, char(19)) = 0 AND instr(action_title, char(20)) = 0 AND instr(action_title, char(21)) = 0 AND instr(action_title, char(22)) = 0 AND instr(action_title, char(23)) = 0 AND instr(action_title, char(24)) = 0 AND instr(action_title, char(25)) = 0 AND instr(action_title, char(26)) = 0 AND instr(action_title, char(27)) = 0 AND instr(action_title, char(28)) = 0 AND instr(action_title, char(29)) = 0 AND instr(action_title, char(30)) = 0 AND instr(action_title, char(31)) = 0
    ),
    route TEXT NOT NULL CHECK (route = 'workout_outcome')
);

CREATE TABLE game_event_progression (
    user_id TEXT NOT NULL,
    event_id TEXT NOT NULL,
    schema_version INTEGER NOT NULL DEFAULT 2 CHECK (schema_version = 2),
    ordinal INTEGER NOT NULL CHECK (ordinal BETWEEN 0 AND 14),
    skill TEXT NOT NULL CHECK (skill IN ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms', 'quads', 'hamstrings', 'glutes', 'calves', 'core', 'endurance', 'conditioning', 'flexibility', 'prayer')),
    as_of DOUBLE NOT NULL CHECK (as_of BETWEEN -62135596800.0 AND 253402300799.999),
    total_xp_before DOUBLE NOT NULL CHECK (total_xp_before >= 0 AND total_xp_before < 9.223372036854775e18),
    total_xp_after DOUBLE NOT NULL CHECK (total_xp_after >= 0 AND total_xp_after < 9.223372036854775e18),
    level_before INTEGER NOT NULL CHECK (level_before BETWEEN 1 AND 99),
    level_after INTEGER NOT NULL CHECK (level_after BETWEEN 1 AND 99),
    PRIMARY KEY (event_id, skill),
    UNIQUE (event_id, ordinal),
    FOREIGN KEY (user_id, event_id, schema_version)
        REFERENCES game_event(user_id, event_id, schema_version)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE game_event_reward (
    user_id TEXT NOT NULL,
    event_id TEXT PRIMARY KEY NOT NULL,
    drop_id TEXT NOT NULL CHECK (length(CAST(drop_id AS BLOB)) BETWEEN 1 AND 256),
    clue_casket INTEGER NOT NULL CHECK (clue_casket IN (0, 1)),
    FOREIGN KEY (user_id, event_id) REFERENCES game_event (user_id, event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE "game_event_skill_award" (
    schema_version INTEGER NOT NULL DEFAULT 1 CHECK (schema_version IN (1, 2)),
    user_id TEXT NOT NULL DEFAULT 'owner',
    event_id TEXT NOT NULL
        REFERENCES game_event(event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ordinal INTEGER NOT NULL CHECK (ordinal BETWEEN 0 AND 14),
    skill TEXT NOT NULL CHECK (skill IN ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms', 'quads', 'hamstrings', 'glutes', 'calves', 'core', 'endurance', 'conditioning', 'flexibility', 'prayer')),
    xp_awarded DOUBLE NOT NULL
        CHECK (xp_awarded > 0 AND xp_awarded <= 9.223372036854775e18),
    total_xp_before DOUBLE NOT NULL
        CHECK (total_xp_before >= 0 AND total_xp_before <= 9.223372036854775e18),
    total_xp_after DOUBLE NOT NULL
        CHECK (total_xp_after >= 0 AND total_xp_after <= 9.223372036854775e18
            AND (schema_version = 2 OR total_xp_after >= total_xp_before)),
    level_before INTEGER NOT NULL CHECK (level_before BETWEEN 1 AND 99),
    level_after INTEGER NOT NULL
        CHECK (level_after BETWEEN 1 AND 99
            AND (schema_version = 2 OR level_after >= level_before)), muscle_memory_bonus_xp DOUBLE NOT NULL DEFAULT 0,
    PRIMARY KEY (event_id, skill),
    UNIQUE (event_id, ordinal),
    FOREIGN KEY (user_id, event_id, schema_version)
        REFERENCES game_event(user_id, event_id, schema_version)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);

CREATE TABLE ingest (
    workout_id TEXT PRIMARY KEY NOT NULL,
    state TEXT NOT NULL,
    since DOUBLE NOT NULL,
    error TEXT
, user_id TEXT NOT NULL DEFAULT 'owner');

CREATE TABLE journey_gather (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    region_id TEXT NOT NULL,
    leg INTEGER NOT NULL CHECK (leg >= 0),
    table_id TEXT NOT NULL CHECK (table_id <> ''),
    spend_ordinal INTEGER NOT NULL,
    items_json TEXT NOT NULL,
    occurred_at DOUBLE NOT NULL,
    UNIQUE (user_id, region_id, leg, spend_ordinal)
);

CREATE TABLE journey_node_event (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    region_id TEXT NOT NULL,
    leg INTEGER NOT NULL CHECK (leg >= 0),
    kind TEXT NOT NULL CHECK (kind IN ('rest', 'treasure', 'event', 'visit')),
    spend_ordinal INTEGER NOT NULL,
    item_id TEXT,
    quantity INTEGER CHECK (quantity IS NULL OR quantity > 0),
    clue_scroll_ref TEXT,
    occurred_at DOUBLE NOT NULL
);

CREATE TABLE journey_spend (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    ordinal INTEGER NOT NULL,
    region_id TEXT NOT NULL,
    from_leg INTEGER NOT NULL CHECK (from_leg >= 0),
    to_leg INTEGER NOT NULL,
    cost INTEGER NOT NULL CHECK (cost > 0),
    spent_at DOUBLE NOT NULL,
    UNIQUE (user_id, ordinal),
    CHECK (to_leg > from_leg)
);

CREATE TABLE kinetics_forge (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    current_units INTEGER NOT NULL CHECK (current_units >= 0),
    eligible_units INTEGER NOT NULL CHECK (eligible_units >= 0),
    forged INTEGER NOT NULL CHECK (forged >= 0),
    remainder_before INTEGER NOT NULL CHECK (remainder_before >= 0 AND remainder_before < 4000000),
    remainder_after INTEGER NOT NULL CHECK (remainder_after >= 0 AND remainder_after < 4000000),
    balance_after INTEGER NOT NULL CHECK (balance_after >= forged),
    PRIMARY KEY (user_id, workout_id)
);

CREATE TABLE kinetics_policy (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    enabled_at REAL NOT NULL
);

CREATE TABLE lamp_spend (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    request_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    skill TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    xp INTEGER NOT NULL CHECK (xp >= 0),
    level_before INTEGER NOT NULL,
    level_after INTEGER NOT NULL CHECK (level_after >= level_before),
    occurred_at DOUBLE NOT NULL,
    UNIQUE (user_id, request_id)
);

CREATE TABLE level_up_push_delivery (
    user_id TEXT NOT NULL,
    delivery_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL,
    notification_id TEXT NOT NULL,
    installation_id TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
    apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
    collapse_id TEXT NOT NULL CHECK (collapse_id = notification_id),
    state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at DOUBLE NOT NULL CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    due_at DOUBLE NOT NULL CHECK (due_at BETWEEN -62135596800.0 AND 253402300799.999),
    expires_at DOUBLE NOT NULL CHECK (expires_at BETWEEN -62135596800.0 AND 253402300799.999 AND expires_at >= created_at),
    lease_id TEXT,
    lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN -62135596800.0 AND 253402300799.999),
    completed_at DOUBLE CHECK (completed_at BETWEEN -62135596800.0 AND 253402300799.999),
    provider_status INTEGER,
    failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
    failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256), silent_sent INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (user_id, event_id, notification_id)
        REFERENCES workout_level_up_notice (user_id, event_id, notification_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (user_id, installation_id, platform)
        REFERENCES device_push_registration (user_id, installation_id, platform)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (notification_id, installation_id, platform, registration_revision),
    CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
);

CREATE TABLE lift_history_exercise (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    exercise_index INTEGER NOT NULL CHECK (exercise_index >= 0),
    title TEXT NOT NULL,
    template_id TEXT,
    PRIMARY KEY (user_id, workout_id, exercise_index),
    FOREIGN KEY (user_id, workout_id)
        REFERENCES lift_history_workout (user_id, workout_id) ON DELETE CASCADE
);

CREATE TABLE lift_history_import (
    user_id TEXT PRIMARY KEY NOT NULL,
    next_page INTEGER NOT NULL DEFAULT 1 CHECK (next_page >= 1),
    page_count INTEGER CHECK (page_count IS NULL OR page_count >= 0),
    started_at DOUBLE,
    completed_at DOUBLE,
    last_attempt_at DOUBLE,
    failure_code TEXT
, scan_started_at DOUBLE, scan_completed_at DOUBLE, scans_completed INTEGER NOT NULL DEFAULT 0);

CREATE TABLE lift_history_set (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    exercise_index INTEGER NOT NULL,
    set_index INTEGER NOT NULL CHECK (set_index >= 0),
    set_type TEXT NOT NULL,
    weight_kg DOUBLE,
    repetitions DOUBLE,
    PRIMARY KEY (user_id, workout_id, exercise_index, set_index),
    FOREIGN KEY (user_id, workout_id, exercise_index)
        REFERENCES lift_history_exercise (user_id, workout_id, exercise_index) ON DELETE CASCADE
);

CREATE TABLE lift_history_workout (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    ended_at DOUBLE NOT NULL,
    imported_at DOUBLE NOT NULL,
    PRIMARY KEY (user_id, workout_id)
);

CREATE TABLE muscle_memory_event (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    skill TEXT NOT NULL CHECK (skill IN ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms', 'quads', 'hamstrings', 'glutes', 'calves', 'core', 'endurance', 'conditioning', 'flexibility', 'prayer')),
    xp_bonus DOUBLE NOT NULL CHECK (xp_bonus >= 0),
    occurred_at DOUBLE NOT NULL,
    UNIQUE (user_id, workout_id, skill)
);

CREATE TABLE notification_preference (
    user_id TEXT NOT NULL DEFAULT 'owner',
    singleton_id INTEGER NOT NULL CHECK (singleton_id = 1),
    schema_version INTEGER NOT NULL CHECK (schema_version = 1),
    workout_summaries INTEGER NOT NULL CHECK (workout_summaries IN (0, 1)),
    level_ups INTEGER NOT NULL CHECK (level_ups IN (0, 1)),
    loot_ready INTEGER NOT NULL CHECK (loot_ready IN (0, 1)),
    zero_xp_diagnostics INTEGER NOT NULL CHECK (zero_xp_diagnostics IN (0, 1)),
    decay_warnings INTEGER NOT NULL CHECK (decay_warnings IN (0, 1)),
    bonus_events INTEGER NOT NULL CHECK (bonus_events IN (0, 1)),
    revision INTEGER NOT NULL CHECK (revision >= 1),
    updated_at DOUBLE NOT NULL
        CHECK (updated_at BETWEEN -62135596800.0 AND 253402300799.999),
    PRIMARY KEY (user_id, singleton_id)
);

CREATE TABLE operator_item_grant (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    operation_id TEXT NOT NULL,
    granted_at DOUBLE NOT NULL
);

CREATE TABLE pile_item (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    fight_id INTEGER NOT NULL
        REFERENCES fight(id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    item_id TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    dropped_at DOUBLE NOT NULL,
    recovered_at DOUBLE
);

CREATE TABLE "projection_run" (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    reason TEXT NOT NULL CHECK (reason IN (
        'hevy_edit', 'hevy_delete', 'weigh_in', 'rescore', 'dev_replay',
        'hevy_import', 'energy_finalized', 'derived_award', 'decay_evaluation',
        'activity_revision', 'activity_settlement'
    )),
    from_workout_id TEXT,
    started_at DOUBLE NOT NULL,
    finished_at DOUBLE NOT NULL,
    workouts_replayed INTEGER NOT NULL,
    levels_changed_json TEXT NOT NULL
);

CREATE TABLE push_delivery (
    user_id TEXT NOT NULL DEFAULT 'owner',
    delivery_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL
        REFERENCES game_event(event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    installation_id TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
    apns_id TEXT NOT NULL UNIQUE CHECK (
        length(apns_id) = 36 AND apns_id = lower(apns_id)
    ),
    collapse_id TEXT NOT NULL
        CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
    state TEXT NOT NULL CHECK (state IN (
        'pending', 'leased', 'retry_wait', 'accepted',
        'dead_letter', 'cancelled'
    )),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at DOUBLE NOT NULL
        CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    due_at DOUBLE NOT NULL
        CHECK (due_at BETWEEN -62135596800.0 AND 253402300799.999),
    expires_at DOUBLE NOT NULL
        CHECK (expires_at BETWEEN -62135596800.0 AND 253402300799.999
            AND expires_at >= created_at),
    lease_id TEXT,
    lease_expires_at DOUBLE
        CHECK (lease_expires_at BETWEEN -62135596800.0 AND 253402300799.999),
    completed_at DOUBLE
        CHECK (completed_at BETWEEN -62135596800.0 AND 253402300799.999),
    provider_status INTEGER,
    failure_kind TEXT CHECK (failure_kind IN (
        'transient', 'rate_limited', 'invalid_token',
        'permanent', 'expired'
    )),
    failure_reason TEXT CHECK (
        failure_reason IS NULL
        OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256
    ), silent_sent INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (installation_id, platform)
        REFERENCES device_push_registration (installation_id, platform)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (
        event_id, installation_id, platform,
        registration_revision
    ),
    CHECK (
        (state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL)
    )
);

CREATE TABLE random_event (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    source_ref TEXT NOT NULL,
    arrived_at DOUBLE NOT NULL,
    payload_json TEXT NOT NULL,
    completed_at DOUBLE,
    completed_ref TEXT,
    claim_json TEXT,
    UNIQUE(user_id, source_ref)
);

CREATE TABLE random_event_arrival_notice (
    user_id TEXT NOT NULL,
    event_id TEXT PRIMARY KEY NOT NULL CHECK (
        length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
        AND substr(event_id, 5) = lower(substr(event_id, 5))
        AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
    ),
    random_event_id INTEGER NOT NULL UNIQUE REFERENCES random_event (id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    finalized_at DOUBLE NOT NULL CHECK (finalized_at BETWEEN -62135596800.0 AND 253402300799.999),
    presentation_json TEXT NOT NULL,
    UNIQUE (user_id, event_id)
);

CREATE TABLE random_event_capability (
    user_id TEXT PRIMARY KEY NOT NULL,
    enabled INTEGER NOT NULL CHECK(enabled IN (0, 1)),
    enabled_at DOUBLE NOT NULL
);

CREATE TABLE random_event_push_delivery (
    user_id TEXT NOT NULL,
    delivery_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL,
    installation_id TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
    apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
    collapse_id TEXT NOT NULL CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
    state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at DOUBLE NOT NULL CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    due_at DOUBLE NOT NULL CHECK (due_at BETWEEN -62135596800.0 AND 253402300799.999),
    expires_at DOUBLE NOT NULL CHECK (
        expires_at BETWEEN -62135596800.0 AND 253402300799.999 AND expires_at >= created_at
    ),
    lease_id TEXT,
    lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN -62135596800.0 AND 253402300799.999),
    completed_at DOUBLE CHECK (completed_at BETWEEN -62135596800.0 AND 253402300799.999),
    provider_status INTEGER,
    failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
    failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256), silent_sent INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (user_id, event_id) REFERENCES random_event_arrival_notice (user_id, event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (event_id, installation_id, platform, registration_revision),
    CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
);

CREATE TABLE random_event_reward (
    event_id INTEGER NOT NULL REFERENCES random_event(id),
    user_id TEXT NOT NULL,
    proof_award_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK(quantity > 0),
    granted_at DOUBLE NOT NULL,
    PRIMARY KEY(event_id, item_id)
);

CREATE TABLE reconciliation_cursor (
    user_id TEXT PRIMARY KEY NOT NULL,
    since DOUBLE NOT NULL,
    last_pass_at DOUBLE NOT NULL
);

CREATE TABLE recovery_energy_check (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    operation_key TEXT NOT NULL,
    evidence_sha256 TEXT NOT NULL CHECK (length(evidence_sha256) = 64),
    final_totals_json TEXT NOT NULL,
    source TEXT NOT NULL CHECK (source IN ('phoneAttestation', 'serverReestimate')),
    changed INTEGER NOT NULL CHECK (changed IN (0, 1)),
    from_status TEXT NOT NULL CHECK (from_status IN ('applied', 'neutralUnavailable')),
    from_tier TEXT CHECK (from_tier IN ('freshLegs', 'normal', 'lowEnergy', 'exhausted')),
    from_balance INTEGER CHECK (from_balance BETWEEN 0 AND 100),
    from_multiplier_numerator INTEGER NOT NULL CHECK (from_multiplier_numerator >= 0),
    from_multiplier_denominator INTEGER NOT NULL CHECK (from_multiplier_denominator > 0),
    to_tier TEXT NOT NULL CHECK (to_tier IN ('freshLegs', 'normal', 'lowEnergy', 'exhausted')),
    to_balance INTEGER NOT NULL CHECK (to_balance BETWEEN 0 AND 100),
    to_multiplier_numerator INTEGER NOT NULL CHECK (to_multiplier_numerator >= 0),
    to_multiplier_denominator INTEGER NOT NULL CHECK (to_multiplier_denominator > 0),
    snapshot_row INTEGER,
    debit_high_water INTEGER NOT NULL CHECK (debit_high_water >= 0),
    challenge TEXT,
    store_instance_id TEXT,
    ledger_revision INTEGER,
    workout_cursor INTEGER,
    computed_at DOUBLE,
    projection_run_id INTEGER,
    floor_award_id TEXT,
    checked_at DOUBLE NOT NULL,
    UNIQUE (user_id, operation_key),
    UNIQUE (user_id, floor_award_id),
    UNIQUE (user_id, projection_run_id),
    FOREIGN KEY (user_id, workout_id)
        REFERENCES recovery_energy_xp_outcome (user_id, workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (user_id, projection_run_id) REFERENCES projection_run (user_id, id),
    CHECK (source <> 'phoneAttestation' OR (challenge IS NOT NULL AND store_instance_id IS NOT NULL
        AND ledger_revision IS NOT NULL AND workout_cursor IS NOT NULL AND computed_at IS NOT NULL)),
    CHECK (source <> 'serverReestimate' OR snapshot_row IS NOT NULL),
    CHECK ((changed = 1 AND projection_run_id IS NOT NULL) OR
           (changed = 0 AND projection_run_id IS NULL AND floor_award_id IS NULL))
);

CREATE TABLE recovery_energy_snapshot (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    snapshot_id TEXT NOT NULL CHECK (length(snapshot_id) = 36 AND snapshot_id = lower(snapshot_id)),
    schema_version INTEGER NOT NULL CHECK (schema_version = 1),
    store_instance_id TEXT NOT NULL CHECK (length(CAST(store_instance_id AS BLOB)) BETWEEN 1 AND 256),
    ledger_revision INTEGER NOT NULL CHECK (ledger_revision >= 0),
    energy_rules_version INTEGER NOT NULL CHECK (energy_rules_version > 0),
    balance INTEGER NOT NULL CHECK (balance BETWEEN 0 AND 100),
    as_of DOUBLE NOT NULL,
    workout_cursor INTEGER NOT NULL CHECK (workout_cursor >= 0),
    passive_anchor DOUBLE NOT NULL,
    received_at DOUBLE NOT NULL,
    body_sha256 TEXT NOT NULL CHECK (length(body_sha256) = 64),
    UNIQUE (user_id, snapshot_id),
    CHECK (passive_anchor <= as_of)
);

CREATE TABLE recovery_energy_workout_debit (
    sequence INTEGER PRIMARY KEY AUTOINCREMENT,
    workout_id TEXT NOT NULL UNIQUE
        REFERENCES workout_log(workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    occurred_at DOUBLE NOT NULL,
    title TEXT NOT NULL,
    cost INTEGER NOT NULL CHECK (cost BETWEEN 0 AND 100),
    formula_version INTEGER NOT NULL CHECK (formula_version > 0)
, started_at DOUBLE, user_id TEXT NOT NULL DEFAULT 'owner');

CREATE TABLE "recovery_energy_xp_outcome" (
    workout_id TEXT PRIMARY KEY NOT NULL
        REFERENCES recovery_energy_workout_debit(workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    challenge TEXT NOT NULL UNIQUE,
    status TEXT NOT NULL
        CHECK (status IN (
            'pending', 'applied', 'neutralUnavailable'
        )),
    deadline_at DOUBLE NOT NULL,
    pre_workout_balance INTEGER
        CHECK (pre_workout_balance BETWEEN 0 AND 100),
    tier TEXT CHECK (tier IN (
        'freshLegs', 'normal', 'lowEnergy', 'exhausted'
    )),
    multiplier_numerator INTEGER NOT NULL
        CHECK (multiplier_numerator >= 0),
    multiplier_denominator INTEGER NOT NULL
        CHECK (multiplier_denominator > 0),
    formula_version INTEGER NOT NULL
        CHECK (formula_version > 0),
    energy_rules_version INTEGER,
    store_instance_id TEXT,
    ledger_revision INTEGER CHECK (ledger_revision >= 0),
    workout_cursor INTEGER CHECK (workout_cursor >= 0),
    computed_at DOUBLE,
    evidence_status TEXT CHECK (evidence_status IN (
        'complete', 'recoveryUnavailable'
    )),
    finalized_at DOUBLE, evidence_version INTEGER, issued_energy_rules_version INTEGER, user_id TEXT NOT NULL DEFAULT 'owner', event_schema_version INTEGER, finalization_policy TEXT NOT NULL DEFAULT 'energyEvidence', evidence_source TEXT, energy_snapshot_row INTEGER, estimate_debit_high_water INTEGER, check_closes_at DOUBLE, check_confirmed_at DOUBLE, scored_status TEXT, scored_tier TEXT, scored_balance INTEGER, scored_multiplier_numerator INTEGER, scored_multiplier_denominator INTEGER,
    CHECK (
        (status = 'pending'
            AND pre_workout_balance IS NULL
            AND tier IS NULL
            AND energy_rules_version IS NULL
            AND store_instance_id IS NULL
            AND ledger_revision IS NULL
            AND workout_cursor IS NULL
            AND computed_at IS NULL
            AND evidence_status IS NULL
            AND finalized_at IS NULL
            AND multiplier_numerator = 1
            AND multiplier_denominator = 1)
        OR
        (status = 'applied'
            AND pre_workout_balance IS NOT NULL
            AND tier IS NOT NULL
            AND energy_rules_version IS NOT NULL
            AND store_instance_id IS NOT NULL
            AND ledger_revision IS NOT NULL
            AND workout_cursor IS NOT NULL
            AND computed_at IS NOT NULL
            AND evidence_status = 'complete'
            AND finalized_at IS NOT NULL)
        OR
        (status = 'neutralUnavailable'
            AND pre_workout_balance IS NULL
            AND tier IS NULL
            AND evidence_status = 'recoveryUnavailable'
            AND finalized_at IS NOT NULL
            AND multiplier_numerator = 1
            AND multiplier_denominator = 1
            AND (
                (energy_rules_version IS NULL
                    AND store_instance_id IS NULL
                    AND ledger_revision IS NULL
                    AND workout_cursor IS NULL
                    AND computed_at IS NULL)
                OR
                (energy_rules_version IS NOT NULL
                    AND store_instance_id IS NOT NULL
                    AND ledger_revision IS NOT NULL
                    AND workout_cursor IS NOT NULL
                    AND computed_at IS NOT NULL)
            ))
    )
);

CREATE TABLE "rolling_best" (
    user_id TEXT NOT NULL,
    exercise_id TEXT NOT NULL,
    peak DOUBLE NOT NULL,
    reference_value DOUBLE NOT NULL,
    last_observation DOUBLE NOT NULL,
    PRIMARY KEY (user_id, exercise_id)
);

CREATE TABLE scoring_rescore_operation (
    user_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    target_scoring_version INTEGER NOT NULL,
    projection_run_id INTEGER NOT NULL,
    PRIMARY KEY (user_id, operation_id)
);

CREATE TABLE session_drop (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
    occurred_at DOUBLE NOT NULL,
    opened_at DOUBLE,
    UNIQUE (user_id, workout_id, item_id),
    FOREIGN KEY (workout_id) REFERENCES workout_log (workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE session_drop_roll (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    entry_index INTEGER NOT NULL,
    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
    PRIMARY KEY (user_id, workout_id, entry_index)
);

CREATE TABLE shop_transaction (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    transaction_id TEXT NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('sell', 'buy')),
    item_id TEXT NOT NULL,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    coins INTEGER NOT NULL CHECK (coins > 0),
    day INTEGER NOT NULL,
    occurred_at DOUBLE NOT NULL,
    UNIQUE (user_id, transaction_id)
);

CREATE TABLE skill_decay_event (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    skill TEXT NOT NULL CHECK (skill IN ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms', 'quads', 'hamstrings', 'glutes', 'calves', 'core', 'endurance', 'conditioning', 'flexibility', 'prayer')),
    evaluated_day TEXT NOT NULL,
    xp_removed DOUBLE NOT NULL CHECK (xp_removed >= 0),
    occurred_at DOUBLE NOT NULL,
    UNIQUE (user_id, skill, evaluated_day)
);

CREATE TABLE skill_pet (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    skill TEXT NOT NULL CHECK (skill IN ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms', 'quads', 'hamstrings', 'glutes', 'calves', 'core', 'endurance', 'conditioning', 'flexibility', 'prayer')),
    source_workout_id TEXT NOT NULL,
    peak_earned_xp_before DOUBLE NOT NULL CHECK (peak_earned_xp_before >= 0),
    peak_earned_xp_after DOUBLE NOT NULL CHECK (peak_earned_xp_after > peak_earned_xp_before),
    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
    acquired_at DOUBLE NOT NULL,
    UNIQUE (user_id, skill),
    FOREIGN KEY (source_workout_id) REFERENCES workout_log (workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE workout_base_award (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    base_xp_before_p DOUBLE,
    unmodified_base_xp DOUBLE,
    PRIMARY KEY (user_id, workout_id)
);

CREATE TABLE workout_exercise (
    workout_id TEXT NOT NULL,
    exercise_index INTEGER NOT NULL CHECK (exercise_index >= 0),
    title TEXT NOT NULL,
    template_id TEXT, user_id TEXT NOT NULL DEFAULT 'owner',
    PRIMARY KEY (workout_id, exercise_index),
    FOREIGN KEY (workout_id) REFERENCES workout_log (workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE workout_exercise_attribution (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    exercise_index INTEGER NOT NULL,
    skill TEXT NOT NULL,
    share DOUBLE NOT NULL,
    PRIMARY KEY (user_id, workout_id, exercise_index, skill),
    FOREIGN KEY (workout_id, exercise_index)
        REFERENCES workout_exercise (workout_id, exercise_index)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE workout_import_queue (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    ended_at DOUBLE NOT NULL,
    discovered_at DOUBLE NOT NULL,
    submitted_at DOUBLE,
    PRIMARY KEY (user_id, workout_id),
    FOREIGN KEY (user_id) REFERENCES workout_import_state (user_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE workout_import_state (
    user_id TEXT PRIMARY KEY NOT NULL,
    connected_at DOUBLE NOT NULL,
    bootstrap_completed_at DOUBLE,
    bootstrap_workout_id TEXT,
    candidate_workout_id TEXT,
    candidate_ended_at DOUBLE,
    next_page INTEGER NOT NULL DEFAULT 1 CHECK (next_page >= 1),
    scan_fingerprint TEXT,
    previous_bootstrap_fingerprint TEXT,
    bootstrap_ready INTEGER NOT NULL DEFAULT 0 CHECK (bootstrap_ready IN (0, 1)),
    last_source_contact_at DOUBLE,
    last_completed_source_check_at DOUBLE,
    failure_code TEXT
);

CREATE TABLE "workout_level_up_notice" (
    user_id TEXT NOT NULL,
    notification_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(notification_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL,
    skill TEXT NOT NULL CHECK (skill IN ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms', 'quads', 'hamstrings', 'glutes', 'calves', 'core', 'endurance', 'conditioning', 'flexibility', 'prayer', 'fitness')),
    final_level INTEGER NOT NULL CHECK (typeof(final_level) = 'integer' AND final_level BETWEEN 1 AND 99),
    content_version INTEGER NOT NULL CHECK (content_version >= 1),
    presentation_json TEXT NOT NULL,
    UNIQUE (user_id, event_id, skill),
    UNIQUE (user_id, event_id, notification_id),
    FOREIGN KEY (user_id, event_id) REFERENCES game_event (user_id, event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    CHECK (notification_id = event_id || '.level.' || skill)
);

CREATE TABLE workout_log (
    workout_id TEXT PRIMARY KEY NOT NULL,
    kind TEXT NOT NULL DEFAULT 'earned' CHECK (kind = 'earned'),
    title TEXT NOT NULL,
    started_at DOUBLE,
    ended_at DOUBLE NOT NULL, user_id TEXT NOT NULL DEFAULT 'owner', scoring_version INTEGER NOT NULL DEFAULT 1, deleted_at DOUBLE,
    FOREIGN KEY (workout_id, kind)
        REFERENCES xp_award (workout_id, kind)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE workout_revision (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('edited', 'deleted', 'unscored')),
    hevy_updated_at DOUBLE,
    scored_at DOUBLE,
    observed_at DOUBLE NOT NULL
);

CREATE TABLE workout_revision_application (
    user_id TEXT NOT NULL,
    cause_key TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    applied_at DOUBLE NOT NULL,
    projection_run_id INTEGER,
    input_before_json TEXT,
    PRIMARY KEY (user_id, cause_key)
);

CREATE TABLE workout_scoring_input (
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    input_json TEXT NOT NULL,
    source_revision INTEGER NOT NULL DEFAULT 1 CHECK (source_revision >= 1),
    PRIMARY KEY (user_id, workout_id)
);

CREATE TABLE workout_set (
    workout_id TEXT NOT NULL,
    exercise_index INTEGER NOT NULL,
    set_index INTEGER NOT NULL CHECK (set_index >= 0),
    set_type TEXT NOT NULL,
    weight_kg DOUBLE,
    repetitions DOUBLE,
    distance_metres DOUBLE,
    duration_seconds DOUBLE,
    rpe DOUBLE,
    is_scored INTEGER NOT NULL CHECK (is_scored IN (0, 1)),
    message TEXT, user_id TEXT NOT NULL DEFAULT 'owner',
    PRIMARY KEY (workout_id, exercise_index, set_index),
    FOREIGN KEY (workout_id, exercise_index)
        REFERENCES workout_exercise (workout_id, exercise_index)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE workout_set_xp (
    workout_id TEXT NOT NULL,
    exercise_index INTEGER NOT NULL,
    set_index INTEGER NOT NULL,
    skill TEXT NOT NULL,
    xp DOUBLE NOT NULL CHECK (xp >= 0), user_id TEXT NOT NULL DEFAULT 'owner',
    PRIMARY KEY (workout_id, exercise_index, set_index, skill),
    FOREIGN KEY (workout_id, exercise_index, set_index)
        REFERENCES workout_set (workout_id, exercise_index, set_index)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE xp_award (
    workout_id TEXT NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('earned', 'granted')),
    occurred_at DOUBLE NOT NULL, user_id TEXT NOT NULL DEFAULT 'owner',
    PRIMARY KEY (workout_id, kind)
);

CREATE TABLE xp_event (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    workout_id TEXT NOT NULL,
    skill TEXT NOT NULL,
    xp DOUBLE NOT NULL CHECK (xp >= 0),
    kind TEXT NOT NULL CHECK (kind IN ('earned', 'granted')),
    occurred_at DOUBLE NOT NULL, user_id TEXT NOT NULL DEFAULT 'owner',
    FOREIGN KEY (workout_id, kind)
        REFERENCES xp_award (workout_id, kind)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE xp_forecast_library (
    user_id TEXT PRIMARY KEY NOT NULL,
    connection TEXT NOT NULL,
    fetched_at DOUBLE NOT NULL,
    body_json TEXT NOT NULL
);

CREATE TABLE xp_forecast_nudge (
    user_id TEXT NOT NULL,
    event_id TEXT NOT NULL CHECK (
        length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
        AND substr(event_id, 5) = lower(substr(event_id, 5))
        AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
    ),
    kind TEXT NOT NULL CHECK (kind IN ('weekAhead', 'trainingDay', 'sessionSlipped', 'powerDay')),
    day TEXT NOT NULL CHECK (length(day) = 10),
    plan_id TEXT,
    finalized_at DOUBLE NOT NULL CHECK (finalized_at BETWEEN -62135596800.0 AND 253402300799.999),
    presentation_json TEXT NOT NULL,
    PRIMARY KEY (user_id, kind, day),
    UNIQUE (user_id, event_id)
);

CREATE TABLE xp_forecast_nudge_push_delivery (
    user_id TEXT NOT NULL,
    delivery_id TEXT PRIMARY KEY NOT NULL
        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
    event_id TEXT NOT NULL,
    installation_id TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
    apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
    collapse_id TEXT NOT NULL CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
    state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at DOUBLE NOT NULL CHECK (created_at BETWEEN -62135596800.0 AND 253402300799.999),
    due_at DOUBLE NOT NULL CHECK (due_at BETWEEN -62135596800.0 AND 253402300799.999),
    expires_at DOUBLE NOT NULL CHECK (
        expires_at BETWEEN -62135596800.0 AND 253402300799.999 AND expires_at >= created_at
    ),
    lease_id TEXT,
    lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN -62135596800.0 AND 253402300799.999),
    completed_at DOUBLE CHECK (completed_at BETWEEN -62135596800.0 AND 253402300799.999),
    provider_status INTEGER,
    failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
    failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256),
    silent_sent INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (user_id, event_id) REFERENCES xp_forecast_nudge (user_id, event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    UNIQUE (event_id, installation_id, platform, registration_revision),
    CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
);

CREATE TABLE xp_forecast_plan (
    user_id TEXT NOT NULL,
    plan_id TEXT NOT NULL,
    routine_id TEXT NOT NULL,
    planned_at DOUBLE NOT NULL,
    body_json TEXT NOT NULL,
    PRIMARY KEY (user_id, plan_id)
);