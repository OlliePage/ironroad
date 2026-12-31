import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Logging
import Testing

@testable import IronroadPersistence
@testable import IronroadServer

/// `GET /operator/summary`, over the stores the live server uses. Which key
/// opens it is `PlayerRouteAccessTests`'s business.
@Suite("Operator summary")
struct OperatorSummaryTests {
    private static let instant = Date(timeIntervalSince1970: 1_800_000_000)
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let notificationKey = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
    private static let publishKey = "publish-key-7c3a92d15e08b46f8ac1de70b95c4f21"
    private static let operatorKey = "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42"

    /// The answer as the runbook's commands read it. The names are written out
    /// here rather than taken from the server, so none can change unnoticed.
    private struct Summary: Decodable {
        struct Workout: Decodable, Equatable { let id: String, totalXP: Double }
        struct Item: Decodable, Equatable { let id: String, isEquipped: Bool }
        struct Feeds: Decodable, Equatable { let workoutDebits: Int, xpChallenges: Int }
        let skillCount: Int
        let totalLevel: Int
        let latestWorkout: Workout?
        let equipment: [Item]
        let energyFeeds: Feeds
        let sync: WorkoutSyncPayload
        let writeStoresReady: Bool
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private static func stores(_ database: IronroadDatabase, for user: UserID = .owner) -> SQLiteStoreSet {
        SQLiteStoreSet(database: database, user: user, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .energyEvidence, now: { instant },
            projectionBodyMassResolver: { _, _, _ in 80 }, diariesEnabled: true, mixingEnabled: true,
            refreshExerciseTemplates: { [] })
    }

