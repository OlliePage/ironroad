import Foundation
import IronroadCore
import Logging

/// Everything the server needs, read from the environment.
///
/// Nothing here has a default that would let the server start in a state that
/// looks working but is not. A missing Hevy key or a missing webhook secret is
/// a hard failure at boot, because the alternative is a process that answers
/// 200 to every delivery and quietly scores nothing — which is precisely the
/// silent failure the spec forbids. You would notice a fortnight later, when
/// your levels had not moved.
public struct ServerConfiguration: Sendable, Equatable {

    public struct Constants: Sendable, Equatable {
        public var defaultFailedIngestRetryIntervalSeconds: Int
        public var minimumFailedIngestRetryIntervalSeconds: Int
        public var maximumFailedIngestRetryIntervalSeconds: Int
        public var defaultEnergyXPGracePeriodSeconds: Int
        public var minimumEnergyXPGracePeriodSeconds: Int
        public var maximumEnergyXPGracePeriodSeconds: Int
        public var defaultPushBatchSize: Int
        public var defaultPushPollIntervalSeconds: Double
        public var defaultPushLeaseTTLSeconds: Double
        public var defaultPushMaximumConcurrency: Int
        public var defaultPushMaximumAttempts: Int
        public var defaultPushShutdownTimeoutSeconds: Double
        /// Cadence for `WorkoutReconciliationService`'s periodic pass against
        /// `/v1/workouts/events`. Six hours, per the plan's **Assumption**:
        /// the feed is a fallback an operator reaches for, not a heartbeat,
        /// so it should not let a fortnight of silence go unnoticed but need
        /// not run often. `0` disables the service outright.
        public var defaultWorkoutReconciliationIntervalSeconds: Int
        public var minimumWorkoutReconciliationIntervalSeconds: Int
        public var maximumWorkoutReconciliationIntervalSeconds: Int
        /// Cadence for `ActivitySettlementService`'s periodic sweep (stage 4,
        /// Task 5). Five minutes, so an activity released from an Energy
        /// hold is caught promptly without polling the database hard.
        /// `0` disables the service outright.
        public var defaultActivitySettlementIntervalSeconds: Int
        public var minimumActivitySettlementIntervalSeconds: Int
        public var maximumActivitySettlementIntervalSeconds: Int
        /// `ShopRules.rotatingGearCount`'s configured bound. The upper bound
        /// is a "catalogue-safe" ceiling, per the finding this answers,
        /// rather than the catalogue's own size: `ShopStock.stock` already
        /// draws without replacement and stops once the candidates run out,
        /// so a value larger than the catalogue is merely generous, never
        /// unsafe.
        public var defaultShopRotatingGearCount: Int
        public var minimumShopRotatingGearCount: Int
        public var maximumShopRotatingGearCount: Int
        /// `ShopRules.rotationSeconds`'s configured bound.
        public var defaultShopRotationSeconds: Double
        public var minimumShopRotationSeconds: Double
        public var maximumShopRotationSeconds: Double
        /// `ShopRules.buyPriceMultiplier`'s configured bound.
        public var defaultShopBuyPriceMultiplier: Int
        public var minimumShopBuyPriceMultiplier: Int
        public var maximumShopBuyPriceMultiplier: Int
        /// `JourneyNodeRules.eventLampPerMille`'s configured bound — the
        /// same `0...1,000` `SeededStream.passes(perMille:)` draws against
        /// (`JourneyNodeRules.validate()`), so a value outside it could
        /// never be reached exactly as written (fixer pass M5).
        public var defaultJourneyEventLampPerMille: Int
        public var minimumJourneyEventLampPerMille: Int
        public var maximumJourneyEventLampPerMille: Int

        public init(
            defaultFailedIngestRetryIntervalSeconds: Int = 300,
            minimumFailedIngestRetryIntervalSeconds: Int = 30,
            maximumFailedIngestRetryIntervalSeconds: Int = 86_400,
            defaultEnergyXPGracePeriodSeconds: Int = 86_400,
            minimumEnergyXPGracePeriodSeconds: Int = 60,
            maximumEnergyXPGracePeriodSeconds: Int = 604_800,
            defaultPushBatchSize: Int = 20,
            defaultPushPollIntervalSeconds: Double = 2,
            defaultPushLeaseTTLSeconds: Double = 30,
            defaultPushMaximumConcurrency: Int = 4,
            defaultPushMaximumAttempts: Int = 20,
            defaultPushShutdownTimeoutSeconds: Double = 10,
            defaultWorkoutReconciliationIntervalSeconds: Int = 21_600,
            minimumWorkoutReconciliationIntervalSeconds: Int = 300,
            maximumWorkoutReconciliationIntervalSeconds: Int = 604_800,
            defaultActivitySettlementIntervalSeconds: Int = 300,
            minimumActivitySettlementIntervalSeconds: Int = 60,
            maximumActivitySettlementIntervalSeconds: Int = 86_400,
            defaultShopRotatingGearCount: Int = 3,
            minimumShopRotatingGearCount: Int = 1,
            maximumShopRotatingGearCount: Int = 20,
            defaultShopRotationSeconds: Double = 86_400,
            minimumShopRotationSeconds: Double = 3_600,
            maximumShopRotationSeconds: Double = 604_800,
            defaultShopBuyPriceMultiplier: Int = 4,
            minimumShopBuyPriceMultiplier: Int = 1,
            maximumShopBuyPriceMultiplier: Int = 100,
            defaultJourneyEventLampPerMille: Int = 500,
            minimumJourneyEventLampPerMille: Int = 0,
            maximumJourneyEventLampPerMille: Int = 1_000
        ) {
            self.defaultFailedIngestRetryIntervalSeconds =
                defaultFailedIngestRetryIntervalSeconds
            self.minimumFailedIngestRetryIntervalSeconds =
                minimumFailedIngestRetryIntervalSeconds
            self.maximumFailedIngestRetryIntervalSeconds =
                maximumFailedIngestRetryIntervalSeconds
            self.defaultEnergyXPGracePeriodSeconds =
                defaultEnergyXPGracePeriodSeconds
            self.minimumEnergyXPGracePeriodSeconds =
                minimumEnergyXPGracePeriodSeconds
            self.maximumEnergyXPGracePeriodSeconds =
                maximumEnergyXPGracePeriodSeconds
            self.defaultPushBatchSize = defaultPushBatchSize
            self.defaultPushPollIntervalSeconds = defaultPushPollIntervalSeconds
            self.defaultPushLeaseTTLSeconds = defaultPushLeaseTTLSeconds
            self.defaultPushMaximumConcurrency = defaultPushMaximumConcurrency
            self.defaultPushMaximumAttempts = defaultPushMaximumAttempts
            self.defaultPushShutdownTimeoutSeconds = defaultPushShutdownTimeoutSeconds
            self.defaultWorkoutReconciliationIntervalSeconds =
                defaultWorkoutReconciliationIntervalSeconds
            self.minimumWorkoutReconciliationIntervalSeconds =
                minimumWorkoutReconciliationIntervalSeconds
            self.maximumWorkoutReconciliationIntervalSeconds =
                maximumWorkoutReconciliationIntervalSeconds
            self.defaultActivitySettlementIntervalSeconds =
                defaultActivitySettlementIntervalSeconds
            self.minimumActivitySettlementIntervalSeconds =
                minimumActivitySettlementIntervalSeconds
            self.maximumActivitySettlementIntervalSeconds =
                maximumActivitySettlementIntervalSeconds
            self.defaultShopRotatingGearCount = defaultShopRotatingGearCount
            self.minimumShopRotatingGearCount = minimumShopRotatingGearCount
            self.maximumShopRotatingGearCount = maximumShopRotatingGearCount
            self.defaultShopRotationSeconds = defaultShopRotationSeconds
            self.minimumShopRotationSeconds = minimumShopRotationSeconds
            self.maximumShopRotationSeconds = maximumShopRotationSeconds
            self.defaultShopBuyPriceMultiplier = defaultShopBuyPriceMultiplier
            self.minimumShopBuyPriceMultiplier = minimumShopBuyPriceMultiplier
            self.maximumShopBuyPriceMultiplier = maximumShopBuyPriceMultiplier
            self.defaultJourneyEventLampPerMille = defaultJourneyEventLampPerMille
            self.minimumJourneyEventLampPerMille = minimumJourneyEventLampPerMille
            self.maximumJourneyEventLampPerMille = maximumJourneyEventLampPerMille
        }

