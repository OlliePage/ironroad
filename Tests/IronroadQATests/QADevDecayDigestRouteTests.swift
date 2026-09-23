import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import IronroadServer
import Testing

@testable import IronroadQA

@Suite("QA clock progression and digest sweep")
struct QADevDecayDigestRouteTests {
    private static let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private let wall = Date(timeIntervalSince1970: 86_400 * 19_700)

    @Test("A long jump drains expiry, evaluates decay, then issues only one persistent digest", arguments: ["advance", "set"])
    func longJumpAndRepeat(route: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("QADevDigest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let wall = wall
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"), wallClock: { wall })
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "legacy", xpBySkill: [.endurance: 99_000],
            kind: .earned, occurredAt: wall, for: .owner)
        let probe = DigestSweepProbe()
        let router = Router<BasicRequestContext>()
        QADevRoutes.mount(on: router, clock: clock, stash: FixtureStash(directory: root.appendingPathComponent("stash")),
            ingestLedger: InMemoryIngestLedger(), energyXPTimeouts: DigestSweepTimeout(probe: probe, needsSecondBatch: true),
            sweepBatchLimit: 1, authenticator: WebhookAuthenticator(expectedHeader: Self.secret),
            skillDecay: DigestSweepDecay(probe: probe, underlying: SQLiteSkillDecayStore(database: database)),
            decayDigest: DigestSweepDigest(probe: probe, underlying: SQLiteDecayDigestStore(database: database, enabled: true)))
        let target = wall.addingTimeInterval(22 * 86_400)
        let application = Application(router: router)
        try await application.test(.router) { client in
            let body = route == "advance" ? ByteBuffer(string: #"{"seconds":1900800}"#)
                : ByteBuffer(data: try QADevJSON.encoder().encode(QAClockSetRequest(now: target)))
            try await client.execute(uri: "/dev/clock/\(route)", method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"], body: body) { response in
                #expect(response.status == .ok)
            }
            #expect(await probe.calls.map(\.stage) == ["expiry", "expiry", "decay", "digest"])
            #expect(await probe.calls.allSatisfy { $0.at == target })
            #expect(await probe.digestResults.count == 1)
            let firstResult = await probe.digestResults.first
            guard let firstResult, case .issued = firstResult else { Issue.record("Expected one forecast after long jump"); return }
            #expect(try await receiptCount(database) == 1)
            // A second evaluation at the same instant reaches the real store's
            // durable weekly gate; the router must not invent its own throttle.
            try await client.execute(uri: "/dev/clock/advance", method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"seconds":0}"#)) { response in
                #expect(response.status == .ok)
            }
            #expect(await probe.calls.map(\.stage) == ["expiry", "expiry", "decay", "digest", "expiry", "decay", "digest"])
            #expect(await probe.digestResults.last == .tooSoon)
            #expect(try await receiptCount(database) == 1)
        }
    }

    @Test("A decay or digest failure returns the persisted moved clock and stops later work", arguments: ["decay", "digest"])
    func progressionFailureKeepsClock(stage: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("QADevDigestFailure-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let wall = wall
        let stateFile = root.appendingPathComponent("clock.json")
        let clock = try QAClock(stateFile: stateFile, wallClock: { wall })
        let probe = DigestSweepProbe(failureStage: stage)
        let router = Router<BasicRequestContext>()
        QADevRoutes.mount(on: router, clock: clock, stash: FixtureStash(directory: root.appendingPathComponent("stash")),
            ingestLedger: InMemoryIngestLedger(), energyXPTimeouts: DigestSweepTimeout(probe: probe), sweepBatchLimit: 1,
            authenticator: WebhookAuthenticator(expectedHeader: Self.secret),
            skillDecay: DigestSweepDecay(probe: probe), decayDigest: DigestSweepDigest(probe: probe))
        try await Application(router: router).test(.router) { client in
            try await client.execute(uri: "/dev/clock/advance", method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"seconds":3600}"#)) { response in
                #expect(response.status == .badGateway)
                let payload = try QADevJSON.decoder().decode(QAClockPayload.self, from: Data(buffer: response.body))
                #expect(payload.offsetSeconds == 3_600)
            }
        }
        #expect(await probe.calls.map(\.stage) == (stage == "decay" ? ["expiry", "decay"] : ["expiry", "decay", "digest"]))
        #expect(try QAClock(stateFile: stateFile, wallClock: { wall }).offsetSeconds == 3_600)
    }

    private func receiptCount(_ database: IronroadDatabase) async throws -> Int {
        try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM decay_digest_event") ?? 0 }
    }
}

private actor DigestSweepProbe {
    struct Call: Sendable { let stage: String; let at: Date }
    struct Failure: Error {}
    let failureStage: String?
    private(set) var calls: [Call] = []
    private(set) var digestResults: [DecayDigestEvaluation] = []
    init(failureStage: String? = nil) { self.failureStage = failureStage }
    func record(_ stage: String, at: Date) throws {
        calls.append(Call(stage: stage, at: at))
        if stage == failureStage { throw Failure() }
    }
    func result(_ value: DecayDigestEvaluation) { digestResults.append(value) }
}

private actor DigestSweepTimeout: WorkoutEnergyXPTimeoutStore {
    let probe: DigestSweepProbe
    var needsSecondBatch: Bool
    init(probe: DigestSweepProbe, needsSecondBatch: Bool = false) {
        self.probe = probe
        self.needsSecondBatch = needsSecondBatch
    }
    func finalizeExpired(at now: Date, limit: Int) async throws -> WorkoutEnergyXPTimeoutBatch {
        try await probe.record("expiry", at: now)
        let more = needsSecondBatch
        needsSecondBatch = false
        return WorkoutEnergyXPTimeoutBatch(finalizedCount: more ? 1 : 0, hasMore: more)
    }
}

private struct DigestSweepDecay: SkillDecayStore {
    let probe: DigestSweepProbe
    var underlying: SQLiteSkillDecayStore? = nil
    func evaluate(at now: Date, for user: UserID) async throws -> SkillDecayBatch {
        try await probe.record("decay", at: now)
        return try await underlying?.evaluate(at: now, for: user) ?? SkillDecayBatch(appendedRowCount: 0, totalXPRemoved: 0)
    }
    func decayedBySkill(for user: UserID) async throws -> [Skill: Double] {
        try await underlying?.decayedBySkill(for: user) ?? [:]
    }
}

private struct DigestSweepDigest: DecayDigestStore {
    let probe: DigestSweepProbe
    var underlying: SQLiteDecayDigestStore? = nil
    func evaluate(at now: Date, for user: UserID) async throws -> DecayDigestEvaluation {
        try await probe.record("digest", at: now)
        let result = try await underlying?.evaluate(at: now, for: user) ?? .silent
        await probe.result(result)
        return result
    }
}
