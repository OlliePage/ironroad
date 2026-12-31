import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

/// Never invoked in this suite: every route under test must answer 503
/// before it reaches a store, so a call recorded here is itself a failure.
private struct NeverCalledFightStore: FightStore {
    func open(speciesID: SpeciesID, onLeg leg: Int?, levelsBySkill: [Skill: Int], bodyMassKilograms: Double?, rules: CombatRules, seed: UInt64,
              at date: Date, for user: UserID) async throws -> FightOpening {
        Issue.record("fights.open should not be reached with an unconfigured write key")
        return .unknownSpecies
    }
    func openEncounter(for user: UserID) async throws -> FightTicket? {
        Issue.record("fights.openEncounter should not be reached with an unconfigured write key")
        return nil
    }
    func preview(speciesID: SpeciesID, levelsBySkill: [Skill: Int], bodyMassKilograms: Double?, rules: CombatRules,
                 for user: UserID) async throws -> FightPreviewPayload? {
        Issue.record("fights.preview is not a write route and is not under test here")
        return nil
    }
    func keepPlays(fightID: Int64, plays: [FightPlay], at date: Date, for user: UserID) async throws -> FightKeeping {
        Issue.record("fights.keepPlays should not be reached with an unconfigured write key")
        return .rejected(.notFound)
    }
    func loseFightLeftOpen(at date: Date, for user: UserID) async throws {
        Issue.record("fights.loseFightLeftOpen should not be reached with an unconfigured write key")
    }
    func submit(fightID: Int64, plays: [FightPlay], fingerprint: String,
                at date: Date, for user: UserID) async throws -> FightSubmission {
        Issue.record("fights.submit should not be reached with an unconfigured write key")
        return .rejected(.notFound)
    }
    func records(for user: UserID) async throws -> [SpeciesRecordCounts] {
        Issue.record("fights.records should not be reached with an unconfigured write key")
        return []
    }
}

private struct NeverCalledBagStore: BagStore {
    func bag(for user: UserID) async throws -> BagPayload {
        Issue.record("bag.bag should not be reached with an unconfigured write key")
        return .empty
    }
    func wear(itemID: ItemID?, slot: WornSlot, levelsBySkill: [Skill: Int],
              at date: Date, for user: UserID) async throws -> BagUpdateResult {
        Issue.record("bag.wear should not be reached with an unconfigured write key")
        return .unknownItem
    }
    func repair(_ request: GearRepairRequest, at date: Date, for user: UserID) async throws -> GearRepairResult {
        Issue.record("bag.repair should not be reached with an unconfigured write key")
        return .conflict
    }
    func pile(at date: Date, for user: UserID) async throws -> PilePayload {
        Issue.record("bag.pile should not be reached with an unconfigured write key")
        return .empty
    }
    func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload {
        Issue.record("bag.recoverPile should not be reached with an unconfigured write key")
        return .empty
    }
}

private struct NeverCalledEquipmentStore: EquipmentStore {
    func state(for user: UserID) async throws -> EquipmentStatePayload {
        Issue.record("equipment.state should not be reached with an unconfigured write key")
        return .empty
    }
    func update(slot: EquipmentSlot, itemID: EquipmentItemID?, copyID: String?, at date: Date,
                for user: UserID) async throws -> EquipmentSlotUpdateResult {
        Issue.record("equipment.update should not be reached with an unconfigured write key")
        return .itemNotOwned
    }
    func discard(copyID: String, at date: Date, for user: UserID) async throws -> EquipmentDiscardResult {
        Issue.record("equipment.discard should not be reached with an unconfigured write key")
        return .notFound
    }
}

private struct NeverCalledWorkoutEnergyXPStore: WorkoutEnergyXPStore {
    func pendingChallenges(limit: Int, for user: UserID) async throws -> RecoveryEnergyXPChallengeListPayload {
        Issue.record("workoutEnergyXP.pendingChallenges should not be reached with an unconfigured write key")
        return RecoveryEnergyXPChallengeListPayload(challenges: [])
    }
    func apply(_ attestation: RecoveryEnergyXPAttestationPayload,
               for user: UserID) async throws -> WorkoutEnergyXPApplyResult {
        Issue.record("workoutEnergyXP.apply should not be reached with an unconfigured write key")
        return .invalid
    }
}

