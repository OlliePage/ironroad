import Foundation
import Hummingbird
import HummingbirdTesting
import Testing
import IronroadCore
import IronroadServer

@testable import IronroadQA

/// End-to-end over the router test client: the fight's only dev affordance
/// is replay — an input and a play list run through the real engine. This
/// proves the route actually calls `FightEngine.run`, is gated by the same
/// webhook secret as every other `/dev` route, and answers 400 for a play
/// list that does not finish the fight — never a kill, grant or drop
/// override.
@Suite("QA dev fight replay route")
struct QADevFightReplayTests {
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoOpTimeoutStore: WorkoutEnergyXPTimeoutStore {
        func finalizeExpired(at now: Date, limit: Int) async throws -> WorkoutEnergyXPTimeoutBatch {
            WorkoutEnergyXPTimeoutBatch(finalizedCount: 0, hasMore: false)
        }
    }

    private func makeApplication() throws -> some ApplicationProtocol {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("QADevFightReplayTests-\(UUID().uuidString)", isDirectory: true)
        let clock = try QAClock(
            stateFile: root.appendingPathComponent("clock.json"),
            wallClock: { Date(timeIntervalSince1970: 1_700_000_000) }
        )
        let stash = FixtureStash(directory: root.appendingPathComponent("stash", isDirectory: true))

        let router = Router<BasicRequestContext>()
        QADevRoutes.mount(
            on: router,
            clock: clock,
            stash: stash,
            ingestLedger: InMemoryIngestLedger(),
            energyXPTimeouts: NoOpTimeoutStore(),
            sweepBatchLimit: WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret)
        )
        return Application(router: router)
    }

    @Test("Replay runs the real engine and returns the log and fingerprint")
    func replay() async throws {
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill:
                Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 99) }), weapon: nil),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 5, rulesVersion: CombatRules.default.schemaVersion
        )
        var state = try FightState(input: input)
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
        }
        let expected = try FightEngine.run(input: input, plays: state.plays)
        let body = try APIJSONCoding.encode(QAFightReplayRequest(input: input, plays: state.plays))
        // All but its last play: no one play is sure to leave a fight open under every rule.
        let unfinished = try APIJSONCoding.encode(QAFightReplayRequest(input: input, plays: Array(state.plays.dropLast())))

        try await makeApplication().test(.router) { client in
            try await client.execute(
                uri: "/dev/fights/replay", method: .post,
                headers: [.authorization: Self.webhookSecret, .contentType: "application/json"],
                body: ByteBuffer(data: body)
            ) { response in
                #expect(response.status == .ok)
                let payload = try APIJSONCoding.decode(QAFightReplayPayload.self, from: Data(response.body.readableBytesView))
                #expect(payload.log == expected)
                #expect(payload.fingerprint == (try expected.fingerprint()))
            }
            try await client.execute(
                uri: "/dev/fights/replay", method: .post,
                headers: [.authorization: "Bearer wrong", .contentType: "application/json"],
                body: ByteBuffer(data: body)
            ) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(
                uri: "/dev/fights/replay", method: .post,
                headers: [.authorization: Self.webhookSecret, .contentType: "application/json"],
                body: ByteBuffer(data: unfinished)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }
    }

    @Test("A body over the route's limit is 413, not 400")
    func replayBodyTooLarge() async throws {
        try await makeApplication().test(.router) { client in
            try await client.execute(
                uri: "/dev/fights/replay", method: .post,
                headers: [.authorization: Self.webhookSecret, .contentType: "application/json"],
                body: ByteBuffer(data: Data(repeating: 0x20, count: 64 * 1_024 + 1))
            ) { response in
                #expect(response.status == .contentTooLarge)
            }
        }
    }

    /// Proves the server's replay and `FightFixtureGoldenTests`' local golden
    /// agree: the same committed fixture, posted over the real router, must
    /// come back with the exact fingerprint the fixture pins — the same one
    /// `FightEngine.run`, called directly in-process, already reproduces.
    @Test("The committed moor-bandit fixture replays over the route to its recorded fingerprint")
    func replayOfCommittedFixtureMatchesTheGolden() async throws {
        let fixture = try FightFixtureGoldenTests.loadFixture()
        let body = try APIJSONCoding.encode(QAFightReplayRequest(input: fixture.input, plays: fixture.plays))

        try await makeApplication().test(.router) { client in
            try await client.execute(
                uri: "/dev/fights/replay", method: .post,
                headers: [.authorization: Self.webhookSecret, .contentType: "application/json"],
                body: ByteBuffer(data: body)
            ) { response in
                #expect(response.status == .ok)
                let payload = try APIJSONCoding.decode(QAFightReplayPayload.self, from: Data(response.body.readableBytesView))
                #expect(payload.fingerprint == fixture.expectedFingerprint)
            }
        }
    }
}