    /// A server over real stores, and the names of the ones a write goes to.
    /// It is built less one of those when a name is given. A page of the debit
    /// feed is two entries, so a short feed has several.
    private static func server(
        _ set: SQLiteStoreSet, _ database: IronroadDatabase, without missing: String? = nil
    ) -> (router: Router<BasicRequestContext>, writeStores: [String]) {
        var writeStores: [String] = []
        func wired<Store>(_ name: String, _ store: Store) -> Store? {
            writeStores.append(name)
            return name == missing ? nil : store
        }
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"),
            ledger: set.ingestLedger, processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let forecast = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }),
            templates: set.exerciseTemplates,
            fetchLibrary: { HevyRoutineLibrary(routines: [], folders: [], fetchedAt: $0) },
            connection: "test", configuredBodyMassKilograms: 80, now: { instant })
        let router = WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: set.skillXP, readAPIKey: readKey,
            appWriteAPIKey: writeKey, notificationWriteAPIKey: notificationKey, contentPublishAPIKey: publishKey,
            operatorAPIKey: operatorKey,
            workoutHistory: wired("workoutHistory", set.workoutHistory),
            equipment: wired("equipment", set.equipment),
            equipmentDiscoveries: wired("equipmentDiscoveries", set.equipmentDiscoveries),
            bodyMass: wired("bodyMass", set.bodyMass),
            decayPause: wired("decayPause", set.decayPause),
            decaySpeed: wired("decaySpeed", set.decaySpeed),
            rival: wired("rival", set.rival),
            derivedAwards: wired("derivedAwards", set.derivedAwards),
            healthActivities: wired("healthActivities", set.healthActivities), activityScoringEnabled: true,
            activityAnswers: wired("activityAnswers", set.activityAnswers),
            sessionDrops: wired("sessionDrops", set.sessionDrops),
            // Open, because deleting an account answers 503 while nobody can sign in.
            signIn: SignInRoutes(
                mode: .friends, publicURL: "https://ironroad.example", transport: { _ in throw URLError(.notConnectedToInternet) },
                store: set.signIns, deletions: wired("accountDeletion", set.accountDeletion),
                now: { instant }, logger: Logger(label: "test.operator-summary")),
            workoutEnergyDebits: set.workoutEnergyDebits,
            workoutEnergyDebitConstants: WorkoutEnergyDebitConstants(defaultLimit: 1, maximumLimit: 2),
            workoutEnergyXP: wired("workoutEnergyXP", set.workoutEnergyXP),
            energySnapshots: wired("energySnapshots", set.energySnapshots),
            workoutOutcomes: wired("workoutOutcomes", set.workoutOutcomes),
            notificationPreferences: wired("notificationPreferences", set.notificationPreferences),
            devicePushRegistrations: wired("devicePushRegistrations", set.devicePushRegistrations),
            fights: wired("fights", set.fights),
            bag: wired("bag", set.fights),
            mixing: wired("mixing", set.mixing), mixingEnabled: true,
            drinking: wired("drinking", set.drinking),
            lamps: wired("lamps", set.lamps),
            whetstones: wired("whetstones", set.whetstones),
            journey: wired("journey", set.journey),
            shop: wired("shop", set.shop),
            randomEvents: wired("randomEvents", set.randomEvents),
            diaries: wired("diaries", set.diaries),
            content: wired("content", set.content),
            workoutImport: set.workoutImport, workoutImportConfigured: true,
            workoutXPFinalizationPolicy: .energyEvidence,
            xpForecast: wired("xpForecast", forecast), xpForecastEnabled: true,
            train: wired("train", TrainService(
                forecasts: forecast, workouts: set.loggedWorkouts, history: set.workoutHistory,
                templates: set.stores.playerTemplates, parts: [.lift, .run],
                ownRoutines: wired("ownRoutines", set.ownRoutines),
                ownExercises: wired("ownExercises", set.ownExercises), now: { instant })),
            activityTracks: wired("activityTracks", set.activityTracks),
            workoutSources: wired("workoutSources", set.workoutSources),
            hevyConnections: hevyConnections(set),
            playerData: wired("playerData", set.playerData),
            friends: wired("friends", set.friends),
            now: { instant })
        return (router, writeStores)
    }

    /// Not one of the write stores: a server that takes nobody's Hevy key is
    /// whole without it. Here only so that its routes have something behind them.
    private static func hevyConnections(_ set: SQLiteStoreSet) -> HevyConnections? {
        HevyKeyVault(secret: Data(0..<32)).map { vault in
            HevyConnections(
                store: set.hevyConnections, vault: vault, ownersKey: "the-owners-own-key",
                makeCalls: { _ in
                    HevyCalls(
                        newestWorkout: { nil }, workout: { throw HevyError.workoutNotFound(id: $0) },
                        workouts: { page, _ in HevyPage(page: page, pageCount: 0, items: []) },
                        workoutEvents: { _, page, _ in HevyPage(page: page, pageCount: 0, items: []) },
                        exerciseTemplates: { [] },
                        routineLibrary: { HevyRoutineLibrary(routines: [], folders: [], fetchedAt: $0) })
                },
                makeTemplates: { set.exerciseTemplates(for: $0, refresh: $1) }, now: { instant })
        }
    }

    private static func score(
        _ id: String, hoursAgo: Double, xp: Double, withBarbell: Bool = false, in set: SQLiteStoreSet
    ) async throws {
        let endedAt = instant.addingTimeInterval(-hoursAgo * 3_600)
        let debit = RecoveryEnergyWorkoutDebit(workoutID: id, startedAt: endedAt.addingTimeInterval(-3_600),
            occurredAt: endedAt, title: "Push day", cost: 10, formulaVersion: 1)
        let credit = [WorkoutXPAttributionPayload(skill: .chest, xp: xp)]
        let workout = WorkoutDetailPayload(id: id, title: "Push day", startedAt: debit.startedAt, endedAt: endedAt,
            attributions: credit, exercises: [
                .init(index: 0, title: "Bench press", templateID: "bench", sets: [
                    .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5, distanceMetres: nil,
                        durationSeconds: nil, rpe: nil, attributions: credit, isScored: true, message: nil)])
            ], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit)
        let barbell = WorkoutEquipmentDrop(itemID: .ironboundBarbell, slot: .weapon, baseWorkoutXP: xp, roll: 0,
            chance: EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: xp), acquiredAt: endedAt)
        try await set.workoutScores.commit(workoutID: id, xpBySkill: [.chest: xp], kind: .earned, occurredAt: endedAt,
            rollingBests: [:], workout: workout, recoveryEnergyDebit: debit, equipmentDrops: withBarbell ? [barbell] : [])
    }

    private static func summary(_ client: some TestClientProtocol) async throws -> Summary {
        let response = try await client.execute(uri: "/operator/summary", method: .get,
            headers: [.authorization: operatorKey])
        try #require(response.status == .ok)
        return try APIJSONCoding.decode(Summary.self, from: Data(buffer: response.body))
    }

    @Test("It gives the owner's record as the owner's own routes do, and counts every page of a feed")
    func agreesWithThePlayersOwnRoutes() async throws {
        let database = try IronroadDatabase.inMemory()
        let set = Self.stores(database)
        try await Self.score("push-1", hoursAgo: 72, xp: 5_000, withBarbell: true, in: set)
        try await Self.score("push-2", hoursAgo: 48, xp: 700, withBarbell: true, in: set)
        try await Self.score("push-3", hoursAgo: 24, xp: 900, in: set)
        _ = try await set.equipment.update(slot: .weapon, itemID: .ironboundBarbell,
            copyID: "ironbound_barbell@push-2", at: Self.instant, for: .owner)
        _ = try await set.workoutImport.connect(at: Self.instant.addingTimeInterval(-86_400), for: .owner)
        // A later workout of somebody else's, which must appear nowhere below.
        let friend = try UserID("friend")
        try await seedEnergyTestNotificationPreferences(database, user: friend)
        try await Self.score("theirs", hoursAgo: 1, xp: 40_000, withBarbell: true, in: Self.stores(database, for: friend))

        try await Application(router: Self.server(set, database).router).test(.router) { client in
            func player<Value: Decodable>(_ uri: String, _ type: Value.Type) async throws -> Value {
                let response = try await client.execute(uri: uri, method: .get, headers: [.authorization: Self.readKey])
                try #require(response.status == .ok)
                return try JSONDecoder().decode(type, from: Data(buffer: response.body))
            }
            let summary = try await Self.summary(client)

            let skills = try await player("/skills", SkillsPayload.self)
            #expect(summary.skillCount == Skill.allCases.count && summary.skillCount == skills.skills.count)
            #expect(summary.totalLevel == skills.totalLevel)
            #expect(summary.totalLevel > Skill.allCases.count, "a level was earned, so this is not an empty record")

            let latest = try #require(try await player("/workouts", WorkoutListPayload.self).workouts.first)
            #expect(latest.id == "push-3")
            #expect(summary.latestWorkout == .init(id: latest.id, totalXP: latest.totalXP))

            let owned = try await player("/equipment", EquipmentStatePayload.self)
            #expect(summary.equipment == owned.items.map { .init(id: $0.item.id.rawValue, isEquipped: $0.isEquipped) })
            #expect(summary.equipment.map(\.isEquipped) == [false, true])

            // Three entries, two to a page.
            #expect(summary.energyFeeds.workoutDebits == 3)
            let challenges = try await player("/energy/xp-challenges", RecoveryEnergyXPChallengeListPayload.self)
            #expect(summary.energyFeeds.xpChallenges == challenges.challenges.count)
            #expect(summary.energyFeeds.xpChallenges == 3)

            let sync = try await player("/sync", WorkoutSyncPayload.self)
            #expect(summary.sync == sync)
            #expect(summary.sync.configured && summary.sync.connectedAt != nil)
            #expect(summary.sync.liveWorkoutXPFinalizationPolicy == .energyEvidence)
            #expect(summary.writeStoresReady)
        }
    }

    @Test("A server with nothing recorded has no latest workout, no equipment and two empty feeds")
    func emptyServer() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Application(router: Self.server(Self.stores(database), database).router).test(.router) { client in
            let summary = try await Self.summary(client)
            #expect(summary.skillCount == Skill.allCases.count && summary.totalLevel == Skill.allCases.count)
            #expect(summary.latestWorkout == nil)
            #expect(summary.equipment.isEmpty)
            #expect(summary.energyFeeds == .init(workoutDebits: 0, xpChallenges: 0))
            #expect(summary.sync.connectedAt == nil)
        }
    }

    /// A write route as the router lists it, with an address and the key that opens it.
    private struct Write: Sendable {
        let method: HTTPRequest.Method
        let uri: String
        let key: String
    }

    private static func writes(of router: Router<BasicRequestContext>) -> [Write] {
        router.routes.compactMap { route in
            let parts = route.path.components.map(\.description)
            // Signing in answers 503 without Apple's keys, whatever stores there
            // are. `SignInRoutesTests` covers that, and signing out.
            guard route.method != .get, parts.first != "webhooks", parts.first != "auth" else { return nil }
            let key = switch parts.first {
            case "content": publishKey
            case "devices", "outcomes": notificationKey
            default: writeKey
            }
            return Write(method: route.method,
                uri: "/" + parts.map { $0.hasPrefix("{") ? "test-value" : $0 }.joined(separator: "/"), key: key)
        }
    }

    /// The writes that answer 503, over a database that is well.
    private static func withoutAStore(_ writes: [Write], _ client: some TestClientProtocol) async throws -> [String] {
        var found: [String] = []
        for write in writes {
            let status = try await client.execute(uri: write.uri, method: write.method,
                headers: [.authorization: write.key], body: ByteBuffer(string: "{}")).status
            #expect(status != .unauthorized, "\(write.method) \(write.uri)")
            if status == .serviceUnavailable { found.append("\(write.method) \(write.uri)") }
        }
        return found
    }

    /// The write routes themselves say which stores they need: one without its
    /// store answers 503. So a store added to a write route and forgotten in
    /// the summary fails here.
    @Test("The write stores are ready when no write route is without its store, and not when one is")
    func writeStoresReady() async throws {
        let database = try IronroadDatabase.inMemory()
        let set = Self.stores(database)
        let whole = Self.server(set, database)
        let writes = Self.writes(of: whole.router)
        try await Application(router: whole.router).test(.router) { client in
            let refused = try await Self.withoutAStore(writes, client)
            #expect(refused == [], "wire the store this route needs above")
            let summary = try await Self.summary(client)
            #expect(summary.writeStoresReady)
        }
        for name in whole.writeStores {
            try await Application(router: Self.server(set, database, without: name).router).test(.router) { client in
                let refused = try await Self.withoutAStore(writes, client)
                #expect(!refused.isEmpty, "no write route needs \(name)")
                let response = try await client.execute(uri: "/operator/summary", method: .get,
                    headers: [.authorization: Self.operatorKey])
                // The summary reads these three itself, so without one it has
                // nothing to say.
                if ["workoutHistory", "equipment", "workoutEnergyXP"].contains(name) {
                    #expect(response.status == .serviceUnavailable, "without \(name)")
                } else {
                    let summary = try APIJSONCoding.decode(Summary.self, from: Data(buffer: response.body))
                    #expect(!summary.writeStoresReady, "without \(name)")
                }
            }
        }
    }
}
