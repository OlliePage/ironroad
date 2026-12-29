import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    /// Deleting one kind of information, and the list of weigh-ins to choose one
    /// from. `GET` on the same address says exactly what would go, and its stamp
    /// comes back with the `DELETE`.
    static func registerPlayerDataRoutes(
        on players: PlayerRoutes, data: (any PlayerDataStore)?, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func unavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable", message: "Your data is temporarily unavailable.")
        }
        /// Nil for an address that names none of a player's information.
        @Sendable func target(_ context: BasicRequestContext) -> PlayerDataTarget? {
            guard let kind = context.parameters.get("kind").flatMap(PlayerDataKind.init(rawValue:)) else { return nil }
            guard let item = context.parameters.get("item") else { return .all(kind) }
            return kind == .weight ? .weighIn(item) : nil
        }
        @Sendable func answer(
            _ context: BasicRequestContext,
            _ work: (any PlayerDataStore, PlayerDataTarget) async throws -> PlayerDataDeletionPayload
        ) async -> Response {
            guard let target = target(context) else {
                return apiError(.notFound, code: "unknown_data", message: "There is no such kind of data.")
            }
            guard let data else { return unavailable() }
            do {
                return try await apiJSONResponse(.ok, work(data, target))
            } catch let refusal as PlayerDataRefusal {
                let message = switch refusal {
                case .nothingThere: "There is nothing here to delete."
                case .notSureYet: "Ironroad may have recorded these itself."
                case .hevyIsOn: "Switch Hevy off first."
                case .changedSinceAsked: "Something has changed. Nothing was deleted."
                }
                return apiError(refusal == .nothingThere ? .notFound : .conflict, code: refusal.rawValue, message: message)
            } catch {
                // Never whose, or what: the kind alone is a fact about somebody's health.
                logger.error("Could not work out or make a deletion")
                return unavailable()
            }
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
                await answer(context) { try await $0.preview($1, at: now(), for: caller.user) }
            }
            players.delete(path, .appWrite, cost: .replay) { request, context, caller -> Response in
                guard data != nil else { return unavailable() }
                guard let stamp = request.uri.queryParameters["stamp"].map(String.init), !stamp.isEmpty else {
                    return apiError(.badRequest, code: "stamp_missing", message: "Ask what would be deleted first.")
                }
                return await answer(context) { try await $0.delete($1, stamp: stamp, at: now(), for: caller.user) }
            }
        }
    }
}
