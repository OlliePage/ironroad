import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    /// The largest plan update body: a plan's overrides.
    public static let maximumXPForecastBodyBytes = 32 * 1_024

    /// The XP Forecast routes (`pr-xp-forecast-api`). Reads use the read
    /// key; anything that writes (plans, a library refresh) needs the app
    /// write key. Every route is scoped to the resolved user and answers 503
    /// while the forecast is switched off (`IRONROAD_XP_FORECAST`).
    ///
    /// Dates are RFC 3339 (`APIJSONCoding`). `timeZone` is the player's IANA
    /// display zone; `energy` is today's Energy tier as the phone knows it
    /// (`freshLegs`, `normal`, `lowEnergy`, `exhausted`), used only as a
    /// labelled assumption and never written anywhere.
    static func registerXPForecastRoutes(
        on router: Router<BasicRequestContext>,
        service: XPForecastService?,
        enabled: Bool,
        authenticator: AppAuthenticator,
        writeConfigured: Bool,
        currentUser: any CurrentUserResolving,
        logger: Logger
    ) {
        @Sendable func unavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                     message: "The XP forecast is temporarily unavailable.")
        }
        @Sendable func unauthorised() -> Response {
            apiError(.unauthorized, code: "unauthorized",
                     message: "The supplied credential is not authorised for this route.")
        }
        @Sendable func gate(_ request: Request, scope: AppAuthenticator.Scope) -> (Response?, XPForecastService?) {
            guard enabled, let service, scope != .appWrite || writeConfigured else { return (unavailable(), nil) }
            guard authenticator.verify(scope: scope, header: request.headers[.authorization]) == .authenticated else {
                return (unauthorised(), nil)
            }
            return (nil, service)
        }
        @Sendable func failure(_ error: any Error, _ what: String) -> Response {
            switch error {
            case XPForecastServiceError.invalidRequest(let field):
                return apiError(.badRequest, code: "invalid_request", message: "The request is not valid.", reason: field)
            case XPForecastServiceError.planNotFound:
                return apiError(.notFound, code: "plan_not_found", message: "That plan was not found.")
            case XPForecastServiceError.routineNotFound:
                return apiError(.notFound, code: "routine_not_found", message: "That routine is not in your routines.")
            case XPForecastServiceError.pastSessionNotFound:
                return apiError(.notFound, code: "past_session_not_found",
                                message: "That session is not one of your recent sessions.")
            case XPForecastServiceError.libraryUnavailable(let problem):
                return apiError(.conflict, code: "library_unavailable",
                                message: "Your routines have not been read yet.", reason: problem?.rawValue)
            case XPForecastServiceError.tooManyPlans:
                return apiError(.conflict, code: "too_many_plans", message: "There are too many saved plans.")
            case StrictJSONError.invalid, is DecodingError:
                return apiError(.badRequest, code: "invalid_request", message: "The request body is not valid.")
            case StrictJSONError.tooLarge:
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request body is too large.")
            default:
                logger.error("XP forecast \(what) failed", metadata: ["error": .string(String(describing: error))])
                return unavailable()
            }
        }

        router.get("/forecast") { request, _ -> Response in
            let (refusal, service) = gate(request, scope: .read)
            guard let service else { return refusal! }
            let query = ForecastQuery(request)
            guard let from = query.date("from"), let to = query.date("to"), let zone = query.string("timeZone") else {
                return apiError(.badRequest, code: "invalid_request", message: "from, to and timeZone are required.")
            }
            guard let energy = query.energy else {
                return apiError(.badRequest, code: "invalid_request", message: "energy is not a known tier.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.forecast(from: from, to: to, timeZone: zone,
                                                                            energy: energy.value, for: user))
            } catch { return failure(error, "read") }
        }

        router.get("/forecast/routines") { request, _ -> Response in
            let (refusal, service) = gate(request, scope: .read)
            guard let service else { return refusal! }
            let query = ForecastQuery(request)
            guard let energy = query.energy else {
                return apiError(.badRequest, code: "invalid_request", message: "energy is not a known tier.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.library(
                    plannedAt: query.date("plannedAt"), weekStart: query.date("weekStart"), weekEnd: query.date("weekEnd"),
                    timeZone: query.string("timeZone") ?? "UTC", energy: energy.value, for: user))
            } catch { return failure(error, "library read") }
        }

        router.post("/forecast/routines/refresh") { request, _ -> Response in
            let (refusal, service) = gate(request, scope: .appWrite)
            guard let service else { return refusal! }
            let query = ForecastQuery(request)
            guard let energy = query.energy else {
                return apiError(.badRequest, code: "invalid_request", message: "energy is not a known tier.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.refreshLibrary(
                    plannedAt: query.date("plannedAt"), weekStart: query.date("weekStart"), weekEnd: query.date("weekEnd"),
                    timeZone: query.string("timeZone") ?? "UTC", energy: energy.value, for: user))
            } catch { return failure(error, "library refresh") }
        }

        router.get("/forecast/routines/:routineID") { request, context -> Response in
            let (refusal, service) = gate(request, scope: .read)
            guard let service else { return refusal! }
            let query = ForecastQuery(request)
            guard let routineID = context.parameters.get("routineID"), let energy = query.energy else {
                return apiError(.badRequest, code: "invalid_request", message: "The request is not valid.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.routineDetail(
                    routineID: routineID, planID: nil, plannedAt: query.date("plannedAt"),
                    timeZone: query.string("timeZone") ?? "UTC", energy: energy.value, for: user))
            } catch { return failure(error, "routine read") }
        }

        // Past sessions to plan again (`tf-planner-repeat`): read-only, the
        // latest of each workout and Health-only activity from the last 90
        // days. Additive: older apps never call it.
        router.get("/forecast/past-sessions") { request, _ -> Response in
            let (refusal, service) = gate(request, scope: .read)
            guard let service else { return refusal! }
            let query = ForecastQuery(request)
            guard let energy = query.energy else {
                return apiError(.badRequest, code: "invalid_request", message: "energy is not a known tier.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.pastSessions(
                    plannedAt: query.date("plannedAt"), weekStart: query.date("weekStart"), weekEnd: query.date("weekEnd"),
                    timeZone: query.string("timeZone") ?? "UTC", energy: energy.value, for: user))
            } catch { return failure(error, "past sessions read") }
        }

        router.get("/forecast/past-sessions/:pastSessionID") { request, context -> Response in
            let (refusal, service) = gate(request, scope: .read)
            guard let service else { return refusal! }
            let query = ForecastQuery(request)
            guard let pastSessionID = context.parameters.get("pastSessionID"), let energy = query.energy else {
                return apiError(.badRequest, code: "invalid_request", message: "The request is not valid.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.routineDetail(
                    routineID: nil, planID: nil, pastSessionID: pastSessionID, plannedAt: query.date("plannedAt"),
                    timeZone: query.string("timeZone") ?? "UTC", energy: energy.value, for: user))
            } catch { return failure(error, "past session read") }
        }

        router.get("/forecast/plans") { request, _ -> Response in
            let (refusal, service) = gate(request, scope: .read)
            guard let service else { return refusal! }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.plans(timeZone: nil, for: user))
            } catch { return failure(error, "plans read") }
        }

        router.get("/forecast/plans/:planID/routine") { request, context -> Response in
            let (refusal, service) = gate(request, scope: .read)
            guard let service else { return refusal! }
            let query = ForecastQuery(request)
            guard let planID = context.parameters.get("planID"), let energy = query.energy else {
                return apiError(.badRequest, code: "invalid_request", message: "The request is not valid.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.routineDetail(
                    routineID: nil, planID: planID, plannedAt: query.date("plannedAt"),
                    timeZone: query.string("timeZone") ?? "UTC", energy: energy.value, for: user))
            } catch { return failure(error, "plan routine read") }
        }

        router.post("/forecast/plans") { request, _ -> Response in
            let (refusal, service) = gate(request, scope: .appWrite)
            guard let service else { return refusal! }
            do {
                let data = try await collectXPForecastBody(request)
                // A routine, or (`tf-planner-repeat`) a past session; never both.
                let body: XPForecastPlanCreateRequest
                do {
                    body = try decodeExactJSON(XPForecastPlanCreateRequest.self, from: data,
                                               keys: ["routineID", "plannedAt", "timeZone"])
                } catch StrictJSONError.invalid {
                    body = try decodeExactJSON(XPForecastPlanCreateRequest.self, from: data,
                                               keys: ["pastSessionID", "plannedAt", "timeZone"])
                }
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.created, try await service.createPlan(body, for: user))
            } catch { return failure(error, "plan create") }
        }

        router.put("/forecast/plans/:planID") { request, context -> Response in
            let (refusal, service) = gate(request, scope: .appWrite)
            guard let service else { return refusal! }
            guard let planID = context.parameters.get("planID") else {
                return apiError(.badRequest, code: "invalid_request", message: "The request is not valid.")
            }
            do {
                let data = try await collectXPForecastBody(request)
                let body = try decodeExactJSON(XPForecastPlanUpdateRequest.self, from: data,
                                               keys: ["plannedAt", "timeZone", "overrides", "refreshSource"])
                let user = try currentUser.user(origin: .apiRequest)
                return try apiJSONResponse(.ok, try await service.updatePlan(id: planID, body, for: user))
            } catch { return failure(error, "plan update") }
        }

        router.delete("/forecast/plans/:planID") { request, context -> Response in
            let (refusal, service) = gate(request, scope: .appWrite)
            guard let service else { return refusal! }
            guard let planID = context.parameters.get("planID") else {
                return apiError(.badRequest, code: "invalid_request", message: "The request is not valid.")
            }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                try await service.deletePlan(id: planID, for: user)
                return Response(status: .noContent)
            } catch { return failure(error, "plan delete") }
        }
    }
}

private func collectXPForecastBody(_ request: Request) async throws -> Data {
    do {
        let buffer = try await request.body.collect(upTo: WebhookRouter.maximumXPForecastBodyBytes)
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

/// Query parameters for the forecast routes. Unknown values are refused
/// rather than defaulted, except a missing Energy tier, which is an explicit
/// "unknown" the forecast labels.
private struct ForecastQuery {
    let parameters: [String: String]

    init(_ request: Request) {
        var parameters: [String: String] = [:]
        for (key, value) in request.uri.queryParameters { parameters[String(key)] = String(value) }
        self.parameters = parameters
    }

    func string(_ key: String) -> String? {
        parameters[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    func date(_ key: String) -> Date? {
        guard let raw = string(key), let data = try? JSONEncoder().encode(raw) else { return nil }
        return try? APIJSONCoding.makeDecoder().decode(Date.self, from: data)
    }

    /// Nil when the value is not a known tier; `.some(nil)` when absent.
    var energy: Box? {
        guard let raw = string("energy") else { return Box(value: nil) }
        return RecoveryEnergyXPTier(rawValue: raw).map { Box(value: $0) }
    }

    struct Box { let value: RecoveryEnergyXPTier? }
}
