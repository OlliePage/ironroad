import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `v67-xp-forecast-nudges`: one row per planner nudge decided, keyed by
/// kind and local day so a restart or a second tick never sends it twice,
/// and its per-device deliveries in the shared outbox shape.
func migrateXPForecastNudges(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    try db.execute(sql: """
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
            finalized_at DOUBLE NOT NULL CHECK (finalized_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            presentation_json TEXT NOT NULL,
            PRIMARY KEY (user_id, kind, day),
            UNIQUE (user_id, event_id)
        )
        """)
    try db.execute(sql: """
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
            silent_sent INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY (user_id, event_id) REFERENCES xp_forecast_nudge (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            UNIQUE (event_id, installation_id, platform, registration_revision),
            CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
                OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
        )
        """)
    try db.execute(sql: """
        CREATE INDEX idx_xp_forecast_nudge_push_delivery_due
        ON xp_forecast_nudge_push_delivery (state, due_at, expires_at)
        """)
}

/// Records planner nudges and queues their pushes. With push off (or
/// delivery creation off) the nudge is still recorded, so turning push on
/// later never sends a backlog of old nudges.
public struct SQLiteXPForecastNudgeStore: XPForecastNudgeStore {
    private let database: IronroadDatabase
    private let pushEnabled: Bool
    private let makeEventID: @Sendable () -> String

    public init(database: IronroadDatabase, pushEnabled: Bool,
                makeEventID: @escaping @Sendable () -> String = {
                    "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                }) {
        self.database = database
        self.pushEnabled = pushEnabled
        self.makeEventID = makeEventID
    }

    public func hasRecorded(kind: XPForecastNudgeKind, day: String, for user: UserID) async throws -> Bool {
        try await database.writer.read { db in
            try Row.fetchOne(db, sql: """
                SELECT 1 FROM xp_forecast_nudge WHERE user_id = ? AND kind = ? AND day = ?
                """, arguments: [user.rawValue, kind.rawValue, day]) != nil
        }
    }

    public func record(_ nudge: XPForecastNudge, at date: Date, expiresAt: Date, for user: UserID) async throws -> Bool {
        let presentation = try WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .planNudge, categoryIdentifier: .planNudge,
            title: nudge.title, body: nudge.body, iconToken: nudge.leadSkill.map { .skill($0) } ?? .adventureLog,
            actionIdentifier: .viewPlan, actionTitle: "View plan", route: .planNudge).validated()
        let presentationJSON = String(decoding: try APIJSONCoding.encode(presentation), as: UTF8.self)
        let eventID = makeEventID()
        let pushEnabled = pushEnabled
        return try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_forecast_nudge (user_id, event_id, kind, day, plan_id, finalized_at, presentation_json)
                VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT (user_id, kind, day) DO NOTHING
                """, arguments: [user.rawValue, eventID, nudge.kind.rawValue, nudge.day, nudge.planID,
                    date.timeIntervalSince1970, presentationJSON])
            guard db.changesCount == 1 else { return false }
            guard pushEnabled, expiresAt > date else { return true }
            // Planner nudges ride the level-ups switch: they are about
            // levels to come, and a seventh switch would break every phone
            // already sending the exact six-key preference set.
            let enabled = try Bool.fetchOne(db,
                sql: "SELECT level_ups FROM notification_preference WHERE user_id = ? AND singleton_id = 1",
                arguments: [user.rawValue]) ?? NotificationPreferenceSet.defaults.levelUps
            guard enabled else { return true }
            let registrations = try Row.fetchAll(db, sql: """
                SELECT installation_id, platform, revision FROM device_push_registration
                WHERE user_id = ? AND enabled = 1 ORDER BY installation_id, platform
                """, arguments: [user.rawValue])
            for registration in registrations {
                try db.execute(sql: """
                    INSERT INTO xp_forecast_nudge_push_delivery
                        (user_id, delivery_id, event_id, installation_id, platform, registration_revision,
                         apns_id, collapse_id, state, created_at, due_at, expires_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?)
                    """, arguments: [user.rawValue, UUID().uuidString.lowercased(), eventID,
                        registration["installation_id"] as String, registration["platform"] as String,
                        registration["revision"] as Int, UUID().uuidString.lowercased(), eventID,
                        date.timeIntervalSince1970, date.timeIntervalSince1970, expiresAt.timeIntervalSince1970])
            }
            return true
        }
    }
}

/// Reads back a nudge's frozen presentation and the `"plan_nudge"` payload
/// the phone opens the right screen from.
func readStoredXPForecastNudge(eventID: String, for user: UserID, from db: Database) throws
    -> (presentation: WorkoutOutcomePresentationPayload, payload: XPForecastNudgePushPayload)? {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT kind, day, plan_id, presentation_json FROM xp_forecast_nudge WHERE user_id = ? AND event_id = ?
        """, arguments: [user.rawValue, eventID]) else { return nil }
    guard let kind = XPForecastNudgeKind(rawValue: row["kind"]) else { throw WorkoutOutcomeStoreError.corruption }
    let json: String = row["presentation_json"]
    do {
        let presentation = try APIJSONCoding.decode(WorkoutOutcomePresentationPayload.self, from: Data(json.utf8)).validated()
        return (presentation, XPForecastNudgePushPayload(nudge: kind, day: row["day"], planID: row["plan_id"]))
    } catch { throw WorkoutOutcomeStoreError.corruption }
}
