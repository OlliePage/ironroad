import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    /// Where a routine is kept, and Hevy's newer version of one the player has
    /// changed too. They answer only while `lift` is in `IRONROAD_TRAIN_PARTS`,
    /// and shut a Watch out of the writes. Hevy itself is never written to.
    static func registerRoutineLibraryRoutes(
        on players: PlayerRoutes, service: TrainService?, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func open(to caller: Caller) -> (service: TrainService?, refusal: Response) {
            trainService(service, openFor: [.lift], to: caller)
        }
        @Sendable func invalid() -> Response { apiError(.badRequest, code: "routine_invalid", message: "The request is not valid.") }
        @Sendable func notFound() -> Response {
            apiError(.notFound, code: "routine_not_found", message: "That routine is not in your routines.")
        }
        @Sendable func failure(_ error: any Error, _ what: String) -> Response {
            logger.error("Routine \(what) failed", metadata: ["error": .string(String(describing: error))])
            return trainUnavailable()
        }

        players.put("/train/routines/:routineID/folder", .appWrite) { request, context, caller -> Response in
            let (service, refusal) = open(to: caller)
            guard let routines = service?.ownRoutines else { return refusal }
            guard let id = routineID(context) else { return invalid() }
            guard let buffer = try? await request.body.collect(upTo: RoutineMoveRequest.maximumBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request is too large.")
            }
            guard let sent = try? decodeExactJSON(RoutineMoveRequest.self, from: Data(buffer.readableBytesView),
                                                  keys: RoutineMoveRequest.keys, optionalKeys: RoutineMoveRequest.optionalKeys),
                  sent.schemaVersion == 1 else { return invalid() }
            do {
                switch try await routines.move(id: id, to: sent.place, for: caller.user) {
                case .moved(let folder): return try apiJSONResponse(.ok, RoutineMovedPayload(folder: folder))
                case .noRoutine: return notFound()
                case .noFolder: return apiError(.notFound, code: "folder_not_found", message: "That folder is not there.")
                case .badTitle: return invalid()
                }
            } catch { return failure(error, "move") }
        }

        players.get("/train/routines/:routineID/hevy", .read) { request, context, caller -> Response in
            let (service, refusal) = open(to: caller)
            guard let service else { return refusal }
            guard let id = routineID(context), let energy = ForecastQuery(request).energy else { return invalid() }
            do {
                guard let version = try await service.hevysVersion(of: id, energy: energy.value, for: caller.user) else { return notFound() }
                return try apiJSONResponse(.ok, version)
            } catch { return failure(error, "read") }
        }

        players.put("/train/routines/:routineID/hevy", .appWrite) { request, context, caller -> Response in
            let (service, refusal) = open(to: caller)
            guard let routines = service?.ownRoutines else { return refusal }
            guard let id = routineID(context) else { return invalid() }
            guard let buffer = try? await request.body.collect(upTo: HevyVersionAnswer.maximumBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request is too large.")
            }
            guard let sent = try? decodeExactJSON(HevyVersionAnswer.self, from: Data(buffer.readableBytesView), keys: HevyVersionAnswer.keys),
                  sent.schemaVersion == 1 else { return invalid() }
            do {
                return try await routines.answer(id: id, takesHevys: sent.takes, revision: sent.revision, at: now(), for: caller.user)
                    ? Response(status: .noContent)
                    : apiError(.conflict, code: RoutineChangedPayload.code, message: "Hevy has a newer version of that routine.")
            } catch { return failure(error, "answer") }
        }
    }

    /// The ID in the path: the player's own, a ready-made one's, or Hevy's.
    static func routineID(_ context: some RequestContext) -> String? {
        context.parameters.get("routineID").flatMap { 1...128 ~= $0.utf8.count ? $0 : nil }
    }
}
