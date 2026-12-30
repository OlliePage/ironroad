import Foundation
import Hummingbird
import IronroadCore
import Logging

public protocol RivalProfileStore: Sendable {
    func profile(at now: Date, for user: UserID) async throws -> RivalProfile
    func save(_ settings: RivalSettings, at now: Date, for user: UserID) async throws -> RivalProfile
    func wager(_ request: RivalWagerRequest, at now: Date, for user: UserID) async throws -> RivalProfile
    func meet(_ request: RivalMeetingRequest, start: TrainStartPayload?, at now: Date, for user: UserID) async throws -> RivalProfile
}

public enum RivalError: Error, Equatable { case invalid, stale, unavailable }

extension WebhookRouter {
    static func registerRivalRoutes(
        on players: PlayerRoutes, store: (any RivalProfileStore)?, train: TrainService?, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func read<T: Decodable>(_ request: Request, keys: Set<String>, optional: Set<String> = []) async throws -> T {
            guard let body = try? await request.body.collect(upTo: 1024),
                  let input = try? decodeExactJSON(T.self, from: Data(body.readableBytesView), keys: keys, optionalKeys: optional) else {
                throw RivalError.invalid
            }
            return input
        }

        @Sendable func answer(_ action: (any RivalProfileStore) async throws -> RivalProfile) async -> Response {
            do {
                if let store { return try await apiJSONResponse(.ok, action(store)) }
            } catch RivalError.invalid {
                return apiError(.badRequest, code: "invalid_rival", message: "Check the rival settings.")
            } catch RivalError.stale {
                return apiError(.conflict, code: "rival_changed", message: "Refresh your rival before trying again.")
            } catch RivalError.unavailable {
                return apiError(.conflict, code: "rival_unavailable", message: "Your rival is sitting this one out.")
            } catch {
                logger.error("Could not load or update the training rival")
            }
            return apiError(.serviceUnavailable, code: "service_unavailable", message: "Your rival is unavailable.")
        }

        players.get("/rival", .read) { _, _, caller -> Response in
            await answer { try await $0.profile(at: now(), for: caller.user) }
        }
        players.put("/rival", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            await answer { store in
                let settings: RivalSettings = try await read(request, keys: ["revision", "state", "name", "difficulty", "weeklyLimit"])
                return try await store.save(settings, at: now(), for: caller.user)
            }
        }
        players.post("/rival/wager", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            await answer { store in
                let terms: RivalWagerRequest = try await read(request, keys: ["revision", "season", "yourItem", "rivalItem"], optional: ["workoutID"])
                return try await store.wager(terms, at: now(), for: caller.user)
            }
        }
        players.post("/rival/meet", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            await answer { store in
                let input: RivalMeetingRequest = try await read(request, keys: ["revision", "weekStart", "workoutID"], optional: ["routineID"])
                var start: TrainStartPayload?
                if let id = input.routineID {
                    guard !id.isEmpty, let train else { throw RivalError.unavailable }
                    start = try await train.start(routineID: id, energy: nil, for: caller.user)
                }
                return try await store.meet(input, start: start, at: now(), for: caller.user)
            }
        }
    }
}
