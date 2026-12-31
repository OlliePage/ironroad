import Foundation
import IronroadCore
import Hummingbird
import Logging

/// Builds liveness, the Hevy webhook receiver and authenticated app read routes.
///
/// Kept in the library rather than the executable so it can be exercised
/// without launching a process. The executable does nothing but read
/// configuration and start what this returns.
public enum WebhookRouter {

    /// The largest webhook body accepted.
    ///
    /// The real payload is a single workout ID — tens of bytes. This is a
    /// public endpoint, so the cap is what stops an unauthenticated caller
    /// forcing the process to buffer whatever it likes. Generous enough to
    /// survive Hevy adding fields, small enough to be uninteresting as a
    /// memory-exhaustion target.
    public static let maximumBodyBytes = 64 * 1024
    public static let maximumAppMutationBodyBytes = 8 * 1_024
    /// A long fight's choice list outgrows the mutation cap; named so a
    /// reviewer can find it.
    public static let maximumFightBodyBytes = 64 * 1_024
    /// A day carries at most a handful of Health outings; generous enough to
    /// survive a bulk catch-up submission, small enough to stay uninteresting
    /// as a memory-exhaustion target.
    public static let maximumDiaryOutingsBodyBytes = 16 * 1_024
    public static let maximumDiarySeenBodyBytes = 4 * 1_024
    /// The claim body carries no fields at all — just enough to admit `{}`.
    public static let maximumDiaryClaimBodyBytes = 64
    /// Strike and restore carry no fields either — same shape as a claim.
    public static let maximumDiaryTaskActionBodyBytes = 64
    /// A full published content document (Task 7): generous for Ollie's
    /// whole diary list, small enough to stay uninteresting as a
    /// memory-exhaustion target on an authenticated, low-traffic route.
    public static let maximumContentPublishBodyBytes = 1_024 * 1_024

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
        let router = Router()

        // Fly.io health checks hit this. It deliberately reports only
        // liveness: a health check that also pinged Hevy would take the
        // server out of rotation whenever Hevy had a wobble, which is the
        // opposite of what should happen — a Hevy outage should make ingest
        // fail loudly and retry, not make the receiver unreachable.
        router.get("/health") { _, _ in
            Response(status: .ok)
        }

        router.post(RouterPath(webhookPath)) { request, _ -> Response in
            let buffer: ByteBuffer
            do {
                buffer = try await request.body.collect(upTo: maximumBodyBytes)
            } catch {
                logger.warning("Webhook body exceeded \(maximumBodyBytes) bytes, or could not be read")
                return Response(status: .contentTooLarge)
            }

            let body = Data(buffer.readableBytesView)
            let headers = request.headers.map {
                (name: $0.name.canonicalName, value: $0.value)
            }

            let outcome = await ingest.receive(
                authorizationHeader: request.headers[.authorization],
                body: body,
                headers: headers
            )

            return Response(status: status(for: outcome))
        }

        // Hevy knows the webhook credential and must not thereby gain read
        // access to personal training history. The app uses a separate key.
        let appAuthenticator = AppAuthenticator(
            readAPIKey: readAPIKey,
            appWriteAPIKey: appWriteAPIKey,
            notificationWriteAPIKey: notificationWriteAPIKey,
            contentPublishAPIKey: contentPublishAPIKey,
            operatorAPIKey: operatorAPIKey
        )
        let callers = callers ?? SharedKeyCallers(authenticator: appAuthenticator)
        let players = PlayerRoutes(router: router, callers: callers, meter: meter)
        signIn.mount(on: router, players: players)
        watchKeys.mount(on: players)
        registerXPForecastRoutes(on: players, service: xpForecast, enabled: xpForecastEnabled, logger: logger)
        let fadingNotices = decayDigest.map { FadingNotices(decay: $0, forecasts: xpForecastEnabled ? xpForecast : nil, now: now) }
        registerTrainRoutes(on: players, service: train, ingest: ingest, workoutOutcomes: workoutOutcomes, now: now, logger: logger)
        registerActivityTrackRoutes(on: players, service: train, tracks: activityTracks, now: now, logger: logger)
        let medals = MedalReplies(train: train, medals: activityTracks, logger: logger)
        let comparisons = ComparisonReplies(train: train, tracks: activityTracks, history: workoutHistory, logger: logger)
        registerOwnRoutineRoutes(on: players, service: train, now: now, logger: logger)
        registerRoutineLibraryRoutes(on: players, service: train, now: now, logger: logger)
        registerOwnExerciseRoutes(on: players, service: train, now: now, logger: logger)
        registerWorkoutSourceRoutes(on: players, sources: workoutSources, connections: hevyConnections, now: now, logger: logger)
        HevyConnectionRoutes(connections: hevyConnections, logger: logger).mount(on: players)
        registerPlayerDataRoutes(on: players, data: playerData, now: now, logger: logger)
        registerFriendRoutes(on: players, store: friends, now: now, logger: logger)
        registerRivalRoutes(on: players, store: rival, train: train, now: now, logger: logger)