        public static let `default` = Constants()
    }

    /// The owner's Hevy API key. Server-side only; it never reaches the device.
    /// Nil with `IRONROAD_HEVY=false`: such a server asks Hevy nothing for the
    /// owner. It has Ironroad's own list of exercises and takes the workouts
    /// logged in Ironroad.
    public let hevyAPIKey: String?
    /// What players' own Hevy keys are sealed with, from
    /// `HEVY_KEY_ENCRYPTION_KEY_BASE64`. Nil takes nobody's, and the owner's
    /// Hevy is read with `hevyAPIKey` either way.
    public let hevyKeyVault: HevyKeyVault?

    /// The exact authorization header value configured alongside the webhook
    /// URL at `hevy.com/settings?developer`, including any "Bearer " prefix.
    public let webhookSecret: String

    /// Configured body mass for bodyweight load resolution. Health data stays
    /// on-device; this single value is deliberately explicit at server boot.
    /// The single configured body mass. Prefer `bodyMassKilograms(for:)`;
    /// this remains for the boot path that reports what was configured.
    public let bodyMassKilograms: Double

    /// What to score a player by for a date they had recorded no weight for:
    /// `BODY_MASS_KG`, which is the owner's own weight, and nothing for anyone
    /// else. Theirs comes only from their readings (`SQLiteBodyMassProvider`).
    public func bodyMassKilograms(for user: UserID) -> Double? {
        user == .owner ? bodyMassKilograms : nil
    }

    /// Separate credential for the app's read-only levels endpoint. This and
    /// the next two are the shared keys, all nil once `IRONROAD_SHARED_KEYS`
    /// is off.
    public let readAPIKey: String?

    /// The iPhone's credential for every app write. It must never be copied to
    /// the Watch, which makes the few changes it may with a key of its own
    /// (`WatchKey`), or reused for reads/webhooks.
    public let appWriteAPIKey: String?

    /// Least-privilege credential shared with iPhone and Watch for outcome
    /// receipts and APNs token registration only.
    public let notificationWriteAPIKey: String?

    /// `READ_API_KEY`, even once it no longer opens anything. Only for making
    /// the owner's account (`SQLiteAccountStore.prepareOwner`).
    public let ownersReadKey: String?

    /// `IRONROAD_SIGN_IN`: whose own keys work.
    public let signIn: SignInMode

    /// `WATCH_KEYS_ENABLED`: whether a Watch may have a key of its own
    /// (`WatchKey`). Unset means **on**. Off is the way back for every Watch at
    /// once: no new keys, and "try later" for the ones there are, so nobody is
    /// told they are signed out.
    public let watchKeysEnabled: Bool

    /// `IRONROAD_PUBLIC_URL`: this server's address, letter for letter as the
    /// app has it (`ServerWorld`). Never nil when sign-in is on.
    public let publicURL: String?

    /// `APPLE_SIGN_IN_KEY_ID` and `APPLE_SIGN_IN_PRIVATE_KEY_BASE64`, with the
    /// team id the notifications use. Optional: without them an account can be
    /// deleted all the same, and the app then says how to take Ironroad off the
    /// list at Apple by hand (`AppleRemoval`).
    public let appleRemovalKey: AppleRemoval.Key?

    /// `POST /content` (Task 7). Optional and off by default: publishing
    /// stays unavailable until Ollie sets it, unlike every other credential
    /// above, which boot refuses to start without.
    public let contentPublishAPIKey: String?

    /// `GET /operator/summary`, `GET /health/report` and `GET /reconciliation`:
    /// the checks made of a running server, by whoever runs it. Optional, under
    /// the same rules as the publishing key.
    public let operatorAPIKey: String?

    public let pushEnabled: Bool
    public let decayDigestEnabled: Bool
    /// Completions are permanent, so this stays off until Ollie has read the
    /// task lists (see `docs/superpowers/specs/2026-09-22-diaries-design.md`).
    /// The QA server's own default is `true` — `QAServerConfiguration` sets
    /// it before delegating here, never this one.
    public let diariesEnabled: Bool
    /// `DIARY_PUSH_ENABLED` (`nt-diary-notices`). Independent of
    /// `diariesEnabled`: a tier or whole-diary lock-screen push additionally
    /// needs this flag, off by default so the push ships dark and is
    /// switched on at release.
    public let diaryPushEnabled: Bool
    /// The Drystone Waller and the Gatepost (`it-random-events-server`). Unset
    /// means off: an app that cannot show them must not be sent them, since
    /// one visit may be live at a time and a hidden one blocks the Roadwarden.
    public let liftingVisitorsEnabled: Bool
    public let rookVisitsEnabled: Bool
    /// `IRONROAD_LIFT_HISTORY_IMPORT` (plan 2026-09-27). Unset means **on**:
    /// Ollie's 27 Sep decision is the full Hevy history with no setting, so
    /// the counting-only importer runs by default rather than needing to be
    /// opted into like the other flags on this type.
    public let liftHistoryImportEnabled: Bool
    /// `IRONROAD_GEAR_ENGINE` (`it-lifting-outfits`): the lifting outfits that
    /// carry part of a player's XP. Unset means **on**: Ollie, 22 December
    /// 2026, wants it live rather than built and forgotten. Nil only when an
    /// operator has turned it off, and then lifting scores as it did before.
    public let outfits: OutfitLadder?
    /// `IRONROAD_REGION_TIERS` (`wd-region-tiers`): beating a boss opens the
    /// next region. Off by default: the phone can draw only the Lowlands.
    public let regionTiersEnabled: Bool
    /// `IRONROAD_XP_FORECAST` (`pr-xp-forecast-api`). Off by default: the
    /// forecast routes answer 503 until the phone's screens ship.
    public let mixingEnabled: Bool
    public let xpForecastEnabled: Bool
    /// `IRONROAD_TRAIN_PARTS`: the parts of Train that are switched on, by name
    /// with commas between. Empty unless set.
    public let trainParts: Set<TrainPart>
    /// `IRONROAD_XP_FORECAST_NUDGES` (`pr-xp-forecast-nudges`). Off by
    /// default; only acts when the forecast itself is on. Nudges are queued
    /// as pushes only when `PUSH_ENABLED` is also on.
    public let bonusWeekendsEnabled: Bool
    /// `IRONROAD_COMEBACK_BONUS` (`pr-comeback-neglect`). Off by default: the
    /// first session after a week or more without one pays the normal rate.
    public let comebackBonusEnabled: Bool
    /// `IRONROAD_WHETSTONE` (`it-charged-items`). Off by default: none are
    /// found or used, though one already in use goes on paying.
    public let whetstonesEnabled: Bool
    public let xpForecastNudgesEnabled: Bool
    /// Roadwarden arrivals and proof completion require explicit server opt-in.
    /// The phone capability gate still applies independently.
    public let roadwardenEnabled: Bool
    /// `HEALTH_VISITORS_ENABLED` (`it-random-events-health`): the Floating
    /// Llama, the Stoker and the Willow. Off until their names and paintings
    /// are chosen, and independent of the Roadwarden's own switch. Each also
    /// waits for the player's phone to say it can judge them.
    public let healthVisitorsEnabled: Bool
    /// Stage 3: `POST /activities/health` answers 503 while this is false
    /// (default). The phone's own gate (`ScoringVersion.current.activity`)
    /// is independent, so both switches must be on before either side ever
    /// exercises the route in production.
    public let activityScoringEnabled: Bool
    public let apnsTeamID: String?
    public let apnsKeyID: String?
    /// UTF-8 PEM bytes decoded from `APNS_PRIVATE_KEY_BASE64` at boot. The
    /// encoded environment value is never retained or written to storage.
    public let apnsPrivateKeyPEM: String?
    public let pushBatchSize: Int
    public let pushPollIntervalSeconds: Double
    public let pushLeaseTTLSeconds: Double
    public let pushMaximumConcurrency: Int
    public let pushMaximumAttempts: Int
    public let pushShutdownTimeoutSeconds: Double

