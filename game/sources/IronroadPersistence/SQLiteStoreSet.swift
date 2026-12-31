import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// The production store graph, spelt out once.
///
/// `IronroadPersistence` depends on `IronroadServer`, never the reverse, so
/// this is the only place allowed to name every concrete `SQLite*` store
/// alongside `ServerStores` (which may name only protocols). Both the
/// production entrypoint and the QA entrypoint build a `ServerComposition`
/// from a `ServerStores`; this type is how production supplies one, and it
/// threads a single clock through every store that accepts one, so a shifted
/// clock reaches all of them rather than some.
public struct SQLiteStoreSet: Sendable {
    public let ingestLedger: SQLiteIngestLedger
    public let skillXP: SQLiteSkillXPStore
    public let workoutScores: SQLiteWorkoutScoreStore
    public let exerciseTemplates: SQLiteExerciseTemplateCache
    public let workoutHistory: SQLiteWorkoutHistoryStore
    public let skillLedger: SQLiteSkillLedgerStore
    public let equipment: SQLiteEquipmentStore
    public let workoutEnergyDebits: SQLiteRecoveryEnergyWorkoutDebitStore
    public let workoutEnergyCostRevisions: SQLiteRecoveryEnergyCostRevisionStore
    public let bonusWeekends: SQLiteBonusWeekendStore
    public let energySnapshots: SQLiteRecoveryEnergySnapshotStore
    public let workoutEnergyXP: SQLiteRecoveryEnergyXPStore
    public let kinetics: SQLiteKineticsStore
    public let rookWagers: SQLiteRookWagerStore
    public let workoutOutcomes: SQLiteGameEventStore
    public let notificationPreferences: SQLiteNotificationPreferenceStore
    public let devicePushRegistrations: SQLiteDevicePushRegistrationStore
    public let notificationOutbox: SQLiteProgressionNotificationOutbox
    public let mixing: SQLiteItemMixStore
    public let drinking: SQLiteItemDrinkStore
    public let fights: SQLiteFightStore
    public let skillDecay: SQLiteSkillDecayStore
    public let decayDigest: SQLiteDecayDigestStore
    public let xpLogs: SQLiteXPLogStore
    public let journey: SQLiteJourneyStore
    public let collectionLog: SQLiteCollectionLogStore
    public let liftRecords: SQLiteLiftRecordsStore
    public let liftHistoryImport: SQLiteLiftHistoryImportStore
    public let strengthStandards: SQLiteStrengthStandardsStore
    public let derivedAwards: SQLiteDerivedAwardStore
    public let healthActivities: SQLiteHealthActivityStore
    public let activityAnswers: SQLiteActivityAnswerStore
    public let activitySettlement: SQLiteActivitySettlementStore
    public let skillPets: SQLiteSkillPetStore
    /// `it-collection-log` (re-briefed 2026-09-22): the OSRS-style "what have
    /// I obtained?" log at `GET /item-log`, distinct from `collectionLog`
    /// above (the per-lift record screen, `sh-skill-records`).
    public let itemLog: SQLiteItemLogStore
    public let sessionDrops: SQLiteSessionDropStore
    public let equipmentDiscoveries: SQLiteEquipmentDiscoveryStore
    public let shop: SQLiteShopStore
    public let reconciliation: SQLiteReconciliationStore
    public let clueScrolls: SQLiteClueScrollStore
    public let randomEvents: SQLiteRandomEventStore
    public let monitoring: SQLiteMonitoringStore
    public let workoutImport: SQLiteWorkoutImportStore
    public let projection: SQLiteProjectionStore
    public let bodyMass: SQLiteBodyMassStore
    public let bodyMassProvider: SQLiteBodyMassProvider
    public let decayPause: SQLiteDecayPauseStore
    public let decaySpeed: SQLiteDecaySpeedStore
    public let rival: SQLiteRivalProfileStore
    public let diaries: SQLiteDiaryStore
    public let content: SQLiteContentStore
    /// The catalogue every diary request reads through: the latest
    /// published `content_version` row, or the built-in list when there is
    /// none. Shared, mutable reference — `content.publish` swaps it in
    /// place, so this same instance always reflects the running server's
    /// current list.
    public let diaryCatalogueSource: DiaryCatalogueSource
    /// Set when the latest published `content_version` row no longer builds
    /// under the running code's checker (an item a published document once
    /// named has since left `ItemCatalog`, say): `diaryCatalogueSource`
    /// above already fell back to serving `(0, .builtIn)` by construction,
    /// and this names the version and the reason so the entrypoint can log
    /// it at boot rather than the fallback passing unnoticed.
    public let contentFallback: (version: Int, problems: [ContentProblem])?
    public let lamps: SQLiteLampStore
    public let whetstones: SQLiteWhetstoneStore
    public let signIns: SQLiteSignInStore
    public let accountDeletion: SQLiteAccountDeletionStore
    public let watchKeys: SQLiteWatchKeyStore
    public let usage: SQLiteUsageStore
    public let loggedWorkouts: SQLiteLoggedWorkoutStore
    public let trainExercises: SQLiteTrainExerciseStore
    public let activityTracks: SQLiteActivityTrackStore
    public let ownRoutines: SQLiteOwnRoutineStore
    public let ownExercises: SQLiteOwnExerciseStore
    public let workoutSources: SQLiteWorkoutSourceStore
    public let playerData: SQLitePlayerDataStore
    public let friends: SQLiteFriendStore
    public let hevyConnections: SQLiteHevyConnectionStore
    /// The two stores that are tied to one player, for anybody but `user`.
    private let hevyStores: @Sendable (UserID) -> PlayerHevyStores
    private let templatesOf: @Sendable (UserID, @escaping HevyCalls.FetchExerciseTemplates) -> SQLiteExerciseTemplateCache

