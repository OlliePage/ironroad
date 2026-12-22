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
        readAPIKey: String,
        appWriteAPIKey: String? = nil,
        notificationWriteAPIKey: String? = nil,
        contentPublishAPIKey: String? = nil,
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
        // The one place a request's account is decided. Defaulted because
        // there is exactly one resolver today; when accounts exist this
        // becomes a required argument rather than a new code path.
        currentUser: any CurrentUserResolving = SingleOwnerUserResolver(),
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
        // `POST /bag/lamps/spend`. Optional for the same reason every other
        // write here is: a router built without it serves the route as 503.
        lamps: (any LampStore)? = nil,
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
        // `POST /content` (Task 7). Optional so a router built without it,
        // or with no publishing key configured, serves the route as
        // `content_publishing_unavailable` rather than crashing.
        content: (any ContentStore)? = nil,
        // `GET /health/report`. Optional for the same reason every other
        // read projection here is: a router built without it — every
        // composition before `pl-monitoring` — serves the route as 503.
        monitoring: (any MonitoringStore)? = nil,
        monitoringThresholds: MonitoringThresholds = .default,
        // Whether `WorkoutReconciliationService` is actually built for this
        // composition — `ServerComposition.build`'s own store/closure/
        // interval condition, repeated here rather than re-derived, so the
        // two can never drift (fixer pass M3). `true` by default: every
        // composition before `pl-monitoring`'s M3 fix, and any router built
        // directly in a test with a hand-built `MonitoringMeasurements`,
        // trusts the store's own `reconciliationIntervalSeconds` exactly as
        // it always has. `ServerComposition` passes the real value.
        reconciliationConfigured: Bool = true,
        workoutImport: (any WorkoutImportStore)? = nil,
        workoutImportConfigured: Bool = false,
        workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy = .immediateNeutral,
        // The XP Forecast (`pr-xp-forecast-api`). Nil, or `xpForecastEnabled`
        // false, serves every `/forecast` route as 503.
        xpForecast: XPForecastService? = nil,
        xpForecastEnabled: Bool = false,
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
        // Decision 4's log cadence lives for the router's lifetime, exactly
        // as the router itself does — a fresh gate per `build()` call, never
        // shared across two routers, so two composed servers (production and
        // a test) never throttle each other's warnings.
        let monitoringWarnLogGate = MonitoringWarnLogGate()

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
            contentPublishAPIKey: contentPublishAPIKey
        )
        registerXPForecastRoutes(
            on: router, service: xpForecast, enabled: xpForecastEnabled, authenticator: appAuthenticator,
            writeConfigured: appWriteAPIKey != nil, currentUser: currentUser, logger: logger)
        router.get("/sync") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                let payload: WorkoutSyncPayload
                if let workoutImport {
                    payload = try await workoutImport.status(configured: workoutImportConfigured, for: user)
                } else {
                    payload = WorkoutSyncPayload(configured: false)
                }
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(payload.withLivePolicy(workoutXPFinalizationPolicy))
                return Response(status: .ok, headers: [.contentType: "application/json"], body: .init(byteBuffer: buffer))
            } catch {
                logger.error("Could not read workout sync status")
                return Response(status: .serviceUnavailable)
            }
        }

        router.get("/skills") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }

            let payload: SkillsPayload
            do {
                let user = try currentUser.user(origin: .apiRequest)
                let snapshot: DecaySkillSnapshot?
                if request.headers[.init("X-Ironroad-Decay-Forecast")!] == "1" {
                    snapshot = try await decayDigest?.skillsSnapshot(at: now(), for: user)
                } else {
                    snapshot = nil
                }
                let totals: [SkillTotals]
                if let snapshot { totals = snapshot.totals }
                else { totals = try await xpStore.totals(for: user) }
                let wallet = try await kinetics?.wallet(for: user)
                payload = SkillsPayload(totals: totals, kinetics: wallet, decayForecast: snapshot?.forecast, bonusWeekend: try await bonusWeekends?.live(at: now()), decayStartsAt: snapshot?.decayStartsAt)
                try payload.validateDecayForecast()
            } catch {
                logger.error("Could not read skill totals", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }

            var buffer = ByteBuffer()
            try buffer.writeJSONEncodable(payload)
            return Response(
                status: .ok,
                headers: [.contentType: "application/json"],
                body: .init(byteBuffer: buffer)
            )
        }

        router.get("/skills/:skill/ledger") { request, context -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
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
                    user: try currentUser.user(origin: .apiRequest)
                )
                let activeEffects: [SkillActiveEffectPayload]
                if let equipment {
                    let state = try await equipment.state(for: currentUser.user(origin: .apiRequest))
                    activeEffects = EquipmentCatalog.activeEffects(
                        for: skill,
                        equippedItemIDs: state.equippedItemIDs
                    )
                } else {
                    activeEffects = []
                }
                let payload = SkillLedgerPayload(
                    skill: skill.rawValue,
                    displayName: skill.displayName,
                    activeEffects: activeEffects,
                    entries: page.entries,
                    hasMore: page.hasMore, nextCursor: page.nextCursor, weeklyXP: page.weeklyXP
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

        router.get("/workouts") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let workoutHistory else {
                return Response(status: .serviceUnavailable)
            }

            do {
                let user = try currentUser.user(origin: .apiRequest)
                var workouts = try await workoutHistory.recentWorkouts(
                    limit: workoutHistoryConstants.recentWorkoutLimit,
                    for: user
                )
                if let liftRecords {
                    let bests = try await liftRecords.newBests(workoutIDs: workouts.map(\.id), historyEnabled: liftHistoryEnabled, for: user)
                    for index in workouts.indices { workouts[index].hasNewBest = !(bests[workouts[index].id] ?? []).isEmpty }
                }
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(WorkoutListPayload(workouts: workouts))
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

        router.delete("/workouts/:workoutID") { request, context -> Response in
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let workoutHistory else { return Response(status: .serviceUnavailable) }
            guard let id = context.parameters.get("workoutID"), !id.isEmpty,
                  id.utf8.count <= workoutHistoryConstants.maximumWorkoutIDLength else {
                return Response(status: .badRequest)
            }
            do {
                guard try await workoutHistory.removeWorkout(id: id, for: currentUser.user(origin: .apiRequest)) else {
                    return Response(status: .notFound)
                }
                return Response(status: .noContent)
            } catch {
                logger.error("Could not remove workout", metadata: ["error": .string(String(describing: error))])
                return Response(status: .serviceUnavailable)
            }
        }

        router.get("/workouts/:workoutID") { request, context -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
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
                let user = try currentUser.user(origin: .apiRequest)
                guard var workout = try await workoutHistory.workout(
                    id: workoutID,
                    frozenOriginal: request.uri.queryParameters["history"] == "original",
                    for: user
                ) else {
                    return Response(status: .notFound)
                }
                if request.uri.queryParameters["history"] == "original" || workout.frozenOriginal == true {
                    // Current record evidence cannot describe a frozen earlier set trace.
                    workout.newBests = nil
                } else if let liftRecords {
                    let bests = try await liftRecords.newBests(workoutIDs: [workoutID], historyEnabled: liftHistoryEnabled, for: user)
                    workout.newBests = bests[workoutID]
                }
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
        router.get("/collection-log") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let collectionLog else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await collectionLog.collectionLog(
                        for: currentUser.user(origin: .apiRequest)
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
        router.get("/skills/:skill/lifts") { request, context -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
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
                        for: currentUser.user(origin: .apiRequest)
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
        router.get("/skills/:skill/lifts/sessions") { request, context -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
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
                    for: currentUser.user(origin: .apiRequest)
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
        router.get("/workouts/:workoutID/counts") { request, context -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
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
                    workoutID: workoutID, historyEnabled: liftHistoryEnabled, for: currentUser.user(origin: .apiRequest)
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
        router.get("/strength-standards") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let strengthStandards else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await strengthStandards.strengthStandards(
                        for: currentUser.user(origin: .apiRequest)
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
        router.get("/pets") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let skillPets else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await skillPets.pets(for: currentUser.user(origin: .apiRequest))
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
        router.get("/item-log") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let itemLog else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await itemLog.itemLog(for: currentUser.user(origin: .apiRequest))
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
        router.get("/drops") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let sessionDrops else { return sessionDropsUnavailable() }
            do {
                return try apiJSONResponse(
                    .ok, try await sessionDrops.list(for: try currentUser.user(origin: .apiRequest))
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
        router.post("/drops/:workoutID/open") { request, context -> Response in
            guard appWriteAPIKey != nil, let sessionDrops else { return sessionDropsUnavailable() }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let workoutID = context.parameters.get("workoutID") else {
                return apiError(.notFound, code: "unknown_workout", message: "No such workout.")
            }
            do {
                switch try await sessionDrops.open(
                    workoutID: workoutID, at: now(), for: try currentUser.user(origin: .apiRequest)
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
        router.get("/events") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "The supplied credential is not authorised for this route.")
            }
            guard let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            do {
                return try apiJSONResponse(.ok, try await randomEvents.events(at: now(),
                    for: try currentUser.user(origin: .apiRequest)))
            } catch { return eventFailure(error) }
        }
        router.post("/events/capability") { request, _ -> Response in
            guard appWriteAPIKey != nil, let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "The supplied credential is not authorised for this route.")
            }
            do {
                let data = try await collectDerivedAwardBody(request, constants: .default)
                let capability = try decodeExactJSON(RandomEventCapabilityRequest.self, from: data, keys: ["roadwardenHealth"])
                let user = try currentUser.user(origin: .apiRequest)
                let date = now()
                try await randomEvents.setCapability(capability, at: date, for: user)
                return try apiJSONResponse(.ok, try await randomEvents.events(at: date, for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The visitor request is too large.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the visitor contract.")
            } catch { return eventFailure(error) }
        }
        router.post("/events/:eventID/complete") { request, context -> Response in
            guard appWriteAPIKey != nil, let randomEvents else { return eventFailure(RandomEventStoreError.unavailable) }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "The supplied credential is not authorised for this route.")
            }
            guard let rawID = context.parameters.get("eventID"), let eventID = Int64(rawID), eventID > 0 else {
                return apiError(.badRequest, code: "invalid_request", message: "The visitor ID is invalid.")
            }
            do {
                let data = try await collectDerivedAwardBody(request, constants: .default)
                let proof = try decodeExactJSON(RandomEventCompletionRequest.self, from: data,
                    keys: ["awardID", "startedAt", "endedAt", "formulaVersion", "satisfied"])
                return try apiJSONResponse(.ok, try await randomEvents.complete(eventID: eventID,
                    request: proof, at: now(), for: try currentUser.user(origin: .apiRequest)))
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
        router.get("/diaries") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            do {
                return try apiJSONResponse(.ok, try await diaries.diaries(
                    at: now(), for: try currentUser.user(origin: .apiRequest)))
            } catch { return diaryFailure(error) }
        }

        // The duplicate-key scan is document-wide, so it is off for this
        // body (the outings repeat keys by design, as a fight's play list
        // does). Each outing's exact key set is then checked by hand with
        // `JSONSerialization`. Not detected: a key repeated inside one
        // outing object, or a repeated top-level `outings` key — the same
        // fight choice-list precedent leaves those alone, since only an
        // authenticated app-write caller can send one.
        router.post("/diaries/outings") { request, _ -> Response in
            guard appWriteAPIKey != nil, let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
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
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await diaries.recordOutings(submission, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryOutingsBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the diary outing contract.")
            } catch { return diaryFailure(error) }
        }

        router.post("/diaries/seen") { request, _ -> Response in
            guard appWriteAPIKey != nil, let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiarySeenBodyBytes)
                let acknowledgement = try decodeExactJSON(DiaryAcknowledgement.self, from: data, keys: ["taskIDs"])
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await diaries.acknowledge(acknowledgement, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiarySeenBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the diary contract.")
            } catch { return diaryFailure(error) }
        }

        router.post("/diaries/:diary/:tier/claim") { request, context -> Response in
            guard appWriteAPIKey != nil, let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let diary = context.parameters.get("diary").flatMap(DiaryID.init(rawValue:)),
                  let tier = context.parameters.get("tier").flatMap(DiaryTier.init(rawValue:)) else {
                return diaryFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiaryClaimBodyBytes)
                // No wire type: the route accepts nothing to decode, only
                // the two shapes an empty-bodied claim can arrive in.
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = try currentUser.user(origin: .apiRequest)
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

        router.post("/diaries/tasks/:taskID/strike") { request, context -> Response in
            guard appWriteAPIKey != nil, let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let taskID = context.parameters.get("taskID") else {
                return diaryTaskFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiaryTaskActionBodyBytes)
                // Same empty-bodied shape as claim: nothing to decode.
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await diaries.strike(taskID: taskID, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryTaskActionBodyBytes) bytes.")
            } catch StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The strike body must be empty or {}.")
            } catch { return diaryTaskFailure(error) }
        }

        router.post("/diaries/tasks/:taskID/restore") { request, context -> Response in
            guard appWriteAPIKey != nil, let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let taskID = context.parameters.get("taskID") else {
                return diaryTaskFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectDiaryBody(request, limit: WebhookRouter.maximumDiaryTaskActionBodyBytes)
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = try currentUser.user(origin: .apiRequest)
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
        // phone. Availability is checked before the credential, same
        // convention as every diary route above — a caller with no
        // credential at all learns only that the route exists, exactly as
        // it would from `diaries_unavailable`.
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
        router.get("/quests") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let clueScrolls else { return clueScrollsUnavailable() }
            do {
                return try apiJSONResponse(
                    .ok,
                    try await clueScrolls.quests(
                        at: now(), for: try currentUser.user(origin: .apiRequest)
                    )
                )
            } catch {
                logger.error("Could not read quests", metadata: [
                    "error": .string(String(describing: error))
                ])
                return clueScrollsUnavailable()
            }
        }

        // Detection, not correction: this route changes no XP. It surfaces
        // the drift `WorkoutReconciliationService` finds so a silent Hevy
        // failure is visible instead of quiet — the runbook's one failure
        // the spec forbids.
        router.get("/reconciliation") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let reconciliation else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Workout reconciliation is temporarily unavailable.")
            }
            do {
                return try apiJSONResponse(
                    .ok, try await reconciliation.list(for: currentUser.user(origin: .apiRequest))
                )
            } catch {
                logger.error("Could not read workout reconciliation", metadata: [
                    "error": .string(String(describing: error))
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Workout reconciliation is temporarily unavailable.")
            }
        }

        // `pl-monitoring`: one authenticated report an external monitor pages
        // on, evaluating every signal the runbook's §9 otherwise tells an
        // operator to check by hand. Never cached — a monitor must always see
        // this instant's state, never a stale one an intermediary held on to.
        router.get("/health/report") { request, _ -> Response in
            func uncached(_ response: Response) -> Response {
                var response = response
                response.headers[.cacheControl] = "no-store"
                return response
            }

            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return uncached(apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route."))
            }
            guard let monitoring else {
                return uncached(apiError(.serviceUnavailable, code: "monitoring_unavailable",
                    message: "Monitoring is temporarily unavailable."))
            }

            let instant = now()
            let report: MonitoringReportPayload
            do {
                var measurements = try await monitoring.measure(
                    at: instant, for: try currentUser.user(origin: .apiRequest)
                )
                // The store bakes its own `reconciliationIntervalSeconds` in
                // at construction time, before this composition has decided
                // whether the service it describes was ever actually built
                // (fixer pass M3): a positive interval with no fetch closure
                // supplied builds no service at all, and this signal must
                // not wait forever for a pass that can never happen.
                if !reconciliationConfigured {
                    measurements.reconciliationIntervalSeconds = nil
                }
                report = MonitoringEvaluator.evaluate(
                    measurements: measurements, thresholds: monitoringThresholds, now: instant
                )
            } catch {
                // A store fault must not crash the route or answer a bare
                // 500 (Decision 2): report it as a critical signal instead,
                // with the error's kind in `note`.
                logger.error("Could not gather monitoring measurements", metadata: [
                    "error": .string(String(describing: error))
                ])
                report = MonitoringEvaluator.unavailable(
                    thresholds: monitoringThresholds,
                    now: instant,
                    errorKind: String(describing: type(of: error))
                )
            }

            // Decision 4's log cadence: nothing at `ok`, `warn` at most once
            // per signal per `warnLogIntervalSeconds`, `critical` every call.
            switch report.status {
            case .ok:
                break
            case .warn:
                let warnSignalIDs = report.signals.filter { $0.status == .warn }.map(\.id)
                let eligible = await monitoringWarnLogGate.eligibleForLogging(
                    warnSignalIDs, at: instant, interval: monitoringThresholds.warnLogIntervalSeconds
                )
                if !eligible.isEmpty {
                    logger.warning("Monitoring report has warning signals", metadata: [
                        "signals": .string(eligible.map(\.rawValue).sorted().joined(separator: ","))
                    ])
                }
            case .critical:
                let criticalSignalIDs = report.signals
                    .filter { $0.status == .critical }
                    .map(\.id.rawValue)
                    .sorted()
                logger.error("Monitoring report is critical", metadata: [
                    "signals": .string(criticalSignalIDs.joined(separator: ","))
                ])
            }

            let status: HTTPResponse.Status = report.status == .critical ? .serviceUnavailable : .ok
            return uncached(try apiJSONResponse(status, report))
        }

        router.get("/equipment") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let equipment else {
                return Response(status: .serviceUnavailable)
            }
            do {
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(
                    try await equipment.state(for: currentUser.user(origin: .apiRequest))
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

        router.put("/equipment/slots/:slot") { request, context -> Response in
            guard appWriteAPIKey != nil, let equipment else {
                return Response(status: .serviceUnavailable)
            }
            guard appAuthenticator.verify(
                scope: .appWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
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
                    for: currentUser.user(origin: .apiRequest)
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
                }
            } catch {
                logger.error("Could not update equipment slot", metadata: [
                    "slot": .string(slot.rawValue),
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        router.post("/equipment/copies/:copyID/discard") { request, context -> Response in
            guard appWriteAPIKey != nil, let equipment else {
                return Response(status: .serviceUnavailable)
            }
            guard appAuthenticator.verify(
                scope: .appWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let copyID = context.parameters.get("copyID") else {
                return Response(status: .notFound)
            }

            do {
                switch try await equipment.discard(
                    copyID: copyID,
                    at: now(),
                    for: currentUser.user(origin: .apiRequest)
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

        router.get("/energy/workout-debits") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }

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
                    for: try currentUser.user(origin: .apiRequest)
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
        router.get("/energy/workout-cost-revisions") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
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
                    after: after, limit: limit, for: try currentUser.user(origin: .apiRequest))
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

        router.get("/energy/xp-challenges") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
            }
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
                    for: try currentUser.user(origin: .apiRequest)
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

        router.put("/energy/snapshots/:snapshotID") { request, context -> Response in
            guard appWriteAPIKey != nil, let energySnapshots else { return Response(status: .serviceUnavailable) }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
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
                    for: try currentUser.user(origin: .apiRequest))
                switch result {
                case .stored(let receipt), .duplicate(let receipt):
                    return Response(status: .ok, headers: [.contentType: "application/json"],
                        body: .init(byteBuffer: ByteBuffer(data: try APIJSONCoding.encode(receipt))))
                case .conflict:
                    logger.warning("Energy snapshot rejected", metadata: ["reason": "conflict"])
                    return Response(status: .conflict)
                case .invalid:
                    return Response(status: .badRequest)
                }
            } catch {
                logger.error("Could not store Energy snapshot")
                return Response(status: .serviceUnavailable)
            }
        }

        router.put("/energy/workouts/:workoutID/xp-finalisation") { request, context -> Response in
            guard appWriteAPIKey != nil, let workoutEnergyXP else {
                return Response(status: .serviceUnavailable)
            }
            guard appAuthenticator.verify(
                scope: .appWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return Response(status: .unauthorized)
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
                    for: try currentUser.user(origin: .apiRequest)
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

        router.get("/outcomes") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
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
                            for: try currentUser.user(origin: .apiRequest)
                        )
                    ), kinetics: request.headers[.init("X-Ironroad-Kinetics")!] == "1"
                )
            } catch {
                logger.error("Could not read unseen workout outcomes")
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
        }

        router.get("/outcomes/:eventID") { request, context -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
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
                let user = try currentUser.user(origin: .apiRequest)
                if let outcome = try await workoutOutcomes.outcome(eventID: eventID, for: user) {
                    return try apiJSONResponse(.ok, outcome, kinetics: request.headers[.init("X-Ironroad-Kinetics")!] == "1")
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

        router.post("/outcomes/:eventID/seen") { request, context -> Response in
            // Unconfigured before authenticated: an operator who forgot to
            // set the notification-write key must see 503, never a caller's
            // credential reported as wrong.
            guard notificationWriteAPIKey != nil, let workoutOutcomes else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The outcome service is temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .notificationWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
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
                let user = try currentUser.user(origin: .apiRequest)
                let seenAt = now()
                if let outcome = try await workoutOutcomes.markSeen(eventID: eventID, at: seenAt, for: user) {
                    return try apiJSONResponse(.ok, outcome, kinetics: request.headers[.init("X-Ironroad-Kinetics")!] == "1")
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

        router.get("/notification-preferences") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let notificationPreferences else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
            do {
                return try apiJSONResponse(
                    .ok,
                    try await notificationPreferences.current(
                        for: try currentUser.user(origin: .apiRequest)
                    )
                )
            } catch {
                logger.error("Could not read notification preferences")
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
        }

        router.put("/notification-preferences") { request, _ -> Response in
            guard appWriteAPIKey != nil, let notificationPreferences else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .appWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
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
                    for: try currentUser.user(origin: .apiRequest)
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
        router.get("/devices/:installationID/push") { request, context -> Response in
            guard notificationWriteAPIKey != nil, let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .notificationWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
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
                guard let status = try await devicePushRegistrations.status(
                    installationID: installationID,
                    platform: platform,
                    for: try currentUser.user(origin: .apiRequest)
                ) else {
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

        router.put("/devices/:installationID/push") { request, context -> Response in
            guard notificationWriteAPIKey != nil, let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .notificationWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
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
                    for: try currentUser.user(origin: .apiRequest)
                )
                switch result {
                case .updated(let registration):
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

        router.delete("/devices/:installationID/push") { request, context -> Response in
            guard notificationWriteAPIKey != nil, let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .notificationWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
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
                    for: try currentUser.user(origin: .apiRequest)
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
        router.put("/devices/:installationID/timezone") { request, context -> Response in
            guard notificationWriteAPIKey != nil, let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .notificationWrite,
                header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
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
                    for: try currentUser.user(origin: .apiRequest)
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

        router.get("/watch/character") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "Read authentication required.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                let values = try await levels(for: user)
                let maximum = CombatStatistics.project(
                    levelsBySkill: values, weapon: nil, bodyMassKilograms: try await fightBodyMass(for: user)
                ).hitPoints
                let openFight = try await fights?.hasOpenFight(for: user)
                return try apiJSONResponse(.ok, WatchCharacterPayload(
                    currentHitPoints: openFight == false ? maximum : nil,
                    maximumHitPoints: maximum,
                    combatLevel: HeadlineNumbers.powerLevel(levelsBySkill: values), sampledAt: now()))
            } catch {
                return apiError(.serviceUnavailable, code: "service_unavailable", message: "Character state is unavailable.")
            }
        }

        @Sendable func fightTicketPayload(_ ticket: FightTicket) -> FightTicketPayload {
            FightTicketPayload(fightID: ticket.fightID, seed: SeedHex.encode(ticket.input.seed),
                               input: ticket.input, species: ticket.species)
        }

        // The rules a new fight or preview may use: the newest this phone's
        // engine can play. A build from before rules v3 sends no header and
        // gets v2, which is all it can replay.
        @Sendable func clientFightRules(_ request: Request) -> CombatRules? {
            CombatRules.forClient(
                maximumVersion: request.headers[.init(CombatRules.clientVersionHeader)!].flatMap { Int($0) }
            )
        }

        @Sendable func rulesUnsupported() -> Response {
            apiError(.badRequest, code: "rules_unsupported",
                message: "This app cannot play the fight rules this server supports. Update the app.")
        }

        router.post("/fights") { request, _ -> Response in
            guard appWriteAPIKey != nil, let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let rules = clientFightRules(request) else { return rulesUnsupported() }
            do {
                let data = try await collectFightBody(request)
                let open = try decodeExactJSON(FightOpenRequest.self, from: data, keys: ["speciesID"])
                let user = try currentUser.user(origin: .apiRequest)
                switch try await fights.open(
                    speciesID: SpeciesID(rawValue: open.speciesID),
                    levelsBySkill: try await levels(for: user),
                    bodyMassKilograms: try await fightBodyMass(for: user), rules: rules,
                    seed: seedGenerator(), at: now(), for: user
                ) {
                case .opened(let ticket):
                    return try apiJSONResponse(.created, fightTicketPayload(ticket))
                case .unknownSpecies:
                    return apiError(.notFound, code: "species_not_found", message: "No such species.")
                case .encounterOpen(let ticket):
                    // Decision 10: no second encounter while one is open. A
                    // build from before this rule neither sends the header nor
                    // knows a 409 here, so it would be stranded behind an
                    // encounter it cannot see; it is handed the open one back
                    // instead, the same resume and never a new seed.
                    guard request.headers[.init("X-Ironroad-Encounters")!] == "1" else {
                        return try apiJSONResponse(.ok, fightTicketPayload(ticket))
                    }
                    return apiError(.conflict, code: "encounter_open",
                        message: "Finish the fight that is still open first.")
                case .bossDefeated:
                    // 410, not 409: this never clears, and installed phones
                    // read any 409 here as an encounter to go and resume.
                    return apiError(.gone, code: "boss_defeated",
                        message: "You have already beaten this boss.")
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

        router.post("/fights/:fightID/plays") { request, context -> Response in
            guard appWriteAPIKey != nil, let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let fightID = context.parameters.get("fightID").flatMap({ Int64($0) }) else {
                return apiError(.notFound, code: "fight_not_found", message: "No such fight.")
            }
            do {
                let data = try await collectFightBody(request)
                // Not decodeExactJSON: its duplicate-key scan is document-wide,
                // and a play list repeats "play" many times by design.
                let submit = try decodeFightJSON(
                    FightSubmitRequest.self, from: data, keys: ["plays", "fingerprint"]
                )
                let user = try currentUser.user(origin: .apiRequest)
                switch try await fights.submit(
                    fightID: fightID, plays: submit.plays, fingerprint: submit.fingerprint,
                    at: now(), for: user
                ) {
                case .accepted(let result):
                    return try apiJSONResponse(.ok, result)
                case .rejected(.notFound):
                    return apiError(.notFound, code: "fight_not_found", message: "No such fight.")
                case .rejected(.alreadySubmitted):
                    return apiError(.conflict, code: "fight_already_submitted",
                        message: "This fight has already been played.")
                case .rejected(.invalidPlays):
                    return apiError(.badRequest, code: "invalid_plays",
                        message: "The plays do not play out to an ending.")
                case .rejected(.replayMismatch):
                    return apiError(.unprocessableContent, code: "replay_mismatch",
                        message: "The server's replay disagrees with the submitted fight.")
                case .rejected(.staleRules):
                    return apiError(.gone, code: "fight_rules_retired",
                        message: "This fight was opened under retired rules. Open a new one.")
                case .rejected(.abandoned):
                    return apiError(.gone, code: "fight_abandoned",
                        message: "This fight was closed without a result. Open a new one.")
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
        router.get("/fights/open") { request, _ -> Response in
            guard appWriteAPIKey != nil, let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            do {
                guard let ticket = try await fights.openEncounter(
                    for: try currentUser.user(origin: .apiRequest)
                ) else {
                    return apiError(.notFound, code: "no_open_encounter", message: "No fight is open.")
                }
                return try apiJSONResponse(.ok, fightTicketPayload(ticket))
            } catch {
                logger.error("Could not read the open fight", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        // The encounter card before the player commits: no seed, nothing written.
        router.get("/fights/preview/:speciesID") { request, context -> Response in
            guard appAuthenticator.verify(
                scope: .read, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard let speciesID = context.parameters.get("speciesID") else {
                return apiError(.notFound, code: "species_not_found", message: "No such species.")
            }
            guard let rules = clientFightRules(request) else { return rulesUnsupported() }
            do {
                let user = try currentUser.user(origin: .apiRequest)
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

        router.get("/fights/records") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            do {
                let records = try await fights.records(for: try currentUser.user(origin: .apiRequest))
                return try apiJSONResponse(.ok, Compendium.build(records: records))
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
        router.post("/bag/mix") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "Item write access is required.")
            }
            guard appWriteAPIKey != nil, canMix, let mixing else {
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
                switch try await mixing.mix(action, at: now(), for: currentUser.user(origin: .apiRequest)) {
                case .mixed(let reply):
                    return try apiJSONResponse(.ok, ItemMixResponse(bag: reply.bag.withMixingAvailable(true),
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

        router.post("/bag/drink") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "Item write access is required.")
            }
            guard appWriteAPIKey != nil, canMix, let drinking else {
                return apiError(.serviceUnavailable, code: "drinking_unavailable", message: "Drinking is not available yet.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let action = try decodeExactJSON(ItemDrinkRequest.self, from: data, keys: ["requestID", "itemID"])
                guard UUID(uuidString: action.requestID) != nil,
                    !action.itemID.rawValue.isEmpty, action.itemID.rawValue.utf8.count <= 128 else {
                    return apiError(.badRequest, code: "invalid_request", message: "The drinking request is invalid.")
                }
                switch try await drinking.drink(action, at: now(), for: currentUser.user(origin: .apiRequest)) {
                case .drunk(let reply):
                    return try apiJSONResponse(.ok, ItemDrinkResponse(bag: reply.bag.withMixingAvailable(true),
                        itemID: reply.itemID, message: reply.message, duplicate: reply.duplicate))
                case .noEffect:
                    return apiError(.badRequest, code: "drink_has_no_effect",
                        message: "Drinking that does nothing, so it stays in your bag.")
                case .alreadyWaiting:
                    return apiError(.conflict, code: "boost_already_waiting", message: ItemDrinking.alreadyWaitingMessage)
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

        router.get("/bag") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let bag else { return bagUnavailable() }
            do {
                return try apiJSONResponse(.ok, try await bag.bag(for: try currentUser.user(origin: .apiRequest)).withMixingAvailable(canMix))
            } catch {
                logger.error("Could not read the bag", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        router.put("/bag/worn/:slot") { request, context -> Response in
            guard appWriteAPIKey != nil, let bag else { return bagUnavailable() }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let slot = context.parameters.get("slot").flatMap(WornSlot.init(rawValue:)) else {
                return apiError(.notFound, code: "slot_not_found", message: "No such slot.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(WornSlotUpdateRequest.self, from: data, keys: ["itemID"])
                let user = try currentUser.user(origin: .apiRequest)
                let levelsBySkill = try await wearLevels(for: user)
                switch try await bag.wear(
                    itemID: update.itemID.map { ItemID(rawValue: $0) }, slot: slot,
                    levelsBySkill: levelsBySkill, at: now(), for: user
                ) {
                case .updated(let payload):
                    return try apiJSONResponse(.ok, payload.withMixingAvailable(canMix))
                case .unknownItem:
                    return apiError(.notFound, code: "item_not_found", message: "No such item.")
                case .notOwned:
                    return apiError(.conflict, code: "item_not_owned", message: "That item is not in your inventory.")
                case .wrongSlot:
                    return apiError(.badRequest, code: "wrong_slot", message: "That item does not fit this slot.")
                case .requirementNotMet(let requirement):
                    return apiError(.conflict, code: "requirement_not_met",
                        message: "Needs \(requirement.skill.displayName) \(requirement.level).")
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

        // Saved equipment finds: reads cannot roll or grant anything. Actions
        // use the existing phone write authority; Watch requests relay via phone.
        router.get("/equipment-discoveries") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "Read access is required.")
            }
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
                return try apiJSONResponse(.ok, try await equipmentDiscoveries.list(
                    workoutID: workoutID, unseenOnly: rawUnseen == "true", limit: limit,
                    for: currentUser.user(origin: .apiRequest)))
            } catch {
                logger.error("Could not read equipment finds", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
        router.get("/equipment-discoveries/:id") { request, context -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "Read access is required.")
            }
            guard let equipmentDiscoveries else { return bagUnavailable() }
            guard let id = context.parameters.get("id"), WorkoutOutcomeIdentifiers.isValidEventID(id) else {
                return apiError(.badRequest, code: "invalid_request", message: "The find identifier is invalid.")
            }
            do {
                guard let find = try await equipmentDiscoveries.discovery(id: id, for: currentUser.user(origin: .apiRequest)) else {
                    return apiError(.notFound, code: "find_not_found", message: "This find is unavailable.")
                }
                return try apiJSONResponse(.ok, find)
            } catch {
                logger.error("Could not read equipment find", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
        router.post("/equipment-discoveries/:id/action") { request, context -> Response in
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized", message: "Item write access is required.")
            }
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
                let user = try currentUser.user(origin: .apiRequest)
                let levelsBySkill = try await wearLevels(for: user)
                switch try await equipmentDiscoveries.act(id: id, request: action,
                    levelsBySkill: levelsBySkill, at: now(), for: user) {
                case .applied(let find): return try apiJSONResponse(.ok, find)
                case .notFound: return apiError(.notFound, code: "find_not_found", message: "This find is unavailable.")
                case .notOwned: return apiError(.conflict, code: "item_not_owned", message: "This item is no longer in your inventory.")
                case .requirementNotMet(let requirement):
                    return apiError(.conflict, code: "requirement_not_met", message: "Needs \(requirement.skill.displayName) \(requirement.level).")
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

        router.get("/pile") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let bag else { return bagUnavailable() }
            do {
                return try apiJSONResponse(.ok, try await bag.pile(at: now(), for: try currentUser.user(origin: .apiRequest)))
            } catch {
                logger.error("Could not read the pile", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        router.post("/pile/recover") { request, _ -> Response in
            guard appWriteAPIKey != nil, let bag else { return bagUnavailable() }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            do {
                return try apiJSONResponse(.ok, try await bag.recoverPile(at: now(), for: try currentUser.user(origin: .apiRequest)))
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
        router.post("/bag/lamps/spend") { request, _ -> Response in
            guard appWriteAPIKey != nil, let lamps else { return lampsUnavailable() }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let spend = try decodeExactJSON(
                    LampSpendRequest.self, from: data, keys: ["requestID", "itemID", "skill", "quantity"]
                )
                guard LampSpendConstants.isValidRequestID(spend.requestID) else {
                    return apiError(.badRequest, code: "lamp_request_invalid",
                        message: "requestID must be a lowercase UUID prefixed with 'lamp-'.", reason: "requestID")
                }
                switch try await lamps.spend(spend, at: now(), for: try currentUser.user(origin: .apiRequest)) {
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

        @Sendable func journeyUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "The journey is temporarily unavailable.")
        }

        router.get("/journey") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let journey else { return journeyUnavailable() }
            do {
                return try apiJSONResponse(
                    .ok, try await journey.state(for: try currentUser.user(origin: .apiRequest))
                )
            } catch {
                logger.error("Could not read the journey", metadata: ["error": .string(String(describing: error))])
                return journeyUnavailable()
            }
        }

        router.post("/journey/spend") { request, _ -> Response in
            guard appWriteAPIKey != nil, let journey else { return journeyUnavailable() }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let spend = try decodeExactJSON(
                    JourneySpendRequest.self, from: data,
                    keys: ["regionID", "toLeg", "ordinal"], optionalKeys: ["fromLeg"]
                )
                let user = try currentUser.user(origin: .apiRequest)
                switch try await journey.spend(
                    regionID: spend.regionID, fromLeg: spend.fromLeg, toLeg: spend.toLeg,
                    ordinal: spend.ordinal, at: now(), for: user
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

        router.get("/body-mass") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                                message: "The supplied credential is not authorised for this route.")
            }
            guard let bodyMass else { return bodyMassUnavailable() }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try await apiJSONResponse(.ok, bodyMass.state(at: now(), for: user))
            } catch {
                logger.error("Could not read body-mass state")
                return bodyMassUnavailable()
            }
        }

        router.post("/body-mass") { request, _ -> Response in
            guard appWriteAPIKey != nil, let bodyMass else { return bodyMassUnavailable() }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                                message: "The supplied credential is not authorised for this route.")
            }
            let receivedAt = now()
            do {
                let data = try await collectBodyMassBody(request)
                let reading = try decodeExactJSON(BodyMassReadingRequest.self, from: data,
                                                 keys: ["readingID", "kilograms", "measuredAt", "source"])
                try BodyMassReadings.validate(reading, now: receivedAt)
                let user = try currentUser.user(origin: .apiRequest)
                switch try await bodyMass.record(reading, receivedAt: receivedAt, for: user) {
                case .recorded(let receipt), .duplicate(let receipt):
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
                     message: "Decay pause is temporarily unavailable.")
        }

        router.get("/decay/pause") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                                message: "The supplied credential is not authorised for this route.")
            }
            guard let decayPause else { return decayPauseUnavailable() }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try await apiJSONResponse(.ok, decayPause.state(at: now(), for: user))
            } catch {
                logger.error("Could not read decay pause state")
                return decayPauseUnavailable()
            }
        }

        router.post("/decay/pause") { request, _ -> Response in
            guard appWriteAPIKey != nil, let decayPause else { return decayPauseUnavailable() }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                                message: "The supplied credential is not authorised for this route.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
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

        router.post("/decay/pause/end") { request, _ -> Response in
            guard appWriteAPIKey != nil, let decayPause else { return decayPauseUnavailable() }
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                                message: "The supplied credential is not authorised for this route.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try await apiJSONResponse(.ok, decayPause.end(at: now(), for: user))
            } catch {
                logger.error("Could not end a decay pause")
                return decayPauseUnavailable()
            }
        }

        // HealthKit XP for the four skills lifting never scores: the phone
        // computes it on-device (raw Health data never reaches here) and
        // submits the finished figure, idempotent on its own `awardID`.
        // `DerivedAwards.validate` is the one gate — registry, bounds and
        // skew — before the store ever sees the request.
        router.post("/awards/derived") { request, _ -> Response in
            guard appWriteAPIKey != nil, let derivedAwards else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Derived awards are temporarily unavailable.")
            }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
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
                    keys: ["awardID", "source", "skill", "xp", "occurredAt", "formulaVersion"]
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
                let user = try currentUser.user(origin: .apiRequest)
                func receipt(duplicate: Bool, totals: SkillTotals) -> DerivedAwardReceiptPayload {
                    DerivedAwardReceiptPayload(
                        awardID: award.awardID, source: award.source, skill: award.skill,
                        xp: award.xp, occurredAt: award.occurredAt,
                        formulaVersion: award.formulaVersion, duplicate: duplicate,
                        skillAfter: SkillPayload(totals: totals)
                    )
                }
                switch try await derivedAwards.record(
                    award, source: source, receivedAt: receivedAt,
                    scoringVersion: ScoringVersion.current.id, for: user
                ) {
                case .recorded(let totals):
                    return try apiJSONResponse(.ok, receipt(duplicate: false, totals: totals))
                case .duplicate(let totals):
                    return try apiJSONResponse(.ok, receipt(duplicate: true, totals: totals))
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

        // Stage 3 (D6): the phone's Health workout summary. Off unless both
        // `ACTIVITY_SCORING_ENABLED` and the store are present, entirely
        // independent of the phone's own `ScoringVersion.current.activity`
        // gate — the phone stays on `/awards/derived` at v5 regardless.
        router.post("/activities/health") { request, _ -> Response in
            guard activityScoringEnabled, let healthActivities, appWriteAPIKey != nil else {
                return healthActivityUnavailable()
            }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            let receivedAt = now()
            do {
                let data = try await collectHealthActivityBody(request)
                let submission = try decodeSubsetJSON(
                    HealthActivitySubmission.self, from: data, allowedKeys: Set(HealthActivities.keys)
                )
                let record: ActivityRecord
                do {
                    record = try HealthActivities.validate(submission, now: receivedAt)
                } catch let reason as HealthActivityValidationError {
                    return apiError(.badRequest, code: "health_activity_invalid",
                        message: healthActivityInvalidMessage(reason),
                        reason: healthActivityInvalidReason(reason))
                }
                let user = try currentUser.user(origin: .apiRequest)
                switch try await healthActivities.record(submission, record: record, receivedAt: receivedAt, for: user) {
                case .recorded(let receipt):
                    return try apiJSONResponse(.ok, receipt)
                case .duplicate(let receipt):
                    return try apiJSONResponse(.ok, receipt)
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
        router.post("/activities/questions/:recordID/answer") { request, context -> Response in
            guard activityScoringEnabled, let activityAnswers, appWriteAPIKey != nil else {
                return activityAnswerUnavailable()
            }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let recordID = context.parameters.get("recordID"), !recordID.isEmpty else {
                return apiError(.notFound, code: "activity_question_not_found", message: "No such activity question.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let answerRequest = try decodeExactJSON(ActivityAnswerRequest.self, from: data, keys: ["answer"])
                let user = try currentUser.user(origin: .apiRequest)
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

        router.get("/shop") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let shop else { return shopUnavailable() }
            do {
                return try apiJSONResponse(
                    .ok, try await shop.stock(at: now(), for: try currentUser.user(origin: .apiRequest))
                )
            } catch {
                logger.error("Could not read the shop", metadata: ["error": .string(String(describing: error))])
                return shopUnavailable()
            }
        }

        // Selling and buying share one request shape (Decision 5 of
        // `docs/superpowers/plans/2026-09-06-coins-and-shop.md`) and one
        // idempotency contract: the same `transactionID` and the same
        // `{kind, itemID, quantity}` replays `200` with `duplicate: true`;
        // the same id under a different body is `409
        // shop_transaction_conflict`. Only the refusal-code mapping differs
        // between the two verbs (Decisions 3 and 4), so that alone is split
        // into `sellRefusalResponse`/`buyRefusalResponse` below.
        router.post("/shop/sell") { request, _ -> Response in
            guard appWriteAPIKey != nil, let shop else { return shopUnavailable() }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            do {
                let data = try await collectShopBody(request)
                let transaction = try decodeExactJSON(
                    ShopTransactionRequest.self, from: data,
                    keys: ["transactionID", "itemID", "quantity"]
                )
                guard matchesShopTransactionIDPattern(transaction.transactionID) else {
                    return apiError(.badRequest, code: "shop_request_invalid",
                        message: "transactionID must be a lowercase UUID prefixed with 'shop-'.",
                        reason: "transactionID")
                }
                switch try await shop.sell(
                    transaction, at: now(), for: try currentUser.user(origin: .apiRequest)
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

        router.post("/shop/buy") { request, _ -> Response in
            guard appWriteAPIKey != nil, let shop else { return shopUnavailable() }
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            do {
                let data = try await collectShopBody(request)
                let transaction = try decodeExactJSON(
                    ShopTransactionRequest.self, from: data,
                    keys: ["transactionID", "itemID", "quantity"]
                )
                guard matchesShopTransactionIDPattern(transaction.transactionID) else {
                    return apiError(.badRequest, code: "shop_request_invalid",
                        message: "transactionID must be a lowercase UUID prefixed with 'shop-'.",
                        reason: "transactionID")
                }
                switch try await shop.buy(
                    transaction, at: now(), for: try currentUser.user(origin: .apiRequest)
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
/// `.insufficientCoins` are buy-only and never reach here, but the switch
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
    case .isCoins:
        return apiError(.conflict, code: "shop_refuses",
            message: "Coins cannot be sold.", reason: "is_coins")
    case .worn:
        return apiError(.conflict, code: "shop_refuses",
            message: "A worn item cannot be sold.", reason: "worn")
    case .ledgerSide:
        return apiError(.conflict, code: "shop_refuses",
            message: "This item cannot be sold.", reason: "ledger_side")
    case .insufficientHeld:
        return apiError(.conflict, code: "shop_refuses",
            message: "Not enough of that item is held.", reason: "insufficient_held")
    case .heldForOpenFight:
        return apiError(.conflict, code: "shop_refuses",
            message: "That is packed for the fight still open. Finish it first.", reason: "held_for_open_fight")
    case .coinsRetired:
        return shopClosedResponse()
    case .notInStock, .insufficientCoins:
        // Unreachable: `ShopStore.sell` never returns either case. Kept only
        // so the switch stays exhaustive; the reason is neutral rather than
        // borrowing another case's meaning, which `"unknown_item"` would.
        return apiError(.conflict, code: "shop_refuses",
            message: "That item cannot be sold.", reason: "refused")
    }
}

/// Coins are retired (Ollie, 24 Sep): `SQLiteShopStore.sell`/`.buy` refuse
/// with `.coinsRetired` before touching the ledger, for both verbs, so both
/// refusal-response functions share this one wire shape.
private func shopClosedResponse() -> Response {
    apiError(.conflict, code: "shop_closed",
        message: "The shop is closed. Coins are retired.", reason: "coins_retired")
}

/// Decision 4's two named buy refusals. `.isCoins`, `.worn`,
/// `.ledgerSide` and `.insufficientHeld` are sell-only and never reach
/// here; an unrecognised item id is reported the same as one simply absent
/// from today's stock, since both describe "you cannot buy that", the one
/// buy-side question Decision 4 asks.
private func buyRefusalResponse(_ refusal: ShopTransactionRefusal) -> Response {
    switch refusal {
    case .invalidQuantity:
        return apiError(.badRequest, code: "shop_request_invalid",
            message: "quantity must be at least 1.", reason: "quantity")
    case .notInStock, .unknownItem:
        return apiError(.conflict, code: "not_in_stock",
            message: "That item is not in today's stock.")
    case .insufficientCoins:
        return apiError(.conflict, code: "insufficient_coins",
            message: "Not enough coins for that purchase.")
    case .coinsRetired:
        return shopClosedResponse()
    case .isCoins, .worn, .ledgerSide, .insufficientHeld, .heldForOpenFight:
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
    }
}

/// Exact top-level keys, then normal decoding. The duplicate-key scan inside
/// `validateJSONShape` is document-wide and cannot be used on a choice list,
/// whose objects repeat the same key by design; every other structural check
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
    try validateJSONShape(data, allowingDuplicateKeys: true)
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
    optionalKeys: Set<String> = []
) throws -> Value {
    try validateJSONShape(data)
    guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          Set(object.keys).subtracting(optionalKeys) == keys else {
        throw StrictJSONError.invalid
    }
    return try APIJSONCoding.decode(type, from: data)
}

/// JSONDecoder accepts duplicate object keys. Mutation contracts do not: an
/// intermediary and the server could otherwise disagree about which revision
/// or token won. This scanner canonicalises escaped key strings, rejects any
/// duplicate in the small mutation document, and pins nesting depth before
/// normal decoding validates the grammar and types. `allowingDuplicateKeys`
/// skips only the duplicate-key accumulation, for callers (a fight's choice
/// list) whose objects repeat the same key by design; every other check,
/// including the depth pin, still applies.
private func validateJSONShape(
    _ data: Data, maximumDepth: Int = 8, allowingDuplicateKeys: Bool = false
) throws {
    let bytes = Array(data)
    var index = 0
    var depth = 0
    var keys = Set<String>()

    while index < bytes.count {
        switch bytes[index] {
        case 0x7B, 0x5B: // { [
            depth += 1
            guard depth <= maximumDepth else { throw StrictJSONError.invalid }
            index += 1
        case 0x7D, 0x5D: // } ]
            depth -= 1
            guard depth >= 0 else { throw StrictJSONError.invalid }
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
                guard allowingDuplicateKeys || keys.insert(key).inserted else {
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
    kinetics: Bool = true
) throws -> Response {
    let encoder = APIJSONCoding.makeEncoder()
    encoder.userInfo[Kinetics.omitFromOutcomeEncoding] = !kinetics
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
