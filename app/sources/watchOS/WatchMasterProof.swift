#if DEBUG
import Foundation
import IronroadCore
import SwiftUI

/// Explicit simulator review fixture. It injects reads into the shipping models
/// and opens the shipping routes. It never activates WC or loads saved secrets.
@MainActor
enum WatchMasterProof {
    static var screen: String? {
        if WatchTrainProof.state != nil || WatchTrainProof.runState != nil || WatchTrainProof.besideState != nil { return "train" }
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--watch-master-proof"), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
    nonisolated static let date = Date(timeIntervalSince1970: 1_788_942_540)
    static func settings() -> ConnectionSettings {
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: "watch-master-proof")!,
            activatesConnectivity: false, loadsStoredValues: false, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .missing }, watchProfileWriter: { _ in 0 })
        _ = settings.applyTransferredContext(.init(configuration: .init(serverURL: ServerWorld.dev.defaultURLString,
            readKey: "watch-master-fixture-only", notificationWriteKey: "", connectivityGeneration: 1),
            snapshot: WatchTrainProof.state == nil ? RecoveryEnergyPreviewFixtures.moonRestoration : RecoveryEnergyPreviewFixtures.noHistory), freshDelivery: true)
        return settings
    }
    /// The lamp ritual review (`--watch-lamp-ritual-review`): reads stamped with
    /// the real clock so the ritual's live-levels and fresh-stock gates open, and
    /// Quads at 27, one Lesser Lamp short of 28, as the approved frames draw it.
    static var lampRitualReview: Bool { ProcessInfo.processInfo.arguments.contains("--watch-lamp-ritual-review") }
    static var kineticsBalance: Int64 {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--watch-proof-kinetics"), args.indices.contains(index + 1),
              let value = Int64(args[index + 1]) else { return WatchTrainProof.state == nil ? 2_547 : 12 }
        return value
    }
    static var showsFading: Bool { ProcessInfo.processInfo.arguments.contains("--watch-proof-fading") }
    static let holding = [
        HoldingWorkout(id: "routine:b", title: "Pull B", skills: [.back, .biceps, .forearms], lastDoneAt: nil),
        HoldingWorkout(id: "routine:l", title: "Legs", skills: [.quads, .hamstrings], lastDoneAt: nil)]
    /// `--watch-proof-fading`: eight weeks in, then two weeks off.
    private static func fadingSample(_ skill: Skill) -> (lost: Int, dropsAt: Date?) {
        guard showsFading, skill != .flexibility else { return (0, nil) }
        let place = Skill.allCases.firstIndex(of: skill) ?? 0
        return ([0, 1, 5][place % 3], Date().addingTimeInterval(Double([1, 9, 12, 5][place % 4]) * 86_400))
    }
    static var skillsPayload: SkillsPayload {
        // The boards of Train have 55 on the strip.
        let levels: [Int] = WatchTrainProof.state == nil ? [30,29,1,14,12,1,lampRitualReview ? 27 : 24,20,1,1,14,1,1,1,1] : Skill.allCases.map { _ in 55 }
        return .init(skills: zip(Skill.allCases, levels).map { skill, starting in
            let xp = xp(level: starting, progress: lampRitualReview && skill == .quads ? 0.985 : 0.62)
                + (LampRitualReviewServer.shared.awarded[skill] ?? 0)
            let level = LampSpend.level(forTotalXP: Double(xp))
            let floor = LevelCurve.xp(forLevel: level)
            let ceiling = LevelCurve.xp(forLevel: level + 1)
            return .init(skill: skill.rawValue, displayName: skill.displayName, level: level,
                earnedXP: Double(xp), grantedXP: 0, totalXP: Double(xp),
                xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: xp), progress: Double(xp - floor) / Double(ceiling - floor),
                decayed: 0, peakLevel: level + fadingSample(skill).lost,
                decayStartsAt: fadingSample(skill).dropsAt == nil ? nil : .distantPast, dropsAt: fadingSample(skill).dropsAt)
        // 2,547 Kinetics, as in the QA rig's sample history, so the island and
        // the bag show a grouped figure and its pixel comma (app audit PC1).
        // `--watch-proof-kinetics <n>` overrides it, e.g. a five-digit balance
        // that the compact island has to squeeze.
        }, totalLevel: levels.reduce(0,+), kinetics: .init(balance: kineticsBalance, remainderUnits: 2_000_000))
    }
    private static func xp(level: Int, progress: Double) -> Int {
        let floor = LevelCurve.xp(forLevel: level)
        return floor + Int(Double(LevelCurve.xp(forLevel: level + 1) - floor) * progress)
    }
    /// Takes Hamstrings, 20 above, as close to its next level as Quads is.
    static var hamstringsWorkoutXP: Int { xp(level: 20, progress: 0.985) - xp(level: 20, progress: 0.62) }
    static func hub(settings: ConnectionSettings, notifications: WatchNotificationCoordinator) -> WatchWorkoutHub {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("watch-master-" + UUID().uuidString)
        let review = lampRitualReview
        let isLive = review || WatchBoxProof.isResult
        let readDate: @Sendable () -> Date = { isLive ? Date() : date }
        let skills = SkillGridViewModel(settings: settings,
            cache: .init(kind: "skills", rootURL: root, validate: ReadPayloadValidation.skills),
            now: readDate, request: { _, _ in await skillsPayload })
        let history = WatchWorkoutListViewModel(settings: settings,
            cache: .init(kind: "history", rootURL: root, validate: ReadPayloadValidation.workouts), now: { date },
            request: { _, _ in .init(workouts: [.init(id: "proof-push", title: "Push workout",
                startedAt: date.addingTimeInterval(-2_700), endedAt: date, exerciseCount: 3,
                attributions: [.init(skill: .chest, xp: 831), .init(skill: .triceps, xp: 246)], detailsAvailable: false)]) })
        let source = WatchScopedRead(settings: settings,
            cache: ReadSnapshotCache<WorkoutSyncPayload>.init(kind: "sync", rootURL: root, validate: ReadPayloadValidation.syncStatus),
            validate: ReadPayloadValidation.syncStatus, now: { date }, request: { _, _ in
                .init(configured: true, connectedAt: date.addingTimeInterval(-86_400), bootstrapCompletedAt: date,
                    lastSourceContactAt: date, lastCompletedSourceCheckAt: date, lastSuccessfulImportAt: date)
            })
        let equipped = screen != "unarmed" && screen != "inventory"
        let equipment = WatchEquipmentReadModel(settings: settings, rootURL: root, now: { date }, request: { _, _ in
            .init(items: [.init(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "proof-push",
                acquiredAt: date, isEquipped: equipped)])
        })
        // A held lamp stack proves `sh-watch-bag-stack-art`'s Inventory fix
        // (real Roadwarden art and a count, not the empty reserved box) on a
        // real review capture rather than only in unit tests.
        let bag = WatchBagReadModel(settings: settings, rootURL: root, now: readDate, request: { _, _ in await bagPayload })
        // Real accounts get a `bag:lamp_lesser` slot from the phone's own
        // arrangement sync (`PhoneInventoryScreen.availableIDs`); this fixture
        // has no phone, so it seeds the same slot directly or the fixture bag
        // above never actually reaches a screen.
        var arrangement = InventoryArrangement()
        arrangement.reconcile(availableIDs: ((WatchBoxProof.isResult ? [WatchBoxProof.shake.rawValue] : [])
            + ["lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant"])
            .map { BagInventoryProjection.Row.id(for: ItemID(rawValue: $0)) } + ["ironbound_barbell@proof-push", "clue:proof-clue"])
        settings.saveInventoryArrangement(arrangement)
        let hitPoints = WatchTrainProof.state == nil ? 36 : 62
        let character = WatchScopedRead(settings: settings,
            cache: ReadSnapshotCache<WatchCharacterPayload>.init(kind: "character", rootURL: root, validate: WatchResourceValidation.character),
            validate: WatchResourceValidation.character, now: { date }, request: { _, _ in
                .init(currentHitPoints: hitPoints, maximumHitPoints: hitPoints, combatLevel: 4, sampledAt: date)
            })
        let journey = WatchScopedRead(settings: settings,
            cache: ReadSnapshotCache<JourneyStatePayload>.init(kind: "journey", rootURL: root, validate: WatchResourceValidation.journey),
            validate: WatchResourceValidation.journey, now: { date }, request: { _, _ in
                .init(balance: 12, position: 3, regionID: "moor", spendable: 4)
            })
        let quests = WatchScopedRead(settings: settings,
            cache: ReadSnapshotCache<QuestsPayload>.init(kind: "quests", rootURL: root, validate: WatchResourceValidation.quests),
            validate: WatchResourceValidation.quests, now: { date }, request: { _, _ in
                .init(active: [.init(id: "proof-clue", template: "working_sets", conditionText: "Complete 12 working sets in one workout.",
                    skill: nil, target: 12, progress: 8, issuedAt: date.addingTimeInterval(-86_400), completedAt: nil,
                    completedWorkoutID: nil, reward: [.init(itemID: "casket", quantity: 1)])], completed: [])
            })
        let arrival = Date().addingTimeInterval(-86_400), departure = Date().addingTimeInterval(300_000)
        let arguments = ProcessInfo.processInfo.arguments
        let rook = RookSample.visit(arguments, grade: .standard, now: Date())
        let rivalBody = rook == nil ? nil : RookSample.outfit(arguments)?.rivalBody
        let visitor = RandomEventPayload(id: 1, visitorID: .roadwarden, templateID: .distanceOuting,
            params: RandomEventParameters(skill: .endurance, target: 8_000), conditionText: "Cover 8 km in one outing",
            pitch: .atLevel, targetLevel: 40, lampGrade: .standard, cosmeticAlreadyOwned: false,
            arrivedAt: arrival, departsAt: departure, completedAt: nil, reward: [], rewardWorkoutID: nil)
        let visits = WatchScopedRead(settings: settings,
            cache: ReadSnapshotCache<RandomEventsPayload>.init(kind: "visits", rootURL: root, validate: WatchResourceValidation.visits),
            validate: WatchResourceValidation.visits, now: { date }, request: { _, _ in
                RandomEventsPayload(enabled: true, active: rook ?? visitor, completed: [],
                                    liftingEnabled: rook != nil, rookEnabled: rook == nil ? nil : true, rivalBody: rivalBody)
            })
        let results = WatchResultStore(settings: settings, rootURL: root, request: { _, _ in
            if let inbox = try await WatchOutingProof.inbox { return inbox }
            return try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
                from: Data(#"{"schemaVersion":1,"items":[],"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8))
        }, requestOne: { _, _, _ in nil })
        return WatchWorkoutHub(settings: settings, notifications: notifications, skills: skills, history: history,
            source: source, results: results, equipment: equipment, bag: bag, character: character, journey: journey, quests: quests, visits: visits,
            actions: WatchBoxProof.actions(settings: settings),
            outings: WatchOutingProof.store(settings), drops: { _, _ in await WatchBoxProof.drops() },
            // The hub reads everything again every half minute, which would hide a lamp page that forgets to.
            sleep: { try await Task.sleep(for: review ? .seconds(3_600) : $0) })
    }
    /// Three of each lamp, less those the lamp review has rubbed.
    private static var bagPayload: BagPayload {
        let kinds: [ItemID] = ["lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant"]
        let lamps = kinds.compactMap { LampRitualReviewServer.shared.remaining(ItemStack(itemID: $0, quantity: 3)) }
        return WatchBoxProof.isResult || WatchBoxProof.isEntry ? WatchBoxProof.bag(holding: lamps)
            : .init(stacks: lamps, worn: [], coins: 0)
    }
    static func detail(settings: ConnectionSettings) -> WatchWorkoutDetailViewModel {
        if let entry = ApprovedLiftArtworkProof.selected {
            precondition(screen == "receipt" && ApprovedLiftArtworkProof.surface == "workout",
                "Selected Watch artwork requires the receipt workout route")
            return WatchWorkoutDetailViewModel(workoutID: ApprovedLiftArtworkProof.workout(entry).id, settings: settings,
                rootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                request: { _, _, _ in ApprovedLiftArtworkProof.workout(entry) })
        }
        return WatchWorkoutDetailViewModel(workoutID: "proof-push", settings: settings,
            rootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            request: { _, _, _ in
                .init(id: "proof-push", title: "Push workout", startedAt: date.addingTimeInterval(-2_700), endedAt: date,
                    attributions: [.init(skill: .chest, xp: 831), .init(skill: .triceps, xp: 246)],
                    exercises: [], detailsAvailable: false, detailMessage: "Saved workout XP. Detailed sets are unavailable for this receipt.")
            })
    }
    /// The proof workout is today's only one; the week had others.
    static func skillXP(_ skill: Skill, settings: ConnectionSettings) -> WatchSkillXPReadModel {
        WatchSkillXPReadModel(skill: skill, settings: settings,
            rootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            now: { date }, request: { _, _, skill in
                .init(skill: skill.rawValue, displayName: skill.displayName, activeEffects: [],
                    entries: [("Bench Press (Barbell)", 554), ("Incline Bench Press (Barbell)", 277)].map { name, xp in
                        .init(id: name, workoutID: "proof-push", workoutTitle: "Push workout", occurredAt: date,
                            exerciseIndex: 0, exerciseTitle: name, setCount: 3, xp: xp, kind: "earned", detailsAvailable: true)
                    }, hasMore: false,
                    weeklyXP: zip(SkillWeeklyXP.weekStarts(containing: date),
                                  [1_240, 2_080, 0, 1_730, 2_640, 2_310, 0, 1_980, 2_870, 2_450, 3_020, 2_312])
                        .map { WeeklyXPPayload(weekStart: $0, xp: $1) },
                    todayXP: 831)
            })
    }
    static var notificationPreview: LevelUpNotificationPreview? {
        guard let notice = try? LevelUpNotificationContent.make(
            eventID: "evt_00000000000000000000000000000081", skill: .chest, finalLevel: 30) else { return nil }
        return LevelUpNotificationPreview.parse(userInfo: ["schema_version": 1, "event_id": notice.eventID,
            "route": "workout_outcome", "icon_token": "skill.chest", "level_up_version": 1,
            "notification_id": notice.notificationID, "final_level": notice.finalLevel],
            title: notice.title, body: notice.body, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue)
    }
    static var path: [WatchOutcomeDestination] {
        switch screen {
        case "home": [.tab(.home)]
        case "train": WatchTrainProof.state == .home || WatchTrainProof.state == .homeDown ? [] : [.tab(.train)]
        case "skills": [.tab(.skills)]
        case "inventory": [.tab(.inventory)]
        case "equipment", "unarmed": [.tab(.wornEquipment)]
        case "settings", "celebration-notification": [.tab(.settings)]
        case "connection": [.connection]
        case "quest": [.tab(.quests)]
        case "energy": [.energy]
        case "recovery": [.recovery]
        case "resources": [.resources]
        case "move", "kinetics": [.journey]
        case "history": [.tab(.adventureLog)]
        case "skill", "levelup", "item", "receipt", "notification", "forge", "entry",
             "levels-lost-one", "levels-lost-many": [.proof(screen!)]
        default: []
        }
    }
}
#endif
