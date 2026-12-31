import Foundation
import HevyKit
import Hummingbird
import IronroadCore
import Logging
import ServiceLifecycle

/// Everything `ServerComposition` needs beyond stores: credentials, tunables
/// and account-specific values that must already be resolved before the
/// server can be built.
public struct ServerSettings: Sendable, Equatable {
    public let webhookSecret: String
    public let webhookPath: String
    /// The first of the three shared keys. Without it they are all off.
    public let readAPIKey: String?
    public let appWriteAPIKey: String?
    /// Optional because a router built without it serves no notification
    /// write routes — not what the QA server wants: it requires this
    /// credential unconditionally (`QAServerConfiguration`, delegating to
    /// production's own check) and always passes a real one
    /// (`ironroad-qa-server/Entrypoint.swift`). `nil` remains meaningful for
    /// any composition root that genuinely has no notification-writing
    /// caller.
    public let notificationWriteAPIKey: String?
    /// `POST /content` (Task 7). Optional, like `notificationWriteAPIKey`
    /// above and for the same reason: `nil` serves the route as
    /// `content_publishing_unavailable` rather than crashing, and remains
    /// meaningful for a composition root Ollie has not yet given a key.
    public let contentPublishAPIKey: String?
    /// `GET /operator/summary`, `GET /health/report` and `GET /reconciliation`.
    /// Optional: without it nothing opens the summary, and the shared read key
    /// still opens the other two.
    public let operatorAPIKey: String?
    /// Whose own keys work, beside the shared keys or without them.
    public let signIn: SignInMode
    /// `WATCH_KEYS_ENABLED`. Off, no Watch can get a key and none works.
    public let watchKeysEnabled: Bool
    /// This server's own address, which every sign-in is tied to.
    public let publicURL: String?
    /// Already resolved for the account being served.
    public let bodyMassKilograms: Double
    public let failedIngestRetryInterval: Duration
    public let workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy
    public let energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy
    public let energyChecksEnabled: Bool
    public let energyCheckIntervalSeconds: Int
    public let skillDecayPolicy: SkillDecayPolicy
    public let archiveDirectory: URL
    /// Cadence for `WorkoutReconciliationService`. Zero (or below) leaves the
    /// service unbuilt regardless of whether `ServerComposition.build`
    /// receives a `fetchWorkoutEvents` closure — see Decision 3.
    public let workoutReconciliationInterval: Duration
    /// Zero disables periodic source discovery; the QA trigger remains usable.
    public let workoutImportIntervalSeconds: Int
    /// The merchant's three configurable rules, already resolved from
    /// `ServerConfiguration.shopRules`. Validated in `ServerComposition.build`
    /// — see the finding this answers: `ShopRules.validate()` existed but was
    /// unreachable from any composition root.
    public let shopRules: ShopRules
    /// The event node's one configurable rule, already resolved from
    /// `ServerConfiguration.journeyNodeRules`. Validated in
    /// `ServerComposition.build` for the same reason `shopRules` is —
    /// `JourneyNodeRules.validate()` was otherwise unreachable from any
    /// composition root (fixer pass M5).
    public let journeyNodeRules: JourneyNodeRules
    /// `it-quests`'s odds and generation numbers (fixer pass M2+M3): the one
    /// source of truth, validated in `ServerComposition.build` beside
    /// `shopRules` and `journeyNodeRules` for the same reason theirs are, and
    /// threaded into both `SQLiteStoreSet` (the store's cap/generation) and
    /// `ScoringWorkoutProcessor` (the roll's own chance), so the two can
    /// never diverge by each reading a different `ClueScrollRules` value.
    /// Code-configured rather than an environment variable: see HANDOVER.
    public let clueScrollRules: ClueScrollRules
    /// `GET /health/report`'s named thresholds (`pl-monitoring`, Decision 5):
    /// code-configured rather than an environment variable, for the same
    /// reason `clueScrollRules` is — nine numbers are a file, not a
    /// deployment flag. Validated in `ServerComposition.build` beside the
    /// three rules above.
    public let monitoringThresholds: MonitoringThresholds
    /// Stage 3: `POST /activities/health` answers 503 unless this is true.
    /// Independent of the phone's own gate (`ScoringVersion.current.activity`).
    public let activityScoringEnabled: Bool
    /// Cadence for `ActivitySettlementService` (stage 4, Task 5). Zero (or
    /// below) leaves the service unbuilt, exactly as
    /// `workoutReconciliationInterval` does for its own service; the service
    /// is also built only while `activityScoringEnabled` is true, since
    /// nothing can be settled while no activity can ever be founded.
    public let activitySettlementInterval: Duration
    /// `IRONROAD_LIFT_HISTORY_IMPORT` (plan 2026-09-27). Unlike every flag
    /// above, unset means **on** — Ollie's 27 Sep decision is the full Hevy
    /// history with no setting. Gates both `LiftHistoryImportService` and
    /// the router's `liftHistoryEnabled`, so a disabled importer also hides
    /// any rows a previous run left behind.
    public let liftHistoryImportEnabled: Bool
    /// `IRONROAD_SCORING_VERSION`: the version new workouts are scored under.
    /// One value for the workout processor, the boot gate below and the skill
    /// page's active effects, so none of the three can disagree.
    public let scoringVersion: ScoringVersion