    public init(
        database: IronroadDatabase,
        user: UserID,
        energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy,
        workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy = .default,
        rowReturnsEnabled: Bool = false,
        energyChecksEnabled: Bool = true,
        now: @escaping @Sendable () -> Date = Date.init,
        exerciseTemplateTimeToLive: TimeInterval = SQLiteExerciseTemplateCache.defaultTimeToLive,
        deliveryCreationEnabled: Bool = false,
        decayDigestEnabled: Bool = false,
        workoutOutcomeContent: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        // `it-quests`'s odds and generation numbers. `.default` keeps every
        // existing call site unchanged; also threaded into `workoutScores`
        // below, so both read the identical rules.
        clueScrollRules: ClueScrollRules = .default,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        // `it-random-events-health`'s `HEALTH_VISITORS_ENABLED`: the Floating
        // Llama, the Stoker and the Willow. Independent of both gates beside it.
        healthVisitorsEnabled: Bool = false,
        // `it-random-events-server`'s `LIFTING_VISITORS_ENABLED`: the
        // Drystone Waller and the Gatepost in the Hevy score commit and on
        // `GET /events`. Independent of the Roadwarden's own gate above.
        liftingVisitorsEnabled: Bool = false,
        // Configured fallback only. The graph wraps this once with dated
        // readings and supplies that same resolver to every causal writer,
        // live ingestion and standards. Nil never fabricates a mass.
        projectionBodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        // The merchant's three configurable rules (rotating gear count,
        // rotation seconds, buy price multiplier) — see `ServerConfiguration`'s
        // `IRONROAD_SHOP_*` variables, which is where a real deployment's
        // value comes from; `.default` keeps every existing call site
        // (fixtures, tests) unchanged.
        shopRules: ShopRules = .default,
        // `IRONROAD_SHOP_OPEN`: shut, the shop refuses every trade.
        shopOpen: Bool = false,
        // The event node's one configurable rule — see `ServerConfiguration`'s
        // `IRONROAD_JOURNEY_EVENT_LAMP_PER_MILLE`, which is where a real
        // deployment's value comes from; `.default` keeps every existing
        // call site (fixtures, tests) unchanged (fixer pass M5).
        nodeRules: JourneyNodeRules = .default,
        // `pl-monitoring`'s named thresholds and "the existing setting"
        // (Decision 5) its `reconciliationStale` signal scales against.
        // `.default`/`nil` keep every existing call site (fixtures, tests)
        // unchanged; a real deployment passes its own thresholds and
        // `ServerConfiguration.workoutReconciliationIntervalSeconds`.
        monitoringThresholds: MonitoringThresholds = .default,
        workoutReconciliationIntervalSeconds: TimeInterval? = nil,
        // The process's own start time (fixer pass M3), supplied by
        // `Entrypoint` beside the interval above; nil keeps every existing
        // call site (fixtures, tests) unchanged.
        monitoringReconciliationReferenceAt: Date? = nil,
        // Injected so no test needs a real volume (Task 2); optional (fixer
        // pass L5) so a caller with nothing to measure need supply neither —
        // the signal then reports unmeasured rather than a fabricated `0`.
        // Production supplies real ones
        // (`game/sources/IronroadServer/MonitoringFilesystem.swift`).
        monitoringFilesystemUsePercent: (@Sendable () throws -> Double)? = nil,
        monitoringArchiveCount: (@Sendable () throws -> Int)? = nil,
        diariesEnabled: Bool = false,
        diaryPushEnabled: Bool = false,
        // The four lamp grades' shares of a level (`it-lamps`). `.default`
        // is the spec's 2/5/10/25 per cent; tunable, not yet read from the
        // environment.
        lampRules: LampRules = .default,
        // `IRONROAD_ITEM_MIXING`: whether sessions roll for the mixing
        // ingredients and a new workout uses a waiting drink. Every store
        // that draws loot must be told the same.
        mixingEnabled: Bool = false,
        // `IRONROAD_REGION_TIERS`: whether beating a boss opens the next
        // region. Fights open it and the journey walks it.
        regionTiersEnabled: Bool = false,
        // The lifting outfits that count for XP. Give `ServerComposition.build`
        // the same ones.
        outfits: OutfitLadder? = nil,
        refreshExerciseTemplates: (@Sendable () async throws -> [HevyExerciseTemplate])?
    ) {
        let bodyMassProvider = SQLiteBodyMassProvider(database: database, configured: projectionBodyMassResolver)
        let datedBodyMassResolver = bodyMassProvider.resolver
        self.bodyMassProvider = bodyMassProvider
        self.bodyMass = SQLiteBodyMassStore(database: database, provider: bodyMassProvider,
            deliveryCreationEnabled: deliveryCreationEnabled)
        self.decayPause = SQLiteDecayPauseStore(database: database)
        self.decaySpeed = SQLiteDecaySpeedStore(database: database)
        self.signIns = SQLiteSignInStore(database: database)
        self.accountDeletion = SQLiteAccountDeletionStore(database: database)
        self.watchKeys = SQLiteWatchKeyStore(database: database)
        self.usage = SQLiteUsageStore(database: database)
        self.loggedWorkouts = SQLiteLoggedWorkoutStore(database: database)
        self.trainExercises = SQLiteTrainExerciseStore(database: database)
        self.activityTracks = SQLiteActivityTrackStore(database: database, rowReturnsEnabled: rowReturnsEnabled)
        self.ownRoutines = SQLiteOwnRoutineStore(database: database)
        self.ownExercises = SQLiteOwnExerciseStore(database: database)
        self.workoutSources = SQLiteWorkoutSourceStore(database: database)
        self.hevyConnections = SQLiteHevyConnectionStore(database: database)
        self.friends = SQLiteFriendStore(database: database, liveDecay: decayDigestEnabled, bodyMassResolver: datedBodyMassResolver)
        self.rival = SQLiteRivalProfileStore(database: database, friends: friends, rowReturnsEnabled: rowReturnsEnabled,
            roadVisits: randomEventRules.rookVisitsEnabled && randomEventsEnabled,
            liftingVisits: randomEventRules.rookVisitsEnabled && liftingVisitorsEnabled ? randomEventRules : nil)
        self.mixing = SQLiteItemMixStore(database: database)
        self.drinking = SQLiteItemDrinkStore(database: database)
        self.lamps = SQLiteLampStore(database: database, rules: lampRules, liveDecay: decayDigestEnabled,
            bodyMassResolver: datedBodyMassResolver)
        self.whetstones = SQLiteWhetstoneStore(database: database, liveDecay: decayDigestEnabled,
            bodyMassResolver: datedBodyMassResolver)
        let ledger: @Sendable (UserID) -> SQLiteIngestLedger = { SQLiteIngestLedger(database: database, now: now, user: $0) }
        self.ingestLedger = ledger(user)
        self.workoutImport = SQLiteWorkoutImportStore(database: database)
        self.skillXP = SQLiteSkillXPStore(database: database)
        let scores: @Sendable (UserID) -> SQLiteWorkoutScoreStore = { player in
            SQLiteWorkoutScoreStore(
                database: database,
                bodyMassResolver: datedBodyMassResolver,
                energyXPDeadlinePolicy: energyXPDeadlinePolicy,
                workoutXPFinalizationPolicy: workoutXPFinalizationPolicy,
                now: now,
                user: player,
                clueScrollRules: clueScrollRules,
                content: workoutOutcomeContent,
                deliveryCreationEnabled: deliveryCreationEnabled,
                liftingVisitorsEnabled: liftingVisitorsEnabled,
                randomEventsEnabled: randomEventsEnabled,
                randomEventRules: randomEventRules,
                healthVisitorsEnabled: healthVisitorsEnabled,
                mixingEnabled: mixingEnabled
            )
        }
        self.workoutScores = scores(user)
        self.hevyStores = { PlayerHevyStores(ingestLedger: ledger($0), workoutScores: scores($0)) }
        self.templatesOf = { player, refresh in
            SQLiteExerciseTemplateCache(database: database, timeToLive: exerciseTemplateTimeToLive, now: now, player: player,
                                        refresh: refresh)
        }
        self.exerciseTemplates = SQLiteExerciseTemplateCache(
            database: database,
            timeToLive: exerciseTemplateTimeToLive,
            now: now,
            refresh: refreshExerciseTemplates
        )
        self.workoutHistory = SQLiteWorkoutHistoryStore(database: database,
            bodyMassResolver: datedBodyMassResolver, now: now, deliveryCreationEnabled: deliveryCreationEnabled)
        self.skillLedger = SQLiteSkillLedgerStore(database: database)
        self.equipment = SQLiteEquipmentStore(database: database)
        self.workoutEnergyDebits = SQLiteRecoveryEnergyWorkoutDebitStore(database: database)
        self.workoutEnergyCostRevisions = SQLiteRecoveryEnergyCostRevisionStore(database: database)
        self.bonusWeekends = SQLiteBonusWeekendStore(database: database, pushEnabled: deliveryCreationEnabled)
        self.energySnapshots = SQLiteRecoveryEnergySnapshotStore(database: database)
        // Both terminal paths share one content provider and delivery gate;
        // selecting immediate scoring must not change presentation or push policy.
        self.workoutEnergyXP = SQLiteRecoveryEnergyXPStore(
            database: database,
            bodyMassResolver: datedBodyMassResolver,
            checksEnabled: energyChecksEnabled,
            now: now,
            content: workoutOutcomeContent,
            deliveryCreationEnabled: deliveryCreationEnabled
        )
        self.workoutOutcomes = SQLiteGameEventStore(database: database)
        self.kinetics = SQLiteKineticsStore(database: database)
        self.rookWagers = SQLiteRookWagerStore(database: database)
        self.notificationPreferences = SQLiteNotificationPreferenceStore(database: database)
        self.devicePushRegistrations = SQLiteDevicePushRegistrationStore(database: database)
        self.notificationOutbox = SQLiteProgressionNotificationOutbox(database: database)
        self.fights = SQLiteFightStore(database: database, equipment: self.equipment, outfits: outfits,
            regionTiersEnabled: regionTiersEnabled, opensOnlyWhatWasMet: true, bodyMassResolver: datedBodyMassResolver)
        self.skillDecay = SQLiteSkillDecayStore(database: database, bodyMassResolver: datedBodyMassResolver)
        self.decayDigest = SQLiteDecayDigestStore(database: database, enabled: decayDigestEnabled,
            deliveryCreationEnabled: deliveryCreationEnabled, bodyMassResolver: datedBodyMassResolver)
        self.xpLogs = SQLiteXPLogStore(database: database, bodyMassResolver: datedBodyMassResolver)
        // The event node's clue-scroll seam
        // (`docs/superpowers/plans/2026-09-06-node-behaviours.md` Decision
        // 5), wired to `docs/superpowers/plans/2026-09-06-clue-scrolls.md`'s
        // store (`v21-clue-scroll`): grants an `event`-sourced scroll inside
        // the journey store's own write transaction, sharing `clueScrollRules`
        // with `workoutScores` and `clueScrolls` above so the cap and
        // generation numbers never diverge by source. Returns only the
        // granted scroll's own reference, or nil when capped or ineligible —
        // the closure never names a single type from this plan, matching the
        // seam's own contract — so the journey store still falls back to a
        // lamp exactly as it did before this was wired.
        self.journey = SQLiteJourneyStore(
            database: database, nodeRules: nodeRules, regionTiersEnabled: regionTiersEnabled,
            grantClueScroll: { db, user, at, sourceRef in
                try SQLiteClueScrollStore.grant(
                    db: db, user: user, at: at, source: .event, sourceRef: sourceRef,
                    rules: clueScrollRules
                )?.sourceRef
            },
            bodyMassResolver: datedBodyMassResolver
        )
        self.collectionLog = SQLiteCollectionLogStore(database: database)
        self.liftRecords = SQLiteLiftRecordsStore(database: database, bodyMass: datedBodyMassResolver,
                                                  hasHevy: refreshExerciseTemplates != nil)
        self.liftHistoryImport = SQLiteLiftHistoryImportStore(database: database)
        self.strengthStandards = SQLiteStrengthStandardsStore(database: database, bodyMass: bodyMassProvider)
        self.derivedAwards = SQLiteDerivedAwardStore(database: database, bodyMassResolver: datedBodyMassResolver,
            randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
            healthVisitorsEnabled: healthVisitorsEnabled, content: workoutOutcomeContent, deliveryCreationEnabled: deliveryCreationEnabled,
            clueScrollRules: clueScrollRules, mixingEnabled: mixingEnabled)
        // Stage 3: built unconditionally, exactly like `derivedAwards` above;
        // `ACTIVITY_SCORING_ENABLED` gates the route, not construction, so an
        // operator can flip it without restarting into different store
        // wiring. Its roll closures go unused until stage 4.
        self.healthActivities = SQLiteHealthActivityStore(database: database, bodyMassResolver: datedBodyMassResolver,
            randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
            healthVisitorsEnabled: healthVisitorsEnabled, content: workoutOutcomeContent, deliveryCreationEnabled: deliveryCreationEnabled,
            clueScrollRules: clueScrollRules, mixingEnabled: mixingEnabled, outfits: outfits)
        // Stage 4: built unconditionally, exactly like `healthActivities`
        // above; `ACTIVITY_SCORING_ENABLED` gates the answer route and the
        // settlement service, not construction.
        self.activityAnswers = SQLiteActivityAnswerStore(database: database,
            randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
            healthVisitorsEnabled: healthVisitorsEnabled, content: workoutOutcomeContent, deliveryCreationEnabled: deliveryCreationEnabled,
            clueScrollRules: clueScrollRules, mixingEnabled: mixingEnabled, bodyMassResolver: datedBodyMassResolver)
        self.activitySettlement = SQLiteActivitySettlementStore(database: database,
            randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
            healthVisitorsEnabled: healthVisitorsEnabled, content: workoutOutcomeContent, deliveryCreationEnabled: deliveryCreationEnabled,
            clueScrollRules: clueScrollRules, mixingEnabled: mixingEnabled, bodyMassResolver: datedBodyMassResolver)
        self.randomEvents = SQLiteRandomEventStore(database: database, enabled: randomEventsEnabled,
            liftingVisitorsEnabled: liftingVisitorsEnabled, healthVisitorsEnabled: healthVisitorsEnabled,
            rookVisitsEnabled: randomEventRules.rookVisitsEnabled)
        self.skillPets = SQLiteSkillPetStore(database: database)
        self.itemLog = SQLiteItemLogStore(database: database, mixingEnabled: mixingEnabled)
        self.sessionDrops = SQLiteSessionDropStore(database: database)
        self.equipmentDiscoveries = SQLiteEquipmentDiscoveryStore(database: database)
        self.shop = SQLiteShopStore(database: database, rules: shopRules, isOpen: shopOpen)
        self.reconciliation = SQLiteReconciliationStore(database: database)
        self.clueScrolls = SQLiteClueScrollStore(database: database, rules: clueScrollRules)
        self.monitoring = SQLiteMonitoringStore(
            database: database,
            thresholds: monitoringThresholds,
            reconciliationIntervalSeconds: workoutReconciliationIntervalSeconds,
            reconciliationReferenceAt: monitoringReconciliationReferenceAt,
            filesystemUsePercent: monitoringFilesystemUsePercent,
            archiveCount: monitoringArchiveCount
        )
        self.projection = SQLiteProjectionStore(database: database, bodyMassResolver: datedBodyMassResolver, deliveryCreationEnabled: deliveryCreationEnabled)
        let (catalogueSource, fallback) = Self.loadCatalogueSource(database: database)
        self.diaryCatalogueSource = catalogueSource
        self.contentFallback = fallback
        self.content = SQLiteContentStore(database: database, source: catalogueSource)
        let diaries = SQLiteDiaryStore(database: database, bodyMass: bodyMassProvider, source: catalogueSource,
            enabled: diariesEnabled, pushEnabled: diaryPushEnabled, deliveryCreationEnabled: deliveryCreationEnabled)
        self.diaries = diaries
        let liftRecords = self.liftRecords
        self.playerData = SQLitePlayerDataStore(
            database: database, provider: bodyMassProvider,
            achievements: { try diaries.achievements(in: $0, at: $1, for: $2) },
            liftMarks: { try liftRecords.marks(of: $0, at: $2, in: $1, for: $3) })
    }

