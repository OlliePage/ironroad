import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    /// Making, changing, deleting and bringing back a routine of the player's
    /// own. They answer only while `lift` is in `IRONROAD_TRAIN_PARTS`, and shut
    /// a Watch out. Reading one is `GET /train/routines/:routineID`, which
    /// serves Hevy's too; nothing here can touch those.
    static func registerOwnRoutineRoutes(
        on players: PlayerRoutes, service: TrainService?, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        /// The store, for a caller who may use it.
        @Sendable func open(to caller: Caller) -> (routines: (any OwnRoutineStore)?, refusal: Response) {
            let (service, refusal) = trainService(service, openFor: [.lift], to: caller)
            return (service?.ownRoutines, refusal)
        }
        @Sendable func invalid(_ reason: String? = nil) -> Response {
            apiError(.badRequest, code: "routine_invalid", message: "The routine is not valid.", reason: reason)
        }
        @Sendable func notFound() -> Response {
            apiError(.notFound, code: "routine_not_found", message: "That routine is not in your routines.")
        }
        // Never the routine itself, which is the player's.
        @Sendable func failure(_ error: any Error, _ what: String) -> Response {
            logger.error("Routine \(what) failed", metadata: ["error": .string(String(describing: error))])
            return trainUnavailable()
        }
        @Sendable func answer(_ saving: OwnRoutineSaving) throws -> Response {
            switch saving {
            case .saved(let routine): return try apiJSONResponse(.ok, RoutinePayload(routine: routine))
            case .changed(let newest):
                return try apiJSONResponse(.conflict, RoutineChangedPayload(
                    error: .init(code: RoutineChangedPayload.code, message: "That routine was changed somewhere else."), routine: newest))
            case .gone: return notFound()
            case .tooMany:
                return apiError(.conflict, code: "too_many_routines",
                                message: "You can keep \(RoutineDocument.maximumLive) routines of your own.")
            }
        }

        players.put("/train/routines/:routineID", .appWrite) { request, context, caller -> Response in
            let (routines, refusal) = open(to: caller)
            guard let routines else { return refusal }
            guard let id = context.parameters.get("routineID"), RoutineDocument.isOwn(id) else { return invalid("id") }
            guard let buffer = try? await request.body.collect(upTo: RoutineDocument.maximumBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The routine is too large.")
            }
            // The sets of one exercise share their keys.
            guard let sent = try? decodeExactJSON(RoutineSaveRequest.self, from: Data(buffer.readableBytesView),
                                                  keys: RoutineSaveRequest.keys, repeatedKeys: .betweenObjects),
                  sent.schemaVersion == 1, sent.baseRevision >= 0 else { return invalid() }
            guard sent.routine.id == id else { return invalid("id") }
            do {
                return try answer(await routines.save(sent.routine.validated(), baseRevision: sent.baseRevision, at: now(), for: caller.user))
            } catch RoutineDocumentError.invalid(let field) {
                return invalid(field)
            } catch { return failure(error, "save") }
        }

        players.delete("/train/routines/:routineID", .appWrite) { _, context, caller -> Response in
            let (routines, refusal) = open(to: caller)
            guard let routines else { return refusal }
            guard let id = context.parameters.get("routineID"), RoutineDocument.isOwn(id) || StarterRoutines.isStarter(id) else {
                return invalid("id")
            }
            do {
                return try await routines.delete(id: id, at: now(), for: caller.user) ? Response(status: .noContent) : notFound()
            } catch { return failure(error, "delete") }
        }

        players.post("/train/routines/:routineID/restore", .appWrite) { _, context, caller -> Response in
            let (routines, refusal) = open(to: caller)
            guard let routines else { return refusal }
            guard let id = context.parameters.get("routineID"), RoutineDocument.isOwn(id) || StarterRoutines.isStarter(id) else {
                return invalid("id")
            }
            do {
                guard let restored = try await routines.restore(id: id, for: caller.user) else { return notFound() }
                return try answer(restored)
            } catch { return failure(error, "restore") }
        }
    }
}
