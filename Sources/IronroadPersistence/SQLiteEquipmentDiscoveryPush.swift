import Foundation
import GRDB
import IronroadCore
import IronroadServer

func migrateEquipmentDiscoveryPush(in db: Database) throws {
    try db.execute(sql: "CREATE UNIQUE INDEX idx_equipment_discovery_owner_id ON equipment_discovery (user_id, id)")
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    try db.execute(sql: """
        CREATE TABLE equipment_discovery_notice (
            user_id TEXT NOT NULL,
            event_id TEXT PRIMARY KEY NOT NULL CHECK (
                length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
                AND substr(event_id, 5) = lower(substr(event_id, 5))
                AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
            ),
            finalized_at DOUBLE NOT NULL CHECK (finalized_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            presentation_json TEXT NOT NULL,
            FOREIGN KEY (user_id, event_id) REFERENCES equipment_discovery (user_id, id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            UNIQUE (user_id, event_id)
        )
        """)
    try db.execute(sql: """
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
            FOREIGN KEY (user_id, event_id) REFERENCES equipment_discovery_notice (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            UNIQUE (event_id, installation_id, platform, registration_revision),
            CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
                OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
        )
        """)
    try db.execute(sql: "CREATE INDEX idx_equipment_discovery_push_delivery_due ON equipment_discovery_push_delivery (state, due_at, expires_at)")
}

/// Frozen notification copy and delivery identities belong to the terminal
/// grant transaction. Neither read/animation nor a retry queues another push.
func queueEquipmentDiscoveryPush(_ discoveries: [EquipmentDiscoveryPayload],
                                 deliveryCreationEnabled: Bool, in db: Database, for user: UserID) throws {
    let preference = try Bool.fetchOne(db,
        sql: "SELECT loot_ready FROM notification_preference WHERE user_id = ? AND singleton_id = 1",
        arguments: [user.rawValue]) ?? NotificationPreferenceSet.defaults.lootReady
    for discovery in discoveries {
        let presentation = try WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .equipmentFound, categoryIdentifier: .equipmentFound,
            title: "Item found", body: discovery.item.name + " is in your inventory.",
            iconToken: .adventureLog, actionIdentifier: .viewEquipment,
            actionTitle: "View item", route: .workoutOutcome).validated()
        try db.execute(sql: """
            INSERT INTO equipment_discovery_notice (user_id, event_id, finalized_at, presentation_json)
            VALUES (?, ?, ?, ?) ON CONFLICT (event_id) DO NOTHING
            """, arguments: [user.rawValue, discovery.id, discovery.finalizedAt.timeIntervalSince1970,
                String(decoding: try APIJSONCoding.encode(presentation), as: UTF8.self)])
        guard db.changesCount == 1, deliveryCreationEnabled, preference else { continue }
        let registrations = try Row.fetchAll(db, sql: """
            SELECT installation_id, platform, revision FROM device_push_registration
            WHERE user_id = ? AND enabled = 1 ORDER BY installation_id, platform
            """, arguments: [user.rawValue])
        for registration in registrations {
            try db.execute(sql: """
                INSERT INTO equipment_discovery_push_delivery
                    (user_id, delivery_id, event_id, installation_id, platform, registration_revision,
                     apns_id, collapse_id, state, created_at, due_at, expires_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?)
                """, arguments: [user.rawValue, UUID().uuidString.lowercased(), discovery.id,
                    registration["installation_id"] as String, registration["platform"] as String,
                    registration["revision"] as Int, UUID().uuidString.lowercased(), discovery.id,
                    discovery.finalizedAt.timeIntervalSince1970, discovery.finalizedAt.timeIntervalSince1970,
                    discovery.finalizedAt.addingTimeInterval(86_400).timeIntervalSince1970])
        }
    }
}

func readStoredEquipmentDiscoveryPresentation(eventID: String, for user: UserID,
                                             from db: Database) throws -> WorkoutOutcomePresentationPayload? {
    guard let json = try String.fetchOne(db, sql: """
        SELECT presentation_json FROM equipment_discovery_notice WHERE user_id = ? AND event_id = ?
        """, arguments: [user.rawValue, eventID]) else { return nil }
    do {
        return try APIJSONCoding.decode(WorkoutOutcomePresentationPayload.self, from: Data(json.utf8)).validated()
    } catch { throw WorkoutOutcomeStoreError.corruption }
}
