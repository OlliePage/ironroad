import Foundation
import IronroadServer
import Testing

@testable import IronroadPersistence

/// How the account commands end, for both servers' programs. What each of them
/// does is in `SQLiteAccountCommandsTests` and its neighbours.
@Suite("The account commands, as a program runs them")
struct AccountCommandRunnerTests {
    private func run(_ arguments: [String], on path: String) throws -> AccountCommandRunner.Answer? {
        AccountCommandRunner.run(try ServerCommandLine.parse(arguments), program: "a-server", databasePath: path, at: AccountDataFixture.at)
    }

    /// Every line of the usage text that is about an account, filled in.
    private static let every = [
        ["account-list"], ["account-admit", "--words", "amber-otter", "--label", "Sam"],
        ["account-link", "--words", "amber-otter", "--user", "friend"], ["account-refuse", "--words", "amber-otter"],
        ["account-sign-out", "--user", "friend"], ["account-sign-out", "--all"], ["account-close", "--user", "friend"],
        ["account-usage"], ["account-xp", "--user", "friend"], ["account-export", "--user", "friend", "--to", "/nowhere/at/all"], ["account-erase", "--user", "friend"]
    ]

    @Test("Both programs' usage lists these commands, and the test server's lists no others")
    func usage() {
        let lines = ServerCommandLine.accountUsage(program: "a-server").split(separator: "\n").dropFirst(2)
        #expect(lines.map { String($0.split(separator: " ")[1]) } == Self.every.map(\.[0]))
        #expect(lines.allSatisfy { $0.hasPrefix("  a-server account-") })
    }

    @Test("Without a database every one of them fails and makes no file", arguments: every)
    func noDatabase(arguments: [String]) async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("not-here.sqlite").path
            let answer = try #require(try run(arguments, on: path))
            #expect(answer.exitCode == 74 && answer.isError)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [])
        }
    }

    @Test("What works is said on standard output, and what is turned down is an error of its own")
    func endings() async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = try await AccountDataFixture.copy(in: folder)
            let list = try #require(try run(["account-list"], on: path))
            #expect(list.exitCode == 0 && !list.isError && list.text.contains("friend"))
            let refused = try #require(try run(["account-admit", "--words", "no-body", "--label", "Sam"], on: path))
            #expect(refused.exitCode == 65 && refused.isError)
            let preview = try #require(try run(["account-erase", "--user", "friend"], on: path))
            #expect(preview.exitCode == 0 && preview.text.contains("  a-server account-erase --user friend --apply --confirm friend"))
            let erased = try #require(try run(["account-erase", "--user", "friend", "--apply", "--confirm", "friend"], on: path))
            #expect(erased.exitCode == 0 && !erased.isError)
            let again = try #require(try run(["account-erase", "--user", "friend", "--apply", "--confirm", "friend"], on: path))
            #expect(again.exitCode == 65 && !again.isError)
        }
    }

    @Test("It leaves every other command alone", arguments: [[], ["--print-migrations"], ["list-users"], ["--help"]])
    func others(arguments: [String]) throws {
        #expect(try run(arguments, on: "/nowhere") == nil)
    }
}
