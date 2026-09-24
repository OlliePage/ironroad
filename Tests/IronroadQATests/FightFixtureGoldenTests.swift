import Foundation
import Testing
import IronroadCore

@testable import IronroadQA

/// The fight's own golden, alongside `FightEngineTests.golden` in
/// `IronroadCoreTests` — that one pins the engine's draw order over several
/// turns against the Anvil; this one pins a short, winnable fight against a
/// lesser species (the moor bandit) as a committed fixture an operator can
/// replay from the command line with `ironroad-qa fight replay`.
///
/// The fixture lives under `Tests/IronroadQATests/Fixtures/fights/`, never
/// under `qa/fixtures/` — that directory is reserved for the owner's own
/// captured Hevy sessions (see `CommittedFixturesTests`'s own documentation)
/// and is not copied into the Linux CI image at all. This fixture, being
/// under `Tests/`, always is.
@Suite("Fight fixture golden")
struct FightFixtureGoldenTests {
    /// `#filePath` locates this source file at build time, so the fixture
    /// is found regardless of the working directory a test runner uses —
    /// the same technique `CommittedFixturesTests` already relies on for
    /// `qa/fixtures`.
    static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadQATests
        .appendingPathComponent("Fixtures", isDirectory: true)
        .appendingPathComponent("fights", isDirectory: true)
        .appendingPathComponent("moor-bandit-win.json")

    static func loadFixture() throws -> QAFightFixture {
        let data = try Data(contentsOf: fixtureURL)
        return try QADevJSON.decoder().decode(QAFightFixture.self, from: data)
    }

    @Test("The committed moor-bandit fixture replays to a win with its recorded fingerprint")
    func fixtureReplaysToRecordedFingerprint() throws {
        let fixture = try Self.loadFixture()
        let log = try FightEngine.run(input: fixture.input, plays: fixture.plays)
        #expect(try log.fingerprint() == fixture.expectedFingerprint)
        // Coins are retired (Ollie, 24 Sep 2026): this fixture used to win
        // coins alongside the bread; `DropRoll` still draws for them (so
        // this replay's later rolls, bread included, land on the same
        // stream positions as before), it just never emits the result. The
        // fixture's `expectedFingerprint` was re-recorded the same day for
        // this reason — see `moor-bandit-win.json`.
        #expect(log.outcome == .won(drops: [ItemStack(itemID: "bread", quantity: 2)]))
    }

    @Test("The fixture actually finishes the fight — not merely decodes")
    func fixtureIsAWinningPlayList() throws {
        // A play list that leaves the fight unfinished throws
        // `FightError.unfinished` rather than producing a log at all, so
        // reaching a `.won` outcome above already proves this — this second,
        // narrower assertion exists so a reviewer sees the "wins" claim
        // pinned as its own expectation, independent of the fingerprint.
        let fixture = try Self.loadFixture()
        let log = try FightEngine.run(input: fixture.input, plays: fixture.plays)
        guard case .won = log.outcome else {
            Issue.record("Expected the fixture to win; got \(log.outcome)")
            return
        }
    }

}