    /// The latest published `content_version` row, decoded and rebuilt with
    /// `DiaryCatalogue(document:)`, or `(0, .builtIn)` when there is none or
    /// the latest row no longer builds under the running code's checker —
    /// log-only, never a boot refusal (`ServerConfiguration
    /// .logContentFallback`, called from both entrypoints, is the other
    /// half of this). "No row yet" (`fetchOne` returning `nil`) is silent —
    /// that is the ordinary pre-first-publish state. A genuine read error is
    /// not the same thing and is never swallowed: it is carried as a
    /// document-level `ContentProblem` so `logContentFallback` reports it,
    /// same as a decode or checker failure below.
    private static func loadCatalogueSource(
        database: IronroadDatabase
    ) -> (source: DiaryCatalogueSource, fallback: (version: Int, problems: [ContentProblem])?) {
        // `.builtInOrEmpty()`, not `.builtIn`, on every path here: a boot
        // must never crash on the built-in list (PR #125 review, finding
        // 10) — a later, unrelated drift between `BuiltInContent.swift` and
        // the checker logs loudly and leaves diaries unavailable instead of
        // taking a live server down in a crash loop, even with diaries off.
        let row: Row?
        do {
            row = try database.writer.read { db in
                try Row.fetchOne(db, sql: "SELECT version, body_json FROM content_version ORDER BY version DESC LIMIT 1")
            }
        } catch {
            let (builtIn, builtInProblems) = DiaryCatalogue.builtInOrEmpty()
            return (DiaryCatalogueSource(version: 0, catalogue: builtIn),
                    (0, builtInProblems + [ContentProblem(table: "document", row: "",
                        message: "Reading the published content failed: \(error)")]))
        }
        guard let row else {
            let (builtIn, builtInProblems) = DiaryCatalogue.builtInOrEmpty()
            return (DiaryCatalogueSource(version: 0, catalogue: builtIn), builtInProblems.isEmpty ? nil : (0, builtInProblems))
        }
        let version: Int = row["version"]
        let bodyJSON: String = row["body_json"]
        do {
            let document = try APIJSONCoding.decode(ContentDocument.self, from: Data(bodyJSON.utf8))
            let catalogue = try DiaryCatalogue(document: document)
            return (DiaryCatalogueSource(version: version, catalogue: catalogue), nil)
        } catch let failure as ContentCheckFailure {
            let (builtIn, builtInProblems) = DiaryCatalogue.builtInOrEmpty()
            return (DiaryCatalogueSource(version: 0, catalogue: builtIn), (version, failure.problems + builtInProblems))
        } catch {
            let (builtIn, builtInProblems) = DiaryCatalogue.builtInOrEmpty()
            return (DiaryCatalogueSource(version: 0, catalogue: builtIn),
                    (version, builtInProblems + [ContentProblem(table: "document", row: "",
                        message: "Decoding the published content failed: \(error)")]))
        }
    }

