import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    /// Deleting one kind of information or one workout, and the list of weigh-ins
    /// to choose one from. `GET` on the same address says exactly what would go,
    /// and its stamp comes back with the `DELETE`.
    static func registerPlayerDataRoutes(
        on players: PlayerRoutes, data: (any PlayerDataStore)?, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func unavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable", message: "Your data is temporarily unavailable.")
        }
        @Sendable func reply<Payload: Encodable & Sendable>(
            _ work: @Sendable (any PlayerDataStore) async throws -> Payload
        ) async -> Response {
            guard let data else { return unavailable() }
            do {
                return try await apiJSONResponse(.ok, work(data))
            } catch let refusal as PlayerDataRefusal {
                let message = switch refusal {
                case .nothingThere: "There is nothing here to delete."
                case .notSureYet: "Ironroad may have recorded these itself."
                case .hevyIsOn: "Switch Hevy off first."
                case .changedSinceAsked: "Something has changed. Nothing was deleted."
                case .fightIsOpen: "Finish your fight first."
                }
                return apiError(refusal == .nothingThere ? .notFound : .conflict, code: refusal.rawValue, message: message)
            } catch {
                // Never whose, or what: the kind alone is a fact about somebody's health.
                logger.error("Could not work out or make a deletion")
                return unavailable()
            }
        }
        /// Nil for an address that names none of a player's information.
        @Sendable func target(_ kind: String, _ item: String?) -> PlayerDataTarget? {
            guard let kind = PlayerDataKind(rawValue: kind) else { return nil }
            guard let item else { return .all(kind) }
            return kind == .weight ? .weighIn(item) : nil
        }
        /// What the address names: asked about without a `stamp`, deleted with one.
        @Sendable func answer(_ context: BasicRequestContext, stamp: String?, for user: UserID) async -> Response {
            let kind = context.parameters.get("kind") ?? "", item = context.parameters.get("item"), date = now()
            if kind == WorkoutDeletionPath.one, let item {
                guard let stamp else { return await reply { try await $0.previewWorkout(item, at: date, for: user) } }
                return await reply { try await $0.deleteWorkout(item, stamp: stamp, at: date, for: user) }
            }
            if kind == WorkoutDeletionPath.hidden, item == nil {
                guard let stamp else { return await reply { try await $0.hiddenWorkouts(at: date, for: user) } }
                return await reply { try await $0.deleteHiddenWorkouts(stamp: stamp, at: date, for: user) }
            }
            guard let target = target(kind, item) else {
                return apiError(.notFound, code: "unknown_data", message: "There is no such kind of data.")
            }
            guard let stamp else { return await reply { try await $0.preview(target, at: date, for: user) } }
            return await reply { try await $0.delete(target, stamp: stamp, at: date, for: user) }
        }

        players.get("/weigh-ins", .read) { _, _, caller -> Response in
            guard let data else { return unavailable() }
            do {
                return try await apiJSONResponse(.ok, data.weighIns(for: caller.user))
            } catch {
                logger.error("Could not read the weigh-ins")
                return unavailable()
            }
        }

        for path: RouterPath in ["/my-data/:kind", "/my-data/:kind/:item"] {
            players.get(path, .read, cost: .replay) { _, context, caller -> Response in
                await answer(context, stamp: nil, for: caller.user)
            }
            players.delete(path, .appWrite, cost: .replay) { request, context, caller -> Response in
                guard data != nil else { return unavailable() }
                guard let stamp = request.uri.queryParameters["stamp"].map(String.init), !stamp.isEmpty else {
                    return apiError(.badRequest, code: "stamp_missing", message: "Ask what would be deleted first.")
                }
                return await answer(context, stamp: stamp, for: caller.user)
            }
        }
    }
}
