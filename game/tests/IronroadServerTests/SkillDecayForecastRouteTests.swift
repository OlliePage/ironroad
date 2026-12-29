import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing
@testable import IronroadServer

@Suite("Live skills forecast routes")
struct SkillDecayForecastRouteTests {
    static let key = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    static let instant = Date(timeIntervalSince1970: 100_000)

    @Test("Only exact capability opts into a coherent account-scoped snapshot")
    func capabilityAndScope() async throws {
        let user = try UserID("forecast-owner")
        for capability: String? in [nil, "0", "true", "1"] {
            let store = LiveForecastProbe()
            try await application(store, user: user).test(.router) { client in
                var headers: HTTPFields = [.authorization: Self.key]
                if let capability { headers[.init("X-Ironroad-Decay-Forecast")!] = capability }
                try await client.execute(uri: "/skills", method: .get, headers: headers) { response in
                    #expect(response.status == .ok)
                    let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(buffer: response.body))
                    if capability == "1" {
                        #expect(payload.skills.first?.totalXP == 100)
                        #expect(payload.skills.first?.decayClockIsKnown == true)
                        #expect(payload.skills.first?.decayStartsAt == Self.instant.addingTimeInterval(86_400))
                        #expect(payload.skills.first?.dropsAt == Self.instant.addingTimeInterval(90_000))
                        // Empty, not missing: the phone must know this drop is the last.
                        #expect(payload.skills.first?.laterDropsAt == [])
                        #expect(payload.levelFalls == [LiveForecastProbe.fall])
                        #expect(payload.bestPower == 7)
                        #expect(payload.decayForecast?.generatedAt == Self.instant)
                        #expect(payload.decayForecast?.skills.first?.totalXPBefore == 100)
                        try payload.validateDecayForecast()
                    } else {
                        #expect(payload.decayForecast == nil)
                        #expect(payload.levelFalls == nil && payload.bestPower == nil)
                        #expect(payload.skills.allSatisfy { !$0.decayClockIsKnown })
                        #expect(payload.skills.allSatisfy { $0.totalXP == 0 })
                    }
                }
                headers[.authorization] = "wrong-key"
                try await client.execute(uri: "/skills", method: .get, headers: headers) { response in
                    #expect(response.status == .unauthorized)
                }
            }
            #expect(await store.users == (capability == "1" ? [user] : []))
            #expect(await store.evaluations == 0)
        }
    }

    @Test("Each skill's best goes only to an app that asks for it, and the rules' number to every app")
    func bestsHeld() async throws {
        for asks in [false, true] {
            try await application(LiveForecastProbe()).test(.router) { client in
                var headers: HTTPFields = [.authorization: Self.key, .init("X-Ironroad-Decay-Forecast")!: "1"]
                if asks { headers[.init("X-Ironroad-Bests-Held")!] = "1" }
                try await client.execute(uri: "/skills", method: .get, headers: headers) { response in
                    let chest = try #require(try JSONDecoder().decode(SkillsPayload.self, from: Data(buffer: response.body)).skills.first)
                    #expect(chest.bestHeldLevel == (asks ? 3 : nil))
                    #expect(chest.peakLevel == 2)
                    #expect(String(decoding: Data(buffer: response.body), as: UTF8.self).contains("bestHeldLevel") == asks)
                }
            }
        }
    }

    @Test("A disabled forecast preserves the ordinary skills response")
    func disabledFallback() async throws {
        let store = LiveForecastProbe(mode: .disabled)
        try await application(store).test(.router) { client in
            try await client.execute(uri: "/skills", method: .get,
                headers: [.authorization: Self.key, .init("X-Ironroad-Decay-Forecast")!: "1"]) { response in
                let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(buffer: response.body))
                #expect(response.status == .ok && payload.decayForecast == nil)
                #expect(payload.skills.allSatisfy { $0.totalXP == 0 })
            }
        }
    }

    @Test("Forecast failures and incoherent snapshots fail closed", arguments: [LiveForecastProbe.Mode.failure, .mismatch])
    fileprivate func unavailable(mode: LiveForecastProbe.Mode) async throws {
        let store = LiveForecastProbe(mode: mode)
        try await application(store).test(.router) { client in
            try await client.execute(uri: "/skills", method: .get,
                headers: [.authorization: Self.key, .init("X-Ironroad-Decay-Forecast")!: "1"]) { response in
                #expect(response.status == .serviceUnavailable)
                #expect(!String(decoding: Data(buffer: response.body), as: UTF8.self).contains("fixture-secret"))
            }
        }
    }

    @Test("What is worn comes with the levels, and a bag that cannot be read holds none of them up", arguments: [false, true])
    func worn(fails: Bool) async throws {
        try await application(LiveForecastProbe(), bag: WornBag(fails: fails)).test(.router) { client in
            try await client.execute(uri: "/skills", method: .get, headers: [.authorization: Self.key]) { response in
                #expect(response.status == .ok)
                let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(buffer: response.body))
                #expect(payload.worn == (fails ? nil : [.init(slot: "body", itemID: "leather_jerkin")]))
            }
        }
    }

    @Test("The phone has its answer when what it was sent cannot be kept, and nothing is kept for an app that asks for no forecast")
    func sentXPNeverFailsTheAnswer() async throws {
        let logs = FailingXPLogs()
        try await application(LiveForecastProbe(), xpLogs: logs).test(.router) { client in
            try await client.execute(uri: "/skills", method: .get, headers: [.authorization: Self.key]) { #expect($0.status == .ok) }
            try await client.execute(uri: "/skills", method: .get,
                                     headers: [.authorization: Self.key, .init("X-Ironroad-Decay-Forecast")!: "1"]) { response in
                #expect(response.status == .ok)
                let sent = try JSONDecoder().decode(SkillsPayload.self, from: Data(buffer: response.body))
                #expect(sent.skills.first?.totalXP == 100)
            }
        }
        var asked = logs.asked.makeAsyncIterator()
        #expect(await asked.next() == 100)
    }

    private func application(_ store: any DecayDigestStore, xpLogs: (any XPLogStore)? = nil, bag: (any BagStore)? = nil, user: UserID = .owner) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "fixture-webhook"),
            ledger: InMemoryIngestLedger(), processor: LiveForecastNoProcessor(), archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(), readAPIKey: Self.key,
            callers: SharedKeyCallers(authenticator: AppAuthenticator(
                readAPIKey: Self.key, appWriteAPIKey: nil, notificationWriteAPIKey: nil), user: user),
            decayDigest: store, xpLogs: xpLogs, bag: bag, now: { Self.instant }))
    }
}

