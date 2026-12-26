import Foundation
import GRDB
import IronroadCore

/// `account-usage`: what each player made the server do in one month, and what
/// they have stored now. It needs only the database.
///
/// Fly's bill is for the whole server, so the report shares a bill out by
/// processor time. That is a way of dividing it, not what one player adds: the
/// machine costs the same however little it does, until it is too small.
public struct AccountUsageReport: Sendable, Equatable {
    public enum ReadError: Error, Sendable, Equatable, CustomStringConvertible {
        case olderDatabase

        public var description: String {
            """
            This database was last used by an older server, which did not measure anything. Start this build of the server \
            on it, or on a copy, first.
            """
        }
    }

    struct Player: Sendable, Equatable {
        let user: String
        let label: String?
        let cpuSeconds: Double
        let requests: Int
        let jobs: Int
        let sentBytes: Int
        let storedBytes: Int
    }

    let month: String
    /// Days the server ran and counted something.
    let days: Int
    let players: [Player]
    let serverCPUSeconds: Double
    let runningSeconds: Double
    let databaseBytes: Int

    /// The month a date falls in, in UTC as Fly's bills are.
    public static func month(of date: Date) -> String { String(date.formatted(.iso8601).prefix(7)) }

    /// Only looks: it refuses a database that is not there, and never migrates one.
    public static func read(databasePath: String, month: String) throws -> AccountUsageReport {
        try IronroadDatabase.existing(path: databasePath, readOnly: true).writer.read { db in
            guard try db.tableExists("account_usage_day") else { throw ReadError.olderDatabase }
            let players = try Row.fetchAll(db, sql: """
                SELECT account.user_id, label, TOTAL(cpu_seconds) AS cpu, IFNULL(SUM(requests), 0) AS requests,
                       IFNULL(SUM(jobs), 0) AS jobs, IFNULL(SUM(sent_bytes), 0) AS sent
                FROM account LEFT JOIN account_usage_day AS used
                    ON used.user_id = account.user_id AND substr(day, 1, 7) = ?
                GROUP BY account.user_id ORDER BY cpu DESC, account.user_id
                """, arguments: [month]).map { row in
                Player(user: row["user_id"], label: row["label"], cpuSeconds: row["cpu"], requests: row["requests"],
                       jobs: row["jobs"], sentBytes: row["sent"], storedBytes: try storedBytes(of: row["user_id"], in: db))
            }
            let server = try Row.fetchOne(db, sql: """
                SELECT COUNT(*) AS days, TOTAL(cpu_seconds) AS cpu, TOTAL(running_seconds) AS running
                FROM server_usage_day WHERE substr(day, 1, 7) = ?
                """, arguments: [month])!
            let pages = try Int.fetchOne(db, sql: "PRAGMA page_count") ?? 0
            let pageSize = try Int.fetchOne(db, sql: "PRAGMA page_size") ?? 0
            return AccountUsageReport(month: month, days: server["days"], players: players, serverCPUSeconds: server["cpu"],
                                      runningSeconds: server["running"], databaseBytes: pages * pageSize)
        }
    }

    /// The size of what the account's rows say. The file is bigger, because
    /// SQLite keeps indexes and spare room as well.
    private static func storedBytes(of user: String, in db: Database) throws -> Int {
        try AccountTableManifest.accountTables.reduce(0) { total, table in
            guard try db.tableExists(table) else { return total }
            let sizes = try db.columns(in: table)
                .map { "IFNULL(LENGTH(CAST(\($0.name.quotedDatabaseIdentifier) AS BLOB)), 0)" }.joined(separator: " + ")
            return total + (try Int.fetchOne(
                db, sql: "SELECT SUM(\(sizes)) FROM \(table.quotedDatabaseIdentifier) WHERE user_id = ?", arguments: [user]) ?? 0)
        }
    }

    /// - Parameter bill: What the hosting cost that month, in any currency.
    public func text(bill: Double? = nil) -> String {
        guard days > 0 else { return "Nothing was measured in \(month)." }
        let playersCPU = players.reduce(0) { $0 + $1.cpuSeconds }
        func share(_ player: Player) -> Double { playersCPU > 0 ? player.cpuSeconds / playersCPU : 0 }

        var rows = [["Player", "Processor", "Share", "Requests", "Jobs", "Sent", "Stored now"]]
        if bill != nil { rows[0].append("Of the bill") }
        rows += players.map { player in
            var row = [
                player.label.map { "\($0) (\(player.user))" } ?? player.user, Self.time(player.cpuSeconds),
                Self.percent(share(player)), String(player.requests), String(player.jobs), Self.size(player.sentBytes),
                Self.size(player.storedBytes)
            ]
            if let bill { row.append(String(format: "%.2f", bill * share(player))) }
            return row
        }
        let widths = rows[0].indices.map { column in rows.map { $0[column].count }.max()! }
        let table = rows.map { row in
            row.indices.map { column in
                let gap = String(repeating: " ", count: widths[column] - row[column].count)
                return column == 0 ? row[column] + gap : gap + row[column]
            }.joined(separator: "  ")
        }.joined(separator: "\n")

        let busy = runningSeconds > 0 ? (playersCPU + serverCPUSeconds) / runningSeconds : 0
        return """
            \(month), measured on \(days) \(days == 1 ? "day" : "days")

            \(table)

            The server itself, for nobody in particular: \(Self.time(serverCPUSeconds)) of processor time.
            The server ran for \(Self.time(runningSeconds)) and used the processor for \(Self.percent(busy)) of it.
            The database file is \(Self.size(databaseBytes)).
            """
    }

    private static func time(_ seconds: Double) -> String {
        guard seconds >= 60 else { return String(format: "%.1fs", seconds) }
        let whole = Int(seconds.rounded())
        return whole >= 3600 ? "\(whole / 3600)h \(whole % 3600 / 60)m" : "\(whole / 60)m \(whole % 60)s"
    }

    private static func percent(_ part: Double) -> String { String(format: "%.1f%%", part * 100) }

    private static func size(_ bytes: Int) -> String {
        bytes >= 1_000_000 ? String(format: "%.1f MB", Double(bytes) / 1_000_000) : String(format: "%.1f kB", Double(bytes) / 1_000)
    }
}