    /// SQLite file on the persistent Fly volume in production.
    public let databasePath: String

    /// Cadence for retrying work which failed after its webhook was already
    /// acknowledged. In-flight work is excluded from these periodic passes.
    public let failedIngestRetryIntervalSeconds: Int

    /// Server-clock window in which a phone may complete Energy-aware XP.
    /// Expiry records the neutral 1.00x fallback, never a tiredness penalty.
    public let energyXPGracePeriodSeconds: Int
    public let energyChecksEnabled: Bool
    public let energyCheckIntervalSeconds: Int
    public let workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy
    /// `ENERGY_RULES_VERSION`: the Energy rules new workouts use. A change is
    /// recorded at boot as a new dated epoch, never a rewrite of earlier ones.
    public let energyRulesVersion: Int
    /// Rules v2 (10 Oct 2026). Deploy only after the iPhone build that
    /// understands v2 is installed; `ENERGY_RULES_VERSION=1` holds v1.
    public static let defaultEnergyRulesVersion = 2
    /// `IRONROAD_SCORING_VERSION`: the rules new workouts are scored under and
    /// stamped with while `outfits` is nil. With outfits, new workouts and
    /// Apple Health activities take version 9; without, an activity is graded
    /// under the version the phone sends. A workout already scored keeps its
    /// own, so setting 7 again takes nothing away.
    public let scoringVersion: ScoringVersion
    /// 8 adds the neglect bonus, the exercises a player made in Hevy and the
    /// repetition cap. Set it only once the iPhone has a build that knows it.
    public static let defaultScoringVersion = 7
    /// Written out, not read from `ScoringVersion.registry`: a version that is
    /// only registered still refuses to boot.
    public static let scoringVersionRange = 7...8

    /// Cadence for `WorkoutReconciliationService`'s pass against
    /// `/v1/workouts/events`. `0` disables the service.
    public let workoutReconciliationIntervalSeconds: Int
    public let workoutImportIntervalSeconds: Int
    /// Cadence for `ActivitySettlementService`'s periodic sweep (stage 4,
    /// Task 5). `0` disables the service; a link or an answer that completes
    /// an activity still settles it inline regardless.
    public let activitySettlementIntervalSeconds: Int

    /// The merchant's three configurable rules, read from
    /// `IRONROAD_SHOP_ROTATING_GEAR_COUNT`, `IRONROAD_SHOP_ROTATION_SECONDS`
    /// and `IRONROAD_SHOP_BUY_PRICE_MULTIPLIER` — without this,
    /// `ShopRules.validate()` was unreachable in production and every
    /// deployment ran `.default` regardless of what an operator set.
    public let shopRules: ShopRules
    /// `IRONROAD_SHOP_OPEN` (`wd-move-point-economy`): whether the shop trades.
    /// Unset means **off**. The stall shows its door whenever this is on, so it
    /// waits until its gear has pictures and the world has opened.
    public let shopOpen: Bool

    /// The event node's one configurable rule, read from
    /// `IRONROAD_JOURNEY_EVENT_LAMP_PER_MILLE` — without this,
    /// `JourneyNodeRules.validate()` was unreachable in production and
    /// every deployment ran `.default` regardless of what an operator set
    /// (fixer pass M5, the same finding `shopRules` above answers).
    public let journeyNodeRules: JourneyNodeRules

    public let host: String
    public let port: Int
    public let webhookPath: String
    public let archiveDirectory: URL

    public init(
        hevyAPIKey: String?,
        hevyKeyVault: HevyKeyVault? = nil,
        webhookSecret: String,
        bodyMassKilograms: Double,
        readAPIKey: String?,
        appWriteAPIKey: String?,
        notificationWriteAPIKey: String?,
        ownersReadKey: String?,
        signIn: SignInMode,
        watchKeysEnabled: Bool = true,
        publicURL: String?,
        appleRemovalKey: AppleRemoval.Key? = nil,
        contentPublishAPIKey: String? = nil,
        operatorAPIKey: String? = nil,
        pushEnabled: Bool,
        decayDigestEnabled: Bool = false,
        diariesEnabled: Bool = false,
        diaryPushEnabled: Bool = false,
        liftingVisitorsEnabled: Bool = false,
        rookVisitsEnabled: Bool = false,
        liftHistoryImportEnabled: Bool = true,
        outfits: OutfitLadder? = nil,
        xpForecastEnabled: Bool = false,
        trainParts: Set<TrainPart> = [],
        mixingEnabled: Bool = false,
        regionTiersEnabled: Bool = false,
        bonusWeekendsEnabled: Bool = false,
        comebackBonusEnabled: Bool = false,
        whetstonesEnabled: Bool = false,
        xpForecastNudgesEnabled: Bool = false,
        roadwardenEnabled: Bool = false,
        healthVisitorsEnabled: Bool = false,
        activityScoringEnabled: Bool = false,
        apnsTeamID: String?,
        apnsKeyID: String?,
        apnsPrivateKeyPEM: String?,
        pushBatchSize: Int,
        pushPollIntervalSeconds: Double,
        pushLeaseTTLSeconds: Double,
        pushMaximumConcurrency: Int,
        pushMaximumAttempts: Int,
        pushShutdownTimeoutSeconds: Double,
        databasePath: String,
        failedIngestRetryIntervalSeconds: Int,
        energyXPGracePeriodSeconds: Int,
        workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy = .default,
        energyRulesVersion: Int = ServerConfiguration.defaultEnergyRulesVersion,
        scoringVersion: ScoringVersion = .current,
        energyChecksEnabled: Bool = true,
        energyCheckIntervalSeconds: Int = 300,
        workoutReconciliationIntervalSeconds: Int = Constants.default.defaultWorkoutReconciliationIntervalSeconds,
        workoutImportIntervalSeconds: Int = Int(WorkoutImportConstants.default.intervalSeconds),
        activitySettlementIntervalSeconds: Int = Constants.default.defaultActivitySettlementIntervalSeconds,
        shopRules: ShopRules = .default,
        shopOpen: Bool = false,
        journeyNodeRules: JourneyNodeRules = .default,
        host: String,
        port: Int,
        webhookPath: String,
        archiveDirectory: URL
    ) {
        self.hevyAPIKey = hevyAPIKey
        self.hevyKeyVault = hevyKeyVault
        self.webhookSecret = webhookSecret
        self.bodyMassKilograms = bodyMassKilograms
        self.readAPIKey = readAPIKey
        self.appWriteAPIKey = appWriteAPIKey
        self.notificationWriteAPIKey = notificationWriteAPIKey
        self.ownersReadKey = ownersReadKey
        self.signIn = signIn
        self.watchKeysEnabled = watchKeysEnabled
        self.publicURL = publicURL
        self.appleRemovalKey = appleRemovalKey
        self.contentPublishAPIKey = contentPublishAPIKey
        self.operatorAPIKey = operatorAPIKey
        self.pushEnabled = pushEnabled
        self.decayDigestEnabled = decayDigestEnabled
        self.diariesEnabled = diariesEnabled
        self.diaryPushEnabled = diaryPushEnabled
        self.liftingVisitorsEnabled = liftingVisitorsEnabled
        self.rookVisitsEnabled = rookVisitsEnabled
        self.liftHistoryImportEnabled = liftHistoryImportEnabled
        self.outfits = outfits
        self.mixingEnabled = mixingEnabled
        self.regionTiersEnabled = regionTiersEnabled
        self.xpForecastEnabled = xpForecastEnabled
        self.trainParts = trainParts
        self.bonusWeekendsEnabled = bonusWeekendsEnabled
        self.comebackBonusEnabled = comebackBonusEnabled
        self.whetstonesEnabled = whetstonesEnabled
        self.xpForecastNudgesEnabled = xpForecastNudgesEnabled
        self.roadwardenEnabled = roadwardenEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
        self.activityScoringEnabled = activityScoringEnabled
        self.apnsTeamID = apnsTeamID
        self.apnsKeyID = apnsKeyID
        self.apnsPrivateKeyPEM = apnsPrivateKeyPEM
        self.pushBatchSize = pushBatchSize
        self.pushPollIntervalSeconds = pushPollIntervalSeconds
        self.pushLeaseTTLSeconds = pushLeaseTTLSeconds
        self.pushMaximumConcurrency = pushMaximumConcurrency
        self.pushMaximumAttempts = pushMaximumAttempts
        self.pushShutdownTimeoutSeconds = pushShutdownTimeoutSeconds
        self.databasePath = databasePath
        self.failedIngestRetryIntervalSeconds = failedIngestRetryIntervalSeconds
        self.energyXPGracePeriodSeconds = energyXPGracePeriodSeconds
        self.workoutXPFinalizationPolicy = workoutXPFinalizationPolicy
        self.energyRulesVersion = energyRulesVersion
        self.scoringVersion = scoringVersion
        self.energyChecksEnabled = energyChecksEnabled
        self.energyCheckIntervalSeconds = energyCheckIntervalSeconds
        self.workoutReconciliationIntervalSeconds = workoutReconciliationIntervalSeconds
        self.workoutImportIntervalSeconds = workoutImportIntervalSeconds
        self.activitySettlementIntervalSeconds = activitySettlementIntervalSeconds
        self.shopRules = shopRules
        self.shopOpen = shopOpen
        self.journeyNodeRules = journeyNodeRules
        self.host = host
        self.port = port
        self.webhookPath = webhookPath
        self.archiveDirectory = archiveDirectory
    }