private struct WornBag: BagStore {
    let fails: Bool
    func bag(for: UserID) async throws -> BagPayload {
        if fails { throw LiveForecastProbe.Failure() }
        return BagPayload(stacks: [], worn: [.init(slot: "body", itemID: "leather_jerkin")], coins: 0)
    }
    func wear(itemID: ItemID?, slot: WornSlot, levelsBySkill: [Skill: Int], at: Date, for: UserID) async throws -> BagUpdateResult { throw LiveForecastProbe.Failure() }
    func repair(_: GearRepairRequest, at: Date, for: UserID) async throws -> GearRepairResult { throw LiveForecastProbe.Failure() }
    func pile(at: Date, for: UserID) async throws -> PilePayload { throw LiveForecastProbe.Failure() }
    func recoverPile(at: Date, for: UserID) async throws -> PilePayload { throw LiveForecastProbe.Failure() }
}

/// Says what it was asked to keep, and keeps nothing.
private struct FailingXPLogs: XPLogStore {
    let asked: AsyncStream<Double>
    private let asks: AsyncStream<Double>.Continuation
    init() { (asked, asks) = AsyncStream.makeStream(of: Double.self) }
    func keep(at: Date, for: UserID) async throws -> Bool { throw LiveForecastProbe.Failure() }
    func compare(_: XPCheckOccasion, at: Date, for: UserID) async throws -> [XPDifference] { throw LiveForecastProbe.Failure() }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    func keepSent(_ totals: [SkillTotals], at: Date, for: UserID) async throws {
        asks.yield(totals.first?.total ?? 0)
        throw LiveForecastProbe.Failure()
    }
}

private actor LiveForecastProbe: DecayDigestStore {
    enum Mode: Sendable { case enabled, disabled, failure, mismatch }
    struct Failure: Error { let description = "fixture-secret" }
    static let fall = LevelFall(skill: .chest, day: 1, level: 2, lastTrainedAt: Date(timeIntervalSince1970: 0), sessionsToWinBack: 1)
    let mode: Mode
    var users: [UserID] = []
    var evaluations = 0
    init(mode: Mode = .enabled) { self.mode = mode }
    func evaluate(at: Date, for user: UserID) throws -> DecayDigestEvaluation {
        evaluations += 1
        throw Failure()
    }
    func skillsSnapshot(at: Date, for user: UserID) throws -> DecaySkillSnapshot? {
        users.append(user)
        if mode == .disabled { return nil }
        if mode == .failure { throw Failure() }
        let rows = [WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 100,
            totalXPAfter: 80, levelBefore: 2, levelAfter: 1)]
        return .init(totals: [.init(skill: .chest, earned: mode == .mismatch ? 200 : 100, granted: 0)],
            forecast: .init(generatedAt: at, skills: rows), decayStartsAt: [.chest: at.addingTimeInterval(86_400)],
            dropDates: [.chest: [at.addingTimeInterval(90_000)]], levelFalls: [Self.fall],
            bestsHeld: .init(power: 7, levels: [.chest: 3]))
    }
}
private struct LiveForecastNoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }
