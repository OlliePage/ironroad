import IronroadCore

/// Every store `ServerComposition` needs to wire a server together.
///
/// `IronroadPersistence` depends on `IronroadServer`, never the reverse, so
/// this type can name only store *protocols* — never a concrete `SQLite*`
/// type. Production assembles this from SQLite-backed stores; a QA server
/// assembles it from stores that run on an injected clock. Both hand the
/// identical shape to `ServerComposition`, so neither wiring can drift from
/// the other.
public struct ServerStores: Sendable {
    public let ingestLedger: any IngestLedger
    public let skillXP: any SkillXPStore
    public let workoutScores: any WorkoutScoreStore
    public let exerciseTemplates: any ExerciseTemplateProviding
    public let workoutHistory: any WorkoutHistoryStore
    public let skillLedger: any SkillLedgerStore
    public let equipment: any EquipmentStore
    public let workoutEnergyDebits: any WorkoutEnergyDebitStore
    /// `GET /energy/workout-cost-revisions`. Optional: a router built
    /// without it serves the route as 503.
    public let workoutEnergyCostRevisions: (any WorkoutEnergyCostRevisionStore)?
    public let bonusWeekends: (any BonusWeekendStore)?
    public let energySnapshots: (any RecoveryEnergySnapshotStore)?
    public let workoutEnergyXP: any WorkoutEnergyXPStore
    public let energyCheckSweep: (any RecoveryEnergyCheckSweepStore)?
    public let workoutEnergyXPTimeouts: any WorkoutEnergyXPTimeoutStore

    // The notification stores arrived on master while this composition was
    // being built. They are optional because `WebhookRouter.build` declares
    // them optional: a router built without them simply serves no
    // notification routes, which is what the QA server and every existing
    // test want. Production supplies all four.
    public let kinetics: (any KineticsStore)?
    public let workoutOutcomes: (any WorkoutOutcomeStore)?
    public let notificationPreferences: (any NotificationPreferenceStore)?
    public let devicePushRegistrations: (any DevicePushRegistrationStore)?
    public let notificationOutbox: (any NotificationOutbox)?

    // Fights and the bag are optional for the same reason the notification
    // stores are: a router built without them serves those routes as 503.
    public let fights: (any FightStore)?
    public let mixing: (any ItemMixStore)?
    public let drinking: (any ItemDrinkStore)?
    public let bag: (any BagStore)?