private struct NeverCalledJourneyStore: JourneyStore {
    func openNextRegion(for user: UserID) async throws {
        Issue.record("journey.openNextRegion should not be reached with an unconfigured write key")
    }
    func state(for user: UserID) async throws -> JourneyStatePayload {
        Issue.record("journey.state should not be reached with an unconfigured write key")
        return JourneyStatePayload(balance: 0, position: 0, regionID: "lowlands", spendable: 0)
    }
    func spend(regionID: String, fromLeg: Int?, toLeg: Int, by shortcuts: [String], through ways: [String], ordinal: Int64, at date: Date,
               for user: UserID) async throws -> JourneySpendResult {
        Issue.record("journey.spend should not be reached with an unconfigured write key")
        return .unknownRegion
    }
    func regionDocument(for user: UserID) async throws -> String {
        Issue.record("journey.regionDocument should not be reached with an unconfigured write key")
        return "{}"
    }
    func walkedBiomes(for user: UserID) async throws -> Set<String> {
        Issue.record("journey.walkedBiomes should not be reached with an unconfigured write key")
        return []
    }
}

private struct NeverCalledDerivedAwardStore: DerivedAwardStore {
    func record(
        _ request: DerivedAwardRequest, source: DerivedAwardSource, receivedAt: Date, for user: UserID
    ) async throws -> DerivedAwardRecordResult {
        Issue.record("derivedAwards.record should not be reached with an unconfigured write key")
        return .conflict
    }
}

private struct NeverCalledBodyMassStore: BodyMassStore {
    func state(at date: Date, for user: UserID) async throws -> BodyMassStatePayload {
        Issue.record("bodyMass.state should not be reached with an unconfigured write key")
        throw WorkoutOutcomeStoreError.validation
    }
    func record(_ request: BodyMassReadingRequest, receivedAt: Date, for user: UserID) async throws -> BodyMassRecordResult {
        Issue.record("bodyMass.record should not be reached with an unconfigured write key")
        return .conflict
    }
}

private struct NoProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}

/// The code sweep's central finding: eight of the ten write routes answered
/// 401 instead of 503 when their write credential was never configured,
/// because the credential-nil check ran after authentication rather than
/// before it. `/equipment/slots/:slot` and the xp-finalisation route already
/// had the guard in the right order; this suite proves all ten now agree,
/// and its history proves the other eight did not.
@Suite("Unconfigured write routes")
struct UnconfiguredWriteRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    enum Scope: Sendable, CustomStringConvertible {
        case appWrite
        case notificationWrite

