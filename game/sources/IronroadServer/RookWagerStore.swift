import Foundation
import Hummingbird
import IronroadCore

public enum RookWagerError: Error, Equatable {
    case unavailable, notFound, conflict
}

public protocol RookWagerStore: Sendable {
    func wager(_ workoutID: String, at date: Date, for user: UserID) async throws -> RookWager?
    func offer(_ request: RookOfferRequest, start: TrainStartPayload, at date: Date, for user: UserID) async throws -> RookWager
    func decide(_ request: RookDecisionRequest, at date: Date, for user: UserID) async throws -> RookWager
}

extension WebhookRouter {
    /// Deliberately unregistered in production. A Watch key does not authorise spending.
    static func registerRookWagers(on players: PlayerRoutes, service: TrainService, store: any RookWagerStore,
                                   now: @escaping @Sendable () -> Date) {
        @Sendable func invalid() -> Response {
            apiError(.badRequest, code: "invalid_request", message: "The request is not valid.")
        }
        @Sendable func respond(_ caller: Caller, _ body: () async throws -> RookWager) async -> Response {
            let access = trainService(service, openFor: [.lift], to: caller)
            guard access.service != nil else { return access.refusal }
            do {
                return try apiJSONResponse(.ok, try await body())
            } catch RookWagerError.notFound, XPForecastServiceError.routineNotFound {
                return apiError(.notFound, code: "rook_not_found", message: "No wager or routine found.")
            } catch RookWagerError.conflict {
                return apiError(.conflict, code: "rook_conflict", message: "A different decision or workout is already recorded.")
            } catch RookWagerError.unavailable {
                return apiError(.conflict, code: "rook_unavailable", message: "No wager available. You can still train solo.")
            } catch is StrictJSONError, is DecodingError, is LoggedWorkoutError {
                return invalid()
            } catch { return trainUnavailable() }
        }

        players.get("/train/rook/:workoutID", .read) { _, context, caller in
            guard let id = context.parameters.get("workoutID"), UUID(uuidString: id)?.uuidString.lowercased() == id else {
                return invalid()
            }
            return await respond(caller) {
                guard let wager = try await store.wager(id, at: now(), for: caller.user) else { throw RookWagerError.notFound }
                return wager
            }
        }
        players.post("/train/rook/offer", .appWrite) { request, _, caller in
            guard let buffer = try? await request.body.collect(upTo: 1_024) else { return invalid() }
            return await respond(caller) {
                let offer = try decodeExactJSON(RookOfferRequest.self, from: Data(buffer.readableBytesView),
                                                keys: ["workoutID", "routineID"])
                guard UUID(uuidString: offer.workoutID)?.uuidString.lowercased() == offer.workoutID,
                      !offer.routineID.isEmpty else { throw LoggedWorkoutError.invalid("workoutID") }
                if let existing = try await store.wager(offer.workoutID, at: now(), for: caller.user) {
                    guard existing.routineID == offer.routineID else { throw RookWagerError.conflict }
                    return existing
                }
                let start = try await service.start(routineID: offer.routineID, energy: nil, for: caller.user)
                return try await store.offer(offer, start: start, at: now(), for: caller.user)
            }
        }
        players.post("/train/rook/decision", .appWrite) { request, _, caller in
            guard let buffer = try? await request.body.collect(upTo: 256) else { return invalid() }
            return await respond(caller) {
                let decision = try decodeExactJSON(RookDecisionRequest.self, from: Data(buffer.readableBytesView),
                                                   keys: ["id", "accept"])
                guard UUID(uuidString: decision.id)?.uuidString.lowercased() == decision.id else {
                    throw LoggedWorkoutError.invalid("id")
                }
                return try await store.decide(decision, at: now(), for: caller.user)
            }
        }
    }
}
