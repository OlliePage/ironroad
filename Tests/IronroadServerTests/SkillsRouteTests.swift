import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Skills route")
struct SkillsRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private struct UnavailableStore: SkillXPStore {
        struct Unavailable: Error {}

        func append(
            workoutID: String,
            xpBySkill: [Skill: Double],
            kind: XPKind,
            occurredAt: Date,
            for user: UserID
        ) async throws {
            throw Unavailable()
        }

        func totals(for user: UserID) async throws -> [SkillTotals] {
            throw Unavailable()
        }
    }

    private func makeApplication(xpStore: any SkillXPStore) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: xpStore,
            readAPIKey: Self.readKey
        ))
    }

    @Test("Skills are returned in fixed grid order with levels")
    func returnsSkills() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 40))],
            kind: .earned,
            occurredAt: Date(),
            for: .owner
        )

        try await makeApplication(xpStore: store).test(.router) { client in
            try await client.execute(
                uri: "/skills",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let decoded = try JSONDecoder().decode(
                    SkillsPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(decoded.skills.map(\.skill) == Skill.allCases.map(\.rawValue))
                let chest = try #require(decoded.skills.first { $0.skill == "chest" })
                #expect(chest.level == 40)
                #expect(chest.displayName == "Chest")
                #expect(chest.earnedXP == Double(LevelCurve.xp(forLevel: 40)))
                #expect(decoded.totalLevel > Skill.allCases.count)
            }
        }
    }

    @Test("An empty ledger reports fifteen level-one skills")
    func emptyLedgerHasLevelFloor() async throws {
        try await makeApplication(xpStore: InMemorySkillXPStore()).test(.router) { client in
            try await client.execute(
                uri: "/skills",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                let decoded = try JSONDecoder().decode(
                    SkillsPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(decoded.skills.count == Skill.allCases.count)
                #expect(decoded.skills.allSatisfy { $0.level == LevelCurve.minimumLevel })
                #expect(decoded.totalLevel == Skill.allCases.count)
            }
        }
    }

    @Test("A huge finite XP total saturates display maths safely")
    func hugeFiniteTotalSaturates() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w-huge",
            xpBySkill: [.chest: Double.greatestFiniteMagnitude],
            kind: .earned,
            occurredAt: Date(),
            for: .owner
        )

        try await makeApplication(xpStore: store).test(.router) { client in
            try await client.execute(
                uri: "/skills",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let decoded = try JSONDecoder().decode(
                    SkillsPayload.self,
                    from: Data(buffer: response.body)
                )
                let chest = try #require(decoded.skills.first { $0.skill == "chest" })
                #expect(chest.totalXP == Double.greatestFiniteMagnitude)
                #expect(chest.level == LevelCurve.maximumLevel)
                #expect(chest.xpToNextLevel == nil)
                #expect(chest.progress == 1)
                #expect(
                    decoded.totalLevel
                        == LevelCurve.maximumLevel + Skill.allCases.count - 1
                )
            }
        }
    }

    private struct DecayedTotalsStore: SkillXPStore {
        func append(
            workoutID: String,
            xpBySkill: [Skill: Double],
            kind: XPKind,
            occurredAt: Date,
            for user: UserID
        ) async throws {}

        func totals(for user: UserID) async throws -> [SkillTotals] {
            Skill.allCases.map { skill in
                guard skill == .chest else {
                    return SkillTotals(skill: skill, earned: 0, granted: 0)
                }
                return SkillTotals(
                    skill: .chest,
                    earned: Double(LevelCurve.xp(forLevel: 50)),
                    granted: 0,
                    decayed: Double(
                        LevelCurve.xp(forLevel: 50) - LevelCurve.xp(forLevel: 45)
                    )
                )
            }
        }
    }

    @Test("A decayed skill reports its lower level and its peak")
    func decayedSkillReportsLowerLevelAndPeak() async throws {
        try await makeApplication(xpStore: DecayedTotalsStore()).test(.router) { client in
            try await client.execute(
                uri: "/skills",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let decoded = try JSONDecoder().decode(
                    SkillsPayload.self,
                    from: Data(buffer: response.body)
                )
                let chest = try #require(decoded.skills.first { $0.skill == "chest" })
                #expect(chest.level == 45)
                #expect(chest.peakLevel == 50)
                #expect(chest.decayed > 0)
            }
        }
    }

    @Test("The endpoint requires its own key")
    func requiresAuthentication() async throws {
        try await makeApplication(xpStore: InMemorySkillXPStore()).test(.router) { client in
            for key in [nil, "wrong-key-entirely-here", Self.webhookSecret] {
                var headers = HTTPFields()
                if let key { headers[.authorization] = key }
                try await client.execute(uri: "/skills", method: .get, headers: headers) { response in
                    #expect(response.status == .unauthorized)
                }
            }
        }
    }

    @Test("A store outage is loud and retryable")
    func storeOutage() async throws {
        try await makeApplication(xpStore: UnavailableStore()).test(.router) { client in
            try await client.execute(
                uri: "/skills",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