    public init(
        webhookSecret: String,
        webhookPath: String,
        readAPIKey: String?,
        appWriteAPIKey: String?,
        notificationWriteAPIKey: String? = nil,
        contentPublishAPIKey: String? = nil,
        operatorAPIKey: String? = nil,
        signIn: SignInMode = .off,
        watchKeysEnabled: Bool = true,
        publicURL: String? = nil,
        bodyMassKilograms: Double,
        failedIngestRetryInterval: Duration,
        energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy,
        workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy = .immediateNeutral,
        energyChecksEnabled: Bool = true,
        energyCheckIntervalSeconds: Int = 300,
        skillDecayPolicy: SkillDecayPolicy = .default,
        archiveDirectory: URL,
        workoutReconciliationInterval: Duration = .seconds(
            ServerConfiguration.Constants.default.defaultWorkoutReconciliationIntervalSeconds
        ),
        workoutImportIntervalSeconds: Int = Int(WorkoutImportConstants.default.intervalSeconds),
        shopRules: ShopRules = .default,
        journeyNodeRules: JourneyNodeRules = .default,
        clueScrollRules: ClueScrollRules = .default,
        monitoringThresholds: MonitoringThresholds = .default,
        activityScoringEnabled: Bool = false,
        activitySettlementInterval: Duration = .seconds(
            ServerConfiguration.Constants.default.defaultActivitySettlementIntervalSeconds
        ),
        liftHistoryImportEnabled: Bool = true,
        scoringVersion: ScoringVersion = .current
    ) {
        self.webhookSecret = webhookSecret
        self.webhookPath = webhookPath
        self.readAPIKey = readAPIKey
        self.appWriteAPIKey = appWriteAPIKey
        self.notificationWriteAPIKey = notificationWriteAPIKey
        self.contentPublishAPIKey = contentPublishAPIKey
        self.operatorAPIKey = operatorAPIKey
        self.signIn = signIn
        self.watchKeysEnabled = watchKeysEnabled
        self.publicURL = publicURL
        self.bodyMassKilograms = bodyMassKilograms
        self.failedIngestRetryInterval = failedIngestRetryInterval
        self.workoutXPFinalizationPolicy = workoutXPFinalizationPolicy
        self.energyXPDeadlinePolicy = energyXPDeadlinePolicy
        self.energyChecksEnabled = energyChecksEnabled
        self.energyCheckIntervalSeconds = energyCheckIntervalSeconds
        self.skillDecayPolicy = skillDecayPolicy
        self.archiveDirectory = archiveDirectory
        self.workoutReconciliationInterval = workoutReconciliationInterval
        self.workoutImportIntervalSeconds = workoutImportIntervalSeconds
        self.shopRules = shopRules
        self.journeyNodeRules = journeyNodeRules
        self.clueScrollRules = clueScrollRules
        self.monitoringThresholds = monitoringThresholds
        self.activityScoringEnabled = activityScoringEnabled
        self.activitySettlementInterval = activitySettlementInterval
        self.liftHistoryImportEnabled = liftHistoryImportEnabled
        self.scoringVersion = scoringVersion
    }
}