    // Atrophy touches no route at all — `GET /skills` reads `skillXP` alone,
    // and the decayed sum it now reports comes from `skillXP.totals` having
    // already joined this store's rows in. This is optional purely so
    // `ServerComposition` can skip building `SkillDecayService` when it is
    // nil, exactly the pattern `pushDelivery` already uses for an optional
    // background service.
    public let skillDecay: (any SkillDecayStore)?
    public let decayDigest: (any DecayDigestStore)?
    public let xpLogs: (any XPLogStore)?
    // Same reason again: a router built without the journey store serves
    // both journey routes as 503.
    public let journey: (any JourneyStore)?
    /// The collection log's read projection. Optional so a router built for
    /// tests or an older composition still serves; the route answers 503.
    public let collectionLog: (any CollectionLogStore)?
    /// `GET /skills/{skill}/lifts` and `GET /workouts/{workoutID}/counts`
    /// (plan 2026-09-27). Same reason again: optional so a router built
    /// without it serves both routes as 503.
    public let liftRecords: (any LiftRecordsStore)?
    /// The counting-only Hevy history importer's durable state, so
    /// `ServerComposition` can build `LiftHistoryImportService` alongside
    /// `workoutImport` when it exists.
    public let liftHistoryImport: (any LiftHistoryImportStore)?
    /// The strength standards read projection. Same reason: optional so an
    /// older composition still serves, with the route answering 503.
    public let strengthStandards: (any StrengthStandardsStore)?
    /// `POST /awards/derived`'s write store. Same reason again: optional so
    /// a router built without it serves the route as 503.
    public let derivedAwards: (any DerivedAwardStore)?
    /// `POST /activities/health`'s write store. Same reason again: optional
    /// so a router built without it serves the route as 503; the route
    /// itself is also gated by `activityScoringEnabled`.
    public let healthActivities: (any HealthActivityStore)?
    /// `POST /activities/questions/{recordID}/answer` (stage 4 Task 7). Same
    /// reason again: optional so a router built without it serves the route
    /// as 503; the route itself is also gated by `activityScoringEnabled`.
    public let activityAnswers: (any ActivityAnswerStore)?
    /// The settlement sweep's store (stage 4 Task 5). Optional so
    /// `ServerComposition` can skip building `ActivitySettlementService` when
    /// it is nil, exactly the pattern `skillDecay` already uses.
    public let activitySettlement: (any ActivitySettlementStore)?
    /// `GET /pets`'s read projection. Same reason again: optional so a
    /// router built without it serves the route as 503.
    public let skillPets: (any SkillPetStore)?
    /// `GET /item-log`'s read projection (`it-collection-log`, re-briefed
    /// 2026-09-22). Same reason again: optional so a router built without it
    /// serves the route as 503.
    public let itemLog: (any ItemLogStore)?
    /// `GET /drops` and `POST /drops/{workoutID}/open`. Same reason again:
    /// optional so a router built without it serves both routes as 503.
    public let sessionDrops: (any SessionDropStore)?
    public let equipmentDiscoveries: (any EquipmentDiscoveryStore)?
    /// `GET /shop`, `POST /shop/sell` and `POST /shop/buy`. Same reason
    /// again: optional so a router built without it serves all three as 503.
    public let shop: (any ShopStore)?
    /// `GET /reconciliation`. Same reason again: optional so a router built
    /// without it serves the route as 503, and so `ServerComposition` can
    /// skip building `WorkoutReconciliationService` when it is nil.
    public let reconciliation: (any ReconciliationStore)?
    /// `GET /quests`. Same reason again: optional so a router built without
    /// it serves the route as 503.
    public let randomEvents: (any RandomEventStore)?
    public let clueScrolls: (any ClueScrollStore)?
    /// `GET /health/report`. Same reason again: optional so a router built
    /// without it serves the route as 503, and so composition roots that
    /// never gather monitoring measurements need change nothing.
    public let monitoring: (any MonitoringStore)?
    public let workoutImport: (any WorkoutImportStore)?
    /// `POST /dev/projection/replay` (QA server only) and every trigger a
    /// later task wires (a Hevy edit or delete, a weigh-in, `rescore`).
    /// Optional for the same reason every store since `workoutOutcomes` is:
    /// a composition built without it simply has no replay path yet.
    public let projection: (any ProjectionStore)?
    public let bodyMass: (any BodyMassStore)?
    public let bodyMassProvider: (any BodyMassProviding)?
    /// `GET /decay/pause`, `POST /decay/pause` and `POST /decay/pause/end`.
    /// Same reason again: optional so a router built without it serves all
    /// three routes as 503.
    public let decayPause: (any DecayPauseStore)?
    /// `GET /decay/speed` and `PUT /decay/speed`, optional for the same reason.
    public let decaySpeed: (any DecaySpeedStore)?
    public let rival: (any RivalProfileStore)?
    /// `GET /diaries`, `POST /diaries/outings`, `POST /diaries/seen` and
    /// `POST /diaries/{diary}/{tier}/claim`. Same reason again: optional so a
    /// router built without it serves all four routes as 503.
    public let diaries: (any DiaryStore)?
    /// `POST /content` (Task 7). Optional so a router built without it
    /// serves the route as 503; unlike `diaries`, a concrete store set builds
    /// this whether or not diaries are enabled, since Ollie can publish and
    /// rehearse a list before `DIARIES_ENABLED` is ever flipped on.
    public let content: (any ContentStore)?
    /// `POST /bag/lamps/spend`. Same reason again: optional so a router
    /// built without it serves the route as 503.
    public let lamps: (any LampStore)?
    /// `POST /bag/whetstones/use` and `GET /bag/whetstones`. Nil serves both as 503.
    public let whetstones: (any WhetstoneStore)?
    /// Lifting workouts made in Ironroad (`in-train-log`). Without it the
    /// server takes none, and asks Hevy for every workout as it always did.
    public let loggedWorkouts: (any LoggedWorkoutStore)?
    /// Every ten seconds of a recorded run. Nil serves its routes as 503.
    public let activityTracks: (any ActivityTrackStore)?
    /// The routines a player made in Ironroad (`TrainService`).
    public let ownRoutines: (any OwnRoutineStore)?
    /// The exercises a player made in Ironroad. Nil serves their routes as 503.
    public let ownExercises: (any OwnExerciseStore)?
    /// Every exercise for a workout to choose from. Nil serves its route as 503.
    public let trainExercises: (any TrainExerciseStore)?
    /// `GET` and `PUT /workout-sources`. Nil serves both as 503, and Hevy is on.
    public let workoutSources: (any WorkoutSourceStore)?
    /// Deleting one kind of a player's information. Nil serves its routes as 503.
    public let playerData: (any PlayerDataStore)?
    /// The keys players have given to their own Hevy. Nil, or a server with no
    /// secret to seal them with, takes nobody's.
    public let hevyConnections: (any HevyConnectionStore)?
    /// What scores the workouts of anybody but the server's own player, from
    /// their own Hevy or logged in Ironroad. Nil keeps lifting in Train to that
    /// one (`TrainService.parts(for:)`), and gives nobody else's key a reader.
    public let hevyStores: (@Sendable (UserID) -> PlayerHevyStores)?
    /// Everybody who plays (`/friends`). Nil serves both its routes as 503.
    public let friends: (any FriendStore)?
    public let signIns: (any SignInStore)?
    /// `POST /account/delete`, and finishing what one began. Without it nobody
    /// can delete their account from the app.
    public let accountDeletion: (any AccountDeletionStore)?
    /// `POST` and `DELETE /watch/key`, and every request made with such a key.
    /// Without it a Watch has none, as with `WATCH_KEYS_ENABLED` off.
    public let watchKeys: (any WatchKeyStore)?
    /// Where what each account costs is kept. Without it nothing is measured.
    public let usage: (any UsageStore)?