        var description: String {
            switch self {
            case .appWrite: "appWrite"
            case .notificationWrite: "notificationWrite"
            }
        }
    }

    /// Every store is present and would answer any real request; the only
    /// thing missing is the write credential each route's scope needs. A 503
    /// here can only be the credential guard, never a route falling back to
    /// "the store isn't configured".
    private func makeApplication() -> some ApplicationProtocol {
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
            appWriteAPIKey: nil,
            notificationWriteAPIKey: nil,
            equipment: NeverCalledEquipmentStore(),
            bodyMass: NeverCalledBodyMassStore(),
            derivedAwards: NeverCalledDerivedAwardStore(),
            workoutEnergyXP: NeverCalledWorkoutEnergyXPStore(),
            workoutOutcomes: InMemoryWorkoutOutcomeStore(),
            notificationPreferences: InMemoryNotificationPreferenceStore(),
            devicePushRegistrations: InMemoryDevicePushRegistrationStore(),
            fights: NeverCalledFightStore(),
            bag: NeverCalledBagStore(),
            journey: NeverCalledJourneyStore()
        ))
    }

    /// The ten write routes named in the code sweep, plus `/journey/spend`
    /// added by workstream 7 and `/awards/derived` added for derived awards:
    /// the eight that answered 401 and the two — `/equipment/slots/:slot`
    /// and the xp-finalisation route — that already answered 503 correctly.
    /// Path parameters are placeholders: the credential guard must return
    /// before any parameter is ever parsed.
    private static let routes: [(method: HTTPRequest.Method, path: String, scope: Scope)] = [
        (.put, "/equipment/slots/weapon", .appWrite),
        (.post, "/equipment/copies/ironbound_barbell@drop-workout/discard", .appWrite),
        (.put, "/energy/workouts/w1/xp-finalisation", .appWrite),
        (.post, "/outcomes/evt_1/seen", .notificationWrite),
        (.put, "/notification-preferences", .appWrite),
        (.get, "/devices/x/push", .notificationWrite),
        (.put, "/devices/x/push", .notificationWrite),
        (.delete, "/devices/x/push", .notificationWrite),
        (.put, "/devices/x/timezone", .notificationWrite),
        (.post, "/fights", .appWrite),
        (.put, "/fights/1/turns", .appWrite),
        (.post, "/fights/1/plays", .appWrite),
        (.get, "/fights/open", .appWrite),
        (.put, "/bag/worn/weapon", .appWrite),
        (.post, "/bag/repairs", .appWrite),
        (.post, "/pile/recover", .appWrite),
        (.post, "/journey/spend", .appWrite),
        (.post, "/awards/derived", .appWrite),
        (.post, "/activities/health", .appWrite),
        (.post, "/body-mass", .appWrite),
        (.post, "/train/workouts", .appWrite),
        (.post, "/activities/track", .appWrite),
        (.post, "/activities/races", .appWrite),
        (.put, "/train/routines/ir-3f2504e0-4f89-41d3-9a0c-0305e82c33aa", .appWrite),
        (.delete, "/train/routines/ir-3f2504e0-4f89-41d3-9a0c-0305e82c33aa", .appWrite),
        (.post, "/train/routines/ir-3f2504e0-4f89-41d3-9a0c-0305e82c33aa/restore", .appWrite),
        (.put, "/train/routines/push/folder", .appWrite),
        (.put, "/train/routines/push/hevy", .appWrite),
        (.put, "/train/exercises/own-3f2504e0-4f89-41d3-9a0c-0305e82c33aa", .appWrite),
        (.delete, "/train/exercises/own-3f2504e0-4f89-41d3-9a0c-0305e82c33aa", .appWrite),
        (.put, "/workout-sources", .appWrite),
        (.put, "/hevy/connection", .appWrite),
        (.delete, "/hevy/connection", .appWrite),
        (.delete, "/my-data/weight", .appWrite),
        (.delete, "/my-data/weight/3f2504e0-4f89-41d3-9a0c-0305e82c33aa", .appWrite),
        (.delete, "/my-data/workouts/activity-health-3f2504e0-4f89-41d3-9a0c-0305e82c33aa", .appWrite),
        (.delete, "/my-data/hidden-workouts", .appWrite),
        (.put, "/friends/name", .appWrite),
        (.put, "/friends/outfit", .appWrite),
        (.put, "/rival", .appWrite),
        (.post, "/rival/meet", .appWrite),
        (.post, "/rival/wager", .appWrite)
    ]

    @Test("Every write route answers 503, not 401, when its write key is unconfigured",
          arguments: routes)
    func unconfiguredCredentialIs503(route: (method: HTTPRequest.Method, path: String, scope: Scope)) async throws {
        try await makeApplication().test(.router) { client in
            try await client.execute(
                uri: route.path,
                method: route.method,
                headers: [.contentType: "application/json"]
            ) { response in
                #expect(response.status == .serviceUnavailable,
                        "\(route.method) \(route.path) (\(route.scope)) should be 503 with its write key unconfigured")
            }
        }
    }
}
