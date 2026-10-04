import Foundation
import IronroadCore
import IronroadPersistence
import IronroadQA
import IronroadServer
import Testing

@Suite("QA Roadwarden configured store graph")
struct QARoadwardenConfigurationTests {
    private static let now = Date(timeIntervalSince1970: 1_788_270_000)

    private func configuration(_ value: String?) throws -> QAServerConfiguration {
        var environment = [
            "HEVY_WEBHOOK_SECRET": "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
            "APP_WRITE_API_KEY": "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
            "NOTIFICATION_WRITE_API_KEY": "notify-key-2b7e94f1a6c8d05e3f9b17a4c2e60d8b",
            "BODY_MASS_KG": "80"
        ]
        environment["ROADWARDEN_ENABLED"] = value
        return try QAServerConfiguration.fromEnvironment(environment, fileExists: { _ in true })
    }

    private func stores(_ configuration: QAServerConfiguration, database: IronroadDatabase) -> SQLiteStoreSet {
        SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            now: { Self.now },
            randomEventsEnabled: configuration.roadwardenEnabled,
            // Deterministic arrival and reward selection only; proof and grants
            // still run through the canonical stores, with no seeded event rows.
            randomEventRules: RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100),
            liftingVisitorsEnabled: configuration.liftingVisitorsEnabled,
            projectionBodyMassResolver: { _, _, _ in 80 },
            refreshExerciseTemplates: { [] })
    }

    private func award(_ suffix: Int, at date: Date) -> DerivedAwardRequest {
        DerivedAwardRequest(awardID: String(format: "derived-00000000-0000-4000-8000-%012d", suffix),
            source: "healthkit.workout.endurance", skill: .endurance, xp: 1_000,
            occurredAt: date, formulaVersion: 1)
    }

    @Test("Absent and false flags prevent canonical arrival even with phone capability", arguments: [nil, "false", "0"] as [String?])
    func disabled(_ raw: String?) async throws {
        let configuration = try configuration(raw)
        let database = try IronroadDatabase.inMemory()
        let graph = stores(configuration, database: database)
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        try await graph.randomEvents.setCapability(.init(roadwardenHealth: true), at: Self.now, for: .owner)
        _ = try await graph.derivedAwards.record(award(1, at: Self.now), source: source, receivedAt: Self.now, for: .owner)
        let events = try await graph.randomEvents.events(at: Self.now, for: .owner)
        #expect(!events.enabled)
        #expect(events.active == nil)
        // Reopening with the gate enabled proves the disabled graph did not
        // create a hidden visit that merely disappeared from its read payload.
        let enabled = stores(try self.configuration("true"), database: database)
        #expect(try await enabled.randomEvents.events(at: Self.now, for: .owner).active == nil)
    }

    @Test("Configured QA arrivals require phone capability and canonical proof, then pay Bag once")
    func canonicalArrivalProofAndBag() async throws {
        let configuration = try configuration("true")
        #expect(!configuration.liftingVisitorsEnabled)
        let database = try IronroadDatabase.inMemory()
        let graph = stores(configuration, database: database)
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        _ = try await graph.derivedAwards.record(award(1, at: Self.now), source: source, receivedAt: Self.now, for: .owner)
        #expect(try await graph.randomEvents.events(at: Self.now, for: .owner).active == nil)
        try await graph.randomEvents.setCapability(.init(roadwardenHealth: true), at: Self.now, for: .owner)
        // Opting in and replaying an already-recorded award cannot redraw.
        _ = try await graph.derivedAwards.record(award(1, at: Self.now), source: source, receivedAt: Self.now, for: .owner)
        #expect(try await graph.randomEvents.events(at: Self.now, for: .owner).active == nil)
        let arrival = Self.now.addingTimeInterval(60)
        _ = try await graph.derivedAwards.record(award(2, at: arrival), source: source, receivedAt: arrival, for: .owner)
        let events = try await graph.randomEvents.events(at: arrival, for: .owner)
        let event = try #require(events.active)
        #expect(events.enabled)
        #expect(event.visitorID == .roadwarden)
        let finish = arrival.addingTimeInterval(3_600)
        let proofAward = award(3, at: finish)
        let proof = RandomEventCompletionRequest(awardID: proofAward.awardID,
            startedAt: arrival.addingTimeInterval(1), endedAt: finish, formulaVersion: 1, satisfied: true)
        let beforeInvalidProof = try await graph.fights.bag(for: .owner)
        await #expect(throws: RandomEventStoreError.invalidEvidence) {
            try await graph.randomEvents.complete(eventID: event.id, request: proof, at: finish, for: .owner)
        }
        #expect(try await graph.fights.bag(for: .owner) == beforeInvalidProof)
        _ = try await graph.derivedAwards.record(proofAward, source: source, receivedAt: finish, for: .owner)
        let before = try await graph.fights.bag(for: .owner)
        let receipt = try await graph.randomEvents.complete(eventID: event.id, request: proof, at: finish, for: .owner)
        #expect(!receipt.duplicate)
        #expect(receipt.rewardTransactionID == "event:\(event.id):reward")
        let after = try await graph.fights.bag(for: .owner)
        for reward in event.reward {
            let oldQuantity = before.stacks.first { $0.itemID.rawValue == reward.itemID }?.quantity ?? 0
            let newQuantity = after.stacks.first { $0.itemID.rawValue == reward.itemID }?.quantity ?? 0
            #expect(newQuantity - oldQuantity == reward.quantity)
        }
        // Named first: as one expression it exceeds the Linux type-checker's time limit.
        let stackGain: Int = after.stacks.reduce(0) { $0 + $1.quantity } - before.stacks.reduce(0) { $0 + $1.quantity }
        let rewardTotal: Int = event.reward.reduce(0) { $0 + $1.quantity }
        #expect(stackGain == rewardTotal)
        #expect(after.coins == before.coins)
        #expect(after.worn == before.worn)
        // A fresh graph over the same ledger observes the same durable receipt.
        let reopened = stores(configuration, database: database)
        #expect(try await reopened.randomEvents.complete(eventID: event.id, request: proof, at: finish, for: .owner).duplicate)
        #expect(try await reopened.fights.bag(for: .owner) == after)
        let completed = try await reopened.randomEvents.events(at: finish, for: .owner)
        #expect(completed.active == nil)
        #expect(completed.completed.count == 1)
        #expect(completed.completed.first?.rewardWorkoutID == proofAward.awardID)
    }
}
