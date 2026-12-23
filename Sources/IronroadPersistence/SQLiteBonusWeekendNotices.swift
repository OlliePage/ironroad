import Foundation
import GRDB
import IronroadCore
import IronroadServer

func migrateBonusWeekendNotices(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    try db.execute(sql: """
        CREATE TABLE bonus_weekend_notice (user_id TEXT NOT NULL, starts_at DOUBLE NOT NULL,
            event_id TEXT NOT NULL, finalized_at DOUBLE NOT NULL, presentation_json TEXT NOT NULL,
            PRIMARY KEY(user_id, starts_at), UNIQUE(user_id, event_id))
        """)
    try db.execute(sql: """
        CREATE TABLE bonus_weekend_push_delivery (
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
            FOREIGN KEY (user_id, event_id) REFERENCES bonus_weekend_notice (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            UNIQUE (event_id, installation_id, platform, registration_revision),
            CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
                OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
        )
        """)
    try db.execute(sql: """
        CREATE INDEX idx_bonus_weekend_push_delivery_due
        ON bonus_weekend_push_delivery (state, due_at, expires_at)
        """)
}

extension SQLiteBonusWeekendStore {
    public func recordStart(at date: Date, for user: UserID) async throws {
        guard let weekend = try await live(at: date) else { return }
        let eventID = "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        try await database.writer.write { db in
            let end = weekend.endDescription(in: try readPhoneTimeZone(of: user, in: db))
            let presentation = try WorkoutOutcomePresentationPayload(contentVersion: 1,
                category: .bonusWeekend, categoryIdentifier: .bonusWeekend,
                title: "Bonus weekend is here", body: "Every workout earns half again until \(end).",
                iconToken: .adventureLog, actionIdentifier: .viewBonusWeekend, actionTitle: "View Home", route: .bonusWeekend).validated()
            let json = String(decoding: try APIJSONCoding.encode(presentation), as: UTF8.self)
            try db.execute(sql: """
                INSERT INTO bonus_weekend_notice(user_id, starts_at, event_id, finalized_at, presentation_json)
                VALUES (?, ?, ?, ?, ?) ON CONFLICT(user_id, starts_at) DO NOTHING
                """, arguments: [user.rawValue, weekend.startsAt.timeIntervalSince1970, eventID, date.timeIntervalSince1970, json])
            guard db.changesCount == 1, pushEnabled else { return }
            let enabled = try Bool.fetchOne(db, sql: "SELECT bonus_events FROM notification_preference WHERE user_id = ? AND singleton_id = 1",
                arguments: [user.rawValue]) ?? NotificationPreferenceSet.defaults.bonusEvents
            guard enabled else { return }
            for row in try Row.fetchAll(db, sql: "SELECT installation_id, platform, revision FROM device_push_registration WHERE user_id = ? AND enabled = 1 ORDER BY installation_id, platform", arguments: [user.rawValue]) {
                try db.execute(sql: """
                    INSERT INTO bonus_weekend_push_delivery(user_id, delivery_id, event_id, installation_id, platform,
                        registration_revision, apns_id, collapse_id, state, created_at, due_at, expires_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?)
                    """, arguments: [user.rawValue, UUID().uuidString.lowercased(), eventID,
                        row["installation_id"] as String, row["platform"] as String, row["revision"] as Int,
                        UUID().uuidString.lowercased(), eventID, date.timeIntervalSince1970, date.timeIntervalSince1970,
                        min(weekend.endsAt, date.addingTimeInterval(86400)).timeIntervalSince1970])
            }
        }
    }
}

/// Where the player's phone last said it was; London until one has.
private func readPhoneTimeZone(of user: UserID, in db: Database) throws -> TimeZone {
    try String.fetchOne(db, sql: """
        SELECT time_zone FROM device_push_registration WHERE user_id = ? AND platform = 'ios'
        ORDER BY enabled DESC, updated_at DESC LIMIT 1
        """, arguments: [user.rawValue]).flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Europe/London") ?? .gmt
}

func readStoredBonusWeekendNotice(eventID: String, for user: UserID, from db: Database) throws -> WorkoutOutcomePresentationPayload? {
    guard let json = try String.fetchOne(db, sql: "SELECT presentation_json FROM bonus_weekend_notice WHERE user_id = ? AND event_id = ?", arguments: [user.rawValue, eventID]) else { return nil }
    return try APIJSONCoding.decode(WorkoutOutcomePresentationPayload.self, from: Data(json.utf8))
}
