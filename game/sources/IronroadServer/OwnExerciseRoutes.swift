import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    /// Making, correcting and removing an exercise of the player's own. They
    /// answer only while `lift` is in `IRONROAD_TRAIN_PARTS`, and shut a Watch
    /// out. Undo after Remove is the same `PUT` again.
    static func registerOwnExerciseRoutes(
        on players: PlayerRoutes, service: TrainService?, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        /// The store, for a caller who may use it.
        @Sendable func open(to caller: Caller) -> (exercises: (any OwnExerciseStore)?, refusal: Response) {
            let (service, refusal) = trainService(service, openFor: [.lift], to: caller)
            return (service?.ownExercises, refusal)
        }
        @Sendable func invalid(_ reason: String? = nil) -> Response {
            apiError(.badRequest, code: "exercise_invalid", message: "The exercise is not valid.", reason: reason)
        }
        // Never the exercise itself, whose name is the player's.
        @Sendable func failure(_ error: any Error, _ what: String) -> Response {
            logger.error("Own exercise \(what) failed", metadata: ["error": .string(String(describing: error))])
            return trainUnavailable()
        }

        players.put("/train/exercises/:exerciseID", .appWrite) { request, context, caller -> Response in
            let (exercises, refusal) = open(to: caller)
            guard let exercises else { return refusal }
            guard let buffer = try? await request.body.collect(upTo: OwnExercise.maximumBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The exercise is too large.")
            }
            guard let sent = try? decodeExactJSON(OwnExercisePayload.self, from: Data(buffer.readableBytesView), keys: OwnExercisePayload.keys),
                  sent.schemaVersion == 1 else { return invalid() }
            guard sent.exercise.id == context.parameters.get("exerciseID") else { return invalid("id") }
            do {
                switch try await exercises.save(sent.exercise.validated(), at: now(), for: caller.user) {
                case .saved(let exercise): return try apiJSONResponse(.ok, OwnExercisePayload(exercise: exercise))
                case .countedIsFixed:
                    return apiError(.conflict, code: "counted_is_fixed", message: "What an exercise counts cannot be changed.")
                case .tooMany:
                    return apiError(.conflict, code: "too_many_exercises",
                                    message: "You can keep \(OwnExercise.maximumKept) exercises of your own.")
                }
            } catch OwnExerciseError.invalid(let field) {
                return invalid(field)
            } catch { return failure(error, "save") }
        }

        players.delete("/train/exercises/:exerciseID", .appWrite) { _, context, caller -> Response in
            let (exercises, refusal) = open(to: caller)
            guard let exercises else { return refusal }
            do {
                guard let id = context.parameters.get("exerciseID"), try await exercises.remove(id: id, at: now(), for: caller.user) else {
                    return apiError(.notFound, code: "exercise_not_found", message: "That exercise is not one of yours.")
                }
                return Response(status: .noContent)
            } catch { return failure(error, "remove") }
        }
    }
}
