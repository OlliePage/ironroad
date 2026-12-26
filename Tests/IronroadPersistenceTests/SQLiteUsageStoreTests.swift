import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("The record of what each account uses")
struct SQLiteUsageStoreTests {
    private static let friend = AccountDataFixture.friend
    /// 23:30 on 31 December 2026, in UTC.
    private static let newYearsEve = Date(timeIntervalSince1970: 1_798_759_800)

    private func withStore(_ body: (IronroadDatabase, SQLiteUsageStore, String) async throws -> Void) async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("usage.sqlite").path
            let database = try IronroadDatabase(path: path)
            try await database.writer.write { db in
                try db.execute(sql: "DELETE FROM account")
                for (user, label) in [("owner", nil), ("friend", "Sam"), ("idle", nil)] as [(String, String?)] {
                    try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at, label) VALUES (?, ?, 1, ?)",
                                   arguments: [user, String(repeating: String(user.first!), count: 64), label])
                }
            }
            try await body(database, SQLiteUsageStore(database: database), path)
        }
    }

    @Test("Counts add up by account and by day, in UTC, and an account that has gone does not come back")
    func addsUp() async throws {
        try await withStore { database, store, _ in
            let count = UsageCount(accounts: [.owner: AccountUsage(cpuSeconds: 1.5, requests: 2, jobs: 1, sentBytes: 100),
                                              try UserID("erased"): AccountUsage(cpuSeconds: 9)],
                                   serverCPUSeconds: 0.5, runningSeconds: 300)
            try await store.add(count, at: Self.newYearsEve)
            try await store.add(count, at: Self.newYearsEve.addingTimeInterval(1_799))
            try await store.add(count, at: Self.newYearsEve.addingTimeInterval(1_800))
            let (players, server) = try await database.writer.read { db in
                (try Row.fetchAll(db, sql: "SELECT * FROM account_usage_day ORDER BY day").map(\.description),
                 try Row.fetchAll(db, sql: "SELECT * FROM server_usage_day ORDER BY day").map(\.description))
            }
            #expect(players == [
                #"[user_id:"owner" day:"2026-12-31" cpu_seconds:3.0 requests:4 jobs:2 sent_bytes:200]"#,
                #"[user_id:"owner" day:"2027-01-01" cpu_seconds:1.5 requests:2 jobs:1 sent_bytes:100]"#
            ])
            #expect(server == [
                #"[day:"2026-12-31" cpu_seconds:1.0 running_seconds:600.0]"#,
                #"[day:"2027-01-01" cpu_seconds:0.5 running_seconds:300.0]"#
            ])
        }
    }

    @Test("The month's report gives each player's use and share of a bill, and leaves other months out")
    func report() async throws {
        try await withStore { database, store, path in
            for (day, cpu) in [(0.0, 9_000.0), (86_400, 40), (2 * 86_400, 50)] {
                try await store.add(UsageCount(
                    accounts: [.owner: AccountUsage(cpuSeconds: cpu, requests: 1_000, jobs: 20, sentBytes: 1_500_000),
                               Self.friend: AccountUsage(cpuSeconds: 15, requests: 7, sentBytes: 400)],
                    serverCPUSeconds: 24, runningSeconds: 86_400), at: Self.newYearsEve.addingTimeInterval(day))
            }
            let report = try AccountUsageReport.read(databasePath: path, month: "2027-01")
            #expect(report.days == 2)
            #expect(report.players.map(\.user) == ["owner", "friend", "idle"])
            #expect(report.players[1].storedBytes > 0)
            let lines = report.text(bill: 4).split(separator: "\n").map { $0.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ") }
            #expect(lines[0] == "2027-01, measured on 2 days")
            #expect(lines[1] == "Player Processor Share Requests Jobs Sent Stored now Of the bill")
            #expect(lines[2].hasPrefix("owner 1m 30s 75.0% 2000 40 3.0 MB "))
            #expect(lines[2].hasSuffix(" kB 3.00"))
            #expect(lines[3].hasPrefix("Sam (friend) 30.0s 25.0% 14 0 0.8 kB "))
            #expect(lines[3].hasSuffix(" 1.00"))
            #expect(lines[4].hasPrefix("idle 0.0s 0.0% 0 0 0.0 kB ") && lines[4].hasSuffix(" 0.00"))
            #expect(lines[5] == "The server itself, for nobody in particular: 48.0s of processor time.")
            #expect(lines[6] == "The server ran for 48h 0m and used the processor for 0.1% of it.")
            #expect(!report.text().contains("bill"))
            #expect(try AccountUsageReport.read(databasePath: path, month: "2026-11").text() == "Nothing was measured in 2026-11.")
        }
    }

    @Test("What a player has stored grows with their rows and is nobody else's")
    func stored() async throws {
        try await withStore { database, store, path in
            try await store.add(UsageCount(runningSeconds: 1), at: Self.newYearsEve)
            func stored() throws -> [String: Int] {
                let players = try AccountUsageReport.read(databasePath: path, month: "2026-12").players
                return Dictionary(uniqueKeysWithValues: players.map { ($0.user, $0.storedBytes) })
            }
            let before = try stored()
            try await store.add(UsageCount(accounts: [Self.friend: AccountUsage(requests: 1)]), at: Self.newYearsEve)
            let after = try stored()
            #expect(after["friend"]! > before["friend"]!)
            #expect(after["owner"] == before["owner"])
        }
    }

    @Test("The report never makes or changes a database, and says when one is too old")
    func onlyLooks() async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("none.sqlite").path
            #expect(throws: (any Error).self) { try AccountUsageReport.read(databasePath: path, month: "2026-12") }
            #expect(!FileManager.default.fileExists(atPath: path))
            _ = try IronroadDatabase(path: path)
            try await DatabaseQueue(path: path).write { try $0.execute(sql: "DROP TABLE account_usage_day") }
            #expect(throws: AccountUsageReport.ReadError.olderDatabase) {
                try AccountUsageReport.read(databasePath: path, month: "2026-12")
            }
        }
    }
}