        // What `GET /sync` says, which the operator's summary repeats.
        @Sendable func syncStatus(for user: UserID) async throws -> WorkoutSyncPayload {
            let payload: WorkoutSyncPayload
            if let workoutImport {
                // The server's own Hevy is the owner's. Anybody else has the one
                // they connected, or none.
                var hevy = HevyConnectionPayload.State.server
                if user != .owner { hevy = try await hevyConnections?.status(for: user).known ?? .notConnected }
                let status = try await workoutImport.status(configured: workoutImportConfigured && hevy != .notConnected, for: user)
                payload = hevy == .refused ? status.failing(with: .sourceUnavailable) : status
            } else {
                payload = WorkoutSyncPayload(configured: false)
            }
            return payload.withLivePolicy(workoutXPFinalizationPolicy)
        }
        players.get("/sync", .read, refusal: .bare) { _, _, caller -> Response in
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(try await syncStatus(for: caller.user))
                return Response(status: .ok, headers: [.contentType: "application/json"], body: .init(byteBuffer: buffer))
            } catch {
                logger.error("Could not read workout sync status")
                return Response(status: .serviceUnavailable)
            }
        }

        players.get("/skills", .read, refusal: .bare) { request, _, caller -> Response in
            do {
                let user = caller.user
                let snapshot: DecaySkillSnapshot?
                let isThePhones = request.headers[.init("X-Ironroad-Decay-Forecast")!] == "1"
                if isThePhones {
                    snapshot = try await decayDigest?.skillsSnapshot(at: now(), for: user)
                } else {
                    snapshot = nil
                }
                let totals: [SkillTotals]
                if let snapshot { totals = snapshot.totals }
                else { totals = try await xpStore.totals(for: user) }
                let wallet = try await kinetics?.wallet(for: user)
                // Only for a picture, so levels never wait on a bag that cannot be read.
                var worn: [WornItemPayload]?
                do { worn = try await bag?.bag(for: user).worn }
                catch { logger.error("Could not read what is worn for the skills", metadata: ["error": .string(String(describing: error))]) }
                let payload = SkillsPayload(totals: totals, kinetics: wallet, decayForecast: snapshot?.forecast, bonusWeekend: try await bonusWeekends?.live(at: now()), decayStartsAt: snapshot?.decayStartsAt,
                                            dropDates: snapshot?.dropDates, levelFalls: snapshot?.levelFalls, bestPower: snapshot?.bestsHeld?.power,
                                            skillBests: request.headers[.init("X-Ironroad-Bests-Held")!] == "1" ? snapshot?.bestsHeld : nil, worn: worn)
                try payload.validateDecayForecast()
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(payload)
                if isThePhones, let xpLogs {
                    // The answer does not wait for this, nor fail with it.
                    let sentAt = now()
                    Task {
                        do {
                            try await xpLogs.keepSent(totals, at: sentAt, for: user)
                        } catch {
                            logger.error("Could not keep the XP that was sent", metadata: [
                                "player": .string(user.rawValue), "error": .string(String(describing: error))
                            ])
                        }
                    }
                }
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read skill totals", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.get("/skills/:skill/ledger", .read, refusal: .bare) { request, context, caller -> Response in
            guard let rawSkill = context.parameters.get("skill"),
                  let skill = Skill(rawValue: rawSkill)
            else {
                return Response(status: .notFound)
            }
            guard let skillLedger else {
                return Response(status: .serviceUnavailable)
            }

            let requestedLimit: Int
            if let rawLimit = request.uri.queryParameters["limit"] {
                guard let parsed = Int(rawLimit), parsed > 0 else {
                    return Response(status: .badRequest)
                }
                requestedLimit = min(parsed, skillLedgerConstants.maximumAwardLimit)
            } else {
                requestedLimit = skillLedgerConstants.defaultAwardLimit
            }

            do {
                // Capability gate (`nt-decay-warning-ux`, blocker fix): the
                // same opt-in shape as `X-Ironroad-Decay-Forecast` on
                // `/skills`. Without it, an older client that has never
                // heard of a `"decay"`-kind row keeps getting exactly the
                // awards it always did.
                let includeDecayEvents = request.headers[.init("X-Ironroad-Decay-Ledger")!] == "1"
                let page = try await skillLedger.entries(
                    for: skill,
                    awardLimit: requestedLimit,
                    includeDecayEvents: includeDecayEvents,
                    after: request.uri.queryParameters["after"].map(String.init),
                    user: caller.user
                )
                var activeEffects: [SkillActiveEffectPayload]
                if let equipment {
                    let state = try await equipment.state(for: caller.user)
                    var worn: BagPayload?
                    var barbell: ItemID?
                    if outfits != nil, let bag {
                        let held = try await withWornBoost(bag.bag(for: caller.user), for: caller.user)
                        barbell = Barbells.held(worn: held.wornBySlot, levelsBySkill: try await wearLevels(for: caller.user))
                        worn = held
                    }
                    activeEffects = EquipmentCatalog.activeEffects(
                        for: skill,
                        equippedItemIDs: state.equippedItemIDs,
                        liftingXPMultiplier: worn?.liftingXPMultiplier,
                        skillGear: worn?.skillGear,
                        barbell: barbell
                    )
                } else {
                    activeEffects = []
                }
                let scoringVersion = outfits == nil ? scoringVersion : .withOutfits
                if scoringVersion.neglect != nil {
                    let totals = try await xpStore.totals(for: caller.user)
                    if let effect = NeglectBonus.activeEffect(
                        for: skill,
                        totals: Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0) }),
                        version: scoringVersion
                    ) { activeEffects.append(effect) }
                }
                let payload = SkillLedgerPayload(
                    skill: skill.rawValue,
                    displayName: skill.displayName,
                    activeEffects: activeEffects,
                    entries: page.entries,
                    hasMore: page.hasMore, nextCursor: page.nextCursor,
                    weeklyXP: page.weeklyXP, todayXP: page.todayXP
                )
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(payload)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch is SkillLedgerContinuationError {
                return Response(status: .badRequest)
            } catch {
                logger.error("Could not read skill ledger", metadata: [
                    "skill": .string(skill.rawValue),
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.get("/workouts", .read, refusal: .bare) { _, _, caller -> Response in
            guard let workoutHistory else {
                return Response(status: .serviceUnavailable)
            }

            do {
                let user = caller.user
                var workouts = try await workoutHistory.recentWorkouts(
                    limit: workoutHistoryConstants.recentWorkoutLimit,
                    for: user
                )
                if let liftRecords {
                    let bests = try await liftRecords.newBests(workoutIDs: workouts.map(\.id), historyEnabled: liftHistoryEnabled, for: user)
                    // A row claims a best only when its page would show one:
                    // a page with exercises on it, evidence the phone accepts,
                    // and not a workout shown as it was before a later edit.
                    let eligible = bests.mapValues { $0.filter(\.isPresentationEligible) }
                    let claims = workouts.filter { $0.detailsAvailable && eligible[$0.id]?.isEmpty == false }.map(\.id)
                    if !claims.isEmpty {
                        let frozen = try await workoutHistory.frozenWorkoutIDs(among: claims, for: user)
                        let shown = Set(claims).subtracting(frozen)
                        for index in workouts.indices {
                            let row = workouts[index]
                            workouts[index].hasNewBest = shown.contains(row.id)
                            // Keep the old flag even when the first exercise has conflicting evidence.
                            guard workouts[index].hasNewBest, row.recoveryEnergyXP?.status != .pending,
                                  let records = eligible[row.id],
                                  let first = records.min(by: { $0.exerciseIndex < $1.exerciseIndex }),
                                  records.filter({ $0.exerciseIndex == first.exerciseIndex }).count == 1 else { continue }
                            workouts[index].bestSet = first
                        }
                    }
                }
                await medals.add(to: &workouts, for: caller)
                await comparisons.add(to: &workouts, for: caller)
                var buffer = ByteBuffer()
                let waiting = try await train?.workouts.waitingForWeight(for: user) ?? []
                try buffer.writeJSONEncodable(WorkoutListPayload(workouts: workouts, waiting: waiting))
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read workout history", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.delete("/workouts/:workoutID", .appWrite, refusal: .bare) { _, context, caller -> Response in
            guard let workoutHistory else { return Response(status: .serviceUnavailable) }
            guard let id = context.parameters.get("workoutID"), !id.isEmpty,
                  id.utf8.count <= workoutHistoryConstants.maximumWorkoutIDLength else {
                return Response(status: .badRequest)
            }
            do {
                guard try await workoutHistory.removeWorkout(id: id, for: caller.user) else {
                    return Response(status: .notFound)
                }
                return Response(status: .noContent)
            } catch {
                logger.error("Could not remove workout", metadata: ["error": .string(String(describing: error))])
                return Response(status: .serviceUnavailable)
            }
        }

        players.get("/workouts/:workoutID", .read, refusal: .bare) { request, context, caller -> Response in
            guard let workoutHistory else {
                return Response(status: .serviceUnavailable)
            }
            guard let workoutID = context.parameters.get("workoutID"),
                  !workoutID.isEmpty,
                  workoutID.utf8.count <= workoutHistoryConstants.maximumWorkoutIDLength
            else {
                return Response(status: .badRequest)
            }

            if let mode = request.uri.queryParameters["history"], mode != "original" { return Response(status: .badRequest) }
            do {
                let user = caller.user
                guard var workout = try await workoutHistory.workout(
                    id: workoutID,
                    frozenOriginal: request.uri.queryParameters["history"] == "original",
                    for: user
                ) else {
                    return Response(status: .notFound)
                }
                if request.uri.queryParameters["history"] == "original" || workout.frozenOriginal == true {
                    // Current record evidence cannot describe a frozen earlier set trace.
                    (workout.newBests, workout.records) = (nil, nil)
                } else if let liftRecords {
                    let bests = try await liftRecords.newBests(workoutIDs: [workoutID], historyEnabled: liftHistoryEnabled, for: user)
                    workout.newBests = bests[workoutID]
                    workout.records = try await liftRecords.workoutRecords(workoutIDs: [workoutID], historyEnabled: liftHistoryEnabled, for: user)[workoutID]
                }
                if request.uri.queryParameters["history"] != "original" { await medals.add(to: &workout, for: caller) }
                if request.uri.queryParameters["history"] != "original", workout.frozenOriginal != true { await comparisons.add(to: &workout, for: caller) }
                workout.resultID = try await workoutOutcomes?.resultID(ofWorkout: workoutID, for: user)
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(workout)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch is SkillLedgerContinuationError {
                return Response(status: .badRequest)
            } catch {
                logger.error("Could not read workout detail", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        // The collection log is personal training history like /skills, so
        // it needs the read key. It reads the template cache and the
        // workout trace only: a read here never touches the Hevy key, which
        // is why an unrefreshed cache answers 200 with empty groups rather
        // than fetching the library on demand.
        players.get("/collection-log", .read, refusal: .bare) { _, _, caller -> Response in
            guard let collectionLog else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await collectionLog.collectionLog(
                        for: caller.user
                    )
                )
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read the collection log", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        // Same shape as /collection-log (plan 2026-09-27, decision D2): a
        // read-only projection over the template cache, the immutable trace
        // and the counting-only Hevy history, gated by the read key. 404 for
        // an unknown or non-lifting skill, since only `Skill.lifting` has a
        // lifts page.
        players.get("/skills/:skill/lifts", .read, refusal: .bare) { _, context, caller -> Response in
            guard let rawSkill = context.parameters.get("skill"),
                  let skill = Skill(rawValue: rawSkill),
                  Skill.lifting.contains(skill)
            else {
                return Response(status: .notFound)
            }
            guard let liftRecords else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await liftRecords.skillLifts(
                        skill, historyEnabled: liftHistoryEnabled,
                        for: caller.user
                    )
                )
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read skill lifts", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        // One lift's session ledger (sh-lift-history), fetched when its page
        // opens rather than carried in the list above, which would otherwise
        // hold every set of every lift in the skill. The lift key is a
        // lower-cased name with spaces ("drag curl"), so it travels as a
        // query item rather than a path segment.
        players.get("/skills/:skill/lifts/sessions", .read, refusal: .bare) { request, context, caller -> Response in
            guard let rawSkill = context.parameters.get("skill"),
                  let skill = Skill(rawValue: rawSkill),
                  Skill.lifting.contains(skill)
            else {
                return Response(status: .notFound)
            }
            guard let key = request.uri.queryParameters["lift"].map(String.init),
                  !key.isEmpty, key.utf8.count <= 200
            else {
                return Response(status: .badRequest)
            }
            guard let liftRecords else {
                return Response(status: .serviceUnavailable)
            }
            do {
                guard let sessions = try await liftRecords.liftSessions(
                    skill, key: key, historyEnabled: liftHistoryEnabled,
                    for: caller.user
                ) else {
                    return Response(status: .notFound)
                }
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(sessions)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read lift sessions", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        // The OSRS-style count lines for one workout (plan 2026-09-27,
        // decision D2). Same workout ID validation as `GET /workouts/:workoutID`.
        players.get("/workouts/:workoutID/counts", .read, refusal: .bare) { _, context, caller -> Response in
            guard let liftRecords else {
                return Response(status: .serviceUnavailable)
            }
            guard let workoutID = context.parameters.get("workoutID"),
                  !workoutID.isEmpty,
                  workoutID.utf8.count <= workoutHistoryConstants.maximumWorkoutIDLength
            else {
                return Response(status: .badRequest)
            }
            do {
                guard let counts = try await liftRecords.workoutCounts(
                    workoutID: workoutID, historyEnabled: liftHistoryEnabled, for: caller.user
                ) else {
                    return Response(status: .notFound)
                }
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(counts)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read workout counts", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        // Same shape as /collection-log: a read-only projection over the
        // template cache and the immutable trace, gated by the read key.
        players.get("/strength-standards", .read, refusal: .bare) { _, _, caller -> Response in
            guard let strengthStandards else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await strengthStandards.strengthStandards(
                        for: caller.user
                    )
                )
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read strength standards", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        // Same shape again: a read-only projection, gated by the read key,
        // 503 when the server was composed without the store. Pets have no
        // mechanical effect, so unlike equipment there is nothing to equip.
        players.get("/pets", .read, refusal: .bare) { _, _, caller -> Response in
            guard let skillPets else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await skillPets.pets(for: caller.user)
                )
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read skill pets", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        // Same shape as `/pets`: a read-only projection, gated by the read
        // key, 503 when the server was composed without the store. An item,
        // once found, is never un-found, so there is no write side.
        players.get("/item-log", .read, refusal: .bare) { _, _, caller -> Response in
            guard let itemLog else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await itemLog.itemLog(for: caller.user)
                )
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read the item log", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        @Sendable func sessionDropsUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "Session drops are temporarily unavailable.")
        }

        // `it-drop-table`'s read side: every workout that rolled at least one
        // session drop, plus fragment set progress.
        players.get("/drops", .read) { _, _, caller -> Response in
            guard let sessionDrops else { return sessionDropsUnavailable() }
            do {
                return try apiJSONResponse(
                    .ok, try await sessionDrops.list(for: caller.user)
                )
            } catch {
                logger.error("Could not read session drops", metadata: [
                    "error": .string(String(describing: error))
                ])
                return sessionDropsUnavailable()
            }
        }

        // Credits one workout's session drop bundle to the bag. Idempotent:
        // a repeat call answers 200 with `duplicate: true` and the same
        // items, rather than crediting twice.
        players.post("/drops/:workoutID/open", .appWrite, watch: .ordinary) { _, context, caller -> Response in
            guard let sessionDrops else { return sessionDropsUnavailable() }
            guard let workoutID = context.parameters.get("workoutID") else {
                return apiError(.notFound, code: "unknown_workout", message: "No such workout.")
            }
            do {
                switch try await sessionDrops.open(
                    workoutID: workoutID, at: now(), for: caller.user
                ) {
                case .opened(let response):
                    return try apiJSONResponse(.ok, response)
                case .pending:
                    return apiError(.conflict, code: "drops_pending",
                        message: "This workout's Energy result is not final yet.")
                case .unknownWorkout:
                    return apiError(.notFound, code: "unknown_workout", message: "No such workout.")
                }
            } catch {
                logger.error("Could not open session drops", metadata: [
                    "error": .string(String(describing: error))
                ])
                return sessionDropsUnavailable()
            }
        }

        @Sendable func eventFailure(_ error: Error) -> Response {
            switch error as? RandomEventStoreError {
            case .notFound:
                return apiError(.notFound, code: "event_not_found", message: "This visitor could not be found.")
            case .invalidEvidence:
                return apiError(.badRequest, code: "event_invalid_evidence", message: "This proof does not match the visit.")
            case .conflict:
                return apiError(.conflict, code: "event_claim_conflict", message: "This visit already has a different proof.")
            default:
                return apiError(.serviceUnavailable, code: "service_unavailable", message: "Visitors are temporarily unavailable.")
            }
        }
        players.get("/events", .read) { request, _, caller -> Response in
            guard let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            do {
                let board = try await randomEvents.events(at: now(), for: caller.user)
                return try apiJSONResponse(.ok, board.forClient(rookVisits: request.headers[.init("X-Ironroad-Rook-Visits")!] == "1"))
            } catch { return eventFailure(error) }
        }
        players.post("/events/capability", .appWrite) { request, _, caller -> Response in
            guard let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            do {
                let data = try await collectDerivedAwardBody(request, constants: .default)
                let capability = try decodeExactJSON(RandomEventCapabilityRequest.self, from: data, keys: [],
                    optionalKeys: RandomEventCapabilityRequest.keys)
                // An empty request answers for nobody, and a null is not an answer.
                guard !capability.answers.isEmpty || capability.smithWager != nil || capability.rookVisits != nil else {
                    throw StrictJSONError.invalid
                }
                let user = caller.user
                let date = now()
                try await randomEvents.setCapability(capability, at: date, for: user)
                let board = try await randomEvents.events(at: date, for: user)
                return try apiJSONResponse(.ok, board.forClient(rookVisits: request.headers[.init("X-Ironroad-Rook-Visits")!] == "1"))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The visitor request is too large.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the visitor contract.")
            } catch { return eventFailure(error) }
        }
        players.post("/events/rook/reply", .appWrite) { request, _, caller -> Response in
            guard let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            do {
                let data = try await collectDerivedAwardBody(request, constants: .default)
                let reply = try decodeExactJSON(RookVisitReply.self, from: data, keys: ["id", "stretch"])
                guard reply.id > 0 else { throw StrictJSONError.invalid }
                return try apiJSONResponse(.ok, try await randomEvents.replyToRook(reply, at: now(), for: caller.user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The visitor request is too large.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "Choose a rematch or a stretch.")
            } catch { return eventFailure(error) }
        }
        players.post("/events/wager", .appWrite) { request, _, caller -> Response in
            guard let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            do {
                let data = try await collectDerivedAwardBody(request, constants: .default)
                let decision = try decodeExactJSON(SmithWagerDecision.self, from: data, keys: ["id", "accept"])
                guard !decision.id.isEmpty else { throw StrictJSONError.invalid }
                return try apiJSONResponse(.ok, try await randomEvents.decideSmithWager(decision, at: now(), for: caller.user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The visitor request is too large.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the wager.")
            } catch RandomEventStoreError.conflict {
                return apiError(.conflict, code: "wager_changed", message: "Check your latest wager in Visitors.")
            } catch { return eventFailure(error) }
        }
        players.post("/events/wager/seen", .appWrite) { request, _, caller -> Response in
            guard let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            do {
                let data = try await collectDerivedAwardBody(request, constants: .default)
                let farewell = try decodeExactJSON(SmithFarewellRequest.self, from: data, keys: ["id"])
                guard !farewell.id.isEmpty, !farewell.id.utf8.contains(0) else { throw StrictJSONError.invalid }
                return try apiJSONResponse(.ok, try await randomEvents.markSmithFarewell(farewell, at: now(), for: caller.user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The visitor request is too large.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the wager.")
            } catch RandomEventStoreError.conflict {
                return apiError(.conflict, code: "wager_changed", message: "Check your latest wager in Visitors.")
            } catch { return eventFailure(error) }
        }
        players.post("/events/:eventID/complete", .appWrite, watch: .ordinary) { request, context, caller -> Response in
            guard let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            guard let rawID = context.parameters.get("eventID"), let eventID = Int64(rawID), eventID > 0 else {
                return apiError(.badRequest, code: "invalid_request", message: "The visitor ID is invalid.")
            }
            do {
                let data = try await collectDerivedAwardBody(request, constants: .default)
                let proof = try decodeExactJSON(RandomEventCompletionRequest.self, from: data,
                    keys: ["awardID", "startedAt", "endedAt", "formulaVersion", "satisfied"])
                return try apiJSONResponse(.ok, try await randomEvents.complete(eventID: eventID,
                    request: proof, at: now(), for: caller.user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The visitor request is too large.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the visitor contract.")
            } catch { return eventFailure(error) }
        }

        players.post("/events/:eventID/seen", .appWrite) { request, context, caller -> Response in
            guard let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            guard let rawID = context.parameters.get("eventID"), let eventID = Int64(rawID), eventID > 0 else {
                return apiError(.badRequest, code: "invalid_request", message: "The visitor ID is invalid.")
            }
            do {
                let data = try await collectDerivedAwardBody(request, constants: .default)
                let seen = try decodeExactJSON(RandomEventSeenRequest.self, from: data, keys: ["rewarded"])
                return try apiJSONResponse(.ok, try await randomEvents.markSeen(eventID: eventID,
                    rewarded: seen.rewarded, at: now(), for: caller.user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The visitor request is too large.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the visitor contract.")
            } catch { return eventFailure(error) }
        }

        @Sendable func diaryFailure(_ error: Error) -> Response {
            switch error as? DiaryStoreError {
            case .unavailable:
                return apiError(.serviceUnavailable, code: "diaries_unavailable",
                    message: "The diaries are not switched on for this server.")
            case .notFound:
                return apiError(.notFound, code: "diary_not_found", message: "That diary or tier does not exist.")
            case .invalid(let reason):
                return apiError(.badRequest, code: "diary_outing_invalid",
                    message: "The request does not match the diary contract.", reason: reason)
            case .tierIncomplete:
                return apiError(.conflict, code: "diary_tier_incomplete",
                    message: "Every task in the tier must be complete before its reward is claimed.")
            case .taskNotDone:
                return apiError(.conflict, code: "diary_task_not_done", message: "That task is not currently done.")
            case .taskNotStruck:
                return apiError(.conflict, code: "diary_task_not_struck", message: "That task has no strike on record.")
            case nil:
                logger.error("Diary request failed", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The diaries are temporarily unavailable.")
            }
        }

        // Strike and restore share every failure `diaryFailure` handles
        // except `.notFound`, which names a task here, not a diary or tier.
        @Sendable func diaryTaskFailure(_ error: Error) -> Response {
            if case .notFound = error as? DiaryStoreError {
                return apiError(.notFound, code: "diary_task_not_found", message: "That task does not exist.")
            }
            return diaryFailure(error)
        }

        // `GET /diaries`: read scope only, as `/events` is.
        players.get("/diaries", .read) { _, _, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            do {
                let book = try await diaries.diaries(at: now(), for: caller.user)
                let asks = train?.wantsOlderOutings(of: caller.user) ?? false
                return try apiJSONResponse(.ok, asks ? book.wantingOlderOutings() : book)
            } catch { return diaryFailure(error) }
        }

        // The duplicate-key scan is off for this body (the outings repeat
        // keys by design, as a fight's play list does). Each outing's exact key set is then checked by hand with
        // `JSONSerialization`. Not detected: a key repeated inside one
        // outing object, or a repeated top-level `outings` key — the same
        // fight choice-list precedent leaves those alone, since only the
        // player's own iPhone or Watch, with a key that may write, can send one.
        players.post("/diaries/outings", .appWrite, watch: .replay) { request, _, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiaryOutingsBodyBytes)
                let submission = try decodeFightJSON(DiaryOutingSubmission.self, from: data, keys: ["outings"])
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let outings = object["outings"] as? [[String: Any]] else {
                    throw StrictJSONError.invalid
                }
                let requiredOutingKeys: Set<String> = ["id", "kind", "startedAt", "endedAt", "durationSeconds"]
                let optionalOutingKeys: Set<String> = ["distanceMetres", "ascentMetres"]
                for outing in outings {
                    let keys = Set(outing.keys)
                    guard requiredOutingKeys.isSubset(of: keys),
                          keys.subtracting(requiredOutingKeys).isSubset(of: optionalOutingKeys) else {
                        throw StrictJSONError.invalid
                    }
                }
                let user = caller.user
                let receivedAt = now()
                if caller.isWatch, let reason = WatchBounds.refusal(of: submission, at: receivedAt) {
                    throw DiaryStoreError.invalid(reason)
                }
                return try apiJSONResponse(.ok, try await diaries.recordOutings(submission, at: receivedAt, for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryOutingsBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the diary outing contract.")
            } catch { return diaryFailure(error) }
        }

        players.post("/diaries/seen", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiarySeenBodyBytes)
                let acknowledgement = try decodeExactJSON(DiaryAcknowledgement.self, from: data, keys: ["taskIDs"])
                let user = caller.user
                return try apiJSONResponse(.ok, try await diaries.acknowledge(acknowledgement, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiarySeenBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the diary contract.")
            } catch { return diaryFailure(error) }
        }

        players.post("/diaries/:diary/:tier/claim", .appWrite, watch: .ordinary) { request, context, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard let diary = context.parameters.get("diary").flatMap(DiaryID.init(rawValue:)),
                  let tier = context.parameters.get("tier").flatMap(DiaryTier.init(rawValue:)) else {
                return diaryFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiaryClaimBodyBytes)
                // No wire type: the route accepts nothing to decode, only
                // the two shapes an empty-bodied claim can arrive in.
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = caller.user
                return try apiJSONResponse(.ok, try await diaries.claimReward(
                    diary: diary, tier: tier, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryClaimBodyBytes) bytes.")
            } catch StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The claim body must be empty or {}.")
            } catch { return diaryFailure(error) }
        }

        players.post("/diaries/tasks/:taskID/strike", .appWrite) { request, context, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard let taskID = context.parameters.get("taskID") else {
                return diaryTaskFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiaryTaskActionBodyBytes)
                // Same empty-bodied shape as claim: nothing to decode.
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = caller.user
                return try apiJSONResponse(.ok, try await diaries.strike(taskID: taskID, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryTaskActionBodyBytes) bytes.")
            } catch StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The strike body must be empty or {}.")
            } catch { return diaryTaskFailure(error) }
        }

        players.post("/diaries/tasks/:taskID/restore", .appWrite) { request, context, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard let taskID = context.parameters.get("taskID") else {
                return diaryTaskFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiaryTaskActionBodyBytes)
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = caller.user
                return try apiJSONResponse(.ok, try await diaries.restore(taskID: taskID, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryTaskActionBodyBytes) bytes.")
            } catch StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The restore body must be empty or {}.")
            } catch { return diaryTaskFailure(error) }
        }

        // `POST /content` (Task 7): Ollie's `content.py publish`, never the
        // phone, so it checks its own key and asks for no player.
        // Availability is checked before the credential — a caller with no
        // credential at all learns only that the route exists.
        router.post("/content") { request, _ -> Response in
            guard contentPublishAPIKey != nil, let content else {
                return apiError(.serviceUnavailable, code: "content_publishing_unavailable",
                    message: "Publishing is not switched on for this server.")
            }
            guard appAuthenticator.verify(scope: .contentPublish, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumContentPublishBodyBytes)
                let document = try decodeFightJSON(ContentDocument.self, from: data,
                    keys: Set(ContentDocument.publishKeys))
                let receipt = try await content.publish(document, at: now())
                return try apiJSONResponse(.ok, receipt)
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumContentPublishBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the content document contract.")
            } catch let ContentStoreError.invalid(problems) {
                return apiError(.badRequest, code: "content_invalid", message: "The content has problems.",
                    problems: problems.map(\.description))
            } catch {
                logger.error("Content publish failed", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Publishing is temporarily unavailable.")
            }
        }

        @Sendable func clueScrollsUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "Quests are temporarily unavailable.")
        }

        // `it-quests`'s read side: every active and completed clue scroll.
        // Nothing here issues or judges a scroll — that happens inside the
        // score commit; this only reads what it wrote.
        players.get("/quests", .read) { _, _, caller -> Response in
            guard let clueScrolls else { return clueScrollsUnavailable() }
            do {
                return try apiJSONResponse(
                    .ok,
                    try await clueScrolls.quests(
                        at: now(), for: caller.user
                    )
                )
            } catch {
                logger.error("Could not read quests", metadata: [
                    "error": .string(String(describing: error))
                ])
                return clueScrollsUnavailable()
            }
        }

        // The operator's key opens the two reports below. The shared read key
        // does too until the shared keys are turned off (step 17 of
        // `docs/superpowers/specs/2026-12-22-sign-in-design.md`). A player's
        // own key, which is one that belongs to a sign-in, never does.
        @Sendable func mayReadReports(_ request: Request) async -> Bool {
            let header = request.headers[.authorization]
            if appAuthenticator.verify(scope: .operator, header: header) == .authenticated { return true }
            guard case .caller(let caller) = await callers.identify(
                scope: .read, cost: .ordinary, watch: nil, header: header) else {
                return false
            }
            return caller.signInID == nil && !caller.isWatch
        }

        // Detection, not correction: this route changes no XP. It surfaces
        // the drift `WorkoutReconciliationService` finds so a silent Hevy
        // failure is visible instead of quiet — the runbook's one failure
        // the spec forbids.
        router.get("/reconciliation") { request, _ -> Response in
            guard await mayReadReports(request) else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let reconciliation else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Workout reconciliation is temporarily unavailable.")
            }
            do {
                return try apiJSONResponse(
                    .ok, try await reconciliation.list(for: .owner)
                )
            } catch {
                logger.error("Could not read workout reconciliation", metadata: [
                    "error": .string(String(describing: error))
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Workout reconciliation is temporarily unavailable.")
            }
        }

        @Sendable func uncached(_ response: Response) -> Response {
            var response = response
            response.headers[.cacheControl] = "no-store"
            return response
        }

        // `pl-monitoring`: one authenticated report an external monitor pages
        // on, evaluating every signal the runbook's §9 otherwise tells an
        // operator to check by hand. Never cached — a monitor must always see
        // this instant's state, never a stale one an intermediary held on to.
        router.get("/health/report") { request, _ -> Response in
            guard await mayReadReports(request) else {
                return uncached(apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route."))
            }
            guard let monitoring else {
                return uncached(apiError(.serviceUnavailable, code: "monitoring_unavailable",
                    message: "Monitoring is temporarily unavailable."))
            }

            let report = await monitoring.report(at: now(), for: .owner)
            let status: HTTPResponse.Status = report.status == .critical ? .serviceUnavailable : .ok
            return uncached(try apiJSONResponse(status, report))
        }

        // Every store a write route needs. A route without its store answers
        // 503, so one a release forgot to wire shows here before a player
        // meets it. `OperatorSummaryTests` holds this list to the routes.
        let writeStores: [Any?] = [
            workoutHistory, equipment, equipmentDiscoveries, bodyMass, decayPause, decaySpeed, derivedAwards,
            healthActivities, activityAnswers, sessionDrops, workoutEnergyXP, energySnapshots,
            workoutOutcomes, notificationPreferences, devicePushRegistrations, fights, bag, mixing,
            drinking, lamps, whetstones, journey, shop, randomEvents, diaries, content, train, activityTracks,
            workoutSources, playerData, train?.ownRoutines, train?.ownExercises, friends, rival
        ]
        let writeStoresReady = writeStores.allSatisfy { $0 != nil } && (xpForecast != nil || !xpForecastEnabled)
            && signIn.hasItsStores

        // The checks made of the live server at every release
        // (`docs/operations/production-runbook.md`), in one answer. For the
        // operator's key alone: it is `owner`'s record, and it only reads.
        router.get("/operator/summary") { request, _ -> Response in
            func unavailable() -> Response {
                uncached(apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The operator's summary is temporarily unavailable."))
            }

            switch appAuthenticator.verify(scope: .operator, header: request.headers[.authorization]) {
            case .authenticated: break
            case .missing, .mismatch:
                return uncached(apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route."))
            case .unavailable:
                return uncached(apiError(.serviceUnavailable, code: "operator_unavailable",
                    message: "This server has no operator key."))
            }
            guard let workoutHistory, let equipment, let workoutEnergyDebits, let workoutEnergyXP else {
                return unavailable()
            }
            do {
                let user = UserID.owner
                let skills = SkillsPayload(totals: try await xpStore.totals(for: user))
                let latest = try await workoutHistory.recentWorkouts(limit: 1, for: user).first
                var debits = 0
                var cursor: Int64 = 0
                var page: RecoveryEnergyWorkoutDebitPagePayload
                repeat {
                    page = try await workoutEnergyDebits.debits(
                        after: cursor, limit: workoutEnergyDebitConstants.maximumLimit, for: user).validated(after: cursor)
                    debits += page.debits.count
                    cursor = page.nextCursor
                } while page.hasMore
                let challenges = try await workoutEnergyXP.pendingChallenges(
                    limit: workoutEnergyXPConstants.maximumLimit, for: user).challenges
                return uncached(try apiJSONResponse(.ok, OperatorSummary(
                    skillCount: skills.skills.count,
                    totalLevel: skills.totalLevel,
                    latestWorkout: latest.map { .init(id: $0.id, totalXP: $0.totalXP) },
                    equipment: try await equipment.state(for: user).items.map {
                        .init(id: $0.item.id.rawValue, isEquipped: $0.isEquipped)
                    },
                    energyFeeds: .init(workoutDebits: debits, xpChallenges: challenges.count),
                    sync: try await syncStatus(for: user),
                    writeStoresReady: writeStoresReady)))
            } catch {
                logger.error("Could not read the operator's summary", metadata: [
                    "error": .string(String(describing: error))
                ])
                return unavailable()
            }
        }

        players.get("/equipment", .read, refusal: .bare) { _, _, caller -> Response in
            guard let equipment else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await equipment.state(for: caller.user)
                )
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read equipment state", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.put("/equipment/slots/:slot", .appWrite, watch: .ordinary, refusal: .bare) { request, context, caller -> Response in
            guard let equipment else {
                return Response(status: .serviceUnavailable)
            }
            guard let rawSlot = context.parameters.get("slot"),
                  let slot = EquipmentSlot(rawValue: rawSlot) else {
                return Response(status: .notFound)
            }

            let body: ByteBuffer
            do {
                body = try await request.body.collect(upTo: 2 * 1_024)
            } catch {
                return Response(status: .contentTooLarge)
            }
            let update: EquipmentSlotUpdateRequest
            do {
                update = try JSONDecoder().decode(
                    EquipmentSlotUpdateRequest.self,
                    from: Data(body.readableBytesView)
                )
            } catch {
                return Response(status: .badRequest)
            }

            do {
                switch try await equipment.update(
                    slot: slot,
                    itemID: update.itemID,
                    copyID: update.copyID,
                    at: now(),
                    for: caller.user
                ) {
                case .updated(let state):
                    var buffer = ByteBuffer()
                    try buffer.writeJSONEncodable(state)
                    return Response(
                        status: .ok,
                        headers: [.contentType: "application/json"],
                        body: .init(byteBuffer: buffer)
                    )
                case .itemNotOwned:
                    return Response(status: .notFound)
                case .slotMismatch:
                    return Response(status: .badRequest)
                case .broken:
                    return itemBroken()
                }
            } catch {
                logger.error("Could not update equipment slot", metadata: [
                    "slot": .string(slot.rawValue),
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.post("/equipment/copies/:copyID/discard", .appWrite, refusal: .bare) { _, context, caller -> Response in
            guard let equipment else {
                return Response(status: .serviceUnavailable)
            }
            guard let copyID = context.parameters.get("copyID") else {
                return Response(status: .notFound)
            }

            do {
                switch try await equipment.discard(
                    copyID: copyID,
                    at: now(),
                    for: caller.user
                ) {
                case .discarded(let state):
                    var buffer = ByteBuffer()
                    try buffer.writeJSONEncodable(state)
                    return Response(
                        status: .ok,
                        headers: [.contentType: "application/json"],
                        body: .init(byteBuffer: buffer)
                    )
                case .notFound:
                    return Response(status: .notFound)
                }
            } catch {
                logger.error("Could not discard equipment copy", metadata: [
                    "copyID": .string(copyID),
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.get("/energy/workout-debits", .read, refusal: .bare) { request, _, caller -> Response in
            let query = request.uri.queryParameters
            guard query.allSatisfy({ item in
                item.key == "after" || item.key == "limit"
            }),
            query[values: "after"].count <= 1,
            query[values: "limit"].count <= 1
            else {
                return Response(status: .badRequest)
            }

            let after: Int64
            if let rawAfter = query["after"] {
                guard let parsed = Int64(rawAfter), parsed >= 0 else {
                    return Response(status: .badRequest)
                }
                after = parsed
            } else {
                after = 0
            }

            let limit: Int
            if let rawLimit = query["limit"] {
                guard let parsed = Int(rawLimit),
                      (1...workoutEnergyDebitConstants.maximumLimit)
                        .contains(parsed)
                else {
                    return Response(status: .badRequest)
                }
                limit = parsed
            } else {
                limit = workoutEnergyDebitConstants.defaultLimit
            }

            guard let workoutEnergyDebits else {
                return Response(status: .serviceUnavailable)
            }
            do {
                let payload = try await workoutEnergyDebits.debits(
                    after: after,
                    limit: limit,
                    for: caller.user
                )
                try payload.validated(after: after)
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(payload)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read workout Energy debits", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        // Rules v3: re-priced workouts, in revision order. A separate feed so
        // the debit feed older phones decode strictly never changes.
        players.get("/energy/workout-cost-revisions", .read, refusal: .bare) { request, _, caller -> Response in
            let query = request.uri.queryParameters
            guard query.allSatisfy({ $0.key == "after" || $0.key == "limit" }),
                  query[values: "after"].count <= 1, query[values: "limit"].count <= 1 else {
                return Response(status: .badRequest)
            }
            var after: Int64 = 0
            if let rawAfter = query["after"] {
                guard let parsed = Int64(rawAfter), parsed >= 0 else { return Response(status: .badRequest) }
                after = parsed
            }
            var limit = workoutEnergyDebitConstants.defaultLimit
            if let rawLimit = query["limit"] {
                guard let parsed = Int(rawLimit), (1...workoutEnergyDebitConstants.maximumLimit).contains(parsed) else {
                    return Response(status: .badRequest)
                }
                limit = parsed
            }
            guard let workoutEnergyCostRevisions else { return Response(status: .serviceUnavailable) }
            do {
                let payload = try await workoutEnergyCostRevisions.revisions(
                    after: after, limit: limit, for: caller.user)
                try payload.validated(after: after)
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(payload)
                return Response(status: .ok, headers: [.contentType: "application/json"], body: .init(byteBuffer: buffer))
            } catch {
                logger.error("Could not read workout Energy cost revisions", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.get("/energy/xp-challenges", .read, refusal: .bare) { request, _, caller -> Response in
            let query = request.uri.queryParameters
            guard query.allSatisfy({ $0.key == "limit" }),
                  query[values: "limit"].count <= 1 else {
                return Response(status: .badRequest)
            }
            let limit: Int
            if let rawLimit = query["limit"] {
                guard let parsed = Int(rawLimit),
                      (1...workoutEnergyXPConstants.maximumLimit)
                        .contains(parsed) else {
                    return Response(status: .badRequest)
                }
                limit = parsed
            } else {
                limit = workoutEnergyXPConstants.defaultLimit
            }
            guard let workoutEnergyXP else {
                return Response(status: .serviceUnavailable)
            }
            do {
                let payload = try await workoutEnergyXP.pendingChallenges(
                    limit: limit,
                    for: caller.user
                )
                try payload.validated()
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(payload)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read pending Energy XP challenges", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.get("/energy/reading", .read, refusal: .bare) { request, _, caller -> Response in
            guard request.uri.queryParameters.isEmpty else { return Response(status: .badRequest) }
            guard let energySnapshots else { return Response(status: .serviceUnavailable) }
            do {
                return try apiJSONResponse(.ok, try await energySnapshots.reading(for: caller.user).validated())
            } catch {
                logger.error("Could not read the Energy reading", metadata: ["error": .string(String(describing: error))])
                return Response(status: .serviceUnavailable)
            }
        }

        players.put("/energy/snapshots/:snapshotID", .appWrite, refusal: .bare) { request, context, caller -> Response in
            guard let energySnapshots else { return Response(status: .serviceUnavailable) }
            let body: Data
            do { body = Data(try await request.body.collect(upTo: 4 * 1024).readableBytesView) }
            catch {
                logger.warning("Energy snapshot rejected", metadata: ["reason": "size"])
                return Response(status: .contentTooLarge)
            }
            let payload: RecoveryEnergySnapshotUploadPayload
            do {
                // The nine derived fields, plus only the named optional v3
                // fields: unknown health/device fields must not be silently
                // accepted by Codable's default behaviour.
                let object = try JSONSerialization.jsonObject(with: body)
                let required: Set<String> = [
                    "schemaVersion", "snapshotID", "storeInstanceID", "ledgerRevision", "energyRulesVersion",
                    "balance", "asOf", "workoutCursor", "passiveAnchor"
                ]
                guard let fields = object as? [String: Any], required.isSubset(of: fields.keys),
                      Set(fields.keys).isSubset(of: required.union(RecoveryEnergySnapshotUploadPayload.optionalKeys))
                else {
                    logger.warning("Energy snapshot rejected", metadata: ["reason": "structure"])
                    return Response(status: .badRequest)
                }
                payload = try APIJSONCoding.decode(RecoveryEnergySnapshotUploadPayload.self, from: body)
                guard payload.snapshotID == context.parameters.get("snapshotID") else {
                    logger.warning("Energy snapshot rejected", metadata: ["reason": "path mismatch"])
                    return Response(status: .badRequest)
                }
                try payload.validated()
            } catch RecoveryEnergySnapshotValidationError.unsupportedSchemaVersion,
                    RecoveryEnergySnapshotValidationError.unsupportedEnergyRulesVersion {
                logger.warning("Energy snapshot rejected", metadata: ["reason": "version"])
                return Response(status: .badRequest)
            } catch {
                logger.warning("Energy snapshot rejected", metadata: ["reason": "structure"])
                return Response(status: .badRequest)
            }
            do {
                let result = try await energySnapshots.store(payload, body: body, receivedAt: now(),
                    for: caller.user)
                switch result {
                case .stored(let receipt), .duplicate(let receipt):
                    return Response(status: .ok, headers: [.contentType: "application/json"],
                        body: .init(byteBuffer: ByteBuffer(data: try APIJSONCoding.encode(receipt))))
                case .conflict:
                    logger.warning("Energy snapshot rejected", metadata: ["reason": "conflict"])
                    return Response(status: .conflict)
                case .keptElsewhere:
                    return apiError(.conflict, code: "energy_kept_elsewhere",
                        message: "Another device keeps this player's Energy.")
                case .invalid:
                    return Response(status: .badRequest)
                }
            } catch {
                logger.error("Could not store Energy snapshot")
                return Response(status: .serviceUnavailable)
            }
        }

        players.put("/energy/workouts/:workoutID/xp-finalisation", .appWrite, refusal: .bare) { request, context, caller -> Response in
            guard let workoutEnergyXP else {
                return Response(status: .serviceUnavailable)
            }
            guard let workoutID = context.parameters.get("workoutID"),
                  !workoutID.isEmpty,
                  workoutID.utf8.count <= 256 else {
                return Response(status: .badRequest)
            }

            let buffer: ByteBuffer
            do {
                buffer = try await request.body.collect(
                    upTo: workoutEnergyXPConstants.maximumBodyBytes
                )
            } catch {
                return Response(status: .contentTooLarge)
            }
            let attestation: RecoveryEnergyXPAttestationPayload
            do {
                attestation = try JSONDecoder().decode(
                    RecoveryEnergyXPAttestationPayload.self,
                    from: Data(buffer.readableBytesView)
                )
                guard attestation.workoutID == workoutID else {
                    return Response(status: .badRequest)
                }
                try attestation.validated()
            } catch {
                return Response(status: .badRequest)
            }

            do {
                let result = try await workoutEnergyXP.apply(
                    attestation,
                    for: caller.user
                )
                switch result {
                case .applied(let outcome), .duplicate(let outcome),
                     .pending(let outcome):
                    var responseBuffer = ByteBuffer()
                    try responseBuffer.writeJSONEncodable(outcome)
                    return Response(
                        status: .ok,
                        headers: [.contentType: "application/json"],
                        body: .init(byteBuffer: responseBuffer)
                    )
                case .conflict:
                    return Response(status: .conflict)
                case .stale:
                    return Response(status: .preconditionFailed)
                case .invalid:
                    return Response(status: .badRequest)
                case .notFound:
                    return Response(status: .notFound)
                }
            } catch let error as RecoveryEnergyXPValidationError {
                logger.warning("Energy XP attestation rejected", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .badRequest)
            } catch {
                logger.error("Could not apply Energy XP attestation", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        players.get("/outcomes", .read) { request, _, caller -> Response in
            let query = request.uri.queryParameters
            guard query.allSatisfy({ $0.key == "state" || $0.key == "limit" }),
                  query[values: "state"].count == 1,
                  query["state"] == "unseen",
                  query[values: "limit"].count <= 1 else {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            }
            let limit: Int
            if let rawLimit = query["limit"] {
                guard let parsed = Int(rawLimit), (1...50).contains(parsed) else {
                    return apiError(.badRequest, code: "invalid_request",
                        message: "The outcome limit must be from 1 to 50.")
                }
                limit = parsed
            } else {
                limit = 20
            }
            guard let workoutOutcomes else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
            do {
                return try apiJSONResponse(
                    .ok,
                    WorkoutOutcomeListPayload(
                        page: try await workoutOutcomes.unseen(
                            limit: limit,
                            includeDecayDigests: request.headers[.init("X-Ironroad-Decay-Digest")!] == "1",
                            for: caller.user
                        )
                    ), kinetics: request.headers[.init("X-Ironroad-Kinetics")!] == "1",
                    outcomeExtras: request.headers[.init("X-Ironroad-Outcome-Extras")!] == "1",
                    brokenGear: request.headers[.init("X-Ironroad-Broken-Gear")!] == "1",
                    bests: request.headers[.init("X-Ironroad-Outcome-Bests")!] == "1"
                )
            } catch {
                logger.error("Could not read unseen workout outcomes")
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
        }

        players.get("/outcomes/:eventID", .read) { request, context, caller -> Response in
            guard let eventID = context.parameters.get("eventID"),
                  WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
                return apiError(.badRequest, code: "invalid_event_id",
                    message: "The event ID is invalid.")
            }
            guard let workoutOutcomes else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
            do {
                let user = caller.user
                if let outcome = try await workoutOutcomes.outcome(eventID: eventID, for: user) {
                    return try apiJSONResponse(.ok, outcome,
                        kinetics: request.headers[.init("X-Ironroad-Kinetics")!] == "1",
                        outcomeExtras: request.headers[.init("X-Ironroad-Outcome-Extras")!] == "1",
                        brokenGear: request.headers[.init("X-Ironroad-Broken-Gear")!] == "1",
                        bests: request.headers[.init("X-Ironroad-Outcome-Bests")!] == "1")
                }
                if let correction = try await workoutOutcomes.correction(eventID: eventID, for: user) {
                    return try apiJSONResponse(.ok, correction)
                }
                if request.headers[.init("X-Ironroad-Decay-Digest")!] == "1",
                   let digest = try await workoutOutcomes.decayDigest(eventID: eventID, for: user) {
                    return try apiJSONResponse(.ok, digest)
                }
                return apiError(.notFound, code: "outcome_not_found", message: "The outcome was not found.")
            } catch {
                logger.error("Could not read workout outcome", metadata: [
                    "eventID": .string(eventID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
        }

        // What this workout did about fading: the skills it saved, those still
        // fading when it ended, and which of the player's workouts to do next.
        // Its own route, because older apps refuse a field they do not know.
        players.get("/outcomes/:eventID/saved", .read) { _, context, caller -> Response in
            guard let eventID = context.parameters.get("eventID"), WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
                return apiError(.badRequest, code: "invalid_event_id", message: "The event ID is invalid.")
            }
            do {
                guard let found = try await fadingNotices?.saved(eventID: eventID, for: caller.user) else {
                    return apiError(.notFound, code: "outcome_not_found", message: "The outcome was not found.")
                }
                return try apiJSONResponse(.ok, found.payload)
            } catch {
                logger.error("Could not read what a workout saved", metadata: ["eventID": .string(eventID)])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
        }

        players.post("/outcomes/:eventID/seen", .notificationWrite) { request, context, caller -> Response in
            guard let workoutOutcomes else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
            guard let eventID = context.parameters.get("eventID"),
                  WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
                return apiError(.badRequest, code: "invalid_event_id",
                    message: "The event ID is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let seen = try decodeExactJSON(
                    SeenOutcomeRequest.self,
                    from: data,
                    keys: ["schemaVersion"]
                )
                guard seen.schemaVersion == 1 else { throw StrictJSONError.invalid }
                let user = caller.user
                let seenAt = now()
                if let outcome = try await workoutOutcomes.markSeen(eventID: eventID, at: seenAt, for: user) {
                    return try apiJSONResponse(.ok, outcome,
                        kinetics: request.headers[.init("X-Ironroad-Kinetics")!] == "1",
                        outcomeExtras: request.headers[.init("X-Ironroad-Outcome-Extras")!] == "1",
                        brokenGear: request.headers[.init("X-Ironroad-Broken-Gear")!] == "1",
                        bests: request.headers[.init("X-Ironroad-Outcome-Bests")!] == "1")
                }
                if let correction = try await workoutOutcomes.markCorrectionSeen(eventID: eventID, at: seenAt, for: user) {
                    return try apiJSONResponse(.ok, correction)
                }
                if request.headers[.init("X-Ironroad-Decay-Digest")!] == "1",
                   let digest = try await workoutOutcomes.markDecayDigestSeen(eventID: eventID, at: seenAt, for: user) {
                    return try apiJSONResponse(.ok, digest)
                }
                return apiError(.notFound, code: "outcome_not_found", message: "The outcome was not found.")
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch let error as WorkoutOutcomeStoreError {
                return workoutOutcomeStoreErrorResponse(error)
            } catch {
                logger.error("Could not acknowledge workout outcome", metadata: [
                    "eventID": .string(eventID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
        }

        players.get("/notification-preferences", .read) { _, _, caller -> Response in
            guard let notificationPreferences else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
            do {
                return try apiJSONResponse(
                    .ok,
                    try await notificationPreferences.current(
                        for: caller.user
                    )
                )
            } catch {
                logger.error("Could not read notification preferences")
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
        }

        players.put("/notification-preferences", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            guard let notificationPreferences else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(
                    NotificationPreferenceUpdateRequest.self,
                    from: data,
                    keys: ["schemaVersion", "expectedRevision", "preferences"]
                )
                guard update.schemaVersion == 1,
                      update.expectedRevision >= 1 else {
                    throw StrictJSONError.invalid
                }
                switch try await notificationPreferences.replace(
                    update.preferences,
                    expectedRevision: update.expectedRevision,
                    at: now(),
                    for: caller.user
                ) {
                case .updated(let value):
                    return try apiJSONResponse(.ok, value)
                case .conflict(let current):
                    return try apiJSONResponse(.conflict, current)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch {
                logger.error("Could not update notification preferences")
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
        }

        // `nt-push-registration-recovery`: the server can switch a device off
        // without the device hearing of it (Apple rejects its token, or the
        // token moves to another installation), so an app that believes it is
        // registered asks here. A read: it never moves `revision`, which
        // would cancel the device's queued notifications.
        players.get("/devices/:installationID/push", .notificationWrite) { request, context, caller -> Response in
            guard let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard let installationID = context.parameters.get("installationID"),
                  isCanonicalInstallationID(installationID) else {
                return apiError(.badRequest, code: "invalid_installation_id",
                    message: "The installation ID is invalid.")
            }
            let query = request.uri.queryParameters
            guard query.count == 1,
                  let platform = query["platform"].flatMap({ PushPlatform(rawValue: String($0)) }) else {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            }
            do {
                let status = try await devicePushRegistrations.status(
                    installationID: installationID,
                    platform: platform,
                    for: caller.user
                )
                // An app asks each time it comes to the front, and nothing else
                // shows from here that its check works. Never the token.
                var asked: Logger.Metadata = [
                    "installationID": .string(installationID),
                    "platform": .string(platform.rawValue),
                    "held": .string(status.map { $0.enabled ? "on" : "off" } ?? "none")
                ]
                if let status { asked["revision"] = .stringConvertible(status.revision) }
                if let reason = status?.disabledReason { asked["disabledReason"] = .string(reason.rawValue) }
                logger.info("A device asked about its push registration", metadata: asked)
                guard let status else {
                    return apiError(.notFound, code: "registration_not_found",
                        message: "The device registration was not found.")
                }
                return try apiJSONResponse(.ok, status)
            } catch {
                logger.error("Could not read device push registration", metadata: [
                    "installationID": .string(installationID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
        }

        players.put("/devices/:installationID/push", .notificationWrite) { request, context, caller -> Response in
            guard let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard let installationID = context.parameters.get("installationID"),
                  isCanonicalInstallationID(installationID) else {
                return apiError(.badRequest, code: "invalid_installation_id",
                    message: "The installation ID is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(
                    DevicePushUpdateRequest.self,
                    from: data,
                    keys: [
                        "schemaVersion", "platform", "environment", "token",
                        "expectedRevision", "appVersion"
                    ]
                )
                guard update.schemaVersion == 1,
                      update.expectedRevision.map({ $0 >= 1 }) ?? true else {
                    throw StrictJSONError.invalid
                }
                let token = try PushToken(hexadecimal: update.token)
                let result = try await devicePushRegistrations.register(
                    installationID: installationID,
                    platform: update.platform,
                    environment: update.environment,
                    token: token,
                    expectedRevision: update.expectedRevision,
                    appVersion: update.appVersion,
                    at: now(),
                    for: caller.user,
                    signInID: caller.signInID
                )
                switch result {
                case .updated(let registration):
                    logger.info("Device push registration updated", metadata: [
                        "installationID": .string(installationID),
                        "platform": .string(registration.platform.rawValue),
                        "environment": .string(registration.environment.rawValue),
                        "revision": .stringConvertible(registration.revision),
                        "appVersion": .string(registration.appVersion)
                    ])
                    return try apiJSONResponse(.ok, registration.redacted)
                case .conflict(let current):
                    return try apiJSONResponse(.conflict, current.redacted)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid,
                    PushContractError.invalidToken,
                    PushContractError.invalidRevision,
                    PushContractError.invalidAppVersion,
                    PushContractError.invalidDate,
                    PushContractError.invalidInstallationID {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch PushContractError.notFound {
                return apiError(.notFound, code: "registration_not_found",
                    message: "The device registration was not found.")
            } catch {
                logger.error("Could not update device push registration", metadata: [
                    "installationID": .string(installationID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
        }

        players.delete("/devices/:installationID/push", .notificationWrite) { request, context, caller -> Response in
            guard let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard let installationID = context.parameters.get("installationID"),
                  isCanonicalInstallationID(installationID) else {
                return apiError(.badRequest, code: "invalid_installation_id",
                    message: "The installation ID is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(
                    DevicePushDeleteRequest.self,
                    from: data,
                    keys: ["schemaVersion", "platform", "expectedRevision", "token"]
                )
                guard update.schemaVersion == 1, update.expectedRevision >= 1 else {
                    throw StrictJSONError.invalid
                }
                let token = try PushToken(hexadecimal: update.token)
                switch try await devicePushRegistrations.disable(
                    installationID: installationID,
                    platform: update.platform,
                    token: token,
                    expectedRevision: update.expectedRevision,
                    at: now(),
                    for: caller.user
                ) {
                case .disabled:
                    return Response(status: .noContent)
                case .notFound:
                    return apiError(.notFound, code: "registration_not_found",
                        message: "The device registration was not found.")
                case .conflict(let current):
                    return try apiJSONResponse(.conflict, current.redacted)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid,
                    PushContractError.invalidToken,
                    PushContractError.invalidRevision,
                    PushContractError.invalidAppVersion,
                    PushContractError.invalidDate,
                    PushContractError.invalidInstallationID {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch {
                logger.error("Could not disable device push registration", metadata: [
                    "installationID": .string(installationID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
        }

        // D4 (quiet hours): a separate, small route rather than a field on
        // `/devices/:installationID/push`. That route's `register` bumps
        // `revision` on every call, and a superseded revision cancels every
        // queued notification for the device (`registration_superseded` in
        // `cancelExpiredAndStaleDeliveries`). A phone can report a time-zone
        // change — travel, or just a clock/region setting — far more often
        // than it rotates its push token, so folding it into `register`
        // would cancel in-flight decay warnings and workout results as a
        // side effect of the phone merely saying where it is.
        players.put("/devices/:installationID/timezone", .notificationWrite) { request, context, caller -> Response in
            guard let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard let installationID = context.parameters.get("installationID"),
                  isCanonicalInstallationID(installationID) else {
                return apiError(.badRequest, code: "invalid_installation_id",
                    message: "The installation ID is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(
                    DevicePushTimeZoneRequest.self,
                    from: data,
                    keys: ["schemaVersion", "platform", "timeZone"]
                )
                guard update.schemaVersion == 1 else { throw StrictJSONError.invalid }
                switch try await devicePushRegistrations.updateTimeZone(
                    installationID: installationID,
                    platform: update.platform,
                    timeZoneIdentifier: update.timeZone,
                    at: now(),
                    for: caller.user
                ) {
                case .updated:
                    return Response(status: .noContent)
                case .notFound:
                    return apiError(.notFound, code: "registration_not_found",
                        message: "The device registration was not found.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid,
                    PushContractError.invalidTimeZone,
                    PushContractError.invalidDate,
                    PushContractError.invalidInstallationID {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch {
                logger.error("Could not update device time zone", metadata: [
                    "installationID": .string(installationID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
        }

        @Sendable func levels(for user: UserID) async throws -> [Skill: Int] {
            let totals = try await xpStore.totals(for: user)
            return Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) })
        }

        // Every route that asks about the road, the bag or a fight calls this
        // first: nothing watches for the day a fight left open is lost.
        @Sendable func loseFightLeftOpen(_ user: UserID) async throws {
            try await fights?.loseFightLeftOpen(at: now(), for: user)
        }

        // A beaten boss closes the road, and the next one is made after the win
        // is saved. Every route that reads or changes something on the road
        // calls this, so nobody acts on the old one meanwhile. One that cannot
        // be made is no reason to refuse them the rest.
        @Sendable func openNextRegion(_ user: UserID) async {
            do {
                try await journey?.openNextRegion(for: user)
            } catch {
                logger.error("Could not open the next region", metadata: ["error": .string(String(describing: error))])
            }
        }

        // Decision 19: hit points read the same seven-day body-mass average
        // XP does (decision 35), configured mass included. Nil only when this
        // server has no body-mass store, which the rules read as 80 kg.
        @Sendable func fightBodyMass(for user: UserID) async throws -> Double? {
            try await bodyMass?.state(at: now(), for: user).averageKilograms
        }

        // Gear requirements are judged against the best level a skill ever
        // reached (accepted rule EP13), so atrophy never locks a player out of
        // kit they earned. Combat still reads `levels(for:)`: damage follows
        // the current level.
        @Sendable func wearLevels(for user: UserID) async throws -> [Skill: Int] {
            let totals = try await xpStore.totals(for: user)
            return Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.peakLevel) })
        }

        // A bag reply with what is worn adds to lifting, Prayer and Endurance
        // XP, so the app repeats what this server pays instead of working it out.
        // Every bag the phone keeps comes through here, so this is also where it
        // learns that the shop is open.
        @Sendable func withWornBoost(_ bag: BagPayload, for user: UserID) async throws -> BagPayload {
            let bag = bag.withShopOpen(shop?.isOpen ?? false)
            guard let outfits else { return bag }
            let worn = bag.wornBySlot, levels = try await wearLevels(for: user)
            return bag.withLiftingXPMultiplier(outfits.wornPieces(
                worn, levelsBySkill: levels, smithGear: bag.gear?.smithPiece(worn[.body])).liftingXPMultiplier)
                .withSkillGear(ScoringVersion.withOutfits.skillGear?.boosts(worn: worn, levelsBySkill: levels))
        }
        @Sendable func withPieceBoost(_ find: EquipmentDiscoveryPayload) -> EquipmentDiscoveryPayload {
            find.withLiftingXPMultiplier(outfits?.multiplier(for: find.item.id))
        }

        players.get("/watch/character", .read, refusal: .saying("Read authentication required.")) { _, _, caller -> Response in
            do {
                let user = caller.user
                let values = try await levels(for: user)
                let maximum = CombatStatistics.project(
                    levelsBySkill: values, weapon: nil, bodyMassKilograms: try await fightBodyMass(for: user)
                ).hitPoints
                try await loseFightLeftOpen(user)
                let openFight = try await fights?.hasOpenFight(for: user)
                return try apiJSONResponse(.ok, WatchCharacterPayload(
                    currentHitPoints: openFight == false ? maximum : nil,
                    maximumHitPoints: maximum,
                    combatLevel: HeadlineNumbers.powerLevel(levelsBySkill: values), sampledAt: now()))
            } catch {
                return apiError(.serviceUnavailable, code: "service_unavailable", message: "Character state is unavailable.")
            }
        }

        // The rules a new fight or preview may use: the newest this phone's
        // engine can play. A build from before rules v3 sends no header and
        // gets v2, which is all it can replay.
        @Sendable func clientFightRules(_ request: Request) -> CombatRules? {
            CombatRules.forClient(maximumVersion: namedFightRules(request))
        }

        @Sendable func namedFightRules(_ request: Request) -> Int? {
            request.headers[.init(CombatRules.clientVersionHeader)!].flatMap { Int($0) }
        }

        @Sendable func rulesUnsupported() -> Response {
            apiError(.badRequest, code: "rules_unsupported",
                message: "This app cannot play the fight rules this server supports. Update the app.")
        }

        // A fight already open goes back only to a phone that can play it:
        // another of the player's phones may have opened it under newer rules.
        @Sendable func openFightResponse(_ ticket: FightTicket, to request: Request) throws -> Response {
            guard ticket.input.rulesVersion
                <= (namedFightRules(request) ?? CombatRules.legacyResumeMaximumVersion) else { return rulesUnsupported() }
            return try apiJSONResponse(.ok, FightTicketPayload(ticket))
        }

        @Sendable func fightRefused(_ rejection: FightRejection) -> Response {
            switch rejection {
            case .notFound:
                apiError(.notFound, code: "fight_not_found", message: "No such fight.")
            case .alreadySubmitted:
                apiError(.conflict, code: "fight_already_submitted",
                    message: "This fight has already been played.")
            case .invalidPlays:
                apiError(.badRequest, code: "invalid_plays",
                    message: "The plays do not play out to an ending.")
            case .turnsMissing:
                apiError(.preconditionFailed, code: "turns_missing",
                    message: "The server does not hold every play of this fight. Send them first.")
            case .replayMismatch:
                apiError(.unprocessableContent, code: "replay_mismatch",
                    message: "The server's replay disagrees with the submitted fight.")
            case .staleRules:
                apiError(.gone, code: "fight_rules_retired",
                    message: "This fight was opened under retired rules. Open a new one.")
            case .abandoned:
                apiError(.gone, code: "fight_abandoned",
                    message: "This fight was closed without a result. Open a new one.")
            }
        }

        players.post("/fights", .appWrite) { request, _, caller -> Response in
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard let rules = clientFightRules(request) else { return rulesUnsupported() }
            do {
                let data = try await collectFightBody(request)
                let open = try decodeExactJSON(
                    FightOpenRequest.self, from: data, keys: ["speciesID"], optionalKeys: ["leg"]
                )
                let user = caller.user
                try await loseFightLeftOpen(user)
                await openNextRegion(user)
                switch try await fights.open(
                    speciesID: SpeciesID(rawValue: open.speciesID), onLeg: open.leg,
                    levelsBySkill: try await levels(for: user),
                    bodyMassKilograms: try await fightBodyMass(for: user), rules: rules,
                    seed: seedGenerator(), at: now(), for: user
                ) {
                case .opened(let ticket):
                    return try apiJSONResponse(.created, FightTicketPayload(ticket))
                case .unknownSpecies:
                    return apiError(.notFound, code: "species_not_found", message: "No such species.")
                case .encounterOpen(let ticket):
                    // Decision 10: no second encounter while one is open. A
                    // build from before this rule neither sends the header nor
                    // knows a 409 here, so it would be stranded behind an
                    // encounter it cannot see; it is handed the open one back
                    // instead, the same resume and never a new seed.
                    guard request.headers[.init("X-Ironroad-Encounters")!] == "1" else {
                        return try openFightResponse(ticket, to: request)
                    }
                    return apiError(.conflict, code: "encounter_open",
                        message: "Finish the fight that is still open first.")
                case .bossDefeated:
                    // 410, not 409: this never clears, and installed phones
                    // read any 409 here as an encounter to go and resume.
                    return apiError(.gone, code: "boss_defeated",
                        message: "You have already beaten this boss.")
                case .notMet:
                    return apiError(.notFound, code: "species_not_met",
                        message: "Nothing of that kind waits there.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 64 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the fight contract.")
            } catch let error as FightOpenError {
                logger.error("Refused to open an unplayable fight",
                    metadata: ["error": .string(String(describing: error))])
                return apiError(.internalServerError, code: "fight_unplayable",
                    message: "This fight cannot be scored under the current rules.")
            } catch {
                logger.error("Could not open a fight", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        // The plays of an open fight, sent as they are made, so that any device
        // takes it up where it was. The answer is what the server holds.
        players.put("/fights/:fightID/turns", .appWrite) { request, context, caller -> Response in
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard let fightID = context.parameters.get("fightID").flatMap({ Int64($0) }) else {
                return fightRefused(.notFound)
            }
            do {
                let turns = try decodeFightJSON(
                    FightTurnsPayload.self, from: try await collectFightBody(request), keys: ["plays"]
                )
                try await loseFightLeftOpen(caller.user)
                switch try await fights.keepPlays(fightID: fightID, plays: turns.plays, at: now(), for: caller.user) {
                case .kept(let plays):
                    return try apiJSONResponse(.ok, FightTurnsPayload(plays: plays))
                case .rejected(let rejection):
                    return fightRefused(rejection)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 64 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the fight contract.")
            } catch {
                logger.error("Could not keep a fight's plays", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        players.post("/fights/:fightID/plays", .appWrite) { request, context, caller -> Response in
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard let fightID = context.parameters.get("fightID").flatMap({ Int64($0) }) else {
                return fightRefused(.notFound)
            }
            do {
                let data = try await collectFightBody(request)
                // Not decodeExactJSON: by default its duplicate-key scan is
                // document-wide, and a play list repeats "play" many times.
                let submit = try decodeFightJSON(
                    FightSubmitRequest.self, from: data, keys: ["plays", "fingerprint"]
                )
                let user = caller.user
                try await loseFightLeftOpen(user)
                switch try await fights.submit(
                    fightID: fightID, plays: submit.plays, fingerprint: submit.fingerprint,
                    at: now(), for: user
                ) {
                case .accepted(let result):
                    return try apiJSONResponse(.ok, result)
                case .rejected(let rejection):
                    return fightRefused(rejection)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 64 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the fight contract.")
            } catch {
                logger.error("Could not submit a fight", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        // The ticket `POST /fights` issued, to resume an unresolved encounter
        // with its original seed and board. The write key, like the route that
        // issued it: only a client that can submit the plays needs the seed.
        players.get("/fights/open", .appWrite) { request, _, caller -> Response in
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            do {
                try await loseFightLeftOpen(caller.user)
                guard let ticket = try await fights.openEncounter(
                    for: caller.user
                ) else {
                    return apiError(.notFound, code: "no_open_encounter", message: "No fight is open.")
                }
                return try openFightResponse(ticket, to: request)
            } catch {
                logger.error("Could not read the open fight", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        // The encounter card before the player commits: no seed, nothing written.
        players.get("/fights/preview/:speciesID", .read) { request, context, caller -> Response in
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard let speciesID = context.parameters.get("speciesID") else {
                return apiError(.notFound, code: "species_not_found", message: "No such species.")
            }
            guard let rules = clientFightRules(request) else { return rulesUnsupported() }
            do {
                let user = caller.user
                guard let preview = try await fights.preview(
                    speciesID: SpeciesID(rawValue: speciesID),
                    levelsBySkill: try await levels(for: user),
                    bodyMassKilograms: try await fightBodyMass(for: user), rules: rules, for: user
                ) else {
                    return apiError(.notFound, code: "species_not_found", message: "No such species.")
                }
                return try apiJSONResponse(.ok, preview)
            } catch {
                logger.error("Could not preview a fight", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        players.get("/fights/records", .read) { _, _, caller -> Response in
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            do {
                try await loseFightLeftOpen(caller.user)
                let records = try await fights.records(for: caller.user)
                let walked = try await journey?.walkedBiomes(for: caller.user) ?? []
                let formerSelves = try await fights.formerSelves(for: caller.user)
                let traveller = CombatStatistics.project(
                    levelsBySkill: try await levels(for: caller.user), weapon: nil)
                return try apiJSONResponse(.ok, Compendium.build(
                    records: records, walkedBiomes: walked, outfits: outfits, formerSelves: formerSelves,
                    fightingLevel: traveller.fightingLevel
                ))
            } catch {
                logger.error("Could not read fight records", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        @Sendable func bagUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "The bag is temporarily unavailable.")
        }

        let canMix = mixingEnabled && mixing != nil
            && ItemRecipeBook.builtIn.available(workoutItemIDs: mixingWorkoutItemIDs)
        players.post("/bag/mix", .appWrite, refusal: .saying("Item write access is required.")) { request, _, caller -> Response in
            guard canMix, let mixing else {
                return apiError(.serviceUnavailable, code: "mixing_unavailable", message: "Mixing is not available yet.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let action = try decodeExactJSON(ItemMixRequest.self, from: data,
                    keys: ["requestID", "firstItemID", "secondItemID"])
                guard UUID(uuidString: action.requestID) != nil,
                    [action.firstItemID, action.secondItemID].allSatisfy({ !$0.rawValue.isEmpty && $0.rawValue.utf8.count <= 128 }) else {
                    return apiError(.badRequest, code: "invalid_request", message: "The mixing request is invalid.")
                }
                switch try await mixing.mix(action, at: now(), for: caller.user) {
                case .mixed(let reply):
                    return try apiJSONResponse(.ok, ItemMixResponse(bag: try await withWornBoost(reply.bag.withMixingAvailable(true), for: caller.user),
                        recipeID: reply.recipeID, output: reply.output, message: reply.message, duplicate: reply.duplicate))
                case .insufficientIngredients:
                    return apiError(.conflict, code: "missing_ingredients", message: "You no longer have enough of those ingredients.")
                case .requestConflict:
                    return apiError(.conflict, code: "mix_request_conflict", message: "This mixing request has already been used.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the mixing contract.")
            } catch {
                logger.error("Could not mix bag items", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        players.post("/bag/drink", .appWrite, watch: .ordinary,
                     refusal: .saying("Item write access is required.")) { request, _, caller -> Response in
            guard canMix, let drinking else {
                return apiError(.serviceUnavailable, code: "drinking_unavailable", message: "Drinking is not available yet.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let action = try decodeExactJSON(ItemDrinkRequest.self, from: data, keys: ["requestID", "itemID"])
                guard UUID(uuidString: action.requestID) != nil,
                    !action.itemID.rawValue.isEmpty, action.itemID.rawValue.utf8.count <= 128 else {
                    return apiError(.badRequest, code: "invalid_request", message: "The drinking request is invalid.")
                }
                switch try await drinking.drink(action, at: now(), for: caller.user) {
                case .drunk(let reply):
                    return try apiJSONResponse(.ok, ItemDrinkResponse(bag: try await withWornBoost(reply.bag.withMixingAvailable(true), for: caller.user),
                        itemID: reply.itemID, message: reply.message, duplicate: reply.duplicate))
                case .noEffect:
                    return apiError(.badRequest, code: "drink_has_no_effect",
                        message: "Drinking that does nothing, so it stays in your bag.")
                case .alreadyWaiting(let waiting):
                    return apiError(.conflict, code: "boost_already_waiting", message: ItemDrinking.alreadyWaitingMessage(for: waiting))
                case .notHeld:
                    return apiError(.conflict, code: "drink_not_held", message: "Your bag does not hold that drink.")
                case .requestConflict:
                    return apiError(.conflict, code: "drink_request_conflict", message: "This drinking request has already been used.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the drinking contract.")
            } catch {
                logger.error("Could not drink a bag item", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        players.get("/bag", .read) { _, _, caller -> Response in
            guard let bag else { return bagUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                return try apiJSONResponse(.ok, try await withWornBoost(bag.bag(for: caller.user).withMixingAvailable(canMix), for: caller.user))
            } catch {
                logger.error("Could not read the bag", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        players.put("/bag/worn/:slot", .appWrite, watch: .ordinary) { request, context, caller -> Response in
            guard let bag else { return bagUnavailable() }
            guard let slot = context.parameters.get("slot").flatMap(WornSlot.init(rawValue:)) else {
                return apiError(.notFound, code: "slot_not_found", message: "No such slot.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(WornSlotUpdateRequest.self, from: data, keys: ["itemID"])
                let user = caller.user
                let levelsBySkill = try await wearLevels(for: user)
                switch try await bag.wear(
                    itemID: update.itemID.map { ItemID(rawValue: $0) }, slot: slot,
                    levelsBySkill: levelsBySkill, at: now(), for: user
                ) {
                case .updated(let payload):
                    return try apiJSONResponse(.ok, try await withWornBoost(payload.withMixingAvailable(canMix), for: user))
                case .unknownItem:
                    return apiError(.notFound, code: "item_not_found", message: "No such item.")
                case .notOwned:
                    return apiError(.conflict, code: "item_not_owned", message: "That item is not in your inventory.")
                case .wrongSlot:
                    return apiError(.badRequest, code: "wrong_slot", message: "That item does not fit this slot.")
                case .requirementNotMet(let requirement):
                    return apiError(.conflict, code: "requirement_not_met",
                        message: requirement.refusal)
                case .broken:
                    return itemBroken()
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the bag contract.")
            } catch {
                logger.error("Could not update the worn slot", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        // Pays Kinetics to make a worn piece whole again (`GearWear`). The
        // answer is the bag, whose piece reads 100 and is still off. A Watch key
        // spends no Kinetics.
        players.post("/bag/repairs", .appWrite) { request, _, caller -> Response in
            guard let bag else { return bagUnavailable() }
            do {
                let data = try await collectAppMutationBody(request)
                let repair = try decodeExactJSON(GearRepairRequest.self, from: data, keys: ["transactionID", "itemID", "thousandths"])
                guard repair.transactionID.range(of: GearRepairRequest.transactionIDPattern, options: .regularExpression) != nil else {
                    return apiError(.badRequest, code: "invalid_request",
                        message: "transactionID must be a lowercase UUID prefixed with 'repair-'.", reason: "transactionID")
                }
                try await loseFightLeftOpen(caller.user)
                switch try await bag.repair(repair, at: now(), for: caller.user) {
                case .repaired(let payload):
                    return try apiJSONResponse(.ok, try await withWornBoost(payload.withMixingAvailable(canMix), for: caller.user))
                case .refused(let refusal):
                    return apiError(.conflict, code: refusal.rawValue, message: GearWearCopy.refusal(refusal))
                case .conflict:
                    return apiError(.conflict, code: "gear_repair_conflict",
                        message: "This transaction id already paid for a different repair.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the repair contract.")
            } catch {
                logger.error("Could not repair a piece of gear", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        // Saved equipment finds: reads cannot roll or grant anything. Actions
        // take the app-write key, or a Watch's own.
        players.get("/equipment-discoveries", .read, refusal: .saying("Read access is required.")) { request, _, caller -> Response in
            guard let equipmentDiscoveries else { return bagUnavailable() }
            let rawLimit = request.uri.queryParameters["limit"] ?? "50"
            let rawUnseen = request.uri.queryParameters["unseen"] ?? "false"
            let workoutID = request.uri.queryParameters["workoutID"].map(String.init)
            guard let limit = Int(rawLimit), (1...100).contains(limit),
                  ["true", "false"].contains(rawUnseen),
                  workoutID.map({ !$0.isEmpty && $0.utf8.count <= 256 }) ?? true else {
                return apiError(.badRequest, code: "invalid_request", message: "The find query is invalid.")
            }
            do {
                let page = try await equipmentDiscoveries.list(
                    workoutID: workoutID, unseenOnly: rawUnseen == "true", limit: limit,
                    for: caller.user)
                return try apiJSONResponse(.ok, EquipmentDiscoveryPage(items: page.items.map(withPieceBoost)))
            } catch {
                logger.error("Could not read equipment finds", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
        players.get("/equipment-discoveries/:id", .read, refusal: .saying("Read access is required.")) { _, context, caller -> Response in
            guard let equipmentDiscoveries else { return bagUnavailable() }
            guard let id = context.parameters.get("id"), WorkoutOutcomeIdentifiers.isValidEventID(id) else {
                return apiError(.badRequest, code: "invalid_request", message: "The find identifier is invalid.")
            }
            do {
                guard let find = try await equipmentDiscoveries.discovery(id: id, for: caller.user) else {
                    return apiError(.notFound, code: "find_not_found", message: "This find is unavailable.")
                }
                return try apiJSONResponse(.ok, withPieceBoost(find))
            } catch {
                logger.error("Could not read equipment find", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
        players.post("/equipment-discoveries/:id/action", .appWrite, watch: .ordinary,
                     refusal: .saying("Item write access is required.")) { request, context, caller -> Response in
            guard let equipmentDiscoveries else { return bagUnavailable() }
            guard let id = context.parameters.get("id"), WorkoutOutcomeIdentifiers.isValidEventID(id) else {
                return apiError(.badRequest, code: "invalid_request", message: "The find identifier is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let action = try decodeExactJSON(EquipmentDiscoveryActionRequest.self, from: data,
                    keys: ["operationID", "choice", "expectedSlotItemID", "expectedEquipmentStateToken"])
                guard UUID(uuidString: action.operationID) != nil,
                      !action.expectedEquipmentStateToken.isEmpty,
                      action.expectedEquipmentStateToken.utf8.count <= 4096 else {
                    return apiError(.badRequest, code: "invalid_request", message: "The action identifier is invalid.")
                }
                let user = caller.user
                let levelsBySkill = try await wearLevels(for: user)
                switch try await equipmentDiscoveries.act(id: id, request: action,
                    levelsBySkill: levelsBySkill, at: now(), for: user) {
                case .applied(let find): return try apiJSONResponse(.ok, withPieceBoost(find))
                case .notFound: return apiError(.notFound, code: "find_not_found", message: "This find is unavailable.")
                case .notOwned: return apiError(.conflict, code: "item_not_owned", message: "This item is no longer in your inventory.")
                case .requirementNotMet(let requirement):
                    return apiError(.conflict, code: "requirement_not_met", message: requirement.refusal)
                case .broken: return itemBroken()
                case .staleSlot:
                    return apiError(.conflict, code: "stale_slot", message: "Your equipment changed. Refresh before equipping this item.")
                case .operationConflict:
                    return apiError(.conflict, code: "operation_conflict", message: "This action identifier has already been used.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the find contract.")
            } catch {
                logger.error("Could not act on equipment find", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        players.get("/pile", .read) { _, _, caller -> Response in
            guard let bag else { return bagUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                await openNextRegion(caller.user)
                return try apiJSONResponse(.ok, try await bag.pile(at: now(), for: caller.user))
            } catch {
                logger.error("Could not read the pile", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        players.post("/pile/recover", .appWrite) { _, _, caller -> Response in
            guard let bag else { return bagUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                await openNextRegion(caller.user)
                return try apiJSONResponse(.ok, try await bag.recoverPile(at: now(), for: caller.user))
            } catch {
                logger.error("Could not recover the pile", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        @Sendable func lampsUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "Lamps are temporarily unavailable.")
        }

        // Rubbing lamps (`it-lamps`). The shop's idempotency contract: the
        // same `requestID` and body replays `200` with `duplicate: true`; the
        // same id under a different body is `409 lamp_request_conflict`.
        players.post("/bag/lamps/spend", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            guard let lamps else { return lampsUnavailable() }
            do {
                let data = try await collectAppMutationBody(request)
                let spend = try decodeExactJSON(
                    LampSpendRequest.self, from: data, keys: ["requestID", "itemID", "skill", "quantity"]
                )
                guard LampSpendConstants.isValidRequestID(spend.requestID) else {
                    return apiError(.badRequest, code: "lamp_request_invalid",
                        message: "requestID must be a lowercase UUID prefixed with 'lamp-'.", reason: "requestID")
                }
                switch try await lamps.spend(spend, at: now(), for: caller.user) {
                case .recorded(let response), .duplicate(let response):
                    return try apiJSONResponse(.ok, response)
                case .conflict:
                    return apiError(.conflict, code: "lamp_request_conflict",
                        message: "This request id was already recorded with a different body.")
                case .refused(.notALamp):
                    return apiError(.badRequest, code: "not_a_lamp", message: "That item is not a lamp.")
                case .refused(.invalidQuantity):
                    return apiError(.badRequest, code: "lamp_request_invalid",
                        message: "quantity must be between 1 and \(LampSpendConstants.maximumQuantity).",
                        reason: "quantity")
                case .refused(.insufficientHeld):
                    return apiError(.conflict, code: "lamps_not_held",
                        message: "The bag does not hold that many of this lamp.")
                case .refused(.skillAtMaximumLevel):
                    return apiError(.conflict, code: "skill_at_maximum_level",
                        message: "A lamp would land on a skill already at level 99, so none was rubbed.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "lamp_request_invalid",
                    message: "The request does not match the lamp contract.")
            } catch {
                logger.error("Could not rub lamps", metadata: ["error": .string(String(describing: error))])
                return lampsUnavailable()
            }
        }

        @Sendable func whetstonesUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "Whetstones are temporarily unavailable.")
        }

        players.get("/bag/whetstones", .read) { _, _, caller -> Response in
            guard let whetstones else { return whetstonesUnavailable() }
            do {
                return try apiJSONResponse(.ok, try await whetstones.whetstones(for: caller.user))
            } catch {
                logger.error("Could not read the Whetstones", metadata: ["error": .string(String(describing: error))])
                return whetstonesUnavailable()
            }
        }

        // Using a Whetstone (`it-charged-items`), under the lamps' idempotency
        // contract: the same `requestID` and body answers `200` again with
        // `duplicate: true`, and the same id under another body is refused.
        players.post("/bag/whetstones/use", .appWrite) { request, _, caller -> Response in
            guard let whetstones else { return whetstonesUnavailable() }
            do {
                let data = try await collectAppMutationBody(request)
                let use = try decodeExactJSON(WhetstoneUseRequest.self, from: data, keys: ["requestID", "skill"])
                guard Whetstone.isValidRequestID(use.requestID) else {
                    return apiError(.badRequest, code: "whetstone_request_invalid",
                        message: "requestID must be a lowercase UUID prefixed with 'whetstone-'.", reason: "requestID")
                }
                switch try await whetstones.use(use, at: now(), for: caller.user) {
                case .used(let response):
                    return try apiJSONResponse(.ok, response)
                case .conflict:
                    return apiError(.conflict, code: "whetstone_request_conflict",
                        message: "This request id was already recorded with a different body.")
                case .refused(.switchedOff):
                    return apiError(.serviceUnavailable, code: "whetstones_unavailable",
                        message: "Whetstones cannot be used yet.")
                case .refused(.notHeld):
                    return apiError(.conflict, code: "whetstone_not_held", message: "Your bag does not hold a Whetstone.")
                case .refused(.alreadyAtWork):
                    return apiError(.conflict, code: "whetstone_already_at_work",
                        message: Whetstone.alreadyAtWorkMessage(on: use.skill))
                case .refused(.skillAtMaximumLevel):
                    return apiError(.conflict, code: "skill_at_maximum_level",
                        message: Whetstone.skillAtMaximumLevelMessage(on: use.skill))
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "whetstone_request_invalid",
                    message: "The request does not match the Whetstone contract.")
            } catch {
                logger.error("Could not use a Whetstone", metadata: ["error": .string(String(describing: error))])
                return whetstonesUnavailable()
            }
        }

        @Sendable func journeyUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "The journey is temporarily unavailable.")
        }

        players.get("/journey", .read) { _, _, caller -> Response in
            guard let journey else { return journeyUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                await openNextRegion(caller.user)
                return try apiJSONResponse(
                    .ok, try await journey.state(for: caller.user)
                )
            } catch {
                logger.error("Could not read the journey", metadata: ["error": .string(String(describing: error))])
                return journeyUnavailable()
            }
        }

        players.get("/journey/region", .read) { _, _, caller -> Response in
            guard let journey else { return journeyUnavailable() }
            do {
                await openNextRegion(caller.user)
                return Response(
                    status: .ok, headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: ByteBuffer(string: try await journey.regionDocument(for: caller.user)))
                )
            } catch {
                logger.error("Could not read the journey's region", metadata: ["error": .string(String(describing: error))])
                return journeyUnavailable()
            }
        }

        players.post("/journey/spend", .appWrite) { request, _, caller -> Response in
            guard let journey else { return journeyUnavailable() }
            do {
                let data = try await collectAppMutationBody(request)
                let spend = try decodeExactJSON(
                    JourneySpendRequest.self, from: data,
                    keys: ["regionID", "toLeg", "ordinal"], optionalKeys: ["fromLeg", "shortcuts", "ways"]
                )
                let user = caller.user
                try await loseFightLeftOpen(user)
                await openNextRegion(user)
                switch try await journey.spend(
                    regionID: spend.regionID, fromLeg: spend.fromLeg, toLeg: spend.toLeg,
                    by: spend.shortcuts ?? [], through: spend.ways ?? [], ordinal: spend.ordinal, at: now(), for: user
                ) {
                case .spent(let state):
                    return try apiJSONResponse(.ok, state)
                case .wrongOrdinal:
                    return apiError(.conflict, code: "wrong_ordinal",
                        message: "This spend is out of order, was already recorded, or was priced from "
                            + "a leg the traveller has left. Nothing was written.")
                case .insufficientMovePoints:
                    return apiError(.conflict, code: "insufficient_move_points",
                        message: "Not enough Move Points for this leg.")
                case .unknownRegion:
                    return apiError(.badRequest, code: "unknown_region", message: "No such region.")
                case .invalidLeg:
                    return apiError(.badRequest, code: "invalid_leg",
                        message: "That leg cannot be reached from here.")
                case .fightOpen:
                    return apiError(.conflict, code: "encounter_open",
                        message: "Finish the fight that is still open first.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the journey contract.")
            } catch {
                logger.error("Could not spend Move Points", metadata: ["error": .string(String(describing: error))])
                return journeyUnavailable()
            }
        }

        @Sendable func bodyMassUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                     message: "Body-mass readings are temporarily unavailable.")
        }

        players.get("/body-mass", .read) { _, _, caller -> Response in
            guard let bodyMass else { return bodyMassUnavailable() }
            do {
                let user = caller.user
                return try await apiJSONResponse(.ok, bodyMass.state(at: now(), for: user))
            } catch is BodyMassNeverGiven {
                return apiError(.notFound, code: "body_mass_not_given", message: "No weight has been recorded yet.")
            } catch {
                logger.error("Could not read body-mass state")
                return bodyMassUnavailable()
            }
        }

        players.post("/body-mass", .appWrite, watch: .replay) { request, _, caller -> Response in
            guard let bodyMass else { return bodyMassUnavailable() }
            let receivedAt = now()
            do {
                let data = try await collectBodyMassBody(request)
                let reading = try decodeExactJSON(BodyMassReadingRequest.self, from: data,
                                                 keys: ["readingID", "kilograms", "measuredAt", "source"])
                try BodyMassReadings.validate(reading, now: receivedAt)
                if caller.isWatch, let reason = WatchBounds.refusal(ofWeightAt: reading.measuredAt, at: receivedAt) {
                    return apiError(.badRequest, code: "body_mass_invalid",
                                    message: "A Watch may not send this reading.", reason: reason)
                }
                let user = caller.user
                switch try await bodyMass.record(reading, receivedAt: receivedAt, for: user) {
                case .recorded(let receipt), .duplicate(let receipt):
                    // Before the answer, because the app reads its Log again on it.
                    await train?.others?.weightGiven(by: user)
                    return try apiJSONResponse(.ok, receipt)
                case .conflict:
                    return apiError(.conflict, code: "body_mass_conflict",
                                    message: "This reading id was already recorded with a different body.")
                }
            } catch let reason as BodyMassValidationError {
                if reason == .invalidServerTime { return bodyMassUnavailable() }
                return apiError(.badRequest, code: "body_mass_invalid",
                                message: "The reading does not match the body-mass contract.", reason: reason.rawValue)
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                                message: "The request body exceeds 2 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "body_mass_invalid",
                                message: "The reading does not match the body-mass contract.", reason: "invalid_request")
            } catch {
                // Do not attach a request body or an arbitrary persistence
                // error description: those may contain a private reading.
                logger.error("Could not record body-mass reading")
                return bodyMassUnavailable()
            }
        }

        @Sendable func decayPauseUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                     message: "The atrophy pause is temporarily unavailable.")
        }

        players.get("/decay/pause", .read) { _, _, caller -> Response in
            guard let decayPause else { return decayPauseUnavailable() }
            do {
                let user = caller.user
                return try await apiJSONResponse(.ok, decayPause.state(at: now(), for: user))
            } catch {
                logger.error("Could not read decay pause state")
                return decayPauseUnavailable()
            }
        }

        players.post("/decay/pause", .appWrite) { _, _, caller -> Response in
            guard let decayPause else { return decayPauseUnavailable() }
            do {
                let user = caller.user
                return try await apiJSONResponse(.ok, decayPause.start(at: now(), for: user))
            } catch let error as DecayPauseError {
                switch error {
                case .allowanceExhausted:
                    return apiError(.conflict, code: "allowance_exhausted",
                                    message: "No pause allowance remains this year.")
                }
            } catch {
                logger.error("Could not start a decay pause")
                return decayPauseUnavailable()
            }
        }

        players.post("/decay/pause/end", .appWrite) { _, _, caller -> Response in
            guard let decayPause else { return decayPauseUnavailable() }
            do {
                let user = caller.user
                return try await apiJSONResponse(.ok, decayPause.end(at: now(), for: user))
            } catch {
                logger.error("Could not end a decay pause")
                return decayPauseUnavailable()
            }
        }

        @Sendable func decaySpeedUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                     message: "Atrophy speed is temporarily unavailable.")
        }

        players.get("/decay/speed", .read) { _, _, caller -> Response in
            guard let decaySpeed else { return decaySpeedUnavailable() }
            do {
                return try await apiJSONResponse(.ok, decaySpeed.current(at: now(), for: caller.user))
            } catch {
                logger.error("Could not read the fading speed")
                return decaySpeedUnavailable()
            }
        }

        players.put("/decay/speed", .appWrite) { request, _, caller -> Response in
            guard let decaySpeed else { return decaySpeedUnavailable() }
            do {
                let body = try decodeExactJSON(DecaySpeedRequest.self, from: try await collectBodyMassBody(request), keys: ["speed"])
                return try await apiJSONResponse(.ok, decaySpeed.choose(body.speed, at: now(), for: caller.user))
            } catch is DecodingError, StrictJSONError.invalid, StrictJSONError.tooLarge {
                return apiError(.badRequest, code: "decay_speed_invalid", message: "The speed is easy, normal or hard.")
            } catch {
                logger.error("Could not change the fading speed")
                return decaySpeedUnavailable()
            }
        }

        // HealthKit XP for the four skills lifting never scores: the phone
        // computes it on-device (raw Health data never reaches here) and
        // submits the finished figure, idempotent on its own `awardID`.
        // `DerivedAwards.validate` is the one gate — registry, bounds and
        // skew — before the store ever sees the request.
        players.post("/awards/derived", .appWrite, cost: .replay) { request, _, caller -> Response in
            guard let derivedAwards else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Derived awards are temporarily unavailable.")
            }
            // Read once and reuse for both the validation clock and
            // `receivedAt`: two separate `now()` calls could straddle a
            // clock tick and let a request that validated as "not in the
            // future" be recorded with a `receivedAt` a moment earlier than
            // the instant it was actually judged against.
            let receivedAt = now()
            do {
                let data = try await collectDerivedAwardBody(request, constants: derivedAwardConstants)
                let award = try decodeExactJSON(
                    DerivedAwardRequest.self, from: data,
                    keys: ["awardID", "source", "skill", "xp", "occurredAt", "formulaVersion"],
                    optionalKeys: ["startedAt", "creditedMinutes", "localDay"]
                )
                let source: DerivedAwardSource
                do {
                    source = try DerivedAwards.validate(
                        award, now: receivedAt, constants: derivedAwardConstants
                    )
                } catch let reason as DerivedAwardValidationError {
                    return apiError(.badRequest, code: "derived_award_invalid",
                        message: derivedAwardInvalidMessage(reason),
                        reason: derivedAwardInvalidReason(reason))
                }
                let user = caller.user
                func receipt(duplicate: Bool, totals: SkillTotals, xp: Double) -> DerivedAwardReceiptPayload {
                    DerivedAwardReceiptPayload(
                        awardID: award.awardID, source: award.source, skill: award.skill,
                        xp: xp, occurredAt: award.occurredAt,
                        formulaVersion: award.formulaVersion, duplicate: duplicate,
                        skillAfter: SkillPayload(totals: totals)
                    )
                }
                switch try await derivedAwards.record(
                    award, source: source, receivedAt: receivedAt,
                    // Where gear counts, a sitting counts under `.withOutfits`, as a new
                    // workout does. The two pay a bare sitting the same.
                    scoringVersion: (outfits == nil ? ScoringVersion.current : .withOutfits).id, for: user
                ) {
                case .recorded(let totals, let xp):
                    // A mindful sitting is the Prayer diary's evidence. The
                    // award is committed by now, and nothing the diaries do
                    // can fail it or hold up its answer.
                    if source.id == "healthkit.mindful-minutes" { await diaryMaterialise?(receivedAt, user) }
                    return try apiJSONResponse(.ok, receipt(duplicate: false, totals: totals, xp: xp))
                case .duplicate(let totals, let xp):
                    return try apiJSONResponse(.ok, receipt(duplicate: true, totals: totals, xp: xp))
                case .conflict:
                    return apiError(.conflict, code: "derived_award_conflict",
                        message: "This award id was already recorded with a different body.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(derivedAwardConstants.maximumBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the derived award contract.")
            } catch is DuplicateXPAppend {
                // A cross-account award-id collision on the shared
                // `(workout_id, kind)` marker: the store's own
                // `derived_award` lookup found no prior row (this is a fresh
                // id to it), so `claimAward` reaching this far and still
                // throwing means another account already holds this exact
                // id. That is a permanent conflict, not a transient
                // failure — retrying the identical request will never
                // succeed, so this must answer 409, not the 503 the generic
                // handler below would give (which would tell a client to
                // retry forever).
                return apiError(.conflict, code: "derived_award_conflict",
                    message: "This award id was already recorded with a different body.")
            } catch {
                logger.error("Could not record a derived award", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Derived awards are temporarily unavailable.")
            }
        }

        @Sendable func healthActivityUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "Health activities are temporarily unavailable.")
        }

        // Stage 3 (D6): the Health workout summary the phone sends, or the Watch
        // for an outing it scores by distance (`WatchBounds`). Off unless both
        // `ACTIVITY_SCORING_ENABLED` and the store are present, entirely
        // independent of the phone's own `ScoringVersion.current.activity`
        // gate. Since scoring version 6 the phone sends its workouts here.
        // Only Prayer, and anything an older build left queued, still goes to
        // `/awards/derived`.
        players.post("/activities/health", .appWrite, cost: .replay, watch: .replay) { request, _, caller -> Response in
            guard activityScoringEnabled, let healthActivities else {
                return healthActivityUnavailable()
            }
            let receivedAt = now()
            do {
                let data = try await collectHealthActivityBody(request)
                var submission = try decodeSubsetJSON(
                    HealthActivitySubmission.self, from: data, allowedKeys: Set(HealthActivities.keys)
                )
                submission.isRecordedHere = request.headers[.init(HealthActivitySubmission.recordedHereHeader)!].map { $0 == "1" }
                var record: ActivityRecord
                do {
                    record = try HealthActivities.validate(submission, now: receivedAt)
                    record.planID = HealthActivities.planID(request.headers[.init(HealthActivities.planHeader)!])
                    // The track says it as well, but comes after the outing has been paid.
                    record.plannedSeconds = ActivityTrackSubmission.target(request.headers[.init(ActivityTrackSubmission.targetHeader)!]).seconds
                } catch let reason as HealthActivityValidationError {
                    return apiError(.badRequest, code: "health_activity_invalid",
                        message: healthActivityInvalidMessage(reason),
                        reason: healthActivityInvalidReason(reason))
                }
                if caller.isWatch, let reason = WatchBounds.refusal(of: submission, record: record, at: receivedAt) {
                    return apiError(.badRequest, code: "health_activity_invalid",
                        message: "A Watch may not send this outing.", reason: reason)
                }
                let user = caller.user
                switch try await healthActivities.record(submission, record: record, receivedAt: receivedAt, for: user) {
                case .recorded(let receipt), .duplicate(let receipt):
                    return try apiJSONResponse(.ok, await medals.added(to: receipt, submission.activity, for: caller))
                case .conflict:
                    return apiError(.conflict, code: "health_activity_conflict",
                        message: "This submission id was already recorded with a different body.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(HealthActivities.maximumBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the Health activity contract.")
            } catch is DuplicateXPAppend {
                // Another account already holds this Health record's ID, as when
                // two players share one iPad. As in `/awards/derived` above, that
                // is for good, so never a 503.
                return apiError(.conflict, code: "health_activity_conflict",
                    message: "This outing is already recorded.")
            } catch {
                logger.error("Could not record a Health activity", metadata: ["error": .string(String(describing: error))])
                return healthActivityUnavailable()
            }
        }

        @Sendable func activityAnswerUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "Activity questions are temporarily unavailable.")
        }

        // Stage 4 (D4 Task 7): answers "Same activity?" for a doubtful
        // candidate. Off unless both `ACTIVITY_SCORING_ENABLED` and the store
        // are present, exactly like `/activities/health` above.
        players.post("/activities/questions/:recordID/answer", .appWrite, watch: .replay) { request, context, caller -> Response in
            guard activityScoringEnabled, let activityAnswers else {
                return activityAnswerUnavailable()
            }
            guard let recordID = context.parameters.get("recordID"), !recordID.isEmpty else {
                return apiError(.notFound, code: "activity_question_not_found", message: "No such activity question.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let answerRequest = try decodeExactJSON(ActivityAnswerRequest.self, from: data, keys: ["answer"])
                let user = caller.user
                switch try await activityAnswers.answer(recordID: recordID, answerRequest, answeredAt: now(), for: user) {
                case .answered(let receipt):
                    return try apiJSONResponse(.ok, receipt)
                case .duplicate(let receipt):
                    return try apiJSONResponse(.ok, receipt)
                case .conflict:
                    return apiError(.conflict, code: "activity_answer_conflict",
                        message: "This activity question already has a different answer.")
                case .notFound:
                    return apiError(.notFound, code: "activity_question_not_found", message: "No such activity question.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request body is too large.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the activity answer contract.")
            } catch {
                logger.error("Could not record an activity answer", metadata: ["error": .string(String(describing: error))])
                return activityAnswerUnavailable()
            }
        }

        @Sendable func shopUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "The shop is temporarily unavailable.")
        }

        players.get("/shop", .read) { _, _, caller -> Response in
            guard let shop else { return shopUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                return try apiJSONResponse(
                    .ok, try await shop.stock(at: now(), for: caller.user)
                )
            } catch {
                logger.error("Could not read the shop", metadata: ["error": .string(String(describing: error))])
                return shopUnavailable()
            }
        }

        // Selling and buying share one request shape (Decision 5 of
        // `docs/superpowers/plans/2026-09-06-coins-and-shop.md`) and one
        // idempotency contract: the same `transactionID` and the same
        // `{kind, itemID, quantity, thousandths}` replays `200` with `duplicate: true`;
        // the same id under a different body is `409
        // shop_transaction_conflict`. Only the refusal-code mapping differs
        // between the two verbs (Decisions 3 and 4), so that alone is split
        // into `sellRefusalResponse`/`buyRefusalResponse` below.
        players.post("/shop/sell", .appWrite) { request, _, caller -> Response in
            guard let shop else { return shopUnavailable() }
            do {
                let data = try await collectShopBody(request)
                let transaction = try decodeExactJSON(
                    ShopTransactionRequest.self, from: data,
                    keys: ["transactionID", "itemID", "quantity", "thousandths"]
                )
                guard matchesShopTransactionIDPattern(transaction.transactionID) else {
                    return apiError(.badRequest, code: "shop_request_invalid",
                        message: "transactionID must be a lowercase UUID prefixed with 'shop-'.",
                        reason: "transactionID")
                }
                // First, so that nothing is sold out of a fight already lost.
                try await loseFightLeftOpen(caller.user)
                switch try await shop.sell(
                    transaction, at: now(), for: caller.user
                ) {
                case .recorded(let response):
                    return try apiJSONResponse(.ok, response)
                case .duplicate(let response):
                    return try apiJSONResponse(.ok, response)
                case .conflict:
                    return apiError(.conflict, code: "shop_transaction_conflict",
                        message: "This transaction id was already recorded with a different body.")
                case .refused(let refusal):
                    return sellRefusalResponse(refusal)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(ShopConstants.maximumBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "shop_request_invalid",
                    message: "The request does not match the shop transaction contract.")
            } catch {
                logger.error("Could not sell an item", metadata: ["error": .string(String(describing: error))])
                return shopUnavailable()
            }
        }

        players.post("/shop/buy", .appWrite) { request, _, caller -> Response in
            guard let shop else { return shopUnavailable() }
            do {
                let data = try await collectShopBody(request)
                let transaction = try decodeExactJSON(
                    ShopTransactionRequest.self, from: data,
                    keys: ["transactionID", "itemID", "quantity", "thousandths"]
                )
                guard matchesShopTransactionIDPattern(transaction.transactionID) else {
                    return apiError(.badRequest, code: "shop_request_invalid",
                        message: "transactionID must be a lowercase UUID prefixed with 'shop-'.",
                        reason: "transactionID")
                }
                try await loseFightLeftOpen(caller.user)
                switch try await shop.buy(
                    transaction, at: now(), for: caller.user
                ) {
                case .recorded(let response):
                    return try apiJSONResponse(.ok, response)
                case .duplicate(let response):
                    return try apiJSONResponse(.ok, response)
                case .conflict:
                    return apiError(.conflict, code: "shop_transaction_conflict",
                        message: "This transaction id was already recorded with a different body.")
                case .refused(let refusal):
                    return buyRefusalResponse(refusal)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(ShopConstants.maximumBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "shop_request_invalid",
                    message: "The request does not match the shop transaction contract.")
            } catch {
                logger.error("Could not buy an item", metadata: ["error": .string(String(describing: error))])
                return shopUnavailable()
            }
        }

        return router
    }

    static func status(for outcome: WebhookIngestService.Outcome) -> HTTPResponse.Status {
        switch outcome {
        case .accepted, .duplicate:
            .ok
        case .unparseable:
            // Acknowledged on purpose: Hevy would otherwise resend a shape
            // this server has already proved it cannot read. The archived body
            // is the recovery route.
            .ok
        case .rejected:
            .unauthorized
        case .archiveUnavailable, .ledgerUnavailable:
            // Persistence failed before the delivery had a durable recovery
            // route, so a Hevy retry is genuinely wanted.
            .serviceUnavailable
        }
    }
}

private struct SeenOutcomeRequest: Decodable {
    let schemaVersion: Int
}

private struct NotificationPreferenceUpdateRequest: Decodable {
    let schemaVersion: Int
    let expectedRevision: Int
    let preferences: NotificationPreferenceSet
}

private struct DevicePushUpdateRequest: Decodable {
    let schemaVersion: Int
    let platform: PushPlatform
    let environment: PushEnvironment
    let token: String
    let expectedRevision: Int?
    let appVersion: String
}

private struct DevicePushDeleteRequest: Decodable {
    let schemaVersion: Int
    let platform: PushPlatform
    let expectedRevision: Int
    let token: String
}

private struct DevicePushTimeZoneRequest: Decodable {
    let schemaVersion: Int
    let platform: PushPlatform
    let timeZone: String
}

private struct APIErrorEnvelope: Encodable {
    struct Detail: Encodable {
        let code: String
        let message: String
        /// The one failing field name, present only for `derived_award_invalid`.
        /// `encodeIfPresent` keeps every other route's envelope byte-identical.
        let reason: String?
        /// The checker's own plain-English problems, present only for
        /// `content_invalid` (Task 7) — every other route's envelope stays
        /// byte-identical via `encodeIfPresent`.
        let problems: [String]?

        private enum CodingKeys: String, CodingKey { case code, message, reason, problems }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(code, forKey: .code)
            try container.encode(message, forKey: .message)
            try container.encodeIfPresent(reason, forKey: .reason)
            try container.encodeIfPresent(problems, forKey: .problems)
        }
    }

    let error: Detail
}

enum StrictJSONError: Error {
    case invalid
    case tooLarge
}

private func collectAppMutationBody(_ request: Request) async throws -> Data {
    do {
        let buffer = try await request.body.collect(
            upTo: WebhookRouter.maximumAppMutationBodyBytes
        )
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

private func collectFightBody(_ request: Request) async throws -> Data {
    do {
        let buffer = try await request.body.collect(upTo: WebhookRouter.maximumFightBodyBytes)
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

private func collectBodyMassBody(_ request: Request) async throws -> Data {
    do {
        let buffer = try await request.body.collect(upTo: BodyMass.maximumBodyBytes)
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

private func collectDerivedAwardBody(
    _ request: Request,
    constants: DerivedAwardConstants
) async throws -> Data {
    do {
        let buffer = try await request.body.collect(upTo: constants.maximumBodyBytes)
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

private func collectHealthActivityBody(_ request: Request) async throws -> Data {
    do {
        let buffer = try await request.body.collect(upTo: HealthActivities.maximumBodyBytes)
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

/// Exact JSON shape, but a *subset* of `allowedKeys` rather than all of
/// them: `HealthActivitySubmission`'s own encoder always writes all twelve
/// (`HealthActivities.keys`, explicit `null` for an absent optional), but a
/// future client that never has a given field — say, `averageWatts` on a
/// workout type that never carries power — should not need a matching
/// server release first. An unknown key still refuses.
private func decodeSubsetJSON<Value: Decodable>(
    _ type: Value.Type,
    from data: Data,
    allowedKeys: Set<String>
) throws -> Value {
    try validateJSONShape(data)
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          Set(object.keys).isSubset(of: allowedKeys) else {
        throw StrictJSONError.invalid
    }
    return try APIJSONCoding.decode(type, from: data)
}

private func healthActivityInvalidReason(_ error: HealthActivityValidationError) -> String {
    switch error {
    case .malformedID: "malformed_id"
    case .invalidInterval: "invalid_interval"
    case .occurredInTheFuture: "occurred_in_the_future"
    case .invalidMeasurement: "invalid_measurement"
    case .heartRateFigureWithoutHeartRateMethod: "heart_rate_figure_without_heart_rate_method"
    case .missingHeartRateFigure: "missing_heart_rate_figure"
    case .unsupportedFormulaVersion: "unsupported_formula_version"
    case .unsupportedRevision: "unsupported_revision"
    }
}

private func healthActivityInvalidMessage(_ error: HealthActivityValidationError) -> String {
    switch error {
    case .malformedID:
        "submissionID must be 'health-' followed by workoutUUID, a lowercase UUID."
    case .invalidInterval:
        "startedAt, endedAt and activeSeconds do not describe a valid window."
    case .occurredInTheFuture:
        "endedAt is too far in the future."
    case .invalidMeasurement:
        "A measurement was negative or unreadable."
    case .heartRateFigureWithoutHeartRateMethod:
        "heartRateBaseXP was supplied for a method other than heartRateFallback."
    case .missingHeartRateFigure:
        "method was heartRateFallback but heartRateBaseXP was missing."
    case .unsupportedFormulaVersion:
        "formulaVersion does not name a scoring version with activity rules."
    case .unsupportedRevision:
        "sourceRevision must be 1 or greater."
    }
}

private func itemBroken() -> Response {
    apiError(.conflict, code: "item_broken", message: GearWearCopy.broken)
}

private func collectShopBody(_ request: Request) async throws -> Data {
    do {
        let buffer = try await request.body.collect(upTo: ShopConstants.maximumBodyBytes)
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

/// Mirrors `collectFightBody`, parameterised: the three diary routes each
/// need a different cap (outings, seen, claim) for one shared body shape of
/// collector.
private func collectDiaryBody(_ request: Request, limit: Int) async throws -> Data {
    do {
        let buffer = try await request.body.collect(upTo: limit)
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

/// Mirrors `DerivedAwards.validate`'s own belt-and-braces whole-string
/// check: `range(of:options:.regularExpression)` alone would accept a match
/// that merely starts at the right place, and `ShopConstants
/// .transactionIDPattern`'s `\A…\z` anchors are what stop a trailing line
/// terminator slipping past `^…$` under Foundation's ICU regex engine.
private func matchesShopTransactionIDPattern(_ id: String) -> Bool {
    guard let match = id.range(
        of: ShopConstants.transactionIDPattern, options: .regularExpression
    ) else { return false }
    return match == id.startIndex..<id.endIndex
}

/// Decision 3's "anything else is `409 shop_refuses` with a reason": every
/// case `ShopStore.sell` can actually return. `.notInStock` and
/// `.insufficientKinetics` are buy-only and never reach here, but the switch
/// stays exhaustive rather than partial so a future case added to the
/// shared `ShopTransactionRefusal` cannot fall through silently.
private func sellRefusalResponse(_ refusal: ShopTransactionRefusal) -> Response {
    switch refusal {
    case .invalidQuantity:
        return apiError(.badRequest, code: "shop_request_invalid",
            message: "quantity must be at least 1.", reason: "quantity")
    case .unknownItem:
        return apiError(.conflict, code: "shop_refuses",
            message: "That item does not exist.", reason: "unknown_item")
    case .worn:
        return apiError(.conflict, code: "shop_refuses",
            message: "A worn item cannot be sold.", reason: "worn")
    case .lastOne:
        return apiError(.conflict, code: "shop_refuses",
            message: "The last one cannot be sold.", reason: "last_one")
    case .keepsake:
        return apiError(.conflict, code: "shop_refuses",
            message: "A reward cannot be sold.", reason: "keepsake")
    case .priceChanged:
        return shopPriceChangedResponse()
    case .ledgerSide:
        return apiError(.conflict, code: "shop_refuses",
            message: "This item cannot be sold.", reason: "ledger_side")
    case .unpriced:
        return apiError(.conflict, code: "shop_refuses",
            message: "This item has no price.", reason: "no_price")
    case .insufficientHeld:
        return apiError(.conflict, code: "shop_refuses",
            message: "Not enough of that item is held.", reason: "insufficient_held")
    case .heldForOpenFight:
        return apiError(.conflict, code: "shop_refuses",
            message: "That is packed for the fight still open. Finish it first.", reason: "held_for_open_fight")
    case .broken(let repairThousandths):
        return apiError(.conflict, code: "shop_refuses",
            message: "It is broken. The repair costs \(KineticsFormat.named(repairThousandths)).", reason: "broken")
    case .closed:
        return shopClosedResponse()
    case .notInStock, .insufficientKinetics:
        // Unreachable: `ShopStore.sell` never returns either case. Kept only
        // so the switch stays exhaustive; the reason is neutral rather than
        // borrowing another case's meaning, which `"unknown_item"` would.
        return apiError(.conflict, code: "shop_refuses",
            message: "That item cannot be sold.", reason: "refused")
    }
}

/// `IRONROAD_SHOP_OPEN` is off, for either trade.
private func shopClosedResponse() -> Response {
    apiError(.conflict, code: "shop_closed", message: "The shop is closed.")
}

/// The player agreed to another total, so nothing was traded.
private func shopPriceChangedResponse() -> Response {
    apiError(.conflict, code: "shop_price_changed", message: "The price has changed.")
}

/// Decision 4's two named buy refusals. The refusals listed last are sell-only
/// and never reach here; an unrecognised
/// item id is reported the same as one simply absent from today's stock, since
/// both describe "you cannot buy that", the one buy-side question Decision 4
/// asks.
private func buyRefusalResponse(_ refusal: ShopTransactionRefusal) -> Response {
    switch refusal {
    case .invalidQuantity:
        return apiError(.badRequest, code: "shop_request_invalid",
            message: "quantity must be at least 1.", reason: "quantity")
    case .notInStock, .unknownItem:
        return apiError(.conflict, code: "not_in_stock",
            message: "That item is not in today's stock.")
    case .insufficientKinetics:
        return apiError(.conflict, code: "insufficient_kinetics",
            message: "Not enough Kinetics for that purchase.")
    case .closed:
        return shopClosedResponse()
    case .priceChanged:
        return shopPriceChangedResponse()
    case .worn, .lastOne, .ledgerSide, .keepsake, .unpriced, .insufficientHeld, .heldForOpenFight, .broken:
        // Unreachable: `ShopStore.buy` never returns any of these
        // sell-only cases. Kept only so the switch stays exhaustive; the
        // reason is neutral rather than borrowing another case's meaning.
        return apiError(.conflict, code: "not_in_stock",
            message: "That item is not in today's stock.", reason: "refused")
    }
}

/// The `reason` field of a `derived_award_invalid` response: the one field
/// name that failed, so the client can point a user at what to fix without
/// parsing the message.
private func derivedAwardInvalidReason(_ error: DerivedAwardValidationError) -> String {
    switch error {
    case .malformedAwardID: "awardID"
    case .unknownSource: "source"
    case .skillNotFedBySource, .liftingSkill: "skill"
    case .invalidXP, .xpAboveMaximum: "xp"
    case .occurredInTheFuture: "occurredAt"
    case .invalidFormulaVersion: "formulaVersion"
    // The reason names the offending field, as every case above does; the
    // message tells the two `xp` ceilings apart.
    case .xpAboveSourceMaximum: "xp"
    // The three fields that describe it stand or fall together.
    case .invalidSitting: "sitting"
    }
}

private func derivedAwardInvalidMessage(_ error: DerivedAwardValidationError) -> String {
    switch error {
    case .malformedAwardID:
        "awardID must be a lowercase UUID prefixed with 'derived-'."
    case .unknownSource:
        "Unknown award source."
    case .skillNotFedBySource:
        "This source does not feed the given skill."
    case .liftingSkill:
        "Lifting skills are computed server-side and are never accepted here."
    case .invalidXP:
        "xp must be finite and zero or greater."
    case .xpAboveMaximum:
        "xp exceeds the maximum XP a single award may carry."
    case .occurredInTheFuture:
        "occurredAt is too far in the future."
    case .invalidFormulaVersion:
        "formulaVersion must be a positive integer."
    case .xpAboveSourceMaximum:
        "xp exceeds this source's per-award ceiling under the stamped formula version."
    case .invalidSitting:
        "startedAt, creditedMinutes and localDay must together describe one mindful sitting, or be left out."
    }
}

/// Exact top-level keys, then normal decoding. A choice list's objects repeat
/// the same key by design and this route has never checked for repeats, so the
/// duplicate-key scan is off; every other structural check
/// (nesting depth, string/grammar validity) still runs. `validateJSONShape`
/// is a byte-level scan, not a full parse, so it does not reject everything
/// `JSONSerialization` would — an empty body, trailing garbage after a
/// balanced document, or a malformed token like `tru` all pass it. The `try?`
/// below is load-bearing, not decorative: `JSONSerialization.jsonObject`
/// throws its own Foundation error for exactly those cases, and an
/// un-silenced `try` would let that error escape as neither a `DecodingError`
/// nor a `StrictJSONError`, past every route's own catch clauses, and read as
/// an unrelated service failure instead of the malformed request it is.
private func decodeFightJSON<Value: Decodable>(
    _ type: Value.Type,
    from data: Data,
    keys: Set<String>
) throws -> Value {
    try validateJSONShape(data, repeatedKeys: .allowed)
    guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          Set(object.keys) == keys else {
        throw StrictJSONError.invalid
    }
    return try APIJSONCoding.decode(type, from: data)
}

/// `optionalKeys` may be there or not, for a field an older client does not
/// send. Any other key still refuses.
func decodeExactJSON<Value: Decodable>(
    _ type: Value.Type,
    from data: Data,
    keys: Set<String>,
    optionalKeys: Set<String> = [],
    repeatedKeys: RepeatedKeys = .refused
) throws -> Value {
    try validateJSONShape(data, repeatedKeys: repeatedKeys)
    guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          Set(object.keys).subtracting(optionalKeys) == keys else {
        throw StrictJSONError.invalid
    }
    return try APIJSONCoding.decode(type, from: data)
}

/// Which repeated keys `validateJSONShape` turns away.
enum RepeatedKeys: Sendable {
    /// No key twice anywhere in the document.
    case refused
    /// Never twice inside one object; the items of a list may share their keys.
    case betweenObjects
    /// No check: a body whose list items repeat keys and whose route has never checked.
    case allowed
}

/// JSONDecoder accepts duplicate object keys. Mutation contracts do not: an
/// intermediary and the server could otherwise disagree about which revision
/// or token won. This scanner canonicalises escaped key strings, rejects the
/// repeats `repeatedKeys` names in the small mutation document, and pins
/// nesting depth before normal decoding validates the grammar and types. The
/// depth pin applies whichever repeats are let through.
func validateJSONShape(
    _ data: Data, maximumDepth: Int = 8, repeatedKeys: RepeatedKeys = .refused
) throws {
    let bytes = Array(data)
    // Foundation also reads UTF-16 and UTF-32, whose keys this byte scan would
    // not see. Their JSON always holds a zero byte; UTF-8 JSON never does.
    guard !bytes.contains(0) else { throw StrictJSONError.invalid }
    var index = 0
    var depth = 0
    // The keys seen so far: one set for the document, plus, under
    // `.betweenObjects`, one for each object or list still open.
    var keys: [Set<String>] = [[]]

    while index < bytes.count {
        switch bytes[index] {
        case 0x7B, 0x5B: // { [
            depth += 1
            guard depth <= maximumDepth else { throw StrictJSONError.invalid }
            if repeatedKeys == .betweenObjects { keys.append([]) }
            index += 1
        case 0x7D, 0x5D: // } ]
            depth -= 1
            guard depth >= 0 else { throw StrictJSONError.invalid }
            if repeatedKeys == .betweenObjects { keys.removeLast() }
            index += 1
        case 0x22: // string
            let start = index
            index += 1
            var escaped = false
            while index < bytes.count {
                let byte = bytes[index]
                if escaped {
                    escaped = false
                } else if byte == 0x5C {
                    escaped = true
                } else if byte == 0x22 {
                    break
                }
                index += 1
            }
            guard index < bytes.count else { throw StrictJSONError.invalid }
            let end = index
            index += 1
            var lookahead = index
            while lookahead < bytes.count,
                  [0x20, 0x09, 0x0A, 0x0D].contains(bytes[lookahead]) {
                lookahead += 1
            }
            if lookahead < bytes.count, bytes[lookahead] == 0x3A {
                let literal = Data(bytes[start...end])
                guard let key = try? JSONDecoder().decode(String.self, from: literal) else {
                    throw StrictJSONError.invalid
                }
                guard repeatedKeys == .allowed || keys[keys.count - 1].insert(key).inserted else {
                    throw StrictJSONError.invalid
                }
            }
        default:
            index += 1
        }
    }
    guard depth == 0 else { throw StrictJSONError.invalid }
}

private func isCanonicalInstallationID(_ value: String) -> Bool {
    guard let uuid = UUID(uuidString: value) else { return false }
    return uuid.uuidString.lowercased() == value
}

func apiJSONResponse<Value: Encodable>(
    _ status: HTTPResponse.Status,
    _ value: Value,
    kinetics: Bool = true,
    outcomeExtras: Bool = true,
    brokenGear: Bool = true,
    bests: Bool = true
) throws -> Response {
    let encoder = APIJSONCoding.makeEncoder()
    encoder.userInfo[Kinetics.omitFromOutcomeEncoding] = !kinetics
    encoder.userInfo[WorkoutOutcomePayload.omitExtrasFromEncoding] = !outcomeExtras
    encoder.userInfo[WorkoutOutcomePayload.omitBrokenGearFromEncoding] = !brokenGear
    encoder.userInfo[WorkoutOutcomePayload.omitBestsFromEncoding] = !bests
    return Response(
        status: status,
        headers: [.contentType: "application/json"],
        body: .init(byteBuffer: ByteBuffer(data: try encoder.encode(value)))
    )
}

func apiError(
    _ status: HTTPResponse.Status,
    code: String,
    message: String,
    reason: String? = nil,
    problems: [String]? = nil
) -> Response {
    let payload = APIErrorEnvelope(error: .init(code: code, message: message, reason: reason, problems: problems))
    let data = (try? APIJSONCoding.encode(payload))
        ?? Data(#"{"error":{"code":"internal_error","message":"The service is temporarily unavailable."}}"#.utf8)
    return Response(
        status: status,
        headers: [.contentType: "application/json"],
        body: .init(byteBuffer: ByteBuffer(data: data))
    )
}

private func workoutOutcomeStoreErrorResponse(
    _ error: WorkoutOutcomeStoreError
) -> Response {
    switch error {
    case .validation:
        apiError(.badRequest, code: "invalid_request",
            message: "The request does not match the schema-v1 contract.")
    case .notFound:
        apiError(.notFound, code: "outcome_not_found",
            message: "The workout outcome was not found.")
    case .conflict:
        apiError(.conflict, code: "conflict",
            message: "The request conflicts with the current outcome state.")
    case .unavailable, .corruption:
        apiError(.serviceUnavailable, code: "service_unavailable",
            message: "The outcome service is temporarily unavailable.")
    }
}
