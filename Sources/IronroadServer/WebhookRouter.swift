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

    public static func build(
        ingest: WebhookIngestService,
        webhookPath: String,
        xpStore: any SkillXPStore,
        readAPIKey: String,
        appWriteAPIKey: String? = nil,
        workoutHistory: (any WorkoutHistoryStore)? = nil,
        workoutHistoryConstants: WorkoutHistoryConstants = .default,
        skillLedger: (any SkillLedgerStore)? = nil,
        skillLedgerConstants: SkillLedgerConstants = .default,
        equipment: (any EquipmentStore)? = nil,
        // The one place a request's account is decided. Defaulted because
        // there is exactly one resolver today; when accounts exist this
        // becomes a required argument rather than a new code path.
        currentUser: any CurrentUserResolving = SingleOwnerUserResolver(),
        workoutEnergyDebits: (any WorkoutEnergyDebitStore)? = nil,
        workoutEnergyDebitConstants: WorkoutEnergyDebitConstants = .default,
        workoutEnergyXP: (any WorkoutEnergyXPStore)? = nil,
        workoutEnergyXPConstants: WorkoutEnergyXPConstants = .default,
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
        let readAuthenticator = WebhookAuthenticator(expectedHeader: readAPIKey)
        let writeAuthenticator = appWriteAPIKey.map(
            WebhookAuthenticator.init(expectedHeader:)
        )
        router.get("/skills") { request, _ -> Response in
            guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }

            let totals: [SkillTotals]
            do {
                totals = try await xpStore.totals(for: try currentUser.user(origin: .apiRequest))
            } catch {
                logger.error("Could not read skill totals", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }

            var buffer = ByteBuffer()
            try buffer.writeJSONEncodable(SkillsPayload(totals: totals))
            return Response(
                status: .ok,
                headers: [.contentType: "application/json"],
                body: .init(byteBuffer: buffer)
            )
        }

        router.get("/skills/:skill/ledger") { request, context -> Response in
            guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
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
                let page = try await skillLedger.entries(
                    for: skill,
                    awardLimit: requestedLimit,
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
                    hasMore: page.hasMore
                )
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(payload)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read skill ledger", metadata: [
                    "skill": .string(skill.rawValue),
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        router.get("/workouts") { request, _ -> Response in
            guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let workoutHistory else {
                return Response(status: .serviceUnavailable)
            }

            do {
                let workouts = try await workoutHistory.recentWorkouts(
                    limit: workoutHistoryConstants.recentWorkoutLimit,
                    for: try currentUser.user(origin: .apiRequest)
                )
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

        router.get("/workouts/:workoutID") { request, context -> Response in
            guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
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

            do {
                guard let workout = try await workoutHistory.workout(
                    id: workoutID,
                    for: try currentUser.user(origin: .apiRequest)
                ) else {
                    return Response(status: .notFound)
                }
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(workout)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read workout detail", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        router.get("/equipment") { request, _ -> Response in
            guard readAuthenticator.verify(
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
            guard let writeAuthenticator, let equipment else {
                return Response(status: .serviceUnavailable)
            }
            guard writeAuthenticator.verify(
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

        router.get("/energy/workout-debits") { request, _ -> Response in
            guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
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

        router.get("/energy/xp-challenges") { request, _ -> Response in
            guard readAuthenticator.verify(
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

        router.put("/energy/workouts/:workoutID/xp-finalisation") { request, context -> Response in
            guard let writeAuthenticator, let workoutEnergyXP else {
                return Response(status: .serviceUnavailable)
            }
            guard writeAuthenticator.verify(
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
