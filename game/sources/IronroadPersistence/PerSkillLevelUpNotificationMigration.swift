import GRDB
import IronroadCore

/// Additive fanout. Existing pending, leased and accepted aggregate deliveries
/// keep their original identity and copy; migration creates no new alerts.
func migratePerSkillLevelUpNotifications(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    try db.execute(sql: "CREATE UNIQUE INDEX idx_game_event_user_identity ON game_event (user_id, event_id)")
    try db.execute(sql: "CREATE UNIQUE INDEX idx_device_push_user_identity ON device_push_registration (user_id, installation_id, platform)")
    try db.execute(sql: """
        CREATE TABLE workout_level_up_notice (
            user_id TEXT NOT NULL,
            notification_id TEXT PRIMARY KEY NOT NULL
                CHECK (length(CAST(notification_id AS BLOB)) BETWEEN 1 AND 64),
            event_id TEXT NOT NULL,
            skill TEXT NOT NULL CHECK (skill IN (\(skills))),
            final_level INTEGER NOT NULL CHECK (typeof(final_level) = 'integer' AND final_level BETWEEN 1 AND 99),
            content_version INTEGER NOT NULL CHECK (content_version >= 1),
            presentation_json TEXT NOT NULL,
            UNIQUE (user_id, event_id, skill),
            UNIQUE (user_id, event_id, notification_id),
            FOREIGN KEY (user_id, event_id) REFERENCES game_event (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            CHECK (notification_id = event_id || '.level.' || skill)
        )
        """)
    try db.execute(sql: """
        CREATE TRIGGER prevent_pending_workout_level_up_notice_insert
        BEFORE INSERT ON workout_level_up_notice
        WHEN NOT EXISTS (SELECT 1 FROM game_event
            WHERE user_id = NEW.user_id AND event_id = NEW.event_id AND state = 'terminal')
        BEGIN SELECT RAISE(ABORT, 'level-up notice requires terminal outcome'); END
        """)
    try db.execute(sql: """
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
            created_at DOUBLE NOT NULL CHECK (created_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            due_at DOUBLE NOT NULL CHECK (due_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            expires_at DOUBLE NOT NULL CHECK (expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound) AND expires_at >= created_at),
            lease_id TEXT,
            lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            completed_at DOUBLE CHECK (completed_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            provider_status INTEGER,
            failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
            failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256),
            FOREIGN KEY (user_id, event_id, notification_id)
                REFERENCES workout_level_up_notice (user_id, event_id, notification_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            FOREIGN KEY (user_id, installation_id, platform)
                REFERENCES device_push_registration (user_id, installation_id, platform)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            UNIQUE (notification_id, installation_id, platform, registration_revision),
            CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
                OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
        )
        """)
    try db.execute(sql: "CREATE INDEX idx_level_up_push_delivery_due ON level_up_push_delivery (state, due_at, expires_at)")
}