/// Scoring was asked for a lift logged in Ironroad that this player never sent.
public struct LoggedWorkoutNotStored: Error, Equatable {
    public let workoutID: String
}

/// Wires stores and settings into a running server's dependency graph.
///
/// This reproduces every line of `Entrypoint.swift`'s wiring, extracted here
/// so a production entrypoint and a QA entrypoint build the identical graph
/// from different concrete stores and can never drift apart. Constructing the
/// `Application` is deliberately not here: address and TLS belong to each
/// entrypoint, not to the composition they both share.
///
/// Review finding 15 (PR #187, 28 Sep 2026): Hevy founding is gated by the
/// activity rules of the version new workouts are scored under
/// (`ServerSettings.scoringVersion`); the settlement sweep, the Health route
/// and the answer route are gated by the independent
/// `ACTIVITY_SCORING_ENABLED` environment flag. A server on a version with
/// activity rules without the flag would found and credit Hevy activities with
/// no way to settle, answer or sweep them.
public enum ServerCompositionError: Error, Equatable {
    case activityScoringVersionAheadOfFlag
}

extension ServerSettings {
    /// The boot gate `ServerComposition.build` applies (review finding 15):
    /// refuses settings whose `activityScoringEnabled` is false while the
    /// version they score under carries activity rules (`scoringVersion` asks
    /// about another one, for a test). A named function rather than
    /// an inline guard so each entrypoint's settings can be checked by a
    /// test against the very rule boot applies, without composing a server
    /// (`QAServerConfigurationTests.activityScoringGate`: the QA server once
    /// dropped this flag and could not start on master).
    public func validateActivityScoringGate(
        scoringVersion: ScoringVersion? = nil
    ) throws {
        guard (scoringVersion ?? self.scoringVersion).activity == nil || activityScoringEnabled else {
            throw ServerCompositionError.activityScoringVersionAheadOfFlag
        }
    }
}

/// Not `Sendable`: it holds `router`, a class, and is meant to be consumed
/// once on the entrypoint's own task.
public struct ServerComposition {
    public let router: Router<BasicRequestContext>
    public let ingest: WebhookIngestService
    /// QA revision affordances and reconciliation share the ingest gate.
    public let scoringProcessor: ScoringWorkoutProcessor
    public let services: [any Service]
    public let runner: DetachedBackgroundRunner
    public let recoveredWorkoutIDs: [String]
    public let workoutImport: WorkoutImportService?
    let othersLifts: OthersLifts?

