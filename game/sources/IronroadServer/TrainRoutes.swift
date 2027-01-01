import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    static func trainUnavailable() -> Response {
        apiError(.serviceUnavailable, code: "service_unavailable", message: "Training is temporarily unavailable.")
    }

    /// The service, for a caller who may use it while one of `parts` is on.
    static func trainService(_ service: TrainService?, openFor parts: Set<TrainPart>, to caller: Caller)
        -> (service: TrainService?, refusal: Response) {
        guard let service, !service.on.isDisjoint(with: parts) else { return (nil, trainUnavailable()) }
        guard parts.contains(where: { service.parts(for: caller.user)[$0] }) else {
            return (nil, apiError(.forbidden, code: "logging_unavailable", message: "You cannot log a workout here yet."))
        }
        return (service, trainUnavailable())
    }

    /// The Train routes: what the tab shows, what a workout starts with, what
    /// each set is priced from, and the workout itself when it is finished.
    /// `IRONROAD_TRAIN_PARTS` switches them on.
    ///
    /// `GET /train` always answers, because the app asks it which parts exist.
    /// The app keeps a finished workout through a 503 or a 403 and sends it again.
    static func registerTrainRoutes(
        on players: PlayerRoutes, service: TrainService?, ingest: WebhookIngestService,
        workoutOutcomes: (any WorkoutOutcomeStore)?, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func invalid(_ field: String? = nil) -> Response {
            apiError(.badRequest, code: "invalid_request", message: "The request is not valid.", reason: field)
        }
        @Sendable func open(_ parts: Set<TrainPart>, to caller: Caller) -> (service: TrainService?, refusal: Response) {
            trainService(service, openFor: parts, to: caller)
        }
        @Sendable func failure(_ error: any Error, _ what: String) -> Response {
            switch error {
            case XPForecastServiceError.invalidRequest(let field): return invalid(field)
            case XPForecastServiceError.routineNotFound:
                return apiError(.notFound, code: "routine_not_found", message: "That routine is not in your routines.")
            case XPForecastServiceError.planNotFound:
                return apiError(.notFound, code: "plan_not_found", message: "That plan was not found.")
            case XPForecastServiceError.pastSessionNotFound:
                return apiError(.notFound, code: "past_session_not_found", message: "That session is not one of your recent sessions.")
            default:
                logger.error("Train \(what) failed", metadata: ["error": .string(String(describing: error))])
                return trainUnavailable()
            }
        }

        if let service, let wagers = service.rookWagers {
            registerRookWagers(on: players, service: service, store: wagers, now: now)
        }

        players.get("/train", .read) { request, _, caller -> Response in
            do {
                guard let service, service.parts(for: caller.user)[.lift] else {
                    return try apiJSONResponse(.ok, TrainHomePayload(
                        schemaVersion: 1, parts: service?.parts(for: caller.user) ?? TrainParts([])))
                }
                let query = ForecastQuery(request)
                guard let energy = query.energy else { return invalid("energy") }
                return try apiJSONResponse(.ok, try await service.home(
                    energy: energy.value, timeZone: query.string("timeZone") ?? "UTC", for: caller.user))
            } catch { return failure(error, "read") }
        }

        players.get("/train/routines/:routineID", .read) { request, context, caller -> Response in
            let (service, refusal) = open([.lift], to: caller)
            guard let service else { return refusal }
            guard let routineID = context.parameters.get("routineID"), let energy = ForecastQuery(request).energy else {
                return invalid()
            }
            do {
                return try apiJSONResponse(.ok, try await service.start(routineID: routineID, energy: energy.value, for: caller.user))
            } catch { return failure(error, "start") }
        }

        // The same for a plan, with the changes made for its day, and for a
        // workout already done.
        players.get("/train/plans/:planID", .read) { request, context, caller -> Response in
            let (service, refusal) = open([.lift], to: caller)
            guard let service else { return refusal }
            guard let planID = context.parameters.get("planID"), let energy = ForecastQuery(request).energy else { return invalid() }
            do {
                return try apiJSONResponse(.ok, try await service.start(planID: planID, energy: energy.value, for: caller.user))
            } catch { return failure(error, "start") }
        }
        players.get("/train/past/:pastSessionID", .read) { request, context, caller -> Response in
            let (service, refusal) = open([.lift], to: caller)
            guard let service else { return refusal }
            // Its colon may be sent as it is or escaped.
            guard let pastSessionID = context.parameters.get("pastSessionID")?.removingPercentEncoding,
                  let energy = ForecastQuery(request).energy else { return invalid() }
            do {
                return try apiJSONResponse(.ok, try await service.start(pastSessionID: pastSessionID, energy: energy.value, for: caller.user))
            } catch { return failure(error, "start") }
        }

        // A run is paid by the player's own figures, so with no exercise named
        // these are for whoever may record one. An exercise is part of a lift.
        players.get("/train/figures", .read) { request, _, caller -> Response in
            let query = ForecastQuery(request)
            let ids = (query.string("ids") ?? "").split(separator: ",").map(String.init)
            let (service, refusal) = open(ids.isEmpty ? [.lift, .run, .watchRun, .machines, .stretch] : [.lift], to: caller)
            guard let service else { return refusal }
            guard let energy = query.energy else { return invalid("energy") }
            for field in ["startedAt", "at"] where query.string(field) != nil && query.date(field) == nil { return invalid(field) }
            do {
                return try apiJSONResponse(.ok, try await service.figures(
                    ids: ids, startedAt: query.date("startedAt"), at: query.date("at"), energy: energy.value, for: caller.user))
            } catch { return failure(error, "figures") }
        }

        players.get("/train/exercises", .read) { _, _, caller -> Response in
            let (service, refusal) = open([.lift], to: caller)
            guard let service else { return refusal }
            do {
                guard let list = try await service.exercises(for: caller.user) else { return trainUnavailable() }
                return try apiJSONResponse(.ok, list)
            } catch { return failure(error, "exercises") }
        }

        // Scoring one replays the player's history (`PlayerRouteAccessTests`).
        // A Watch's key may send one: `LoggedWorkouts.validate` holds every
        // sender to the last 30 days and to 24 hours, so a Watch needs no
        // stricter rule. `lift` decides, for a Watch too, never `watch`: that
        // one only hides the Watch's screens, and a lift done stays sendable.
        players.post("/train/workouts", .appWrite, cost: .replay, watch: .replay) { request, _, caller -> Response in
            let (service, refusal) = open([.lift], to: caller)
            guard let service else { return refusal }
            guard let buffer = try? await request.body.collect(upTo: LoggedWorkoutLimits.bodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The workout is too large.")
            }
            let body = Data(buffer.readableBytesView), user = caller.user, receivedAt = now()
            do {
                // The sets of one exercise share their keys.
                let sent = try decodeExactJSON(
                    LoggedWorkoutSubmission.self, from: body,
                    keys: ["schemaVersion", "id", "title", "startedAt", "endedAt", "keepBoth", "exercises"],
                    // Both gear and Kinetic matches carry a slot map. The
                    // recording writer validates it against the accepted stake.
                    optionalKeys: ["routineID", "planID", "leftOut", "rookSlots", "rookPracticeSlots", "rookPlanReceipt"], repeatedKeys: .betweenObjects)
                let workoutID = LoggedWorkouts.workoutID(for: sent.id)
                // First, or one sent again would be told of the other that the player
                // chose to keep beside it, or that it is too old now.
                var recording = try await service.workouts.recording(of: sent.id, body: body, for: user)
                if recording == nil {
                    let submission = try LoggedWorkouts.validate(sent, now: receivedAt)
                    recording = try await service.workouts.record(submission, body: body, receivedAt: receivedAt, for: user)
                }
                if case .alreadyInLog(let there)? = recording {
                    return try apiJSONResponse(.conflict, AlreadyInLogPayload(
                        error: .init(code: "already_in_log", message: "This workout is already in your Log."),
                        workoutID: there.workoutID, title: there.title, startedAt: there.startedAt, endedAt: there.endedAt))
                }
                guard recording != .conflict else {
                    return apiError(.conflict, code: "logged_workout_conflict", message: "A different workout already has this ID.")
                }
                let queue = await service.others?.queue(for: user)?.ingest ?? ingest
                let state = await queue.submitLogged(workoutID: workoutID)
                let needsWeight = await queue.waitsForWeight(workoutID: workoutID)
                // It is kept, whatever becomes of finding its result.
                let resultID = try? await workoutOutcomes?.resultID(ofWorkout: workoutID, for: user)
                return try apiJSONResponse(.ok, LoggedWorkoutReceipt(
                    schemaVersion: 1, workoutID: workoutID, state: state, duplicate: recording == .duplicate, resultID: resultID,
                    needsWeight: needsWeight ? true : nil))
            } catch LoggedWorkoutError.invalid(let field) {
                return apiError(.badRequest, code: "logged_workout_invalid", message: "The workout is not valid.", reason: field)
            } catch is StrictJSONError {
                return apiError(.badRequest, code: "logged_workout_invalid", message: "The workout is not valid.")
            } catch is DecodingError {
                return apiError(.badRequest, code: "logged_workout_invalid", message: "The workout is not valid.")
            } catch { return failure(error, "log") }
        }
    }
}
