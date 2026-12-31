import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    /// One name, which is 40 characters at most.
    static let maximumFriendBodyBytes = 1_024

    /// Everybody who plays (`docs/product/2026-12-28-friends-everybody.md`), and
    /// what the caller goes by. All three routes are shut to a Watch.
    ///
    /// No name and no two players' ids together may ever reach the log.
    static func registerFriendRoutes(
        on players: PlayerRoutes, store: (any FriendStore)?, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func busy() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable", message: "Friends are temporarily unavailable.")
        }
        @Sendable func answer(_ what: String, _ body: (any FriendStore) async throws -> Response) async -> Response {
            guard let store else { return busy() }
            do { return try await body(store) } catch {
                logger.error("Friends: could not \(what)", metadata: ["error": .string(String(describing: error))])
                return busy()
            }
        }

        players.get("/friends", .read) { _, _, caller -> Response in
            await answer("read them") { try await apiJSONResponse(.ok, $0.friends(at: now(), for: caller.user)) }
        }

        players.put("/friends/outfit", .appWrite) { request, _, caller -> Response in
            guard store != nil else { return busy() }
            guard let body = try? await request.body.collect(upTo: maximumFriendBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request is too large.")
            }
            guard let sent = try? decodeExactJSON(FriendOutfitSharing.self, from: Data(body.readableBytesView), keys: ["shared"])
            else { return apiError(.badRequest, code: "invalid_request", message: "The request is not valid.") }
            return await answer("keep an outfit choice") {
                try await $0.setOutfitSharing(sent.shared, for: caller.user)
                return try apiJSONResponse(.ok, sent)
            }
        }

        players.put("/friends/name", .appWrite) { request, _, caller -> Response in
            guard store != nil else { return busy() }
            guard let body = try? await request.body.collect(upTo: maximumFriendBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request is too large.")
            }
            guard let sent = try? decodeExactJSON(FriendNamePayload.self, from: Data(body.readableBytesView), keys: FriendNamePayload.keys)
            else { return apiError(.badRequest, code: "invalid_request", message: "The request is not valid.") }
            guard let name = FriendName.kept(sent.name) else {
                return apiError(.badRequest, code: "name_invalid", message: "A name is 1 to 40 characters on one line, with no @ in it.")
            }
            return await answer("keep a name") {
                try await $0.setName(name, at: now(), for: caller.user)
                return try apiJSONResponse(.ok, FriendNamePayload(name: name))
            }
        }
    }
}