    public static func build(
        stores: ServerStores,
        settings: ServerSettings,
        fetchWorkout: @escaping @Sendable (String) async throws -> HevyWorkout,
        currentUser: any CurrentUserResolving,
        // Built by the entrypoint rather than here: constructing the APNs
        // pool can fail, and exiting on that failure is entrypoint policy,
        // exactly as the recovery `exit(74)` is. Nil when push is disabled.
        pushDelivery: (any Service)? = nil,
        // Nil for the QA server, which gets no reconciliation service — see
        // Decision 3. Production passes `client.workoutEvents`.
        fetchWorkoutEvents: (
            @Sendable (Date, Int, Int) async throws -> HevyPage<HevyWorkoutEvent>
        )? = nil,
        fetchWorkouts: WorkoutImportService.FetchPage? = nil,
        // Players' own Hevy keys. Nil (no `HEVY_KEY_ENCRYPTION_KEY_BASE64`, and
        // always the QA server) takes none and reads nobody's but the owner's.
        hevyConnections: HevyConnections? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        // `nt-diary-notices` review (PR #240): whether to build the
        // post-score-commit diary hook at all. Both default false, so a
        // caller that does not pass them (the QA server, today) gets no
        // hook — the same "off unless explicitly wired" default every other
        // flag on this type follows.
        diariesEnabled: Bool = false,
        diaryPushEnabled: Bool = false,
        // The XP Forecast service, built by the entrypoint (it needs the
        // Hevy client); nil, or the flag off, serves `/forecast` as 503.
        xpForecast: XPForecastService? = nil,
        xpForecastEnabled: Bool = false,
        // The parts of Train that are switched on. They use the forecast's
        // service whether or not the forecast itself is.
        trainParts: Set<TrainPart> = [],
        rookWagers: (any RookWagerStore)? = nil,
        mixingEnabled: Bool = false,
        // `it-progression-contracts`: the gear engine's outfits; nil (the
        // default) scores every workout as before.
        outfits: OutfitLadder? = nil,
        // `pr-xp-forecast-nudges`: where planner nudges are recorded; nil
        // (the default, and the flag off) runs no nudge service.
        xpForecastNudges: (any XPForecastNudgeStore)? = nil,
        // The one call to Apple that signing in needs. Without it nobody can.
        fetchAppleKeys: ApplePublicKeys.Transport? = nil,
        // Has Apple forget a player who deletes their account. Nil if this
        // server has no key to ask with; the deletion does not need it.
        appleRemoval: AppleRemoval? = nil,
        // The outside check's one GET, built by the entrypoint because this
        // library has no HTTP client. Nil (no `HEALTH_HEARTBEAT_URL`, and
        // always the QA server) runs no heartbeat.
        sendHealthHeartbeat: HealthHeartbeatService.Send? = nil,
        // `pl-dev-forwarder`. Nil (either of its two secrets missing, and
        // always the QA server) copies nothing anywhere.
        devServer: DevServer? = nil,
        logger: Logger
    ) async throws -> ServerComposition {
        // `ShopRules.validate()` had no caller anywhere in production before
        // this: an operator's `IRONROAD_SHOP_*` misconfiguration would boot
        // clean and stay silently wrong. `ServerConfiguration.fromEnvironment`
        // already bounds each field individually, so this should never
        // actually throw — it is the same belt-and-braces reasoning
        // `ShopTransactionRefusal.invalidQuantity` documents at the store
        // layer, kept here rather than relied upon there.
        try settings.shopRules.validate()
        // Same reasoning, for the event node's one configurable rule
        // (fixer pass M5): `JourneyNodeRules.validate()` existed but had no
        // caller in production either.
        try settings.journeyNodeRules.validate()
        // Same reasoning again, for `it-quests`'s own rules (fixer pass
        // M2+M3): `ClueScrollRules.validate()` existed but had no caller in
        // production either, so a bad value would boot clean and stay
        // silently wrong.
        try settings.clueScrollRules.validate()
        // Same reasoning again, for `pl-monitoring`'s own thresholds:
        // `MonitoringThresholds.validate()` existed but had no caller in
        // production either.
        try settings.monitoringThresholds.validate()
        // The node-kind mirror itself (fixer pass L7): belt-and-braces,
        // since `Journey.Constants.default` is the only value ever built
        // today and `WorldMapRegionTests.journeyMirrorsTheNodeKinds` already
        // pins it against the authored map.
        try Journey.Constants.default.validate()
        // See `ServerCompositionError`'s own doc comment (review finding 15).
        try settings.validateActivityScoringGate()

        let runner = DetachedBackgroundRunner()
        // `pl-account-usage`. The one player's background work is counted as
        // theirs; what is done for everyone at once is the server's own.
        let meter = stores.usage.map { _ in UsageMeter() }

        // `nt-diary-notices` review (PR #240): built only when both flags
        // are on. Diaries already record their own announced-at state on
        // the next `GET /diaries` regardless of this hook
        // (`SQLiteDiaryStore.materialise`), so with `diariesEnabled` false
        // there is nothing for it to do but log an error on every single
        // workout (`stores.diaries` self-gates by throwing `.unavailable`),
        // and with `diaryPushEnabled` false it would only be a pointless
        // diary write taken under the scoring lock's serialization gate for
        // a push nobody will send. Nil (every caller that does not pass
        // both flags, e.g. the QA server) means no diary work runs here at
        // all, exactly as before this feature existed.
        //
        // The closure here is the same hook for a mindful award, which
        // arrives through the API rather than the webhook, so its route
        // hands over the account it recorded the award for. A workout is
        // already scored in the background; an award has a phone waiting for
        // its answer, so its judging is handed to the runner. One cut short
        // loses nothing: the next judging finds the same sitting.
        let judgesDiaries = diariesEnabled && diaryPushEnabled
        let mindfulAwardMaterialise: (@Sendable (Date, UserID) async -> Void)?
        if judgesDiaries {
            mindfulAwardMaterialise = { date, user in
                await runner.run {
                    do {
                        _ = try await stores.diaries?.diaries(at: date, for: user)
                    } catch {
                        logger.error("Diary materialisation after a mindful award failed; the award still recorded", metadata: [
                            "errorType": .string(String(reflecting: type(of: error)))
                        ])
                    }
                }
            }
        } else {
            mindfulAwardMaterialise = nil
        }

        let player = try currentUser.user(origin: .webhookDelivery)
        // The one place that says whose workouts are copied: the owner's. All
        // that comes from the server's own Hevy is `player`'s, whose key it is.
        // What others lift, and what their own keys bring in, is scored in
        // `HevyAssembly.others`, which copies nothing, so theirs stays here.
        let assembly = HevyAssembly(stores: stores, settings: settings, ownPlayer: player, judgesDiaries: judgesDiaries,
                                    mixingEnabled: mixingEnabled, outfits: outfits, meter: meter, now: now, logger: logger)
        let playerTemplates = assembly.templates(reading: hevyConnections)
        let scoring = assembly.scoring(
            for: player, with: PlayerHevyStores(ingestLedger: stores.ingestLedger, workoutScores: stores.workoutScores),
            templates: stores.playerTemplates.provider(for: player), runner: runner, fetchWorkout: fetchWorkout,
            copyingTo: player == .owner ? devServer : nil)
        let (processor, ingest) = (scoring.processor, scoring.ingest)
        let failedRetryService = assembly.retry(scoring)
        let energyXPTimeoutService = RecoveryEnergyXPTimeoutService(
            store: stores.workoutEnergyXPTimeouts,
            policy: settings.energyXPDeadlinePolicy,
            now: now,
            logger: logger
        )

        // Hevy has already received a 200 for these rows, so it will not
        // redeliver them. Reclaim and schedule them before opening the HTTP
        // listener; a simultaneous webhook can then only see `inFlight`.
        let recoveredWorkoutIDs = try await ingest.recoverPendingWorkouts()
        if !recoveredWorkoutIDs.isEmpty {
            logger.warning("Scheduled interrupted workout ingests", metadata: [
                "count": .stringConvertible(recoveredWorkoutIDs.count)
            ])
        }

        // A lift logged here is stored and then claimed, so one that was stored
        // as the server stopped has no ledger row for the recovery to find.
        if let unclaimed = try await stores.loggedWorkouts?.unclaimed(for: player), !unclaimed.isEmpty {
            logger.warning("Scoring logged workouts left unclaimed", metadata: ["count": .stringConvertible(unclaimed.count)])
            await runner.run { for workoutID in unclaimed { _ = await ingest.submitLogged(workoutID: workoutID) } }
        }

        // Named once here (fixer pass M3) rather than re-derived at the
        // reconciliation-service block below, so `/health/report`'s own
        // `reconciliationStale` signal — built independently of this
        // condition, since `SQLiteMonitoringStore` is constructed before
        // this function ever runs — can never disagree with it: a positive
        // interval whose service is not actually built further down must
        // not read as "configured" to the route. Repeats exactly the guard
        // `WorkoutReconciliationService` is built behind, further down.
        let reconciliationConfigured = stores.reconciliation != nil
            && fetchWorkoutEvents != nil
            && settings.workoutReconciliationInterval > .zero
        // One for the report route and the heartbeat below.
        let players = stores.signIns.map { store in { @Sendable () async throws -> [UserID] in try await store.players() } }

        // Everybody else's queues: for the lifts they log here, and for what
        // `HevyPlayersService` finds in their own Hevy.
        let othersLifts = assembly.others(EveryPlayer(player, open: players), hevy: hevyConnections, runner: runner)
        try await othersLifts?.recover()

        let monitoring = stores.monitoring.map {
            MonitoringReportBuilder(
                store: $0,
                players: players,
                thresholds: settings.monitoringThresholds,
                reconciliationConfigured: reconciliationConfigured,
                logger: logger
            )
        }

        let importConfigured = stores.workoutImport != nil && fetchWorkouts != nil
            && settings.workoutImportIntervalSeconds > 0
        let workoutImport: WorkoutImportService?
        if let importStore = stores.workoutImport, let fetchWorkouts {
            let user = try currentUser.user(origin: .backgroundService)
            if importConfigured {
                // Anchor first connection before accepting HTTP traffic. A
                // restart or rotated API key must not restart bootstrap.
                _ = try await importStore.connect(at: now(), for: user)
            }
            workoutImport = assembly.workoutImport(
                for: user, store: importStore, scoring: scoring, fetchWorkouts: fetchWorkouts, fetchWorkout: fetchWorkout)
        } else {
            workoutImport = nil
        }

        // The counting-only Hevy history importer (plan 2026-09-27). Reuses
        // `fetchWorkouts` and `fetchWorkout` — the same sources
        // `workoutImport` reads — so the QA server's fixture stash serves it
        // too, never Hevy.
        let liftHistoryImportConfigured = stores.liftHistoryImport != nil && fetchWorkouts != nil
            && settings.liftHistoryImportEnabled
        let liftHistoryImport: LiftHistoryImportService?
        if let liftHistoryImportStore = stores.liftHistoryImport, let fetchWorkouts, liftHistoryImportConfigured {
            let user = try currentUser.user(origin: .backgroundService)
            liftHistoryImport = assembly.liftHistoryImport(
                for: user, store: liftHistoryImportStore, fetchWorkouts: fetchWorkouts, fetchWorkout: fetchWorkout)
        } else {
            liftHistoryImport = nil
        }

        // Switched off is the same to both as having nowhere to keep a key.
        let watchKeys = settings.watchKeysEnabled ? stores.watchKeys : nil
        let callers = ServerCallers(
            shared: settings.readAPIKey.map {
                SharedKeyCallers(authenticator: AppAuthenticator(
                    readAPIKey: $0, appWriteAPIKey: settings.appWriteAPIKey,
                    notificationWriteAPIKey: settings.notificationWriteAPIKey))
            },
            signIn: settings.signIn, store: stores.signIns, watchKeys: watchKeys, runner: runner, now: now, logger: logger
        )

        var train: TrainService?
        if let xpForecast, let loggedWorkouts = stores.loggedWorkouts {
            train = TrainService(forecasts: xpForecast, workouts: loggedWorkouts, history: stores.workoutHistory,
                                 templates: playerTemplates, library: stores.trainExercises,
                                 countsHistory: settings.liftHistoryImportEnabled, parts: trainParts, ownRoutines: stores.ownRoutines,
                                 ownExercises: stores.ownExercises,
                                 records: stores.liftRecords, historyEnabled: settings.liftHistoryImportEnabled, others: othersLifts,
                                 rookWagers: rookWagers, now: now)
        }
        // Planning offers the ready-made routines to whom TRAIN does.
        var planning = xpForecast
        if let train { planning?.offersStarters = { train.parts(for: $0)[.lift] } }

        let router = WebhookRouter.assemble(
            ingest: ingest, webhookPath: settings.webhookPath,
            access: .init(
                readAPIKey: settings.readAPIKey, appWriteAPIKey: settings.appWriteAPIKey,
                notificationWriteAPIKey: settings.notificationWriteAPIKey,
                contentPublishAPIKey: settings.contentPublishAPIKey, operatorAPIKey: settings.operatorAPIKey,
                callers: callers, meter: meter,
                signIn: SignInRoutes(mode: settings.signIn, publicURL: settings.publicURL, transport: fetchAppleKeys,
                                     store: stores.signIns, deletions: stores.accountDeletion, removal: appleRemoval,
                                     runner: runner, now: now, logger: logger),
                watchKeys: WatchKeyRoutes(store: watchKeys, now: now, logger: logger)
            ),
            progress: .init(
                xpStore: stores.skillXP, skillLedger: stores.skillLedger, skillLedgerConstants: .default,
                skillPets: stores.skillPets, decayPause: stores.decayPause, decaySpeed: stores.decaySpeed,
                decayDigest: stores.decayDigest, xpLogs: stores.xpLogs, kinetics: stores.kinetics,
                scoringVersion: settings.scoringVersion
            ),
            history: .init(
                workoutHistory: stores.workoutHistory, workoutHistoryConstants: .default,
                liftRecords: stores.liftRecords, liftHistoryEnabled: settings.liftHistoryImportEnabled,
                strengthStandards: stores.strengthStandards, bodyMass: stores.bodyMass,
                workoutImport: stores.workoutImport, workoutImportConfigured: importConfigured,
                workoutSources: stores.workoutSources, hevyConnections: hevyConnections
            ),
            awards: .init(
                derivedAwards: stores.derivedAwards, derivedAwardConstants: .default,
                healthActivities: stores.healthActivities, activityScoringEnabled: settings.activityScoringEnabled,
                activityAnswers: stores.activityAnswers, diaryMaterialise: mindfulAwardMaterialise
            ),
            energy: .init(
                workoutEnergyDebits: stores.workoutEnergyDebits, workoutEnergyDebitConstants: .default,
                workoutEnergyCostRevisions: stores.workoutEnergyCostRevisions,
                workoutEnergyXP: stores.workoutEnergyXP, workoutEnergyXPConstants: .default,
                bonusWeekends: stores.bonusWeekends, energySnapshots: stores.energySnapshots,
                workoutOutcomes: stores.workoutOutcomes,
                workoutXPFinalizationPolicy: settings.workoutXPFinalizationPolicy
            ),
            training: .init(
                xpForecast: planning, xpForecastEnabled: xpForecastEnabled, train: train,
                activityTracks: stores.activityTracks, playerData: stores.playerData, friends: stores.friends,
                rival: stores.rival
            ),
            inventory: .init(
                equipment: stores.equipment, equipmentDiscoveries: stores.equipmentDiscoveries,
                collectionLog: stores.collectionLog, itemLog: stores.itemLog, sessionDrops: stores.sessionDrops,
                bag: stores.bag, mixing: stores.mixing, mixingEnabled: mixingEnabled,
                mixingWorkoutItemIDs: ItemRecipeBook.workoutIngredientIDs, drinking: stores.drinking,
                outfits: outfits, lamps: stores.lamps, whetstones: stores.whetstones, shop: stores.shop
            ),
            adventure: .init(
                fights: stores.fights, journey: stores.journey, clueScrolls: stores.clueScrolls,
                randomEvents: stores.randomEvents, diaries: stores.diaries,
                seedGenerator: { UInt64.random(in: .min ... .max) }
            ),
            operations: .init(
                reconciliation: stores.reconciliation, content: stores.content, monitoring: monitoring
            ),
            notifications: NotificationRoutes(
                notificationPreferences: stores.notificationPreferences,
                devicePushRegistrations: stores.devicePushRegistrations
            ),
            now: now, logger: logger
        )

        // ServiceLifecycle shuts services down in reverse order. Keep the
        // delivery consumer before the Energy producer so terminalisation
        // stops first and the outbox can drain its last durable intents.
        // The first in the list is the last to stop, so the last count to be
        // saved has everything in it.
        var services: [any Service] = []
        if let meter, let usage = stores.usage {
            services.append(UsageRecordingService(meter: meter, store: usage, now: now, logger: logger))
        }
        services.append(failedRetryService)
        if let othersLifts {
            services.append(FailedWorkoutRetryService(
                interval: settings.failedIngestRetryInterval, retry: { try await othersLifts.retry() },
                sleep: { try await Task.sleep(for: $0) }, logger: logger))
        }
        if let pushDelivery {
            services.append(pushDelivery)
        }
        services.append(energyXPTimeoutService)
        if settings.energyChecksEnabled, settings.energyCheckIntervalSeconds > 0,
           let sweepStore = stores.energyCheckSweep {
            services.append(RecoveryEnergyCheckService(store: sweepStore,
                intervalSeconds: settings.energyCheckIntervalSeconds, now: now, logger: logger))
        }
        if importConfigured, let workoutImport {
            services.append(workoutImport)
        }
        if liftHistoryImportConfigured, let liftHistoryImport {
            services.append(liftHistoryImport)
        }

        // Decay, settlement and the notices are worked out for every open
        // account in turn. The readers of Hevy above are the server's own
        // player's, and `HevyPlayersService` runs everybody else's.
        let signIns = stores.signIns
        let everyPlayer = EveryPlayer(
            try currentUser.user(origin: .backgroundService),
            open: players,
            meter: meter
        )

        // Optional so a router built without a decay store — every
        // existing composition before this workstream, and any future one
        // that has no need of Atrophy — serves exactly as it did before.
        if let skillDecayStore = stores.skillDecay {
            let skillDecayService = SkillDecayService(
                store: skillDecayStore,
                digest: stores.decayDigest,
                xpLogs: stores.xpLogs,
                players: everyPlayer,
                policy: settings.skillDecayPolicy,
                now: now,
                logger: logger
            )
            services.append(skillDecayService)
        }

        if let xpLogs = stores.xpLogs {
            services.append(XPLogService(store: xpLogs, players: everyPlayer, now: now, logger: logger))
        }

        // Whether or not sign-in is on: what the database holds runs out all
        // the same.
        if let signIns {
            services.append(AccountUpkeepService(store: signIns, deletions: stores.accountDeletion, now: now, logger: logger))
        }

        if let bonusWeekends = stores.bonusWeekends {
            services.append(BonusWeekendService(store: bonusWeekends, players: everyPlayer, now: now, logger: logger))
        }

        // Planner nudges need the forecast itself to be on.
        if xpForecastEnabled, let xpForecast, let xpForecastNudges {
            services.append(XPForecastNudgeService(
                planner: XPForecastNudgePlanner(forecasts: xpForecast), store: xpForecastNudges,
                players: everyPlayer, now: now, logger: logger))
        }

        // Both a store and a fetch closure are required, and the interval
        // must be positive — `0` is the documented disable switch (Decision
        // 3). The QA server passes neither, so it gets no service.
        // `reconciliationConfigured` above already names this exact
        // condition for the route; kept as an explicit `if let` here too so
        // the service itself gets the unwrapped store and closure.
        if let reconciliationStore = stores.reconciliation,
           let fetchWorkoutEvents,
           settings.workoutReconciliationInterval > .zero {
            services.append(assembly.reconciliation(
                for: try currentUser.user(origin: .backgroundService), store: reconciliationStore, scoring: scoring,
                fetchWorkoutEvents: fetchWorkoutEvents))
        }

        // Everybody else's Hevy, with the key each of them gave.
        if let hevyConnections, let othersLifts {
            services.append(HevyPlayersService(
                connections: hevyConnections,
                makeWork: { reader in
                    guard let queue = await othersLifts.queue(for: reader.user) else { throw HevyConnectionRefusal.ownersIsASetting }
                    return assembly.work(for: reader, on: queue)
                },
                logger: logger))
        }

        // Nothing can ever be founded while the flag is off, so the sweep is
        // built only when both this and the interval are positive — the
        // sweep would otherwise always find zero due activities, which is
        // harmless but pointless background traffic. An arrival, a link or an
        // answer that completes an activity always settles it inline
        // regardless of whether this service is built at all: the sweep is
        // for one that waited for its workout's Energy, and for XP still paid
        // for an activity that an older server deleted.
        if let activitySettlementStore = stores.activitySettlement,
           settings.activityScoringEnabled,
           settings.activitySettlementInterval > .zero {
            let activitySettlementService = ActivitySettlementService(
                store: activitySettlementStore,
                players: everyPlayer,
                interval: settings.activitySettlementInterval,
                now: now,
                logger: logger
            )
            services.append(activitySettlementService)
        }

        if let monitoring, let sendHealthHeartbeat {
            services.append(HealthHeartbeatService(
                monitoring: monitoring,
                user: try currentUser.user(origin: .backgroundService),
                send: sendHealthHeartbeat,
                now: now,
                logger: logger
            ))
        }

        return ServerComposition(
            router: router,
            ingest: ingest,
            scoringProcessor: processor,
            services: services,
            runner: runner,
            recoveredWorkoutIDs: recoveredWorkoutIDs,
            workoutImport: workoutImport,
            othersLifts: othersLifts
        )
    }
}
