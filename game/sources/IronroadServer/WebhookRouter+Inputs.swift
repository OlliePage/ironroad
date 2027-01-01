import Foundation
import IronroadCore

// The production server and the public builder use the same groups. Keep each
// write check beside its inputs. Read-only stores do not affect readiness.
extension WebhookRouter {
    struct Access: Sendable {
        let readAPIKey: String?
        let appWriteAPIKey: String?
        let notificationWriteAPIKey: String?
        let contentPublishAPIKey: String?
        let operatorAPIKey: String?
        let callers: (any CallerIdentifying)?
        let meter: UsageMeter?
        let signIn: SignInRoutes
        let watchKeys: WatchKeyRoutes

        var hasWriteStores: Bool {
            signIn.hasItsStores
        }
    }

    struct Progress: Sendable {
        let xpStore: any SkillXPStore
        let skillLedger: (any SkillLedgerStore)?
        let skillLedgerConstants: SkillLedgerConstants
        let skillPets: (any SkillPetStore)?
        let decayPause: (any DecayPauseStore)?
        let decaySpeed: (any DecaySpeedStore)?
        let decayDigest: (any DecayDigestStore)?
        let xpLogs: (any XPLogStore)?
        let kinetics: (any KineticsStore)?
        let scoringVersion: ScoringVersion

        var hasWriteStores: Bool {
            decayPause != nil && decaySpeed != nil
        }
    }

    struct History: Sendable {
        let workoutHistory: (any WorkoutHistoryStore)?
        let workoutHistoryConstants: WorkoutHistoryConstants
        let liftRecords: (any LiftRecordsStore)?
        let liftHistoryEnabled: Bool
        let strengthStandards: (any StrengthStandardsStore)?
        let bodyMass: (any BodyMassStore)?
        let workoutImport: (any WorkoutImportStore)?
        let workoutImportConfigured: Bool
        let workoutSources: (any WorkoutSourceStore)?
        let hevyConnections: HevyConnections?

        var hasWriteStores: Bool {
            workoutHistory != nil && bodyMass != nil && workoutSources != nil
        }
    }

    struct Awards: Sendable {
        let derivedAwards: (any DerivedAwardStore)?
        let derivedAwardConstants: DerivedAwardConstants
        let healthActivities: (any HealthActivityStore)?
        let activityScoringEnabled: Bool
        let activityAnswers: (any ActivityAnswerStore)?
        let diaryMaterialise: (@Sendable (Date, UserID) async -> Void)?

        var hasWriteStores: Bool {
            derivedAwards != nil && healthActivities != nil && activityAnswers != nil
        }
    }

    struct Energy: Sendable {
        let workoutEnergyDebits: (any WorkoutEnergyDebitStore)?
        let workoutEnergyDebitConstants: WorkoutEnergyDebitConstants
        let workoutEnergyCostRevisions: (any WorkoutEnergyCostRevisionStore)?
        let workoutEnergyXP: (any WorkoutEnergyXPStore)?
        let workoutEnergyXPConstants: WorkoutEnergyXPConstants
        let bonusWeekends: (any BonusWeekendStore)?
        let energySnapshots: (any RecoveryEnergySnapshotStore)?
        let workoutOutcomes: (any WorkoutOutcomeStore)?
        let workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy

        var hasWriteStores: Bool {
            workoutEnergyXP != nil && energySnapshots != nil && workoutOutcomes != nil
        }
    }

    struct Training: Sendable {
        let xpForecast: XPForecastService?
        let xpForecastEnabled: Bool
        let train: TrainService?
        let activityTracks: (any ActivityTrackStore)?
        let playerData: (any PlayerDataStore)?
        let friends: (any FriendStore)?
        let rival: (any RivalProfileStore)?

        var hasWriteStores: Bool {
            train != nil && activityTracks != nil && playerData != nil && train?.ownRoutines != nil
                && train?.ownExercises != nil && friends != nil && rival != nil
                && (xpForecast != nil || !xpForecastEnabled)
        }
    }

    struct Inventory: Sendable {
        let equipment: (any EquipmentStore)?
        let equipmentDiscoveries: (any EquipmentDiscoveryStore)?
        let collectionLog: (any CollectionLogStore)?
        let itemLog: (any ItemLogStore)?
        let sessionDrops: (any SessionDropStore)?
        let bag: (any BagStore)?
        let mixing: (any ItemMixStore)?
        let mixingEnabled: Bool
        let mixingWorkoutItemIDs: Set<ItemID>
        let drinking: (any ItemDrinkStore)?
        let outfits: OutfitLadder?
        let lamps: (any LampStore)?
        let whetstones: (any WhetstoneStore)?
        let shop: (any ShopStore)?

        var hasWriteStores: Bool {
            equipment != nil && equipmentDiscoveries != nil && sessionDrops != nil && bag != nil
                && mixing != nil && drinking != nil && lamps != nil && whetstones != nil && shop != nil
        }
    }

    struct Adventure: Sendable {
        let fights: (any FightStore)?
        let journey: (any JourneyStore)?
        let clueScrolls: (any ClueScrollStore)?
        let randomEvents: (any RandomEventStore)?
        let diaries: (any DiaryStore)?
        let seedGenerator: @Sendable () -> UInt64

        var hasWriteStores: Bool {
            fights != nil && journey != nil && randomEvents != nil && diaries != nil
        }
    }

    struct Operations: Sendable {
        let reconciliation: (any ReconciliationStore)?
        let content: (any ContentStore)?
        let monitoring: MonitoringReportBuilder?

        var hasWriteStores: Bool {
            content != nil
        }
    }
}
