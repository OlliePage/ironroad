import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Skill ledger route")
struct SkillLedgerRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let date = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingLedger: SkillLedgerStore {
        let page: SkillLedgerPage
        private var calls: [(skill: Skill, limit: Int, includeDecayEvents: Bool)] = []

        init(page: SkillLedgerPage) {
            self.page = page
        }

        func entries(for skill: Skill, awardLimit: Int, includeDecayEvents: Bool, user: UserID) -> SkillLedgerPage {
            calls.append((skill, awardLimit, includeDecayEvents))
            return page
        }

        func lastCall() -> (skill: Skill, limit: Int, includeDecayEvents: Bool)? { calls.last }
    }

    private struct UnavailableLedger: SkillLedgerStore {
        struct Unavailable: Error {}

        func entries(for skill: Skill, awardLimit: Int, includeDecayEvents: Bool, user: UserID) async throws -> SkillLedgerPage {
            throw Unavailable()
        }
    }

    private func makeApplication(
        ledger: (any SkillLedgerStore)?,
        constants: SkillLedgerConstants = .default,
        xpStore: InMemorySkillXPStore = InMemorySkillXPStore(),
        scoringVersion: ScoringVersion = .current,
        outfits: OutfitLadder? = nil
    ) -> some ApplicationProtocol {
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
            readAPIKey: Self.readKey,
            skillLedger: ledger,
            skillLedgerConstants: constants,
            outfits: outfits,
            scoringVersion: scoringVersion
        ))
    }

    private static func fixture() -> SkillLedgerEntryPayload {
        SkillLedgerEntryPayload(
            id: "xp-1-exercise-0",
            workoutID: "w1",
            workoutTitle: "Arms Day",
            occurredAt: date,
            exerciseIndex: 0,
            exerciseTitle: "Barbell Curl",
            setCount: 3,
            xp: 125,
            kind: "earned",
            detailsAvailable: true
        )
    }

    @Test func unsupportedCursorIsRejectedInsteadOfRestarting() async throws {
        let ledger = RecordingLedger(page: .init(entries: [], hasMore: false))
        try await makeApplication(ledger: ledger).test(.router) { client in
            try await client.execute(uri: "/skills/biceps/ledger?after=not-a-cursor", method: .get,
                headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .badRequest)
            }
        }
        #expect(await ledger.lastCall() == nil)
    }

    @Test("The authenticated route preserves authoritative weekly history beside a partial page")
    func returnsWeeklyHistory() async throws {
        let weekly = [WeeklyXPPayload(weekStart: Self.date, xp: 125.5)]
        let ledger = RecordingLedger(page: .init(entries: [], hasMore: true,
            nextCursor: "next-page", weeklyXP: weekly))
        try await makeApplication(ledger: ledger).test(.router) { client in
            try await client.execute(uri: "/skills/chest/ledger?limit=1", method: .get,
                headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let payload = try JSONDecoder().decode(SkillLedgerPayload.self, from: Data(buffer: response.body))
                #expect(payload.weeklyXP == weekly)
                #expect(payload.nextCursor == "next-page")
                #expect(payload.entries.isEmpty)
            }
        }
    }

    @Test("The smallest page still carries today's XP, a known zero apart from an unknown")
    func returnsTodayXP() async throws {
        for today: Double? in [75.25, 0, nil] {
            let ledger = RecordingLedger(page: .init(entries: [], hasMore: true,
                weeklyXP: [WeeklyXPPayload(weekStart: Self.date, xp: 125.5)], todayXP: today))
            try await makeApplication(ledger: ledger).test(.router) { client in
                try await client.execute(uri: "/skills/chest/ledger?limit=1", method: .get,
                    headers: [.authorization: Self.readKey]) { response in
                    #expect(response.status == .ok)
                    let payload = try JSONDecoder().decode(SkillLedgerPayload.self, from: Data(buffer: response.body))
                    #expect(payload.todayXP == today)
                    #expect(payload.weeklyXP?.last?.xp == 125.5)
                }
            }
            #expect(await ledger.lastCall()?.limit == 1)
        }
    }

    @Test("The route returns the selected skill and an explicitly empty effects list")
    func returnsContract() async throws {
        let ledger = RecordingLedger(page: SkillLedgerPage(
            entries: [Self.fixture()],
            hasMore: true
        ))

        try await makeApplication(ledger: ledger).test(.router) { client in
            try await client.execute(
                uri: "/skills/biceps/ledger",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                #expect(response.headers[.contentType] == "application/json")
                let payload = try JSONDecoder().decode(
                    SkillLedgerPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload.skill == Skill.biceps.rawValue)
                #expect(payload.displayName == Skill.biceps.displayName)
                #expect(payload.activeEffects.isEmpty)
                #expect(payload.entries == [Self.fixture()])
                #expect(payload.hasMore)
            }
        }

        let call = try #require(await ledger.lastCall())
        #expect(call.skill == .biceps)
        #expect(call.limit == SkillLedgerConstants.default.defaultAwardLimit)
    }

    /// Quads earned level 40 and every other lifting skill 95, so the average
    /// is 90 and the bonus multiplies quads' own rate by 3.42.
    private func neglectedQuads() async throws -> InMemorySkillXPStore {
        let store = InMemorySkillXPStore()
        try await store.append(workoutID: "past", xpBySkill: Dictionary(uniqueKeysWithValues: Skill.lifting.map {
            ($0, Double(LevelCurve.xp(forLevel: $0 == .quads ? 40 : 95)))
        }), kind: .earned, occurredAt: Self.date, for: .owner)
        return store
    }

    @Test("Under v8 a neglected skill's page says why it earns more, and no other page changes")
    func neglectBonusRow() async throws {
        let ledger = RecordingLedger(page: SkillLedgerPage(entries: [Self.fixture()], hasMore: false))
        for version in [ScoringVersion.v7, .v8] {
            try await makeApplication(ledger: ledger, xpStore: try await neglectedQuads(), scoringVersion: version).test(.router) { client in
                for skill in Skill.allCases {
                    try await client.execute(uri: "/skills/\(skill.rawValue)/ledger", method: .get,
                                             headers: [.authorization: Self.readKey]) { response in
                        #expect(response.status == .ok)
                        let payload = try JSONDecoder().decode(SkillLedgerPayload.self, from: Data(buffer: response.body))
                        #expect(payload.entries == [Self.fixture()])
                        #expect(payload.activeEffects == (version == .v8 && skill == .quads ? [SkillActiveEffectPayload(
                            id: "neglect:quads", title: "Neglect bonus",
                            detail: "+242% Quads XP from lifting until it is within 10 levels of your lifting average",
                            sourceKind: "bonus", effectKind: "neglect_xp_multiplier", expiresAt: nil
                        )] : []), "v\(version.id) \(skill)")
                    }
                }
            }
        }
    }

    @Test("With outfits on the page speaks for version 9, whatever the setting says", arguments: [7, 8])
    func neglectBonusRowWithOutfits(versionID: Int) async throws {
        let ledger = RecordingLedger(page: SkillLedgerPage(entries: [Self.fixture()], hasMore: false))
        let version = try #require(ScoringVersion.supported(id: versionID))
        try await makeApplication(ledger: ledger, xpStore: try await neglectedQuads(), scoringVersion: version, outfits: .live)
            .test(.router) { client in
                try await client.execute(uri: "/skills/quads/ledger", method: .get, headers: [.authorization: Self.readKey]) { response in
                    let payload = try JSONDecoder().decode(SkillLedgerPayload.self, from: Data(buffer: response.body))
                    #expect(payload.activeEffects.map(\.detail) == ["+160% Quads XP until it is within 10 levels of your lifting average"])
                }
            }
    }

    private static func canonicalJSON(_ data: Data) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: data), options: .sortedKeys), as: UTF8.self)
    }

    @Test("Under v7 a neglected skill's page is the answer it always was, key for key")
    func ledgerIsUnchangedUnderV7() async throws {
        let before = """
        {"activeEffects":[],"displayName":"Quads","entries":[{"detailsAvailable":true,"exerciseIndex":0,
        "exerciseTitle":"Barbell Curl","id":"xp-1-exercise-0","kind":"earned","occurredAt":809962800,"setCount":3,
        "workoutID":"w1","workoutTitle":"Arms Day","xp":125}],"hasMore":false,"skill":"quads"}
        """
        let ledger = RecordingLedger(page: SkillLedgerPage(entries: [Self.fixture()], hasMore: false))
        try await makeApplication(ledger: ledger, xpStore: try await neglectedQuads()).test(.router) { client in
            try await client.execute(uri: "/skills/quads/ledger", method: .get, headers: [.authorization: Self.readKey]) { response in
                let answer = try Self.canonicalJSON(Data(buffer: response.body))
                let expected = try Self.canonicalJSON(Data(before.utf8))
                #expect(answer == expected)
            }
        }
    }

    @Test("Atrophy rows are gated behind the opt-in capability header (nt-decay-warning-ux, blocker fix)")
    func decayEventsRequireCapabilityHeader() async throws {
        let ledger = RecordingLedger(page: SkillLedgerPage(entries: [], hasMore: false))

        try await makeApplication(ledger: ledger).test(.router) { client in
            // No header at all: an older client that has never heard of a
            // decay row must not receive one.
            try await client.execute(
                uri: "/skills/biceps/ledger",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
            }
            var withoutHeader = try #require(await ledger.lastCall())
            #expect(withoutHeader.includeDecayEvents == false)

            // A value other than "1" is the same as absent, never a soft "on".
            try await client.execute(
                uri: "/skills/biceps/ledger",
                method: .get,
                headers: [.authorization: Self.readKey, .init("X-Ironroad-Decay-Ledger")!: "true"]
            ) { response in
                #expect(response.status == .ok)
            }
            withoutHeader = try #require(await ledger.lastCall())
            #expect(withoutHeader.includeDecayEvents == false)

            // The opt-in header requests decay rows.
            try await client.execute(
                uri: "/skills/biceps/ledger",
                method: .get,
                headers: [.authorization: Self.readKey, .init("X-Ironroad-Decay-Ledger")!: "1"]
            ) { response in
                #expect(response.status == .ok)
            }
            let withHeader = try #require(await ledger.lastCall())
            #expect(withHeader.includeDecayEvents == true)
        }
    }

    @Test("A requested limit is capped at the public maximum")
    func limitIsCapped() async throws {
        let ledger = RecordingLedger(page: SkillLedgerPage(entries: [], hasMore: false))
        let constants = SkillLedgerConstants(defaultAwardLimit: 2, maximumAwardLimit: 5)

        try await makeApplication(ledger: ledger, constants: constants).test(.router) { client in
            try await client.execute(
                uri: "/skills/chest/ledger?limit=999",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
            }
        }

        let call = try #require(await ledger.lastCall())
        #expect(call.limit == 5)
    }

    @Test("Invalid limits and unknown skills are rejected before storage")
    func invalidRequest() async throws {
        let ledger = RecordingLedger(page: SkillLedgerPage(entries: [], hasMore: false))

        try await makeApplication(ledger: ledger).test(.router) { client in
            for uri in [
                "/skills/chest/ledger?limit=0",
                "/skills/chest/ledger?limit=not-a-number"
            ] {
                try await client.execute(
                    uri: uri,
                    method: .get,
                    headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }
            try await client.execute(
                uri: "/skills/not-a-skill/ledger",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .notFound)
            }
        }

        #expect(await ledger.lastCall() == nil)
    }

    @Test("The route requires the separate read key")
    func authentication() async throws {
        let ledger = RecordingLedger(page: SkillLedgerPage(entries: [], hasMore: false))

        try await makeApplication(ledger: ledger).test(.router) { client in
            for key in [nil, "wrong-key", Self.webhookSecret] {
                var headers = HTTPFields()
                if let key { headers[.authorization] = key }
                try await client.execute(
                    uri: "/skills/biceps/ledger",
                    method: .get,
                    headers: headers
                ) { response in
                    #expect(response.status == .unauthorized)
                }
            }
        }
    }

    @Test("A missing or unavailable store is loud and retryable")
    func unavailable() async throws {
        for ledger: (any SkillLedgerStore)? in [nil, UnavailableLedger()] {
            try await makeApplication(ledger: ledger).test(.router) { client in
                try await client.execute(
                    uri: "/skills/biceps/ledger",
                    method: .get,
                    headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .serviceUnavailable)
                }
            }
        }
    }
}