    /// The exercise list as one player's own Hevy has it, which `refresh` reads.
    public func exerciseTemplates(for player: UserID, refresh: @escaping HevyCalls.FetchExerciseTemplates)
        -> any ExerciseTemplateProviding { templatesOf(player, refresh) }

    /// The same stores behind the server's protocols. `workoutEnergyXP` fills
    /// both the XP and the timeout slot, as it does in production today.
    public var stores: ServerStores {
        ServerStores(
            ingestLedger: ingestLedger,
            skillXP: skillXP,
            workoutScores: workoutScores,
            exerciseTemplates: exerciseTemplates,
            workoutHistory: workoutHistory,
            skillLedger: skillLedger,
            equipment: equipment,
            workoutEnergyDebits: workoutEnergyDebits,
            workoutEnergyXP: workoutEnergyXP,
            workoutEnergyXPTimeouts: workoutEnergyXP,
            energyCheckSweep: workoutEnergyXP,
            bonusWeekends: bonusWeekends,
            energySnapshots: energySnapshots,
            workoutEnergyCostRevisions: workoutEnergyCostRevisions,
            workoutOutcomes: workoutOutcomes,
            kinetics: kinetics,
            notificationPreferences: notificationPreferences,
            devicePushRegistrations: devicePushRegistrations,
            notificationOutbox: notificationOutbox,
            fights: fights,
            bag: fights,
            skillDecay: skillDecay,
            decayDigest: decayDigest,
            xpLogs: xpLogs,
            journey: journey,
            collectionLog: collectionLog,
            liftRecords: liftRecords,
            liftHistoryImport: liftHistoryImport,
            strengthStandards: strengthStandards,
            derivedAwards: derivedAwards,
            healthActivities: healthActivities,
            activityAnswers: activityAnswers,
            activitySettlement: activitySettlement,
            skillPets: skillPets,
            itemLog: itemLog,
            sessionDrops: sessionDrops,
            equipmentDiscoveries: equipmentDiscoveries,
            shop: shop,
            reconciliation: reconciliation,
            clueScrolls: clueScrolls,
            randomEvents: randomEvents,
            monitoring: monitoring,
            workoutImport: workoutImport,
            projection: projection,
            bodyMass: bodyMass,
            bodyMassProvider: bodyMassProvider,
            decayPause: decayPause,
            decaySpeed: decaySpeed,
            rival: rival,
            diaries: diaries,
            content: content,
            lamps: lamps,
            whetstones: whetstones,
            mixing: mixing,
            drinking: drinking,
            signIns: signIns,
            accountDeletion: accountDeletion,
            watchKeys: watchKeys,
            usage: usage,
            loggedWorkouts: loggedWorkouts,
            activityTracks: activityTracks,
            ownRoutines: ownRoutines,
            ownExercises: ownExercises,
            trainExercises: trainExercises,
            workoutSources: workoutSources,
            playerData: playerData,
            hevyConnections: hevyConnections,
            hevyStores: hevyStores,
            friends: friends
        )
    }
}
