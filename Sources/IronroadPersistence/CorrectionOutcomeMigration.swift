import GRDB

/// Reserved v24 is registered after v34's projection_run rebuild. Corrections
/// own their parent and leased deliveries; existing workout FKs never move.
func migrateCorrectionOutcomes(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    try db.execute(sql: "CREATE UNIQUE INDEX idx_projection_run_user_id ON projection_run (user_id, id)")
    try db.execute(sql: """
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
            occurred_at DOUBLE NOT NULL CHECK (occurred_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            finalized_at DOUBLE NOT NULL CHECK (
                finalized_at BETWEEN \(dateLowerBound) AND \(dateUpperBound) AND finalized_at >= occurred_at
            ),
            skills_json TEXT NOT NULL,
            presentation_json TEXT NOT NULL,
            seen_at DOUBLE CHECK (seen_at BETWEEN \(dateLowerBound) AND \(dateUpperBound) AND seen_at >= finalized_at),
            UNIQUE (user_id, event_id),
            UNIQUE (user_id, cause_key),
            FOREIGN KEY (user_id, projection_run_id) REFERENCES projection_run (user_id, id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            CHECK (cause NOT IN ('hevy_edit', 'hevy_delete') OR source_workout_id IS NOT NULL)
        )
        """)
    try db.execute(sql: "CREATE INDEX idx_correction_event_unseen ON correction_event (user_id, seen_at, finalized_at, event_id)")
    try db.execute(sql: """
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
            created_at DOUBLE NOT NULL CHECK (created_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            due_at DOUBLE NOT NULL CHECK (due_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            expires_at DOUBLE NOT NULL CHECK (
                expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound) AND expires_at >= created_at
            ),
            lease_id TEXT,
            lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            completed_at DOUBLE CHECK (completed_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            provider_status INTEGER,
            failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
            failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256),
            FOREIGN KEY (user_id, event_id) REFERENCES correction_event (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            UNIQUE (event_id, installation_id, platform, registration_revision),
            CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
                OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
        )
        """)
    try db.execute(sql: "CREATE INDEX idx_correction_push_delivery_due ON correction_push_delivery (state, due_at, expires_at)")
}
