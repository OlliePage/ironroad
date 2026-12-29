import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// What each account has made the server do, one row a day.
public struct SQLiteUsageStore: UsageStore {
    let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    public func add(_ count: UsageCount, at date: Date) async throws {
        let day = String(date.formatted(.iso8601).prefix(10))
        try await database.writer.write { db in
            for (user, usage) in count.accounts {
                // An account can be erased while the server is still running,
                // and must not come back as a row here. One that is being
                // erased is left alone too: its last request was to ask for that.
                try db.execute(sql: """
                    INSERT INTO account_usage_day (user_id, day, cpu_seconds, requests, jobs, sent_bytes)
                    SELECT user_id, ?, ?, ?, ?, ? FROM account WHERE user_id = ? AND erase_requested_at IS NULL
                    ON CONFLICT (user_id, day) DO UPDATE SET
                        cpu_seconds = cpu_seconds + excluded.cpu_seconds, requests = requests + excluded.requests,
                        jobs = jobs + excluded.jobs, sent_bytes = sent_bytes + excluded.sent_bytes
                    """, arguments: [day, usage.cpuSeconds, usage.requests, usage.jobs, usage.sentBytes, user.rawValue])
            }
            try db.execute(sql: """
                INSERT INTO server_usage_day (day, cpu_seconds, running_seconds) VALUES (?, ?, ?)
                ON CONFLICT (day) DO UPDATE SET
                    cpu_seconds = cpu_seconds + excluded.cpu_seconds, running_seconds = running_seconds + excluded.running_seconds
                """, arguments: [day, count.serverCPUSeconds, count.runningSeconds])
        }
    }
}

func migrateAccountUsage(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE account_usage_day (
            user_id TEXT NOT NULL REFERENCES account(user_id) ON DELETE RESTRICT,
            day TEXT NOT NULL,
            cpu_seconds DOUBLE NOT NULL,
            requests INTEGER NOT NULL,
            jobs INTEGER NOT NULL,
            sent_bytes INTEGER NOT NULL,
            PRIMARY KEY (user_id, day)
        );
        CREATE TABLE server_usage_day (
            day TEXT NOT NULL PRIMARY KEY,
            cpu_seconds DOUBLE NOT NULL,
            running_seconds DOUBLE NOT NULL
        );
        """)
}
