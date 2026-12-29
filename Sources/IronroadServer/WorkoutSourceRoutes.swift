import Foundation
import Hummingbird
import IronroadCore
import Logging

/// Which other apps a player's workouts come from. Apple Health's switch stays on
/// the phone, which is what reads it; Hevy is read here.
public protocol WorkoutSourceStore: Sendable {
    func hevy(for user: UserID) async throws -> HevySwitch
    /// Writes nothing when it is already so.
    func setHevy(on: Bool, at date: Date, for user: UserID) async throws -> HevySwitch
    /// Remembers that a workout finished while Hevy was off, so nothing later
    /// takes it for one that was missed.
    func leaveOut(workoutID: String, endedAt: Date, at date: Date, for user: UserID) async throws
    /// Whether anything of a player's came from Hevy and has not been deleted.
    func keepsHevys(for user: UserID) async throws -> Bool
}

extension WebhookRouter {
    /// Not under `/train`: a player who had switched Hevy off could not get it
    /// back if `IRONROAD_TRAIN_PARTS` were emptied after a fault.
    static func registerWorkoutSourceRoutes(
        on players: PlayerRoutes, sources: (any WorkoutSourceStore)?, connections: HevyConnections?,
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func unavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable", message: "Where workouts come from is temporarily unavailable.")
        }
        @Sendable func payload(_ hevy: HevySwitch) -> WorkoutSourcesPayload {
            WorkoutSourcesPayload(hevy: .init(isOn: hevy.isOn, changedAt: hevy.changedAt))
        }
        // The owner's is the server's own. Anybody else has one once they have
        // given a key to it, whether or not Hevy takes the key today.
        @Sendable func hasHevy(_ caller: Caller) async throws -> Bool {
            if caller.user == .owner { return true }
            guard let connections else { return false }
            return try await connections.status(for: caller.user).known != .notConnected
        }

        players.get("/workout-sources", .read) { _, _, caller -> Response in
            guard let sources else { return unavailable() }
            do {
                guard try await hasHevy(caller) else {
                    return try await apiJSONResponse(.ok, WorkoutSourcesPayload(hevy: nil, keepsHevys: sources.keepsHevys(for: caller.user)))
                }
                return try await apiJSONResponse(.ok, payload(sources.hevy(for: caller.user)))
            } catch {
                logger.error("Could not read the workout sources")
                return unavailable()
            }
        }

        players.put("/workout-sources", .appWrite) { request, _, caller -> Response in
            guard let sources else { return unavailable() }
            do {
                guard try await hasHevy(caller) else {
                    return apiError(.forbidden, code: "hevy_unavailable", message: "Hevy is not connected for this player.")
                }
            } catch {
                logger.error("Could not read whether a player's Hevy is connected")
                return unavailable()
            }
            guard let buffer = try? await request.body.collect(upTo: WorkoutSourcesRequest.maximumBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request is too large.")
            }
            guard let sent = try? decodeExactJSON(WorkoutSourcesRequest.self, from: Data(buffer.readableBytesView),
                                                  keys: WorkoutSourcesRequest.keys), sent.schemaVersion == 1 else {
                return apiError(.badRequest, code: "workout_sources_invalid", message: "Hevy is either on or off.")
            }
            do {
                return try await apiJSONResponse(.ok, payload(sources.setHevy(on: sent.hevy.isOn, at: now(), for: caller.user)))
            } catch {
                logger.error("Could not change the workout sources")
                return unavailable()
            }
        }
    }
}
