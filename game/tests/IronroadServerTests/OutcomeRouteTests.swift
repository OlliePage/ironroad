import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Workout outcome routes")
struct OutcomeRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let appWriteKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let notificationKey = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"
    private static let now = Date(timeIntervalSince1970: 3_000)

    @Test("Digest capability gates list counts, detail and seen without changing authentication")
    func decayDigestWireCompatibility() async throws {
        let user = try UserID("digest-route-user")
        for capability: String? in [nil, "0", "true", "2", "1"] {
            let digest = try Self.digest()
            let store = DigestRouteStore(digest: digest, user: user)
            let enabled = capability == "1"
            try await makeApplication(outcomes: store, user: user).test(.router) { client in
                var headers: HTTPFields = [.authorization: Self.readKey]
                if let capability { headers[.init("X-Ironroad-Decay-Digest")!] = capability }
                try await client.execute(uri: "/outcomes?state=unseen&limit=1", method: .get, headers: headers) { response in
                    #expect(response.status == .ok)
                    let page = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: Data(buffer: response.body))
                    #expect(page.items == (enabled ? [.decayDigest(digest)] : []))
                    #expect(page.outcomes.isEmpty && page.unseenCount == (enabled ? 1 : 0) && !page.hasMore)
                }
                try await client.execute(uri: "/outcomes/\(digest.id)", method: .get, headers: headers) { response in
                    #expect(response.status == (enabled ? .ok : .notFound))
                    if enabled {
                        let decoded = try APIJSONCoding.decode(DecayDigestOutcomePayload.self, from: Data(buffer: response.body))
                        #expect(decoded == digest)
                    }
                }
                headers[.authorization] = Self.notificationKey
                headers[.contentType] = "application/json"
                for _ in 0..<2 {
                    try await client.execute(uri: "/outcomes/\(digest.id)/seen", method: .post,
                        headers: headers, body: ByteBuffer(string: #"{"schemaVersion":1}"#)) { response in
                        #expect(response.status == (enabled ? .ok : .notFound))
                        if enabled {
                            let seen = try APIJSONCoding.decode(DecayDigestOutcomePayload.self, from: Data(buffer: response.body))
                            #expect(seen.seenAt == Self.now && seen.skills == digest.skills)
                        }
                    }
                }
                headers[.authorization] = Self.appWriteKey
                for uri in ["/outcomes?state=unseen", "/outcomes/\(digest.id)"] {
                    try await client.execute(uri: uri, method: .get, headers: headers) { response in
                        #expect(response.status == .unauthorized)
                    }
                }
                try await client.execute(uri: "/outcomes/\(digest.id)/seen", method: .post,
                    headers: headers, body: ByteBuffer(string: #"{"schemaVersion":1}"#)) { response in
                    #expect(response.status == .unauthorized)
                }
            }
            let calls = await store.calls()
            #expect(calls.include == [enabled])
            #expect(calls.reads == (enabled ? 1 : 0))
            #expect(calls.seen == (enabled ? 2 : 0))
            #expect(calls.users.allSatisfy { $0 == user })
        }
    }

    private static func digest() throws -> DecayDigestOutcomePayload {
        let at = Date(timeIntervalSince1970: 2_000)
        let skills = [WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 174, totalXPAfter: 83,
            levelBefore: 3, levelAfter: 2)]
        let forecastAt = at.addingTimeInterval(DecayDigestConstants.warningSeconds)
        return try DecayDigestOutcomePayload(id: eventID, occurredAt: at, finalizedAt: at,
            forecastAt: forecastAt, skills: skills,
            presentation: DecayDigestContentV1.make(skills: skills, forecastAt: forecastAt), seenAt: nil).validated()
    }

    @Test("Acknowledgement preserves pet-win, Bonus weekend and comeback receipt evidence")
    func seenPreservesRewardEvidence() async throws {
        let value = Self.outcome()
        var json = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(value)) as? [String: Any])
        json["petWins"] = ["chest"]
        json["bonusWeekend"] = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(BonusWeekend(startsAt: value.occurredAt)))
        let comeback = Comeback(gapStartedAt: value.occurredAt.addingTimeInterval(-9 * 86_400))
        json["comeback"] = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(comeback))
        let original = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: JSONSerialization.data(withJSONObject: json))
        let store = InMemoryWorkoutOutcomeStore(outcomes: [original])
        let seen = try #require(try await store.markSeen(eventID: original.id,
            at: original.finalizedAt.addingTimeInterval(1), for: .owner))
        #expect(seen.petWins == original.petWins)
        #expect(seen.bonusWeekend == original.bonusWeekend)
        #expect(original.comeback == comeback && seen.comeback == comeback)
        #expect(seen.kinetics == original.kinetics && seen.progression == original.progression)
    }

    @Test("Kinetics is opt-in on list, detail and acknowledgement for installed legacy clients")
    func kineticsWireCompatibility() async throws {
        let forge = try Kinetics.forge(xp: Self.outcome().totalXP, bankedUnits: 3_600_000)
        for enabled in [false, true] {
            let store = InMemoryWorkoutOutcomeStore(outcomes: [Self.outcome(kinetics: forge)])
            try await makeApplication(outcomes: store).test(.router) { client in
                var headers: HTTPFields = [.authorization: Self.readKey]
                if enabled { headers[.init("X-Ironroad-Kinetics")!] = "1" }
                for uri in ["/outcomes?state=unseen", "/outcomes/\(Self.eventID)"] {
                    try await client.execute(uri: uri, method: .get, headers: headers) { response in
                        #expect(response.status == .ok)
                        #expect(String(decoding: Data(buffer: response.body), as: UTF8.self).contains("\"kinetics\"") == enabled)
                    }
                }
                headers[.authorization] = Self.notificationKey
                headers[.contentType] = "application/json"
                try await client.execute(uri: "/outcomes/\(Self.eventID)/seen", method: .post,
                    headers: headers, body: ByteBuffer(data: Data(#"{"schemaVersion":1}"#.utf8))) { response in
                    #expect(response.status == .ok)
                    #expect(String(decoding: Data(buffer: response.body), as: UTF8.self).contains("\"kinetics\"") == enabled)
                }
            }
        }
    }

    /// Installed apps refuse an outcome with a key they do not know, and refuse
    /// the whole unseen list with it. Without the header they must get exactly
    /// the receipt they always got; with it, every field.
    @Test("Pet wins, the bonus weekend and a comeback are opt-in on list, detail and acknowledgement")
    func outcomeExtrasWireCompatibility() async throws {
        let bonus = BonusWeekend(startsAt: Date(timeIntervalSince1970: 0))
        let gap = Comeback(gapStartedAt: Date(timeIntervalSince1970: -700_000))
        for capability: String? in [nil, "0", "true", "1"] {
            let weekend = capability == "1" ? bonus : nil
            let comeback = capability == "1" ? gap : nil
            let petWins: [Skill] = capability == "1" ? [.chest, .triceps] : []
            let expected = Self.outcome(bonusWeekend: weekend, comeback: comeback, petWins: petWins)
            let list = try APIJSONCoding.encode(WorkoutOutcomeListPayload(
                page: .init(outcomes: [expected], unseenCount: 1, hasMore: false)))
            let detail = try APIJSONCoding.encode(expected)
            let seen = try APIJSONCoding.encode(Self.outcome(seenAt: Self.now, bonusWeekend: weekend,
                                                             comeback: comeback, petWins: petWins))

            let stored = Self.outcome(bonusWeekend: bonus, comeback: gap, petWins: [.chest, .triceps])
            let store = InMemoryWorkoutOutcomeStore(outcomes: [stored])
            try await makeApplication(outcomes: store).test(.router) { client in
                var headers: HTTPFields = [.authorization: Self.readKey]
                if let capability { headers[.init("X-Ironroad-Outcome-Extras")!] = capability }
                for (uri, body) in [("/outcomes?state=unseen", list), ("/outcomes/\(Self.eventID)", detail)] {
                    try await client.execute(uri: uri, method: .get, headers: headers) { response in
                        #expect(response.status == .ok)
                        #expect(Data(buffer: response.body) == body, "\(uri) with \(capability ?? "no header")")
                    }
                }
                headers[.authorization] = Self.notificationKey
                headers[.contentType] = "application/json"
                try await client.execute(uri: "/outcomes/\(Self.eventID)/seen", method: .post,
                    headers: headers, body: ByteBuffer(string: #"{"schemaVersion":1}"#)) { response in
                    #expect(response.status == .ok)
                    #expect(Data(buffer: response.body) == seen, "seen with \(capability ?? "no header")")
                }
            }
            // Left off the wire for an old reader, never out of the record.
            #expect(try await store.outcome(eventID: Self.eventID, for: .owner)?.petWins == stored.petWins)
        }
    }

    /// The same again for gear that broke: an app that does not say it knows
    /// the key is sent the result without it.
    @Test("What a workout broke is opt-in on list, detail and acknowledgement")
    func brokenGearWireCompatibility() async throws {
        for knows in [false, true] {
            let store = InMemoryWorkoutOutcomeStore(outcomes: [Self.outcome(brokenGear: ["strongmans_harness"])])
            try await makeApplication(outcomes: store).test(.router) { client in
                var headers: HTTPFields = [.authorization: Self.readKey]
                if knows { headers[.init("X-Ironroad-Broken-Gear")!] = "1" }
                for uri in ["/outcomes?state=unseen", "/outcomes/\(Self.eventID)"] {
                    try await client.execute(uri: uri, method: .get, headers: headers) { response in
                        #expect(response.status == .ok)
                        #expect(String(decoding: Data(buffer: response.body), as: UTF8.self).contains("strongmans_harness") == knows)
                    }
                }
                headers[.authorization] = Self.notificationKey
                headers[.contentType] = "application/json"
                try await client.execute(uri: "/outcomes/\(Self.eventID)/seen", method: .post,
                    headers: headers, body: ByteBuffer(string: #"{"schemaVersion":1}"#)) { response in
                    #expect(response.status == .ok)
                    #expect(String(decoding: Data(buffer: response.body), as: UTF8.self).contains("strongmans_harness") == knows)
                }
            }
        }
    }

    /// An app from before the bests refuses the result they are in, and the list with it.
    @Test("What each level had been at its best is opt-in on list, detail and acknowledgement")
    func bestsWireCompatibility() async throws {
        for knows in [false, true] {
            let store = InMemoryWorkoutOutcomeStore(outcomes: [Self.risen(bests: [.skill(.chest): 9, .fitness: 4])])
            let expected = try APIJSONCoding.encode(Self.risen(bests: knows ? [.skill(.chest): 9, .fitness: 4] : [:]))
            try await makeApplication(outcomes: store).test(.router) { client in
                var headers: HTTPFields = [.authorization: Self.readKey]
                if knows { headers[.init("X-Ironroad-Outcome-Bests")!] = "1" }
                try await client.execute(uri: "/outcomes/\(Self.eventID)", method: .get, headers: headers) { response in
                    #expect(Data(buffer: response.body) == expected)
                }
                try await client.execute(uri: "/outcomes?state=unseen", method: .get, headers: headers) { response in
                    #expect(response.status == .ok)
                    #expect(String(decoding: Data(buffer: response.body), as: UTF8.self).contains("\"bests\"") == knows)
                }
                headers[.authorization] = Self.notificationKey
                headers[.contentType] = "application/json"
                try await client.execute(uri: "/outcomes/\(Self.eventID)/seen", method: .post,
                    headers: headers, body: ByteBuffer(string: #"{"schemaVersion":1}"#)) { response in
                    #expect(response.status == .ok)
                    #expect(String(decoding: Data(buffer: response.body), as: UTF8.self).contains("\"bests\"") == knows)
                }
            }
        }
    }

    @Test("List and direct outcome routes use the read key and canonical JSON codec")
    func readRoutesAndGoldenBytes() async throws {
        let outcome = Self.outcome()
        let store = InMemoryWorkoutOutcomeStore(outcomes: [outcome])
        try await makeApplication(outcomes: store).test(.router) { client in
            try await client.execute(
                uri: "/outcomes?state=unseen&limit=20",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let expected = try APIJSONCoding.encode(
                    WorkoutOutcomeListPayload(page: .init(
                        outcomes: [outcome],
                        unseenCount: 1,
                        hasMore: false
                    ))
                )
                #expect(Data(buffer: response.body) == expected)
                #expect(String(decoding: expected, as: UTF8.self)
                    .contains("1970-01-01T00:16:40.000Z"))
            }
            try await client.execute(
                uri: "/outcomes/\(Self.eventID)",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let expected = try APIJSONCoding.encode(outcome)
                #expect(Data(buffer: response.body) == expected)
            }
            try await client.execute(
                uri: "/outcomes/evt_00000000000000000000000000000000",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .notFound)
            }
            for uri in [
                "/outcomes",
                "/outcomes?state=all",
                "/outcomes?state=unseen&limit=0",
                "/outcomes?state=unseen&state=unseen",
                "/outcomes?state=unseen&surprise=1"
            ] {
                try await client.execute(
                    uri: uri,
                    method: .get,
                    headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }
        }
    }

    @Test("Every outcome route enforces its exact credential scope")
    func authenticationMatrix() async throws {
        let store = InMemoryWorkoutOutcomeStore(outcomes: [Self.outcome()])
        try await makeApplication(outcomes: store).test(.router) { client in
            for key in [nil, Self.appWriteKey, Self.notificationKey, Self.webhookSecret] {
                var headers = HTTPFields()
                if let key { headers[.authorization] = key }
                try await client.execute(
                    uri: "/outcomes?state=unseen",
                    method: .get,
                    headers: headers
                ) { response in
                    #expect(response.status == .unauthorized)
                }
            }
            for key in [nil, Self.readKey, Self.appWriteKey, Self.webhookSecret] {
                var headers: HTTPFields = [.contentType: "application/json"]
                if let key { headers[.authorization] = key }
                try await client.execute(
                    uri: "/outcomes/\(Self.eventID)/seen",
                    method: .post,
                    headers: headers,
                    body: ByteBuffer(data: Data(#"{"schemaVersion":1}"#.utf8))
                ) { response in
                    #expect(response.status == .unauthorized)
                }
            }

            try await client.execute(
                uri: "/outcomes?state=unseen",
                method: .get
            ) { response in
                let expected = #"{"error":{"code":"unauthorized","message":"The supplied credential is not authorised for this route."}}"#
                #expect(String(
                    decoding: Data(buffer: response.body),
                    as: UTF8.self
                ) == expected)
            }
        }
    }

    @Test("Seen acknowledgement is first-write monotonic and strictly decoded")
    func seenAcknowledgement() async throws {
        let store = InMemoryWorkoutOutcomeStore(outcomes: [Self.outcome()])
        try await makeApplication(outcomes: store).test(.router) { client in
            let headers: HTTPFields = [
                .authorization: Self.notificationKey,
                .contentType: "application/json"
            ]
            var first: WorkoutOutcomePayload?
            for _ in 0..<2 {
                try await client.execute(
                    uri: "/outcomes/\(Self.eventID)/seen",
                    method: .post,
                    headers: headers,
                    body: ByteBuffer(data: Data(#"{"schemaVersion":1}"#.utf8))
                ) { response in
                    #expect(response.status == .ok)
                    let decoded = try APIJSONCoding.decode(
                        WorkoutOutcomePayload.self,
                        from: Data(buffer: response.body)
                    )
                    #expect(decoded.seenAt == Self.now)
                    if let first { #expect(decoded == first) } else { first = decoded }
                }
            }

            for invalid in [
                #"{"schemaVersion":2}"#,
                #"{"schemaVersion":1,"extra":true}"#,
                #"{"schemaVersion":1,"schemaVersion":2}"#,
                #"[[[[[[[[[1]]]]]]]]]"#
            ] {
                try await client.execute(
                    uri: "/outcomes/\(Self.eventID)/seen",
                    method: .post,
                    headers: headers,
                    body: ByteBuffer(string: invalid)
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }
            try await client.execute(
                uri: "/outcomes/\(Self.eventID)/seen",
                method: .post,
                headers: headers,
                body: ByteBuffer(data: Data(repeating: 0x20, count: 8 * 1_024 + 1))
            ) { response in
                #expect(response.status == .contentTooLarge)
            }
        }
    }

    @Test("Unavailable outcome storage returns 503 without exposing its error")
    func unavailable() async throws {
        try await makeApplication(outcomes: UnavailableOutcomeStore()).test(.router) { client in
            try await client.execute(
                uri: "/outcomes?state=unseen",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
                #expect(!String(
                    decoding: Data(buffer: response.body),
                    as: UTF8.self
                ).contains("fixture-secret"))
            }
        }
    }

    private func makeApplication(
        outcomes: any WorkoutOutcomeStore, user: UserID = .owner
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
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: Self.appWriteKey,
            notificationWriteAPIKey: Self.notificationKey,
            callers: SharedKeyCallers(authenticator: AppAuthenticator(
                readAPIKey: Self.readKey, appWriteAPIKey: Self.appWriteKey,
                notificationWriteAPIKey: Self.notificationKey), user: user),
            workoutOutcomes: outcomes,
            now: { Self.now }
        ))
    }

    /// The same workout with the levels every skill stood at.
    private static func risen(bests: [LevelUpSubject: Int]) -> WorkoutOutcomePayload {
        let base = outcome()
        let rows = Skill.allCases.map { skill -> WorkoutOutcomeSkillProgression in
            let award = base.skillAwards.first { $0.skill == skill }
            return .init(skill: skill, totalXPBefore: 0, totalXPAfter: award?.totalXPAfter ?? 0, levelBefore: 1, levelAfter: award?.levelAfter ?? 1)
        }
        return WorkoutOutcomePayload(schemaVersion: 2, id: base.id, source: base.source, sourceWorkoutID: base.sourceWorkoutID,
            workoutID: base.workoutID, workoutTitle: base.workoutTitle, occurredAt: base.occurredAt, finalizedAt: base.finalizedAt,
            energyXP: base.energyXP, totalXP: base.totalXP, totalLevelBefore: base.totalLevelBefore, totalLevelAfter: base.totalLevelAfter,
            skillAwards: base.skillAwards, reward: nil, presentation: base.presentation, seenAt: nil,
            progression: .init(asOf: base.finalizedAt, skills: rows, bests: bests))
    }

    private static func outcome(seenAt: Date? = nil, kinetics: KineticsForgeReceipt? = nil,
                                bonusWeekend: BonusWeekend? = nil, comeback: Comeback? = nil,
                                petWins: [Skill] = [], brokenGear: [ItemID] = []) -> WorkoutOutcomePayload {
        WorkoutOutcomePayload(
            id: eventID,
            source: .hevy,
            sourceWorkoutID: "bench-workout",
            workoutID: "bench-workout",
            workoutTitle: "Bench Day",
            occurredAt: Date(timeIntervalSince1970: 1_000),
            finalizedAt: Date(timeIntervalSince1970: 2_000),
            energyXP: .init(
                status: .applied,
                tier: .freshLegs,
                multiplierNumerator: 11,
                multiplierDenominator: 10
            ),
            totalXP: 497.5621736206198,
            totalLevelBefore: 15,
            totalLevelAfter: 19,
            skillAwards: [
                .init(skill: .chest, xpAwarded: 374.10689745911264,
                      totalXPBefore: 0, totalXPAfter: 374.10689745911264,
                      levelBefore: 1, levelAfter: 4),
                .init(skill: .triceps, xpAwarded: 123.45527616150717,
                      totalXPBefore: 0, totalXPAfter: 123.45527616150717,
                      levelBefore: 1, levelAfter: 2)
            ],
            reward: nil,
            presentation: .init(
                contentVersion: 1,
                category: .levelUp,
                categoryIdentifier: .levelUp,
                title: "4 levels gained!",
                body: "Chest 1 → 4 · Triceps 1 → 2 · +497 XP.",
                iconToken: .skill(.chest),
                actionIdentifier: .viewLevels,
                actionTitle: "View levels",
                route: .workoutOutcome
            ),
            seenAt: seenAt, kinetics: kinetics, bonusWeekend: bonusWeekend, comeback: comeback, petWins: petWins, brokenGear: brokenGear
        )
    }
}

private struct NoProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}

private struct UnavailableOutcomeStore: WorkoutOutcomeStore {
    func unseen(limit: Int, for user: UserID) async throws -> WorkoutOutcomePage {
        throw FixtureError(message: "fixture-secret")
    }
    func outcome(eventID: String, for user: UserID) async throws -> WorkoutOutcomePayload? {
        throw FixtureError(message: "fixture-secret")
    }
    func markSeen(eventID: String, at: Date, for user: UserID) async throws -> WorkoutOutcomePayload? {
        throw FixtureError(message: "fixture-secret")
    }
}

private struct FixtureError: Error {
    let message: String
}

private actor DigestRouteStore: WorkoutOutcomeStore {
    private var digest: DecayDigestOutcomePayload
    private let user: UserID
    private var included: [Bool] = []
    private var users: [UserID] = []
    private var reads = 0
    private var seen = 0

    init(digest: DecayDigestOutcomePayload, user: UserID) { self.digest = digest; self.user = user }
    func calls() -> (include: [Bool], reads: Int, seen: Int, users: [UserID]) { (included, reads, seen, users) }
    func unseen(limit: Int, for user: UserID) throws -> WorkoutOutcomePage {
        throw WorkoutOutcomeStoreError.validation
    }
    func unseen(limit: Int, includeDecayDigests: Bool, for user: UserID) -> WorkoutOutcomePage {
        included.append(includeDecayDigests); users.append(user)
        let items: [ProgressionInboxItem] = includeDecayDigests && user == self.user && digest.seenAt == nil ? [.decayDigest(digest)] : []
        return .init(items: Array(items.prefix(limit)), unseenCount: items.count, hasMore: items.count > limit)
    }
    func outcome(eventID: String, for user: UserID) -> WorkoutOutcomePayload? { users.append(user); return nil }
    func markSeen(eventID: String, at: Date, for user: UserID) -> WorkoutOutcomePayload? { users.append(user); return nil }
    func decayDigest(eventID: String, for user: UserID) -> DecayDigestOutcomePayload? {
        reads += 1; users.append(user)
        return user == self.user && eventID == digest.id ? digest : nil
    }
    func markDecayDigestSeen(eventID: String, at: Date, for user: UserID) -> DecayDigestOutcomePayload? {
        seen += 1; users.append(user)
        guard user == self.user && eventID == digest.id else { return nil }
        if digest.seenAt == nil {
            digest = .init(id: digest.id, occurredAt: digest.occurredAt, finalizedAt: digest.finalizedAt,
                forecastAt: digest.forecastAt, skills: digest.skills, presentation: digest.presentation, seenAt: at)
        }
        return digest
    }
}