    public init(
        ingestLedger: any IngestLedger,
        skillXP: any SkillXPStore,
        workoutScores: any WorkoutScoreStore,
        exerciseTemplates: any ExerciseTemplateProviding,
        workoutHistory: any WorkoutHistoryStore,
        skillLedger: any SkillLedgerStore,
        equipment: any EquipmentStore,
        workoutEnergyDebits: any WorkoutEnergyDebitStore,
        workoutEnergyXP: any WorkoutEnergyXPStore,
        workoutEnergyXPTimeouts: any WorkoutEnergyXPTimeoutStore,
        energyCheckSweep: (any RecoveryEnergyCheckSweepStore)? = nil,
        bonusWeekends: (any BonusWeekendStore)? = nil,
        energySnapshots: (any RecoveryEnergySnapshotStore)? = nil,
        workoutEnergyCostRevisions: (any WorkoutEnergyCostRevisionStore)? = nil,
        workoutOutcomes: (any WorkoutOutcomeStore)? = nil,
        kinetics: (any KineticsStore)? = nil,
        notificationPreferences: (any NotificationPreferenceStore)? = nil,
        devicePushRegistrations: (any DevicePushRegistrationStore)? = nil,
        notificationOutbox: (any NotificationOutbox)? = nil,
        fights: (any FightStore)? = nil,
        bag: (any BagStore)? = nil,
        skillDecay: (any SkillDecayStore)? = nil,
        decayDigest: (any DecayDigestStore)? = nil,
        xpLogs: (any XPLogStore)? = nil,
        journey: (any JourneyStore)? = nil,
        collectionLog: (any CollectionLogStore)? = nil,
        liftRecords: (any LiftRecordsStore)? = nil,
        liftHistoryImport: (any LiftHistoryImportStore)? = nil,
        strengthStandards: (any StrengthStandardsStore)? = nil,
        derivedAwards: (any DerivedAwardStore)? = nil,
        healthActivities: (any HealthActivityStore)? = nil,
        activityAnswers: (any ActivityAnswerStore)? = nil,
        activitySettlement: (any ActivitySettlementStore)? = nil,
        skillPets: (any SkillPetStore)? = nil,
        itemLog: (any ItemLogStore)? = nil,
        sessionDrops: (any SessionDropStore)? = nil,
        equipmentDiscoveries: (any EquipmentDiscoveryStore)? = nil,
        shop: (any ShopStore)? = nil,
        reconciliation: (any ReconciliationStore)? = nil,
        clueScrolls: (any ClueScrollStore)? = nil,
        randomEvents: (any RandomEventStore)? = nil,
        monitoring: (any MonitoringStore)? = nil,
        workoutImport: (any WorkoutImportStore)? = nil,
        projection: (any ProjectionStore)? = nil,
        bodyMass: (any BodyMassStore)? = nil,
        bodyMassProvider: (any BodyMassProviding)? = nil,
        decayPause: (any DecayPauseStore)? = nil,
        decaySpeed: (any DecaySpeedStore)? = nil,
        rival: (any RivalProfileStore)? = nil,
        diaries: (any DiaryStore)? = nil,
        content: (any ContentStore)? = nil,
        lamps: (any LampStore)? = nil,
        whetstones: (any WhetstoneStore)? = nil,
        mixing: (any ItemMixStore)? = nil,
        drinking: (any ItemDrinkStore)? = nil,
        signIns: (any SignInStore)? = nil,
        accountDeletion: (any AccountDeletionStore)? = nil,
        watchKeys: (any WatchKeyStore)? = nil,
        usage: (any UsageStore)? = nil,
        loggedWorkouts: (any LoggedWorkoutStore)? = nil,
        activityTracks: (any ActivityTrackStore)? = nil,
        ownRoutines: (any OwnRoutineStore)? = nil,
        ownExercises: (any OwnExerciseStore)? = nil,
        trainExercises: (any TrainExerciseStore)? = nil,
        workoutSources: (any WorkoutSourceStore)? = nil,
        playerData: (any PlayerDataStore)? = nil,
        hevyConnections: (any HevyConnectionStore)? = nil,
        hevyStores: (@Sendable (UserID) -> PlayerHevyStores)? = nil,
        friends: (any FriendStore)? = nil
    ) {
        self.projection = projection
        self.bodyMass = bodyMass
        self.bodyMassProvider = bodyMassProvider
        self.decayPause = decayPause
        self.decaySpeed = decaySpeed
        self.rival = rival
        self.diaries = diaries
        self.content = content
        self.lamps = lamps
        self.whetstones = whetstones
        self.signIns = signIns
        self.accountDeletion = accountDeletion
        self.watchKeys = watchKeys
        self.usage = usage
        self.loggedWorkouts = loggedWorkouts
        self.activityTracks = activityTracks
        self.ownRoutines = ownRoutines
        self.ownExercises = ownExercises
        self.trainExercises = trainExercises
        self.workoutSources = workoutSources
        self.playerData = playerData
        self.hevyConnections = hevyConnections
        self.hevyStores = hevyStores
        self.friends = friends
        self.collectionLog = collectionLog
        self.liftRecords = liftRecords
        self.liftHistoryImport = liftHistoryImport
        self.strengthStandards = strengthStandards
        self.derivedAwards = derivedAwards
        self.healthActivities = healthActivities
        self.activityAnswers = activityAnswers
        self.activitySettlement = activitySettlement
        self.skillPets = skillPets
        self.itemLog = itemLog
        self.sessionDrops = sessionDrops
        self.equipmentDiscoveries = equipmentDiscoveries
        self.shop = shop
        self.reconciliation = reconciliation
        self.randomEvents = randomEvents
        self.clueScrolls = clueScrolls
        self.monitoring = monitoring
        self.workoutImport = workoutImport
        self.ingestLedger = ingestLedger
        self.skillXP = skillXP
        self.workoutScores = workoutScores
        self.exerciseTemplates = exerciseTemplates
        self.workoutHistory = workoutHistory
        self.skillLedger = skillLedger
        self.equipment = equipment
        self.workoutEnergyDebits = workoutEnergyDebits
        self.workoutEnergyCostRevisions = workoutEnergyCostRevisions
        self.bonusWeekends = bonusWeekends
        self.energySnapshots = energySnapshots
        self.workoutEnergyXP = workoutEnergyXP
        self.workoutEnergyXPTimeouts = workoutEnergyXPTimeouts
        self.energyCheckSweep = energyCheckSweep
        self.workoutOutcomes = workoutOutcomes
        self.kinetics = kinetics
        self.notificationPreferences = notificationPreferences
        self.devicePushRegistrations = devicePushRegistrations
        self.notificationOutbox = notificationOutbox
        self.fights = fights
        self.mixing = mixing
        self.drinking = drinking
        self.bag = bag
        self.skillDecay = skillDecay
        self.decayDigest = decayDigest
        self.xpLogs = xpLogs
        self.journey = journey
    }
}
