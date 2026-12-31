import Foundation
import IronroadCore
import Hummingbird
import Logging

extension WebhookRouter {
    /// Keep the public shorthand for clients that supply just the stores
    /// they exercise. Production assembles the groups directly.
    public static func build(
        ingest: WebhookIngestService,
        webhookPath: String,
        xpStore: any SkillXPStore,
        readAPIKey: String?,
        appWriteAPIKey: String? = nil,
        notificationWriteAPIKey: String? = nil,
        contentPublishAPIKey: String? = nil,
        operatorAPIKey: String? = nil,
        workoutHistory: (any WorkoutHistoryStore)? = nil,
        workoutHistoryConstants: WorkoutHistoryConstants = .default,
        skillLedger: (any SkillLedgerStore)? = nil,
        skillLedgerConstants: SkillLedgerConstants = .default,
        equipment: (any EquipmentStore)? = nil,
        equipmentDiscoveries: (any EquipmentDiscoveryStore)? = nil,
        collectionLog: (any CollectionLogStore)? = nil,
        // `GET /item-log` (`it-collection-log`, re-briefed 2026-09-22): the
        // OSRS-style "what have I obtained?" log. A distinct route from
        // `/collection-log` above, which despite its name is the per-lift
        // record screen (`sh-skill-records`) and keeps its old name on
        // purpose. Optional for the same reason every other read projection
        // here is: a router built without it serves the route as 503.
        itemLog: (any ItemLogStore)? = nil,
        // `GET /skills/{skill}/lifts` and `GET /workouts/{workoutID}/counts`
        // (plan 2026-09-27, decision D2). `liftHistoryEnabled` mirrors
        // `IRONROAD_LIFT_HISTORY_IMPORT`, so a disabled importer also hides
        // any history rows a previous run left behind.
        liftRecords: (any LiftRecordsStore)? = nil,
        liftHistoryEnabled: Bool = false,
        strengthStandards: (any StrengthStandardsStore)? = nil,
        bodyMass: (any BodyMassStore)? = nil,
        // `GET /decay/pause`, `POST /decay/pause` and `POST /decay/pause/end`.
        // Optional for the same reason every other read/write set here is: a
        // router built without it -- every composition before this
        // workstream -- serves all three routes as 503.
        decayPause: (any DecayPauseStore)? = nil,
        // `GET /decay/speed` and `PUT /decay/speed`, optional like the pause.
        decaySpeed: (any DecaySpeedStore)? = nil,
        rival: (any RivalProfileStore)? = nil,
        derivedAwards: (any DerivedAwardStore)? = nil,
        derivedAwardConstants: DerivedAwardConstants = .default,
        // `POST /activities/health` (stage 3). Optional for the same reason
        // `derivedAwards` above is: a router built without it serves the
        // route as 503. `activityScoringEnabled` is a second, independent
        // gate — `ACTIVITY_SCORING_ENABLED` — so an operator can switch the
        // route off without rebuilding the store graph.
        healthActivities: (any HealthActivityStore)? = nil,
        activityScoringEnabled: Bool = false,
        // `POST /activities/questions/{recordID}/answer` (stage 4 Task 7).
        // Optional for the same reason `healthActivities` above is: a router
        // built without it serves the route as 503, gated by the same
        // `activityScoringEnabled` flag.
        activityAnswers: (any ActivityAnswerStore)? = nil,
        skillPets: (any SkillPetStore)? = nil,
        // `GET /drops` and `POST /drops/{workoutID}/open`. Optional for the
        // same reason every other read/write pair here is: a router built
        // without it — every composition before `it-drop-table` — serves
        // both routes as 503.
        sessionDrops: (any SessionDropStore)? = nil,
        // Who is asking, for every player route. Nil means the shared keys
        // above answer, and whoever holds one is `owner`.
        callers: (any CallerIdentifying)? = nil,
        // Counts what each player's requests cost. Nil measures nothing.
        meter: UsageMeter? = nil,
        signIn: SignInRoutes = SignInRoutes(),
        // Nothing here gives a Watch a key unless this can.
        watchKeys: WatchKeyRoutes = WatchKeyRoutes(),
        workoutEnergyDebits: (any WorkoutEnergyDebitStore)? = nil,
        workoutEnergyDebitConstants: WorkoutEnergyDebitConstants = .default,
        // `GET /energy/workout-cost-revisions` (rules v3). A router built
        // without it serves the route as 503.
        workoutEnergyCostRevisions: (any WorkoutEnergyCostRevisionStore)? = nil,
        workoutEnergyXP: (any WorkoutEnergyXPStore)? = nil,
        bonusWeekends: (any BonusWeekendStore)? = nil,
        energySnapshots: (any RecoveryEnergySnapshotStore)? = nil,
        workoutEnergyXPConstants: WorkoutEnergyXPConstants = .default,
        workoutOutcomes: (any WorkoutOutcomeStore)? = nil,
        decayDigest: (any DecayDigestStore)? = nil,
        xpLogs: (any XPLogStore)? = nil,
        kinetics: (any KineticsStore)? = nil,
        notificationPreferences: (any NotificationPreferenceStore)? = nil,
        devicePushRegistrations: (any DevicePushRegistrationStore)? = nil,
        fights: (any FightStore)? = nil,
        bag: (any BagStore)? = nil,
        mixing: (any ItemMixStore)? = nil,
        mixingEnabled: Bool = false,
        mixingWorkoutItemIDs: Set<ItemID> = ItemRecipeBook.workoutIngredientIDs,
        // `POST /bag/drink`, behind the same switch as mixing.
        drinking: (any ItemDrinkStore)? = nil,
        // The outfits that count for lifting XP, so bag, find and skill replies
        // can say what they add. Nil says nothing.
        outfits: OutfitLadder? = nil,
        // `POST /bag/lamps/spend`. Optional for the same reason every other
        // write here is: a router built without it serves the route as 503.
        lamps: (any LampStore)? = nil,
        // `POST /bag/whetstones/use` and `GET /bag/whetstones`. Nil serves
        // both as 503.
        whetstones: (any WhetstoneStore)? = nil,
        journey: (any JourneyStore)? = nil,
        // `GET /reconciliation`'s read side. Optional for the same reason
        // every other read projection here is: a router built without it —
        // every composition before this workstream — serves the route as
        // 503.
        reconciliation: (any ReconciliationStore)? = nil,
        // `GET /shop`, `POST /shop/sell` and `POST /shop/buy`. Optional for
        // the same reason every other read/write set here is: a router
        // built without it — every composition before `wd-coins-shop` —
        // serves all three routes as 503.
        shop: (any ShopStore)? = nil,
        // `GET /quests`. Optional for the same reason every other read
        // projection here is: a router built without it — every composition
        // before `it-quests` — serves the route as 503.
        clueScrolls: (any ClueScrollStore)? = nil,
        randomEvents: (any RandomEventStore)? = nil,
        // `GET /diaries`, `POST /diaries/outings`, `POST /diaries/seen` and
        // `POST /diaries/{diary}/{tier}/claim`, `POST /diaries/tasks/:taskID
        // /strike` and `/restore`. Optional for the same reason every other
        // read/write set here is: a router built without it — every
        // composition before this workstream — serves every route as 503.
        diaries: (any DiaryStore)? = nil,
        // Has the diaries judged for an account the moment `POST
        // /awards/derived` records a mindful sitting for it, the same hook
        // `ScoringWorkoutProcessor` runs after a workout. The award's answer
        // waits for it, so it starts the judging and returns; a failure is
        // its own to log. Nil (every caller that does not pass one) means the
        // next `GET /diaries` finds it.
        diaryMaterialise: (@Sendable (Date, UserID) async -> Void)? = nil,
        // `POST /content` (Task 7). Optional so a router built without it,
        // or with no publishing key configured, serves the route as
        // `content_publishing_unavailable` rather than crashing.
        content: (any ContentStore)? = nil,
        // `GET /health/report`. Optional for the same reason every other
        // read projection here is: a router built without it — every
        // composition before `pl-monitoring` — serves the route as 503.
        monitoring: MonitoringReportBuilder? = nil,
        workoutImport: (any WorkoutImportStore)? = nil,
        workoutImportConfigured: Bool = false,
        workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy = .immediateNeutral,
        // The version new workouts are scored under without outfits, so a
        // skill's page lists the neglect bonus only while the next one would
        // earn it. With `outfits` that is `.withOutfits`, whatever this says.
        scoringVersion: ScoringVersion = .current,
        // The XP Forecast (`pr-xp-forecast-api`). Nil, or `xpForecastEnabled`
        // false, serves every `/forecast` route as 503.
        xpForecast: XPForecastService? = nil,
        xpForecastEnabled: Bool = false,
        // The TRAIN tab and the workouts logged in it. Nil says every part of
        // it is off.
        train: TrainService? = nil,
        activityTracks: (any ActivityTrackStore)? = nil,
        workoutSources: (any WorkoutSourceStore)? = nil,
        // Players' own Hevy keys. Nil takes none, and says so.
        hevyConnections: HevyConnections? = nil,
        playerData: (any PlayerDataStore)? = nil,
        // `/friends`: 503 without the store.
        friends: (any FriendStore)? = nil,
        // The seed is issued here, never chosen by the phone, so luck cannot
        // be rerolled. Injected so tests and the QA server are deterministic.
        seedGenerator: @escaping @Sendable () -> UInt64 = { UInt64.random(in: .min ... .max) },
        // The one production call site that stamps a date without an injected
        // clock is the equipment-slot update below. Injected so a QA server
        // can run every store, route and service on one shifted clock.
        now: @escaping @Sendable () -> Date = Date.init,
        logger: Logger = Logger(label: "ironroad.http")
    ) -> Router<BasicRequestContext> {
        assemble(
            ingest: ingest, webhookPath: webhookPath,
            access: .init(
                readAPIKey: readAPIKey, appWriteAPIKey: appWriteAPIKey,
                notificationWriteAPIKey: notificationWriteAPIKey, contentPublishAPIKey: contentPublishAPIKey,
                operatorAPIKey: operatorAPIKey, callers: callers, meter: meter, signIn: signIn,
                watchKeys: watchKeys
            ),
            progress: .init(
                xpStore: xpStore, skillLedger: skillLedger, skillLedgerConstants: skillLedgerConstants,
                skillPets: skillPets, decayPause: decayPause, decaySpeed: decaySpeed, decayDigest: decayDigest,
                xpLogs: xpLogs, kinetics: kinetics, scoringVersion: scoringVersion
            ),
            history: .init(
                workoutHistory: workoutHistory, workoutHistoryConstants: workoutHistoryConstants,
                liftRecords: liftRecords, liftHistoryEnabled: liftHistoryEnabled,
                strengthStandards: strengthStandards, bodyMass: bodyMass, workoutImport: workoutImport,
                workoutImportConfigured: workoutImportConfigured, workoutSources: workoutSources,
                hevyConnections: hevyConnections
            ),
            awards: .init(
                derivedAwards: derivedAwards, derivedAwardConstants: derivedAwardConstants,
                healthActivities: healthActivities, activityScoringEnabled: activityScoringEnabled,
                activityAnswers: activityAnswers, diaryMaterialise: diaryMaterialise
            ),
            energy: .init(
                workoutEnergyDebits: workoutEnergyDebits, workoutEnergyDebitConstants: workoutEnergyDebitConstants,
                workoutEnergyCostRevisions: workoutEnergyCostRevisions, workoutEnergyXP: workoutEnergyXP,
                workoutEnergyXPConstants: workoutEnergyXPConstants, bonusWeekends: bonusWeekends,
                energySnapshots: energySnapshots, workoutOutcomes: workoutOutcomes,
                workoutXPFinalizationPolicy: workoutXPFinalizationPolicy
            ),
            training: .init(
                xpForecast: xpForecast, xpForecastEnabled: xpForecastEnabled, train: train,
                activityTracks: activityTracks, playerData: playerData, friends: friends, rival: rival
            ),
            inventory: .init(
                equipment: equipment, equipmentDiscoveries: equipmentDiscoveries, collectionLog: collectionLog,
                itemLog: itemLog, sessionDrops: sessionDrops, bag: bag, mixing: mixing,
                mixingEnabled: mixingEnabled, mixingWorkoutItemIDs: mixingWorkoutItemIDs, drinking: drinking,
                outfits: outfits, lamps: lamps, whetstones: whetstones, shop: shop
            ),
            adventure: .init(
                fights: fights, journey: journey, clueScrolls: clueScrolls, randomEvents: randomEvents,
                diaries: diaries, seedGenerator: seedGenerator
            ),
            operations: .init(
                reconciliation: reconciliation, content: content, monitoring: monitoring
            ),
            notifications: NotificationRoutes(
                notificationPreferences: notificationPreferences,
                devicePushRegistrations: devicePushRegistrations
            ),
            now: now, logger: logger
        )
    }
}