    public enum ConfigurationError: Error, Equatable, CustomStringConvertible {
        case missing(variable: String, purpose: String)
        case invalid(variable: String, reason: String)
        case weakWebhookSecret(problems: [String])

        public var description: String {
            switch self {
            case .missing(let variable, let purpose):
                "\(variable) is not set. \(purpose)"
            case .invalid(let variable, let reason):
                "\(variable) is invalid: \(reason)"
            case .weakWebhookSecret(let problems):
                """
                The webhook shared secret is too weak to protect a public \
                endpoint: \(problems.joined(separator: " ")) Generate a long \
                random value, set it as the authorization header in Hevy's \
                developer settings, and set the same value here. To start \
                anyway — which is only reasonable locally — set \
                ALLOW_WEAK_WEBHOOK_SECRET=1.
                """
            }
        }
    }

    /// Read and validate. Throws rather than defaulting, so misconfiguration
    /// surfaces at boot instead of at the first workout.
    ///
    /// - Parameter allowsFriendsBesideSharedKeys: Only the QA server's players
    ///   are made up. Anywhere else the shared keys open a real player's
    ///   record, and nothing can end them.
    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment,
        constants: Constants = .default,
        allowsFriendsBesideSharedKeys: Bool = false
    ) throws -> ServerConfiguration {

        func required(_ key: String, _ purpose: String) throws -> String {
            guard let value = environment[key], !value.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw ConfigurationError.missing(variable: key, purpose: purpose)
            }
            return value
        }

        // No Hevy only when somebody says so. A key that went missing by accident
        // must still stop the server, or Hevy's workouts are lost without a word.
        let hasHevy: Bool
        switch environment["IRONROAD_HEVY"]?.lowercased() ?? "true" {
        case "true", "1": hasHevy = true
        case "false", "0": hasHevy = false
        default: throw ConfigurationError.invalid(variable: "IRONROAD_HEVY", reason: "Use true, false, 1 or 0.")
        }
        let apiKey: String? = try hasHevy ? required(
            "HEVY_API_KEY",
            "Generate one at hevy.com/settings?developer (requires Hevy Pro) and set it as a deployment secret. To run without Hevy, set IRONROAD_HEVY to false."
        ) : nil
        // Without Hevy it is one that nobody knows, so its webhook lets nobody in.
        let secret: String = try hasHevy ? required(
            "HEVY_WEBHOOK_SECRET",
            "This is the authorization header value you configured alongside the webhook URL in Hevy."
        ) : UUID().uuidString + UUID().uuidString

        let problems = WebhookAuthenticator.validateSecretStrength(secret)
        let allowWeak = environment["ALLOW_WEAK_WEBHOOK_SECRET"] == "1"
        if !problems.isEmpty && !allowWeak {
            throw ConfigurationError.weakWebhookSecret(problems: problems)
        }

        let bodyMassRaw = try required(
            "BODY_MASS_KG",
            "Bodyweight exercises are scored against it. Set your body mass in kilograms."
        )
        guard let bodyMass = Double(bodyMassRaw), bodyMass.isFinite, bodyMass > 0 else {
            throw ConfigurationError.invalid(
                variable: "BODY_MASS_KG",
                reason: "'\(bodyMassRaw)' is not a positive weight in kilograms"
            )
        }

        // Signing in: `docs/superpowers/specs/2026-12-22-sign-in-design.md`,
        // section 4.
        guard let signIn = SignInMode(rawValue: environment["IRONROAD_SIGN_IN"]?.lowercased() ?? "off") else {
            throw ConfigurationError.invalid(variable: "IRONROAD_SIGN_IN", reason: "Use off, owner, friends, open or closed.")
        }
        let sharedKeysEnabled: Bool
        switch environment["IRONROAD_SHARED_KEYS"]?.lowercased() ?? "true" {
        case "true", "1": sharedKeysEnabled = true
        case "false", "0": sharedKeysEnabled = false
        default: throw ConfigurationError.invalid(variable: "IRONROAD_SHARED_KEYS", reason: "Use true, false, 1 or 0.")
        }
        guard signIn != .off || sharedKeysEnabled else {
            throw ConfigurationError.invalid(variable: "IRONROAD_SIGN_IN", reason: """
                IRONROAD_SHARED_KEYS is off as well, so nobody could get in. Turn one of them on.
                """)
        }
        guard (signIn != .friends && signIn != .open) || !sharedKeysEnabled || allowsFriendsBesideSharedKeys else {
            throw ConfigurationError.invalid(variable: "IRONROAD_SIGN_IN", reason: """
                The shared keys open the owner's record to whoever has them. Set IRONROAD_SHARED_KEYS to false \
                before letting anybody else in.
                """)
        }
        let publicURL = environment["IRONROAD_PUBLIC_URL"].flatMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
        }
        if let publicURL {
            guard publicURL.wholeMatch(of: #/https://[a-z0-9.-]+(:[0-9]+)?/#) != nil else {
                throw ConfigurationError.invalid(variable: "IRONROAD_PUBLIC_URL", reason: """
                    must be exactly the address the app has for this server: https:// and its name in small letters, \
                    with nothing after it
                    """)
            }
        } else if signIn != .off {
            throw ConfigurationError.missing(
                variable: "IRONROAD_PUBLIC_URL",
                purpose: "Signing in needs the address the app has for this server, such as https://ironroad.fly.dev."
            )
        }

        func strong(_ key: String, _ variable: String) throws -> String {
            guard key.count >= 32, Set(key).count >= 8 else {
                throw ConfigurationError.invalid(
                    variable: variable,
                    reason: "must be a random value of at least 32 characters"
                )
            }
            return key
        }
        // Required while the shared keys are on. Once they are off it is nil,
        // whether or not it is still set.
        func sharedKey(_ variable: String, _ purpose: String) throws -> String? {
            sharedKeysEnabled ? try strong(required(variable, purpose), variable) : nil
        }

        let readKey = try sharedKey(
            "READ_API_KEY",
            "The app sends it to read your levels. Use a long random value, different from the webhook secret."
        )
        guard readKey != secret else {
            throw ConfigurationError.invalid(
                variable: "READ_API_KEY",
                reason: "must be different from HEVY_WEBHOOK_SECRET"
            )
        }

        let writeKey = try sharedKey(
            "APP_WRITE_API_KEY",
            "The iPhone uses it only for bounded idempotent writes. Use a long random value distinct from every other credential."
        )
        guard writeKey == nil || (writeKey != secret && writeKey != readKey) else {
            throw ConfigurationError.invalid(
                variable: "APP_WRITE_API_KEY",
                reason: "must be different from READ_API_KEY and HEVY_WEBHOOK_SECRET"
            )
        }

        let notificationWriteKey = try sharedKey(
            "NOTIFICATION_WRITE_API_KEY",
            "The iPhone and Watch use it only for notification receipts and device registration. Use a long random value distinct from every other credential."
        )

        // Optional, unlike every credential above: publishing stays
        // unavailable (`content_publishing_unavailable`) until Ollie sets
        // it, and so does the operator's summary (`operator_unavailable`),
        // rather than the server refusing to boot for want of one. A
        // blank value — a Fly secret set to empty, or an `.env` line with
        // nothing after the `=` — means exactly that same "not set", not an
        // invalid one to trap boot on (PR #125 review, finding 11).
        func optionalKey(_ variable: String) throws -> String? {
            guard let key = environment[variable],
                  !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return try strong(key, variable)
        }
        let contentPublishKey = try optionalKey("CONTENT_PUBLISH_API_KEY")
        let operatorKey = try optionalKey("OPERATOR_API_KEY")
        let ownersReadKey = try readKey ?? optionalKey("READ_API_KEY")

        // Optional in the same way. Changing it makes every player give their
        // key again, and nothing of the value is ever in an error.
        let hevyKeyVault: HevyKeyVault?
        let sealingSecret = environment["HEVY_KEY_ENCRYPTION_KEY_BASE64"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if sealingSecret.isEmpty {
            hevyKeyVault = nil
        } else if let secret = Data(base64Encoded: sealingSecret), Set(secret).count >= 8, let vault = HevyKeyVault(secret: secret) {
            hevyKeyVault = vault
        } else {
            throw ConfigurationError.invalid(
                variable: "HEVY_KEY_ENCRYPTION_KEY_BASE64",
                reason: "must be \(HevyKeyVault.secretBytes) random bytes in base64, as `openssl rand -base64 32` makes"
            )
        }

        let scopedCredentials: [(String, String)] = [
            ("READ_API_KEY", ownersReadKey),
            ("APP_WRITE_API_KEY", writeKey),
            ("NOTIFICATION_WRITE_API_KEY", notificationWriteKey),
            ("CONTENT_PUBLISH_API_KEY", contentPublishKey),
            ("OPERATOR_API_KEY", operatorKey)
        ].compactMap { variable, key in key.map { (variable, $0) } }
        for (index, credential) in scopedCredentials.enumerated() {
            let conflicts = scopedCredentials.dropFirst(index + 1).contains {
                $0.1 == credential.1
            } || credential.1 == secret || credential.1 == apiKey
            guard !conflicts else {
                throw ConfigurationError.invalid(
                    variable: credential.0,
                    reason: "must be different from every other configured credential"
                )
            }
        }
        for (variable, key) in scopedCredentials + [("HEVY_WEBHOOK_SECRET", secret)] {
            for (isMarked, prefix, whose) in [
                (PersonalKey.isOne(key), PersonalKey.prefix, "a player's own key"),
                (WatchKey.isOne(key), WatchKey.prefix, "a Watch's key")
            ] where isMarked {
                throw ConfigurationError.invalid(
                    variable: variable,
                    reason: "must not begin with \(prefix), which marks \(whose)"
                )
            }
        }

        func isSet(_ variable: String) -> Bool {
            !(environment[variable] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        var appleRemovalKey: AppleRemoval.Key?
        if isSet("APPLE_SIGN_IN_KEY_ID") || isSet("APPLE_SIGN_IN_PRIVATE_KEY_BASE64") {
            let purpose = "Deleting an account needs it, APPLE_SIGN_IN_PRIVATE_KEY_BASE64 and APNS_TEAM_ID, or none of the first two."
            let keyID = try required("APPLE_SIGN_IN_KEY_ID", purpose)
            let teamID = try required("APNS_TEAM_ID", purpose)
            let encoded = try required("APPLE_SIGN_IN_PRIVATE_KEY_BASE64", purpose)
            guard let pem = Data(base64Encoded: encoded).flatMap({ String(data: $0, encoding: .utf8) }),
                  let key = try? AppleRemoval.Key(teamID: teamID, keyID: keyID, privateKeyPEM: pem) else {
                throw ConfigurationError.invalid(
                    variable: "APPLE_SIGN_IN_PRIVATE_KEY_BASE64",
                    reason: "must be the .p8 file from Apple, base64-encoded"
                )
            }
            appleRemovalKey = key
        }

        let watchKeysEnabled: Bool
        switch environment["WATCH_KEYS_ENABLED"]?.lowercased() ?? "true" {
        case "true", "1": watchKeysEnabled = true
        case "false", "0": watchKeysEnabled = false
        default: throw ConfigurationError.invalid(variable: "WATCH_KEYS_ENABLED", reason: "Use true, false, 1 or 0.")
        }

        let decayDigestEnabled: Bool
        switch environment["DECAY_DIGEST_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": decayDigestEnabled = true
        case "false", "0": decayDigestEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "DECAY_DIGEST_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let diariesEnabled: Bool
        switch environment["DIARIES_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": diariesEnabled = true
        case "false", "0": diariesEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "DIARIES_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let diaryPushEnabled: Bool
        switch environment["DIARY_PUSH_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": diaryPushEnabled = true
        case "false", "0": diaryPushEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "DIARY_PUSH_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let roadwardenEnabled: Bool
        switch environment["ROADWARDEN_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": roadwardenEnabled = true
        case "false", "0": roadwardenEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "ROADWARDEN_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let healthVisitorsEnabled: Bool
        switch environment["HEALTH_VISITORS_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": healthVisitorsEnabled = true
        case "false", "0": healthVisitorsEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "HEALTH_VISITORS_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let activityScoringEnabled: Bool
        switch environment["ACTIVITY_SCORING_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": activityScoringEnabled = true
        case "false", "0": activityScoringEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "ACTIVITY_SCORING_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let rookVisitsEnabled: Bool
        switch environment["ROOK_VISITS_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": rookVisitsEnabled = true
        case "false", "0": rookVisitsEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "ROOK_VISITS_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let liftingVisitorsEnabled: Bool
        switch environment["LIFTING_VISITORS_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": liftingVisitorsEnabled = true
        case "false", "0": liftingVisitorsEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "LIFTING_VISITORS_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let liftHistoryImportEnabled: Bool
        switch environment["IRONROAD_LIFT_HISTORY_IMPORT"]?.lowercased() ?? "true" {
        case "true", "1": liftHistoryImportEnabled = true
        case "false", "0": liftHistoryImportEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "IRONROAD_LIFT_HISTORY_IMPORT", reason: "Use true, false, 1 or 0.")
        }
        let mixingEnabled: Bool
        switch environment["IRONROAD_ITEM_MIXING"]?.lowercased() ?? "false" {
        case "true", "1": mixingEnabled = true
        case "false", "0": mixingEnabled = false
        default: throw ConfigurationError.invalid(variable: "IRONROAD_ITEM_MIXING", reason: "Use true, false, 1 or 0.")
        }
        let regionTiersEnabled: Bool
        switch environment["IRONROAD_REGION_TIERS"]?.lowercased() ?? "false" {
        case "true", "1": regionTiersEnabled = true
        case "false", "0": regionTiersEnabled = false
        default: throw ConfigurationError.invalid(variable: "IRONROAD_REGION_TIERS", reason: "Use true, false, 1 or 0.")
        }
        let outfits: OutfitLadder?
        switch environment["IRONROAD_GEAR_ENGINE"]?.lowercased() ?? "true" {
        case "true", "1": outfits = .live
        case "false", "0": outfits = nil
        default: throw ConfigurationError.invalid(variable: "IRONROAD_GEAR_ENGINE", reason: "Use true, false, 1 or 0.")
        }
        let xpForecastEnabled: Bool
        switch environment["IRONROAD_XP_FORECAST"]?.lowercased() ?? "false" {
        case "true", "1": xpForecastEnabled = true
        case "false", "0": xpForecastEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "IRONROAD_XP_FORECAST", reason: "Use true, false, 1 or 0.")
        }
        let trainNames = environment["IRONROAD_TRAIN_PARTS"].flatMap { $0.isEmpty ? nil : $0 }?.split(separator: ",", omittingEmptySubsequences: false)
        let trainParts = Set(try (trainNames ?? []).map { name in
            guard let part = TrainPart(rawValue: name.trimmingCharacters(in: .whitespaces)) else {
                throw ConfigurationError.invalid(
                    variable: "IRONROAD_TRAIN_PARTS",
                    reason: "Use names from \(TrainPart.allCases.map(\.rawValue).joined(separator: ", ")), with commas between.")
            }
            return part
        })
        let bonusWeekendsEnabled: Bool
        switch environment["IRONROAD_BONUS_WEEKENDS"]?.lowercased() ?? "false" {
        case "true", "1": bonusWeekendsEnabled = true
        case "false", "0": bonusWeekendsEnabled = false
        default: throw ConfigurationError.invalid(variable: "IRONROAD_BONUS_WEEKENDS", reason: "Use true, false, 1 or 0.")
        }
        let comebackBonusEnabled: Bool
        switch environment["IRONROAD_COMEBACK_BONUS"]?.lowercased() ?? "false" {
        case "true", "1": comebackBonusEnabled = true
        case "false", "0": comebackBonusEnabled = false
        default: throw ConfigurationError.invalid(variable: "IRONROAD_COMEBACK_BONUS", reason: "Use true, false, 1 or 0.")
        }
        let whetstonesEnabled: Bool
        switch environment["IRONROAD_WHETSTONE"]?.lowercased() ?? "false" {
        case "true", "1": whetstonesEnabled = true
        case "false", "0": whetstonesEnabled = false
        default: throw ConfigurationError.invalid(variable: "IRONROAD_WHETSTONE", reason: "Use true, false, 1 or 0.")
        }
        let xpForecastNudgesEnabled: Bool
        switch environment["IRONROAD_XP_FORECAST_NUDGES"]?.lowercased() ?? "false" {
        case "true", "1": xpForecastNudgesEnabled = true
        case "false", "0": xpForecastNudgesEnabled = false
        default:
            throw ConfigurationError.invalid(variable: "IRONROAD_XP_FORECAST_NUDGES", reason: "Use true, false, 1 or 0.")
        }
        let pushEnabled: Bool
        switch environment["PUSH_ENABLED"]?.lowercased() ?? "false" {
        case "true", "1": pushEnabled = true
        case "false", "0": pushEnabled = false
        default:
            throw ConfigurationError.invalid(
                variable: "PUSH_ENABLED",
                reason: "must be true or false"
            )
        }

        func boundedInt(
            _ key: String,
            default defaultValue: Int,
            range: ClosedRange<Int>
        ) throws -> Int {
            let raw = environment[key] ?? String(defaultValue)
            guard let value = Int(raw), range.contains(value) else {
                throw ConfigurationError.invalid(
                    variable: key,
                    reason: "must be a whole number from \(range.lowerBound) to \(range.upperBound)"
                )
            }
            return value
        }

        func boundedDouble(
            _ key: String,
            default defaultValue: Double,
            range: ClosedRange<Double>
        ) throws -> Double {
            let raw = environment[key] ?? String(defaultValue)
            guard let value = Double(raw), value.isFinite,
                  range.contains(value) else {
                throw ConfigurationError.invalid(
                    variable: key,
                    reason: "must be a number from \(range.lowerBound) to \(range.upperBound)"
                )
            }
            return value
        }

        let pushBatchSize = try boundedInt(
            "PUSH_BATCH_SIZE",
            default: constants.defaultPushBatchSize,
            range: 1...100
        )
        let pushPollInterval = try boundedDouble(
            "PUSH_POLL_INTERVAL_SECONDS",
            default: constants.defaultPushPollIntervalSeconds,
            range: 0.25...60
        )
        let pushLeaseTTL = try boundedDouble(
            "PUSH_LEASE_TTL_SECONDS",
            default: constants.defaultPushLeaseTTLSeconds,
            range: 5...300
        )
        let pushConcurrency = try boundedInt(
            "PUSH_MAX_CONCURRENCY",
            default: constants.defaultPushMaximumConcurrency,
            range: 1...16
        )
        let pushAttempts = try boundedInt(
            "PUSH_MAX_ATTEMPTS",
            default: constants.defaultPushMaximumAttempts,
            range: 1...100
        )
        let pushShutdown = try boundedDouble(
            "PUSH_SHUTDOWN_TIMEOUT_SECONDS",
            default: constants.defaultPushShutdownTimeoutSeconds,
            range: 1...60
        )

        let apnsTeamID: String?
        let apnsKeyID: String?
        let apnsPrivateKeyPEM: String?
        if pushEnabled {
            apnsTeamID = try required(
                "APNS_TEAM_ID",
                "It is required when PUSH_ENABLED is true."
            )
            apnsKeyID = try required(
                "APNS_KEY_ID",
                "It is required when PUSH_ENABLED is true."
            )
            let encodedPrivateKey = try required(
                "APNS_PRIVATE_KEY_BASE64",
                "Base64-encode the APNs signing key and configure it as a deployment secret."
            )
            guard let privateKeyData = Data(base64Encoded: encodedPrivateKey),
                  let privateKeyPEM = String(data: privateKeyData, encoding: .utf8),
                  !privateKeyPEM.isEmpty else {
                throw ConfigurationError.invalid(
                    variable: "APNS_PRIVATE_KEY_BASE64",
                    reason: "must contain base64-encoded UTF-8 PEM data"
                )
            }
            apnsPrivateKeyPEM = privateKeyPEM
        } else {
            apnsTeamID = nil
            apnsKeyID = nil
            apnsPrivateKeyPEM = nil
        }

        let databasePath = environment["DATABASE_PATH"] ?? "./ironroad.sqlite"
        guard !databasePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.invalid(variable: "DATABASE_PATH", reason: "must not be blank")
        }

        let retryIntervalRaw = environment["FAILED_INGEST_RETRY_INTERVAL_SECONDS"]
            ?? String(constants.defaultFailedIngestRetryIntervalSeconds)
        guard let retryInterval = Int(retryIntervalRaw),
              retryInterval >= constants.minimumFailedIngestRetryIntervalSeconds,
              retryInterval <= constants.maximumFailedIngestRetryIntervalSeconds
        else {
            throw ConfigurationError.invalid(
                variable: "FAILED_INGEST_RETRY_INTERVAL_SECONDS",
                reason: "must be a whole number from "
                    + "\(constants.minimumFailedIngestRetryIntervalSeconds) to "
                    + "\(constants.maximumFailedIngestRetryIntervalSeconds) seconds"
            )
        }

        let importIntervalRaw = environment["IRONROAD_IMPORT_INTERVAL_SECONDS"]
            ?? String(Int(WorkoutImportConstants.default.intervalSeconds))
        guard let importInterval = Int(importIntervalRaw), importInterval == 0
            || (WorkoutImportConstants.minimumIntervalSeconds...WorkoutImportConstants.maximumIntervalSeconds).contains(importInterval) else {
            throw ConfigurationError.invalid(
                variable: "IRONROAD_IMPORT_INTERVAL_SECONDS",
                reason: "must be 0 to disable discovery, or a whole number from "
                    + "\(WorkoutImportConstants.minimumIntervalSeconds) to "
                    + "\(WorkoutImportConstants.maximumIntervalSeconds) seconds"
            )
        }

        let energyCheckIntervalRaw = environment["ENERGY_CHECK_INTERVAL_SECONDS"] ?? "300"
        guard let energyCheckInterval = Int(energyCheckIntervalRaw), energyCheckInterval >= 0 else {
            throw ConfigurationError.invalid(variable: "ENERGY_CHECK_INTERVAL_SECONDS", reason: "must be a non-negative whole number; 0 disables the sweep")
        }
        let energyChecksEnabled: Bool
        switch environment["ENERGY_CHECKS_ENABLED"]?.lowercased() ?? "true" {
        case "true", "1": energyChecksEnabled = true
        case "false", "0": energyChecksEnabled = false
        default: throw ConfigurationError.invalid(variable: "ENERGY_CHECKS_ENABLED", reason: "Use true, false, 1 or 0.")
        }
        let workoutXPPolicyRaw = environment["WORKOUT_XP_FINALIZATION_POLICY"]
            ?? WorkoutXPFinalizationPolicy.default.rawValue
        guard let workoutXPPolicy = WorkoutXPFinalizationPolicy(rawValue: workoutXPPolicyRaw) else {
            throw ConfigurationError.invalid(
                variable: "WORKOUT_XP_FINALIZATION_POLICY",
                reason: "must be " + WorkoutXPFinalizationPolicy.allCases.map(\.rawValue).joined(separator: " or ")
            )
        }

        let energyRulesRaw = environment["ENERGY_RULES_VERSION"] ?? String(Self.defaultEnergyRulesVersion)
        guard let energyRulesVersion = Int(energyRulesRaw),
              RecoveryEnergyRules.supported(schemaVersion: energyRulesVersion) != nil else {
            throw ConfigurationError.invalid(
                variable: "ENERGY_RULES_VERSION",
                reason: "must be " + RecoveryEnergyRules.allSupported.map { String($0.schemaVersion) }.joined(separator: " or ")
            )
        }

        let scoringVersionID = try boundedInt(
            "IRONROAD_SCORING_VERSION",
            default: Self.defaultScoringVersion,
            range: Self.scoringVersionRange
        )
        guard let scoringVersion = ScoringVersion.supported(id: scoringVersionID) else {
            throw ConfigurationError.invalid(
                variable: "IRONROAD_SCORING_VERSION",
                reason: "is not a registered scoring version"
            )
        }

        let energyXPGraceRaw = environment["ENERGY_XP_GRACE_PERIOD_SECONDS"]
            ?? String(constants.defaultEnergyXPGracePeriodSeconds)
        guard let energyXPGrace = Int(energyXPGraceRaw),
              energyXPGrace >= constants.minimumEnergyXPGracePeriodSeconds,
              energyXPGrace <= constants.maximumEnergyXPGracePeriodSeconds
        else {
            throw ConfigurationError.invalid(
                variable: "ENERGY_XP_GRACE_PERIOD_SECONDS",
                reason: "must be a whole number from "
                    + "\(constants.minimumEnergyXPGracePeriodSeconds) to "
                    + "\(constants.maximumEnergyXPGracePeriodSeconds) seconds"
            )
        }

        // `0` disables the service outright, so the bounded-range check only
        // applies once that escape hatch is ruled out.
        let reconciliationIntervalRaw = environment["IRONROAD_RECONCILE_INTERVAL_SECONDS"]
            ?? String(constants.defaultWorkoutReconciliationIntervalSeconds)
        guard let reconciliationInterval = Int(reconciliationIntervalRaw),
              reconciliationInterval == 0
                || (reconciliationInterval >= constants.minimumWorkoutReconciliationIntervalSeconds
                    && reconciliationInterval <= constants.maximumWorkoutReconciliationIntervalSeconds)
        else {
            throw ConfigurationError.invalid(
                variable: "IRONROAD_RECONCILE_INTERVAL_SECONDS",
                reason: "must be 0 to disable the service, or a whole number from "
                    + "\(constants.minimumWorkoutReconciliationIntervalSeconds) to "
                    + "\(constants.maximumWorkoutReconciliationIntervalSeconds) seconds"
            )
        }

        // `0` disables the service outright (stage 4, Task 5), the same
        // escape hatch `IRONROAD_RECONCILE_INTERVAL_SECONDS` uses above.
        let activitySettlementIntervalRaw = environment["ACTIVITY_SETTLEMENT_INTERVAL_SECONDS"]
            ?? String(constants.defaultActivitySettlementIntervalSeconds)
        guard let activitySettlementInterval = Int(activitySettlementIntervalRaw),
              activitySettlementInterval == 0
                || (activitySettlementInterval >= constants.minimumActivitySettlementIntervalSeconds
                    && activitySettlementInterval <= constants.maximumActivitySettlementIntervalSeconds)
        else {
            throw ConfigurationError.invalid(
                variable: "ACTIVITY_SETTLEMENT_INTERVAL_SECONDS",
                reason: "must be 0 to disable the service, or a whole number from "
                    + "\(constants.minimumActivitySettlementIntervalSeconds) to "
                    + "\(constants.maximumActivitySettlementIntervalSeconds) seconds"
            )
        }

        // The merchant's three configurable rules (`docs/superpowers/plans/
        // 2026-09-06-coins-and-shop.md`, Decisions 1-2): read here so
        // `ShopRules.validate()` is reachable from a real deployment rather
        // than only from its own test suite.
        let shopRotatingGearCount = try boundedInt(
            "IRONROAD_SHOP_ROTATING_GEAR_COUNT",
            default: constants.defaultShopRotatingGearCount,
            range: constants.minimumShopRotatingGearCount...constants.maximumShopRotatingGearCount
        )
        let shopRotationSeconds = try boundedDouble(
            "IRONROAD_SHOP_ROTATION_SECONDS",
            default: constants.defaultShopRotationSeconds,
            range: constants.minimumShopRotationSeconds...constants.maximumShopRotationSeconds
        )
        let shopBuyPriceMultiplier = try boundedInt(
            "IRONROAD_SHOP_BUY_PRICE_MULTIPLIER",
            default: constants.defaultShopBuyPriceMultiplier,
            range: constants.minimumShopBuyPriceMultiplier...constants.maximumShopBuyPriceMultiplier
        )
        let shopRules = ShopRules(
            rotatingGearCount: shopRotatingGearCount,
            rotationSeconds: shopRotationSeconds,
            buyPriceMultiplier: shopBuyPriceMultiplier
        )
        let shopOpen: Bool
        switch environment["IRONROAD_SHOP_OPEN"]?.lowercased() ?? "false" {
        case "true", "1": shopOpen = true
        case "false", "0": shopOpen = false
        default: throw ConfigurationError.invalid(variable: "IRONROAD_SHOP_OPEN", reason: "Use true, false, 1 or 0.")
        }

        // The event node's one configurable rule (`docs/superpowers/plans/
        // 2026-09-06-node-behaviours.md` fixer pass, item M5): read here so
        // `JourneyNodeRules.validate()` is reachable from a real deployment
        // rather than only from its own test suite, exactly as the shop's
        // three variables above are.
        let journeyEventLampPerMille = try boundedInt(
            "IRONROAD_JOURNEY_EVENT_LAMP_PER_MILLE",
            default: constants.defaultJourneyEventLampPerMille,
            range: constants.minimumJourneyEventLampPerMille...constants.maximumJourneyEventLampPerMille
        )
        let journeyNodeRules = JourneyNodeRules(eventLampPerMille: journeyEventLampPerMille)

        // Fly.io sets PORT. Defaulting is safe here in a way it is not for the
        // secrets: a wrong port fails visibly and immediately.
        let port: Int
        if let raw = environment["PORT"] {
            guard let parsed = Int(raw), (1...65_535).contains(parsed) else {
                throw ConfigurationError.invalid(variable: "PORT", reason: "'\(raw)' is not a port number")
            }
            port = parsed
        } else {
            port = 8080
        }

        let path = environment["HEVY_WEBHOOK_PATH"] ?? "/webhooks/hevy"
        guard path.hasPrefix("/") else {
            throw ConfigurationError.invalid(variable: "HEVY_WEBHOOK_PATH", reason: "must start with '/'")
        }

        return ServerConfiguration(
            hevyAPIKey: apiKey,
            hevyKeyVault: hevyKeyVault,
            webhookSecret: secret,
            bodyMassKilograms: bodyMass,
            readAPIKey: readKey,
            appWriteAPIKey: writeKey,
            notificationWriteAPIKey: notificationWriteKey,
            ownersReadKey: ownersReadKey,
            signIn: signIn,
            watchKeysEnabled: watchKeysEnabled,
            publicURL: publicURL,
            appleRemovalKey: appleRemovalKey,
            contentPublishAPIKey: contentPublishKey,
            operatorAPIKey: operatorKey,
            pushEnabled: pushEnabled,
            decayDigestEnabled: decayDigestEnabled,
            diariesEnabled: diariesEnabled,
            diaryPushEnabled: diaryPushEnabled,
            liftingVisitorsEnabled: liftingVisitorsEnabled,
            rookVisitsEnabled: rookVisitsEnabled,
            liftHistoryImportEnabled: liftHistoryImportEnabled,
            outfits: outfits,
            xpForecastEnabled: xpForecastEnabled,
            trainParts: trainParts,
            mixingEnabled: mixingEnabled,
            regionTiersEnabled: regionTiersEnabled,
            bonusWeekendsEnabled: bonusWeekendsEnabled,
            comebackBonusEnabled: comebackBonusEnabled,
            whetstonesEnabled: whetstonesEnabled,
            xpForecastNudgesEnabled: xpForecastNudgesEnabled,
            roadwardenEnabled: roadwardenEnabled,
            healthVisitorsEnabled: healthVisitorsEnabled,
            activityScoringEnabled: activityScoringEnabled,
            apnsTeamID: apnsTeamID,
            apnsKeyID: apnsKeyID,
            apnsPrivateKeyPEM: apnsPrivateKeyPEM,
            pushBatchSize: pushBatchSize,
            pushPollIntervalSeconds: pushPollInterval,
            pushLeaseTTLSeconds: pushLeaseTTL,
            pushMaximumConcurrency: pushConcurrency,
            pushMaximumAttempts: pushAttempts,
            pushShutdownTimeoutSeconds: pushShutdown,
            databasePath: databasePath,
            failedIngestRetryIntervalSeconds: retryInterval,
            energyXPGracePeriodSeconds: energyXPGrace,
            workoutXPFinalizationPolicy: workoutXPPolicy,
            energyRulesVersion: energyRulesVersion,
            scoringVersion: scoringVersion,
            energyChecksEnabled: energyChecksEnabled,
            energyCheckIntervalSeconds: energyCheckInterval,
            workoutReconciliationIntervalSeconds: reconciliationInterval,
            workoutImportIntervalSeconds: importInterval,
            activitySettlementIntervalSeconds: activitySettlementInterval,
            shopRules: shopRules,
            shopOpen: shopOpen,
            journeyNodeRules: journeyNodeRules,
            // 0.0.0.0 rather than localhost: inside a container, binding the
            // loopback makes the server unreachable from outside it.
            host: environment["HOST"] ?? "0.0.0.0",
            port: port,
            webhookPath: path,
            archiveDirectory: URL(fileURLWithPath: environment["WEBHOOK_ARCHIVE_DIR"] ?? "./webhook-archive")
        )
    }
}

extension ServerConfiguration {
    /// Shared by both entrypoints, called once diaries are confirmed
    /// enabled. Takes `diariesEnabled` as a plain `Bool` rather than reading
    /// an instance property, because the QA entrypoint holds a
    /// `QAServerConfiguration` — a distinct type with its own
    /// `diariesEnabled` — never a `ServerConfiguration` of its own to call an
    /// instance method on.
    ///
    /// Log-only, never a boot refusal: `DiaryJudge` itself falls back to UTC
    /// week boundaries when the identifier does not resolve, so a broken
    /// value here would otherwise misplace streak weeks with nothing in the
    /// log to explain it.
    public static func warnIfDiaryTimeZoneInvalid(diariesEnabled: Bool, logger: Logger) {
        guard diariesEnabled, TimeZone(identifier: DiaryRules.default.weekTimeZoneIdentifier) == nil else { return }
        logger.error("Diary week time zone identifier does not resolve; streak weeks fall back to UTC", metadata: [
            "identifier": .string(DiaryRules.default.weekTimeZoneIdentifier)
        ])
    }

    /// Shared by both entrypoints, called once the store set is built. The
    /// store set itself already fell back to serving `(0, .builtIn)` by the
    /// time this can fire — logging only makes that fallback visible rather
    /// than silent. Log-only, never a boot refusal, exactly like
    /// `warnIfDiaryTimeZoneInvalid` above.
    public static func logContentFallback(_ fallback: (version: Int, problems: [ContentProblem])?, logger: Logger) {
        guard let fallback else { return }
        logger.error("Published content version no longer builds; serving the built-in list", metadata: [
            "version": .stringConvertible(fallback.version),
            "problems": .string(fallback.problems.map(\.description).joined(separator: "; "))
        ])
    }

    /// `IRONROAD_GEAR_WEAR` (`it-wear-switch`): whether sessions wear gear out
    /// and repairs can be paid for. Off when it is not set. Log-only, never a
    /// boot refusal, like the two above: this is what somebody reaches for when
    /// wear goes wrong, so a slip in typing it must not stop the server. Such a
    /// value is off, which takes nothing from a player.
    public static func gearWears(
        _ environment: [String: String] = ProcessInfo.processInfo.environment,
        logger: Logger
    ) -> Bool {
        switch environment["IRONROAD_GEAR_WEAR"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "" {
        case "true", "1", "on": return true
        case "false", "0", "off", "": return false
        default:
            logger.error("IRONROAD_GEAR_WEAR is not true or false, so gear does not wear out and repairs are stopped")
            return false
        }
    }

    /// The address `HealthHeartbeatService` calls, or nil for no heartbeat,
    /// which is also what a blank value means. Log-only, never a boot refusal,
    /// like the three above: a mistyped address must not stop the server it is
    /// there to watch. The address is a secret, so the error names only the
    /// setting, and the value is read here rather than kept on the
    /// configuration.
    public static func healthHeartbeatURL(
        _ environment: [String: String] = ProcessInfo.processInfo.environment,
        logger: Logger
    ) -> URL? {
        let value = environment["HEALTH_HEARTBEAT_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !value.isEmpty else { return nil }
        guard let url = httpsAddress(value) else {
            logger.error("HEALTH_HEARTBEAT_URL is not a complete https address, so no heartbeat will be sent")
            return nil
        }
        return url
    }

    /// `URL` would quietly encode a space inside a mangled paste, and takes
    /// two addresses that crash the client: a host that is nothing but
    /// brackets, and a numeric host with a port no machine has.
    static func httpsAddress(_ value: String) -> URL? {
        guard !value.contains(where: \.isWhitespace),
              let url = URL(string: value),
              url.scheme?.lowercased() == "https",
              url.host?.contains(where: { $0 != "[" && $0 != "]" }) == true,
              (1...65_535).contains(url.port ?? 443)
        else { return nil }
        return url
    }
}
